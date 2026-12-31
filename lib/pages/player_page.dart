import 'dart:async';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import '../data/epg.dart';
import '../data/iptv_source.dart';
import '../data/progress_store.dart';
import '../data/settings.dart';

String _hhmm(DateTime d) {
  final l = d.toLocal();
  return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}

const _langs = {
  'spa': 'Español', 'es': 'Español', 'eng': 'Inglés', 'en': 'Inglés',
  'fre': 'Francés', 'fra': 'Francés', 'fr': 'Francés', 'ger': 'Alemán',
  'deu': 'Alemán', 'de': 'Alemán', 'ita': 'Italiano', 'it': 'Italiano',
  'por': 'Portugués', 'pt': 'Portugués', 'cat': 'Catalán', 'ca': 'Catalán',
  'jpn': 'Japonés', 'ja': 'Japonés', 'kor': 'Coreano', 'ko': 'Coreano',
  'rus': 'Ruso', 'ru': 'Ruso', 'ara': 'Árabe', 'ar': 'Árabe',
};

String _trackLabel(String id, String? title, String? lang, int i) {
  if (id == 'no') return 'Desactivados';
  final l = lang == null ? null : (_langs[lang.toLowerCase()] ?? lang);
  final text = [l, title]
      .whereType<String>()
      .where((s) => s.isNotEmpty)
      .toSet()
      .join(' · ');
  return text.isEmpty ? 'Pista ${i + 1}' : text;
}

class PlayerPage extends StatefulWidget {
  final List<Channel> channels;
  final int startIndex;
  final void Function(Channel)? onChannelChanged;
  final Epg? Function()? epgProvider;
  final String? accountId;

  const PlayerPage({
    super.key,
    required this.channels,
    required this.startIndex,
    this.onChannelChanged,
    this.epgProvider,
    this.accountId,
  });

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  late final Player player = Player();
  late final VideoController controller = VideoController(player);
  final GlobalKey<VideoState> _videoKey = GlobalKey<VideoState>();
  late final ValueNotifier<int> _index = ValueNotifier<int>(widget.startIndex);
  final ValueNotifier<bool> _stalled = ValueNotifier<bool>(false);
  final ValueNotifier<int> _reconnecting = ValueNotifier<int>(0);
  final ValueNotifier<bool> _panelOpen = ValueNotifier<bool>(false);
  final ValueNotifier<int> _nextCountdown = ValueNotifier<int>(0);
  final ValueNotifier<BoxFit> _fit = ValueNotifier<BoxFit>(BoxFit.contain);
  final ValueNotifier<double> _rate = ValueNotifier<double>(1.0);
  final ValueNotifier<String?> _osd = ValueNotifier<String?>(null);
  final TextEditingController _panelSearch = TextEditingController();
  final List<StreamSubscription> _subs = [];
  Timer? _watchdog;
  Timer? _progressTimer;
  Timer? _bufferTimer;
  Timer? _retryTimer;
  Timer? _nextTimer;
  Timer? _osdTimer;
  bool _playedOk = false;
  bool _tracksApplied = false;
  bool _usedFallback = false;
  int _retries = 0;
  double _volumeBeforeMute = 100;
  Duration _lastPos = Duration.zero;
  static const _maxRetries = 3;
  static const _rates = [0.75, 1.0, 1.25, 1.5, 2.0];
  static const _fits = [
    (BoxFit.contain, 'Ajustar'),
    (BoxFit.cover, 'Llenar'),
    (BoxFit.fill, 'Estirar'),
  ];

  Channel get _current => widget.channels[_index.value];
  bool get _isLive => widget.accountId == null;

  String? _fallbackUrl(String url) {
    if (!_isLive || !url.contains('/live/')) return null;
    if (url.endsWith('.m3u8')) {
      return '${url.substring(0, url.length - 5)}.ts';
    }
    if (url.endsWith('.ts')) {
      return '${url.substring(0, url.length - 3)}.m3u8';
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _subs.add(player.stream.position.listen((p) {
      if (p > Duration.zero && p != _lastPos) {
        _lastPos = p;
        _playedOk = true;
        _retries = 0;
        _watchdog?.cancel();
        _bufferTimer?.cancel();
        _retryTimer?.cancel();
        if (_reconnecting.value != 0) _reconnecting.value = 0;
        if (_stalled.value) _stalled.value = false;
      }
    }));
    _subs.add(player.stream.error.listen((err) {
      if (err.isNotEmpty) _handleDrop();
    }));
    _subs.add(player.stream.completed.listen((done) {
      if (!done || !_playedOk) return;
      if (_isLive) {
        _handleDrop();
      } else if (_index.value + 1 < widget.channels.length) {
        _startNextCountdown();
      }
    }));
    _subs.add(player.stream.tracks.listen(_applyTrackPrefs));
    _progressTimer =
        Timer.periodic(const Duration(seconds: 10), (_) => _saveProgress());
    _subs.add(player.stream.buffering.listen((b) {
      _bufferTimer?.cancel();
      if (b && _playedOk) {
        _bufferTimer = Timer(Duration(seconds: _isLive ? 15 : 20), () {
          if (!mounted) return;
          if (_isLive) {
            _handleDrop();
          } else {
            _stalled.value = true;
          }
        });
      } else if (!b && _playedOk && _stalled.value) {
        _stalled.value = false;
      }
    }));
    _tune().then((_) => _openChannel());
  }

  @override
  void dispose() {
    _saveProgress();
    _progressTimer?.cancel();
    _watchdog?.cancel();
    _bufferTimer?.cancel();
    _retryTimer?.cancel();
    _nextTimer?.cancel();
    _osdTimer?.cancel();
    AppSettings.setVolume(player.state.volume);

    for (final s in _subs) {
      s.cancel();
    }
    player.dispose();
    _index.dispose();
    _stalled.dispose();
    _reconnecting.dispose();
    _panelOpen.dispose();
    _nextCountdown.dispose();
    _fit.dispose();
    _rate.dispose();
    _osd.dispose();
    _panelSearch.dispose();
    super.dispose();
  }

  void _showOsd(String text) {
    _osdTimer?.cancel();
    _osd.value = text;
    _osdTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) _osd.value = null;
    });
  }

  void _cycleFit() {
    final i = _fits.indexWhere((f) => f.$1 == _fit.value);
    final next = _fits[(i + 1) % _fits.length];
    _fit.value = next.$1;
    _showOsd('Imagen: ${next.$2}');
  }

  void _cycleRate() {
    final i = _rates.indexOf(_rate.value);
    final next = _rates[(i + 1) % _rates.length];
    _rate.value = next;
    player.setRate(next);
    _showOsd('Velocidad: ${next == 1.0 ? '1' : next}×');
  }

  void _startNextCountdown() {
    _nextTimer?.cancel();
    _nextCountdown.value = 5;
    _nextTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      final left = _nextCountdown.value - 1;
      if (left <= 0) {
        t.cancel();
        _nextCountdown.value = 0;
        _selectChannel(_index.value + 1);
      } else {
        _nextCountdown.value = left;
      }
    });
  }

  void _cancelNextCountdown() {
    _nextTimer?.cancel();
    _nextCountdown.value = 0;
  }

  void _handleDrop() {
    if (!mounted || (_retryTimer?.isActive ?? false)) return;
    _watchdog?.cancel();
    _bufferTimer?.cancel();

    // En directo: si falla antes de arrancar, probar el formato alternativo (.ts / .m3u8).
    if (_isLive && !_playedOk && !_usedFallback) {
      final alt = _fallbackUrl(_current.url);
      if (alt != null) {
        _usedFallback = true;
        _openChannel(overrideUrl: alt, isRetry: true);
        return;
      }
    }

    // En directo: reintentar automáticamente si el stream se cortó.
    if (_isLive && _retries < _maxRetries) {
      _retries++;
      _reconnecting.value = _retries;
      _retryTimer = Timer(Duration(seconds: _retries * 2), () {
        if (!mounted) return;
        final url = _usedFallback ? _fallbackUrl(_current.url) : null;
        _openChannel(overrideUrl: url, isRetry: true);
      });
      return;
    }

    if (!_isLive && _playedOk) return;
    _reconnecting.value = 0;
    _stalled.value = true;
    player.stop();
  }

  Future<void> _openChannel({String? overrideUrl, bool isRetry = false}) async {
    _tracksApplied = false;
    _playedOk = false;
    _lastPos = Duration.zero;
    if (!isRetry) {
      _retries = 0;
      _usedFallback = false;
      _reconnecting.value = 0;
    }
    _stalled.value = false;
    _cancelNextCountdown();
    _watchdog?.cancel();
    _retryTimer?.cancel();
    final acc = widget.accountId;
    final saved =
        acc == null ? null : await ProgressStore.positionFor(acc, _current.id);
    if (!mounted) return;
    _bufferTimer?.cancel();
    try {
      final p = player.platform as dynamic;
      await p.setProperty('demuxer-lavf-analyzeduration', _isLive ? '2' : '0');
      await p.setProperty('demuxer-lavf-probesize', _isLive ? '1000000' : '5000000');
    } catch (_) {}
    player.open(Media(overrideUrl ?? _current.url));
    if (saved != null) {
      player.stream.duration
          .firstWhere((d) => d > Duration.zero)
          .timeout(const Duration(seconds: 20))
          .then((_) => player.seek(saved))
          .catchError((_) {});
    }
    _watchdog = Timer(const Duration(seconds: 15), _handleDrop);
  }

  Future<void> _tune() async {
    final p = player.platform as dynamic;
    final mobile = Platform.isAndroid || Platform.isIOS;
    try {
      await p.setProperty('network-timeout', '10');
      await p.setProperty('cache', 'yes');
      await p.setProperty('demuxer-readahead-secs', mobile ? '12' : '20');
      await p.setProperty('demuxer-max-bytes', mobile ? '24MiB' : '64MiB');
      if (mobile) {
        await p.setProperty('hwdec', 'auto-safe');
      }
      await p.setProperty(
        'stream-lavf-o',
        'reconnect=1,reconnect_streamed=1,reconnect_on_network_error=1,reconnect_delay_max=5',
      );
      await player.setVolume(await AppSettings.volume());
    } catch (_) {}
  }

  void _saveProgress() {
    final acc = widget.accountId;
    if (acc == null || !_playedOk) return;
    final dur = player.state.duration;
    if (dur <= Duration.zero) return;
    ProgressStore.save(acc, _current, player.state.position, dur);
  }

  void _selectChannel(int target) {
    _saveProgress();
    final n = widget.channels.length;
    if (n == 0) return;
    final next = target % n;
    if (next == _index.value && _playedOk) return;
    _index.value = next;
    _openChannel();
    widget.onChannelChanged?.call(_current);
  }

  void _changeChannel(int delta) {
    if (widget.channels.length < 2) return;
    _selectChannel(_index.value + delta);
  }

  String _titleLine(Channel ch) {
    final now = widget.epgProvider?.call()?.nowOn(ch);
    if (now == null) return displayName(ch.name);
    return '${displayName(ch.name)}  ·  ${_hhmm(now.start)}–${_hhmm(now.end)} ${now.title}';
  }

  Widget _appBarTitle(Channel ch) {
    final now = widget.epgProvider?.call()?.nowOn(ch);
    if (now == null) return Text(displayName(ch.name));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(displayName(ch.name)),
        Text(
          '${_hhmm(now.start)}–${_hhmm(now.end)}  ${now.title}',
          style: const TextStyle(fontSize: 12),
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  void _showGuide() {
    final ch = _current;
    final epg = widget.epgProvider?.call();
    final now = DateTime.now().toUtc();
    final all = epg?.programmesFor(ch) ?? <Programme>[];
    final list = all.where((p) => p.end.isAfter(now)).toList();

    String reason;
    if (epg == null) {
      reason =
          'La guía aún no está cargada, o no se ha configurado en la cuenta.';
    } else if (all.isEmpty) {
      reason = 'La guía no tiene programación para este canal.\n'
          'Identificador de guía del canal: ${ch.epgId ?? '(ninguno)'}';
    } else {
      reason = 'No quedan programas próximos para este canal.';
    }

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ch.name),
        content: SizedBox(
          width: 460,
          height: 380,
          child: list.isEmpty
              ? Text(reason)
              : ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (_, i) {
                    final p = list[i];
                    return ListTile(
                      dense: true,
                      selected: !p.start.isAfter(now),
                      leading: Text('${_hhmm(p.start)}\n${_hhmm(p.end)}'),
                      title: Text(p.title),
                      subtitle: p.desc.isEmpty
                          ? null
                          : Text(
                              p.desc,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                            ),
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

  String get _prefKey =>
      _current.id.startsWith('e') ? 's${_current.categoryId}' : _current.id;

  Future<void> _applyTrackPrefs(Tracks t) async {
    if (widget.accountId == null || _tracksApplied) return;
    final audio =
        t.audio.where((a) => a.id != 'auto' && a.id != 'no').toList();
    if (audio.isEmpty) return;
    _tracksApplied = true;
    final subs =
        t.subtitle.where((s) => s.id != 'auto' && s.id != 'no').toList();
    final saved = await AppSettings.titlePref(_prefKey);

    AudioTrack? a;
    final sa = saved['a'];
    if (sa != null) a = audio.where((x) => x.id == sa).firstOrNull;
    if (a == null) {
      final pref = await AppSettings.audioLang();
      if (pref != 'auto') {
        a = audio
            .where((x) => matchesLang(pref, x.language, x.title))
            .firstOrNull;
      }
    }
    if (a != null) await player.setAudioTrack(a);

    final ss = saved['s'];
    if (ss == 'no') {
      await player.setSubtitleTrack(SubtitleTrack.no());
      return;
    }
    SubtitleTrack? s;
    if (ss != null) {
      s = subs.where((x) => x.id == ss).firstOrNull;
    } else {
      final pref = await AppSettings.subLang();
      if (pref == 'off') {
        await player.setSubtitleTrack(SubtitleTrack.no());
        return;
      }
      s = subs
          .where((x) => matchesLang(pref, x.language, x.title))
          .firstOrNull;
    }
    if (s != null) await player.setSubtitleTrack(s);
  }

  void _showTracks() {
    final t = player.state.tracks;
    final audio = t.audio.where((a) => a.id != 'auto' && a.id != 'no').toList();
    final subs = t.subtitle.where((s) => s.id != 'auto').toList();
    var selA = player.state.track.audio.id;
    var selS = player.state.track.subtitle.id;
    const bold = TextStyle(fontWeight: FontWeight.bold);

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('Audio y subtítulos'),
          content: SizedBox(
            width: 420,
            height: 360,
            child: ListView(
              children: [
                const Text('Audio', style: bold),
                if (audio.isEmpty)
                  const Text('No hay pistas de audio alternativas.'),
                for (var i = 0; i < audio.length; i++)
                  ListTile(
                    dense: true,
                    title: Text(_trackLabel(
                        audio[i].id, audio[i].title, audio[i].language, i)),
                    trailing:
                        selA == audio[i].id ? const Icon(Icons.check) : null,
                    onTap: () {
                      player.setAudioTrack(audio[i]);
                      if (widget.accountId != null) {
                        AppSettings.setTitlePref(_prefKey, audio: audio[i].id);
                      }
                      setS(() => selA = audio[i].id);
                    },
                  ),
                const Divider(),
                const Text('Subtítulos', style: bold),
                if (subs.length < 2)
                  const Text('No hay subtítulos disponibles.'),
                for (var i = 0; i < subs.length; i++)
                  ListTile(
                    dense: true,
                    title: Text(_trackLabel(
                        subs[i].id, subs[i].title, subs[i].language, i)),
                    trailing:
                        selS == subs[i].id ? const Icon(Icons.check) : null,
                    onTap: () {
                      player.setSubtitleTrack(subs[i]);
                      if (widget.accountId != null) {
                        AppSettings.setTitlePref(_prefKey, sub: subs[i].id);
                      }
                      setS(() => selS = subs[i].id);
                    },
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
        ),
      ),
    );
  }

  void _toggleMute() {
    final cur = player.state.volume;
    if (cur > 0) {
      _volumeBeforeMute = cur;
      player.setVolume(0);
      _showOsd('Silenciado');
    } else {
      final target = _volumeBeforeMute > 0 ? _volumeBeforeMute : 100.0;
      player.setVolume(target);
      _showOsd('Volumen: ${target.round()}%');
    }
  }

  void _stepVolume(double delta) {
    final next = (player.state.volume + delta).clamp(0.0, 100.0).toDouble();
    if (next > 0) _volumeBeforeMute = next;
    player.setVolume(next);
    _showOsd(next == 0 ? 'Silenciado' : 'Volumen: ${next.round()}%');
  }

  void _reloadStream() {
    _showOsd('Recargando...');
    _openChannel();
  }

  Map<ShortcutActivator, VoidCallback> get _shortcuts => {
        const SingleActivator(LogicalKeyboardKey.space): () =>
            player.playOrPause(),
        const SingleActivator(LogicalKeyboardKey.mediaPlayPause): () =>
            player.playOrPause(),
        const SingleActivator(LogicalKeyboardKey.select): () =>
            player.playOrPause(),
        const SingleActivator(LogicalKeyboardKey.keyM): _toggleMute,
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _stepVolume(5),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _stepVolume(-5),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => player.seek(
            player.state.position - const Duration(seconds: 10)),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => player.seek(
            player.state.position + const Duration(seconds: 10)),
        const SingleActivator(LogicalKeyboardKey.pageUp): () =>
            _changeChannel(-1),
        const SingleActivator(LogicalKeyboardKey.pageDown): () =>
            _changeChannel(1),
        const SingleActivator(LogicalKeyboardKey.channelUp): () =>
            _changeChannel(-1),
        const SingleActivator(LogicalKeyboardKey.channelDown): () =>
            _changeChannel(1),
        const SingleActivator(LogicalKeyboardKey.keyR): _reloadStream,
        const SingleActivator(LogicalKeyboardKey.keyI): _showGuide,
        const SingleActivator(LogicalKeyboardKey.info): _showGuide,
        const SingleActivator(LogicalKeyboardKey.keyS): _showTracks,
        const SingleActivator(LogicalKeyboardKey.keyA): _cycleFit,
        if (widget.channels.length > 1)
          const SingleActivator(LogicalKeyboardKey.keyC): () =>
              _panelOpen.value = !_panelOpen.value,
        if (widget.channels.length > 1)
          const SingleActivator(LogicalKeyboardKey.contextMenu): () =>
              _panelOpen.value = !_panelOpen.value,
        const SingleActivator(LogicalKeyboardKey.keyF): () =>
            _videoKey.currentState?.toggleFullscreen(),
        const SingleActivator(LogicalKeyboardKey.f11): () =>
            _videoKey.currentState?.toggleFullscreen(),
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_panelOpen.value) {
            _panelOpen.value = false;
          } else {
            _videoKey.currentState?.exitFullscreen();
          }
        },
      };

  Widget _osdOverlay() {
    return ValueListenableBuilder<String?>(
      valueListenable: _osd,
      builder: (_, text, _) {
        if (text == null) return const SizedBox.shrink();
        return Positioned(
          top: 20,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: Center(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Text(
                    text,
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _nextEpisodeOverlay() {
    return ValueListenableBuilder<int>(
      valueListenable: _nextCountdown,
      builder: (_, left, _) {
        if (left <= 0 || _index.value + 1 >= widget.channels.length) {
          return const SizedBox.shrink();
        }
        final next = widget.channels[_index.value + 1];
        return Positioned(
          right: 24,
          bottom: 72,
          child: Card(
            elevation: 8,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: 300,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Siguiente episodio en $left s',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      displayName(next.name),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: _cancelNextCountdown,
                          child: const Text('Cancelar'),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () => _selectChannel(_index.value + 1),
                          child: const Text('Reproducir ahora'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _zappingPanel() {
    return ValueListenableBuilder<bool>(
      valueListenable: _panelOpen,
      builder: (context, open, _) {
        if (!open) return const SizedBox.shrink();
        final epg = widget.epgProvider?.call();
        return Positioned.fill(
          child: Row(
            children: [
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _panelOpen.value = false,
                  child: const ColoredBox(color: Colors.black38),
                ),
              ),
              SizedBox(
                width: (MediaQuery.sizeOf(context).width * 0.82).clamp(240.0, 320.0),
                child: Material(
                  color: Theme.of(context).colorScheme.surface,
                  elevation: 12,
                  child: StatefulBuilder(
                    builder: (ctx, setLocal) {
                      final q = _panelSearch.text.trim().toLowerCase();
                      final indices = <int>[
                        for (var i = 0; i < widget.channels.length; i++)
                          if (q.isEmpty ||
                              widget.channels[i].name.toLowerCase().contains(q))
                            i,
                      ];
                      return Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 10, 4, 4),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    _isLive ? 'Canales' : 'Episodios',
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Cerrar',
                                  icon: const Icon(Icons.close),
                                  onPressed: () => _panelOpen.value = false,
                                ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                            child: TextField(
                              controller: _panelSearch,
                              decoration: InputDecoration(
                                isDense: true,
                                prefixIcon: const Icon(Icons.search, size: 18),
                                hintText:
                                    _isLive ? 'Buscar canal' : 'Buscar episodio',
                                border: const OutlineInputBorder(),
                              ),
                              onChanged: (_) => setLocal(() {}),
                            ),
                          ),
                          Expanded(
                            child: ValueListenableBuilder<int>(
                              valueListenable: _index,
                              builder: (_, cur, _) => ListView.builder(
                                itemCount: indices.length,
                                itemBuilder: (_, pos) {
                                  final idx = indices[pos];
                                  final ch = widget.channels[idx];
                                  final now = epg?.nowOn(ch);
                                  return ListTile(
                                    dense: true,
                                    selected: idx == cur,
                                    title: Text(
                                      displayName(ch.name),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    subtitle: now == null
                                        ? null
                                        : Text(
                                            '${_hhmm(now.start)} ${now.title}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                    onTap: () {
                                      _selectChannel(idx);
                                      _panelOpen.value = false;
                                    },
                                  );
                                },
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _reconnectingOverlay() {
    return ValueListenableBuilder<int>(
      valueListenable: _reconnecting,
      builder: (_, attempt, _) {
        if (attempt == 0) return const SizedBox.shrink();
        return Center(
          child: Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 12),
                  Text('Reconectando... ($attempt/$_maxRetries)'),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _stalledOverlay() {
    return ValueListenableBuilder<bool>(
      valueListenable: _stalled,
      builder: (_, stalled, _) {
        if (!stalled) return const SizedBox.shrink();
        return Center(
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.error_outline, size: 40),
                  const SizedBox(height: 8),
                  const Text('El canal no responde'),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FilledButton(
                        onPressed: _openChannel,
                        child: const Text('Reintentar'),
                      ),
                      const SizedBox(width: 12),
                      FilledButton.tonal(
                        onPressed: () => _changeChannel(1),
                        child: const Text('Siguiente canal'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isTouch = Platform.isAndroid || Platform.isIOS;

    final videoWidget = ValueListenableBuilder<BoxFit>(
      valueListenable: _fit,
      builder: (_, fit, _) => Video(
        key: _videoKey,
        controller: controller,
        fit: fit,
        controls: (state) => Stack(
          children: [
            isTouch
                ? MaterialVideoControls(state)
                : MaterialDesktopVideoControls(state),
            _osdOverlay(),
            _reconnectingOverlay(),
            _stalledOverlay(),
            _nextEpisodeOverlay(),
            _zappingPanel(),
          ],
        ),
      ),
    );

    final scaffold = Scaffold(
      appBar: AppBar(
        title: ValueListenableBuilder<int>(
          valueListenable: _index,
          builder: (_, i, _) => _appBarTitle(widget.channels[i]),
        ),
        actions: isTouch
            ? [
                if (!_isLive)
                  ValueListenableBuilder<double>(
                    valueListenable: _rate,
                    builder: (_, r, _) => TextButton(
                      onPressed: _cycleRate,
                      child: Text('${r == 1.0 ? '1' : r}×'),
                    ),
                  ),
                IconButton(
                  tooltip: 'Ajuste de imagen',
                  icon: const Icon(Icons.aspect_ratio),
                  onPressed: _cycleFit,
                ),
                if (widget.channels.length > 1)
                  IconButton(
                    tooltip: _isLive ? 'Canales' : 'Episodios',
                    icon: const Icon(Icons.queue_play_next),
                    onPressed: () => _panelOpen.value = !_panelOpen.value,
                  ),
                IconButton(
                  tooltip: 'Audio y subtítulos',
                  icon: const Icon(Icons.subtitles),
                  onPressed: _showTracks,
                ),
                IconButton(
                  tooltip: 'Guía',
                  icon: const Icon(Icons.list_alt),
                  onPressed: _showGuide,
                ),
              ]
            : null,
      ),
      body: isTouch
          ? CallbackShortcuts(
              bindings: _shortcuts,
              child: Focus(autofocus: true, child: videoWidget),
            )
          : videoWidget,
    );

    if (isTouch) {
      final mobileTopBar = <Widget>[
        const SizedBox(width: 8),
        Expanded(
          child: ValueListenableBuilder<int>(
            valueListenable: _index,
            builder: (_, i, _) => Text(
              _titleLine(widget.channels[i]),
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 14),
            ),
          ),
        ),
        if (!_isLive)
          ValueListenableBuilder<double>(
            valueListenable: _rate,
            builder: (_, r, _) => MaterialCustomButton(
              icon: Text(
                '${r == 1.0 ? '1' : r}×',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              onPressed: _cycleRate,
            ),
          ),
        MaterialCustomButton(
          icon: const Icon(Icons.aspect_ratio, color: Colors.white),
          onPressed: _cycleFit,
        ),
        if (widget.channels.length > 1)
          MaterialCustomButton(
            icon: const Icon(Icons.queue_play_next, color: Colors.white),
            onPressed: () => _panelOpen.value = !_panelOpen.value,
          ),
        MaterialCustomButton(
          icon: const Icon(Icons.subtitles, color: Colors.white),
          onPressed: _showTracks,
        ),
        MaterialCustomButton(
          icon: const Icon(Icons.list_alt, color: Colors.white),
          onPressed: _showGuide,
        ),
      ];

      final mobileTheme = MaterialVideoControlsThemeData(
        topButtonBar: mobileTopBar,
        bottomButtonBar: [
          if (widget.channels.length > 1)
            MaterialCustomButton(
              icon: const Icon(Icons.skip_previous, color: Colors.white),
              onPressed: () => _changeChannel(-1),
            ),
          const MaterialPlayOrPauseButton(),
          if (widget.channels.length > 1)
            MaterialCustomButton(
              icon: const Icon(Icons.skip_next, color: Colors.white),
              onPressed: () => _changeChannel(1),
            ),
          if (widget.accountId != null) const MaterialPositionIndicator(),
          const Spacer(),
          const MaterialFullscreenButton(),
        ],
      );
      return MaterialVideoControlsTheme(
        normal: mobileTheme,
        fullscreen: mobileTheme,
        child: scaffold,
      );
    }

    final desktopTheme = MaterialDesktopVideoControlsThemeData(
      keyboardShortcuts: _shortcuts,
      bottomButtonBar: [
        if (widget.channels.length > 1)
          MaterialDesktopCustomButton(
            icon: const Icon(Icons.skip_previous),
            onPressed: () => _changeChannel(-1),
          ),
        const MaterialDesktopPlayOrPauseButton(),
        if (widget.channels.length > 1)
          MaterialDesktopCustomButton(
            icon: const Icon(Icons.skip_next),
            onPressed: () => _changeChannel(1),
          ),
        const MaterialDesktopVolumeButton(),
        if (widget.accountId != null) const MaterialDesktopPositionIndicator(),
        const SizedBox(width: 12),
        Expanded(
          child: ValueListenableBuilder<int>(
            valueListenable: _index,
            builder: (_, i, _) => Text(
              _titleLine(widget.channels[i]),
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white),
            ),
          ),
        ),
        if (!_isLive)
          ValueListenableBuilder<double>(
            valueListenable: _rate,
            builder: (_, r, _) => MaterialDesktopCustomButton(
              icon: Text(
                '${r == 1.0 ? '1' : r}×',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              onPressed: _cycleRate,
            ),
          ),
        MaterialDesktopCustomButton(
          icon: const Icon(Icons.aspect_ratio),
          onPressed: _cycleFit,
        ),
        if (widget.channels.length > 1)
          MaterialDesktopCustomButton(
            icon: const Icon(Icons.queue_play_next),
            onPressed: () => _panelOpen.value = !_panelOpen.value,
          ),
        MaterialDesktopCustomButton(
          icon: const Icon(Icons.subtitles),
          onPressed: _showTracks,
        ),
        MaterialDesktopCustomButton(
          icon: const Icon(Icons.list_alt),
          onPressed: _showGuide,
        ),
        const MaterialFullscreenButton(),
      ],
    );

    return MaterialDesktopVideoControlsTheme(
      normal: desktopTheme,
      fullscreen: desktopTheme,
      child: scaffold,
    );
  }
}