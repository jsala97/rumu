import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../data/category_prefs.dart';
import '../data/favorites_store.dart';
import '../data/iptv_source.dart';
import 'player_page.dart';
import '../data/tmdb.dart';

class SeriesPage extends StatefulWidget {
  final IptvSource source;
  final String accountId;
  const SeriesPage({super.key, required this.source, required this.accountId});

  @override
  State<SeriesPage> createState() => _SeriesPageState();
}

class _SeriesPageState extends State<SeriesPage> {
  static const _favCat = '__fav__';

  late Future<void> _load = _fetch();
  List<Category> _cats = [];
  List<Series> _items = [];
  Set<String> _favs = {};
  CategoryPrefs _catPrefs = CategoryPrefs({}, []);
  String? _cat;
  String _q = '';
  String _sort = 'recent';
  final _searchCtrl = TextEditingController();
  Timer? _searchTimer;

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
      if (mounted) setState(() => _q = v);
    });
  }

  Future<void> _fetch() async {
    final r = await Future.wait([
      widget.source.seriesCategories(),
      widget.source.seriesList(),
    ]);
    _cats = r[0] as List<Category>;
    final l = r[1] as List<Series>;
    l.sort((a, b) => (b.added ?? 0).compareTo(a.added ?? 0));
    _items = l;
    _favs = await FavoritesStore.load(widget.accountId);
    _catPrefs = await CategoryPrefs.load(widget.accountId, 'series');
  }

  Future<void> _manageCats() async {
    final res = await manageCategories(context, _cats, _catPrefs);
    if (res == null) return;
    await res.save(widget.accountId, 'series');
    if (!mounted) return;
    setState(() {
      _catPrefs = res;
      if (_cat != null && res.hidden.contains(_cat)) _cat = null;
    });
  }

  Future<void> _toggleFav(Series s) async {
    final favs = await FavoritesStore.toggle(widget.accountId, 's${s.id}');
    if (mounted) setState(() => _favs = favs);
  }

  Widget _cover(String? url) {
    const placeholder = Center(child: Icon(Icons.tv, size: 40));
    if (url == null) return placeholder;
    return Image.network(
      url,
      fit: BoxFit.cover,
      cacheWidth: 300,
      errorBuilder: (context, error, stack) => placeholder,
    );
  }

  void _play(Series s, List<Episode> eps, int i) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlayerPage(
          channels: [
            for (final e in eps)
              Channel(
                'e${e.id}',
                '${s.name} · T${e.season}E${e.number} ${e.title}',
                s.id,
                e.url,
              ),
          ],
          startIndex: i,
          accountId: widget.accountId,
        ),
      ),
    );
  }

  // Lista de temporadas y episodios dentro del cuadro de una serie.
  Widget _episodesView(BuildContext ctx, Series s, List<Episode> eps, TmdbInfo? tmdb) {
    eps.sort((a, b) {
      final c = a.season.compareTo(b.season);
      return c != 0 ? c : a.number.compareTo(b.number);
    });
    final seasons = eps.map((e) => e.season).toSet().toList()..sort();

    return ListView(
      children: [
        if (tmdb != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: TmdbBlock(tmdb),
          )
        else if (s.plot != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(s.plot!, maxLines: 4, overflow: TextOverflow.ellipsis),
          ),
        for (final n in seasons) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: Text(
              'Temporada $n',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          for (final e in eps.where((e) => e.season == n))
            ListTile(
              dense: true,
              leading: Text('${e.number}'),
              title: Text(e.title),
              onTap: () {
                Navigator.pop(ctx);
                _play(s, eps, eps.indexOf(e));
              },
            ),
        ],
      ],
    );
  }

  Future<(List<Episode>, TmdbInfo?)> _loadSeries(Series s) async {
    final tf = Tmdb.lookup('tv', s.name);
    final eps = await widget.source.episodes(s);
    return (eps, await tf);
  }

  void _open(Series s) {
    final future = _loadSeries(s);
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) {
          final isFav = _favs.contains('s${s.id}');
          return AlertDialog(
            title: Row(
              children: [
                Expanded(child: Text(s.name)),
                IconButton(
                  tooltip:
                      isFav ? 'Quitar de favoritas' : 'Añadir a favoritas',
                  icon: Icon(
                    isFav ? Icons.star : Icons.star_border,
                    color: Colors.amber,
                  ),
                  onPressed: () async {
                    await _toggleFav(s);
                    setDialog(() {});
                  },
                ),
              ],
            ),
            content: SizedBox(
          width: 680,
          height: 420,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 160,
                height: 240,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: _cover(s.cover),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: FutureBuilder<(List<Episode>, TmdbInfo?)>(
                  future: future,
                  builder: (context, snap) {
                    if (snap.connectionState != ConnectionState.done) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final eps = snap.data?.$1;
                    if (snap.hasError || eps == null || eps.isEmpty) {
                      return const Text('No hay episodios disponibles.');
                    }
                    return _episodesView(ctx, s, eps, snap.data?.$2);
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
        ],
          );
        },
      ),
    );
  }  

  Widget _sidebar({bool closeDrawer = false}) {
    void pick(String? cat) {
      setState(() => _cat = cat);
      if (closeDrawer) Navigator.of(context).pop();
    }

    final favCount = _favs.where((k) => k.startsWith('s')).length;
    return SizedBox(
      width: 260,
      child: ListView(
        children: [
          ListTile(
            title: const Text('Todas'),
            selected: _cat == null,
            onTap: () => pick(null),
          ),
          ListTile(
            leading: const Icon(Icons.star),
            title: Text('Favoritas ($favCount)'),
            selected: _cat == _favCat,
            onTap: () => pick(_favCat),
          ),
          for (final c in _catPrefs.apply(_cats))
            ListTile(
              title: Text(c.name),
              selected: _cat == c.id,
              onTap: () => pick(c.id),
            ),
        ],
      ),
    );
  }

  // Un cartel con su estrella de favorita, valoración y título.
  Widget _tile(Series s) {
    final fav = _favs.contains('s${s.id}');
    final ratingVal = double.tryParse(s.rating ?? '');
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => _open(s),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _cover(s.cover),
                    if (ratingVal != null && ratingVal > 0)
                      Positioned(
                        top: 6,
                        left: 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(6),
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
                          fav ? Icons.star : Icons.star_border,
                          color: Colors.amber,
                        ),
                        onPressed: () => _toggleFav(s),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            s.name,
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
  }

  Widget _grid(List<Series> visible) {
    return GridView.builder(
      padding: const EdgeInsets.all(12),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 170,
        childAspectRatio: 0.6,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemCount: visible.length,
      itemBuilder: (context, i) => _tile(visible[i]),
    );
  }

  Widget _content(bool compact) {
    final q = _q.toLowerCase();
    final visible = _items.where((s) {
      final inCat = _cat == null
          ? !_catPrefs.hidden.contains(s.categoryId)
          : _cat == _favCat
              ? _favs.contains('s${s.id}')
              : s.categoryId == _cat;
      return inCat && s.name.toLowerCase().contains(q);
    }).toList();

    if (_sort == 'rating') {
      visible.sort((a, b) => (double.tryParse(b.rating ?? '') ?? -1)
          .compareTo(double.tryParse(a.rating ?? '') ?? -1));
    } else if (_sort == 'name') {
      visible
          .sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    }

    final mainContent = Column(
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
                    hintText: 'Buscar serie (${visible.length})',
                    suffixIcon: _searchCtrl.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Limpiar búsqueda',
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () {
                              _searchCtrl.clear();
                              _searchTimer?.cancel();
                              setState(() => _q = '');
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
        Expanded(child: _grid(visible)),
      ],
    );

    if (compact) return mainContent;

    return Row(
      children: [
        _sidebar(),
        const VerticalDivider(width: 1),
        Expanded(child: mainContent),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 700;
    return Scaffold(
      drawer: compact
          ? Drawer(child: SafeArea(child: _sidebar(closeDrawer: true)))
          : null,
      appBar: AppBar(
        title: const Text('Series'),
        actions: [
          IconButton(
            tooltip: 'Recargar series',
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
          if (_items.isEmpty) {
            return const Center(child: Text('Esta cuenta no tiene series.'));
          }
          return _content(compact);
        },
      ),
    );
  }
}