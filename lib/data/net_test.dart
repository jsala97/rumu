import 'dart:async';
import 'dart:typed_data';
import 'package:http/http.dart' as http;

class TestServer {
  final String name;
  final String pingUrl;
  final String downloadUrl;
  final String? uploadUrl;
  final bool rangePing;
  final bool distant;

  const TestServer({
    required this.name,
    required this.pingUrl,
    required this.downloadUrl,
    this.uploadUrl,
    this.rangePing = false,
    this.distant = false,
  });
}

const testServers = [
  TestServer(
    name: 'Cloudflare',
    pingUrl: 'https://speed.cloudflare.com/__down?bytes=0',
    downloadUrl: 'https://speed.cloudflare.com/__down?bytes=25000000',
    uploadUrl: 'https://speed.cloudflare.com/__up',
  ),
  TestServer(
    name: 'Hetzner (Alemania)',
    pingUrl: 'https://fsn1-speed.hetzner.com/100MB.bin',
    downloadUrl: 'https://fsn1-speed.hetzner.com/1GB.bin',
    rangePing: true,
    distant: true,
  ),
];

/// Token simple para cancelar un test en curso (por ejemplo al salir de la pantalla).
class CancelToken {
  bool cancelled = false;
  final List<http.Client> _clients = [];

  void track(http.Client c) => _clients.add(c);

  void cancel() {
    cancelled = true;
    for (final c in _clients) {
      try {
        c.close();
      } catch (_) {}
    }
    _clients.clear();
  }
}

/// Latencia en ms (mediana de varias medidas), descartando la primera (handshake TLS).
Future<int> measurePing(TestServer s, {CancelToken? cancel}) async {
  final client = http.Client();
  cancel?.track(client);
  try {
    final times = <double>[];
    for (var i = 0; i < 6; i++) {
      if (cancel?.cancelled ?? false) throw Exception('Cancelado');
      final sw = Stopwatch()..start();
      final res = await client
          .get(
            Uri.parse(s.pingUrl),
            headers: {
              if (s.rangePing) 'Range': 'bytes=0-0',
              'Cache-Control': 'no-cache',
            },
          )
          .timeout(const Duration(seconds: 5));
      sw.stop();
      if (res.statusCode != 200 && res.statusCode != 206) {
        throw Exception('HTTP ${res.statusCode}');
      }
      var ms = sw.elapsedMicroseconds / 1000;
      final st = res.headers['server-timing'];
      final m = st == null ? null : RegExp(r'dur=([\d.]+)').firstMatch(st);
      if (m != null) ms -= double.parse(m.group(1)!);
      if (i > 0) times.add(ms < 0 ? 0 : ms);
    }
    times.sort();
    // Mediana para evitar picos aislados.
    return times[times.length ~/ 2].round();
  } finally {
    client.close();
  }
}

/// Descarga en Mbps con varias conexiones y reporte de progreso en vivo.
Future<double> measureDownloadMbps(
  TestServer s, {
  int connections = 4,
  Duration duration = const Duration(seconds: 7),
  void Function(double mbps, double progress)? onProgress,
  CancelToken? cancel,
}) async {
  var bytes = 0;
  var running = true;
  Object? firstError;
  final clients = <http.Client>[];

  Future<void> worker() async {
    final client = http.Client();
    clients.add(client);
    cancel?.track(client);
    try {
      while (running && !(cancel?.cancelled ?? false)) {
        final req = http.Request('GET', Uri.parse(s.downloadUrl))
          ..headers['Cache-Control'] = 'no-cache';
        final res = await client.send(req).timeout(const Duration(seconds: 10));
        if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
        await for (final chunk in res.stream) {
          if (!running || (cancel?.cancelled ?? false)) break;
          bytes += chunk.length;
        }
      }
    } catch (e) {
      if (running && !(cancel?.cancelled ?? false)) {
        firstError ??= e;
      }
    }
  }

  final workerFutures = List.generate(connections, (_) => worker());
  final sw = Stopwatch()..start();

  try {
    // Calentamiento breve para que TCP arranque.
    await Future.delayed(const Duration(milliseconds: 1200));
    if (cancel?.cancelled ?? false) throw Exception('Cancelado');

    final b0 = bytes;
    final t0 = sw.elapsedMilliseconds;
    final totalMs = duration.inMilliseconds;

    while (sw.elapsedMilliseconds - t0 < totalMs) {
      if (cancel?.cancelled ?? false) throw Exception('Cancelado');
      await Future.delayed(const Duration(milliseconds: 250));
      final dt = sw.elapsedMilliseconds - t0;
      if (dt > 0) {
        final mbps = (bytes - b0) * 8 / 1000000 / (dt / 1000);
        onProgress?.call(mbps, (dt / totalMs).clamp(0.0, 1.0));
      }
    }

    final dt = sw.elapsedMilliseconds - t0;
    final delta = bytes - b0;
    if (delta <= 0 || dt <= 0) {
      throw firstError ?? Exception('No se recibieron datos');
    }
    final finalMbps = delta * 8 / 1000000 / (dt / 1000);
    onProgress?.call(finalMbps, 1.0);
    return finalMbps;
  } finally {
    running = false;
    for (final c in clients) {
      try {
        c.close();
      } catch (_) {}
    }
    // Esperar silenciosamente a que terminen los workers para no dejar errores sin capturar.
    await Future.wait(workerFutures).catchError((_) => <void>[]);
  }
}

/// Subida en Mbps enviando bloques moderados en bucle durante ~5 segundos.
Future<double> measureUploadMbps(
  TestServer s, {
  int connections = 2,
  Duration duration = const Duration(seconds: 5),
  void Function(double mbps, double progress)? onProgress,
  CancelToken? cancel,
}) async {
  final url = s.uploadUrl;
  if (url == null) throw Exception('Este servidor no admite subida');

  final payload = Uint8List(2 * 1024 * 1024); // 2 MB por bloque
  var sentBytes = 0;
  var running = true;
  Object? firstError;
  final clients = <http.Client>[];

  Future<void> worker() async {
    final client = http.Client();
    clients.add(client);
    cancel?.track(client);
    try {
      while (running && !(cancel?.cancelled ?? false)) {
        final res = await client
            .post(
              Uri.parse(url),
              headers: {'Content-Type': 'application/octet-stream'},
              body: payload,
            )
            .timeout(const Duration(seconds: 15));
        if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
        if (running && !(cancel?.cancelled ?? false)) {
          sentBytes += payload.length;
        }
      }
    } catch (e) {
      if (running && !(cancel?.cancelled ?? false)) {
        firstError ??= e;
      }
    }
  }

  final workerFutures = List.generate(connections, (_) => worker());
  final sw = Stopwatch()..start();
  final totalMs = duration.inMilliseconds;

  try {
    while (sw.elapsedMilliseconds < totalMs) {
      if (cancel?.cancelled ?? false) throw Exception('Cancelado');
      await Future.delayed(const Duration(milliseconds: 300));
      final dt = sw.elapsedMilliseconds;
      if (dt > 0 && sentBytes > 0) {
        final mbps = sentBytes * 8 / 1000000 / (dt / 1000);
        onProgress?.call(mbps, (dt / totalMs).clamp(0.0, 1.0));
      }
    }
    // Si aún no se completó ni un bloque en 5 s (subida muy lenta), esperar un poco más.
    if (sentBytes == 0 && firstError == null) {
      for (var i = 0; i < 10 && sentBytes == 0 && firstError == null; i++) {
        if (cancel?.cancelled ?? false) throw Exception('Cancelado');
        await Future.delayed(const Duration(milliseconds: 500));
      }
    }
    final dt = sw.elapsedMilliseconds;
    if (sentBytes <= 0 || dt <= 0) {
      throw firstError ?? Exception('No se pudo medir la subida');
    }
    final finalMbps = sentBytes * 8 / 1000000 / (dt / 1000);
    onProgress?.call(finalMbps, 1.0);
    return finalMbps;
  } finally {
    running = false;
    for (final c in clients) {
      try {
        c.close();
      } catch (_) {}
    }
    await Future.wait(workerFutures).catchError((_) => <void>[]);
  }
}
