import 'package:material_ui/material_ui.dart';
import '../data/account.dart';
import '../data/net_test.dart';
import '../data/server_test.dart';

class ServerPickerPage extends StatefulWidget {
  final Account account;
  const ServerPickerPage({super.key, required this.account});

  @override
  State<ServerPickerPage> createState() => _ServerPickerPageState();
}

class _ServerPickerPageState extends State<ServerPickerPage> {
  final Map<String, ServerResult> _results = {};
  bool _testing = false;
  String? _testingServer;
  int _doneCount = 0;
  CancelToken? _cancel;

  @override
  void dispose() {
    _cancel?.cancel();
    super.dispose();
  }

  void _stop() {
    _cancel?.cancel();
    setState(() {
      _testing = false;
      _testingServer = null;
    });
  }

  Future<void> _testOne(String server) async {
    if (_testing) return;
    final cancel = CancelToken();
    _cancel = cancel;
    setState(() {
      _testing = true;
      _testingServer = server;
      _doneCount = 0;
    });
    final r = await testServer(
      server,
      widget.account.user,
      widget.account.pass,
      cancel: cancel,
    );
    if (!mounted || cancel.cancelled) return;
    setState(() {
      _results[server] = r;
      _testing = false;
      _testingServer = null;
      _doneCount = 1;
    });
  }

  Future<void> _testAll() async {
    final cancel = CancelToken();
    _cancel = cancel;
    setState(() {
      _testing = true;
      _doneCount = 0;
      _results.clear();
    });
    // Uno detrás de otro, para que no se roben ancho de banda entre ellos.
    for (final s in widget.account.servers) {
      if (!mounted || cancel.cancelled) return;
      setState(() => _testingServer = s);
      final r = await testServer(
        s,
        widget.account.user,
        widget.account.pass,
        cancel: cancel,
      );
      if (!mounted || cancel.cancelled) return;
      setState(() {
        _results[s] = r;
        _doneCount++;
      });
    }
    if (mounted) {
      setState(() {
        _testing = false;
        _testingServer = null;
      });
    }
  }

  String? get _best {
    final ok = _results.values.where((r) => r.ok).toList();
    if (ok.isEmpty) return null;
    ok.sort((a, b) => b.score.compareTo(a.score));
    return ok.first.server;
  }

  List<String> get _orderedServers {
    final list = [...widget.account.servers];
    if (_results.isEmpty || _testing) return list;
    list.sort((a, b) {
      final ra = _results[a];
      final rb = _results[b];
      final sa = ra?.score ?? -2;
      final sb = rb?.score ?? -2;
      return sb.compareTo(sa);
    });
    return list;
  }

  Color _badgeColor(ServerResult r, ColorScheme cs) {
    if (!r.ok) return cs.error;
    return switch (r.qualityLabel) {
      'Excelente' => Colors.green,
      'Bueno' => cs.primary,
      _ => Colors.orange,
    };
  }

  Widget _subtitle(BuildContext context, String server) {
    final cs = Theme.of(context).colorScheme;
    if (_testingServer == server) {
      return const Padding(
        padding: EdgeInsets.only(top: 6),
        child: LinearProgressIndicator(minHeight: 3),
      );
    }
    final r = _results[server];
    if (r == null) {
      return Text(
        'Sin probar',
        style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
      );
    }
    if (!r.ok) {
      return Text(
        '✗ ${r.error}',
        style: TextStyle(color: cs.error, fontSize: 13),
      );
    }
    final parts = <String>[
      'API ${r.latencyMs} ms',
      if (r.ttfbMs != null) 'arranque ${r.ttfbMs} ms',
      if (r.mbps != null) '${r.mbps!.toStringAsFixed(1)} Mbps',
      if (r.mbps != null) (r.stable ? 'estable' : 'inestable'),
      if (r.mbps == null) 'stream no medible',
    ];
    return Text(
      parts.join('  ·  '),
      style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final best = _best;
    final servers = _orderedServers;
    final total = widget.account.servers.length;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.account.name),
        actions: [
          if (!_testing && best != null)
            FilledButton.icon(
              onPressed: () => Navigator.pop(context, best),
              icon: const Icon(Icons.auto_awesome, size: 18),
              label: const Text('Usar el mejor'),
            ),
          const SizedBox(width: 8),
          if (_testing)
            OutlinedButton.icon(
              onPressed: _stop,
              icon: const Icon(Icons.stop, size: 18),
              label: const Text('Cancelar'),
            )
          else
            FilledButton.tonalIcon(
              onPressed: _testAll,
              icon: const Icon(Icons.speed, size: 18),
              label: const Text('Probar todos'),
            ),
          const SizedBox(width: 12),
        ],
      ),
      body: Column(
        children: [
          if (_testing && total > 1)
            LinearProgressIndicator(
              value: _doneCount / total,
              minHeight: 3,
            ),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 740),
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12, left: 4),
                      child: Text(
                        'Mide latencia de API, tiempo de arranque real del canal (.ts / .m3u8), velocidad y estabilidad.',
                        style: TextStyle(
                          fontSize: 13,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                    for (final s in servers) ...[
                      Builder(
                        builder: (context) {
                          final r = _results[s];
                          final isBest = s == best;
                          final inUse = s == widget.account.currentServer;
                          final badgeColor =
                              r == null ? cs.primary : _badgeColor(r, cs);

                          return Card(
                            margin: const EdgeInsets.only(bottom: 10),
                            shape: isBest
                                ? RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    side: BorderSide(
                                      color: cs.primary,
                                      width: 1.5,
                                    ),
                                  )
                                : null,
                            child: ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 8,
                              ),
                              leading: Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: badgeColor.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(
                                  isBest ? Icons.star_rounded : Icons.dns_rounded,
                                  color: badgeColor,
                                ),
                              ),
                              title: Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      s,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  if (r != null) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color:
                                            badgeColor.withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        r.qualityLabel,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: badgeColor,
                                        ),
                                      ),
                                    ),
                                  ],
                                  if (inUse) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: cs.surfaceContainerHighest,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: const Text(
                                        'En uso',
                                        style: TextStyle(fontSize: 11),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              subtitle: Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: _subtitle(context, s),
                              ),
                              trailing: IconButton(
                                tooltip: 'Probar solo este servidor',
                                icon: const Icon(Icons.play_arrow_rounded),
                                onPressed: _testing ? null : () => _testOne(s),
                              ),
                              onTap: () => Navigator.pop(context, s),
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
