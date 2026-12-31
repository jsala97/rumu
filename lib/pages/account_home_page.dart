import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'channels_page.dart';
import '../data/iptv_source.dart';
import '../data/settings.dart';
import 'movies_page.dart';
import 'player_page.dart';
import 'series_page.dart';
import 'continue_page.dart';

class AccountHomePage extends StatefulWidget {
  final IptvSource source;
  final String accountId;
  final String? epgUrl;

  const AccountHomePage({
    super.key,
    required this.source,
    required this.accountId,
    this.epgUrl,
  });

  @override
  State<AccountHomePage> createState() => _AccountHomePageState();
}

class _AccountHomePageState extends State<AccountHomePage> {
  int _index = 0;
  bool _moviesOpened = false;
  bool _seriesOpened = false;

  void _showAccountInfo(AccountInfo info) {
    final exp = info.expDate?.toLocal();
    String expText;
    if (exp == null) {
      expText = 'Sin caducidad';
    } else {
      final d = exp.day.toString().padLeft(2, '0');
      final m = exp.month.toString().padLeft(2, '0');
      final days = exp.difference(DateTime.now()).inDays;
      final suffix = days >= 0 ? ' ($days días)' : ' (caducada)';
      expText = '$d/$m/${exp.year}$suffix';
    }
    final conns = (info.activeCons != null && info.maxConnections != null)
        ? '${info.activeCons} / ${info.maxConnections}'
        : info.maxConnections != null
            ? 'Máx. ${info.maxConnections}'
            : null;

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Estado de la cuenta'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (info.status != null) Text('Estado: ${info.status}'),
            const SizedBox(height: 6),
            Text('Caducidad: $expText'),
            if (conns != null) ...[
              const SizedBox(height: 6),
              Text('Conexiones: $conns'),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  }

  void _openGlobalSearch() {
    showDialog<void>(
      context: context,
      builder: (_) => _GlobalSearchDialog(
        source: widget.source,
        accountId: widget.accountId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final channels = ChannelsPage(
      source: widget.source,
      accountId: widget.accountId,
      epgUrl: widget.epgUrl,
    );
    if (!widget.source.supportsVod) return channels;
    final info = widget.source.accountInfo;

    final stack = IndexedStack(
      index: _index,
      children: [
        channels,
        _moviesOpened
            ? MoviesPage(
                source: widget.source,
                accountId: widget.accountId,
              )
            : const SizedBox.shrink(),
        _seriesOpened
            ? SeriesPage(
                source: widget.source,
                accountId: widget.accountId,
              )
            : const SizedBox.shrink(),
        _index == 3
            ? ContinuePage(
                source: widget.source,
                accountId: widget.accountId,
              )
            : const SizedBox.shrink(),
      ],
    );

    final compact = MediaQuery.sizeOf(context).width < 700;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true):
            _openGlobalSearch,
      },
      child: Focus(
        autofocus: true,
        child: compact
            ? Scaffold(
                body: stack,
                bottomNavigationBar: NavigationBar(
                  selectedIndex: _index,
                  onDestinationSelected: (i) => setState(() {
                    _index = i;
                    if (i == 1) _moviesOpened = true;
                    if (i == 2) _seriesOpened = true;
                  }),
                  destinations: const [
                    NavigationDestination(
                      icon: Icon(Icons.live_tv),
                      label: 'Directo',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.movie),
                      label: 'Películas',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.tv),
                      label: 'Series',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.history),
                      label: 'Continuar',
                    ),
                  ],
                ),
              )
            : Scaffold(
                body: Row(
                  children: [
                    NavigationRail(
                      selectedIndex: _index,
                      labelType: NavigationRailLabelType.all,
                      leading: Padding(
                        padding: const EdgeInsets.only(top: 8, bottom: 4),
                        child: IconButton(
                          tooltip: 'Búsqueda global (Ctrl+K)',
                          icon: const Icon(Icons.search),
                          onPressed: _openGlobalSearch,
                        ),
                      ),
                      onDestinationSelected: (i) => setState(() {
                        _index = i;
                        if (i == 1) _moviesOpened = true;
                        if (i == 2) _seriesOpened = true;
                      }),
                      trailing: Expanded(
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (info != null)
                                  IconButton(
                                    tooltip: 'Estado de la cuenta',
                                    icon: const Icon(Icons.badge_outlined),
                                    onPressed: () => _showAccountInfo(info),
                                  ),
                                IconButton(
                                  tooltip: 'Cambiar de cuenta',
                                  icon: const Icon(Icons.logout),
                                  onPressed: () => Navigator.of(context).pop(),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      destinations: const [
                        NavigationRailDestination(
                          icon: Icon(Icons.live_tv),
                          label: Text('En directo'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.movie),
                          label: Text('Películas'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.tv),
                          label: Text('Series'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.history),
                          label: Text('Continuar'),
                        ),
                      ],
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(child: stack),
                  ],
                ),
              ),
      ),
    );
  }
}

class _SearchHit {
  final String kind; // 'Directo', 'Película', 'Serie'
  final String title;
  final IconData icon;
  final Channel? channel;
  final Movie? movie;
  final Series? series;

  _SearchHit({
    required this.kind,
    required this.title,
    required this.icon,
    this.channel,
    this.movie,
    this.series,
  });
}

class _GlobalSearchDialog extends StatefulWidget {
  final IptvSource source;
  final String accountId;
  const _GlobalSearchDialog({required this.source, required this.accountId});

  @override
  State<_GlobalSearchDialog> createState() => _GlobalSearchDialogState();
}

class _GlobalSearchDialogState extends State<_GlobalSearchDialog> {
  final _ctrl = TextEditingController();
  List<Channel> _channels = [];
  List<Movie> _movies = [];
  List<Series> _series = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final res = await Future.wait([
        widget.source.liveStreams(),
        widget.source.movies(),
        widget.source.seriesList(),
      ]);
      if (!mounted) return;
      setState(() {
        _channels = res[0] as List<Channel>;
        _movies = res[1] as List<Movie>;
        _series = res[2] as List<Series>;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = safeError(e);
          _loading = false;
        });
      }
    }
  }

  List<_SearchHit> _results() {
    final q = _ctrl.text.trim().toLowerCase();
    if (q.length < 2) return const [];
    final out = <_SearchHit>[];
    for (final c in _channels) {
      if (c.name.toLowerCase().contains(q)) {
        out.add(_SearchHit(
          kind: 'Directo',
          title: displayName(c.name),
          icon: Icons.live_tv,
          channel: c,
        ));
        if (out.length >= 25) break;
      }
    }
    var mCount = 0;
    for (final m in _movies) {
      if (m.name.toLowerCase().contains(q)) {
        out.add(_SearchHit(
          kind: 'Película',
          title: m.name,
          icon: Icons.movie,
          movie: m,
        ));
        if (++mCount >= 25) break;
      }
    }
    var sCount = 0;
    for (final s in _series) {
      if (s.name.toLowerCase().contains(q)) {
        out.add(_SearchHit(
          kind: 'Serie',
          title: s.name,
          icon: Icons.tv,
          series: s,
        ));
        if (++sCount >= 25) break;
      }
    }
    return out;
  }

  Future<void> _openHit(_SearchHit h) async {
    final nav = Navigator.of(context);
    if (h.channel != null) {
      nav.pop();
      nav.push(MaterialPageRoute(
        builder: (_) => PlayerPage(channels: [h.channel!], startIndex: 0),
      ));
      return;
    }
    if (h.movie != null) {
      final m = h.movie!;
      nav.pop();
      nav.push(MaterialPageRoute(
        builder: (_) => PlayerPage(
          channels: [Channel('m${m.id}', m.name, m.categoryId, m.url)],
          startIndex: 0,
          accountId: widget.accountId,
        ),
      ));
      return;
    }
    if (h.series != null) {
      final s = h.series!;
      final epsFuture = widget.source.episodes(s);
      nav.pop();
      if (!mounted) return;
      await showDialog<void>(
        context: nav.context,
        builder: (ctx) => AlertDialog(
          title: Text(s.name),
          content: SizedBox(
            width: 480,
            height: 360,
            child: FutureBuilder<List<Episode>>(
              future: epsFuture,
              builder: (_, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                final eps = snap.data;
                if (snap.hasError || eps == null || eps.isEmpty) {
                  return const Text('No hay episodios disponibles.');
                }
                eps.sort((a, b) {
                  final c = a.season.compareTo(b.season);
                  return c != 0 ? c : a.number.compareTo(b.number);
                });
                return ListView.builder(
                  itemCount: eps.length,
                  itemBuilder: (_, i) {
                    final e = eps[i];
                    return ListTile(
                      dense: true,
                      leading: Text('T${e.season}E${e.number}'),
                      title: Text(e.title),
                      onTap: () {
                        Navigator.pop(ctx);
                        nav.push(MaterialPageRoute(
                          builder: (_) => PlayerPage(
                            channels: [
                              for (final ep in eps)
                                Channel(
                                  'e${ep.id}',
                                  '${s.name} · T${ep.season}E${ep.number} ${ep.title}',
                                  s.id,
                                  ep.url,
                                ),
                            ],
                            startIndex: i,
                            accountId: widget.accountId,
                          ),
                        ));
                      },
                    );
                  },
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cerrar'),
            ),
          ],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hits = _loading ? const <_SearchHit>[] : _results();

    return AlertDialog(
      title: const Text('Búsqueda global'),
      content: SizedBox(
        width: 560,
        height: 420,
        child: Column(
          children: [
            TextField(
              controller: _ctrl,
              autofocus: true,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Buscar canales, películas o series...',
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Center(child: Text('Error: $_error'))
                      : _ctrl.text.trim().length < 2
                          ? Center(
                              child: Text(
                                'Escribe al menos 2 letras para buscar en todo el catálogo.',
                                style: TextStyle(color: cs.onSurfaceVariant),
                              ),
                            )
                          : hits.isEmpty
                              ? const Center(child: Text('Sin resultados.'))
                              : ListView.builder(
                                  itemCount: hits.length,
                                  itemBuilder: (_, i) {
                                    final h = hits[i];
                                    return ListTile(
                                      dense: true,
                                      leading: Icon(h.icon, size: 20),
                                      title: Text(
                                        h.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      trailing: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: cs.primary
                                              .withValues(alpha: 0.14),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          h.kind,
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: cs.primary,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      onTap: () => _openHit(h),
                                    );
                                  },
                                ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cerrar'),
        ),
      ],
    );
  }
}