import 'dart:convert';
import 'dart:isolate';
import 'package:http/http.dart' as http;
import 'iptv_source.dart';

class ParsedM3u {
  final List<Category> categories;
  final List<Channel> channels;
  final String? epgUrl;
  ParsedM3u(this.categories, this.channels, this.epgUrl);
}

final _m3uAttr = RegExp(r'([\w-]+)="([^"]*)"');

ParsedM3u parseM3u(String text) {
  final channels = <Channel>[];
  final groups = <String>{};
  String? epgUrl;
  String? name;
  String? epgId;
  String? logo;
  var group = 'Sin grupo';

  for (final raw in const LineSplitter().convert(text)) {
    final line = raw.trim();
    if (line.isEmpty) continue;

    if (line.startsWith('#EXTM3U')) {
      final attrs = {
        for (final m in _m3uAttr.allMatches(line))
          m.group(1)!.toLowerCase(): m.group(2)!,
      };
      final tvg = (attrs['url-tvg'] ?? attrs['x-tvg-url'] ?? '').trim();
      if (tvg.isNotEmpty) {
        final first = tvg
            .split(',')
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .firstOrNull;
        if (first != null) epgUrl = first;
      }
      continue;
    }

    if (line.startsWith('#EXTINF')) {
      final attrs = {
        for (final m in _m3uAttr.allMatches(line))
          m.group(1)!.toLowerCase(): m.group(2)!,
      };
      final lastQuote = line.lastIndexOf('"');
      final comma = line.indexOf(',', lastQuote < 0 ? 0 : lastQuote);
      var n = comma >= 0 ? line.substring(comma + 1).trim() : '';
      if (n.isEmpty) n = attrs['tvg-name'] ?? 'Sin nombre';
      name = n;
      epgId = attrs['tvg-id'];
      logo = attrs['tvg-logo'];
      group = (attrs['group-title'] ?? '').trim();
      if (group.isEmpty) group = 'Sin grupo';
    } else if (!line.startsWith('#')) {
      if (name != null) {
        groups.add(group);
        channels.add(Channel(line, name, group, line, epgId: epgId, logo: logo));
        name = null;
      }
    }
  }
  return ParsedM3u([for (final g in groups) Category(g, g)], channels, epgUrl);
}

class M3uSource implements IptvSource {
  final String url;
  M3uSource(this.url);

  Future<ParsedM3u>? _cache;
  String? _detectedEpgUrl;

  @override
  String? get detectedEpgUrl => _detectedEpgUrl;

  @override
  AccountInfo? get accountInfo => null;

  @override
  Future<void> clearCache() async {
    _cache = null;
  }

  Future<ParsedM3u> _load() => _cache ??= _download();

  Future<ParsedM3u> _download() async {
    final res =
        await http.get(Uri.parse(url)).timeout(const Duration(seconds: 60));
    if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
    final text = utf8.decode(res.bodyBytes, allowMalformed: true);
    final parsed = await Isolate.run(() => parseM3u(text));
    _detectedEpgUrl = parsed.epgUrl;
    return parsed;
  }

  @override
  String? restoreUrl(String path) => null;

  @override
  Future<bool> login() async {
    try {
      return (await _load()).channels.isNotEmpty;
    } catch (_) {
      _cache = null;
      rethrow;
    }
  }

  @override
  Future<List<Category>> liveCategories() async => (await _load()).categories;

  @override
  Future<List<Channel>> liveStreams() async => (await _load()).channels;

  @override
  bool get supportsVod => false;

  @override
  Future<List<Category>> vodCategories() async => [];

  @override
  Future<List<Movie>> movies() async => [];

  @override
  Future<MovieInfo?> movieInfo(Movie m) async => null;

  @override
  Future<List<Category>> seriesCategories() async => [];

  @override
  Future<List<Series>> seriesList() async => [];

  @override
  Future<List<Episode>> episodes(Series s) async => [];
}