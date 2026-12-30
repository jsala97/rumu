import 'package:material_ui/material_ui.dart';
import 'channels_page.dart';
import '../data/iptv_source.dart';
import 'movies_page.dart';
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

  @override
  Widget build(BuildContext context) {
    final channels = ChannelsPage(
      source: widget.source,
      accountId: widget.accountId,
      epgUrl: widget.epgUrl,
    );
    if (!widget.source.supportsVod) return channels;
    final info = widget.source.accountInfo;

    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            selectedIndex: _index,
            labelType: NavigationRailLabelType.all,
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
          Expanded(
            child: IndexedStack(
              index: _index,
              children: [
                channels,
                _moviesOpened
                    ? MoviesPage(source: widget.source, accountId: widget.accountId)
                    : const SizedBox.shrink(),
                _seriesOpened
                    ? SeriesPage(source: widget.source, accountId: widget.accountId)
                    : const SizedBox.shrink(),
                _index == 3
                    ? ContinuePage(source: widget.source, accountId: widget.accountId)
                    : const SizedBox.shrink(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}