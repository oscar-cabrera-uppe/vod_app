import 'package:flutter/material.dart';
import '../models/addon_manifest.dart';
import '../services/addon_engine_service.dart';
import '../services/settings_service.dart';
import '../widgets/app_scaffold.dart';

class AddonsScreen extends StatefulWidget {
  const AddonsScreen({super.key});

  @override
  State<AddonsScreen> createState() => _AddonsScreenState();
}

class _AddonsScreenState extends State<AddonsScreen> {
  final AddonEngineService _engine = AddonEngineService();
  final TextEditingController _urlController = TextEditingController();
  final TextEditingController _torrServerController = TextEditingController();

  List<AddonManifest> _addons = [];
  bool _isLoading = true;
  bool _isImporting = false;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _urlController.dispose();
    _torrServerController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    try {
      final results = await Future.wait([
        _engine.getUserAddons(),
        _engine.getTorrServerUrl(),
      ]);

      if (mounted) {
        setState(() {
          _addons = results[0] as List<AddonManifest>;
          _torrServerController.text = results[1] as String;
        });
      }
    } catch (e) {
      if (mounted) {
        _showMessage(e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _saveTorrServer() async {
    SettingsService.lightHaptic();
    await _engine.setTorrServerUrl(_torrServerController.text);
    if (mounted) {
      FocusScope.of(context).unfocus();
      _showMessage('Dirección de TorrServer guardada');
    }
  }

  Future<void> _importBatchOrManifest() async {
    SettingsService.lightHaptic();
    final url = _urlController.text.trim();
    if (url.isEmpty) {
      _showMessage('Ingresa una URL válida de GitHub o manifiesto JSON');
      return;
    }

    setState(() => _isImporting = true);
    try {
      final count = await _engine.importFromUrl(url);
      _urlController.clear();
      if (mounted) {
        FocusScope.of(context).unfocus();
        _showMessage('Se importaron $count fuente(s) correctamente');
      }
      await _loadData();
    } catch (e) {
      if (mounted) {
        _showMessage(e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _isImporting = false);
    }
  }

  Future<void> _toggleAddon(AddonManifest addon, bool value) async {
    if (addon.id == null) return;
    SettingsService.lightHaptic();
    await _engine.toggleAddon(addon.id!, value);
    await _loadData();
  }

  Future<void> _deleteAddon(AddonManifest addon) async {
    if (addon.id == null) return;
    SettingsService.lightHaptic();
    await _engine.deleteAddon(addon.id!);
    if (mounted) {
      _showMessage('${addon.name} eliminado');
    }
    await _loadData();
  }

  void _showMessage(String text) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text)),
    );
  }

  IconData _iconForType(String type) {
    switch (type) {
      case 'torrent':
        return Icons.downloading_rounded;
      case 'scraper':
        return Icons.language_rounded;
      default:
        return Icons.extension_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;

    return AppBackgroundScaffold(
      appBar: AppBar(
        title: const Text('Fuentes y Torrents'),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Servidor TorrServer (para torrents)',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _torrServerController,
                                decoration: const InputDecoration(
                                  hintText: 'http://192.168.1.73:8090',
                                  prefixIcon: Icon(Icons.dns_outlined),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            IconButton.filled(
                              onPressed: _saveTorrServer,
                              icon: const Icon(Icons.save_outlined),
                              tooltip: 'Guardar servidor',
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Importar lote (batch.json) o manifiesto',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _urlController,
                          decoration: const InputDecoration(
                            hintText: 'https://raw.githubusercontent.com/...',
                            prefixIcon: Icon(Icons.link),
                          ),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed:
                              _isImporting ? null : _importBatchOrManifest,
                          icon: _isImporting
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.cloud_download_outlined),
                          label: Text(
                            _isImporting
                                ? 'Importando...'
                                : 'Importar lote o manifiesto',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                Text(
                  'Fuentes instaladas (${_addons.length})',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
                const SizedBox(height: 10),
                if (_addons.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 32),
                    child: Center(
                      child: Text(
                        'Aún no tienes fuentes configuradas.',
                        style: TextStyle(color: Colors.grey),
                      ),
                    ),
                  )
                else
                  ..._addons.map((addon) {
                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: accent.withValues(alpha: 0.18),
                          child: Icon(
                            _iconForType(addon.addonType),
                            color: accent,
                          ),
                        ),
                        title: Text(
                          addon.name,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          '${addon.addonType.toUpperCase()} • ${addon.sourceUrl}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Switch(
                              value: addon.isActive,
                              onChanged: (val) => _toggleAddon(addon, val),
                            ),
                            IconButton(
                              icon: const Icon(
                                Icons.delete_outline,
                                color: Colors.redAccent,
                              ),
                              onPressed: () => _deleteAddon(addon),
                              tooltip: 'Eliminar fuente',
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
              ],
            ),
    );
  }
}