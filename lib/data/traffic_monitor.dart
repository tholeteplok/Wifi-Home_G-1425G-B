import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Penyimpanan riwayat trafik WAN nyata.
///
/// Router Nokia G-1425G-B hanya menyediakan counter kumulatif sejak boot.
/// Monitor ini mengubahnya menjadi:
/// - laju live (Mbps) dari selisih counter antar-sampel,
/// - bucket per jam (retensi 30 hari) untuk total hari ini / 7 hari / 30 hari
///   dan grafik 24 jam,
/// tanpa data buatan. Bila PC pendamping online, data 24×7 miliknya dipakai.

const String _prefsKey = 'traffic_monitor_v1';
const Duration _retention = Duration(days: 30);
const Duration _maxLiveGap = Duration(seconds: 120);
const Duration _maxDistributeSpan = Duration(hours: 72);
const Duration _persistThrottle = Duration(seconds: 30);
const int _hourMs = 3600 * 1000;

final trafficMonitorProvider =
    StateNotifierProvider<TrafficMonitorNotifier, TrafficState>((ref) {
  return TrafficMonitorNotifier();
});

class TrafficTotals {
  final int inBytes;
  final int outBytes;
  const TrafficTotals(this.inBytes, this.outBytes);
  static const zero = TrafficTotals(0, 0);
  int get total => inBytes + outBytes;
}

class TrafficBucket {
  final DateTime hourStart;
  final int inBytes;
  final int outBytes;
  const TrafficBucket(this.hourStart, this.inBytes, this.outBytes);
  int get total => inBytes + outBytes;
}

class TrafficState {
  final double liveDownMbps;
  final double liveUpMbps;
  final double peakDownMbps;
  final double peakUpMbps;
  final DateTime? lastSampleAt;

  /// hourStartEpochMs -> [inBytes, outBytes]
  final Map<int, List<int>> hourly;

  /// Data otoritatif dari PC pendamping (`/api/stats`), null bila tak tersedia.
  final Map<String, dynamic>? companion;

  const TrafficState({
    this.liveDownMbps = 0,
    this.liveUpMbps = 0,
    this.peakDownMbps = 0,
    this.peakUpMbps = 0,
    this.lastSampleAt,
    this.hourly = const {},
    this.companion,
  });

  bool get hasCompanion => companion != null && companion!['available'] == true;

  bool get hasData => hasCompanion || hourly.isNotEmpty;

  TrafficState copyWith({
    double? liveDownMbps,
    double? liveUpMbps,
    double? peakDownMbps,
    double? peakUpMbps,
    DateTime? lastSampleAt,
    Map<int, List<int>>? hourly,
    Map<String, dynamic>? companion,
    bool clearCompanion = false,
  }) {
    return TrafficState(
      liveDownMbps: liveDownMbps ?? this.liveDownMbps,
      liveUpMbps: liveUpMbps ?? this.liveUpMbps,
      peakDownMbps: peakDownMbps ?? this.peakDownMbps,
      peakUpMbps: peakUpMbps ?? this.peakUpMbps,
      lastSampleAt: lastSampleAt ?? this.lastSampleAt,
      hourly: hourly ?? this.hourly,
      companion: clearCompanion ? null : (companion ?? this.companion),
    );
  }

  static int _asInt(dynamic v) =>
      v is num ? v.toInt() : int.tryParse('$v') ?? 0;

  TrafficTotals _companionTotals(String key) {
    final m = companion?[key];
    if (m is Map) return TrafficTotals(_asInt(m['in']), _asInt(m['out']));
    return TrafficTotals.zero;
  }

  /// Total sejak jam [fromHourMs] (inklusif) dari bucket lokal.
  TrafficTotals _localSince(int fromMs) {
    var i = 0;
    var o = 0;
    hourly.forEach((h, v) {
      if (h >= fromMs) {
        i += v[0];
        o += v[1];
      }
    });
    return TrafficTotals(i, o);
  }

  TrafficTotals today({DateTime? now}) {
    if (hasCompanion) return _companionTotals('today');
    final n = now ?? DateTime.now();
    final midnight = DateTime(n.year, n.month, n.day).millisecondsSinceEpoch;
    return _localSince(midnight);
  }

  TrafficTotals lastDays(int days, {DateTime? now}) {
    if (hasCompanion) {
      if (days <= 7) return _companionTotals('last7d');
      return _companionTotals('last30d');
    }
    final n = now ?? DateTime.now();
    return _localSince(n.subtract(Duration(days: days)).millisecondsSinceEpoch);
  }

  /// 24 bucket jam terakhir (paling lama → terbaru), selalu panjang 24.
  List<TrafficBucket> last24Hours({DateTime? now}) {
    final n = now ?? DateTime.now();
    final currentHour =
        DateTime(n.year, n.month, n.day, n.hour).millisecondsSinceEpoch;

    final source = <int, List<int>>{};
    if (hasCompanion && companion!['chart24h'] is List) {
      for (final e in companion!['chart24h'] as List) {
        if (e is Map) {
          final t = _asInt(e['t']);
          final h = (t ~/ _hourMs) * _hourMs;
          source[h] = [_asInt(e['in']), _asInt(e['out'])];
        }
      }
    } else {
      source.addAll(hourly);
    }

    return List.generate(24, (idx) {
      final h = currentHour - (23 - idx) * _hourMs;
      final v = source[h] ?? const [0, 0];
      return TrafficBucket(DateTime.fromMillisecondsSinceEpoch(h), v[0], v[1]);
    });
  }
}

/// Bagi [dIn]/[dOut] secara proporsional ke bucket jam yang dilewati
/// selang [from]..[to]. Total byte dijaga persis (sisa pembulatan ke bucket terakhir).
void distributeTrafficDelta(
  Map<int, List<int>> buckets,
  DateTime from,
  DateTime to,
  int dIn,
  int dOut,
) {
  var start = from.millisecondsSinceEpoch;
  final end = to.millisecondsSinceEpoch;
  if (end <= start) return;
  final minStart = end - _maxDistributeSpan.inMilliseconds;
  if (start < minStart) start = minStart;
  final span = end - start;

  var hour = (start ~/ _hourMs) * _hourMs;
  var remIn = dIn;
  var remOut = dOut;
  final slices = <MapEntry<int, int>>[]; // hour -> overlapMs
  while (hour < end) {
    final overlap = (hour + _hourMs < end ? hour + _hourMs : end) -
        (hour > start ? hour : start);
    if (overlap > 0) slices.add(MapEntry(hour, overlap));
    hour += _hourMs;
  }

  for (var k = 0; k < slices.length; k++) {
    final isLast = k == slices.length - 1;
    final a = isLast ? remIn : (dIn * slices[k].value / span).round();
    final b = isLast ? remOut : (dOut * slices[k].value / span).round();
    final bucket = buckets.putIfAbsent(slices[k].key, () => [0, 0]);
    bucket[0] += a;
    bucket[1] += b;
    remIn -= a;
    remOut -= b;
  }
}

class TrafficMonitorNotifier extends StateNotifier<TrafficState> {
  final Future<SharedPreferences> Function() _prefsLoader;
  final DateTime Function() _clock;

  bool _loaded = false;
  int? _lastIn;
  int? _lastOut;
  DateTime? _lastAt;
  DateTime? _lastPersistAt;

  TrafficMonitorNotifier({
    Future<SharedPreferences> Function()? prefsLoader,
    DateTime Function()? clock,
  })  : _prefsLoader = prefsLoader ?? SharedPreferences.getInstance,
        _clock = clock ?? DateTime.now,
        super(const TrafficState());

  Future<void> _ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await _prefsLoader();
      final raw = prefs.getString(_prefsKey);
      if (raw == null) return;
      final data = json.decode(raw) as Map<String, dynamic>;
      final last = data['last'];
      if (last is Map) {
        _lastIn = (last['in'] as num?)?.toInt();
        _lastOut = (last['out'] as num?)?.toInt();
        final t = (last['t'] as num?)?.toInt();
        if (t != null) _lastAt = DateTime.fromMillisecondsSinceEpoch(t);
      }
      final h = <int, List<int>>{};
      final rawH = data['h'];
      if (rawH is Map) {
        rawH.forEach((k, v) {
          final key = int.tryParse('$k');
          if (key != null && v is List && v.length >= 2) {
            h[key] = [(v[0] as num).toInt(), (v[1] as num).toInt()];
          }
        });
      }
      state = state.copyWith(hourly: h);
    } catch (_) {
      // Riwayat rusak → mulai bersih, jangan menjatuhkan aplikasi.
    }
  }

  /// Catat counter kumulatif WAN terbaru (byte masuk/keluar sejak boot router).
  Future<void> recordSample({
    required int inBytes,
    required int outBytes,
  }) async {
    await _ensureLoaded();
    final now = _clock();
    final buckets = <int, List<int>>{
      for (final e in state.hourly.entries) e.key: [...e.value],
    };

    var liveDown = 0.0;
    var liveUp = 0.0;

    final lastAt = _lastAt;
    final lastIn = _lastIn;
    final lastOut = _lastOut;
    final isDelta = lastAt != null &&
        lastIn != null &&
        lastOut != null &&
        inBytes >= lastIn &&
        outBytes >= lastOut;

    if (isDelta) {
      final dt = now.difference(lastAt);
      if (dt.inMilliseconds < 1000) return; // terlalu rapat, abaikan
      final dIn = inBytes - lastIn;
      final dOut = outBytes - lastOut;
      distributeTrafficDelta(buckets, lastAt, now, dIn, dOut);
      if (dt <= _maxLiveGap) {
        final sec = dt.inMilliseconds / 1000.0;
        liveDown = dIn * 8 / sec / 1e6;
        liveUp = dOut * 8 / sec / 1e6;
      }
    }
    // else: sampel pertama atau counter reset (router reboot) → baseline baru.

    _lastIn = inBytes;
    _lastOut = outBytes;
    _lastAt = now;

    final cutoff = now.subtract(_retention).millisecondsSinceEpoch;
    buckets.removeWhere((h, _) => h < cutoff);

    state = state.copyWith(
      liveDownMbps: liveDown,
      liveUpMbps: liveUp,
      peakDownMbps: liveDown > state.peakDownMbps ? liveDown : null,
      peakUpMbps: liveUp > state.peakUpMbps ? liveUp : null,
      lastSampleAt: now,
      hourly: buckets,
    );

    await _persist(now);
  }

  /// Terapkan data dari PC pendamping; null → kembali ke riwayat lokal.
  void applyCompanionStats(Map<String, dynamic>? data) {
    if (data == null || data['available'] != true) {
      if (state.companion != null) {
        state = state.copyWith(clearCompanion: true);
      }
      return;
    }
    state = state.copyWith(companion: data);
  }

  Future<void> _persist(DateTime now) async {
    final lp = _lastPersistAt;
    if (lp != null && now.difference(lp) < _persistThrottle) return;
    _lastPersistAt = now;
    try {
      final prefs = await _prefsLoader();
      await prefs.setString(
        _prefsKey,
        json.encode({
          'last': {
            't': _lastAt?.millisecondsSinceEpoch,
            'in': _lastIn,
            'out': _lastOut,
          },
          'h': {
            for (final e in state.hourly.entries) '${e.key}': e.value,
          },
        }),
      );
    } catch (_) {}
  }
}

/// Format laju ke teks ringkas (mis. "12.4 Mbps", "850 Kbps").
String formatMbps(double mbps) {
  if (mbps >= 1) return '${mbps.toStringAsFixed(mbps >= 10 ? 1 : 2)} Mbps';
  final kbps = mbps * 1000;
  return '${kbps.toStringAsFixed(kbps >= 10 ? 0 : 1)} Kbps';
}
