class StreamSource {
  final String name;
  final String quality;
  final String url;
  final String? infoHash;
  final int fileIdx;
  final Map<String, String> headers;

  StreamSource({
    required this.name,
    this.quality = 'Auto',
    this.url = '',
    this.infoHash,
    this.fileIdx = 0,
    this.headers = const {},
  });

  // detecta si la fuente es un enlace magnet o un hash torrent
  bool get isTorrent =>
      (infoHash != null && infoHash!.isNotEmpty) || url.startsWith('magnet:');

  // convierte enlaces torrent a stream http usando torrserver
  String resolvePlaybackUrl(String torrServerUrl) {
    if (!isTorrent) return url;

    final cleanBase = torrServerUrl.endsWith('/')
        ? torrServerUrl.substring(0, torrServerUrl.length - 1)
        : torrServerUrl;

    final magnetLink = url.startsWith('magnet:')
        ? url
        : 'magnet:?xt=urn:btih:$infoHash';

    return '$cleanBase/stream/video.mkv?link=${Uri.encodeComponent(magnetLink)}&index=$fileIdx&play';
  }
}