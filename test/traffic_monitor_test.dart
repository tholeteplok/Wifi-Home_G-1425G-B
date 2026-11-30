import 'package:flutter_test/flutter_test.dart';
import 'package:hifi_app/data/traffic_monitor.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const mb = 1000 * 1000;

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('distributeTrafficDelta', () {
    test('membagi proporsional lintas jam dan menjaga total persis', () {
      final b = <int, List<int>>{};
      // 22:30 → 00:30 (2 jam, melewati 2 batas jam + tengah malam)
      final from = DateTime(2026, 11, 20, 22, 30);
      final to = DateTime(2026, 11, 21, 0, 30);
      distributeTrafficDelta(b, from, to, 1000, 400);

      final sumIn = b.values.fold<int>(0, (s, v) => s + v[0]);
      final sumOut = b.values.fold<int>(0, (s, v) => s + v[1]);
      expect(sumIn, 1000);
      expect(sumOut, 400);
      expect(b.length, 3); // 22:xx, 23:xx, 00:xx
      // 22:30-23:00 = 30 mnt dari 120 mnt = 25%
      final h22 = DateTime(2026, 11, 20, 22).millisecondsSinceEpoch;
      expect(b[h22]![0], 250);
    });
  });

  group('TrafficMonitorNotifier', () {
    test('sampel pertama hanya baseline; sampel kedua menghasilkan laju live', () async {
      var now = DateTime(2026, 11, 20, 10, 0, 0);
      final m = TrafficMonitorNotifier(clock: () => now);

      await m.recordSample(inBytes: 100 * mb, outBytes: 10 * mb);
      expect(m.state.liveDownMbps, 0);
      expect(m.state.today(now: now).total, 0);

      now = now.add(const Duration(seconds: 10));
      // +12.5 MB dalam 10 dtk = 10 Mbps turun; +2.5 MB = 2 Mbps naik
      await m.recordSample(
        inBytes: 100 * mb + 12500000,
        outBytes: 10 * mb + 2500000,
      );
      expect(m.state.liveDownMbps, closeTo(10.0, 0.01));
      expect(m.state.liveUpMbps, closeTo(2.0, 0.01));
      expect(m.state.peakDownMbps, closeTo(10.0, 0.01));
      final today = m.state.today(now: now);
      expect(today.inBytes, 12500000);
      expect(today.outBytes, 2500000);
    });

    test('counter reset (router reboot) tidak menghasilkan delta negatif/palsu', () async {
      var now = DateTime(2026, 11, 20, 10, 0, 0);
      final m = TrafficMonitorNotifier(clock: () => now);
      await m.recordSample(inBytes: 500 * mb, outBytes: 50 * mb);
      now = now.add(const Duration(seconds: 15));
      await m.recordSample(inBytes: 1 * mb, outBytes: 1 * mb); // reset
      expect(m.state.liveDownMbps, 0);
      expect(m.state.today(now: now).total, 0);

      now = now.add(const Duration(seconds: 10));
      await m.recordSample(inBytes: 1 * mb + 1250000, outBytes: 1 * mb);
      expect(m.state.liveDownMbps, closeTo(1.0, 0.01));
      expect(m.state.today(now: now).inBytes, 1250000);
    });

    test('jeda panjang tidak dianggap laju live tapi totalnya tetap dihitung', () async {
      var now = DateTime(2026, 11, 20, 10, 0, 0);
      final m = TrafficMonitorNotifier(clock: () => now);
      await m.recordSample(inBytes: 0, outBytes: 0);
      now = now.add(const Duration(minutes: 10));
      await m.recordSample(inBytes: 60 * mb, outBytes: 0);
      expect(m.state.liveDownMbps, 0);
      expect(m.state.today(now: now).inBytes, 60 * mb);
    });

    test('riwayat dan baseline bertahan setelah aplikasi dimulai ulang', () async {
      var now = DateTime(2026, 11, 20, 10, 0, 0);
      final a = TrafficMonitorNotifier(clock: () => now);
      await a.recordSample(inBytes: 10 * mb, outBytes: 0);
      now = now.add(const Duration(seconds: 40));
      await a.recordSample(inBytes: 20 * mb, outBytes: 0);

      // "restart": instance baru membaca SharedPreferences yang sama
      now = now.add(const Duration(seconds: 20));
      final b = TrafficMonitorNotifier(clock: () => now);
      await b.recordSample(inBytes: 25 * mb, outBytes: 0);
      // total = (20-10) sebelum + (25-20) sesudah = 15 MB
      expect(b.state.today(now: now).inBytes, 15 * mb);
    });

    test('last24Hours selalu 24 bucket dengan jam terbaru di akhir', () async {
      var now = DateTime(2026, 11, 20, 10, 15, 0);
      final m = TrafficMonitorNotifier(clock: () => now);
      await m.recordSample(inBytes: 0, outBytes: 0);
      now = now.add(const Duration(seconds: 30));
      await m.recordSample(inBytes: 3 * mb, outBytes: 1 * mb);

      final hours = m.state.last24Hours(now: now);
      expect(hours.length, 24);
      expect(hours.last.hourStart.hour, 10);
      expect(hours.last.total, 4 * mb);
      expect(hours.first.total, 0);
    });

    test('data PC pendamping menjadi sumber otoritatif bila tersedia', () {
      final m = TrafficMonitorNotifier();
      expect(m.state.hasData, false);
      m.applyCompanionStats({
        'available': true,
        'today': {'in': 5000, 'out': 1000},
        'last7d': {'in': 90000, 'out': 9000},
        'last30d': {'in': 900000, 'out': 90000},
        'chart24h': <dynamic>[],
      });
      expect(m.state.hasCompanion, true);
      expect(m.state.today().total, 6000);
      expect(m.state.lastDays(7).total, 99000);
      expect(m.state.lastDays(30).total, 990000);

      m.applyCompanionStats(null);
      expect(m.state.hasCompanion, false);
    });
  });

  test('formatMbps ringkas', () {
    expect(formatMbps(12.34), '12.3 Mbps');
    expect(formatMbps(2.5), '2.50 Mbps');
    expect(formatMbps(0.85), '850 Kbps');
    expect(formatMbps(0), '0.0 Kbps');
  });
}
