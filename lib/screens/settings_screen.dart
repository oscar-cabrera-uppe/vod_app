import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import '../core/app_theme.dart';
import '../models/app_settings.dart';
import '../services/addon_engine_service.dart';
import '../services/embedded_torrserver_service.dart';
import '../services/floating_player_service.dart';
import '../services/settings_service.dart';
import '../widgets/app_scaffold.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final AddonEngineService _engine = AddonEngineService();
  final TextEditingController _torrUrlController = TextEditingController();

  late int _cacheMb;
  late int _preloadPercent;
  bool _isTesting = false;
  bool _isApplying = false;

  static const List<int> _subtitleColors = [
    0xFFFFFFFF,
    0xFFFFEB3B,
    0xFF00E5FF,
    0xFF69F0AE,
  ];

  @override
  void initState() {
    super.initState();
    _cacheMb = SettingsService.current.torrCacheSizeMb.clamp(32, 256);
    _preloadPercent = SettingsService.current.torrPreloadPercent.clamp(10, 90);
    _loadTorrUrl();
  }

  @override
  void dispose() {
    _torrUrlController.dispose();
    super.dispose();
  }

  Future<void> _loadTorrUrl() async {
    final url = await _engine.getTorrServerUrl();
    if (mounted) {
      setState(() => _torrUrlController.text = url);
    }
  }

  Future<void> _pickBackgroundImage() async {
    SettingsService.lightHaptic();
    final picker = ImagePicker();
    final file = await picker.pickImage(source: ImageSource.gallery);
    if (file != null) {
      await SettingsService.setBackgroundImage(file.path);
    }
  }

  Future<void> _testTorrServerConnection() async {
    SettingsService.lightHaptic();
    setState(() => _isTesting = true);
    try {
      await _engine.setTorrServerUrl(_torrUrlController.text);
      final raw = await _engine.getTorrServerUrl();
      final base = raw.endsWith('/') ? raw.substring(0, raw.length - 1) : raw;

      final res = await http
          .get(Uri.parse('$base/echo'))
          .timeout(const Duration(seconds: 4));

      if (!mounted) return;
      if (res.statusCode == 200) {
        _showSnack('Conectado a TorrServer (${res.body.trim()})');
      } else {
        _showSnack('TorrServer respondió HTTP ${res.statusCode}');
      }
    } catch (e) {
      if (mounted) {
        _showSnack('Sin respuesta de TorrServer: $e');
      }
    } finally {
      if (mounted) setState(() => _isTesting = false);
    }
  }

  Future<void> _applyTorrBufferSettings() async {
    SettingsService.lightHaptic();
    setState(() => _isApplying = true);
    try {
      await SettingsService.setTorrBuffer(_cacheMb, _preloadPercent);
      await _engine.setTorrServerUrl(_torrUrlController.text);

      final raw = await _engine.getTorrServerUrl();
      final base = raw.endsWith('/') ? raw.substring(0, raw.length - 1) : raw;

      final getRes = await http
          .post(
            Uri.parse('$base/settings'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'action': 'get'}),
          )
          .timeout(const Duration(seconds: 4));

      Map<String, dynamic> sets = {};
      if (getRes.statusCode == 200 && getRes.body.isNotEmpty) {
        final decoded = jsonDecode(getRes.body);
        if (decoded is Map<String, dynamic>) {
          sets = decoded;
        }
      }

      sets['CacheSize'] = _cacheMb * 1024 * 1024;
      sets['PreloadCache'] = _preloadPercent;
      sets['ReaderReadAHead'] = 95;
      sets['UseDisk'] = SettingsService.current.torrUseDiskCache;

      final setRes = await http
          .post(
            Uri.parse('$base/settings'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'action': 'set', 'sets': sets}),
          )
          .timeout(const Duration(seconds: 4));

      if (!mounted) return;
      if (setRes.statusCode == 200) {
        _showSnack('Búfer aplicado en TorrServer ($_cacheMb MB)');
      } else {
        _showSnack('Guardado localmente (HTTP ${setRes.statusCode})');
      }
    } catch (_) {
      if (mounted) {
        _showSnack('Guardado localmente (TorrServer no accesible ahora)');
      }
    } finally {
      if (mounted) setState(() => _isApplying = false);
    }
  }

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppSettings>(
      valueListenable: SettingsService.notifier,
      builder: (context, settings, _) {
        final accent = Theme.of(context).colorScheme.primary;
        final safeThemeId = AppTheme.darkThemes.containsKey(settings.themeId)
            ? settings.themeId
            : 'amoled';
        final safeLang = ['es', 'en', 'ja'].contains(settings.preferredLanguage)
            ? settings.preferredLanguage
            : 'es';
        final safeOverlay = settings.backgroundOverlayOpacity.clamp(0.20, 0.90);

        return AppBackgroundScaffold(
          appBar: AppBar(title: const Text('Ajustes')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
            children: [
              _sectionHeader('Apariencia'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Tema oscuro',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<String>(
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(
                              value: 'amoled',
                              label: Text('AMOLED'),
                            ),
                            ButtonSegment(
                              value: 'slate',
                              label: Text('Pizarra'),
                            ),
                            ButtonSegment(
                              value: 'graphite',
                              label: Text('Grafito'),
                            ),
                          ],
                          selected: {safeThemeId},
                          onSelectionChanged: (sel) =>
                              SettingsService.setThemeId(sel.first),
                        ),
                      ),
                      const Divider(height: 28),
                      const Text(
                        'Color de acento',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 12,
                        runSpacing: 10,
                        children: AppTheme.defaultAccentColors.map((color) {
                          final val = color.toARGB32();
                          final selected = settings.accentColorValue == val;
                          return GestureDetector(
                            onTap: () => SettingsService.setAccentColor(val),
                            child: Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: color,
                                shape: BoxShape.circle,
                                border: selected
                                    ? Border.all(
                                        color: Colors.white,
                                        width: 2.5,
                                      )
                                    : null,
                              ),
                              child: selected
                                  ? const Icon(
                                      Icons.check,
                                      size: 18,
                                      color: Colors.white,
                                    )
                                  : null,
                            ),
                          );
                        }).toList(),
                      ),
                      const Divider(height: 28),
                      const Text(
                        'Imagen de fondo',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _pickBackgroundImage,
                              icon: const Icon(Icons.image_outlined),
                              label: const Text('Seleccionar imagen'),
                            ),
                          ),
                          if (settings.backgroundImagePath != null) ...[
                            const SizedBox(width: 10),
                            OutlinedButton.icon(
                              onPressed: () =>
                                  SettingsService.setBackgroundImage(null),
                              icon: const Icon(
                                Icons.delete_outline,
                                color: Colors.redAccent,
                              ),
                              label: const Text(
                                'Quitar',
                                style: TextStyle(color: Colors.redAccent),
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (settings.backgroundImagePath != null) ...[
                        const SizedBox(height: 14),
                        Text(
                          'Oscurecimiento del fondo: ${(safeOverlay * 100).round()}%',
                          style: const TextStyle(fontSize: 12),
                        ),
                        Slider(
                          value: safeOverlay,
                          min: 0.20,
                          max: 0.90,
                          onChanged: (v) =>
                              SettingsService.setBackgroundOverlayOpacity(v),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              _sectionHeader('Catálogo e interfaz'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Tamaño de cuadrícula del catálogo',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<int>(
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment<int>(
                              value: 2,
                              label: Text('Grande (2)'),
                            ),
                            ButtonSegment<int>(
                              value: 3,
                              label: Text('Mediana (3)'),
                            ),
                            ButtonSegment<int>(
                              value: 4,
                              label: Text('Compacta (4)'),
                            ),
                          ],
                          selected: {settings.gridColumns.clamp(2, 4)},
                          onSelectionChanged: (sel) =>
                              SettingsService.setGridColumns(sel.first),
                        ),
                      ),
                      const Divider(height: 24),
                      Text(
                        'Cantidad máxima en catálogo: ${settings.catalogLimit} shows',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Slider(
                        value:
                            settings.catalogLimit.toDouble().clamp(20.0, 200.0),
                        min: 20,
                        max: 200,
                        divisions: 18,
                        label: '${settings.catalogLimit}',
                        onChanged: (v) =>
                            SettingsService.setCatalogLimit(v.round()),
                      ),
                      const Divider(height: 24),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Vibración táctil'),
                        subtitle: const Text(
                          'Respuesta háptica al tocar controles',
                        ),
                        value: settings.enableHaptics,
                        onChanged: SettingsService.setEnableHaptics,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              _sectionHeader('Reproducción y subtítulos'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Ventana flotante al retroceder'),
                        subtitle: const Text(
                          'Minimiza el video en un mini-reproductor al salir',
                        ),
                        value: settings.enableFloatingPlayer,
                        onChanged: (enabled) async {
                          await SettingsService.setEnableFloatingPlayer(
                            enabled,
                          );
                          if (!enabled &&
                              FloatingPlayerService.hasActiveSession) {
                            await FloatingPlayerService.closeAndDispose();
                          }
                        },
                      ),
                      const Divider(height: 24),
                      const Text(
                        'Idioma preferido (audio y subtítulos)',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<String>(
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(value: 'es', label: Text('Español')),
                            ButtonSegment(value: 'en', label: Text('Inglés')),
                            ButtonSegment(value: 'ja', label: Text('Japonés')),
                          ],
                          selected: {safeLang},
                          onSelectionChanged: (sel) =>
                              SettingsService.setPreferredLanguage(sel.first),
                        ),
                      ),
                      const SizedBox(height: 18),
                      const Text(
                        'Calidad preferida por defecto',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        children: ['Todas', '1080p', '720p', '480p'].map((q) {
                          return ChoiceChip(
                            label: Text(q),
                            selected: settings.preferredQuality == q,
                            onSelected: (_) =>
                                SettingsService.setPreferredQuality(q),
                          );
                        }).toList(),
                      ),
                      const Divider(height: 28),
                      Text(
                        'Tamaño de subtítulos: ${settings.subtitleFontSize.round()} px',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Slider(
                        value: settings.subtitleFontSize.clamp(14.0, 30.0),
                        min: 14,
                        max: 30,
                        divisions: 16,
                        onChanged: SettingsService.setSubtitleFontSize,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Color de subtítulos',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 12,
                        children: _subtitleColors.map((val) {
                          final selected = settings.subtitleColorValue == val;
                          return GestureDetector(
                            onTap: () => SettingsService.setSubtitleColor(val),
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: Color(val),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: selected ? accent : Colors.white24,
                                  width: selected ? 3 : 1,
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              _sectionHeader('Servidor TorrServer y búfer'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ValueListenableBuilder<bool>(
                        valueListenable: EmbeddedTorrServerService.isRunning,
                        builder: (context, running, _) {
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              running
                                  ? Icons.check_circle
                                  : Icons.error_outline,
                              color: running
                                  ? Colors.greenAccent
                                  : Colors.orangeAccent,
                            ),
                            title: Text(
                              running
                                  ? 'Motor interno activo (127.0.0.1:8090)'
                                  : 'Motor interno detenido',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            subtitle: Text(
                              EmbeddedTorrServerService.binaryAvailable.value
                                  ? 'Ejecutándose directamente dentro de la app'
                                  : 'Falta libtorrserver.so en jniLibs/arm64-v8a',
                            ),
                            trailing: TextButton(
                              onPressed: () async {
                                SettingsService.lightHaptic();
                                final ok = await EmbeddedTorrServerService
                                    .ensureStarted();
                                if (mounted) {
                                  _showSnack(
                                    ok
                                        ? 'Motor interno iniciado correctamente'
                                        : 'No se encontró libtorrserver.so en el APK',
                                  );
                                }
                              },
                              child: const Text('Iniciar'),
                            ),
                          );
                        },
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Guardar caché en el teléfono'),
                        subtitle: const Text(
                          'Almacena piezas en disco local para no redescargar',
                        ),
                        value: settings.torrUseDiskCache,
                        onChanged: SettingsService.setTorrUseDiskCache,
                      ),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            SettingsService.lightHaptic();
                            final count = await EmbeddedTorrServerService
                                .clearLocalCache();
                            if (mounted) {
                              _showSnack(
                                'Caché local liberada ($count torrents eliminados)',
                              );
                            }
                          },
                          icon: const Icon(Icons.cleaning_services_outlined),
                          label: const Text(
                            'Limpiar caché almacenada en el teléfono',
                          ),
                        ),
                      ),
                      const Divider(height: 24),
                      TextField(
                        controller: _torrUrlController,
                        decoration: const InputDecoration(
                          labelText: 'Dirección de TorrServer',
                          hintText: 'http://127.0.0.1:8090',
                          prefixIcon: Icon(Icons.dns_outlined),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'Memoria RAM de búfer: $_cacheMb MB',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Slider(
                        value: _cacheMb.toDouble().clamp(32.0, 256.0),
                        min: 32,
                        max: 256,
                        divisions: 7,
                        onChanged: (v) => setState(() => _cacheMb = v.round()),
                      ),
                      Text(
                        'Precarga antes de iniciar: $_preloadPercent%',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Slider(
                        value: _preloadPercent.toDouble().clamp(10.0, 90.0),
                        min: 10,
                        max: 90,
                        divisions: 8,
                        onChanged: (v) =>
                            setState(() => _preloadPercent = v.round()),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed:
                              _isApplying ? null : _applyTorrBufferSettings,
                          icon: const Icon(Icons.tune),
                          label: Text(
                            _isApplying
                                ? 'Aplicando búfer...'
                                : 'Aplicar búfer en TorrServer',
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed:
                              _isTesting ? null : _testTorrServerConnection,
                          icon: const Icon(Icons.wifi_tethering),
                          label: Text(
                            _isTesting
                                ? 'Probando conexión...'
                                : 'Probar conexión con TorrServer',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _sectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
      ),
    );
  }
}