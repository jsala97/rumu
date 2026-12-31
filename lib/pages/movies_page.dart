import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../data/iptv_source.dart';
import 'player_page.dart';
import '../data/category_prefs.dart';
import '../data/favorites_store.dart';
import '../data/tmdb.dart';

class MoviesPage extends StatefulWidget {
  final IptvSource source;
  final String accountId;

  const MoviesPage({super.key, required this.source, required this.accountId});

  @override
  State<MoviesPage> createState() => _MoviesPageState();
}

class _MoviesPageState extends State<MoviesPage> {
  late Future<void> _load = _fetch();
  List<Category> _categories = [];
  List<Movie> _movies = [];
  String? _selectedCat;
  String _search = '';
  String _sort = 'recent';
  final _searchCtrl = TextEditingController();
  Timer? _searchTimer;

  CategoryPrefs _catPrefs = CategoryPrefs({}, []);

  static const _favCat = '__fav__';
  Set<String> _favs = {};

  @override
  void dispose() {
    _searchTimer?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _reloadCatalog() async {
    await widget.source.clearCache();
    if (!mounted) return;
    setState(() => _load = _fetch());
  }

  void _onSearchChanged(String v) {
    _searchTimer?.cancel();
    _searchTimer = Timer(const Duration(milliseconds: 200), () {
      if (mounted) setState(() => _search = v);
    });
  }

  Future<void> _fetch() async {
    final results = await Future.wait([
      widget.source.vodCategories(),
      widget.source.movies(),
    ]);
    _categories = results[0] as List<Category>;
    final movies = results[1] as List<Movie>;
    // Lo más reciente primero.
    movies.sort((a, b) => (b.added ?? 0).compareTo(a.added ?? 0));
    _movies = movies;
    _catPrefs = await CategoryPrefs.load(widget.accountId, 'movies');

    _favs = await FavoritesStore.load(widget.accountId);
  }

  Future<void> _manageCats() async {
    final res = await manageCategories(context, _categories, _catPrefs);
    if (res == null) return;
    await res.save(widget.accountId, 'movies');
    if (!mounted) return;
    setState(() {
      _catPrefs = res;
      if (_selectedCat != null && res.hidden.contains(_selectedCat)) {
        _selectedCat = null;
      }
    });
  }

  Future<void> _toggleFav(Movie m) async {
    final s = await FavoritesStore.toggle(widget.accountId, 'm${m.id}');
    if (mounted) setState(() => _favs = s);
  }


  Widget _poster(String? url) {
    const placeholder = Center(child: Icon(Icons.movie, size: 40));
    if (url == null) return placeholder;
    return Image.network(
      url,
      fit: BoxFit.cover,
      cacheWidth: 300,
      errorBuilder: (_, _, _) => placeholder,
    );
  }

  void _play(Movie m) {
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlayerPage(
          channels: [Channel('m${m.id}', m.name, m.categoryId, m.url)],
          startIndex: 0,
          accountId: widget.accountId,
        ),
      ),
    );
  }

    Widget _providerBlock(Movie m, MovieInfo i) {
    final meta = [
      i.releaseDate,
      i.duration,
      if (m.rating != null) '★ ${m.rating}',
      i.genre,
    ].whereType<String>().where((s) => s.isNotEmpty).join('  ·  ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (meta.isNotEmpty) Text(meta),
        if (i.plot != null) ...[const SizedBox(height: 12), Text(i.plot!)],
        if (i.director != null) ...[
          const SizedBox(height: 12),
          Text('Director: ${i.director}'),
        ],
        if (i.cast != null) ...[
          const SizedBox(height: 8),
          Text('Reparto: ${i.cast}'),
        ],
      ],
    );
  }

  Future<(MovieInfo?, TmdbInfo?)> _loadInfo(Movie m) async {
    final pf = widget.source
        .movieInfo(m)
        .then<MovieInfo?>((v) => v, onError: (_) => null);
    final tf = Tmdb.lookup('movie', m.name);
    return (await pf, await tf);
  }

  void _open(Movie m) {
    final future = _loadInfo(m);
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) {
          final isFav = _favs.contains('m${m.id}');
          return AlertDialog(
            title: Row(
              children: [
                Expanded(child: Text(m.name)),
                IconButton(
                  tooltip:
                      isFav ? 'Quitar de favoritas' : 'Añadir a favoritas',
                  icon: Icon(
                    isFav ? Icons.star : Icons.star_border,
                    color: Colors.amber,
                  ),
                  onPressed: () async {
                    await _toggleFav(m);
                    setDialog(() {});
                  },
                ),
              ],
            ),
            content: SizedBox(
          width: 640,
          height: 360,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 180,
                height: 270,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: _poster(m.icon),
                ),
              ),
              const SizedBox(width: 20),
              Expanded(
                child: FutureBuilder<(MovieInfo?, TmdbInfo?)>(
                  future: future,
                  builder: (context, snap) {
                    if (snap.connectionState != ConnectionState.done) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final provider = snap.data?.$1;
                    final tmdb = snap.data?.$2;
                    if (tmdb != null) {
                      return SingleChildScrollView(child: TmdbBlock(tmdb));
                    }
                    if (provider != null) {
                      return SingleChildScrollView(
                        child: _providerBlock(m, provider),
                      );
                    }
                    return const Text('No hay más información de esta película.');
                  },
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cerrar'),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.play_arrow),
            label: const Text('Reproducir'),
            onPressed: () {
              Navigator.pop(ctx);
              _play(m);
            },
          ),
        ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Películas'),
        actions: [
          IconButton(
            tooltip: 'Recargar películas',
            icon: const Icon(Icons.sync),
            onPressed: _reloadCatalog,
          ),
          IconButton(
            tooltip: 'Gestionar categorías',
            icon: const Icon(Icons.tune),
            onPressed: _manageCats,
          ),
        ],
      ),
      body: FutureBuilder<void>(
        future: _load,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Center(child: Text('Error: ${safeError(snap.error!)}'));
          }
          if (_movies.isEmpty) {
            return const Center(
              child: Text('Esta cuenta no tiene películas.'),
            );
          }

          final q = _search.toLowerCase();
          final visible = _movies.where((m) {
            final inCat = _selectedCat == null
                ? !_catPrefs.hidden.contains(m.categoryId)
                : _selectedCat == _favCat
                    ? _favs.contains('m${m.id}')
                    : m.categoryId == _selectedCat;
            return inCat && m.name.toLowerCase().contains(q);
          }).toList();

          if (_sort == 'rating') {
            visible.sort((a, b) =>
                (double.tryParse(b.rating ?? '') ?? -1)
                    .compareTo(double.tryParse(a.rating ?? '') ?? -1));
          } else if (_sort == 'name') {
            visible.sort(
                (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
          }

          return Row(
            children: [
              SizedBox(
                width: 260,
                child: ListView(
                  children: [
                    ListTile(
                      title: const Text('Todas'),
                      selected: _selectedCat == null,
                      onTap: () => setState(() => _selectedCat = null),
                    ),
                    ListTile(
                      leading: const Icon(Icons.star),
                      title: Text(
                        'Favoritas (${_favs.where((k) => k.startsWith('m')).length})',
                      ),
                      selected: _selectedCat == _favCat,
                      onTap: () => setState(() => _selectedCat = _favCat),
                    ),
                    for (final cat in _catPrefs.apply(_categories))
                      ListTile(
                        title: Text(cat.name),
                        selected: _selectedCat == cat.id,
                        onTap: () => setState(() => _selectedCat = cat.id),
                      ),
                  ],
                ),
              ),
              const VerticalDivider(width: 1),
              Expanded(
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _searchCtrl,
                              decoration: InputDecoration(
                                prefixIcon: const Icon(Icons.search),
                                hintText: 'Buscar película (${visible.length})',
                                suffixIcon: _searchCtrl.text.isEmpty
                                    ? null
                                    : IconButton(
                                        tooltip: 'Limpiar búsqueda',
                                        icon: const Icon(Icons.close, size: 18),
                                        onPressed: () {
                                          _searchCtrl.clear();
                                          _searchTimer?.cancel();
                                          setState(() => _search = '');
                                        },
                                      ),
                              ),
                              onChanged: _onSearchChanged,
                            ),
                          ),
                          const SizedBox(width: 8),
                          DropdownButton<String>(
                            value: _sort,
                            items: const [
                              DropdownMenuItem(
                                value: 'recent',
                                child: Text('Recientes'),
                              ),
                              DropdownMenuItem(
                                value: 'rating',
                                child: Text('Mejor valoradas'),
                              ),
                              DropdownMenuItem(
                                value: 'name',
                                child: Text('Nombre A-Z'),
                              ),
                            ],
                            onChanged: (v) {
                              if (v != null) setState(() => _sort = v);
                            },
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: GridView.builder(
                        padding: const EdgeInsets.all(12),
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 170,
                          childAspectRatio: 0.6,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                        ),
                        itemCount: visible.length,
                        itemBuilder: (context, i) {
                          final m = visible[i];
                          final ratingVal = double.tryParse(m.rating ?? '');
                          return InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => _open(m),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(12),
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .surfaceContainerHighest,
                                      ),
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          _poster(m.icon),
                                          if (ratingVal != null && ratingVal > 0)
                                            Positioned(
                                              top: 6,
                                              left: 6,
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 6,
                                                  vertical: 2,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: Colors.black
                                                      .withValues(alpha: 0.72),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                ),
                                                child: Text(
                                                  '★ ${ratingVal.toStringAsFixed(1)}',
                                                  style: const TextStyle(
                                                    color: Colors.amber,
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          Positioned(
                                            top: 2,
                                            right: 2,
                                            child: IconButton(
                                              iconSize: 18,
                                              style: IconButton.styleFrom(
                                                backgroundColor: Colors.black54,
                                              ),
                                              icon: Icon(
                                                _favs.contains('m${m.id}')
                                                    ? Icons.star
                                                    : Icons.star_border,
                                                color: Colors.amber,
                                              ),
                                              onPressed: () => _toggleFav(m),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  m.name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}