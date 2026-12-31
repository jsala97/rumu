import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'iptv_source.dart';
import 'settings.dart';

String? _str(dynamic v) {
  if (v == null) return null;
  final s = v.toString().trim();
  return s.isEmpty ? null : s;
}

class XtreamApi implements IptvSource {
  static const cacheTtl = Duration(hours: 6);
  static const _cacheActions = [
    'get_live_categories',
    'get_live_streams',
    'get_vod_categories',
    'get_vod_streams',
    'get_series_categories',
    'get_series',
  ];

  final String base;
  final String user;
  final String pass;
  final String? cacheKey;
  AccountInfo? _accountInfo;
  XtreamApi(this.base, this.user, this.pass, {this.cacheKey});

  String get _streamExt => streamFormatNotifier.value;

  @override
  String? get detectedEpgUrl => null;

  @override
  AccountInfo? get accountInfo => _accountInfo;

  static Future<File> _cacheFile(String key, String action) async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}${Platform.pathSeparator}cat_${key}_$action.json');
  }

  static Future<void> clearCacheFor(String key) async {
    for (final a in _cacheActions) {
      try {
        final f = await _cacheFile(key, a);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
  }

  @override
  Future<void> clearCache() async {
    final k = cacheKey;
    if (k != null) await clearCacheFor(k);
  }

  Future<dynamic> _getCached(
    String action, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final k = cacheKey;
    if (k != null) {
      try {
        final f = await _cacheFile(k, action);
        if (await f.exists()) {
          final raw = await f.readAsString();
          final decoded = raw.length > 1000000
              ? await Isolate.run(() => jsonDecode(raw))
              : jsonDecode(raw);
          if (decoded is Map &&
              decoded['b'] == base.hashCode &&
              decoded['t'] is int) {
            final age = DateTime.now().difference(
              DateTime.fromMillisecondsSinceEpoch(decoded['t'] as int),
            );
            if (age <= cacheTtl) return decoded['d'];
          }
        }
      } catch (_) {}
    }

    final data = await _get({'action': action}, timeout: timeout);
    if (k != null && data is List) {
      try {
        final f = await _cacheFile(k, action);
        final payload = {
          't': DateTime.now().millisecondsSinceEpoch,
          'b': base.hashCode,
          'd': data,
        };
        final encoded = data.length > 2000
            ? await Isolate.run(() => jsonEncode(payload))
            : jsonEncode(payload);
        await f.writeAsString(encoded);
      } catch (_) {}
    }
    return data;
  }

  @override
  String? restoreUrl(String path) {
    final i = path.indexOf('/');
    if (i < 0) return null;
    return '$base/${path.substring(0, i)}/$user/$pass/${path.substring(i + 1)}';
  }

  @override
  bool get supportsVod => true;

  Future<dynamic> _get(
    Map<String, String> extra, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final uri = Uri.parse('$base/player_api.php').replace(
      queryParameters: {'username': user, 'password': pass, ...extra},
    );
    final res = await http.get(uri).timeout(timeout);
    final text = const Utf8Decoder(allowMalformed: true).convert(res.bodyBytes);
    if (text.length > 1000000) {
      return await Isolate.run(() => jsonDecode(text));
    }
    return jsonDecode(text);
  }

  @override
  Future<bool> login() async {
    final data = await _get({});
    final info = data['user_info'];
    if (info is! Map || '${info['auth']}' != '1') return false;
    final expSec = int.tryParse('${info['exp_date']}');
    _accountInfo = AccountInfo(
      status: _str(info['status']),
      expDate: expSec == null || expSec <= 0
          ? null
          : DateTime.fromMillisecondsSinceEpoch(expSec * 1000, isUtc: true),
      activeCons: int.tryParse('${info['active_cons']}'),
      maxConnections: int.tryParse('${info['max_connections']}'),
    );
    return true;
  }

  @override
  Future<List<Category>> liveCategories() async {
    final data = await _getCached('get_live_categories') as List;
    return data
        .map((e) => Category('${e['category_id']}', '${e['category_name']}'))
        .toList();
  }

  @override
  Future<List<Channel>> liveStreams() async {
    final data = await _getCached(
      'get_live_streams',
      timeout: const Duration(seconds: 90),
    ) as List;
    final ext = _streamExt;
    return data.map((e) {
      final id = '${e['stream_id']}';
      return Channel(
        id,
        '${e['name']}',
        '${e['category_id']}',
        '$base/live/$user/$pass/$id.$ext',
        epgId: e['epg_channel_id']?.toString(),
        logo: _str(e['stream_icon']),
      );
    }).toList();
  }

  Future<List<String>> sampleStreamIds({int limit = 3}) async {
    final cats = await _get({'action': 'get_live_categories'});
    if (cats is! List || cats.isEmpty) return const [];
    final out = <String>[];
    for (final cat in cats.take(3)) {
      final streams = await _get({
        'action': 'get_live_streams',
        'category_id': '${cat['category_id']}',
      });
      if (streams is! List) continue;
      for (final s in streams) {
        final id = _str(s['stream_id']);
        if (id != null && !out.contains(id)) {
          out.add(id);
          if (out.length >= limit) return out;
        }
      }
    }
    return out;
  }

  @override
  Future<List<Category>> vodCategories() async {
    final data = await _getCached('get_vod_categories');
    if (data is! List) return [];
    return data
        .map((e) => Category('${e['category_id']}', '${e['category_name']}'))
        .toList();
  }

  @override
  Future<List<Movie>> movies() async {
    final data = await _getCached(
      'get_vod_streams',
      timeout: const Duration(seconds: 90),
    );
    if (data is! List) return [];
    return data.map((e) {
      final id = '${e['stream_id']}';
      final ext = _str(e['container_extension']) ?? 'mp4';
      return Movie(
        id: id,
        name: '${e['name']}',
        categoryId: '${e['category_id']}',
        url: '$base/movie/$user/$pass/$id.$ext',
        icon: _str(e['stream_icon']),
        rating: _str(e['rating']),
        added: int.tryParse('${e['added']}'),
      );
    }).toList();
  }

  @override
  Future<MovieInfo?> movieInfo(Movie m) async {
    final data = await _get({'action': 'get_vod_info', 'vod_id': m.id});
    final info = data is Map ? data['info'] : null;
    if (info is! Map) return null;
    return MovieInfo(
      plot: _str(info['plot'] ?? info['description']),
      cast: _str(info['cast'] ?? info['actors']),
      director: _str(info['director']),
      genre: _str(info['genre']),
      releaseDate: _str(info['releasedate'] ?? info['release_date']),
      duration: _str(info['duration']),
    );
  }

  @override
  Future<List<Category>> seriesCategories() async {
    final data = await _getCached('get_series_categories');
    if (data is! List) return [];
    return data
        .map((e) => Category('${e['category_id']}', '${e['category_name']}'))
        .toList();
  }

  @override
  Future<List<Series>> seriesList() async {
    final data = await _getCached(
      'get_series',
      timeout: const Duration(seconds: 90),
    );
    if (data is! List) return [];
    return data
        .map((e) => Series(
              id: '${e['series_id']}',
              name: '${e['name']}',
              categoryId: '${e['category_id']}',
              cover: _str(e['cover']),
              plot: _str(e['plot']),
              rating: _str(e['rating']),
              added: int.tryParse('${e['last_modified']}'),
            ))
        .toList();
  }

  @override
  Future<List<Episode>> episodes(Series s) async {
    final data = await _get({'action': 'get_series_info', 'series_id': s.id});
    final eps = data is Map ? data['episodes'] : null;
    final out = <Episode>[];
    void add(int season, dynamic list) {
      if (list is! List) return;
      for (final e in list) {
        final id = '${e['id']}';
        final ext = _str(e['container_extension']) ?? 'mp4';
        out.add(Episode(
          id: id,
          title: _str(e['title']) ?? 'Episodio ${e['episode_num']}',
          season: season,
          number: int.tryParse('${e['episode_num']}') ?? 0,
          url: '$base/series/$user/$pass/$id.$ext',
        ));
      }
    }

    if (eps is Map) {
      eps.forEach((k, v) => add(int.tryParse('$k') ?? 0, v));
    } else if (eps is List) {
      for (var i = 0; i < eps.length; i++) {
        add(i + 1, eps[i]);
      }
    }
    return out;
  }
}