import 'dart:convert';
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../core/supabase_config.dart';
import '../models/addon_manifest.dart';
import '../models/episode.dart';
import '../models/media_item.dart';
import '../models/stream_source.dart';
import 'settings_service.dart';

typedef DataMap = Map<String, dynamic>;

class AddonEngineService {
  static const String _torrServerPrefKey = 'torrserver_url';
  static const String defaultTorrServerUrl = 'http://127.0.0.1:8090';

  final _client = SupabaseConfig.client;

  // obtiene la url configurada de torrserver
  Future<String> getTorrServerUrl() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_torrServerPrefKey) ?? defaultTorrServerUrl;
  }

  // guarda la url de torrserver
  Future<void> setTorrServerUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    final trimmed = url.trim();
    await prefs.setString(
      _torrServerPrefKey,
      trimmed.isEmpty ? defaultTorrServerUrl : trimmed,
    );
  }

  // lista los addons guardados del usuario
  Future<List<AddonManifest>> getUserAddons() async {
    final response = await _client
        .from('user_addons')
        .select()
        .order('created_at', ascending: false);

    return (response as List)
        .map((row) => AddonManifest.fromDbJson(DataMap.from(row as Map)))
        .toList();
  }

  // convierte enlaces blob de github a formato raw
  String _normalizeGitHubUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.contains('github.com') && trimmed.contains('/blob/')) {
      return trimmed
          .replaceFirst('github.com', 'raw.githubusercontent.com')
          .replaceFirst('/blob/', '/');
    }
    return trimmed;
  }

  // importa un lote batch.json o un manifiesto individual
  Future<int> importFromUrl(String inputUrl) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) throw Exception('Sesión no iniciada');

    final rawUrl = _normalizeGitHubUrl(inputUrl);
    final response = await http.get(Uri.parse(rawUrl));

    if (response.statusCode != 200) {
      throw Exception(
        'Error HTTP ${response.statusCode} al descargar la fuente',
      );
    }

    final decoded = jsonDecode(response.body);
    final List<AddonManifest> parsedAddons = [];

    if (decoded is List) {
      for (final item in decoded) {
        if (item is Map) {
          parsedAddons.add(
            await _parseAddonEntry(DataMap.from(item), batchUrl: rawUrl),
          );
        }
      }
    } else if (decoded is Map) {
      final map = DataMap.from(decoded);
      if (map.containsKey('addons') && map['addons'] is List) {
        for (final item in map['addons']) {
          if (item is Map) {
            parsedAddons.add(
              await _parseAddonEntry(DataMap.from(item), batchUrl: rawUrl),
            );
          }
        }
      } else if (map.containsKey('id') && map.containsKey('resources')) {
        parsedAddons.add(
          AddonManifest(
            addonKey: map['id'].toString(),
            name: map['name']?.toString() ?? 'Addon Stremio',
            sourceUrl: rawUrl,
            addonType: 'stremio',
            config: map,
          ),
        );
      } else if (map.containsKey('addon_key')) {
        parsedAddons.add(await _parseAddonEntry(map));
      }
    }

    if (parsedAddons.isEmpty) {
      throw Exception('No se encontraron addons válidos en el JSON.');
    }

    for (final addon in parsedAddons) {
      await _client
          .from('user_addons')
          .upsert(addon.toDbJson(userId), onConflict: 'user_id,addon_key');
    }

    return parsedAddons.length;
  }

  // construye el modelo de addon desde una entrada del lote
  Future<AddonManifest> _parseAddonEntry(
    DataMap entry, {
    String? batchUrl,
  }) async {
    final type = entry['addon_type']?.toString() ?? 'stremio';
    final sourceUrl = _normalizeGitHubUrl(
      entry['source_url']?.toString() ?? '',
    );
    DataMap config = entry['config'] is Map
        ? DataMap.from(entry['config'] as Map)
        : {};

    if (type == 'stremio' && config.isEmpty && sourceUrl.isNotEmpty) {
      final manifestRes = await http.get(Uri.parse(sourceUrl));
      if (manifestRes.statusCode == 200) {
        final decodedManifest = jsonDecode(manifestRes.body);
        if (decodedManifest is Map) {
          config = DataMap.from(decodedManifest);
        }
      }
    }

    final key = entry['addon_key']?.toString() ??
        config['id']?.toString() ??
        sourceUrl.hashCode.toString();

    final name = entry['name']?.toString() ??
        config['name']?.toString() ??
        'Fuente externa';

    return AddonManifest(
      addonKey: key,
      name: name,
      sourceUrl: sourceUrl,
      batchUrl: batchUrl,
      addonType: type,
      config: config,
    );
  }

  // activa o desactiva un addon
  Future<void> toggleAddon(String id, bool isActive) async {
    await _client
        .from('user_addons')
        .update({'is_active': isActive})
        .eq('id', id);
  }

  // elimina un addon
  Future<void> deleteAddon(String id) async {
    await _client.from('user_addons').delete().eq('id', id);
  }

  // obtiene el catalogo combinado de los addons activos
// obtiene el catalogo combinado de los addons activos
  Future<List<MediaItem>> fetchCatalog({String? query}) async {
    final addons = await getUserAddons();
    final activeAddons = addons.where((a) => a.isActive).toList();
    final limit = SettingsService.current.catalogLimit;

    final results = await Future.wait(
      activeAddons.map(
        (addon) => _querySingleAddon(addon, query: query, limit: limit),
      ),
    );

    final combined = results.expand((list) => list).toList();
    return combined.length > limit ? combined.sublist(0, limit) : combined;
  }

  Future<List<MediaItem>> _querySingleAddon(
    AddonManifest addon, {
    String? query,
    int limit = 50,
  }) async {
    try {
      if (addon.addonType == 'stremio') {
        return await _queryStremioCatalog(addon, query: query, limit: limit);
      } else if (addon.addonType == 'scraper') {
        return await _queryHtmlScraper(addon, query: query);
      }
      return [];
    } catch (_) {
      return [];
    }
  }

  // normaliza el formato del medio para los filtros del catalogo
  String _detectFormat({
    required String rawType,
    required String title,
    required List<String> genres,
    required String addonName,
  }) {
    final lowerTitle = title.toLowerCase();
    final lowerType = rawType.toLowerCase();
    final lowerAddon = addonName.toLowerCase();

    if (RegExp(r'\bova\b|\boad\b|\bespecial\b|\bspecial\b')
        .hasMatch(lowerTitle)) {
      return 'OVA';
    }
    if (lowerType == 'movie' || lowerType == 'pelicula') {
      return 'Película';
    }
    if (lowerType == 'anime' ||
        lowerAddon.contains('anime') ||
        lowerAddon.contains('kitsu') ||
        lowerAddon.contains('anilist') ||
        genres.any((g) => g.toLowerCase() == 'anime')) {
      return 'Anime';
    }
    return 'Serie';
  }

  // extrae el ano de estreno desde releaseInfo o descripcion
  String _extractYear(DataMap meta) {
    final raw =
        '${meta['releaseInfo'] ?? ''} ${meta['year'] ?? ''} ${meta['description'] ?? ''}';
    final match = RegExp(r'\b(19\d{2}|20\d{2})\b').firstMatch(raw);
    return match?.group(1) ?? '';
  }

  // consulta catalogo o busqueda en un addon stremio
// consulta catalogo o busqueda en un addon stremio paginando hasta el limite
  Future<List<MediaItem>> _queryStremioCatalog(
    AddonManifest addon, {
    String? query,
    int limit = 50,
  }) async {
    final baseUrl = addon.sourceUrl.replaceFirst('/manifest.json', '');
    final catalogs = (addon.config['catalogs'] as List?) ?? [];
    if (catalogs.isEmpty) return [];

    final firstCatalog = DataMap.from(catalogs.first as Map);
    final type = firstCatalog['type'] ?? 'series';
    final catalogId = firstCatalog['id'] ?? 'top';
    final hasSearch = query != null && query.trim().isNotEmpty;

    final List<MediaItem> collected = [];
    final seenIds = <String>{};
    int skip = 0;

    // solicita paginas consecutivas con skip hasta alcanzar el limite configurado
    while (collected.length < limit && skip <= 200) {
      final String endpoint;
      if (hasSearch) {
        final qEncoded = Uri.encodeComponent(query.trim());
        endpoint = skip == 0
            ? '$baseUrl/catalog/$type/$catalogId/search=$qEncoded.json'
            : '$baseUrl/catalog/$type/$catalogId/search=$qEncoded&skip=$skip.json';
      } else {
        endpoint = skip == 0
            ? '$baseUrl/catalog/$type/$catalogId.json'
            : '$baseUrl/catalog/$type/$catalogId/skip=$skip.json';
      }

      final res = await http.get(Uri.parse(endpoint));
      if (res.statusCode != 200) break;

      final data = DataMap.from(jsonDecode(res.body) as Map);
      final metas = (data['metas'] as List?) ?? [];
      if (metas.isEmpty) break;

      int addedThisPage = 0;
      for (final m in metas) {
        if (m is! Map) continue;
        final meta = DataMap.from(m);
        final itemId = meta['id']?.toString() ?? '';
        if (itemId.isEmpty || seenIds.contains(itemId)) continue;
        seenIds.add(itemId);

        final rawGenres = (meta['genres'] ?? meta['genre']) as List?;
        final genres = rawGenres != null
            ? rawGenres
                .map((g) => g.toString().trim())
                .where((g) => g.isNotEmpty)
                .toList()
            : <String>[];
        final title = meta['name']?.toString() ?? 'Sin título';
        final rawType = meta['type']?.toString() ?? type.toString();

        collected.add(
          MediaItem(
            id: itemId,
            addonKey: addon.addonKey,
            title: title,
            posterUrl: meta['poster']?.toString() ?? '',
            description: meta['description']?.toString() ?? '',
            mediaType: rawType,
            genres: genres,
            releaseYear: _extractYear(meta),
            rating: meta['imdbRating']?.toString() ?? '',
            format: _detectFormat(
              rawType: rawType,
              title: title,
              genres: genres,
              addonName: addon.name,
            ),
          ),
        );
        addedThisPage++;
        if (collected.length >= limit) break;
      }

      if (addedThisPage == 0) break;
      skip += metas.length;
    }

    return collected;
  }

  // consulta catalogo mediante selectores css en paginas html
  Future<List<MediaItem>> _queryHtmlScraper(
    AddonManifest addon, {
    String? query,
  }) async {
    final cfg = addon.config;
    final rawTarget = (query != null && query.trim().isNotEmpty)
        ? (cfg['search_url']?.toString() ?? '')
            .replaceAll('{query}', Uri.encodeComponent(query.trim()))
        : (cfg['catalog_url']?.toString() ?? addon.sourceUrl);

    if (rawTarget.isEmpty) return [];

    final headers = cfg['headers'] is Map
        ? Map<String, String>.from(cfg['headers'] as Map)
        : <String, String>{};
    final res = await http.get(Uri.parse(rawTarget), headers: headers);
    if (res.statusCode != 200) return [];

    final document = html_parser.parse(res.body);
    final cards = document.querySelectorAll(cfg['item_selector'] ?? 'article');
    final List<MediaItem> items = [];

    for (final card in cards) {
      final titleEl = card.querySelector(cfg['title_selector'] ?? 'h2, h3');
      final linkEl = card.querySelector(cfg['link_selector'] ?? 'a');
      final imgEl = card.querySelector(cfg['poster_selector'] ?? 'img');

      final href = linkEl?.attributes['href'] ?? '';
      final fullLink = href.startsWith('http')
          ? href
          : Uri.parse(addon.sourceUrl).resolve(href).toString();

      final imgSrc =
          imgEl?.attributes['src'] ?? imgEl?.attributes['data-src'] ?? '';
      final fullImg = imgSrc.isEmpty || imgSrc.startsWith('http')
          ? imgSrc
          : Uri.parse(addon.sourceUrl).resolve(imgSrc).toString();

      final title = titleEl?.text.trim() ?? '';
      final rawType = cfg['media_type']?.toString() ?? 'anime';
      final yearMatch = RegExp(r'\b(19\d{2}|20\d{2})\b').firstMatch(card.text);

      if (title.isNotEmpty && fullLink.isNotEmpty) {
        items.add(
          MediaItem(
            id: fullLink,
            addonKey: addon.addonKey,
            title: title,
            posterUrl: fullImg,
            mediaType: rawType,
            releaseYear: yearMatch?.group(1) ?? '',
            format: _detectFormat(
              rawType: rawType,
              title: title,
              genres: const [],
              addonName: addon.name,
            ),
          ),
        );
      }
    }

    return items;
  }

  // obtiene la lista de episodios de una serie o pelicula
  Future<List<Episode>> getEpisodes(MediaItem item) async {
    final addons = await getUserAddons();
    final addon = addons.firstWhere(
      (a) => a.addonKey == item.addonKey,
      orElse: () => throw Exception('Addon no encontrado'),
    );

    if (addon.addonType == 'stremio') {
      final baseUrl = addon.sourceUrl.replaceFirst('/manifest.json', '');
      final url =
          '$baseUrl/meta/${item.mediaType}/${Uri.encodeFull(item.id)}.json';
      final res = await http.get(Uri.parse(url));
      if (res.statusCode != 200) {
        throw Exception('Error HTTP ${res.statusCode} al obtener episodios');
      }

      final data = DataMap.from(jsonDecode(res.body) as Map);
      final meta = data['meta'] is Map
          ? DataMap.from(data['meta'] as Map)
          : null;
      final videos = (meta?['videos'] as List?) ?? [];

      if (videos.isEmpty && meta != null) {
        return [
          Episode(
            id: item.id,
            season: 1,
            number: 1,
            title: meta['name']?.toString() ?? item.title,
            thumbnailUrl: meta['poster']?.toString() ?? item.posterUrl,
          ),
        ];
      }

      return videos.asMap().entries.map((entry) {
        final v = DataMap.from(entry.value as Map);
        return Episode(
          id: v['id']?.toString() ?? '${item.id}:${entry.key + 1}',
          season: (v['season'] as num?)?.toInt() ?? 1,
          number: (v['episode'] as num?)?.toInt() ?? (entry.key + 1),
          title: v['title']?.toString() ?? 'Episodio ${entry.key + 1}',
          thumbnailUrl: v['thumbnail']?.toString() ?? '',
        );
      }).toList();
    } else {
      final cfg = addon.config;
      final headers = cfg['headers'] is Map
          ? Map<String, String>.from(cfg['headers'] as Map)
          : <String, String>{};
      final res = await http.get(Uri.parse(item.id), headers: headers);
      if (res.statusCode != 200) return [];

      final document = html_parser.parse(res.body);
      final epElements =
          document.querySelectorAll(cfg['episode_selector'] ?? 'a');

      return epElements.asMap().entries.map((entry) {
        final el = entry.value;
        final href = el.attributes['href'] ?? '';
        final fullUrl = href.startsWith('http')
            ? href
            : Uri.parse(addon.sourceUrl).resolve(href).toString();

        return Episode(
          id: fullUrl,
          number: entry.key + 1,
          title: el.text.trim().isEmpty
              ? 'Episodio ${entry.key + 1}'
              : el.text.trim(),
        );
      }).toList();
    }
  }

  // busca enlaces y los ordena segun calidad preferida y seeders
  Future<List<StreamSource>> getStreams(MediaItem item, Episode episode) async {
    final addons = await getUserAddons();
    final activeAddons = addons.where((a) => a.isActive).toList();

    final candidates = activeAddons
        .where(
          (a) =>
              a.addonKey == item.addonKey ||
              a.addonType == 'torrent' ||
              a.addonType == 'stremio',
        )
        .toList();

    final results = await Future.wait(
      candidates.map((addon) => _fetchAddonStreams(addon, item, episode)),
    );

    final allStreams = results.expand((list) => list).toList();
    final preferredQuality = SettingsService.current.preferredQuality;

    if (preferredQuality != 'Todas') {
      final tag = preferredQuality.toLowerCase();
      allStreams.sort((a, b) {
        final aMatch = a.quality.toLowerCase().contains(tag) ||
            a.name.toLowerCase().contains(tag);
        final bMatch = b.quality.toLowerCase().contains(tag) ||
            b.name.toLowerCase().contains(tag);

        if (aMatch != bMatch) {
          return aMatch ? -1 : 1;
        }
        return (b.seeders ?? 0).compareTo(a.seeders ?? 0);
      });
    } else {
      allStreams.sort((a, b) => (b.seeders ?? 0).compareTo(a.seeders ?? 0));
    }

    return allStreams;
  }

  Future<List<StreamSource>> _fetchAddonStreams(
    AddonManifest addon,
    MediaItem item,
    Episode episode,
  ) async {
    try {
      if (addon.addonType == 'stremio') {
        return await _getStremioStreams(addon, item, episode);
      } else if (addon.addonType == 'torrent') {
        final url = addon.sourceUrl.toLowerCase();
        if (url.contains('nyaa.si') || url.contains('nyaa.land')) {
          return await _getNyaaStreams(addon, item, episode);
        } else if (url.contains('apibay.org')) {
          return await _getApiBayStreams(addon, item, episode);
        }
        return await _getAnimeToshoStreams(addon, item, episode);
      } else if (addon.addonType == 'scraper' &&
          addon.addonKey == item.addonKey) {
        return await _getScraperStreams(addon, episode);
      }
      return [];
    } catch (_) {
      return [];
    }
  }

  // obtiene streams http o infohash desde un addon stremio
  Future<List<StreamSource>> _getStremioStreams(
    AddonManifest addon,
    MediaItem item,
    Episode episode,
  ) async {
    final baseUrl = addon.sourceUrl.replaceFirst('/manifest.json', '');
    final url =
        '$baseUrl/stream/${item.mediaType}/${Uri.encodeFull(episode.id)}.json';
    final res = await http.get(Uri.parse(url));
    if (res.statusCode != 200) return [];

    final data = DataMap.from(jsonDecode(res.body) as Map);
    final streams = (data['streams'] as List?) ?? [];

    return streams
        .where((s) => s is Map && (s['url'] != null || s['infoHash'] != null))
        .map((s) {
          final st = DataMap.from(s as Map);
          final behaviorHints = st['behaviorHints'] is Map
              ? DataMap.from(st['behaviorHints'] as Map)
              : null;
          final proxyHeaders = behaviorHints?['proxyHeaders'] is Map
              ? DataMap.from(behaviorHints!['proxyHeaders'] as Map)
              : null;
          final rawHeaders = proxyHeaders?['request'] is Map
              ? DataMap.from(proxyHeaders!['request'] as Map)
              : null;

          final headers = rawHeaders != null
              ? rawHeaders.map((k, v) => MapEntry(k.toString(), v.toString()))
              : <String, String>{};

          final titleText = st['title']?.toString() ?? 'Stream';
          final seedMatch = RegExp(r'👤\s*(\d+)').firstMatch(titleText);
          final parsedSeeds =
              seedMatch != null ? int.tryParse(seedMatch.group(1)!) : null;

          return StreamSource(
            name: st['name']?.toString() ?? addon.name,
            quality: titleText,
            url: st['url']?.toString() ?? '',
            infoHash: st['infoHash']?.toString(),
            fileIdx: (st['fileIdx'] as num?)?.toInt() ?? 0,
            headers: headers,
            seeders: parsedSeeds,
          );
        })
        .toList();
  }

  // consulta la api json publica de animetosho con seeders y peers
  Future<List<StreamSource>> _getAnimeToshoStreams(
    AddonManifest addon,
    MediaItem item,
    Episode episode,
  ) async {
    final baseApi = addon.sourceUrl.isNotEmpty
        ? addon.sourceUrl
        : 'https://feed.animetosho.org/json';
    final epNumber = episode.number.toString().padLeft(2, '0');
    final headers = {
      'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)',
      'Accept': 'application/json',
    };

    Future<List<DataMap>> fetchQuery(String q) async {
      final uri = Uri.parse('$baseApi?q=${Uri.encodeComponent(q)}');
      final res = await http.get(uri, headers: headers);
      if (res.statusCode != 200) return [];
      final decoded = jsonDecode(res.body);
      if (decoded is! List) return [];
      return decoded
          .where((e) => e is Map)
          .map((e) => DataMap.from(e as Map))
          .toList();
    }

    var results = await fetchQuery('${item.title} $epNumber');
    if (results.isEmpty) {
      results = await fetchQuery(item.title);
    }

    final torrents = results.where((t) {
      final magnet = t['magnet_uri']?.toString() ?? '';
      final hash = t['info_hash']?.toString() ?? '';
      return magnet.isNotEmpty || hash.isNotEmpty;
    }).toList();

    torrents.sort((a, b) {
      final seedA = (a['seeders'] as num?)?.toInt() ?? 0;
      final seedB = (b['seeders'] as num?)?.toInt() ?? 0;
      return seedB.compareTo(seedA);
    });

    return torrents.take(12).map((t) {
      final title = t['title']?.toString() ?? 'Torrent';
      final seeders = (t['seeders'] as num?)?.toInt() ?? 0;
      final leechers = (t['leechers'] as num?)?.toInt() ?? 0;
      final bytes = (t['total_size'] as num?)?.toInt() ?? 0;
      final sizeGb = bytes > 0
          ? '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB'
          : null;

      return StreamSource(
        name: addon.name,
        quality: title,
        url: t['magnet_uri']?.toString() ?? '',
        infoHash: t['info_hash']?.toString(),
        seeders: seeders,
        peers: leechers,
        size: sizeGb,
      );
    }).toList();
  }

  // consulta el feed rss publico de nyaa.si con seeders y peers
  Future<List<StreamSource>> _getNyaaStreams(
    AddonManifest addon,
    MediaItem item,
    Episode episode,
  ) async {
    final epNumber = episode.number.toString().padLeft(2, '0');
    final baseApi = addon.sourceUrl.isNotEmpty
        ? addon.sourceUrl
        : 'https://nyaa.si/?page=rss&c=1_2';
    final separator = baseApi.contains('?') ? '&' : '?';

    Future<List<DataMap>> fetchRss(String q) async {
      final res = await http.get(
        Uri.parse('$baseApi${separator}q=${Uri.encodeComponent(q)}'),
        headers: {'User-Agent': 'Mozilla/5.0'},
      );
      if (res.statusCode != 200) return [];

      final doc = html_parser.parse(res.body);
      final items = doc.querySelectorAll('item');
      final List<DataMap> list = [];

      String childText(dynamic el, String tag) {
        final suffix = tag.contains(':') ? tag.split(':').last : tag;
        for (final child in el.children) {
          final name = child.localName?.toString().toLowerCase() ?? '';
          if (name == tag || name.endsWith(':$suffix')) {
            return child.text.trim();
          }
        }
        return '';
      }

      for (final node in items) {
        final hash = childText(node, 'nyaa:infohash');
        if (hash.isEmpty) continue;
        list.add({
          'title': childText(node, 'title'),
          'hash': hash,
          'seeders': int.tryParse(childText(node, 'nyaa:seeders')) ?? 0,
          'leechers': int.tryParse(childText(node, 'nyaa:leechers')) ?? 0,
          'size': childText(node, 'nyaa:size'),
        });
      }
      return list;
    }

    var parsed = await fetchRss('${item.title} $epNumber');
    if (parsed.isEmpty) {
      parsed = await fetchRss(item.title);
    }

    parsed.sort((a, b) => (b['seeders'] as int).compareTo(a['seeders'] as int));

    return parsed.take(10).map((t) {
      final sizeText = t['size'].toString();
      return StreamSource(
        name: addon.name,
        quality: t['title'].toString(),
        infoHash: t['hash'].toString(),
        seeders: t['seeders'] as int,
        peers: t['leechers'] as int,
        size: sizeText.isNotEmpty ? sizeText : null,
      );
    }).toList();
  }

  // consulta la api json publica de apibay con seeders y peers
  Future<List<StreamSource>> _getApiBayStreams(
    AddonManifest addon,
    MediaItem item,
    Episode episode,
  ) async {
    final epNumber = episode.number.toString().padLeft(2, '0');
    final baseApi = addon.sourceUrl.isNotEmpty
        ? addon.sourceUrl
        : 'https://apibay.org/q.php';

    Future<List<DataMap>> fetchQuery(String q) async {
      final res = await http.get(
        Uri.parse('$baseApi?q=${Uri.encodeComponent(q)}'),
        headers: {'User-Agent': 'Mozilla/5.0'},
      );
      if (res.statusCode != 200) return [];
      final decoded = jsonDecode(res.body);
      if (decoded is! List) return [];
      return decoded
          .where((e) => e is Map)
          .map((e) => DataMap.from(e as Map))
          .toList();
    }

    var results = await fetchQuery('${item.title} $epNumber');
    if (results.isEmpty) {
      results = await fetchQuery(item.title);
    }

    final torrents = results.where((t) {
      final hash = t['info_hash']?.toString() ?? '';
      return hash.isNotEmpty &&
          hash != '0000000000000000000000000000000000000000';
    }).toList();

    torrents.sort((a, b) {
      final seedA = int.tryParse(a['seeders']?.toString() ?? '0') ?? 0;
      final seedB = int.tryParse(b['seeders']?.toString() ?? '0') ?? 0;
      return seedB.compareTo(seedA);
    });

    return torrents.take(10).map((t) {
      final seeders = int.tryParse(t['seeders']?.toString() ?? '0') ?? 0;
      final leechers = int.tryParse(t['leechers']?.toString() ?? '0') ?? 0;
      final bytes = int.tryParse(t['size']?.toString() ?? '0') ?? 0;
      final sizeGb = bytes > 0
          ? '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB'
          : null;

      return StreamSource(
        name: addon.name,
        quality: t['name']?.toString() ?? 'Torrent',
        infoHash: t['info_hash']?.toString(),
        seeders: seeders,
        peers: leechers,
        size: sizeGb,
      );
    }).toList();
  }

  // extrae enlaces directos m3u8 o mp4 desde paginas html
  Future<List<StreamSource>> _getScraperStreams(
    AddonManifest addon,
    Episode episode,
  ) async {
    final cfg = addon.config;
    final headers = cfg['headers'] is Map
        ? Map<String, String>.from(cfg['headers'] as Map)
        : <String, String>{};
    final res = await http.get(Uri.parse(episode.id), headers: headers);
    if (res.statusCode != 200) return [];

    final pattern = cfg['video_regex']?.toString() ??
        r'''(https?://[^\s"'<>]+\.(?:m3u8|mp4)(?:\?[^\s"'<>]*)?)''';
    final regex = RegExp(pattern);
    final matches = regex.allMatches(res.body);

    final urls = matches.map((m) => m.group(1) ?? m.group(0)!).toSet();
    return urls
        .map(
          (videoUrl) => StreamSource(
            name: addon.name,
            quality: videoUrl.contains('.m3u8') ? 'HLS' : 'MP4',
            url: videoUrl,
            headers: headers,
          ),
        )
        .toList();
  }
}