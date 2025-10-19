// ========================================
// 文件 1: mqtt_client.dart (MQTT 客戶端)
// ========================================
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';
import 'sqlite_db.dart';
import 'ip_info_page.dart';
import 'pass_io.dart';
import 'Toilet_Predictor_Chart.dart';

final Map<String, String> messages = {};
final List<String> topics = [
  'isu/esp32s_Hellow',
  'isu/esp32s_1/wen/soilmoisture_1',
  'isu/esp32s_1/wen/soilmoisture_2',
  'isu/esp32s_1/wen/soilmoisture_3',
  'isu/esp32s_/wen/isu_school/soilmoisture_1',
  'isu/esp32s_/wen/isu_school/soilmoisture_2',
  'isu/esp32s_/wen/isu_school/soilmoisture_3'
];

class MyHomePage extends StatefulWidget {
  @override
  _MyHomePageState createState() => _MyHomePageState();
}

class _MyHomePageState extends State<MyHomePage> {
  late MqttServerClient client;
  Completer<void>? allMessagesReceivedCompleter;

  @override
  void initState() {
    super.initState();
    _loadData();
    _connectMQTT();
  }

  Future<void> _connectMQTT() async {
    client = MqttServerClient('broker.emqx.io', 'flutter_client_V3');
    client.port = 1883;
    client.logging(on: true);
    client.keepAlivePeriod = 60;
    client.onDisconnected = _onDisconnected;
    client.onConnected = _onConnected;
    client.onSubscribed = _onSubscribed;

    final connMessage = MqttConnectMessage()
        .authenticateAs('emqx', 'public')
        .withWillTopic('willtopic')
        .withWillMessage('Will message')
        .startClean()
        .withWillQos(MqttQos.atLeastOnce);
    client.connectionMessage = connMessage;

    try {
      await client.connect();
    } catch (e) {
      print('Exception: $e');
      client.disconnect();
    }

    client.updates!.listen(
      (List<MqttReceivedMessage<MqttMessage>> c) async {
        final MqttPublishMessage recMess = c[0].payload as MqttPublishMessage;
        final String pt =
            MqttPublishPayload.bytesToStringAsString(recMess.payload.message);
        final String topic = c[0].topic;
        print("MQTT Message: $pt");

        final DateTime currentTime = DateTime.now();
        final String currentTimeStr =
            DateFormat('HH:mm:ss.SSSSSS').format(currentTime);
        final String mqttReceiveTimestampStr =
            DateFormat('HH:mm:ss.SSSSSS').format(currentTime);

        String mqttDelay = "N/A";
        String messageContent = pt;
        String mqttSentTimestampStr = "N/A";

        if (pt.contains('|')) {
          List<String> mqttMessageParts = pt.split('|');
          messageContent = mqttMessageParts[0];
          if (mqttMessageParts.length == 2) {
            try {
              final DateTime mqttSentTime = DateTime.parse(mqttMessageParts[1]);
              mqttSentTimestampStr =
                  DateFormat('HH:mm:ss.SSSSSS').format(mqttSentTime);
              mqttDelay = (currentTime.difference(mqttSentTime).inMicroseconds /
                      1000000)
                  .toStringAsFixed(6);
            } catch (e) {
              mqttDelay = "N/A";
            }
          }
        }

        setState(() {
          messages[topic] = messageContent;
        });

        final dbHelper = DatabaseHelper();
        final Map<String, dynamic> mqttData = {
          'time': currentTimeStr,
          'mqtt_topic': topic,
          'api_data': '',
          'value': messageContent,
          'mqtt_sent_timestamp': mqttSentTimestampStr,
          'mqtt_received_timestamp': mqttReceiveTimestampStr,
          'api_elapsed_microseconds': 'N/A',
          'mqtt_response_time': mqttDelay,
          'api_response_time': 'N/A'
        };
        await dbHelper.insertData(mqttData);

        if (allMessagesReceivedCompleter != null &&
            !allMessagesReceivedCompleter!.isCompleted) {
          bool allMessagesReceived = true;
          for (String t in topics) {
            if (!messages.containsKey(t)) {
              allMessagesReceived = false;
              break;
            }
          }
          if (allMessagesReceived) {
            allMessagesReceivedCompleter!.complete();
          }
        }
      },
    );

    for (String topic in topics) {
      client.subscribe(topic, MqttQos.atLeastOnce);
    }
  }

  void _onDisconnected() {
    print('Disconnected');
    _connectMQTT();
  }

  void _onConnected() {
    print('Connected');
  }

  void _onSubscribed(String topic) {
    print('Subscribed to $topic');
  }

  void _publishZeroToAllTopics() async {
    allMessagesReceivedCompleter = Completer<void>();
    _publishMessage('0');
    _triggerApiCall();

    try {
      await allMessagesReceivedCompleter!.future.timeout(Duration(seconds: 5));
    } catch (e) {
      print('Timeout waiting for all messages');
    }
  }

  void _triggerApiCall() async {
    final client = HttpClient();
    try {
      final request = await client.getUrl(
          Uri.parse('http://localhost:7799/isu/wen/school/idi/api/data'));
      final response = await request.close();
      if (response.statusCode == 200) {
        final responseBody = await response.transform(utf8.decoder).join();
        final decodedData = jsonDecode(responseBody);

        setState(() {
          messages['API Data'] = decodedData.toString();
        });
        print('API Response: $decodedData');
      } else {
        print('Failed to get API data. Status code: ${response.statusCode}');
      }
    } catch (e) {
      print('Error in API call: $e');
    } finally {
      client.close();
    }
  }

  void _publishMessage(String message) {
    if (client.connectionStatus?.state != MqttConnectionState.connected) {
      print('❌ 無法發送訊息:MQTT 尚未連線(目前狀態:${client.connectionStatus?.state})');
      return;
    }

    final builder = MqttClientPayloadBuilder();
    final String messageWithTimestamp =
        '$message|${DateTime.now().toIso8601String()}';
    builder.addString(messageWithTimestamp);

    for (String topic in topics) {
      client.publishMessage(topic, MqttQos.atLeastOnce, builder.payload!);
      print('✅ 已發送訊息到 $topic:$messageWithTimestamp');
    }
  }

  Future<void> _saveData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('messages', jsonEncode(messages));
  }

  Future<void> _loadData() async {
    final prefs = await SharedPreferences.getInstance();
    final String? savedMessages = prefs.getString('messages');
    if (savedMessages != null) {
      setState(() {
        messages.addAll(Map<String, String>.from(jsonDecode(savedMessages)));
      });
    }
  }

  void _restartApp() {
    _saveData().then((_) {
      exit(0);
    });
  }

  void _closeApp() {
    exit(0);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('MQTT Client with SQLite'),
      ),
      body: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 100.0),
            child: ListView.builder(
              itemCount: messages.length,
              itemBuilder: (context, index) {
                final topic = messages.keys.elementAt(index);
                final displayMessage = messages[topic]!;
                return ListTile(
                  title: Text('$topic: $displayMessage'),
                );
              },
            ),
          ),
          Positioned(
            top: 100,
            right: 10,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                ElevatedButton(
                  onPressed: () => _publishMessage('Hello MQTT'),
                  child: Text('MQTT測試按鈕'),
                ),
                SizedBox(height: 10),
                ElevatedButton(
                  onPressed: _publishZeroToAllTopics,
                  child: Text('所有數字歸零'),
                ),
                SizedBox(height: 10),
                ElevatedButton(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (context) => IpInfoPage()),
                    );
                  },
                  child: Text('查看 IP'),
                ),
                SizedBox(height: 10),
                ElevatedButton(
                  onPressed: () {
                    Navigator.pushReplacement(
                      context,
                      MaterialPageRoute(builder: (context) => LoginPage()),
                    );
                  },
                  child: Text('回到登入畫面'),
                ),
                SizedBox(height: 10),
                ElevatedButton(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (context) => SqlitePage()),
                    );
                  },
                  child: Text('跳轉到 SQLite 頁面'),
                ),
                SizedBox(height: 10),
                ElevatedButton(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (context) => ToiletChartPage()),
                    );
                  },
                  child: Text('查看嬰兒排泄圖表'),
                ),
                SizedBox(height: 10),
                ElevatedButton(
                  onPressed: _closeApp,
                  child: Text('關閉程式'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
