import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../core/constants/app_constants.dart';
import 'companion_client.dart';

enum SpeedtestPhase {
  connecting,
  ping,
  download,
  upload,
  done,
}

/// Progres real-time saat uji kecepatan berlangsung.
class SpeedtestProgress {
  final SpeedtestPhase phase;
  final int? pingMs;
  final double downloadMbps;
  final double uploadMbps;
  final double progress;
  final String serverName;
  final String source;

  const SpeedtestProgress({
    required this.phase,
    this.pingMs,
    this.downloadMbps = 0,
    this.uploadMbps = 0,
    this.progress = 0,
    this.serverName = 'Mencari server...',
    this.source = 'LibreSpeed',
  });

  double get activeMbps =>
      phase == SpeedtestPhase.upload ? uploadMbps : downloadMbps;
}

/// Hasil akhir uji kecepatan internet / Wi-Fi.
class SpeedtestResult {
  final int pingMs;
  final double downloadMbps;
  final double uploadMbps;
  final String quality; // 'Sangat Cepat', 'Lancar', 'Cukup', 'Lambat'
  final String source; // 'LibreSpeed', 'Layanan PC Rumah', atau 'CDN Fallback'
  final String serverName;

  const SpeedtestResult({
    required this.pingMs,
    required this.downloadMbps,
    this.uploadMbps = 0.0,
    required this.quality,
    required this.source,
    this.serverName = '',
  });

  String get downloadFormatted => '${downloadMbps.toStringAsFixed(1)} Mbps';
  String get uploadFormatted => '${uploadMbps.toStringAsFixed(1)} Mbps';
}

/// Representasi server publik LibreSpeed Open-Source.
class LibreSpeedServer {
  final String name;
  final String serverUrl;
  final String dlPath;
  final String ulPath;
  final String pingPath;

  const LibreSpeedServer({
    required this.name,
    required this.serverUrl,
    required this.dlPath,
    required this.ulPath,
    required this.pingPath,
  });

  Uri get downloadUri {
    final sep = dlPath.contains('?') ? '&' : '?ckSize=4&';
    return _resolve('$dlPath${sep}r=${math.Random().nextInt(999999)}');
  }

  Uri get uploadUri => _resolve(ulPath);

  Uri get pingUri {
    final sep = pingPath.contains('?') ? '&' : '?';
    return _resolve('$pingPath${sep}r=${math.Random().nextInt(999999)}');
  }

  LibreSpeedServer copyWith({String? name}) {
    return LibreSpeedServer(
      name: name ?? this.name,
      serverUrl: serverUrl,
      dlPath: dlPath,
      ulPath: ulPath,
      pingPath: pingPath,
    );
  }

  Uri _resolve(String path) {
    final cleanBase = serverUrl.replaceAll(RegExp(r'/+$'), '');
    final cleanPath = path.replaceAll(RegExp(r'^/+'), '');
    return Uri.parse('$cleanBase/$cleanPath');
  }

  factory LibreSpeedServer.fromJson(Map<String, dynamic> json) {
    return LibreSpeedServer(
      name: (json['name'] ?? 'LibreSpeed Server').toString(),
      serverUrl: (json['server'] ?? '').toString(),
      dlPath: (json['dlURL'] ?? 'garbage.php').toString(),
      ulPath: (json['ulURL'] ?? 'empty.php').toString(),
      pingPath: (json['pingURL'] ?? 'empty.php').toString(),
    );
  }
}

/// Service uji kecepatan berbasis mesin open-source **LibreSpeed Native**.
///
/// Urutan eksekusi:
/// 1. Layanan Pendamping PC (`home-server`) jika online dan mendukung endpoint `/speedtest/*`.
/// 2. Cluster publik LibreSpeed (`librespeed.org/backend-servers/servers.php` + daftar bawaan):
///    auto-select server dengan ping terendah → ukur Ping → Download multi-stream → Upload.
/// 3. Fallback CDN (`cachefly` / `cloudflare`) jika seluruh server LibreSpeed tidak terjangkau.
class SpeedtestService {
  final http.Client _httpClient;
  final CompanionClient _companionClient;

  static const String _serversEndpoint =
      'https://librespeed.org/backend-servers/servers.php';

  static const Map<String, String> _browserHeaders = {
    'User-Agent':
        'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36',
    'Accept': '*/*',
    'Cache-Control': 'no-cache',
  };

  /// Node Edge terdekat (Cloudflare Anycast CGK/SIN + cadangan LibreSpeed).
  static const LibreSpeedServer _cloudflareEdge = LibreSpeedServer(
    name: 'Cloudflare Edge',
    serverUrl: 'https://speed.cloudflare.com',
    dlPath: '__down?bytes=8000000',
    ulPath: '__up',
    pingPath: '__down?bytes=0',
  );

  /// Daftar cadangan server LibreSpeed bila API daftar server tidak dapat diakses.
  static const List<LibreSpeedServer> _builtinServers = [
    _cloudflareEdge,
    LibreSpeedServer(
      name: 'Tokyo, Japan (A573)',
      serverUrl: 'https://librespeed.a573.net',
      dlPath: 'backend/garbage.php',
      ulPath: 'backend/empty.php',
      pingPath: 'backend/empty.php',
    ),
    LibreSpeedServer(
      name: 'Frankfurt, Germany (Clouvider)',
      serverUrl: 'https://fra.speedtest.clouvider.net/backend',
      dlPath: 'garbage.php',
      ulPath: 'empty.php',
      pingPath: 'empty.php',
    ),
    LibreSpeedServer(
      name: 'Amsterdam, Netherlands (Clouvider)',
      serverUrl: 'https://ams.speedtest.clouvider.net/backend',
      dlPath: 'garbage.php',
      ulPath: 'empty.php',
      pingPath: 'empty.php',
    ),
    LibreSpeedServer(
      name: 'Los Angeles, USA (Clouvider)',
      serverUrl: 'https://la.speedtest.clouvider.net/backend',
      dlPath: 'garbage.php',
      ulPath: 'empty.php',
      pingPath: 'empty.php',
    ),
  ];

  static const List<String> _cdnFallbacks = [
    'https://cachefly.cachefly.net/10mb.test',
    'https://speed.cloudflare.com/__down?bytes=4000000',
  ];

  SpeedtestService({
    http.Client? httpClient,
    CompanionClient? companionClient,
  })  : _httpClient = httpClient ?? http.Client(),
        _companionClient = companionClient ?? CompanionClient();

  /// Jalankan uji kecepatan sekali tunggu (kompatibel dengan pemanggil non-stream).
  Future<SpeedtestResult> runTest() async {
    SpeedtestProgress? last;
    await for (final p in runTestStream()) {
      last = p;
    }
    if (last == null) {
      throw Exception('Uji kecepatan gagal dimulai.');
    }
    return SpeedtestResult(
      pingMs: last.pingMs ?? 0,
      downloadMbps: last.downloadMbps,
      uploadMbps: last.uploadMbps,
      quality: evaluateQuality(last.downloadMbps),
      source: last.source,
      serverName: last.serverName,
    );
  }

  /// Jalankan uji kecepatan dengan pembaruan progres real-time untuk Dark Navy Gauge.
  Stream<SpeedtestProgress> runTestStream() async* {
    yield const SpeedtestProgress(
      phase: SpeedtestPhase.connecting,
      progress: 0.05,
      serverName: 'Memilih server terdekat...',
    );

    // 1. LibreSpeed / Cloudflare Edge Server Discovery & Auto-Select (Internet WAN)
    final candidates = await _fetchLibreSpeedCandidates();
    final best = await _selectFastestServer(candidates);

    if (best != null) {
      final server = best.server;
      final pingMs = best.pingMs;

      yield SpeedtestProgress(
        phase: SpeedtestPhase.ping,
        pingMs: pingMs,
        progress: 0.18,
        serverName: server.name,
        source: 'LibreSpeed',
      );

      // 2. Download Multi-Stream (3 koneksi paralel, maks 5 detik / 24 MB)
      double latestDlMbps = 0.0;
      await for (final dl in _runLibreSpeedDownload(server, pingMs)) {
        latestDlMbps = dl.downloadMbps;
        yield dl;
      }

      if (latestDlMbps > 0) {
        // 3. Upload Multi-Stream (3 koneksi paralel, ukuran chunk adaptif)
        double latestUlMbps = 0.0;
        await for (final ul
            in _runLibreSpeedUpload(server, pingMs, latestDlMbps)) {
          latestUlMbps = ul.uploadMbps;
          yield ul;
        }

        yield SpeedtestProgress(
          phase: SpeedtestPhase.done,
          pingMs: pingMs,
          downloadMbps: latestDlMbps,
          uploadMbps: latestUlMbps,
          progress: 1.0,
          serverName: server.name,
          source: server.serverUrl.contains('cloudflare.com')
              ? 'Cloudflare Edge'
              : 'LibreSpeed',
        );
        return;
      }
    }

    // 4. Fallback CDN jika server LibreSpeed gagal
    final cdnResult = await _runCdnFallbackSpeedtest();
    if (cdnResult.downloadMbps > 0) {
      yield SpeedtestProgress(
        phase: SpeedtestPhase.done,
        pingMs: cdnResult.pingMs,
        downloadMbps: cdnResult.downloadMbps,
        uploadMbps: 0,
        progress: 1.0,
        serverName: cdnResult.serverName,
        source: cdnResult.source,
      );
      return;
    }

    // 5. Fallback terakhir ke Companion PC jika Internet WAN tidak terjangkau
    try {
      final health = await _companionClient.checkHealth();
      if (health.isAvailable && _companionClient.hasCompanion8090) {
        final pcRes = await _tryCompanionSpeedtest();
        if (pcRes != null) {
          yield SpeedtestProgress(
            phase: SpeedtestPhase.done,
            pingMs: pcRes.pingMs,
            downloadMbps: pcRes.downloadMbps,
            uploadMbps: pcRes.uploadMbps,
            progress: 1.0,
            serverName: pcRes.serverName,
            source: pcRes.source,
          );
          return;
        }
      }
    } catch (_) {}

    yield SpeedtestProgress(
      phase: SpeedtestPhase.done,
      pingMs: cdnResult.pingMs,
      downloadMbps: 0,
      uploadMbps: 0,
      progress: 1.0,
      serverName: cdnResult.serverName,
      source: cdnResult.source,
    );
  }

  Future<SpeedtestResult?> _tryCompanionSpeedtest() async {
    try {
      final base = _companionClient.activeBaseUrl;
      final pingSw = Stopwatch()..start();
      final pingRes = await _httpClient
          .get(Uri.parse('$base/speedtest/ping'))
          .timeout(const Duration(seconds: 2));
      pingSw.stop();
      if (pingRes.statusCode != 200) return null;

      final dlSw = Stopwatch()..start();
      final dlRes = await _httpClient
          .get(Uri.parse('$base/speedtest/download'))
          .timeout(const Duration(seconds: 6));
      dlSw.stop();
      if (dlRes.statusCode != 200 || dlRes.bodyBytes.isEmpty) return null;

      final sec = dlSw.elapsedMilliseconds / 1000.0;
      final mbps =
          sec > 0 ? (dlRes.bodyBytes.length * 8) / (sec * 1000000.0) : 0.0;
      final isLan = base.contains(AppConstants.companionLanHost);
      return SpeedtestResult(
        pingMs: pingSw.elapsedMilliseconds,
        downloadMbps: mbps,
        quality: evaluateQuality(mbps),
        source: 'Layanan PC Rumah',
        serverName: isLan
            ? '${AppConstants.companionDisplayHost} (LAN)'
            : '${AppConstants.companionDisplayHost} (Tailscale)',
      );
    } catch (_) {
      return null;
    }
  }

  /// Parse JSON array dari API `librespeed.org/backend-servers/servers.php`.
  static List<LibreSpeedServer> parseLibreSpeedServers(String body) {
    final decoded = json.decode(body);
    if (decoded is! List) return const [];
    return decoded
        .whereType<Map<String, dynamic>>()
        .map(LibreSpeedServer.fromJson)
        .where((s) => s.serverUrl.startsWith('http'))
        .toList();
  }

  /// Pilih nilai Ping murni terbaik dari sampel warm-up (ambil nilai positif terendah).
  static int pickWarmPingMs(List<int> samples) {
    final valid = samples.where((v) => v > 0).toList()..sort();
    if (valid.isEmpty) return 0;
    return valid.first;
  }

  /// Format nama PoP Cloudflare dari header `cf-ray` (mis. `8abc123-CGK` -> `Cloudflare Edge (CGK)`).
  static String formatCloudflareName(String? cfRayHeader) {
    if (cfRayHeader == null || cfRayHeader.isEmpty) return 'Cloudflare Edge';
    final idx = cfRayHeader.lastIndexOf('-');
    if (idx != -1 && idx + 1 < cfRayHeader.length) {
      final iata = cfRayHeader.substring(idx + 1).trim().toUpperCase();
      if (iata.length == 3) {
        return 'Cloudflare Edge ($iata)';
      }
    }
    return 'Cloudflare Edge';
  }

  Future<List<LibreSpeedServer>> _fetchLibreSpeedCandidates() async {
    // Selalu sertakan Cloudflare Edge di urutan teratas agar PoP terdekat (CGK/SIN) ikut bersaing
    final list = <LibreSpeedServer>[_cloudflareEdge];
    try {
      final res = await _httpClient
          .get(Uri.parse(_serversEndpoint), headers: _browserHeaders)
          .timeout(const Duration(seconds: 4));
      if (res.statusCode == 200) {
        final parsed = parseLibreSpeedServers(res.body);
        // Prioritaskan server Asia / terdekat terlebih dahulu
        parsed.sort((a, b) {
          final aPref = _regionPriority(a.name);
          final bPref = _regionPriority(b.name);
          return aPref.compareTo(bPref);
        });
        list.addAll(parsed.take(5));
      }
    } catch (_) {}

    for (final builtin in _builtinServers) {
      if (!list.any((s) => s.serverUrl == builtin.serverUrl)) {
        list.add(builtin);
      }
    }
    return list;
  }

  int _regionPriority(String name) {
    final lower = name.toLowerCase();
    if (lower.contains('indonesia') ||
        lower.contains('jakarta') ||
        lower.contains('singapore')) {
      return 0;
    }
    if (lower.contains('tokyo') ||
        lower.contains('japan') ||
        lower.contains('hong kong') ||
        lower.contains('taiwan') ||
        lower.contains('korea')) {
      return 1;
    }
    if (lower.contains('frankfurt') || lower.contains('amsterdam')) {
      return 2;
    }
    return 3;
  }

  Future<_ScoredServer?> _selectFastestServer(
    List<LibreSpeedServer> servers,
  ) async {
    final results = await Future.wait(
      servers.take(6).map((s) => _measureWarmPing(s)),
    );

    final valid = results.whereType<_ScoredServer>().toList()
      ..sort((a, b) => a.pingMs.compareTo(b.pingMs));
    return valid.firstOrNull;
  }

  /// True Warm Ping:
  /// 1x warm-up GET untuk menyelesaikan DNS + TCP + TLS handshake (tidak dihitung),
  /// lalu 3x ping berturut-turut di koneksi keep-alive yang sudah terbuka.
  Future<_ScoredServer?> _measureWarmPing(LibreSpeedServer server) async {
    try {
      final warmupRes = await _httpClient
          .get(server.pingUri, headers: _browserHeaders)
          .timeout(const Duration(seconds: 3));
      if (warmupRes.statusCode < 200 || warmupRes.statusCode >= 400) {
        return null;
      }

      var resolvedServer = server;
      if (server.serverUrl.contains('cloudflare.com')) {
        final popName = formatCloudflareName(warmupRes.headers['cf-ray']);
        resolvedServer = server.copyWith(name: popName);
      }

      final samples = <int>[];
      for (int i = 0; i < 3; i++) {
        final sw = Stopwatch()..start();
        final res = await _httpClient
            .get(server.pingUri, headers: _browserHeaders)
            .timeout(const Duration(seconds: 2));
        sw.stop();
        if (res.statusCode >= 200 && res.statusCode < 400) {
          samples.add(sw.elapsedMilliseconds);
        }
      }
      if (samples.isEmpty) return null;
      return _ScoredServer(resolvedServer, pickWarmPingMs(samples));
    } catch (_) {
      return null;
    }
  }

  String _sourceLabel(LibreSpeedServer server) =>
      server.serverUrl.contains('cloudflare.com')
          ? 'Cloudflare Edge'
          : 'LibreSpeed';

  Stream<SpeedtestProgress> _runLibreSpeedDownload(
    LibreSpeedServer server,
    int pingMs,
  ) async* {
    final wallSw = Stopwatch()..start();
    final transferSw = Stopwatch(); // Mulai tepat saat chunk byte pertama masuk
    int totalBytes = 0;
    const maxDurationMs = 5000;
    const maxBytes = 24 * 1024 * 1024;
    var done = false;
    final srcLabel = _sourceLabel(server);

    final controller = StreamController<SpeedtestProgress>();

    Future<void> worker() async {
      try {
        while (!done &&
            wallSw.elapsedMilliseconds < maxDurationMs &&
            totalBytes < maxBytes) {
          final req = http.Request('GET', server.downloadUri)
            ..headers.addAll(_browserHeaders);
          final streamed = await _httpClient
              .send(req)
              .timeout(const Duration(seconds: 5));
          if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
            await streamed.stream.drain<void>();
            break;
          }
          await for (final chunk in streamed.stream.timeout(
            const Duration(seconds: 4),
          )) {
            if (!transferSw.isRunning) transferSw.start();
            totalBytes += chunk.length;
            if (done ||
                wallSw.elapsedMilliseconds >= maxDurationMs ||
                totalBytes >= maxBytes) {
              break;
            }
          }
        }
      } catch (_) {}
    }

    // 3 stream paralel untuk menjenuhkan throughput Wi-Fi secara akurat
    final workersFuture =
        Future.wait([worker(), worker(), worker()]).whenComplete(() {
      done = true;
      if (!controller.isClosed) controller.close();
    });

    final ticker = Timer.periodic(const Duration(milliseconds: 220), (_) {
      if (controller.isClosed || !transferSw.isRunning) return;
      final sec = transferSw.elapsedMilliseconds / 1000.0;
      if (sec > 0.1 && totalBytes > 0) {
        final mbps = (totalBytes * 8) / (sec * 1000000.0);
        final ratio =
            (wallSw.elapsedMilliseconds / maxDurationMs).clamp(0.0, 1.0);
        controller.add(
          SpeedtestProgress(
            phase: SpeedtestPhase.download,
            pingMs: pingMs,
            downloadMbps: mbps,
            progress: 0.2 + (ratio * 0.45),
            serverName: server.name,
            source: srcLabel,
          ),
        );
      }
    });

    await for (final event in controller.stream) {
      yield event;
    }

    ticker.cancel();
    await workersFuture;
    wallSw.stop();
    if (transferSw.isRunning) transferSw.stop();

    final finalSec = transferSw.elapsedMilliseconds / 1000.0;
    if (finalSec > 0 && totalBytes > 0) {
      final finalMbps = (totalBytes * 8) / (finalSec * 1000000.0);
      yield SpeedtestProgress(
        phase: SpeedtestPhase.download,
        pingMs: pingMs,
        downloadMbps: finalMbps,
        progress: 0.65,
        serverName: server.name,
        source: srcLabel,
      );
    }
  }

  Stream<SpeedtestProgress> _runLibreSpeedUpload(
    LibreSpeedServer server,
    int pingMs,
    double downloadMbps,
  ) async* {
    // Ukuran chunk adaptif agar koneksi upload lambat (<15 Mbps DL) tetap terekam
    final chunkBytes =
        (downloadMbps > 0 && downloadMbps < 15) ? 128 * 1024 : 512 * 1024;
    final payload = Uint8List(chunkBytes);
    for (int i = 0; i < payload.length; i += 64) {
      payload[i] = i & 0xff;
    }

    final sw = Stopwatch()..start();
    int totalSentBytes = 0;
    const maxDurationMs = 5000;
    var done = false;
    final srcLabel = _sourceLabel(server);

    final controller = StreamController<SpeedtestProgress>();

    Future<void> worker() async {
      try {
        while (!done && sw.elapsedMilliseconds < maxDurationMs) {
          final res = await _httpClient
              .post(
                server.uploadUri,
                headers: {
                  ..._browserHeaders,
                  'Content-Type': 'application/octet-stream',
                },
                body: payload,
              )
              .timeout(const Duration(seconds: 6));

          if (res.statusCode >= 200 && res.statusCode < 400) {
            totalSentBytes += payload.length;
          } else {
            break;
          }
        }
      } catch (_) {}
    }

    final workersFuture =
        Future.wait([worker(), worker(), worker()]).whenComplete(() {
      done = true;
      if (!controller.isClosed) controller.close();
    });

    final ticker = Timer.periodic(const Duration(milliseconds: 220), (_) {
      if (controller.isClosed) return;
      final sec = sw.elapsedMilliseconds / 1000.0;
      if (sec > 0.1 && totalSentBytes > 0) {
        final ulMbps = (totalSentBytes * 8) / (sec * 1000000.0);
        final ratio = (sw.elapsedMilliseconds / maxDurationMs).clamp(0.0, 1.0);
        controller.add(
          SpeedtestProgress(
            phase: SpeedtestPhase.upload,
            pingMs: pingMs,
            downloadMbps: downloadMbps,
            uploadMbps: ulMbps,
            progress: 0.65 + (ratio * 0.30),
            serverName: server.name,
            source: srcLabel,
          ),
        );
      }
    });

    await for (final event in controller.stream) {
      yield event;
    }

    ticker.cancel();
    await workersFuture;
    sw.stop();

    final finalSec = sw.elapsedMilliseconds / 1000.0;
    if (finalSec > 0 && totalSentBytes > 0) {
      final finalUlMbps = (totalSentBytes * 8) / (finalSec * 1000000.0);
      yield SpeedtestProgress(
        phase: SpeedtestPhase.upload,
        pingMs: pingMs,
        downloadMbps: downloadMbps,
        uploadMbps: finalUlMbps,
        progress: 0.95,
        serverName: server.name,
        source: srcLabel,
      );
    }
  }

  Future<SpeedtestResult> _runCdnFallbackSpeedtest() async {
    int pingMs = 0;
    try {
      final sw = Stopwatch()..start();
      await _httpClient
          .get(
            Uri.parse('https://connectivitycheck.gstatic.com/generate_204'),
            headers: _browserHeaders,
          )
          .timeout(const Duration(seconds: 3));
      sw.stop();
      pingMs = sw.elapsedMilliseconds;
    } catch (_) {}

    for (final url in _cdnFallbacks) {
      try {
        final req = http.Request('GET', Uri.parse(url))
          ..headers.addAll(_browserHeaders);
        final streamed = await _httpClient
            .send(req)
            .timeout(const Duration(seconds: 5));
        if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
          await streamed.stream.drain<void>();
          continue;
        }

        final dlSw = Stopwatch()..start();
        int totalBytes = 0;
        const maxBytes = 4 * 1024 * 1024;
        const maxMs = 4000;

        await for (final chunk
            in streamed.stream.timeout(const Duration(seconds: 4))) {
          totalBytes += chunk.length;
          if (totalBytes >= maxBytes || dlSw.elapsedMilliseconds >= maxMs) {
            break;
          }
        }
        dlSw.stop();

        if (totalBytes >= 32 * 1024 && dlSw.elapsedMilliseconds > 0) {
          final sec = dlSw.elapsedMilliseconds / 1000.0;
          final mbps = (totalBytes * 8) / (sec * 1000000.0);
          return SpeedtestResult(
            pingMs: pingMs,
            downloadMbps: mbps,
            quality: evaluateQuality(mbps),
            source: 'CDN Fallback',
            serverName: Uri.parse(url).host,
          );
        }
      } catch (_) {}
    }

    throw Exception(
      'Server LibreSpeed & CDN tidak terjangkau. Periksa koneksi internet Anda.',
    );
  }

  static String evaluateQuality(double mbps) {
    if (mbps >= 40.0) return 'Sangat Cepat';
    if (mbps >= 15.0) return 'Lancar';
    if (mbps >= 5.0) return 'Cukup';
    return 'Lambat';
  }

  void dispose() {
    _httpClient.close();
  }
}

class _ScoredServer {
  final LibreSpeedServer server;
  final int pingMs;
  const _ScoredServer(this.server, this.pingMs);
}
