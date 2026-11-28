class WatchProgress {
  final String mediaId;
  final String addonKey;
  final String title;
  final String posterUrl;
  final int season;
  final int episode;
  final String episodeTitle;
  final int progressSeconds;
  final int durationSeconds;

  WatchProgress({
    required this.mediaId,
    required this.addonKey,
    required this.title,
    this.posterUrl = '',
    this.season = 1,
    required this.episode,
    this.episodeTitle = '',
    this.progressSeconds = 0,
    this.durationSeconds = 0,
  });

  // convierte una fila de watch_history en modelo
  factory WatchProgress.fromJson(Map<String, dynamic> json) {
    return WatchProgress(
      mediaId: json['media_id'] ?? '',
      addonKey: json['addon_key'] ?? '',
      title: json['title'] ?? '',
      posterUrl: json['poster_url'] ?? '',
      season: (json['season'] as num?)?.toInt() ?? 1,
      episode: (json['episode'] as num?)?.toInt() ?? 1,
      episodeTitle: json['episode_title'] ?? '',
      progressSeconds: (json['progress_seconds'] as num?)?.toInt() ?? 0,
      durationSeconds: (json['duration_seconds'] as num?)?.toInt() ?? 0,
    );
  }
}