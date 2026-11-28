import 'package:material_ui/material_ui.dart';
import '../models/addon_manifest.dart';
import '../services/addon_engine_service.dart';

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
      _showMessage('Error al cargar configuración: $e');
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _saveTorrServer() async {
    await _engine.setTorrServerUrl(_torrServerController.text);
    _showMessage('URL de TorrServer guardada.');
  }

  Future<void> _importBatchOrManifest() async {
    final url = _urlController.text.trim();
    if (url.isEmpty) return;

    setState(() => _isImporting = true);
    try {
      final count = await _engine.importFromUrl(url);
      _urlController.clear();
      _showMessage('Se importaron $count fuente(s) correctamente.');
      await _loadData();
    } catch (e) {
      _showMessage('Error al importar: $e');
    } finally {
      if (mounted) {
        setState(() => _isImporting = false);
      }
    }
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Fuentes y Torrents'),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _torrServerController,
                    decoration: const InputDecoration(
                      labelText: 'Servidor TorrServer (para torrents)',
                      hintText: 'http://127.0.0.1:8090',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: _saveTorrServer,
                  icon: const Icon(Icons.save),
                  tooltip: 'Guardar TorrServer',
                ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _urlController,
              decoration: const InputDecoration(
                labelText: 'URL de batch.json (GitHub) o manifest.json',
                hintText: 'https://raw.githubusercontent.com/.../batch.json',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: _isImporting ? null : _importBatchOrManifest,
              icon: _isImporting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.download),
              label: const Text('Importar lote o manifiesto'),
            ),
            const SizedBox(height: 16),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _addons.isEmpty
                      ? const Center(
                          child: Text(
                            'No tienes addons configurados todavía.',
                            style: TextStyle(color: Colors.grey),
                          ),
                        )
                      : ListView.separated(
                          itemCount: _addons.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 8),
                          itemBuilder: (context, index) {
                            final addon = _addons[index];
                            return Card(
                              child: ListTile(
                                title: Text(addon.name),
                                subtitle: Text(
                                  '${addon.addonType.toUpperCase()} • ${addon.sourceUrl}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Switch(
                                      value: addon.isActive,
                                      onChanged: (value) async {
                                        if (addon.id == null) return;
                                        await _engine.toggleAddon(addon.id!, value);
                                        await _loadData();
                                      },
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.delete_outline),
                                      onPressed: () async {
                                        if (addon.id == null) return;
                                        await _engine.deleteAddon(addon.id!);
                                        await _loadData();
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}