class Episode {
  final String id;
  final int season;
  final int number;
  final String title;
  final String thumbnailUrl;

  Episode({
    required this.id,
    this.season = 1,
    required this.number,
    required this.title,
    this.thumbnailUrl = '',
  });
}