import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../models/device.dart';
import 'app_icon.dart';
import 'status_card.dart';

/// Header seksi terpusat untuk daftar perangkat, profil, dan fitur.
class SectionHeader extends StatelessWidget {
  final String title;
  final String? actionLabel;
  final VoidCallback? onActionTap;
  final EdgeInsetsGeometry padding;

  const SectionHeader({
    super.key,
    required this.title,
    this.actionLabel,
    this.onActionTap,
    this.padding = const EdgeInsets.fromLTRB(18, 16, 18, 8),
  });

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;

    return Padding(
      padding: padding,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: c.textPrimary,
              letterSpacing: -0.2,
            ),
          ),
          if (actionLabel != null && onActionTap != null)
            InkWell(
              onTap: onActionTap,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                child: Text(
                  actionLabel!,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: c.primary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Tile perangkat terpusat bergaya Fiberly (adaptif Siang/Malam & Solar Line-Duotone).
class DeviceTile extends StatelessWidget {
  final Device device;
  final VoidCallback? onTap;
  final VoidCallback? onMoreTap;
  final bool isPaused;
  final String? bedtimeEndTime;
  final String? groupLabel;

  const DeviceTile({
    super.key,
    required this.device,
    this.onTap,
    this.onMoreTap,
    this.isPaused = false,
    this.bedtimeEndTime,
    this.groupLabel,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.border),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                _buildDeviceIcon(c),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              device.displayName,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: c.textPrimary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (device.isNew) ...[
                            const SizedBox(width: 6),
                            _buildMiniTag('BARU', c.accent),
                          ],
                          if (device.hasVpn) ...[
                            const SizedBox(width: 6),
                            _buildMiniTag('VPN', c.warning),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${device.band.label} • ${device.ip ?? device.mac.toUpperCase()}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: c.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    StatusBadge(
                      label: isPaused
                          ? 'Dijeda'
                          : (bedtimeEndTime != null
                              ? 'Dijeda s/d $bedtimeEndTime'
                              : (device.isActive ? 'Online' : 'Offline')),
                      color: isPaused
                          ? c.warning
                          : (bedtimeEndTime != null
                              ? c.purple
                              : (device.isActive ? c.success : c.offline)),
                    ),
                    if ((groupLabel != null && groupLabel!.isNotEmpty) ||
                        device.groupId != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        groupLabel ?? device.groupLabel,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w500,
                          color: c.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
                if (onMoreTap != null) ...[
                  const SizedBox(width: 4),
                  IconButton(
                    icon: AppIcon(
                      AppIcons.more,
                      size: 18,
                      color: c.textSecondary,
                    ),
                    onPressed: onMoreTap,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  static final RegExp _laptopRx = RegExp(
    r'\b(pc|laptop|mac|macbook|imac|desktop)\b',
    caseSensitive: false,
  );
  static final RegExp _consoleRx = RegExp(
    r'\b(ps[345]?|playstation|xbox)\b',
    caseSensitive: false,
  );

  String _resolveDeviceIconName() {
    final lower = device.displayName.toLowerCase();
    if (lower.contains('tv') || lower.contains('android-e')) {
      return AppIcons.tv;
    }
    if (_laptopRx.hasMatch(lower)) {
      return AppIcons.laptop;
    }
    if (lower.contains('pad') || lower.contains('tab')) {
      return AppIcons.tablet;
    }
    if (_consoleRx.hasMatch(lower)) {
      return AppIcons.gamepad;
    }
    if (device.band == DeviceBand.wired) {
      return AppIcons.lanPort;
    }
    return AppIcons.smartphone;
  }

  Widget _buildDeviceIcon(AppColors c) {
    final isOnline = device.isActive && !isPaused;
    final tint = isPaused
        ? c.warning
        : (isOnline ? c.primary : c.offline);

    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      alignment: Alignment.center,
      child: AppIcon(
        _resolveDeviceIconName(),
        color: tint,
        size: 21,
      ),
    );
  }

  Widget _buildMiniTag(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
