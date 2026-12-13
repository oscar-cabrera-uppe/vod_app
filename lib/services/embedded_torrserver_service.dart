import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'addon_engine_service.dart';

class EmbeddedTorrServerService {
  static const String localUrl = 'http://127.0.0.1:8090';
  static Process? _serverProcess;

  static final ValueNotifier<bool> isRunning = ValueNotifier<bool>(false);
  static final ValueNotifier<bool> binaryAvailable = ValueNotifier<bool>(true);

  // localizamos libtorrserver.so en el directorio nativo donde android extrae libflutter.so
  static Future<File?> _findTorrServerBinary() async {
    try {
      final lines = await File('/proc/self/maps').readAsLines();
      for (final line in lines) {
        final slashIdx = line.indexOf('/');
        if (slashIdx == -1) continue;
        final mappedPath = line.substring(slashIdx).trim();
        if (mappedPath.endsWith('/libflutter.so')) {
          final nativeDir = File(mappedPath).parent.path;
          final candidate = File('$nativeDir/libtorrserver.so');
          if (await candidate.exists()) {
            return candidate;
          }
        }
      }
    } catch (e) {
      debugPrint('Error buscando libtorrserver.so: $e');
    }
    return null;
  }

  // obtenemos la carpeta privada de almacenamiento interno de la app
  static Future<Directory> _getStorageDirectory() async {
    try {
      final rawCmd = await File('/proc/self/cmdline').readAsString();
      final pkg = rawCmd.split('\x00').first.trim();
      if (pkg.isNotEmpty) {
        final userDir = Directory('/data/user/0/$pkg/files/torrserver');
        if (await userDir.parent.exists()) {
          return await userDir.create(recursive: true);
        }
        final dataDir = Directory('/data/data/$pkg/files/torrserver');
        if (await dataDir.parent.exists()) {
          return await dataDir.create(recursive: true);
        }
      }
    } catch (e) {
      debugPrint('Error resolviendo directorio interno: $e');
    }
    final fallback = Directory('${Directory.systemTemp.path}/torrserver');
    return await fallback.create(recursive: true);
  }

  // iniciamos el proceso local y esperamos a que responda en localhost
  static Future<bool> ensureStarted() async {
    if (!Platform.isAndroid) return false;

    if (await pingLocal()) {
      isRunning.value = true;
      binaryAvailable.value = true;
      await AddonEngineService().setTorrServerUrl(localUrl);
      return true;
    }

    final binaryFile = await _findTorrServerBinary();
    if (binaryFile == null) {
      binaryAvailable.value = false;
      isRunning.value = false;
      return false;
    }
    binaryAvailable.value = true;

    try {
      final storageDir = await _getStorageDirectory();
      final process = await Process.start(
        binaryFile.path,
        ['--port', '8090', '--path', storageDir.path],
        workingDirectory: storageDir.path,
      );
      _serverProcess = process;

      // drenamos stdout y stderr para evitar bloqueos del buffer del sistema
      process.stdout.drain<void>();
      process.stderr.drain<void>();
      process.exitCode.then((_) {
        if (_serverProcess == process) {
          _serverProcess = null;
          isRunning.value = false;
        }
      });

      for (int i = 0; i < 10; i++) {
        if (await pingLocal()) {
          isRunning.value = true;
          await AddonEngineService().setTorrServerUrl(localUrl);
          return true;
        }
        await Future.delayed(const Duration(milliseconds: 400));
      }
    } catch (e) {
      debugPrint('Error iniciando TorrServer embebido: $e');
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

  static void stop() {
    _serverProcess?.kill();
    _serverProcess = null;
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
      final dir = await _getStorageDirectory();
      if (await dir.exists()) {
        await for (final entity in dir.list()) {
          final name = entity.uri.pathSegments.last;
          if (name != 'settings.json') {
            await entity.delete(recursive: true);
          }
        }
      }
    } catch (_) {}

    return removedCount;
  }
}