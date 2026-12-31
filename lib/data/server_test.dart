import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'net_test.dart';
import 'xtream_api.dart';

class ServerResult {
  final String server;
  final bool ok;
  final int? latencyMs;
  final int? ttfbMs;
  final double? mbps;
  final bool stable;
  final String? error;

  ServerResult({
    required this.server,
    required this.ok,
    this.latencyMs,
    this.ttfbMs,
    this.mbps,
    this.stable = true,
    this.error,
  });

  /// Puntuación compuesta (mayor = mejor): prioriza arranque rápido, estabilidad y tasa.
  double get score {
    if (!ok) return -1;
    final lat = (latencyMs ?? 2000).clamp(20, 5000);
    final start = (ttfbMs ?? lat * 2).clamp(50, 8000);
    final speedBonus = ((mbps ?? 0).clamp(0.0, 25.0)) * 3.0;
    final stabilityBonus = (mbps != null && stable) ? 25.0 : 0.0;
    final startScore = (4000 - start) / 40.0; // hasta ~98 pts
    final latScore = (2000 - lat) / 40.0; // hasta ~49 pts
    return startScore + latScore + speedBonus + stabilityBonus;
  }

  String get qualityLabel {
    if (!ok) return 'Error';
    if (mbps == null) return (latencyMs ?? 9999) < 400 ? 'Responde' : 'Lento';
    if (stable && (ttfbMs ?? 9999) < 1200 && mbps! >= 4) return 'Excelente';
    if (stable && (ttfbMs ?? 9999) < 2500) return 'Bueno';
    return 'Regular';
  }
}

class _StreamProbe {
  final int ttfbMs;
  final double mbps;
  final bool stable;
  _StreamProbe(this.ttfbMs, this.mbps, this.stable);
}

Future<_StreamProbe?> _probeDirectStream(
  String url, {
  CancelToken? cancel,
}) async {
  final client = http.Client();
  cancel?.track(client);
  try {
    final sw = Stopwatch()..start();
    final res = await client
        .send(http.Request('GET', Uri.parse(url)))
        .timeout(const Duration(seconds: 7));
    if (res.statusCode != 200) return null;

    var bytes = 0;
    int? ttfbMs;
    var lastChunkMs = 0;
    var maxGapMs = 0;
    final done = Completer<void>();

    final sub = res.stream.listen(
      (chunk) {
        if (cancel?.cancelled ?? false) {
          if (!done.isCompleted) done.complete();
          return;
        }
        final nowMs = sw.elapsedMilliseconds;
        if (ttfbMs == null) {
          ttfbMs = nowMs;
        } else {
          final gap = nowMs - lastChunkMs;
          if (gap > maxGapMs) maxGapMs = gap;
        }
        lastChunkMs = nowMs;
        bytes += chunk.length;
      },
      onDone: () {
        if (!done.isCompleted) done.complete();
      },
      onError: (_) {
        if (!done.isCompleted) done.complete();
      },
      cancelOnError: true,
    );

    await Future.any([
      done.future,
      Future.delayed(const Duration(seconds: 4)),
    ]);
    final totalMs = sw.elapsedMilliseconds;
    await sub.cancel();

    final first = ttfbMs;
    if (first == null || bytes < 80000) return null;
    final streamMs = (totalMs - first).clamp(200, 60000);
    final mbps = bytes * 8 / 1000000 / (streamMs / 1000);
    return _StreamProbe(first, mbps, maxGapMs < 1500);
  } catch (_) {
    return null;
  } finally {
    client.close();
  }
}

/// Si `.ts` falla, resuelve el primer segmento de la lista `.m3u8` y lo mide.
Future<_StreamProbe?> _probeHlsStream(
  String m3u8Url, {
  CancelToken? cancel,
}) async {
  final client = http.Client();
  cancel?.track(client);
  try {
    final sw = Stopwatch()..start();
    final res = await client
        .get(Uri.parse(m3u8Url))
        .timeout(const Duration(seconds: 6));
    if (res.statusCode != 200) return null;
    final playlistMs = sw.elapsedMilliseconds;
    final baseUri = res.request?.url ?? Uri.parse(m3u8Url);
    final lines = const LineSplitter().convert(res.body);
    final segLine = lines
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty && !l.startsWith('#'))
        .firstOrNull;
    if (segLine == null) return null;
    final segUrl = baseUri.resolve(segLine).toString();
    final probe = await _probeDirectStream(segUrl, cancel: cancel);
    if (probe == null) return null;
    return _StreamProbe(playlistMs + probe.ttfbMs, probe.mbps, probe.stable);
  } catch (_) {
    return null;
  } finally {
    client.close();
  }
}

Future<ServerResult> testServer(
  String server,
  String user,
  String pass, {
  CancelToken? cancel,
}) async {
  final api = XtreamApi(server, user, pass);
  final sw = Stopwatch()..start();
  try {
    if (cancel?.cancelled ?? false) {
      return ServerResult(server: server, ok: false, error: 'Cancelado');
    }
    final ok = await api.login().timeout(const Duration(seconds: 8));
    final firstLatency = sw.elapsedMilliseconds;
    if (!ok) {
      return ServerResult(
        server: server,
        ok: false,
        error: 'Credenciales rechazadas',
      );
    }

    // Segunda medida rápida para evitar el pico inicial de DNS/TLS.
    var latency = firstLatency;
    try {
      final sw2 = Stopwatch()..start();
      await api.login().timeout(const Duration(seconds: 6));
      latency = sw2.elapsedMilliseconds;
    } catch (_) {}

    _StreamProbe? probe;
    try {
      final ids = await api.sampleStreamIds(limit: 3);
      for (final id in ids) {
        if (cancel?.cancelled ?? false) break;
        probe = await _probeDirectStream(
          '$server/live/$user/$pass/$id.ts',
          cancel: cancel,
        );
        probe ??= await _probeHlsStream(
          '$server/live/$user/$pass/$id.m3u8',
          cancel: cancel,
        );
        if (probe != null) break;
      }
    } catch (_) {}

    return ServerResult(
      server: server,
      ok: true,
      latencyMs: latency,
      ttfbMs: probe?.ttfbMs,
      mbps: probe?.mbps,
      stable: probe?.stable ?? true,
    );
  } catch (_) {
    return ServerResult(
      server: server,
      ok: false,
      error: 'Sin respuesta o error de red',
    );
  }
}
