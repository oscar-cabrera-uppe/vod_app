import 'package:flutter/material.dart';
import '../models/episode.dart';
import '../models/media_item.dart';
import '../models/stream_source.dart';
import '../services/addon_engine_service.dart';
import '../services/database_service.dart';
import '../services/settings_service.dart';
import '../widgets/app_scaffold.dart';
import 'player_screen.dart';
import '../services/floating_player_service.dart';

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
  bool _isInWatchlist = false;
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadDetails();
  }

  Future<void> _loadDetails() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final results = await Future.wait([
        _engine.getEpisodes(widget.item),
        _db.isInWatchlist(widget.item.id, widget.item.addonKey),
        _db.getWatchedEpisodes(widget.item.id, widget.item.addonKey),
      ]);

      if (mounted) {
        setState(() {
          _episodes = results[0] as List<Episode>;
          _isInWatchlist = results[1] as bool;
          _watchedKeys = results[2] as Set<String>;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString().replaceFirst('Exception: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _toggleWatchlist() async {
    SettingsService.lightHaptic();
    final added = await _db.toggleWatchlist(widget.item);
    if (mounted) {
      setState(() => _isInWatchlist = added);
    }
  }

  Future<void> _toggleEpisodeWatched(Episode ep) async {
    SettingsService.lightHaptic();
    final key = '${ep.season}:${ep.number}';
    final isCurrentlyWatched = _watchedKeys.contains(key);

    await _db.toggleWatchedEpisode(
      mediaId: widget.item.id,
      addonKey: widget.item.addonKey,
      season: ep.season,
      episode: ep.number,
      currentlyWatched: isCurrentlyWatched,
    );

    if (mounted) {
      setState(() {
        if (isCurrentlyWatched) {
          _watchedKeys.remove(key);
        } else {
          _watchedKeys.add(key);
        }
      });
    }
  }

  Future<void> _selectStreamAndPlay(Episode ep) async {
    SettingsService.lightHaptic();
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );

    List<StreamSource> streams = [];
    try {
      streams = await _engine.getStreams(widget.item, ep);
    } finally {
      if (mounted) Navigator.pop(context);
    }

    if (!mounted) return;

    if (streams.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se encontraron enlaces de video para este episodio.'),
        ),
      );
      return;
    }

    if (streams.length == 1) {
      _openPlayer(ep, streams.first, streams);
      return;
    }

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Selecciona una fuente (${streams.length})',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: streams.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, index) {
                      final source = streams[index];
                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                        leading: Icon(
                          source.isTorrent
                              ? Icons.downloading_rounded
                              : Icons.play_circle_outline,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        title: Text(
                          source.name,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              source.quality,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (source.seeders != null ||
                                source.peers != null ||
                                source.size != null) ...[
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  if (source.seeders != null)
                                    _statChip(
                                      icon: Icons.upload_rounded,
                                      label: '${source.seeders} seeds',
                                      color: Colors.greenAccent,
                                    ),
                                  if (source.peers != null)
                                    _statChip(
                                      icon: Icons.people_outline_rounded,
                                      label: '${source.peers} peers',
                                      color: Colors.lightBlueAccent,
                                    ),
                                  if (source.size != null)
                                    _statChip(
                                      icon: Icons.sd_storage_outlined,
                                      label: source.size!,
                                      color: Colors.white70,
                                    ),
                                ],
                              ),
                            ],
                          ],
                        ),
                        onTap: () {
                          SettingsService.lightHaptic();
                          Navigator.pop(ctx);
                          _openPlayer(ep, source, streams);
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _statChip({
    required IconData icon,
    required String label,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openPlayer(
    Episode ep,
    StreamSource source,
    List<StreamSource> availableSources,
  ) async {
    await FloatingPlayerService.closeAndDispose();
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PlayerScreen(
          item: widget.item,
          episode: ep,
          source: source,
          availableSources: availableSources,
        ),
      ),
    );
    _loadDetails();
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;

    return AppBackgroundScaffold(
      appBar: AppBar(
        title: Text(widget.item.title),
        actions: [
          IconButton(
            onPressed: _toggleWatchlist,
            icon: Icon(
              _isInWatchlist ? Icons.bookmark : Icons.bookmark_border,
              color: _isInWatchlist ? accent : null,
            ),
            tooltip: _isInWatchlist
                ? 'Quitar de Ver después'
                : 'Guardar en Ver después',
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _errorMessage != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _errorMessage!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.redAccent),
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: widget.item.posterUrl.isNotEmpty
                              ? Image.network(
                                  widget.item.posterUrl,
                                  width: 112,
                                  height: 162,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => _posterFallback(),
                                )
                              : _posterFallback(),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.item.title,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleLarge
                                    ?.copyWith(fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                widget.item.description.isNotEmpty
                                    ? widget.item.description
                                    : 'Sin descripción disponible.',
                                maxLines: 6,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white70,
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    Text(
                      'Episodios (${_episodes.length})',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    const SizedBox(height: 10),
                    if (_episodes.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 32),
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
                          margin: const EdgeInsets.only(bottom: 10),
                          child: ListTile(
                            leading: CircleAvatar(
                              backgroundColor: watched
                                  ? Colors.green.withValues(alpha: 0.25)
                                  : accent.withValues(alpha: 0.22),
                              child: Text(
                                '${ep.number}',
                                style: TextStyle(
                                  color: watched ? Colors.greenAccent : accent,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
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
                                color: watched
                                    ? Colors.greenAccent
                                    : Colors.white54,
                              ),
                              onPressed: () => _toggleEpisodeWatched(ep),
                              tooltip: 'Marcar como visto',
                            ),
                            onTap: () => _selectStreamAndPlay(ep),
                          ),
                        );
                      }),
                  ],
                ),
    );
  }

  Widget _posterFallback() {
    return Container(
      width: 112,
      height: 162,
      color: Colors.white10,
      child: const Icon(Icons.movie_outlined, size: 40),
    );
  }
}