class StreamSource {
  final String name;
  final String quality;
  final String url;
  final Map<String, String> headers;

  StreamSource({
    required this.name,
    this.quality = 'Auto',
    required this.url,
    this.headers = const {},
  });
}