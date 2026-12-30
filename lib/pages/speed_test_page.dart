import 'package:material_ui/material_ui.dart';
import '../data/net_test.dart';

class SpeedTestPage extends StatefulWidget {
  const SpeedTestPage({super.key});

  @override
  State<SpeedTestPage> createState() => _SpeedTestPageState();
}

class _SpeedTestPageState extends State<SpeedTestPage> {
  int? _ping;
  double? _down;
  double? _up;
  double _progress = 0;
  bool _upUnavailable = false;
  TestServer? _server;
  List<String> _notes = [];
  String _phase = '';
  String? _error;
  bool _running = false;
  DateTime? _lastSuccess;
  CancelToken? _cancel;

  @override
  void dispose() {
    _cancel?.cancel();
    super.dispose();
  }

  void _stop() {
    _cancel?.cancel();
    setState(() {
      _running = false;
      _phase = '';
      _progress = 0;
    });
  }

  Future<void> _run() async {
    final last = _lastSuccess;
    if (last != null &&
        DateTime.now().difference(last) < const Duration(seconds: 20)) {
      setState(() => _error =
          'Espera unos segundos entre tests para no saturar el servidor.');
      return;
    }

    final cancel = CancelToken();
    _cancel = cancel;

    setState(() {
      _running = true;
      _ping = null;
      _down = null;
      _up = null;
      _progress = 0;
      _upUnavailable = false;
      _server = null;
      _notes = [];
      _error = null;
      _phase = 'Buscando servidor...';
    });

    final notes = <String>[];
    try {
      TestServer? used;
      int? ping;
      double? down;

      for (final s in testServers) {
        if (cancel.cancelled) return;
        try {
          if (mounted) setState(() => _phase = 'Midiendo latencia (${s.name})...');
          final p = await measurePing(s, cancel: cancel);
          if (!mounted || cancel.cancelled) return;
          setState(() {
            _ping = p;
            _server = s;
            _phase = 'Midiendo descarga (${s.name})...';
            _progress = 0.05;
          });
          final d = await measureDownloadMbps(
            s,
            cancel: cancel,
            onProgress: (mbps, prog) {
              if (!mounted || cancel.cancelled) return;
              setState(() {
                _down = mbps;
                _progress = prog;
              });
            },
          );
          used = s;
          ping = p;
          down = d;
          break;
        } catch (e) {
          if (cancel.cancelled) return;
          notes.add('${s.name}: $e');
          if (mounted) {
            setState(() {
              _ping = null;
              _down = null;
              _progress = 0;
            });
          }
        }
      }

      if (!mounted || cancel.cancelled) return;
      final srv = used;
      if (srv == null) {
        setState(() {
          _notes = notes;
          _error = 'Ningún servidor de pruebas ha respondido.';
        });
        return;
      }

      setState(() {
        _server = srv;
        _ping = ping;
        _down = down;
        _progress = 0;
        _phase = 'Midiendo subida...';
      });

      final upServers = testServers.where((s) => s.uploadUrl != null).toList();
      if (upServers.isEmpty) {
        _upUnavailable = true;
      } else {
        try {
          final up = await measureUploadMbps(
            upServers.first,
            cancel: cancel,
            onProgress: (mbps, prog) {
              if (!mounted || cancel.cancelled) return;
              setState(() {
                _up = mbps;
                _progress = prog;
              });
            },
          );
          if (!mounted || cancel.cancelled) return;
          setState(() => _up = up);
        } catch (e) {
          if (cancel.cancelled) return;
          notes.add('Subida (${upServers.first.name}): $e');
          _upUnavailable = true;
        }
      }
      _lastSuccess = DateTime.now();
      if (mounted) setState(() => _notes = notes);
    } catch (e) {
      if (mounted && !cancel.cancelled) {
        setState(() {
          _notes = notes;
          _error = 'No se pudo completar el test: $e';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _running = false;
          _phase = '';
          _progress = 0;
        });
      }
    }
  }

  Widget _metricCard(
    BuildContext context, {
    required IconData icon,
    required String label,
    required String value,
    required String unit,
    required bool active,
  }) {
    final cs = Theme.of(context).colorScheme;
    return Expanded(
      child: Card(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: active
                ? cs.primary
                : cs.outlineVariant.withValues(alpha: 0.4),
            width: active ? 1.5 : 1,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
          child: Column(
            children: [
              Icon(icon, color: active ? cs.primary : cs.onSurfaceVariant),
              const SizedBox(height: 8),
              Text(
                label,
                style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 6),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                unit,
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _verdict(double down) {
    if (down >= 40) {
      return 'Excelente para 4K UHD (${(down / 8).floor()} canales HD simultáneos)';
    }
    if (down >= 15) {
      return 'Apta para Full HD 1080p sin cortes';
    }
    if (down >= 6) {
      return 'Suficiente para HD 720p (puede costar en 4K)';
    }
    return 'Conexión justa para IPTV en directo';
  }

  @override
  Widget build(BuildContext context) {
    final down = _down;
    final server = _server;
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Test de mi conexión')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    _metricCard(
                      context,
                      icon: Icons.network_ping,
                      label: 'Latencia',
                      value: _ping == null ? '—' : '$_ping',
                      unit: 'ms',
                      active: _running && _phase.contains('latencia'),
                    ),
                    const SizedBox(width: 12),
                    _metricCard(
                      context,
                      icon: Icons.download_rounded,
                      label: 'Descarga',
                      value: down == null ? '—' : down.toStringAsFixed(1),
                      unit: 'Mbps',
                      active: _running && _phase.contains('descarga'),
                    ),
                    const SizedBox(width: 12),
                    _metricCard(
                      context,
                      icon: Icons.upload_rounded,
                      label: 'Subida',
                      value: _up != null
                          ? _up!.toStringAsFixed(1)
                          : (_upUnavailable ? 'N/D' : '—'),
                      unit: 'Mbps',
                      active: _running && _phase.contains('subida'),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                if (_running) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: _progress > 0 ? _progress : null,
                      minHeight: 6,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(_phase, style: TextStyle(color: cs.onSurfaceVariant)),
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    onPressed: _stop,
                    icon: const Icon(Icons.stop),
                    label: const Text('Cancelar'),
                  ),
                ] else
                  FilledButton.icon(
                    onPressed: _run,
                    icon: const Icon(Icons.speed),
                    label: Text(down == null ? 'Iniciar test' : 'Repetir test'),
                  ),
                if (down != null && !_running) ...[
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: cs.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.check_circle_outline, color: cs.primary),
                        const SizedBox(width: 10),
                        Flexible(child: Text(_verdict(down))),
                      ],
                    ),
                  ),
                ],
                if (server != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    'Servidor: ${server.name}',
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                  if (server.distant)
                    Text(
                      'Servidor lejano: la latencia puede ser mayor y la descarga algo inferior a la real.',
                      textAlign: TextAlign.center,
                      style:
                          TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                    ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: cs.error),
                  ),
                ],
                if (_notes.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  for (final n in _notes)
                    Text(
                      n,
                      textAlign: TextAlign.center,
                      style:
                          TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
