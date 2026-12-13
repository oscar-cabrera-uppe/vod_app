import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'addon_engine_service.dart';

class EmbeddedTorrServerService {
  static const MethodChannel _channel = MethodChannel('vod_app/torrserver');
  static const String localUrl = 'http://127.0.0.1:8090';

  static final ValueNotifier<bool> isRunning = ValueNotifier<bool>(false);
  static final ValueNotifier<bool> binaryAvailable = ValueNotifier<bool>(true);

  // iniciamos el proceso embebido y esperamos respuesta en localhost
  static Future<bool> ensureStarted() async {
    if (!Platform.isAndroid) return false;

    try {
      final started =
          await _channel.invokeMethod<bool>('startServer') ?? false;
      binaryAvailable.value = started;
      if (!started) {
        isRunning.value = false;
        return false;
      }

      for (int i = 0; i < 10; i++) {
        if (await pingLocal()) {
          isRunning.value = true;
          final engine = AddonEngineService();
          await engine.setTorrServerUrl(localUrl);
          return true;
        }
        await Future.delayed(const Duration(milliseconds: 400));
      }
    } catch (_) {
      binaryAvailable.value = false;
    }

    isRunning.value = false;
    return false;
  }

  static Future<bool> pingLocal() async {
    try {
      final res = await http
          .get(Uri.parse('$localUrl/echo'))
          .timeout(const Duration(seconds: 2));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  static Future<void> stop() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('stopServer');
    } catch (_) {}
    isRunning.value = false;
  }

  // eliminamos torrents y archivos cacheados del almacenamiento interno
  static Future<int> clearLocalCache() async {
    int removedCount = 0;

    try {
      final listRes = await http
          .post(
            Uri.parse('$localUrl/torrents'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'action': 'list'}),
          )
          .timeout(const Duration(seconds: 3));

      if (listRes.statusCode == 200 && listRes.body.isNotEmpty) {
        final decoded = jsonDecode(listRes.body);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map && item['hash'] != null) {
              await http
                  .post(
                    Uri.parse('$localUrl/torrents'),
                    headers: {'Content-Type': 'application/json'},
                    body: jsonEncode({
                      'action': 'rem',
                      'hash': item['hash'].toString(),
                    }),
                  )
                  .timeout(const Duration(seconds: 3));
              removedCount++;
            }
          }
        }
      }
    } catch (_) {}

    try {
      final path = await _channel.invokeMethod<String>('getStoragePath');
      if (path != null && path.isNotEmpty) {
        final dir = Directory(path);
        if (await dir.exists()) {
          await for (final entity in dir.list()) {
            final name = entity.uri.pathSegments.last;
            // conservamos el archivo de ajustes y borramos el cache de piezas
            if (name != 'settings.json') {
              await entity.delete(recursive: true);
            }
          }
        }
      }
    } catch (_) {}

    return removedCount;
  }
}