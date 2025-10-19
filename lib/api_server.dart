// ========================================
// 文件 2: api_server.dart (API 伺服器)
// ========================================
import 'dart:io';
import 'dart:convert';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as io;
import 'package:shelf_router/shelf_router.dart' as shelf_router;
import 'package:shelf_cors_headers/shelf_cors_headers.dart';
import 'package:intl/intl.dart';
import 'sqlite_db.dart';

// 匯入 MQTT 客戶端的 messages
import 'mqtt_client.dart';

void startApiServer() async {
  final app = shelf_router.Router();

  app.get('/isu/wen/school/idi/api/data', (Request request) async {
    final stopwatch = Stopwatch()..start();

    final DateTime apiSentTime = DateTime.now();
    final String apiSentTimestampStr =
        DateFormat('HH:mm:ss.SSSSSS').format(apiSentTime);

    final data = {
      'isu/esp32s_Hellow': messages['isu/esp32s_Hellow'] ?? 'no data',
      'humidity1': messages['isu/esp32s_1/wen/soilmoisture_1'] ?? 'no data',
      'humidity2': messages['isu/esp32s_1/wen/soilmoisture_2'] ?? 'no data',
      'humidity3': messages['isu/esp32s_1/wen/soilmoisture_3'] ?? 'no data',
      'humidity11':
          messages['isu/esp32s_/wen/isu_school/soilmoisture_1'] ?? 'no data',
      'humidity22':
          messages['isu/esp32s_/wen/isu_school/soilmoisture_2'] ?? 'no data',
      'humidity33':
          messages['isu/esp32s_/wen/isu_school/soilmoisture_3'] ?? 'no data',
    };

    stopwatch.stop();
    final int apiElapsedMicroseconds = stopwatch.elapsedMicroseconds;

    final DateTime endTime = DateTime.now();
    final String apiResponseTime =
        DateFormat('HH:mm:ss.SSSSSS').format(endTime);
    final String apiDelayString =
        (apiElapsedMicroseconds / 1000000).toStringAsFixed(6);

    final String currentTimeStr =
        DateFormat('HH:mm:ss.SSSSSS').format(DateTime.now());

    final dbHelper = DatabaseHelper();
    await dbHelper.insertData({
      'time': currentTimeStr,
      'mqtt_topic': 'API Data',
      'api_data': 'API Data',
      'value': 'API Response',
      'mqtt_sent_timestamp': apiSentTimestampStr,
      'mqtt_received_timestamp': apiResponseTime,
      'api_elapsed_microseconds': apiElapsedMicroseconds.toString(),
      'mqtt_response_time': 'N/A',
      'api_response_time': apiDelayString,
    });

    return Response.ok(jsonEncode(data),
        headers: {'Content-Type': 'application/json'});
  });

  final handler = const Pipeline()
      .addMiddleware(logRequests())
      .addMiddleware(corsHeaders())
      .addHandler(app);

  final server = await io.serve(handler, InternetAddress.anyIPv4, 7799);
  print('Server listening on port ${server.port}');
}
