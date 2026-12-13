import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import '../models/episode.dart';
import '../models/media_item.dart';
import '../models/stream_source.dart';
import '../services/addon_engine_service.dart';
import '../services/database_service.dart';
import '../services/floating_player_service.dart';
import '../services/settings_service.dart';

typedef DataMap = Map<String, dynamic>;

class PlayerScreen extends StatefulWidget {
  final MediaItem item;
  final Episode episode;
  final StreamSource source;
  final List<StreamSource> availableSources;
  final int startSeconds;
  final bool resumeFromFloating;

  const PlayerScreen({
    super.key,
    required this.item,
    required this.episode,
    required this.source,
    this.availableSources = const [],
    this.startSeconds = 0,
    this.resumeFromFloating = false,
  });

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  final AddonEngineService _engine = AddonEngineService();
  final DatabaseService _db = DatabaseService();

  late final Player _player;
  late final VideoController _controller;
  late StreamSource _currentSource;
  List<StreamSource> _sources = [];
  int _targetStartSeconds = 0;

  bool _isPreparing = true;
  String _loadingStatus = 'Conectando stream y cargando búfer...';
  String? _errorMessage;
  bool _initialSeekDone = false;
  bool _autoTracksApplied = false;
  bool _handedOffToFloating = false;
  double _playbackRate = 1.0;

  int? _liveSeeders;
  int? _livePeers;
  String _downloadSpeed = '';
  String? _activeTorrHash;
  String? _activeTorrBaseUrl;

  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Tracks>? _tracksSub;
  StreamSubscription<String>? _errorSub;
  Timer? _syncTimer;
  Timer? _statsTimer;

  static const List<String> _publicTrackers = [
    'udp://tracker.opentrackr.org:1337/announce',
    'udp://open.stealth.si:80/announce',
    'udp://tracker.torrent.eu.org:451/announce',
    'udp://tracker.bittor.pw:1337/announce',
    'http://nyaa.tracker.wf:7777/announce',
  ];

  @override
  void initState() {
    super.initState();
    // activamos pantalla completa y permitimos giro libre en vertical y horizontal
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations([]);

    if (widget.resumeFromFloating) {
      final session = FloatingPlayerService.takeSessionForExpand();
      if (session != null) {
        _player = session.player;
        _controller = session.controller;
        _currentSource = session.source;
        _sources = List.of(session.availableSources);
        _liveSeeders = _currentSource.seeders;
        _livePeers = _currentSource.peers;
        _isPreparing = false;
        _attachListeners();
        return;
      }
    }

    _currentSource = widget.source;
    _sources = List.of(widget.availableSources);
    _targetStartSeconds = widget.startSeconds;
    _liveSeeders = _currentSource.seeders;
    _livePeers = _currentSource.peers;

    _player = Player();
    _controller = VideoController(_player);
    _attachListeners();
    _openCurrentSource();
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    _statsTimer?.cancel();
    _posSub?.cancel();
    _tracksSub?.cancel();
    _errorSub?.cancel();

    if (!_handedOffToFloating) {
      _saveCurrentProgress();
      _player.dispose();
    }

    // restauramos barras del sistema manteniendo la rotacion libre
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations([]);
    super.dispose();
  }

  void _attachListeners() {
    _errorSub = _player.stream.error.listen((err) {
      if (err.trim().isEmpty || !mounted) return;
      setState(() {
        _isPreparing = false;
        _errorMessage = 'Error de reproducción: $err';
      });
    });

    _tracksSub = _player.stream.tracks.listen((tracks) {
      if (_autoTracksApplied) return;
      if (tracks.audio.length <= 1 && tracks.subtitle.length <= 1) return;
      _autoTracksApplied = true;
      _applyPreferredTracks(tracks);
    });

    _posSub = _player.stream.position.listen((pos) {
      if (!_initialSeekDone && _targetStartSeconds > 5 && pos.inSeconds >= 1) {
        _initialSeekDone = true;
        _player.seek(Duration(seconds: _targetStartSeconds));
      }
    });

    _syncTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _saveCurrentProgress(),
    );
  }

  // minimizamos a ventana flotante al retroceder si esta activada
  void _handleBackNavigation() {
    SettingsService.lightHaptic();
    if (SettingsService.current.enableFloatingPlayer &&
        !_isPreparing &&
        _errorMessage == null) {
      _saveCurrentProgress();
      _handedOffToFloating = true;
      FloatingPlayerService.minimize(
        context: context,
        player: _player,
        controller: _controller,
        item: widget.item,
        episode: widget.episode,
        source: _currentSource,
        availableSources: _sources,
      );
    }
    Navigator.of(context).pop();
  }

  // giramos la pantalla manualmente y devolvemos el control al sensor
  Future<void> _toggleOrientation() async {
    SettingsService.lightHaptic();
    final isLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;

    await SystemChrome.setPreferredOrientations(
      isLandscape
          ? [DeviceOrientation.portraitUp]
          : [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight],
    );

    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) {
        SystemChrome.setPreferredOrientations([]);
      }
    });
  }

  String _extractQualityBadge(StreamSource src) {
    final text = '${src.quality} ${src.name}'.toLowerCase();
    if (text.contains('2160') || text.contains('4k')) return '4K';
    if (text.contains('1080')) return '1080p';
    if (text.contains('720')) return '720p';
    if (text.contains('480')) return '480p';
    if (text.contains('hls')) return 'HLS';
    return 'Calidad';
  }

  // mostramos resoluciones internas y fuentes alternativas del episodio
  Future<void> _showQualitySelector() async {
    SettingsService.lightHaptic();

    if (_sources.isEmpty) {
      try {
        final fetched = await _engine.getStreams(widget.item, widget.episode);
        if (mounted && fetched.isNotEmpty) {
          setState(() => _sources = fetched);
        }
      } catch (_) {}
    }

    if (!mounted) return;
    final videoTracks = _player.state.tracks.video
        .where((v) => v.id != 'no' && v.id != 'auto')
        .toList();
    final currentVideoTrack = _player.state.track.video;

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF141417),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: ListView(
              shrinkWrap: true,
              children: [
                if (videoTracks.length > 1) ...[
                  const Text(
                    'Resolución del stream',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  ...videoTracks.map((vt) {
                    final resLabel = (vt.w != null && vt.h != null)
                        ? '${vt.w}x${vt.h}'
                        : (vt.title ?? 'Pista ${vt.id}');
                    return ListTile(
                      dense: true,
                      leading: Icon(
                        vt == currentVideoTrack
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      title: Text(resLabel),
                      onTap: () {
                        SettingsService.lightHaptic();
                        _player.setVideoTrack(vt);
                        Navigator.pop(ctx);
                      },
                    );
                  }),
                  const Divider(height: 24),
                ],
                Text(
                  'Cambiar fuente / calidad (${_sources.length})',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                if (_sources.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'No hay otras fuentes disponibles para este episodio.',
                      style: TextStyle(color: Colors.white60),
                    ),
                  )
                else
                  ..._sources.map((src) {
                    final isCurrent = src.url == _currentSource.url &&
                        src.infoHash == _currentSource.infoHash &&
                        src.quality == _currentSource.quality;

                    return ListTile(
                      dense: true,
                      leading: Icon(
                        isCurrent
                            ? Icons.check_circle
                            : (src.isTorrent
                                ? Icons.downloading_rounded
                                : Icons.play_circle_outline),
                        color: isCurrent
                            ? Colors.greenAccent
                            : Theme.of(context).colorScheme.primary,
                      ),
                      title: Text(
                        src.name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        [
                          src.quality,
                          if (src.seeders != null) '${src.seeders} seeds',
                          if (src.size != null) src.size!,
                        ].join(' • '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: isCurrent
                          ? () => Navigator.pop(ctx)
                          : () {
                              SettingsService.lightHaptic();
                              Navigator.pop(ctx);
                              _switchStreamSource(src);
                            },
                    );
                  }),
              ],
            ),
          ),
        );
      },
    );
  }

  // cambiamos a otra fuente manteniendo el segundo de reproduccion actual
  Future<void> _switchStreamSource(StreamSource nextSource) async {
    final currentSec = _player.state.position.inSeconds;
    _statsTimer?.cancel();

    setState(() {
      _currentSource = nextSource;
      _targetStartSeconds = currentSec;
      _initialSeekDone = false;
      _autoTracksApplied = false;
      _isPreparing = true;
      _errorMessage = null;
      _loadingStatus = 'Cambiando calidad y reconectando...';
      _liveSeeders = nextSource.seeders;
      _livePeers = nextSource.peers;
      _downloadSpeed = '';
    });

    await _openCurrentSource();
  }

  String _buildMagnetWithTrackers() {
    var link = _currentSource.url.trim();
    if (link.isEmpty && (_currentSource.infoHash ?? '').isNotEmpty) {
      link = 'magnet:?xt=urn:btih:${_currentSource.infoHash!.trim()}';
    }
    if (link.startsWith('magnet:') && !link.contains('&tr=')) {
      final trackers = _publicTrackers
          .map((t) => '&tr=${Uri.encodeComponent(t)}')
          .join();
      link = '$link$trackers';
    }
    return link;
  }

  String _formatSpeed(num bytesPerSec) {
    if (bytesPerSec <= 0) return '';
    if (bytesPerSec >= 1024 * 1024) {
      return '${(bytesPerSec / (1024 * 1024)).toStringAsFixed(1)} MB/s';
    }
    return '${(bytesPerSec / 1024).round()} KB/s';
  }

  Future<DataMap?> _fetchTorrServerStats(
    String baseUrl,
    String hash,
  ) async {
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/torrents'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'action': 'get', 'hash': hash}),
          )
          .timeout(const Duration(seconds: 3));

      if (res.statusCode == 200 && res.body.isNotEmpty) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map) {
          final info = DataMap.from(decoded);
          final connSeeds = (info['connected_seeders'] as num?)?.toInt() ?? 0;
          final activePeers = (info['active_peers'] as num?)?.toInt() ?? 0;
          final totalPeers = (info['total_peers'] as num?)?.toInt() ?? 0;
          final speed = (info['download_speed'] as num?) ?? 0;

          if (mounted) {
            setState(() {
              if (connSeeds > 0 || _currentSource.seeders == null) {
                _liveSeeders = connSeeds;
              }
              final currentPeers =
                  activePeers > 0 ? activePeers : totalPeers;
              if (currentPeers > 0 || _currentSource.peers == null) {
                _livePeers = currentPeers;
              }
              _downloadSpeed = _formatSpeed(speed);
            });
          }
          return info;
        }
      }
    } catch (_) {}
    return null;
  }

  Future<String> _resolveTorrServerStreamUrl() async {
    final torrBase = await _engine.getTorrServerUrl();
    final cleanBase = torrBase.endsWith('/')
        ? torrBase.substring(0, torrBase.length - 1)
        : torrBase;

    final magnet = _buildMagnetWithTrackers();
    if (magnet.isEmpty) {
      throw Exception('El torrent no contiene un enlace magnet o hash válido.');
    }

    if (mounted) {
      setState(() => _loadingStatus = 'Enviando torrent a TorrServer...');
    }

    final addRes = await http
        .post(
          Uri.parse('$cleanBase/torrents'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'action': 'add',
            'link': magnet,
            'title': '${widget.item.title} - Ep ${widget.episode.number}',
            'save_to_db': SettingsService.current.torrUseDiskCache,
          }),
        )
        .timeout(const Duration(seconds: 6));

    if (addRes.statusCode != 200) {
      throw Exception('TorrServer respondió HTTP ${addRes.statusCode}');
    }

    final addedData = jsonDecode(addRes.body);
    final hash = (addedData is Map ? addedData['hash']?.toString() : null) ??
        (_currentSource.infoHash ?? '');

    if (hash.isEmpty) {
      final fallbackIdx =
          _currentSource.fileIdx > 0 ? _currentSource.fileIdx : 1;
      return '$cleanBase/stream?link=${Uri.encodeComponent(magnet)}&index=$fallbackIdx&play';
    }

    _activeTorrBaseUrl = cleanBase;
    _activeTorrHash = hash;

    if (mounted) {
      setState(() => _loadingStatus = 'Buscando peers y metadatos...');
    }

    int selectedFileId =
        _currentSource.fileIdx > 0 ? _currentSource.fileIdx : 1;
    for (int i = 0; i < 8; i++) {
      await Future.delayed(const Duration(seconds: 1));
      final info = await _fetchTorrServerStats(cleanBase, hash);
      if (info != null && info['file_stats'] is List) {
        final files = (info['file_stats'] as List).whereType().toList();
        if (files.isNotEmpty) {
          selectedFileId = _pickBestVideoFileId(files);
          break;
        }
      }
    }

    _statsTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (_activeTorrBaseUrl != null && _activeTorrHash != null) {
        _fetchTorrServerStats(_activeTorrBaseUrl!, _activeTorrHash!);
      }
    });

    return '$cleanBase/stream?link=${Uri.encodeComponent(hash)}&index=$selectedFileId&play';
  }

  int _pickBestVideoFileId(List files) {
    final videoExts = ['.mkv', '.mp4', '.avi', '.webm'];
    final videos = files.where((f) {
      final path = (f['path'] ?? '').toString().toLowerCase();
      return videoExts.any((ext) => path.endsWith(ext));
    }).toList();

    final candidates = videos.isNotEmpty ? videos : files;
    final epNum = widget.episode.number;
    final padded = epNum.toString().padLeft(2, '0');
    final epRegex = RegExp('(?:^|[^0-9])0?$epNum(?:[^0-9]|\$)');

    for (final f in candidates) {
      final path = (f['path'] ?? '').toString();
      if (path.contains(' $padded ') ||
          path.contains('E$padded') ||
          path.contains(' - $padded') ||
          epRegex.hasMatch(path)) {
        return (f['id'] as num?)?.toInt() ?? 1;
      }
    }

    candidates.sort((a, b) {
      final lenA = (a['length'] as num?)?.toInt() ?? 0;
      final lenB = (b['length'] as num?)?.toInt() ?? 0;
      return lenB.compareTo(lenA);
    });

    return (candidates.first['id'] as num?)?.toInt() ?? 1;
  }

  Future<void> _openCurrentSource() async {
    try {
      String playableUrl = _currentSource.url;

      if (_currentSource.isTorrent) {
        playableUrl = await _resolveTorrServerStreamUrl();
      }

      if (playableUrl.isEmpty) {
        throw Exception('No se obtuvo una URL válida para reproducir.');
      }

      await _player.open(
        Media(
          playableUrl,
          httpHeaders: _currentSource.headers.isNotEmpty
              ? _currentSource.headers
              : null,
        ),
      );

      if (mounted) {
        setState(() => _isPreparing = false);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isPreparing = false;
          _errorMessage = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  void _applyPreferredTracks(Tracks tracks) {
    final pref = SettingsService.current.preferredLanguage.toLowerCase();
    final aliases = _languageAliases(pref);

    for (final audio in tracks.audio) {
      final lang = (audio.language ?? '').toLowerCase();
      final title = (audio.title ?? '').toLowerCase();
      if (aliases.any((a) => lang.contains(a) || title.contains(a))) {
        _player.setAudioTrack(audio);
        break;
      }
    }

    for (final sub in tracks.subtitle) {
      if (sub.id == 'no' || sub.id == 'auto') continue;
      final lang = (sub.language ?? '').toLowerCase();
      final title = (sub.title ?? '').toLowerCase();
      if (aliases.any((a) => lang.contains(a) || title.contains(a))) {
        _player.setSubtitleTrack(sub);
        break;
      }
    }
  }

  List<String> _languageAliases(String code) {
    switch (code) {
      case 'es':
        return ['es', 'spa', 'spanish', 'español', 'latino', 'castellano'];
      case 'en':
        return ['en', 'eng', 'english', 'inglés'];
      case 'ja':
        return ['ja', 'jpn', 'japanese', 'japonés'];
      default:
        return [code];
    }
  }

  Future<void> _saveCurrentProgress() async {
    final pos = _player.state.position.inSeconds;
    final dur = _player.state.duration.inSeconds;
    if (pos <= 5 || dur <= 0) return;

    try {
      await _db.saveWatchProgress(
        item: widget.item,
        season: widget.episode.season,
        episode: widget.episode.number,
        episodeTitle: widget.episode.title,
        progressSeconds: pos,
        durationSeconds: dur,
      );
    } catch (_) {}
  }

  void _seekRelative(int deltaSeconds) {
    SettingsService.lightHaptic();
    final current = _player.state.position;
    final total = _player.state.duration;
    var target = current + Duration(seconds: deltaSeconds);
    if (target < Duration.zero) target = Duration.zero;
    if (total > Duration.zero && target > total) target = total;
    _player.seek(target);
  }

  void _cyclePlaybackSpeed() {
    SettingsService.lightHaptic();
    const rates = [1.0, 1.25, 1.5, 2.0];
    final nextIndex = (rates.indexOf(_playbackRate) + 1) % rates.length;
    setState(() => _playbackRate = rates[nextIndex]);
    _player.setRate(_playbackRate);
  }

  void _showTrackSelector() {
    SettingsService.lightHaptic();
    final tracks = _player.state.tracks;
    final currentAudio = _player.state.track.audio;
    final currentSub = _player.state.track.subtitle;

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF141417),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: ListView(
              shrinkWrap: true,
              children: [
                const Text(
                  'Pistas de audio',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                ...tracks.audio.map((audio) {
                  final label = [
                    if (audio.title != null && audio.title!.isNotEmpty)
                      audio.title,
                    if (audio.language != null && audio.language!.isNotEmpty)
                      '(${audio.language})',
                  ].join(' ');

                  return ListTile(
                    dense: true,
                    leading: Icon(
                      audio == currentAudio
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    title: Text(
                      label.isEmpty ? 'Pista ${audio.id}' : label,
                    ),
                    onTap: () {
                      SettingsService.lightHaptic();
                      _player.setAudioTrack(audio);
                      Navigator.pop(ctx);
                    },
                  );
                }),
                const Divider(height: 24),
                const Text(
                  'Subtítulos',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                ...tracks.subtitle.map((sub) {
                  final label = [
                    if (sub.title != null && sub.title!.isNotEmpty) sub.title,
                    if (sub.language != null && sub.language!.isNotEmpty)
                      '(${sub.language})',
                  ].join(' ');

                  return ListTile(
                    dense: true,
                    leading: Icon(
                      sub == currentSub
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    title: Text(
                      sub.id == 'no'
                          ? 'Desactivados'
                          : (label.isEmpty ? 'Subtítulo ${sub.id}' : label),
                    ),
                    onTap: () {
                      SettingsService.lightHaptic();
                      _player.setSubtitleTrack(sub);
                      Navigator.pop(ctx);
                    },
                  );
                }),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTorrentStatsBadge({required bool showSpeed}) {
    if (!_currentSource.isTorrent) return const SizedBox.shrink();
    if (_liveSeeders == null && _livePeers == null) {
      return const SizedBox.shrink();
    }

    return Container(
      margin: const EdgeInsets.only(right: 4),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.black54,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_liveSeeders != null) ...[
            const Icon(
              Icons.upload_rounded,
              size: 13,
              color: Colors.greenAccent,
            ),
            const SizedBox(width: 2),
            Text(
              '$_liveSeeders',
              style: const TextStyle(
                color: Colors.greenAccent,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (_liveSeeders != null && _livePeers != null)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                '•',
                style: TextStyle(color: Colors.white38, fontSize: 11),
              ),
            ),
          if (_livePeers != null) ...[
            const Icon(
              Icons.people_outline_rounded,
              size: 13,
              color: Colors.lightBlueAccent,
            ),
            const SizedBox(width: 2),
            Text(
              '$_livePeers',
              style: const TextStyle(
                color: Colors.lightBlueAccent,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (showSpeed && _downloadSpeed.isNotEmpty) ...[
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                '•',
                style: TextStyle(color: Colors.white38, fontSize: 11),
              ),
            ),
            Text(
              _downloadSpeed,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 11,
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.current;
    final isLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleBackNavigation();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            if (_isPreparing)
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: 14),
                    Text(
                      _loadingStatus,
                      style: const TextStyle(color: Colors.white70),
                    ),
                    if (_currentSource.isTorrent &&
                        (_liveSeeders != null || _livePeers != null)) ...[
                      const SizedBox(height: 12),
                      _buildTorrentStatsBadge(showSpeed: true),
                    ],
                  ],
                ),
              )
            else if (_errorMessage != null)
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.error_outline,
                        color: Colors.redAccent,
                        size: 46,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _errorMessage!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white),
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: () {
                          SettingsService.lightHaptic();
                          Navigator.pop(context);
                        },
                        child: const Text('Volver'),
                      ),
                    ],
                  ),
                ),
              )
            else
              Stack(
                children: [
                  Video(
                    controller: _controller,
                    fit: BoxFit.contain,
                    subtitleViewConfiguration: SubtitleViewConfiguration(
                      style: TextStyle(
                        height: 1.35,
                        fontSize: settings.subtitleFontSize,
                        color: settings.subtitleColor,
                        fontWeight: FontWeight.w600,
                        backgroundColor: const Color(0x88000000),
                      ),
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 34),
                    ),
                  ),
                  Positioned.fill(
                    top: 64,
                    bottom: 74,
                    child: Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onDoubleTap: () => _seekRelative(-10),
                          ),
                        ),
                        const Spacer(),
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onDoubleTap: () => _seekRelative(10),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            // barra superior adaptable a vertical y horizontal
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.black87, Colors.transparent],
                  ),
                ),
                child: SafeArea(
                  bottom: false,
                  child: Row(
                    children: [
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.arrow_back, color: Colors.white),
                        onPressed: _handleBackNavigation,
                      ),
                      Expanded(
                        child: Text(
                          '${widget.item.title} • Ep ${widget.episode.number}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (!_isPreparing && _errorMessage == null) ...[
                        _buildTorrentStatsBadge(showSpeed: isLandscape),
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            minimumSize: Size.zero,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 4,
                            ),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: _showQualitySelector,
                          icon: const Icon(
                            Icons.high_quality_outlined,
                            size: 17,
                            color: Colors.white,
                          ),
                          label: Text(
                            _extractQualityBadge(_currentSource),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        TextButton(
                          style: TextButton.styleFrom(
                            minimumSize: Size.zero,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 4,
                            ),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: _cyclePlaybackSpeed,
                          child: Text(
                            '${_playbackRate}x',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(
                            Icons.screen_rotation_outlined,
                            size: 20,
                            color: Colors.white,
                          ),
                          tooltip: 'Girar pantalla',
                          onPressed: _toggleOrientation,
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(
                            Icons.subtitles_outlined,
                            size: 20,
                            color: Colors.white,
                          ),
                          tooltip: 'Audio y subtítulos',
                          onPressed: _showTrackSelector,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}