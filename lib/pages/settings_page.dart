import 'package:material_ui/material_ui.dart';
import '../data/backup.dart';
import '../data/settings.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  String _audio = 'auto';
  String _sub = 'off';
  String _mode = 'dark';
  int _accent = 0xFF5B8DEF;
  bool _clean = true;
  bool _autoOpen = false;
  String _streamFormat = 'm3u8';
  final _tmdbKey = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tmdbKey.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final a = await AppSettings.audioLang();
    final s = await AppSettings.subLang();
    final m = await AppSettings.themeMode();
    final c = await AppSettings.accent();
    final cl = await AppSettings.cleanNames();
    final ao = await AppSettings.autoOpenLast();
    final sf = await AppSettings.streamFormat();

    if (mounted) {
      final k = await AppSettings.tmdbKey();
      setState(() {
        _mode = m;
        _accent = c;
        _audio = a;
        _sub = s;
        _clean = cl;
        _autoOpen = ao;
        _streamFormat = sf;
        _tmdbKey.text = k;
      });
    }
  }

  Future<void> _exportBackup() async {
    try {
      final file = await BackupService.exportToDocuments();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Copia guardada en: ${file.path}')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo exportar: $e')),
      );
    }
  }

  Future<void> _restoreBackup() async {
    try {
      final (file, count) = await BackupService.restoreLatest();
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Copia restaurada ($count ajustes) desde ${file.uri.pathSegments.last}',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e')),
      );
    }
  }

  Widget _dropdown(
    String value,
    Map<String, String> options,
    ValueChanged<String> onChanged,
  ) {
    return DropdownButton<String>(
      value: value,
      underline: const SizedBox.shrink(),
      items: [
        for (final e in options.entries)
          DropdownMenuItem(value: e.key, child: Text(e.value)),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }

  Widget _section(BuildContext context, String title, List<Widget> children) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
          child: Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: cs.primary,
            ),
          ),
        ),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(children: children),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Ajustes')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 580),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _section(context, 'Reproducción', [
                  ListTile(
                    title: const Text('Audio preferido'),
                    trailing: _dropdown(
                      _audio,
                      {'auto': 'Automático', ...langNames},
                      (v) {
                        setState(() => _audio = v);
                        AppSettings.setAudioLang(v);
                      },
                    ),
                  ),
                  ListTile(
                    title: const Text('Subtítulos preferidos'),
                    trailing: _dropdown(
                      _sub,
                      {'off': 'Desactivados', ...langNames},
                      (v) {
                        setState(() => _sub = v);
                        AppSettings.setSubLang(v);
                      },
                    ),
                  ),
                  ListTile(
                    title: const Text('Formato de directo (Xtream)'),
                    subtitle: const Text(
                      'Si falla un formato, el reproductor prueba el otro automáticamente',
                    ),
                    trailing: _dropdown(
                      _streamFormat,
                      const {
                        'm3u8': 'HLS (.m3u8)',
                        'ts': 'MPEG-TS (.ts)',
                      },
                      (v) {
                        setState(() => _streamFormat = v);
                        AppSettings.setStreamFormat(v);
                        streamFormatNotifier.value = v;
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                    child: Text(
                      'Audio y subtítulos se aplican al abrir una película o serie. Lo que elijas a mano se recuerda para ese título.',
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ]),
                _section(context, 'Apariencia y comportamiento', [
                  ListTile(
                    title: const Text('Tema'),
                    trailing: _dropdown(
                      _mode,
                      const {
                        'dark': 'Oscuro',
                        'light': 'Claro',
                        'system': 'Del sistema',
                      },
                      (v) {
                        setState(() => _mode = v);
                        AppSettings.setThemeMode(v);
                        themeModeNotifier.value = switch (v) {
                          'light' => ThemeMode.light,
                          'system' => ThemeMode.system,
                          _ => ThemeMode.dark,
                        };
                      },
                    ),
                  ),
                  ListTile(
                    title: const Text('Color de acento'),
                    trailing: Wrap(
                      spacing: 8,
                      children: [
                        for (final c in const [
                          0xFF1F9D8B,
                          0xFF5B8DEF,
                          0xFF2EC4B6,
                          0xFF9B6BFF,
                          0xFFFF6B6B,
                          0xFFFFB84D,
                          0xFF6BCB77,
                        ])
                          InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () {
                              setState(() => _accent = c);
                              AppSettings.setAccent(c);
                              accentNotifier.value = Color(c);
                            },
                            child: CircleAvatar(
                              radius: 14,
                              backgroundColor: Color(c),
                              child: _accent == c
                                  ? const Icon(
                                      Icons.check,
                                      size: 16,
                                      color: Colors.white,
                                    )
                                  : null,
                            ),
                          ),
                      ],
                    ),
                  ),
                  SwitchListTile(
                    title: const Text(
                      'Quitar prefijos de los nombres de canales',
                    ),
                    value: _clean,
                    onChanged: (v) {
                      setState(() => _clean = v);
                      AppSettings.setCleanNames(v);
                      cleanNamesNotifier.value = v;
                    },
                  ),
                  SwitchListTile(
                    title: const Text(
                      'Abrir la última cuenta automáticamente al iniciar',
                    ),
                    value: _autoOpen,
                    onChanged: (v) {
                      setState(() => _autoOpen = v);
                      AppSettings.setAutoOpenLast(v);
                    },
                  ),
                ]),
                _section(context, 'Fichas con TMDB (opcional)', [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                    child: TextField(
                      controller: _tmdbKey,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'Token de TMDB (opcional)',
                      ),
                      onChanged: AppSettings.setTmdbKey,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Con el token, las fichas de películas y series se completan con sinopsis en español, reparto, puntuación y tráiler.',
                          style: TextStyle(
                            fontSize: 12,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Este producto usa la API de TMDB pero no está avalado ni certificado por TMDB.',
                          style: TextStyle(
                            fontSize: 11,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ]),
                _section(context, 'Copia de seguridad (sin contraseñas)', [
                  const ListTile(
                    subtitle: Text(
                      'Guarda o restaura favoritos, categorías y ajustes en tu carpeta Documentos.',
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _exportBackup,
                          icon: const Icon(Icons.download_outlined),
                          label: const Text('Exportar copia'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _restoreBackup,
                          icon: const Icon(Icons.restore),
                          label: const Text('Restaurar última copia'),
                        ),
                      ],
                    ),
                  ),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
