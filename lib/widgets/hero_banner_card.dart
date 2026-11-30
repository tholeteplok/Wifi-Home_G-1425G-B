import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';

enum HeroBannerVariant {
  cobaltBlue,
  darkNavy,
}

/// Kartu Hero Terpusat gaya Fiberly.
/// Varian `cobaltBlue` dipakai untuk header Beranda & kartu Wi-Fi utama.
/// Varian `darkNavy` dipakai untuk banner Family Controls, Usage Chart, dan Speedtest Gauge.
class HeroBannerCard extends StatelessWidget {
  final HeroBannerVariant variant;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final double borderRadius;

  const HeroBannerCard({
    super.key,
    required this.variant,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.margin = const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    this.borderRadius = 22,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    final gradient = variant == HeroBannerVariant.cobaltBlue
        ? AppTheme.heroBlueGradient
        : AppTheme.heroDarkGradient;

    return Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        gradient: gradient,
        borderRadius: BorderRadius.circular(borderRadius),
        border: variant == HeroBannerVariant.darkNavy
            ? Border.all(color: c.heroDarkSurface, width: 1)
            : null,
        boxShadow: [
          BoxShadow(
            color: (variant == HeroBannerVariant.cobaltBlue
                    ? c.primary
                    : c.heroDarkBg)
                .withValues(alpha: context.isDarkMode ? 0.35 : 0.22),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: child,
    );
  }
}

/// Item data satu batang untuk `MiniBarChartWidget`.
class MiniBarDatum {
  final String label;
  final double value; // 0.0 .. 1.0 relatif terhadap nilai tertinggi
  final bool isHighlighted;

  const MiniBarDatum({
    required this.label,
    required this.value,
    this.isHighlighted = false,
  });
}

/// Grafik batang mini terpusat bergaya Fiberly untuk kartu Hero Home & Usage.
class MiniBarChartWidget extends StatelessWidget {
  final List<MiniBarDatum> bars;
  final double height;
  final bool showLabels;
  final Color? highlightColor;
  final Color? defaultBarColor;

  /// Tinggi minimum batang (0..1). 0.12 untuk grafik ringkas; set kecil (mis. 0.02)
  /// bila nilai nol harus terlihat benar-benar kosong.
  final double minFraction;

  /// Jarak horizontal di kiri-kanan tiap batang (untuk grafik padat, mis. 24 jam).
  final double barSpacing;

  const MiniBarChartWidget({
    super.key,
    required this.bars,
    this.height = 76,
    this.showLabels = true,
    this.highlightColor,
    this.defaultBarColor,
    this.minFraction = 0.12,
    this.barSpacing = 4,
  });

  @override
  Widget build(BuildContext context) {
    if (bars.isEmpty) return SizedBox(height: height);

    final activeColor = highlightColor ?? context.appColors.primaryLight;
    final inactiveColor =
        defaultBarColor ?? Colors.white.withValues(alpha: 0.22);

    final effectiveShowLabels = showLabels && height >= 24;
    final barMaxHeight =
        math.max(0.0, effectiveShowLabels ? height - 22 : height);

    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: bars.map((bar) {
          final safeVal = bar.value.isFinite ? bar.value : 0.0;
          final clamped = safeVal.clamp(minFraction, 1.0);
          return Expanded(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: barSpacing),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 350),
                    curve: Curves.easeOutCubic,
                    height: barMaxHeight * clamped,
                    decoration: BoxDecoration(
                      color: bar.isHighlighted ? activeColor : inactiveColor,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  if (effectiveShowLabels) ...[
                    const SizedBox(height: 6),
                    SizedBox(
                      height: 16,
                      child: Text(
                        bar.label,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.visible,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: bar.isHighlighted
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: bar.isHighlighted
                              ? Colors.white
                              : Colors.white.withValues(alpha: 0.65),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}
