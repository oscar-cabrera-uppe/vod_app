class MediaItem {
  final String id;
  final String addonKey;
  final String title;
  final String posterUrl;
  final String description;
  final String mediaType;

  MediaItem({
    required this.id,
    required this.addonKey,
    required this.title,
    this.posterUrl = '',
    this.description = '',
    this.mediaType = 'anime',
  });
}