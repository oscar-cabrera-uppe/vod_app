import 'package:material_ui/material_ui.dart';
import '../models/media_item.dart';
import '../models/watch_progress.dart';
import '../services/addon_engine_service.dart';
import '../services/auth_service.dart';
import '../services/database_service.dart';
import 'addons_screen.dart';
import 'detail_screen.dart';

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
      // mantiene estado vacio si hay error de red
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _openDetail(MediaItem item) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => DetailScreen(item: item)),
    );
    _loadAll(query: _searchController.text);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_tabIndex == 0 ? 'Catálogo VOD' : 'Ver después'),
        actions: [
          IconButton(
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const AddonsScreen()),
              );
              _loadAll(query: _searchController.text);
            },
            icon: const Icon(Icons.extension),
            tooltip: 'Gestionar Addons',
          ),
          IconButton(
            onPressed: () => _authService.signOut(),
            icon: const Icon(Icons.logout),
            tooltip: 'Cerrar sesión',
          ),
        ],
      ),
      body: _tabIndex == 0 ? _buildExploreTab() : _buildWatchlistTab(),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (index) {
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
  }

  Widget _buildExploreTab() {
    return RefreshIndicator(
      onRefresh: () => _loadAll(query: _searchController.text),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _searchController,
            textInputAction: TextInputAction.search,
            onSubmitted: (value) => _loadAll(query: value),
            decoration: InputDecoration(
              hintText: 'Buscar anime o serie...',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _searchController.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        _searchController.clear();
                        _loadAll();
                      },
                    )
                  : null,
              border: const OutlineInputBorder(),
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
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 120,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _history.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (context, index) {
                    final h = _history[index];
                    return GestureDetector(
                      onTap: () => _openDetail(
                        MediaItem(
                          id: h.mediaId,
                          addonKey: h.addonKey,
                          title: h.title,
                          posterUrl: h.posterUrl,
                        ),
                      ),
                      child: Container(
                        width: 210,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.white10,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              h.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'T${h.season} • Ep ${h.episode}',
                              style: const TextStyle(color: Colors.white70),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Minuto ${(h.progressSeconds ~/ 60)}:${(h.progressSeconds % 60).toString().padLeft(2, '0')}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Colors.lightBlueAccent,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 20),
            ],
            Text(
              'Catálogo',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 10),
            if (_catalog.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(
                  child: Text(
                    'Sin resultados. Verifica tus addons activos.',
                    style: TextStyle(color: Colors.grey),
                  ),
                ),
              )
            else
              _buildMediaGrid(_catalog),
          ],
        ],
      ),
    );
  }

  Widget _buildWatchlistTab() {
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
    return Padding(
      padding: const EdgeInsets.all(16),
      child: _buildMediaGrid(_watchlist),
    );
  }

  Widget _buildMediaGrid(List<MediaItem> items) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        childAspectRatio: 0.66,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        return GestureDetector(
          onTap: () => _openDetail(item),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Stack(
              fit: StackFit.expand,
              children: [
                item.posterUrl.isNotEmpty
                    ? Image.network(
                        item.posterUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Container(
                          color: Colors.white10,
                          child: const Icon(Icons.movie_outlined),
                        ),
                      )
                    : Container(
                        color: Colors.white10,
                        child: const Icon(Icons.movie_outlined),
                      ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    color: Colors.black87,
                    child: Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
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
}