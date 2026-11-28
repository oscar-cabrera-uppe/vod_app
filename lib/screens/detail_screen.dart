import 'package:material_ui/material_ui.dart';
import '../models/episode.dart';
import '../models/media_item.dart';
import '../models/stream_source.dart';
import '../services/addon_engine_service.dart';
import '../services/database_service.dart';
import 'player_screen.dart';

class DetailScreen extends StatefulWidget {
  final MediaItem item;

  const DetailScreen({super.key, required this.item});

  @override
  State<DetailScreen> createState() => _DetailScreenState();
}

class _DetailScreenState extends State<DetailScreen> {
  final AddonEngineService _engine = AddonEngineService();
  final DatabaseService _db = DatabaseService();

  List<Episode> _episodes = [];
  Set<String> _watchedKeys = {};
  bool _inWatchlist = false;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    try {
      final results = await Future.wait([
        _engine.getEpisodes(widget.item),
        _db.getWatchedEpisodes(widget.item.id, widget.item.addonKey),
        _db.isInWatchlist(widget.item.id, widget.item.addonKey),
      ]);

      if (mounted) {
        setState(() {
          _episodes = results[0] as List<Episode>;
          _watchedKeys = results[1] as Set<String>;
          _inWatchlist = results[2] as bool;
        });
      }
    } catch (e) {
      _showMessage('Error al cargar detalles: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _toggleWatchlist() async {
    try {
      final newState = await _db.toggleWatchlist(widget.item);
      if (mounted) {
        setState(() => _inWatchlist = newState);
        _showMessage(
          newState ? 'Agregado a Ver después' : 'Eliminado de Ver después',
        );
      }
    } catch (e) {
      _showMessage('Error: $e');
    }
  }

  Future<void> _toggleWatched(Episode ep) async {
    final key = '${ep.season}:${ep.number}';
    final isWatched = _watchedKeys.contains(key);

    try {
      await _db.toggleWatchedEpisode(
        mediaId: widget.item.id,
        addonKey: widget.item.addonKey,
        season: ep.season,
        episode: ep.number,
        currentlyWatched: isWatched,
      );

      if (mounted) {
        setState(() {
          if (isWatched) {
            _watchedKeys.remove(key);
          } else {
            _watchedKeys.add(key);
          }
        });
      }
    } catch (e) {
      _showMessage('Error al actualizar estado: $e');
    }
  }

  Future<void> _selectEpisode(Episode ep) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );

    try {
      final streams = await _engine.getStreams(widget.item, ep);
      if (!mounted) return;
      Navigator.pop(context);

      if (streams.isEmpty) {
        _showMessage('No se encontraron enlaces de video para este episodio.');
        return;
      }

      _showStreamsSheet(ep, streams);
    } catch (e) {
      if (mounted) Navigator.pop(context);
      _showMessage('Error al obtener streams: $e');
    }
  }

  // muestra los servidores disponibles listos para reproducir en la etapa 4
// abre el reproductor con el servidor seleccionado
void _showStreamsSheet(Episode ep, List<StreamSource> streams) {
  showModalBottomSheet(
    context: context,
    builder: (sheetContext) {
      return SafeArea(
        child: ListView.builder(
          shrinkWrap: true,
          itemCount: streams.length,
          itemBuilder: (context, index) {
            final stream = streams[index];
            return ListTile(
              leading: const Icon(Icons.play_circle_outline),
              title: Text('${stream.name} (${stream.quality})'),
              subtitle: Text(
                stream.url,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () async {
                Navigator.pop(sheetContext);
                await Navigator.push(
                  this.context,
                  MaterialPageRoute(
                    builder: (_) => PlayerScreen(
                      item: widget.item,
                      episode: ep,
                      streams: streams,
                      initialStreamIndex: index,
                    ),
                  ),
                );
                _loadData();
              },
            );
          },
        ),
      );
    },
  );
}

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.item.title),
        actions: [
          IconButton(
            onPressed: _toggleWatchlist,
            icon: Icon(
              _inWatchlist ? Icons.bookmark : Icons.bookmark_border,
            ),
            tooltip: 'Ver después',
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: widget.item.posterUrl.isNotEmpty
                          ? Image.network(
                              widget.item.posterUrl,
                              width: 110,
                              height: 160,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => _posterFallback(),
                            )
                          : _posterFallback(),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.item.title,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            widget.item.description.isNotEmpty
                                ? widget.item.description
                                : 'Sin descripción disponible.',
                            maxLines: 6,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white70),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Text(
                  'Episodios (${_episodes.length})',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                if (_episodes.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                      child: Text(
                        'No se encontraron episodios.',
                        style: TextStyle(color: Colors.grey),
                      ),
                    ),
                  )
                else
                  ..._episodes.map((ep) {
                    final watched =
                        _watchedKeys.contains('${ep.season}:${ep.number}');
                    return Card(
                      child: ListTile(
                        onTap: () => _selectEpisode(ep),
                        leading: CircleAvatar(
                          child: Text('${ep.number}'),
                        ),
                        title: Text(
                          ep.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text('Temporada ${ep.season}'),
                        trailing: IconButton(
                          icon: Icon(
                            watched
                                ? Icons.check_circle
                                : Icons.radio_button_unchecked,
                            color: watched ? Colors.greenAccent : Colors.grey,
                          ),
                          onPressed: () => _toggleWatched(ep),
                          tooltip: 'Marcar como visto',
                        ),
                      ),
                    );
                  }),
              ],
            ),
    );
  }

  Widget _posterFallback() {
    return Container(
      width: 110,
      height: 160,
      color: Colors.white10,
      child: const Icon(Icons.movie_outlined, size: 36),
    );
  }
}