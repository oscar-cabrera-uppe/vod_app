import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import '../models/episode.dart';
import '../models/media_item.dart';
import '../models/stream_source.dart';
import '../services/addon_engine_service.dart';
import '../services/database_service.dart';

class PlayerScreen extends StatefulWidget {
  final MediaItem item;
  final Episode episode;
  final List<StreamSource> streams;
  final int initialStreamIndex;
  final int startSeconds;

  const PlayerScreen({
    super.key,
    required this.item,
    required this.episode,
    required this.streams,
    this.initialStreamIndex = 0,
    this.startSeconds = 0,
  });

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  final DatabaseService _db = DatabaseService();
  final AddonEngineService _engine = AddonEngineService();

  late final Player _player;
  late final VideoController _videoController;

  StreamSubscription<Duration>? _durationSub;
  StreamSubscription<Tracks>? _tracksSub;
  StreamSubscription<String>? _errorSub;
  Timer? _progressTimer;

  late int _currentStreamIndex;
  bool _isBuffering = true;
  bool _appliedInitialSeek = false;
  bool _markedWatched = false;
  String _errorMessage = '';

  List<AudioTrack> _audioTracks = [];
  List<SubtitleTrack> _subtitleTracks = [];

  @override
  void initState() {
    super.initState();
    _currentStreamIndex = widget.initialStreamIndex;
    _player = Player();
    _videoController = VideoController(_player);

    // escucha pistas disponibles dentro del contenedor mkv
    _tracksSub = _player.stream.tracks.listen((tracks) {
      if (!mounted) return;
      setState(() {
        _audioTracks = tracks.audio
            .where((t) => t.id != 'auto' && t.id != 'no')
            .toList();
        _subtitleTracks = tracks.subtitle
            .where((t) => t.id != 'auto' && t.id != 'no')
            .toList();
      });
    });

    // aplica el salto al segundo guardado en cuanto carga la duracion
    _durationSub = _player.stream.duration.listen((duration) {
      if (duration.inSeconds > 0) {
        if (mounted && _isBuffering) {
          setState(() => _isBuffering = false);
        }
        if (!_appliedInitialSeek &&
            widget.startSeconds > 0 &&
            widget.startSeconds < duration.inSeconds) {
          _appliedInitialSeek = true;
          _player.seek(Duration(seconds: widget.startSeconds));
        }
      }
    });

    _errorSub = _player.stream.error.listen((err) {
      if (err.isNotEmpty && mounted) {
        setState(() {
          _isBuffering = false;
          _errorMessage = err;
        });
      }
    });

    _openCurrentStream();

    _progressTimer = Timer.periodic(
      const Duration(seconds: 10),
      (_) => _syncProgress(),
    );
  }

  Future<void> _openCurrentStream() async {
    setState(() {
      _isBuffering = true;
      _errorMessage = '';
    });

    final stream = widget.streams[_currentStreamIndex];
    final torrUrl = await _engine.getTorrServerUrl();
    final playbackUrl = stream.resolvePlaybackUrl(torrUrl);

    await _player.open(
      Media(
        playbackUrl,
        httpHeaders: stream.headers,
      ),
      play: true,
    );
  }

  Future<void> _syncProgress() async {
    final pos = _player.state.position.inSeconds;
    final dur = _player.state.duration.inSeconds;
    if (pos <= 0) return;

    try {
      await _db.saveWatchProgress(
        item: widget.item,
        season: widget.episode.season,
        episode: widget.episode.number,
        episodeTitle: widget.episode.title,
        progressSeconds: pos,
        durationSeconds: dur,
      );

      if (!_markedWatched && dur > 0 && (pos / dur) >= 0.90) {
        _markedWatched = true;
        await _db.toggleWatchedEpisode(
          mediaId: widget.item.id,
          addonKey: widget.item.addonKey,
          season: widget.episode.season,
          episode: widget.episode.number,
          currentlyWatched: false,
        );
      }
    } catch (_) {
      // evita interrumpir la reproduccion si falla la red
    }
  }

  Future<void> _switchStream(int index) async {
    if (index == _currentStreamIndex) return;
    _appliedInitialSeek = true;
    setState(() => _currentStreamIndex = index);
    await _openCurrentStream();
  }

  @override
  void dispose() {
    _progressTimer?.cancel();
    _syncProgress();
    _durationSub?.cancel();
    _tracksSub?.cancel();
    _errorSub?.cancel();
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currentStream = widget.streams[_currentStreamIndex];

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'T${widget.episode.season} E${widget.episode.number} • ${widget.episode.title}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: ListView(
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Video(controller: _videoController),
                if (_isBuffering && _errorMessage.isEmpty)
                  Container(
                    color: Colors.black54,
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(),
                        if (currentStream.isTorrent) ...[
                          const SizedBox(height: 10),
                          const Text(
                            'Conectando peers vía TorrServer...',
                            style: TextStyle(fontSize: 12),
                          ),
                        ],
                      ],
                    ),
                  ),
                if (_errorMessage.isNotEmpty)
                  Container(
                    color: Colors.black87,
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      currentStream.isTorrent
                          ? 'No se pudo conectar con TorrServer.\nVerifica que TorrServer esté activo.\n($_errorMessage)'
                          : 'Error de reproducción: $_errorMessage',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.redAccent),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.item.title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 4),
                Text(
                  currentStream.quality,
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
                if (_audioTracks.length > 1) ...[
                  const SizedBox(height: 16),
                  Text(
                    'Pista de audio',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    children: _audioTracks.map((track) {
                      final selected = _player.state.track.audio == track;
                      return ChoiceChip(
                        label: Text(track.title ?? track.language ?? 'Audio ${track.id}'),
                        selected: selected,
                        onSelected: (_) {
                          _player.setAudioTrack(track);
                          setState(() {});
                        },
                      );
                    }).toList(),
                  ),
                ],
                if (_subtitleTracks.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    'Subtítulos',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('Desactivados'),
                        selected: _player.state.track.subtitle == SubtitleTrack.no(),
                        onSelected: (_) {
                          _player.setSubtitleTrack(SubtitleTrack.no());
                          setState(() {});
                        },
                      ),
                      ..._subtitleTracks.map((track) {
                        final selected = _player.state.track.subtitle == track;
                        return ChoiceChip(
                          label: Text(track.title ?? track.language ?? 'Sub ${track.id}'),
                          selected: selected,
                          onSelected: (_) {
                            _player.setSubtitleTrack(track);
                            setState(() {});
                          },
                        );
                      }),
                    ],
                  ),
                ],
                if (widget.streams.length > 1) ...[
                  const SizedBox(height: 20),
                  Text(
                    'Fuentes / Torrents disponibles',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  ...widget.streams.asMap().entries.map((entry) {
                    final idx = entry.key;
                    final s = entry.value;
                    return Card(
                      child: ListTile(
                        dense: true,
                        leading: Icon(
                          s.isTorrent ? Icons.downloading : Icons.play_arrow,
                          color: idx == _currentStreamIndex
                              ? Colors.lightBlueAccent
                              : null,
                        ),
                        title: Text(s.name),
                        subtitle: Text(
                          s.quality,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        selected: idx == _currentStreamIndex,
                        onTap: () => _switchStream(idx),
                      ),
                    );
                  }),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}