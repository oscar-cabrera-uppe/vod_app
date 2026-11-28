import '../core/supabase_config.dart';
import '../models/media_item.dart';
import '../models/watch_progress.dart';

class DatabaseService {
  final _client = SupabaseConfig.client;

  String get _userId {
    final id = _client.auth.currentUser?.id;
    if (id == null) throw Exception('Sesión no iniciada');
    return id;
  }

  // obtiene la lista de ver despues
  Future<List<MediaItem>> getWatchlist() async {
    final response = await _client
        .from('watchlist')
        .select()
        .order('added_at', ascending: false);

    return (response as List).map((row) {
      final map = row as Map<String, dynamic>;
      return MediaItem(
        id: map['media_id'] ?? '',
        addonKey: map['addon_key'] ?? '',
        title: map['title'] ?? '',
        posterUrl: map['poster_url'] ?? '',
        mediaType: map['media_type'] ?? 'anime',
      );
    }).toList();
  }

  // verifica si una serie esta en ver despues
  Future<bool> isInWatchlist(String mediaId, String addonKey) async {
    final response = await _client
        .from('watchlist')
        .select('id')
        .eq('media_id', mediaId)
        .eq('addon_key', addonKey)
        .maybeSingle();

    return response != null;
  }

  // agrega o quita una serie de ver despues
  Future<bool> toggleWatchlist(MediaItem item) async {
    final exists = await isInWatchlist(item.id, item.addonKey);

    if (exists) {
      await _client
          .from('watchlist')
          .delete()
          .eq('media_id', item.id)
          .eq('addon_key', item.addonKey);
      return false;
    } else {
      await _client.from('watchlist').insert({
        'user_id': _userId,
        'media_id': item.id,
        'addon_key': item.addonKey,
        'title': item.title,
        'poster_url': item.posterUrl,
        'media_type': item.mediaType,
      });
      return true;
    }
  }

  // obtiene el historial para continuar viendo
  Future<List<WatchProgress>> getWatchHistory() async {
    final response = await _client
        .from('watch_history')
        .select()
        .order('updated_at', ascending: false)
        .limit(15);

    return (response as List)
        .map((row) => WatchProgress.fromJson(row as Map<String, dynamic>))
        .toList();
  }

  // guarda o actualiza el progreso de reproduccion
  Future<void> saveWatchProgress({
    required MediaItem item,
    required int season,
    required int episode,
    required String episodeTitle,
    required int progressSeconds,
    required int durationSeconds,
  }) async {
    await _client.from('watch_history').upsert({
      'user_id': _userId,
      'media_id': item.id,
      'addon_key': item.addonKey,
      'title': item.title,
      'poster_url': item.posterUrl,
      'season': season,
      'episode': episode,
      'episode_title': episodeTitle,
      'progress_seconds': progressSeconds,
      'duration_seconds': durationSeconds,
      'updated_at': DateTime.now().toIso8601String(),
    }, onConflict: 'user_id,media_id,addon_key');
  }

  // obtiene las claves temporada:episodio ya vistos
  Future<Set<String>> getWatchedEpisodes(String mediaId, String addonKey) async {
    final response = await _client
        .from('watched_episodes')
        .select('season, episode')
        .eq('media_id', mediaId)
        .eq('addon_key', addonKey);

    return (response as List).map((row) {
      final map = row as Map<String, dynamic>;
      return '${map['season']}:${map['episode']}';
    }).toSet();
  }

  // marca o desmarca un episodio como visto
  Future<void> toggleWatchedEpisode({
    required String mediaId,
    required String addonKey,
    required int season,
    required int episode,
    required bool currentlyWatched,
  }) async {
    if (currentlyWatched) {
      await _client
          .from('watched_episodes')
          .delete()
          .eq('media_id', mediaId)
          .eq('addon_key', addonKey)
          .eq('season', season)
          .eq('episode', episode);
    } else {
      await _client.from('watched_episodes').upsert({
        'user_id': _userId,
        'media_id': mediaId,
        'addon_key': addonKey,
        'season': season,
        'episode': episode,
      }, onConflict: 'user_id,media_id,addon_key,season,episode');
    }
  }
}