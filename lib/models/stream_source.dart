class StreamSource {
  final String name;
  final String quality;
  final String url;
  final String? infoHash;
  final int fileIdx;
  final Map<String, String> headers;
  final int? seeders;
  final int? peers;
  final String? size;

  const StreamSource({
    required this.name,
    required this.quality,
    this.url = '',
    this.infoHash,
    this.fileIdx = 0,
    this.headers = const {},
    this.seeders,
    this.peers,
    this.size,
  });

  bool get isTorrent =>
      (infoHash != null && infoHash!.trim().isNotEmpty) ||
      url.trim().startsWith('magnet:');
}