import 'package:flutter/material.dart';
import '../models/app_settings.dart';
import '../models/episode.dart';
import '../models/media_item.dart';
import '../models/stream_source.dart';
import '../models/watch_progress.dart';
import '../services/addon_engine_service.dart';
import '../services/auth_service.dart';
import '../services/database_service.dart';
import '../services/floating_player_service.dart';
import '../services/settings_service.dart';
import '../widgets/app_scaffold.dart';
import 'addons_screen.dart';
import 'detail_screen.dart';
import 'player_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final AuthService _authService = AuthService();
  final AddonEngineService _engine = AddonEngineService();
  final DatabaseService _db = DatabaseService();
  final TextEditingController _searchController = TextEditingController();

  int _tabIndex = 0;
  List<MediaItem> _catalog = [];
  List<MediaItem> _watchlist = [];
  List<WatchProgress> _history = [];
  bool _isLoading = true;

  // estado de filtros del catalogo
  String _selectedFormat = 'Todos';
  String _selectedGenre = 'Todos';
  String _selectedYear = 'Todos';
  String _sortBy = 'Relevancia';

  static const List<String> _formatOptions = [
    'Todos',
    'Anime',
    'Película',
    'OVA',
    'Serie',
  ];

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadAll({String? query}) async {
    setState(() => _isLoading = true);
    try {
      final results = await Future.wait([
        _engine.fetchCatalog(query: query),
        _db.getWatchlist(),
        _db.getWatchHistory(),
      ]);

      if (mounted) {
        setState(() {
          _catalog = results[0] as List<MediaItem>;
          _watchlist = results[1] as List<MediaItem>;
          _history = results[2] as List<WatchProgress>;
        });
      }
    } catch (_) {
      // mantiene el estado actual si falla la red
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  List<String> get _availableGenres {
    final set = <String>{};
    for (final item in _catalog) {
      set.addAll(item.genres);
    }
    final list = set.toList()..sort();
    return ['Todos', ...list];
  }

  List<String> get _availableYears {
    final set = <String>{};
    for (final item in _catalog) {
      if (item.releaseYear.isNotEmpty) {
        set.add(item.releaseYear);
      }
    }
    final list = set.toList()..sort((a, b) => b.compareTo(a));
    return ['Todos', ...list];
  }

  int get _activeAdvancedFiltersCount {
    int count = 0;
    if (_selectedGenre != 'Todos') count++;
    if (_selectedYear != 'Todos') count++;
    if (_sortBy != 'Relevancia') count++;
    return count;
  }

  List<MediaItem> get _filteredCatalog {
    final filtered = _catalog.where((item) {
      if (_selectedFormat != 'Todos') {
        final fmt = item.format.isNotEmpty ? item.format : 'Serie';
        if (fmt.toLowerCase() != _selectedFormat.toLowerCase()) {
          return false;
        }
      }
      if (_selectedGenre != 'Todos') {
        final hasGenre = item.genres.any(
          (g) => g.toLowerCase() == _selectedGenre.toLowerCase(),
        );
        if (!hasGenre) return false;
      }
      if (_selectedYear != 'Todos') {
        if (item.releaseYear != _selectedYear) return false;
      }
      return true;
    }).toList();

    switch (_sortBy) {
      case 'Título (A-Z)':
        filtered.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
        break;
      case 'Año (reciente)':
        filtered.sort((a, b) => b.releaseYear.compareTo(a.releaseYear));
        break;
      case 'Mejor valoración':
        filtered.sort((a, b) {
          final rA = double.tryParse(a.rating) ?? 0.0;
          final rB = double.tryParse(b.rating) ?? 0.0;
          return rB.compareTo(rA);
        });
        break;
    }

    return filtered;
  }

  void _showFilterBottomSheet() {
    SettingsService.lightHaptic();
    final genres = _availableGenres;
    final years = _availableYears;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Filtrar catálogo',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          TextButton(
                            onPressed: () {
                              SettingsService.lightHaptic();
                              setState(() {
                                _selectedFormat = 'Todos';
                                _selectedGenre = 'Todos';
                                _selectedYear = 'Todos';
                                _sortBy = 'Relevancia';
                              });
                              setModalState(() {});
                            },
                            child: const Text('Limpiar todo'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Tipo de contenido',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: _formatOptions.map((fmt) {
                          return ChoiceChip(
                            label: Text(fmt),
                            selected: _selectedFormat == fmt,
                            onSelected: (_) {
                              SettingsService.lightHaptic();
                              setState(() => _selectedFormat = fmt);
                              setModalState(() {});
                            },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Género',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 8),
                      if (genres.length <= 1)
                        const Text(
                          'Los addons actuales no reportan etiquetas de género.',
                          style: TextStyle(color: Colors.white60, fontSize: 12),
                        )
                      else
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: genres.map((g) {
                            return ChoiceChip(
                              label: Text(g),
                              selected: _selectedGenre == g,
                              onSelected: (_) {
                                SettingsService.lightHaptic();
                                setState(() => _selectedGenre = g);
                                setModalState(() {});
                              },
                            );
                          }).toList(),
                        ),
                      const SizedBox(height: 16),
                      const Text(
                        'Año de estreno',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 8),
                      if (years.length <= 1)
                        const Text(
                          'Sin datos de año disponibles en los resultados.',
                          style: TextStyle(color: Colors.white60, fontSize: 12),
                        )
                      else
                        SizedBox(
                          height: 40,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: years.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(width: 8),
                            itemBuilder: (_, idx) {
                              final y = years[idx];
                              return ChoiceChip(
                                label: Text(y),
                                selected: _selectedYear == y,
                                onSelected: (_) {
                                  SettingsService.lightHaptic();
                                  setState(() => _selectedYear = y);
                                  setModalState(() {});
                                },
                              );
                            },
                          ),
                        ),
                      const SizedBox(height: 16),
                      const Text(
                        'Ordenar por',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          'Relevancia',
                          'Título (A-Z)',
                          'Año (reciente)',
                          'Mejor valoración',
                        ].map((order) {
                          return ChoiceChip(
                            label: Text(order),
                            selected: _sortBy == order,
                            onSelected: (_) {
                              SettingsService.lightHaptic();
                              setState(() => _sortBy = order);
                              setModalState(() {});
                            },
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _openDetail(MediaItem item) async {
    SettingsService.lightHaptic();
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => DetailScreen(item: item)),
    );
    _loadAll(query: _searchController.text);
  }

  // busca fuentes del episodio guardado y reanuda en el minuto exacto
  Future<void> _resumeFromHistory(WatchProgress h) async {
    SettingsService.lightHaptic();
    final item = MediaItem(
      id: h.mediaId,
      addonKey: h.addonKey,
      title: h.title,
      posterUrl: h.posterUrl,
    );

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );

    Episode targetEpisode = Episode(
      id: '${h.mediaId}:${h.episode}',
      season: h.season,
      number: h.episode,
      title: 'Episodio ${h.episode}',
    );
    List<StreamSource> streams = [];

    try {
      final episodes = await _engine.getEpisodes(item);
      for (final ep in episodes) {
        if (ep.season == h.season && ep.number == h.episode) {
          targetEpisode = ep;
          break;
        }
      }
      streams = await _engine.getStreams(item, targetEpisode);
    } finally {
      if (mounted) Navigator.pop(context);
    }

    if (!mounted) return;

    if (streams.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se encontraron enlaces directos; abriendo ficha...'),
        ),
      );
      _openDetail(item);
      return;
    }

    if (streams.length == 1) {
      await _launchPlayer(
        item,
        targetEpisode,
        streams.first,
        streams,
        h.progressSeconds,
      );
      return;
    }

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Reanudar ${h.title} • Ep ${h.episode}',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: streams.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, index) {
                      final source = streams[index];
                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                        leading: Icon(
                          source.isTorrent
                              ? Icons.downloading_rounded
                              : Icons.play_circle_outline,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        title: Text(
                          source.name,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              source.quality,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (source.seeders != null ||
                                source.peers != null ||
                                source.size != null) ...[
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  if (source.seeders != null)
                                    _statChip(
                                      icon: Icons.upload_rounded,
                                      label: '${source.seeders} seeds',
                                      color: Colors.greenAccent,
                                    ),
                                  if (source.peers != null)
                                    _statChip(
                                      icon: Icons.people_outline_rounded,
                                      label: '${source.peers} peers',
                                      color: Colors.lightBlueAccent,
                                    ),
                                  if (source.size != null)
                                    _statChip(
                                      icon: Icons.sd_storage_outlined,
                                      label: source.size!,
                                      color: Colors.white70,
                                    ),
                                ],
                              ),
                            ],
                          ],
                        ),
                        onTap: () {
                          SettingsService.lightHaptic();
                          Navigator.pop(ctx);
                          _launchPlayer(
                            item,
                            targetEpisode,
                            source,
                            streams,
                            h.progressSeconds,
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _statChip({
    required IconData icon,
    required String label,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _launchPlayer(
    MediaItem item,
    Episode episode,
    StreamSource source,
    List<StreamSource> availableSources,
    int startSeconds,
  ) async {
    await FloatingPlayerService.closeAndDispose();
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PlayerScreen(
          item: item,
          episode: episode,
          source: source,
          availableSources: availableSources,
          startSeconds: startSeconds,
        ),
      ),
    );
    _loadAll(query: _searchController.text);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppSettings>(
      valueListenable: SettingsService.notifier,
      builder: (context, settings, _) {
        return AppBackgroundScaffold(
          appBar: AppBar(
            title: Text(_tabIndex == 0 ? 'Catálogo VOD' : 'Ver después'),
            actions: [
              IconButton(
                onPressed: () async {
                  SettingsService.lightHaptic();
                  await Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const AddonsScreen()),
                  );
                  _loadAll(query: _searchController.text);
                },
                icon: const Icon(Icons.extension_outlined),
                tooltip: 'Fuentes y Torrents',
              ),
              IconButton(
                onPressed: () {
                  SettingsService.lightHaptic();
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const SettingsScreen()),
                  );
                },
                icon: const Icon(Icons.tune),
                tooltip: 'Ajustes',
              ),
              IconButton(
                onPressed: () async {
                  SettingsService.lightHaptic();
                  await FloatingPlayerService.closeAndDispose();
                  _authService.signOut();
                },
                icon: const Icon(Icons.logout),
                tooltip: 'Cerrar sesión',
              ),
            ],
          ),
          body: _tabIndex == 0
              ? _buildExploreTab(settings)
              : _buildWatchlistTab(settings),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _tabIndex,
            onDestinationSelected: (index) {
              SettingsService.lightHaptic();
              setState(() => _tabIndex = index);
              if (index == 1) _loadAll(query: _searchController.text);
            },
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.explore_outlined),
                selectedIcon: Icon(Icons.explore),
                label: 'Explorar',
              ),
              NavigationDestination(
                icon: Icon(Icons.bookmark_border),
                selectedIcon: Icon(Icons.bookmark),
                label: 'Ver después',
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildExploreTab(AppSettings settings) {
    final accent = Theme.of(context).colorScheme.primary;
    final displayedCatalog = _filteredCatalog;
    final advCount = _activeAdvancedFiltersCount;

    return RefreshIndicator(
      onRefresh: () => _loadAll(query: _searchController.text),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  textInputAction: TextInputAction.search,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (value) {
                    SettingsService.lightHaptic();
                    _loadAll(query: value);
                  },
                  decoration: InputDecoration(
                    hintText: 'Buscar anime, película o OVA...',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _searchController.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              SettingsService.lightHaptic();
                              _searchController.clear();
                              _loadAll();
                            },
                          )
                        : null,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Badge(
                isLabelVisible: advCount > 0,
                label: Text('$advCount'),
                child: IconButton.filledTonal(
                  onPressed: _showFilterBottomSheet,
                  icon: const Icon(Icons.filter_list_rounded),
                  tooltip: 'Filtros avanzados',
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // chips rapidos por tipo de contenido
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _formatOptions.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, idx) {
                final fmt = _formatOptions[idx];
                return ChoiceChip(
                  label: Text(fmt),
                  selected: _selectedFormat == fmt,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) {
                    SettingsService.lightHaptic();
                    setState(() => _selectedFormat = fmt);
                  },
                );
              },
            ),
          ),
          const SizedBox(height: 16),
          if (_isLoading)
            const Padding(
              padding: EdgeInsets.only(top: 60),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            if (_history.isNotEmpty) ...[
              Text(
                'Continuar viendo',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 112,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _history.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (context, index) {
                    final h = _history[index];
                    final ratio = h.durationSeconds > 0
                        ? (h.progressSeconds / h.durationSeconds).clamp(0.0, 1.0)
                        : 0.0;

                    return GestureDetector(
                      onTap: () => _resumeFromHistory(h),
                      child: Card(
                        margin: EdgeInsets.zero,
                        child: Container(
                          width: 245,
                          padding: const EdgeInsets.all(10),
                          child: Row(
                            children: [
                              Stack(
                                alignment: Alignment.center,
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: h.posterUrl.isNotEmpty
                                        ? Image.network(
                                            h.posterUrl,
                                            width: 56,
                                            height: 86,
                                            fit: BoxFit.cover,
                                            errorBuilder: (_, __, ___) =>
                                                _miniPoster(),
                                          )
                                        : _miniPoster(),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.all(4),
                                    decoration: const BoxDecoration(
                                      color: Colors.black54,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.play_arrow_rounded,
                                      size: 20,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      h.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'T${h.season} • Ep ${h.episode}',
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 12,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(4),
                                      child: LinearProgressIndicator(
                                        value: ratio,
                                        minHeight: 4,
                                        backgroundColor: Colors.white12,
                                        color: accent,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 20),
            ],
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Catálogo (${displayedCatalog.length})',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  segments: const [
                    ButtonSegment<bool>(
                      value: true,
                      icon: Icon(Icons.grid_view_rounded, size: 18),
                    ),
                    ButtonSegment<bool>(
                      value: false,
                      icon: Icon(Icons.view_list_rounded, size: 18),
                    ),
                  ],
                  selected: {settings.isGridView},
                  onSelectionChanged: (selection) {
                    SettingsService.setGridView(selection.first);
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (displayedCatalog.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: Center(
                  child: Column(
                    children: [
                      const Text(
                        'Sin resultados con los filtros actuales.',
                        style: TextStyle(color: Colors.grey),
                      ),
                      if (_selectedFormat != 'Todos' || advCount > 0) ...[
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: () {
                            setState(() {
                              _selectedFormat = 'Todos';
                              _selectedGenre = 'Todos';
                              _selectedYear = 'Todos';
                              _sortBy = 'Relevancia';
                            });
                          },
                          child: const Text('Restablecer filtros'),
                        ),
                      ],
                    ],
                  ),
                ),
              )
            else
              _buildMediaCollection(
                displayedCatalog,
                settings.isGridView,
                settings.gridColumns,
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildWatchlistTab(AppSettings settings) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_watchlist.isEmpty) {
      return const Center(
        child: Text(
          'Tu lista de Ver después está vacía.',
          style: TextStyle(color: Colors.grey),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Guardados (${_watchlist.length})',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            SegmentedButton<bool>(
              showSelectedIcon: false,
              style: const ButtonStyle(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              segments: const [
                ButtonSegment<bool>(
                  value: true,
                  icon: Icon(Icons.grid_view_rounded, size: 18),
                ),
                ButtonSegment<bool>(
                  value: false,
                  icon: Icon(Icons.view_list_rounded, size: 18),
                ),
              ],
              selected: {settings.isGridView},
              onSelectionChanged: (selection) {
                SettingsService.setGridView(selection.first);
              },
            ),
          ],
        ),
        const SizedBox(height: 12),
        _buildMediaCollection(
          _watchlist,
          settings.isGridView,
          settings.gridColumns,
        ),
      ],
    );
  }

  Widget _buildMediaCollection(
    List<MediaItem> items,
    bool isGrid,
    int columns,
  ) {
    if (isGrid) {
      final spacing = columns >= 4 ? 8.0 : 12.0;
      final titleSize = columns >= 4 ? 11.0 : (columns == 3 ? 12.0 : 13.0);

      return GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          childAspectRatio: 0.66,
          crossAxisSpacing: spacing,
          mainAxisSpacing: spacing,
        ),
        itemCount: items.length,
        itemBuilder: (context, index) {
          final item = items[index];
          return GestureDetector(
            onTap: () => _openDetail(item),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(columns >= 4 ? 10 : 14),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  item.posterUrl.isNotEmpty
                      ? Image.network(
                          item.posterUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => _posterFallback(),
                        )
                      : _posterFallback(),
                  if (item.releaseYear.isNotEmpty && columns <= 3)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black87,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          item.releaseYear,
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Container(
                      padding: EdgeInsets.fromLTRB(
                        columns >= 4 ? 6 : 10,
                        18,
                        columns >= 4 ? 6 : 10,
                        columns >= 4 ? 6 : 10,
                      ),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, Colors.black87],
                        ),
                      ),
                      child: Text(
                        item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: titleSize,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    }

    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final item = items[index];
        final metaParts = [
          if (item.format.isNotEmpty) item.format.toUpperCase(),
          if (item.releaseYear.isNotEmpty) item.releaseYear,
          if (item.rating.isNotEmpty) '★ ${item.rating}',
        ];

        return Card(
          margin: EdgeInsets.zero,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => _openDetail(item),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: item.posterUrl.isNotEmpty
                        ? Image.network(
                            item.posterUrl,
                            width: 68,
                            height: 98,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => _miniPoster(),
                          )
                        : _miniPoster(),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          metaParts.isNotEmpty
                              ? metaParts.join(' • ')
                              : item.mediaType.toUpperCase(),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          item.description.isNotEmpty
                              ? item.description
                              : 'Toca para ver episodios y fuentes disponibles.',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.white70,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right, color: Colors.white54),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _posterFallback() {
    return Container(
      color: Colors.white10,
      child: const Icon(Icons.movie_outlined, size: 36),
    );
  }

  Widget _miniPoster() {
    return Container(
      width: 56,
      height: 86,
      color: Colors.white10,
      child: const Icon(Icons.movie_outlined, size: 24),
    );
  }
}