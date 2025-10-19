import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:sqflite/sqflite.dart';
import 'dart:async';

class ToiletChartPage extends StatefulWidget {
  @override
  _ToiletChartPageState createState() => _ToiletChartPageState();
}

class _ToiletChartPageState extends State<ToiletChartPage> {
  List<FlSpot> _chartData = [];
  List<FlSpot> _aiPredictionData = [];
  List<FlSpot> _aiPredictionDataAlt = [];
  List<String> _deviceList = [];
  List<String> _selectedDevices = [];
  List<String> _algorithmList = ['平均間隔預測', '固定間隔預測'];
  String? _selectedAlgorithm;
  Timer? _refreshTimer;
  int _babyAgeInMonths = 12;

  @override
  void initState() {
    super.initState();
    _selectedAlgorithm = _algorithmList.first;
    _loadDeviceList();
    _loadChartData();
    _refreshTimer = Timer.periodic(Duration(seconds: 10), (timer) {
      _loadChartData();
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadDeviceList() async {
    final db = await openDatabase('C:/MQTT_API_ISU_WEN/mqtt_data.db');
    final result = await db.rawQuery('SELECT DISTINCT mqtt_topic FROM data');

    setState(() {
      _deviceList = result.map((e) => e['mqtt_topic'] as String).toList();
      if (_deviceList.isNotEmpty) {
        _selectedDevices = [_deviceList.first];
      }
    });
  }

  Future<void> _loadChartData() async {
    if (_selectedDevices.isEmpty) return;

    final db = await openDatabase('C:/MQTT_API_ISU_WEN/mqtt_data.db');
    List<DateTime> validTimes = [];

    for (String device in _selectedDevices) {
      final result = await db.query('data',
          where: 'mqtt_topic = ?',
          whereArgs: [device],
          orderBy: 'mqtt_received_timestamp ASC');

      for (var row in result) {
        try {
          String valueStr = row['value'] as String;
          if (valueStr == '0') continue;

          String timeOnly = row['time'] as String;
          String today = DateTime.now().toIso8601String().split('T')[0];
          String fullDateTime = '${today}T$timeOnly';

          DateTime time = DateTime.parse(fullDateTime);
          validTimes.add(time);
        } catch (e) {
          print('解析時間失敗: ${row['time']}');
        }
      }
    }

    Map<int, int> hourCounts = {for (int i = 0; i < 24; i++) i: 0};
    for (var time in validTimes) {
      hourCounts[time.hour] = hourCounts[time.hour]! + 1;
    }

    List<FlSpot> spots = [];
    for (int hour = 0; hour < 24; hour++) {
      if (hourCounts[hour]! > 0) {
        spots.add(FlSpot(hour.toDouble(), hourCounts[hour]!.toDouble()));
      }
    }

    List<FlSpot> predictionSpots =
        _predictNextPeeTimes(validTimes, _selectedAlgorithm);
    List<FlSpot> predictionSpotsAlt =
        _predictNextPeeTimes(validTimes, '固定間隔預測');

    setState(() {
      _chartData = spots.isNotEmpty ? spots : [FlSpot(0, 0)];
      _aiPredictionData = predictionSpots;
      _aiPredictionDataAlt = predictionSpotsAlt;
    });
  }

  List<FlSpot> _predictNextPeeTimes(
      List<DateTime> validTimes, String? algorithm) {
    if (validTimes.length < 1) {
      return [];
    }

    int estimatedDailyPeeCount;
    if (_babyAgeInMonths <= 6) {
      estimatedDailyPeeCount = 8;
    } else if (_babyAgeInMonths <= 12) {
      estimatedDailyPeeCount = 6;
    } else {
      estimatedDailyPeeCount = 5;
    }

    DateTime lastTime = validTimes.last;
    List<FlSpot> prediction = [];

    if (algorithm == '平均間隔預測') {
      validTimes.sort((a, b) => b.compareTo(a));
      List<DateTime> recent = validTimes.take(3).toList();

      List<double> intervals = [];
      for (int i = 0; i < recent.length - 1; i++) {
        intervals.add(recent[i].difference(recent[i + 1]).inMinutes.toDouble());
      }

      double avgInterval;
      if (intervals.isNotEmpty) {
        avgInterval = intervals.reduce((a, b) => a + b) / intervals.length;
      } else {
        avgInterval = 1440 / estimatedDailyPeeCount;
      }

      for (int i = 1; i <= 10; i++) {
        DateTime predictedTime =
            lastTime.add(Duration(minutes: (avgInterval * i).toInt()));
        prediction.add(FlSpot(
            predictedTime.difference(validTimes.first).inMinutes / 60.0, 1));
      }
    } else if (algorithm == '固定間隔預測') {
      for (int i = 1; i <= 10; i++) {
        DateTime predictedTime = lastTime.add(Duration(hours: 3 * i));
        prediction.add(FlSpot(
            predictedTime.difference(validTimes.first).inMinutes / 60.0, 1));
      }
    }

    return prediction;
  }

  double _calculateMaxX() {
    double maxHour = 23;
    for (var spot in [
      ..._chartData,
      ..._aiPredictionData,
      ..._aiPredictionDataAlt
    ]) {
      if (spot.x > maxHour) {
        maxHour = spot.x;
      }
    }
    return maxHour + 2;
  }

  Widget _bottomTitleWidgets(double value, TitleMeta meta) {
    final style = TextStyle(color: Colors.black, fontSize: 10);
    int totalHours = value.toInt();
    int days = totalHours ~/ 24;
    int hour = totalHours % 24;
    String label = days > 0 ? '${days}d${hour}h' : '${hour}h';
    return SideTitleWidget(
      axisSide: meta.axisSide,
      child: Text(label, style: style),
    );
  }

  Widget _leftTitleWidgets(double value, TitleMeta meta) {
    final style = TextStyle(color: Colors.black, fontSize: 10);
    return SideTitleWidget(
      axisSide: meta.axisSide,
      child: Text('${value.toInt()}', style: style),
    );
  }

  Widget _buildDeviceSelector() {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
        child: DropdownButtonFormField<String>(
          decoration: InputDecoration(
            labelText: '選擇裝置',
            border: OutlineInputBorder(),
          ),
          value: _selectedDevices.isNotEmpty ? _selectedDevices.first : null,
          items: _deviceList
              .map((device) => DropdownMenuItem(
                    value: device,
                    child: Text(device),
                  ))
              .toList(),
          onChanged: (value) {
            setState(() {
              _selectedDevices = value != null ? [value] : [];
              _loadChartData();
            });
          },
        ),
      ),
    );
  }

  Widget _buildAlgorithmSelector() {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
        child: DropdownButtonFormField<String>(
          decoration: InputDecoration(
            labelText: '選擇預測算法',
            border: OutlineInputBorder(),
          ),
          value: _selectedAlgorithm,
          items: _algorithmList
              .map((algo) => DropdownMenuItem(
                    value: algo,
                    child: Text(algo),
                  ))
              .toList(),
          onChanged: (value) {
            setState(() {
              _selectedAlgorithm = value;
              _loadChartData();
            });
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('嬰兒排泄次數圖表'),
        actions: [
          IconButton(
            icon: Icon(Icons.refresh),
            onPressed: _loadChartData,
            tooltip: '重新整理資料',
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildDeviceSelector(),
            SizedBox(height: 12),
            _buildAlgorithmSelector(),
            SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.circle, color: Colors.blueAccent, size: 12),
                SizedBox(width: 4),
                Text('實際排泄次數'),
                SizedBox(width: 16),
                Icon(Icons.circle, color: Colors.orangeAccent, size: 12),
                SizedBox(width: 4),
                Text('AI預測(${_selectedAlgorithm})'),
                SizedBox(width: 16),
                Icon(Icons.circle, color: Colors.greenAccent, size: 12),
                SizedBox(width: 4),
                Text('AI固定間隔預測'),
              ],
            ),
            SizedBox(height: 12),
            Expanded(
              child: InteractiveViewer(
                boundaryMargin: EdgeInsets.symmetric(horizontal: 1000),
                minScale: 1,
                maxScale: 5,
                child: SizedBox(
                  width: _calculateMaxX() * 30,
                  child: LineChart(
                    LineChartData(
                      minX: 0,
                      maxX: _calculateMaxX(),
                      minY: 0,
                      titlesData: FlTitlesData(
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            getTitlesWidget: _bottomTitleWidgets,
                            interval: 3,
                          ),
                        ),
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            getTitlesWidget: _leftTitleWidgets,
                          ),
                        ),
                      ),
                      gridData: FlGridData(show: true),
                      lineBarsData: [
                        LineChartBarData(
                          spots: _chartData,
                          isCurved: true,
                          color: Colors.blueAccent,
                          barWidth: 3,
                          belowBarData: BarAreaData(
                            show: true,
                            color: Colors.blue.withOpacity(0.3),
                          ),
                        ),
                        LineChartBarData(
                          spots: _aiPredictionData,
                          isCurved: true,
                          color: Colors.orangeAccent,
                          barWidth: 2,
                          dashArray: [5, 5],
                        ),
                        LineChartBarData(
                          spots: _aiPredictionDataAlt,
                          isCurved: true,
                          color: Colors.greenAccent,
                          barWidth: 2,
                          dashArray: [10, 5],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(height: 12),
            Center(
              child: ElevatedButton.icon(
                icon: Icon(Icons.arrow_back),
                label: Text('返回登入畫面'),
                style: ElevatedButton.styleFrom(
                  padding: EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                ),
                onPressed: () {
                  Navigator.pop(context);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
