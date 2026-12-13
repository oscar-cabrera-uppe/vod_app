import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import '../models/episode.dart';
import '../models/media_item.dart';
import '../models/stream_source.dart';
import '../screens/player_screen.dart';
import 'database_service.dart';
import 'settings_service.dart';

class FloatingPlayerSession {
  final Player player;
  final VideoController controller;
  final MediaItem item;
  final Episode episode;
  final StreamSource source;
  final List<StreamSource> availableSources;

  const FloatingPlayerSession({
    required this.player,
    required this.controller,
    required this.item,
    required this.episode,
    required this.source,
    required this.availableSources,
  });
}

class FloatingPlayerService {
  static FloatingPlayerSession? activeSession;
  static OverlayEntry? _overlayEntry;
  static Offset _offset = const Offset(16, 92);

  static bool get hasActiveSession => activeSession != null;

  // minimizamos el reproductor activo en una ventana flotante sobre la app
  static void minimize({
    required BuildContext context,
    required Player player,
    required VideoController controller,
    required MediaItem item,
    required Episode episode,
    required StreamSource source,
    required List<StreamSource> availableSources,
  }) {
    _removeOverlayOnly();

    activeSession = FloatingPlayerSession(
      player: player,
      controller: controller,
      item: item,
      episode: episode,
      source: source,
      availableSources: availableSources,
    );

    final overlay = Overlay.of(context, rootOverlay: true);
    _overlayEntry = OverlayEntry(
      builder: (_) => _FloatingMiniPlayerWidget(
        initialOffset: _offset,
        onPositionChanged: (next) => _offset = next,
      ),
    );
    overlay.insert(_overlayEntry!);
  }

  // retiramos la capa flotante sin cerrar el video para volver a pantalla completa
  static FloatingPlayerSession? takeSessionForExpand() {
    _removeOverlayOnly();
    final session = activeSession;
    activeSession = null;
    return session;
  }

  // guardamos el avance, detenemos el video y cerramos la ventana flotante
  static Future<void> closeAndDispose() async {
    _removeOverlayOnly();
    final session = activeSession;
    activeSession = null;
    if (session == null) return;

    final pos = session.player.state.position.inSeconds;
    final dur = session.player.state.duration.inSeconds;
    if (pos > 5 && dur > 0) {
      try {
        await DatabaseService().saveWatchProgress(
          item: session.item,
          season: session.episode.season,
          episode: session.episode.number,
          episodeTitle: session.episode.title,
          progressSeconds: pos,
          durationSeconds: dur,
        );
      } catch (_) {}
    }

    await session.player.dispose();
  }

  static void _removeOverlayOnly() {
    _overlayEntry?.remove();
    _overlayEntry = null;
  }
}

class _FloatingMiniPlayerWidget extends StatefulWidget {
  final Offset initialOffset;
  final ValueChanged<Offset> onPositionChanged;

  const _FloatingMiniPlayerWidget({
    required this.initialOffset,
    required this.onPositionChanged,
  });

  @override
  State<_FloatingMiniPlayerWidget> createState() =>
      _FloatingMiniPlayerWidgetState();
}

class _FloatingMiniPlayerWidgetState extends State<_FloatingMiniPlayerWidget> {
  late Offset _position;

  @override
  void initState() {
    super.initState();
    _position = widget.initialOffset;
  }

  void _expandPlayer() {
    final session = FloatingPlayerService.activeSession;
    if (session == null) return;
    SettingsService.lightHaptic();

    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute(
        builder: (_) => PlayerScreen(
          item: session.item,
          episode: session.episode,
          source: session.source,
          availableSources: session.availableSources,
          resumeFromFloating: true,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = FloatingPlayerService.activeSession;
    if (session == null) return const SizedBox.shrink();

    // recalculamos los limites de pantalla al girar entre vertical y horizontal
    final screen = MediaQuery.sizeOf(context);
    const width = 216.0;
    const height = 122.0;

    final maxRight = (screen.width - width - 8.0).clamp(8.0, double.infinity);
    final maxBottom =
        (screen.height - height - 40.0).clamp(16.0, double.infinity);

    final right = _position.dx.clamp(8.0, maxRight);
    final bottom = _position.dy.clamp(16.0, maxBottom);
    final accent = Theme.of(context).colorScheme.primary;

    return Positioned(
      right: right,
      bottom: bottom,
      child: GestureDetector(
        onPanUpdate: (details) {
          setState(() {
            _position = Offset(
              (right - details.delta.dx).clamp(8.0, maxRight),
              (bottom - details.delta.dy).clamp(16.0, maxBottom),
            );
          });
          widget.onPositionChanged(_position);
        },
        onTap: _expandPlayer,
        child: Material(
          elevation: 12,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          color: Colors.black,
          child: Container(
            width: width,
            height: height,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: accent.withValues(alpha: 0.75),
                width: 1.5,
              ),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                IgnorePointer(
                  child: Video(
                    controller: session.controller,
                    fit: BoxFit.contain,
                    controls: NoVideoControls,
                  ),
                ),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.black87, Colors.transparent],
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Ep ${session.episode.number} • ${session.item.title}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        GestureDetector(
                          onTap: () {
                            SettingsService.lightHaptic();
                            FloatingPlayerService.closeAndDispose();
                          },
                          child: const Padding(
                            padding: EdgeInsets.all(2),
                            child: Icon(
                              Icons.close_rounded,
                              size: 18,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      StreamBuilder<bool>(
                        stream: session.player.stream.playing,
                        initialData: session.player.state.playing,
                        builder: (context, snapshot) {
                          final isPlaying = snapshot.data ?? false;
                          return IconButton(
                            style: IconButton.styleFrom(
                              backgroundColor: Colors.black54,
                            ),
                            icon: Icon(
                              isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              color: Colors.white,
                            ),
                            onPressed: () {
                              SettingsService.lightHaptic();
                              session.player.playOrPause();
                            },
                          );
                        },
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.black54,
                        ),
                        icon: const Icon(
                          Icons.open_in_full_rounded,
                          size: 18,
                          color: Colors.white,
                        ),
                        onPressed: _expandPlayer,
                      ),
                    ],
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: StreamBuilder<Duration>(
                    stream: session.player.stream.position,
                    initialData: session.player.state.position,
                    builder: (context, snapshot) {
                      final pos = (snapshot.data ?? Duration.zero).inSeconds;
                      final dur = session.player.state.duration.inSeconds;
                      final ratio =
                          dur > 0 ? (pos / dur).clamp(0.0, 1.0) : 0.0;
                      return LinearProgressIndicator(
                        value: ratio,
                        minHeight: 3,
                        backgroundColor: Colors.white24,
                        color: accent,
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}