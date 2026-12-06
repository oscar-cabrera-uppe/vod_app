class MediaItem {
  final String id;
  final String addonKey;
  final String title;
  final String posterUrl;
  final String description;
  final String mediaType;
  final List<String> genres;
  final String releaseYear;
  final String rating;
  final String format;

  const MediaItem({
    required this.id,
    required this.addonKey,
    required this.title,
    this.posterUrl = '',
    this.description = '',
    this.mediaType = 'series',
    this.genres = const [],
    this.releaseYear = '',
    this.rating = '',
    this.format = '',
  });
}