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

  List<AddonManifest> _addons = [];
  bool _isLoading = true;
  bool _isImporting = false;

  @override
  void initState() {
    super.initState();
    _loadAddons();
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _loadAddons() async {
    setState(() => _isLoading = true);
    try {
      final list = await _engine.getUserAddons();
      if (mounted) {
        setState(() => _addons = list);
      }
    } catch (e) {
      _showMessage('Error al cargar addons: $e');
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _importBatchOrManifest() async {
    final url = _urlController.text.trim();
    if (url.isEmpty) return;

    setState(() => _isImporting = true);
    try {
      final count = await _engine.importFromUrl(url);
      _urlController.clear();
      _showMessage('Se importaron $count fuente(s) correctamente.');
      await _loadAddons();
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
        title: const Text('Fuentes y Addons'),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _urlController,
              decoration: const InputDecoration(
                labelText: 'URL de batch.json (GitHub) o manifest.json',
                hintText: 'https://raw.githubusercontent.com/.../batch.json',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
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
            const SizedBox(height: 20),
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
                                        await _loadAddons();
                                      },
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.delete_outline),
                                      onPressed: () async {
                                        if (addon.id == null) return;
                                        await _engine.deleteAddon(addon.id!);
                                        await _loadAddons();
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