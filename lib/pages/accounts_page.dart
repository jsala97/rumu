import 'package:material_ui/material_ui.dart';
import '../app_info.dart';
import '../data/account.dart';
import 'server_picker_page.dart';
import 'speed_test_page.dart';
import 'account_home_page.dart';
import 'settings_page.dart';
import '../data/progress_store.dart';
import '../data/settings.dart';
import 'about_page.dart';

String _normalize(String s) {
  s = s.trim();
  if (s.isEmpty) return '';
  if (!s.startsWith('http')) s = 'http://$s';
  if (s.endsWith('/')) s = s.substring(0, s.length - 1);
  return s;
}

class AccountsPage extends StatefulWidget {
  const AccountsPage({super.key});

  @override
  State<AccountsPage> createState() => _AccountsPageState();
}

class _AccountsPageState extends State<AccountsPage> {
  List<Account> _accounts = [];
  bool _loaded = false;
  bool _connecting = false;
  bool _autoTried = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final list = await AccountStore.load();
    for (final a in list) {
      ProgressStore.list(a.id); // limpia entradas antiguas con credenciales
    }
    if (!mounted) return;
    setState(() {
      _accounts = list;
      _loaded = true;
    });
    if (!_autoTried && list.isNotEmpty) {
      _autoTried = true;
      if (await AppSettings.autoOpenLast()) {
        final lastId = await AppSettings.lastAccountId();
        final target = list.where((a) => a.id == lastId).firstOrNull ??
            (list.length == 1 ? list.first : null);
        if (target != null && mounted) {
          _connect(target);
        }
      }
    }
  }

  void _snack(String msg, {String? actionLabel, VoidCallback? onAction}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        action: actionLabel == null
            ? null
            : SnackBarAction(label: actionLabel, onPressed: onAction ?? () {}),
      ),
    );
  }

    Future<void> _connect(Account acc) async {
    final server = acc.currentServer;
    setState(() => _connecting = true);
    try {
      final source = acc.createSource(server);
      final ok = await source.login().timeout(
            Duration(seconds: acc.type == AccountType.m3u ? 60 : 12),
          );
      if (!ok) {
        _snack(
          'Usuario o contraseña incorrectos',
          actionLabel: 'Editar cuenta',
          onAction: () => _editAccount(acc),
        );
        return;
      }
      if (!mounted) return;
      await AppSettings.setLastAccountId(acc.id);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => AccountHomePage(
            source: source,
            accountId: acc.id,
            epgUrl: acc.effectiveEpgUrl(server),
          ),
      ),
      );
    } catch (e) {
      _snack(
        'No se pudo conectar a ${acc.label(server)}',
        actionLabel: 'Cambiar servidor',
        onAction: () => _pickServer(acc),
      );
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  Future<void> _pickServer(Account acc) async {
    final server = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => ServerPickerPage(account: acc)),
    );
    if (server == null) return;
    final i = _accounts.indexWhere((a) => a.id == acc.id);
    if (i < 0) return;
    _accounts[i] = acc.copyWith(lastServer: server);
    await AccountStore.save(_accounts);
    if (!mounted) return;
    setState(() {});
    _snack('Servidor fijado: $server');
  }

    Future<Account?> _showAccountDialog({Account? existing}) async {
    final name = TextEditingController(text: existing?.name ?? '');
    final servers =
        TextEditingController(text: existing?.servers.join('\n') ?? '');
    final user = TextEditingController(text: existing?.user ?? '');
    final pass = TextEditingController(text: existing?.pass ?? '');
    final epg = TextEditingController(text: existing?.epgUrl ?? '');
    var type = existing?.type ?? AccountType.xtream;
    var showPass = false;

    try {
      final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(existing == null ? 'Nueva cuenta' : 'Editar cuenta'),
          content: SizedBox(
            width: 380,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (existing == null) ...[
                    SegmentedButton<AccountType>(
                      segments: const [
                        ButtonSegment(
                          value: AccountType.xtream,
                          label: Text('Xtream'),
                        ),
                        ButtonSegment(
                          value: AccountType.m3u,
                          label: Text('Lista M3U'),
                        ),
                      ],
                      selected: {type},
                      onSelectionChanged: (s) =>
                          setLocal(() => type = s.first),
                    ),
                    const SizedBox(height: 8),
                  ],
                  const SizedBox(height: 6),
                  TextField(
                    controller: name,
                    decoration:
                        const InputDecoration(labelText: 'Nombre (ej: Casa)'),
                  ),
                  const SizedBox(height: 14),
                  if (type == AccountType.xtream) ...[
                    TextField(
                      controller: servers,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        labelText: 'Servidores (uno por línea)',
                        hintText: 'servidor1.com:8080\nservidor2.com:8080',
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: user,
                      decoration: const InputDecoration(labelText: 'Usuario'),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: pass,
                      obscureText: !showPass,
                      decoration: InputDecoration(
                        labelText: 'Contraseña',
                        suffixIcon: IconButton(
                          tooltip: showPass
                              ? 'Ocultar contraseña'
                              : 'Mostrar contraseña',
                          icon: Icon(
                            showPass
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                          ),
                          onPressed: () =>
                              setLocal(() => showPass = !showPass),
                        ),
                      ),
                    ),
                  ] else
                    TextField(
                      controller: servers,
                      minLines: 1,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        labelText: 'URL de la lista M3U',
                      ),
                    ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: epg,
                    decoration: const InputDecoration(
                      labelText: 'URL de la guía EPG (opcional)',
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Guardar'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return null;

    final list = type == AccountType.m3u
        ? [_normalize(servers.text)].where((s) => s.isNotEmpty).toList()
        : servers.text
            .split('\n')
            .map(_normalize)
            .where((s) => s.isNotEmpty)
            .toList();
    if (list.isEmpty) {
      _snack('Añade al menos un servidor o una URL');
      return null;
    }

    final isM3u = type == AccountType.m3u;
    final epgText = epg.text.trim();
      return Account(
        id: existing?.id ?? DateTime.now().millisecondsSinceEpoch.toString(),
        name: name.text.trim().isNotEmpty
            ? name.text.trim()
            : (isM3u ? 'Lista M3U' : list.first),
        type: type,
        servers: list,
        user: isM3u ? '' : user.text.trim(),
        pass: isM3u ? '' : pass.text.trim(),
        lastServer: existing?.lastServer,
        epgUrl: epgText.isEmpty ? null : epgText,
      );
    } finally {
      name.dispose();
      servers.dispose();
      user.dispose();
      pass.dispose();
      epg.dispose();
    }
  }

  Future<void> _addAccount() async {
    final acc = await _showAccountDialog();
    if (acc == null) return;
    _accounts.add(acc);
    await AccountStore.save(_accounts);
    if (mounted) setState(() {});
  }

  Future<void> _editAccount(Account old) async {
    final acc = await _showAccountDialog(existing: old);
    if (acc == null) return;
    final i = _accounts.indexWhere((a) => a.id == old.id);
    if (i < 0) return;
    _accounts[i] = acc;
    await AccountStore.save(_accounts);
    if (mounted) setState(() {});
  }

  Future<void> _delete(Account acc) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Borrar cuenta'),
        content: Text('¿Seguro que quieres borrar "${acc.name}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Borrar'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    _accounts.removeWhere((a) => a.id == acc.id);
    await AccountStore.save(_accounts);
    if (mounted) setState(() {});
  }

  Widget _header(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 20),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Image.asset(
              'assets/icon.png',
              width: 48,
              height: 48,
              errorBuilder: (_, _, _) =>
                  Icon(Icons.live_tv, size: 42, color: cs.primary),
            ),
          ),
          const SizedBox(width: 14),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                appName,
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              Text(
                'Selecciona una cuenta o añade una nueva lista IPTV',
                style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _badge(BuildContext context, String label) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: cs.primary.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: cs.primary,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mis cuentas'),
        actions: [
          IconButton(
            tooltip: 'Ajustes',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SettingsPage()),
            ),
          ),
          IconButton(
            tooltip: 'Test de mi conexión',
            icon: const Icon(Icons.speed),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SpeedTestPage()),
            ),
          ),
          IconButton(
            tooltip: 'Acerca de',
            icon: const Icon(Icons.info_outline),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const AboutPage()),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addAccount,
        icon: const Icon(Icons.add),
        label: const Text('Añadir cuenta'),
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : Stack(
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 740),
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 96),
                      children: [
                        _header(context),
                        if (_accounts.isEmpty)
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(36),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.live_tv_rounded,
                                    size: 48,
                                    color: cs.primary,
                                  ),
                                  const SizedBox(height: 12),
                                  const Text(
                                    'Aún no tienes cuentas configuradas',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Añade una cuenta Xtream Codes o una lista M3U para empezar.',
                                    textAlign: TextAlign.center,
                                    style:
                                        TextStyle(color: cs.onSurfaceVariant),
                                  ),
                                  const SizedBox(height: 18),
                                  FilledButton.icon(
                                    onPressed: _addAccount,
                                    icon: const Icon(Icons.add),
                                    label: const Text('Añadir primera cuenta'),
                                  ),
                                ],
                              ),
                            ),
                          )
                        else
                          for (final acc in _accounts)
                            Card(
                              margin: const EdgeInsets.only(bottom: 10),
                              clipBehavior: Clip.antiAlias,
                              child: ListTile(
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 8,
                                ),
                                leading: Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: cs.primary.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Icon(
                                    acc.type == AccountType.m3u
                                        ? Icons.link_rounded
                                        : Icons.dns_rounded,
                                    color: cs.primary,
                                  ),
                                ),
                                title: Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        acc.name,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    _badge(
                                      context,
                                      acc.type == AccountType.m3u
                                          ? 'M3U'
                                          : 'Xtream',
                                    ),
                                  ],
                                ),
                                subtitle: Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(
                                    acc.servers.length > 1
                                        ? '${acc.label(acc.currentServer)}  ·  ${acc.servers.length} servidores'
                                        : acc.label(acc.currentServer),
                                    style: TextStyle(
                                      color: cs.onSurfaceVariant,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (acc.servers.length > 1)
                                      IconButton(
                                        tooltip: 'Cambiar servidor',
                                        icon: const Icon(Icons.swap_horiz),
                                        onPressed: () => _pickServer(acc),
                                      ),
                                    IconButton(
                                      tooltip: 'Editar cuenta',
                                      icon: const Icon(Icons.edit_outlined),
                                      onPressed: () => _editAccount(acc),
                                    ),
                                    IconButton(
                                      tooltip: 'Borrar cuenta',
                                      icon: const Icon(Icons.delete_outline),
                                      onPressed: () => _delete(acc),
                                    ),
                                  ],
                                ),
                                onTap: _connecting ? null : () => _connect(acc),
                              ),
                            ),
                      ],
                    ),
                  ),
                ),
                if (_connecting)
                  const ColoredBox(
                    color: Colors.black26,
                    child: Center(child: CircularProgressIndicator()),
                  ),
              ],
            ),
    );
  }
}