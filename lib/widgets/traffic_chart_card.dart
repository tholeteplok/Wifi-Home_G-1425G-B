import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../data/traffic_monitor.dart';
import '../models/router_status.dart';
import 'app_icon.dart';
import 'hero_banner_card.dart';

enum TrafficRange { today, week, month }

extension TrafficRangeX on TrafficRange {
  String get label => switch (this) {
        TrafficRange.today => 'Hari ini',
        TrafficRange.week => '7 hari',
        TrafficRange.month => '30 hari',
      };
}

/// Total trafik (masuk+keluar) untuk rentang terpilih dari data nyata.
TrafficTotals trafficTotalsFor(TrafficState s, TrafficRange range) =>
    switch (range) {
      TrafficRange.today => s.today(),
      TrafficRange.week => s.lastDays(7),
      TrafficRange.month => s.lastDays(30),
    };

/// Batang grafik 24 jam nyata (tanpa nilai buatan). Nilai relatif ke jam tersibuk.
/// Jam tersibuk disorot; label hanya tiap [labelEvery] jam agar tidak padat.
List<MiniBarDatum> trafficHourlyBars(
  TrafficState s, {
  int labelEvery = 6,
}) {
  final hours = s.last24Hours();
  var maxVal = 0;
  var maxIdx = -1;
  for (var i = 0; i < hours.length; i++) {
    if (hours[i].total > maxVal) {
      maxVal = hours[i].total;
      maxIdx = i;
    }
  }
  return List.generate(hours.length, (i) {
    final h = hours[i];
    final label = (i % labelEvery == 0 || i == hours.length - 1)
        ? h.hourStart.hour.toString().padLeft(2, '0')
        : '';
    return MiniBarDatum(
      label: label,
      value: maxVal > 0 ? h.total / maxVal : 0,
      isHighlighted: i == maxIdx,
    );
  });
}

/// Baris laju live ↓/↑ terpusat (Beranda & Hub).
class LiveRateRow extends StatelessWidget {
  final TrafficState traffic;
  final bool darkSurface;

  const LiveRateRow({super.key, required this.traffic, this.darkSurface = true});

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    final fg = darkSurface ? Colors.white : c.textPrimary;
    final muted = darkSurface ? Colors.white.withValues(alpha: 0.65) : c.textSecondary;

    Widget item(String icon, Color color, String label, double mbps) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(icon, size: 15, color: color),
          const SizedBox(width: 5),
          Text(
            formatMbps(mbps),
            style: TextStyle(
              color: fg,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 4),
          Text(label, style: TextStyle(color: muted, fontSize: 11)),
        ],
      );
    }

    return Wrap(
      spacing: 16,
      runSpacing: 4,
      children: [
        item(AppIcons.arrowDown, c.accent, 'unduh', traffic.liveDownMbps),
        item(AppIcons.arrowUp, c.primaryLight, 'unggah', traffic.liveUpMbps),
      ],
    );
  }
}

/// Kartu trafik WAN nyata (Hub › Penggunaan): total per rentang, laju live,
/// dan grafik 24 jam. Bila belum ada data, menampilkan keadaan kosong yang jujur.
class TrafficUsageCard extends StatelessWidget {
  final TrafficState traffic;
  final TrafficRange range;
  final ValueChanged<TrafficRange> onRangeChanged;
  final bool wanConnected;

  const TrafficUsageCard({
    super.key,
    required this.traffic,
    required this.range,
    required this.onRangeChanged,
    required this.wanConnected,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    final totals = trafficTotalsFor(traffic, range);
    final bars = trafficHourlyBars(traffic);

    return HeroBannerCard(
      variant: HeroBannerVariant.darkNavy,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                traffic.hasCompanion
                    ? 'TRAFIK WAN • PC RUMAH 24×7'
                    : 'TRAFIK WAN • DARI APLIKASI',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.65),
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                ),
              ),
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: wanConnected ? c.success : c.danger,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: TrafficRange.values.map((r) {
              final selected = r == range;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => onRangeChanged(r),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(
                      color: selected
                          ? Colors.white.withValues(alpha: 0.2)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: selected ? 0.4 : 0.15),
                      ),
                    ),
                    child: Text(
                      r.label,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: selected ? 1 : 0.7),
                        fontSize: 12,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
          Text(
            traffic.hasData ? RouterStatus.formatBytes(totals.total) : '--',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 28,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.6,
            ),
          ),
          if (traffic.hasData)
            Text(
              '↓ ${RouterStatus.formatBytes(totals.inBytes)}  •  ↑ ${RouterStatus.formatBytes(totals.outBytes)}',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.7),
                fontSize: 12,
              ),
            ),
          const SizedBox(height: 10),
          LiveRateRow(traffic: traffic),
          const SizedBox(height: 16),
          if (traffic.hasData)
            MiniBarChartWidget(
              bars: bars,
              height: 112,
              highlightColor: c.accent,
              defaultBarColor: Colors.white.withValues(alpha: 0.18),
              minFraction: 0.02,
              barSpacing: 1.5,
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Text(
                'Mengumpulkan data trafik… Grafik terisi seiring aplikasi dibuka '
                '(atau otomatis penuh bila PC rumah online).',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.7),
                  fontSize: 12.5,
                ),
              ),
            ),
          if (traffic.hasData)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Grafik 24 jam terakhir (per jam)',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.5),
                  fontSize: 10.5,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
