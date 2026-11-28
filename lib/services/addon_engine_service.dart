import 'dart:convert';
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;
import '../core/supabase_config.dart';
import '../models/addon_manifest.dart';
import '../models/episode.dart';
import '../models/media_item.dart';
import '../models/stream_source.dart';

class AddonEngineService {
  final _client = SupabaseConfig.client;

  // obtiene los addons guardados del usuario
  Future<List<AddonManifest>> getUserAddons() async {
    final response = await _client
        .from('user_addons')
        .select()
        .order('created_at', ascending: false);

    return (response as List)
        .map((row) => AddonManifest.fromDbJson(row as Map<String, dynamic>))
        .toList();
  }

  // convierte enlaces normales de github a enlaces raw directos
  String _normalizeGitHubUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.contains('github.com') && trimmed.contains('/blob/')) {
      return trimmed
          .replaceFirst('github.com', 'raw.githubusercontent.com')
          .replaceFirst('/blob/', '/');
    }
    return trimmed;
  }

  // importa un lote (batch.json) o un manifiesto individual desde una url
  Future<int> importFromUrl(String inputUrl) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) throw Exception('Sesión no iniciada');

    final rawUrl = _normalizeGitHubUrl(inputUrl);
    final response = await http.get(Uri.parse(rawUrl));

    if (response.statusCode != 200) {
      throw Exception('Error HTTP ${response.statusCode} al descargar la fuente');
    }

    final decoded = jsonDecode(response.body);
    final List<AddonManifest> parsedAddons = [];

    if (decoded is List) {
      // formato batch como arreglo directo
      for (final item in decoded) {
        if (item is Map<String, dynamic>) {
          parsedAddons.add(await _parseAddonEntry(item, batchUrl: rawUrl));
        }
      }
    } else if (decoded is Map<String, dynamic>) {
      if (decoded.containsKey('addons') && decoded['addons'] is List) {
        // formato batch con clave raiz "addons"
        for (final item in decoded['addons']) {
          if (item is Map<String, dynamic>) {
            parsedAddons.add(await _parseAddonEntry(item, batchUrl: rawUrl));
          }
        }
      } else if (decoded.containsKey('id') && decoded.containsKey('resources')) {
        // formato manifiesto individual estilo stremio
        parsedAddons.add(
          AddonManifest(
            addonKey: decoded['id'].toString(),
            name: decoded['name']?.toString() ?? 'Addon Stremio',
            sourceUrl: rawUrl,
            addonType: 'stremio',
            config: decoded,
          ),
        );
      } else if (decoded.containsKey('addon_key')) {
        // formato scraper individual
        parsedAddons.add(await _parseAddonEntry(decoded));
      }
    }

    if (parsedAddons.isEmpty) {
      throw Exception('No se encontraron addons válidos en el JSON.');
    }

    // guarda o actualiza los addons en supabase
    for (final addon in parsedAddons) {
      await _client
          .from('user_addons')
          .upsert(addon.toDbJson(userId), onConflict: 'user_id,addon_key');
    }

    return parsedAddons.length;
  }

  // procesa cada elemento dentro de un batch.json
  Future<AddonManifest> _parseAddonEntry(
    Map<String, dynamic> entry, {
    String? batchUrl,
  }) async {
    final type = entry['addon_type']?.toString() ?? 'stremio';
    final sourceUrl = _normalizeGitHubUrl(entry['source_url']?.toString() ?? '');
    Map<String, dynamic> config =
        Map<String, dynamic>.from(entry['config'] ?? {});

    // si es stremio y no trae el manifiesto embebido, lo descarga
    if (type == 'stremio' && config.isEmpty && sourceUrl.isNotEmpty) {
      final manifestRes = await http.get(Uri.parse(sourceUrl));
      if (manifestRes.statusCode == 200) {
        config = jsonDecode(manifestRes.body) as Map<String, dynamic>;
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

  // activa o desactiva un addon en supabase
  Future<void> toggleAddon(String id, bool isActive) async {
    await _client
        .from('user_addons')
        .update({'is_active': isActive})
        .eq('id', id);
  }

  // elimina un addon de supabase
  Future<void> deleteAddon(String id) async {
    await _client.from('user_addons').delete().eq('id', id);
  }

  // consulta catalogo o busqueda en todos los addons activos
  Future<List<MediaItem>> fetchCatalog({String? query}) async {
    final addons = await getUserAddons();
    final activeAddons = addons.where((a) => a.isActive).toList();

    final results = await Future.wait(
      activeAddons.map((addon) => _querySingleAddon(addon, query: query)),
    );

    return results.expand((list) => list).toList();
  }

  Future<List<MediaItem>> _querySingleAddon(
    AddonManifest addon, {
    String? query,
  }) async {
    try {
      if (addon.addonType == 'stremio') {
        return await _queryStremioCatalog(addon, query: query);
      } else {
        return await _queryHtmlScraper(addon, query: query);
      }
    } catch (_) {
      return [];
    }
  }

  // normaliza catalogo o busqueda de protocolo stremio
  Future<List<MediaItem>> _queryStremioCatalog(
    AddonManifest addon, {
    String? query,
  }) async {
    final baseUrl = addon.sourceUrl.replaceFirst('/manifest.json', '');
    final catalogs = (addon.config['catalogs'] as List?) ?? [];
    if (catalogs.isEmpty) return [];

    final firstCatalog = catalogs.first as Map<String, dynamic>;
    final type = firstCatalog['type'] ?? 'series';
    final catalogId = firstCatalog['id'] ?? 'top';

    final endpoint = (query != null && query.trim().isNotEmpty)
        ? '$baseUrl/catalog/$type/$catalogId/search=${Uri.encodeComponent(query.trim())}.json'
        : '$baseUrl/catalog/$type/$catalogId.json';

    final res = await http.get(Uri.parse(endpoint));
    if (res.statusCode != 200) return [];

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final metas = (data['metas'] as List?) ?? [];

    return metas.map((m) {
      final meta = m as Map<String, dynamic>;
      return MediaItem(
        id: meta['id']?.toString() ?? '',
        addonKey: addon.addonKey,
        title: meta['name']?.toString() ?? 'Sin título',
        posterUrl: meta['poster']?.toString() ?? '',
        description: meta['description']?.toString() ?? '',
        mediaType: meta['type']?.toString() ?? type.toString(),
      );
    }).toList();
  }

  // normaliza catalogo o busqueda desde html publico usando selectores css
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

    final headers = Map<String, String>.from(cfg['headers'] ?? {});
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

      final imgSrc = imgEl?.attributes['src'] ?? imgEl?.attributes['data-src'] ?? '';
      final fullImg = imgSrc.isEmpty || imgSrc.startsWith('http')
          ? imgSrc
          : Uri.parse(addon.sourceUrl).resolve(imgSrc).toString();

      final title = titleEl?.text.trim() ?? '';
      if (title.isNotEmpty && fullLink.isNotEmpty) {
        items.add(
          MediaItem(
            id: fullLink,
            addonKey: addon.addonKey,
            title: title,
            posterUrl: fullImg,
            mediaType: cfg['media_type']?.toString() ?? 'anime',
          ),
        );
      }
    }

    return items;
  }

  // obtiene episodios de una serie/anime
  Future<List<Episode>> getEpisodes(MediaItem item) async {
    final addons = await getUserAddons();
    final addon = addons.firstWhere(
      (a) => a.addonKey == item.addonKey,
      orElse: () => throw Exception('Addon no encontrado'),
    );

    if (addon.addonType == 'stremio') {
      final baseUrl = addon.sourceUrl.replaceFirst('/manifest.json', '');
      final url = '$baseUrl/meta/${item.mediaType}/${Uri.encodeComponent(item.id)}.json';
      final res = await http.get(Uri.parse(url));
      if (res.statusCode != 200) return [];

      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final videos = (data['meta']?['videos'] as List?) ?? [];

      return videos.asMap().entries.map((entry) {
        final v = entry.value as Map<String, dynamic>;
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
      final headers = Map<String, String>.from(cfg['headers'] ?? {});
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

  // extrae los enlaces reproducibles (.m3u8 / .mp4) y cabeceras http
  Future<List<StreamSource>> getStreams(MediaItem item, Episode episode) async {
    final addons = await getUserAddons();
    final addon = addons.firstWhere(
      (a) => a.addonKey == item.addonKey,
      orElse: () => throw Exception('Addon no encontrado'),
    );

    if (addon.addonType == 'stremio') {
      final baseUrl = addon.sourceUrl.replaceFirst('/manifest.json', '');
      final url =
          '$baseUrl/stream/${item.mediaType}/${Uri.encodeComponent(episode.id)}.json';
      final res = await http.get(Uri.parse(url));
      if (res.statusCode != 200) return [];

      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final streams = (data['streams'] as List?) ?? [];

      return streams
          .where((s) => (s as Map<String, dynamic>)['url'] != null)
          .map((s) {
        final st = s as Map<String, dynamic>;
        final rawHeaders =
            st['behaviorHints']?['proxyHeaders']?['request'] as Map?;
        final headers = rawHeaders != null
            ? rawHeaders.map((k, v) => MapEntry(k.toString(), v.toString()))
            : <String, String>{};

        return StreamSource(
          name: st['name']?.toString() ?? addon.name,
          quality: st['title']?.toString() ?? 'Stream',
          url: st['url'].toString(),
          headers: headers,
        );
      }).toList();
    } else {
      final cfg = addon.config;
      final headers = Map<String, String>.from(cfg['headers'] ?? {});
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
}