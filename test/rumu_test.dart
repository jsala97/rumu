import 'package:flutter_test/flutter_test.dart';
import 'package:rumu/data/category_prefs.dart';
import 'package:rumu/data/epg.dart';
import 'package:rumu/data/iptv_source.dart';
import 'package:rumu/data/m3u_source.dart';
import 'package:rumu/data/progress_store.dart';
import 'package:rumu/data/server_test.dart';
import 'package:rumu/data/settings.dart';
import 'package:rumu/data/tmdb.dart';

void main() {
  group('safeError', () {
    test('redacts HTTP and HTTPS URLs with credentials', () {
      final msg = safeError(
        'ClientException: Failed http://host.com:8080/live/user/pass/123.m3u8 timeout',
      );
      expect(msg, isNot(contains('user')));
      expect(msg, isNot(contains('pass')));
      expect(msg, contains('[url]'));
    });
  });

  group('EPG & normalizeName', () {
    test('strips country prefix, brackets, accents and quality tags', () {
      expect(normalizeName('ES: Antena 3 FHD RAW'), 'antena3');
      expect(normalizeName('GO: Telecinco [4K] (Backup)'), 'telecinco');
      expect(normalizeName('La 1 España 1080p'), 'la1espana');
    });

    test('matches programmes by epgId and fallback normalized name', () {
      final now = DateTime.now().toUtc();
      final pNow = Programme(
        'Telediario',
        'Noticias',
        now.subtract(const Duration(minutes: 15)),
        now.add(const Duration(minutes: 15)),
      );
      final pNext = Programme(
        'Película',
        '',
        now.add(const Duration(minutes: 15)),
        now.add(const Duration(minutes: 105)),
      );
      final epg = Epg(
        {'la1.es': [pNow, pNext]},
        {'la1': 'la1.es'},
      );

      final byId = Channel('1', 'Canal cualquiera', 'c1', 'u', epgId: 'la1.es');
      expect(epg.nowOn(byId)?.title, 'Telediario');
      expect(epg.nextOn(byId)?.title, 'Película');

      final byName = Channel('2', 'ES: La 1 FHD', 'c1', 'u');
      expect(epg.nowOn(byName)?.title, 'Telediario');
    });
  });

  group('cleanName & learnPrefixes', () {
    test('removes frequent prefixes and converts superscripts', () {
      learnPrefixes([
        'ES | La 1',
        'ES | La 2',
        'ES | Antena 3',
        'ES | Cuatro',
        'ES | Telecinco',
      ]);
      expect(cleanName('ES | Antena 3 ᴴᴰ'), 'Antena 3 HD');
      expect(cleanName('RARO | Canal Único'), 'RARO | Canal Único');
    });
  });

  group('matchesLang', () {
    test('matches ISO codes and localized track titles', () {
      expect(matchesLang('es', 'spa', null), isTrue);
      expect(matchesLang('es', null, 'Castellano 5.1'), isTrue);
      expect(matchesLang('en', 'eng', null), isTrue);
      expect(matchesLang('es', 'eng', 'English'), isFalse);
    });
  });

  group('parseVodTitle', () {
    test('extracts year and strips quality/language tags', () {
      final p = parseVodTitle('Spider-Man: Brand New Day (2026) 4K HDR10 Dual');
      expect(p.year, '2026');
      expect(p.title, 'Spider-Man: Brand New Day');
    });
  });

  group('pathOf', () {
    test('extracts credential-free path from Xtream VOD URL', () {
      expect(
        pathOf('http://srv.example:8080/movie/myuser/mypass/456.mkv'),
        'movie/456.mkv',
      );
      expect(pathOf('invalid'), '');
    });
  });

  group('CategoryPrefs', () {
    test('applies custom order, hides excluded categories and appends new ones', () {
      final all = [
        Category('1', 'Deportes'),
        Category('2', 'Cine'),
        Category('3', 'Noticias'),
        Category('4', 'Documentales'),
      ];
      final prefs = CategoryPrefs({'3'}, ['2', '1']);
      final out = prefs.apply(all);
      expect(out.map((c) => c.id).toList(), ['2', '1', '4']);
    });
  });

  group('parseM3u', () {
    test('parses header url-tvg, attributes, groups and channels', () {
      const sample = '''
#EXTM3U url-tvg="https://epg.example/guide.xml.gz"
#EXTINF:-1 tvg-id="la1.es" tvg-logo="https://img/la1.png" group-title="General",La 1 HD
http://stream.example/la1.m3u8
#EXTINF:-1 tvg-name="Sin Coma"
http://stream.example/ch2.ts
''';
      final parsed = parseM3u(sample);
      expect(parsed.epgUrl, 'https://epg.example/guide.xml.gz');
      expect(parsed.channels.length, 2);
      expect(parsed.channels[0].name, 'La 1 HD');
      expect(parsed.channels[0].epgId, 'la1.es');
      expect(parsed.channels[0].logo, 'https://img/la1.png');
      expect(parsed.channels[0].categoryId, 'General');
      expect(parsed.channels[1].name, 'Sin Coma');
      expect(parsed.channels[1].categoryId, 'Sin grupo');
    });
  });

  group('ServerResult scoring', () {
    test('ranks fast stable stream above slow unstable stream', () {
      final fast = ServerResult(
        server: 'http://fast',
        ok: true,
        latencyMs: 80,
        ttfbMs: 350,
        mbps: 10.0,
        stable: true,
      );
      final slow = ServerResult(
        server: 'http://slow',
        ok: true,
        latencyMs: 450,
        ttfbMs: 2800,
        mbps: 12.0,
        stable: false,
      );
      final failed = ServerResult(server: 'http://dead', ok: false, error: 'err');
      expect(fast.score, greaterThan(slow.score));
      expect(slow.score, greaterThan(failed.score));
      expect(fast.qualityLabel, 'Excelente');
      expect(failed.qualityLabel, 'Error');
    });
  });
}
