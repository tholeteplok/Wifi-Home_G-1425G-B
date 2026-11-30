import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import 'app_icon.dart';

/// Tombol Aksi Cepat baris (gaya kartu daftar Fiberly).
class ActionButton extends StatelessWidget {
  final String iconName;
  final String label;
  final String? subtitle;
  final VoidCallback? onTap;
  final Color? color;
  final bool isLoading;
  final Widget? trailing;

  const ActionButton({
    super.key,
    required this.iconName,
    required this.label,
    this.subtitle,
    this.onTap,
    this.color,
    this.isLoading = false,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    final effectiveColor = color ?? c.primary;

    return Material(
      color: c.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: isLoading ? null : onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: c.border),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: effectiveColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: isLoading
                    ? Center(
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: effectiveColor,
                          ),
                        ),
                      )
                    : Center(
                        child: AppIcon(
                          iconName,
                          color: effectiveColor,
                          size: 22,
                        ),
                      ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: c.textPrimary,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: TextStyle(
                          fontSize: 12,
                          color: c.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              trailing ??
                  AppIcon(
                    AppIcons.chevronRight,
                    color: c.textDisabled,
                    size: 18,
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Kartu tombol cepat berbentuk kotak bergaya Fiberly
/// (dipakai untuk deretan 4 tombol Beranda: Pause, Guest, Controls, Hub dan grid Quick Fixes).
class QuickActionSquareCard extends StatelessWidget {
  final String iconName;
  final String label;
  final Color? color;
  final bool isActive;
  final bool isLoading;
  final VoidCallback? onTap;

  const QuickActionSquareCard({
    super.key,
    required this.iconName,
    required this.label,
    this.color,
    this.isActive = false,
    this.isLoading = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    final activeColor = color ?? c.primary;

    return Material(
      color: isActive ? activeColor.withValues(alpha: 0.12) : c.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: isLoading ? null : onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isActive ? activeColor.withValues(alpha: 0.4) : c.border,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: activeColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(11),
                ),
                alignment: Alignment.center,
                child: isLoading
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: activeColor,
                        ),
                      )
                    : AppIcon(iconName, color: activeColor, size: 20),
              ),
              const SizedBox(height: 8),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: isActive ? activeColor : c.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Kotak metrik statistik kecil (untuk Downloaded GB, Uploaded GB, Ping, Uptime, Suhu CPU).
class MetricStatBox extends StatelessWidget {
  final String iconName;
  final Color iconColor;
  final String value;
  final String label;
  final bool darkSurface;

  const MetricStatBox({
    super.key,
    required this.iconName,
    required this.iconColor,
    required this.value,
    required this.label,
    this.darkSurface = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    final bg = darkSurface ? c.heroDarkSurface : c.surface;
    final border = darkSurface
        ? Colors.white.withValues(alpha: 0.08)
        : c.border;
    final valColor = darkSurface ? Colors.white : c.textPrimary;
    final lblColor =
        darkSurface ? Colors.white.withValues(alpha: 0.65) : c.textSecondary;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(9),
            ),
            alignment: Alignment.center,
            child: AppIcon(iconName, color: iconColor, size: 17),
          ),
          const SizedBox(height: 10),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: valColor,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              color: lblColor,
            ),
          ),
        ],
      ),
    );
  }
}
