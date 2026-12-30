import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'settings.dart';

/// Exporta e importa ajustes, favoritos y preferencias de categorías sin credenciales.
class BackupService {
  static const _settingKeys = {
    'pref_audio',
    'pref_sub',
    'theme_mode',
    'accent',
    'clean_names',
    'stream_format',
    'auto_open_last',
  };

  static bool _isSafeKey(String k) =>
      _settingKeys.contains(k) ||
      k.startsWith('fav_') ||
      k.startsWith('cat_hidden_') ||
      k.startsWith('cat_order_');

  static Future<Map<String, dynamic>> buildPayload() async {
    final p = await SharedPreferences.getInstance();
    final data = <String, dynamic>{};
    for (final k in p.getKeys()) {
      if (_isSafeKey(k)) {
        data[k] = p.get(k);
      }
    }
    return {
      'app': 'rumu',
      'version': 1,
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'prefs': data,
    };
  }

  static Future<int> applyPayload(Map<String, dynamic> payload) async {
    final prefsMap = payload['prefs'];
    if (prefsMap is! Map) throw Exception('Archivo de copia no válido');
    final p = await SharedPreferences.getInstance();
    var count = 0;
    for (final entry in prefsMap.entries) {
      final k = '${entry.key}';
      if (!_isSafeKey(k)) continue;
      final v = entry.value;
      if (v is bool) {
        await p.setBool(k, v);
        count++;
      } else if (v is int) {
        await p.setInt(k, v);
        count++;
      } else if (v is double) {
        await p.setDouble(k, v);
        count++;
      } else if (v is String) {
        await p.setString(k, v);
        count++;
      } else if (v is List) {
        await p.setStringList(k, [for (final item in v) '$item']);
        count++;
      }
    }
    await loadAppearance();
    return count;
  }

  static Future<File> exportToDocuments() async {
    final dir = await getApplicationDocumentsDirectory();
    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';
    final file = File(
      '${dir.path}${Platform.pathSeparator}rumu_backup_$stamp.json',
    );
    final payload = await buildPayload();
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(payload),
    );
    return file;
  }

  static Future<File?> findLatestBackup() async {
    final dir = await getApplicationDocumentsDirectory();
    if (!await dir.exists()) return null;
    final files = await dir
        .list()
        .where((e) =>
            e is File &&
            e.uri.pathSegments.last.startsWith('rumu_backup_') &&
            e.uri.pathSegments.last.endsWith('.json'))
        .cast<File>()
        .toList();
    if (files.isEmpty) return null;
    files.sort((a, b) => b.path.compareTo(a.path));
    return files.first;
  }

  static Future<(File, int)> restoreLatest() async {
    final file = await findLatestBackup();
    if (file == null) {
      throw Exception('No se encontró ninguna copia en Documentos');
    }
    final decoded = jsonDecode(await file.readAsString());
    if (decoded is! Map<String, dynamic>) {
      throw Exception('Formato de copia no válido');
    }
    final count = await applyPayload(decoded);
    return (file, count);
  }
}
