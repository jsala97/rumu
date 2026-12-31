import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import '../data/epg.dart';
import '../data/iptv_source.dart';
import '../data/settings.dart';

String _hhmm(DateTime d) {
  final l = d.toLocal();
  return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}

String _dayLabel(DateTime d) {
  final l = d.toLocal();
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(l.year, l.month, l.day);
  final diff = day.difference(today).inDays;
  if (diff == 0) return 'Hoy';
  if (diff == 1) return 'Mañana';
  if (diff == -1) return 'Ayer';
  return '${l.day.toString().padLeft(2, '0')}/${l.month.toString().padLeft(2, '0')}';
}

DateTime _slot(DateTime d) {
  final l = d.toLocal();
  return DateTime(l.year, l.month, l.day, l.hour, l.minute < 30 ? 0 : 30)
      .toUtc();
}

class GuidePage extends StatefulWidget {
  final List<Channel> channels;
  final Epg epg;
  final Future<void> Function(Channel, List<Channel>) onPlay;
  final VoidCallback onClose;

  const GuidePage({
    super.key,
    required this.channels,
    required this.epg,
    required this.onPlay,
    required this.onClose,
  });

  @override
  State<GuidePage> createState() => _GuidePageState();
}

class _GuidePageState extends State<GuidePage> {
  static const _hours = 3;
  static const _nameW = 220.0;

  DateTime _start = _slot(DateTime.now().subtract(const Duration(minutes: 30)));
  Timer? _tick;
  final _searchCtrl = TextEditingController();
  String _filter = '';

  Channel? _selectedChannel;
  Programme? _selectedProg;

  Player? _previewPlayer;
  VideoController? _previewController;
  bool _previewMuted = false;
  String? _previewUrl;

  @override
  void initState() {
    super.initState();
    if (widget.channels.isNotEmpty) {
      _selectedChannel = widget.channels.first;
      _selectedProg = widget.epg.nowOn(widget.channels.first);
    }
    _tick = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _searchCtrl.dispose();
    _previewPlayer?.dispose();
    super.dispose();
  }

  void _ensurePreview(Channel ch) {
    if (_previewUrl == ch.url && _previewPlayer != null) return;
    _previewUrl = ch.url;
    if (_previewPlayer == null) {
      final p = Player();
      _previewPlayer = p;
      _previewController = VideoController(p);
      try {
        final plat = p.platform as dynamic;
        plat.setProperty('network-timeout', '8');
        plat.setProperty('demuxer-lavf-analyzeduration', '2');
        plat.setProperty('demuxer-lavf-probesize', '1000000');
      } catch (_) {}
      p.setVolume(_previewMuted ? 0 : 70);
    }
    _previewPlayer!.open(Media(ch.url));
  }

  void _stopPreview() {
    _previewPlayer?.stop();
    _previewUrl = null;
  }

  Future<void> _openFullPlayer(Channel ch, List<Channel> list) async {
    _stopPreview();
    await widget.onPlay(ch, list);
  }

  void _select(Channel ch, Programme? p) {
    setState(() {
      _selectedChannel = ch;
      _selectedProg = p ?? widget.epg.nowOn(ch);
    });
    _ensurePreview(ch);
  }

  void _shift(int hours) {
    setState(() => _start = _start.add(Duration(hours: hours)));
  }

  void _goNow() {
    setState(() {
      _start = _slot(DateTime.now().subtract(const Duration(minutes: 30)));
    });
  }

  List<Channel> get _filteredChannels {
    final q = _filter.trim().toLowerCase();
    if (q.isEmpty) return widget.channels;
    return widget.channels
        .where((c) => c.name.toLowerCase().contains(q))
        .toList();
  }

  Widget _logo(Channel ch, ColorScheme cs) {
    const fallback = Icon(Icons.tv, size: 18);
    final url = ch.logo;
    return Container(
      width: 30,
      height: 30,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(6),
      ),
      child: url == null
          ? fallback
          : Image.network(
              url,
              fit: BoxFit.contain,
              cacheWidth: 60,
              errorBuilder: (_, _, _) => fallback,
            ),
    );
  }

  // Barra superior: volver, fecha, buscador rápido y botones de hora.
  Widget _topBar(ColorScheme cs, bool compact) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Volver a los canales',
            icon: const Icon(Icons.arrow_back),
            onPressed: widget.onClose,
          ),
          const SizedBox(width: 6),
          const Text(
            'Guía',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
          ),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: cs.primary.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              _dayLabel(_start.add(const Duration(minutes: 30))),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: cs.primary,
              ),
            ),
          ),
          if (!compact) ...[
            const SizedBox(width: 16),
            SizedBox(
              width: 240,
              child: TextField(
                controller: _searchCtrl,
                decoration: InputDecoration(
                  isDense: true,
                  prefixIcon: const Icon(Icons.search, size: 18),
                  hintText: 'Filtrar canales...',
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  suffixIcon: _filter.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.close, size: 16),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _filter = '');
                          },
                        ),
                ),
                onChanged: (v) => setState(() => _filter = v),
              ),
            ),
          ],
          const Spacer(),
          IconButton(
            tooltip: 'Una hora antes',
            icon: const Icon(Icons.chevron_left),
            onPressed: () => _shift(-1),
          ),
          TextButton(onPressed: _goNow, child: const Text('Ahora')),
          IconButton(
            tooltip: 'Una hora después',
            icon: const Icon(Icons.chevron_right),
            onPressed: () => _shift(1),
          ),
        ],
      ),
    );
  }

  // Cabecera con mini-reproductor + detalle del programa seleccionado.
  Widget _previewHeader(List<Channel> visible, ColorScheme cs) {
    final ch = _selectedChannel;
    if (ch == null) return const SizedBox.shrink();
    final prog = _selectedProg ?? widget.epg.nowOn(ch);
    final nowUtc = DateTime.now().toUtc();
    final isNow =
        prog != null && !prog.start.isAfter(nowUtc) && prog.end.isAfter(nowUtc);
    double? frac;
    if (isNow) {
      final total = prog.end.difference(prog.start).inSeconds;
      final elapsed = nowUtc.difference(prog.start).inSeconds;
      if (total > 0) frac = (elapsed / total).clamp(0.0, 1.0);
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Card(
        margin: EdgeInsets.zero,
        child: SizedBox(
          height: 156,
          child: Row(
            children: [
              // Mini-reproductor 16:9
              Padding(
                padding: const EdgeInsets.all(10),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (_previewController != null && _previewUrl != null)
                          Video(
                            controller: _previewController!,
                            controls: NoVideoControls,
                          )
                        else
                          InkWell(
                            onTap: () => _ensurePreview(ch),
                            child: ColoredBox(
                              color: Colors.black87,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.play_circle_outline,
                                    size: 36,
                                    color: cs.primary,
                                  ),
                                  const SizedBox(height: 6),
                                  const Text(
                                    'Previsualizar',
                                    style: TextStyle(
                                      color: Colors.white70,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        if (_previewUrl != null)
                          Positioned(
                            right: 4,
                            bottom: 4,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton.filledTonal(
                                  iconSize: 16,
                                  visualDensity: VisualDensity.compact,
                                  tooltip: _previewMuted
                                      ? 'Activar sonido'
                                      : 'Silenciar',
                                  icon: Icon(_previewMuted
                                      ? Icons.volume_off
                                      : Icons.volume_up),
                                  onPressed: () {
                                    setState(
                                        () => _previewMuted = !_previewMuted);
                                    _previewPlayer
                                        ?.setVolume(_previewMuted ? 0 : 70);
                                  },
                                ),
                                const SizedBox(width: 4),
                                IconButton.filledTonal(
                                  iconSize: 16,
                                  visualDensity: VisualDensity.compact,
                                  tooltip: 'Detener vista previa',
                                  icon: const Icon(Icons.stop),
                                  onPressed: () => setState(_stopPreview),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              // Información del canal y programa seleccionado
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 12, 14, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          _logo(ch, cs),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              displayName(ch.name),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          FilledButton.icon(
                            onPressed: () => _openFullPlayer(ch, visible),
                            icon: const Icon(Icons.fullscreen, size: 18),
                            label: const Text('Ver en grande'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      if (prog != null) ...[
                        Row(
                          children: [
                            Text(
                              '${_hhmm(prog.start)} – ${_hhmm(prog.end)}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: cs.primary,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                prog.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (frac != null) ...[
                          const SizedBox(height: 5),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(2),
                            child: LinearProgressIndicator(
                              value: frac,
                              minHeight: 3,
                            ),
                          ),
                        ],
                        const SizedBox(height: 6),
                        Expanded(
                          child: Text(
                            prog.desc.isEmpty
                                ? 'Sin descripción disponible.'
                                : prog.desc,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ] else
                        Text(
                          'Sin programación seleccionada.',
                          style: TextStyle(color: cs.onSurfaceVariant),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // Fila superior con las horas.
  Widget _header(double gridW, ColorScheme cs) {
    return SizedBox(
      height: 30,
      child: Row(
        children: [
          const SizedBox(width: _nameW),
          SizedBox(
            width: gridW,
            child: Stack(
              children: [
                for (var i = 0; i < _hours * 2; i++)
                  Positioned(
                    left: i * gridW / (_hours * 2) + 4,
                    top: 6,
                    child: Text(
                      _hhmm(_start.add(Duration(minutes: 30 * i))),
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Un programa dentro de la fila de un canal.
  Widget _block(
    Channel ch,
    Programme p,
    List<Channel> visible,
    double Function(DateTime) x,
    DateTime nowUtc,
    ColorScheme cs,
  ) {
    final isNow = !p.start.isAfter(nowUtc) && p.end.isAfter(nowUtc);
    final isSelected = _selectedChannel?.id == ch.id && _selectedProg == p;

    return Positioned(
      left: x(p.start),
      width: x(p.end) - x(p.start) - 2,
      top: 4,
      bottom: 4,
      child: Material(
        color: isSelected
            ? cs.primary.withValues(alpha: 0.38)
            : isNow
                ? cs.primary.withValues(alpha: 0.22)
                : cs.surfaceContainerHighest,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: isSelected
              ? BorderSide(color: cs.primary, width: 1.4)
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _select(ch, p),
          onDoubleTap: () => _openFullPlayer(ch, visible),
          child: Container(
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              p.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isNow || isSelected ? FontWeight.w600 : null,
              ),
            ),
          ),
        ),
      ),
    );
  }

  // Una fila completa: logo + nombre del canal + sus programas.
  Widget _row(
    Channel ch,
    List<Channel> visible,
    double gridW,
    double Function(DateTime) x,
    DateTime nowUtc,
    DateTime end,
    ColorScheme cs,
  ) {
    final progs = widget.epg
        .programmesFor(ch)
        .where((p) => p.end.isAfter(_start) && p.start.isBefore(end))
        .toList();
    final selectedRow = _selectedChannel?.id == ch.id;

    return Row(
      children: [
        InkWell(
          onTap: () => _select(ch, null),
          onDoubleTap: () => _openFullPlayer(ch, visible),
          child: Container(
            width: _nameW,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            color: selectedRow
                ? cs.primary.withValues(alpha: 0.1)
                : Colors.transparent,
            child: Row(
              children: [
                _logo(ch, cs),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    displayName(ch.name),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: selectedRow ? FontWeight.w600 : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        SizedBox(
          width: gridW,
          child: Stack(
            children: [
              for (final p in progs)
                if (x(p.end) - x(p.start) > 4)
                  _block(ch, p, visible, x, nowUtc, cs),
            ],
          ),
        ),
      ],
    );
  }

  // La parrilla: cabecera de horas, filas y línea de "ahora".
  Widget _grid(List<Channel> visible) {
    final cs = Theme.of(context).colorScheme;
    final end = _start.add(const Duration(hours: _hours));
    final nowUtc = DateTime.now().toUtc();

    if (visible.isEmpty) {
      return const Center(child: Text('No hay canales que coincidan.'));
    }

    return LayoutBuilder(
      builder: (context, box) {
        final gridW = box.maxWidth - _nameW;
        const totalMin = _hours * 60.0;
        double x(DateTime t) {
          final frac = t.difference(_start).inSeconds / 60 / totalMin;
          return frac.clamp(0.0, 1.0) * gridW;
        }

        final showNow = nowUtc.isAfter(_start) && nowUtc.isBefore(end);

        return Stack(
          children: [
            Column(
              children: [
                _header(gridW, cs),
                Expanded(
                  child: ListView.builder(
                    itemCount: visible.length,
                    itemExtent: 56,
                    itemBuilder: (context, i) => _row(
                      visible[i],
                      visible,
                      gridW,
                      x,
                      nowUtc,
                      end,
                      cs,
                    ),
                  ),
                ),
              ],
            ),
            if (showNow)
              Positioned(
                left: _nameW + x(nowUtc),
                top: 26,
                bottom: 0,
                width: 2,
                child: IgnorePointer(
                  child: ColoredBox(color: cs.primary),
                ),
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final compact = MediaQuery.sizeOf(context).width < 700;
    final visible = _filteredChannels;
    final content = Column(
      children: [
        _topBar(cs, compact),
        if (!compact) _previewHeader(visible, cs),
        Expanded(child: _grid(visible)),
      ],
    );

    // Esc cierra la guía.
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): widget.onClose,
      },
      child: Focus(autofocus: true, child: content),
    );
  }
}
