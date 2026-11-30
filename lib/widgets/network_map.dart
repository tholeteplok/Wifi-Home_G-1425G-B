import 'package:flutter/material.dart';

import '../core/constants/app_constants.dart';
import '../core/theme/app_theme.dart';
import 'app_icon.dart';

/// Widget Peta Jaringan Terpusat.
/// Menampilkan diagram vertikal interaktif:
///   [ Internet ] -> [ Router Nokia ] -> [ Perangkat Terhubung ]
class NetworkMapWidget extends StatelessWidget {
  final bool isInternetOnline;
  final String? wanIp;
  final String? wanUptime;
  final String routerModel;
  final bool isOpticalHealthy;
  final int deviceCount;
  final int count24Ghz;
  final int count5Ghz;
  final int countWired;

  final VoidCallback? onInternetTap;
  final VoidCallback? onRouterTap;
  final VoidCallback? onDevicesTap;

  const NetworkMapWidget({
    super.key,
    required this.isInternetOnline,
    this.wanIp,
    this.wanUptime,
    this.routerModel = AppConstants.routerModelName,
    this.isOpticalHealthy = true,
    required this.deviceCount,
    this.count24Ghz = 0,
    this.count5Ghz = 0,
    this.countWired = 0,
    this.onInternetTap,
    this.onRouterTap,
    this.onDevicesTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 16),
      decoration: AppTheme.statusCardDecorationOf(context),
      child: Column(
        children: [
          _buildNode(
            context: context,
            iconName: AppIcons.globe,
            iconColor: isInternetOnline ? c.success : c.danger,
            title: isInternetOnline ? 'Internet Terhubung' : 'Internet Terputus',
            subtitle: isInternetOnline
                ? 'IP: ${wanIp ?? '--'} • Aktif: ${wanUptime ?? '--'}'
                : 'Periksa kabel optik GPON router',
            statusBadge: _buildBadge(
              label: isInternetOnline ? 'Online' : 'Offline',
              color: isInternetOnline ? c.success : c.danger,
            ),
            onTap: onInternetTap,
          ),
          _buildConnector(context, isActive: isInternetOnline),
          _buildNode(
            context: context,
            iconName: AppIcons.router,
            iconColor: c.primary,
            title: routerModel,
            subtitle: isOpticalHealthy ? 'Daya Optik Normal' : 'Peringatan Optik',
            statusBadge: _buildBadge(
              label: isOpticalHealthy ? 'Optik Baik' : 'Cek Kabel',
              color: isOpticalHealthy ? c.success : c.warning,
            ),
            onTap: onRouterTap,
          ),
          _buildConnector(context, isActive: deviceCount > 0),
          _buildNode(
            context: context,
            iconName: AppIcons.devices,
            iconColor: c.accent,
            title: '$deviceCount Perangkat',
            subtitle: '2.4G ($count24Ghz) • 5G ($count5Ghz) • Kabel ($countWired)',
            statusBadge: _buildBadge(
              label: '$deviceCount Aktif',
              color: c.primary,
            ),
            onTap: onDevicesTap,
          ),
        ],
      ),
    );
  }

  Widget _buildNode({
    required BuildContext context,
    required String iconName,
    required Color iconColor,
    required String title,
    required String subtitle,
    required Widget statusBadge,
    VoidCallback? onTap,
  }) {
    final c = context.appColors;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: AppIcon(iconName, color: iconColor, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: c.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        color: c.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              statusBadge,
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildConnector(BuildContext context, {required bool isActive}) {
    final c = context.appColors;
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        width: 2,
        height: 18,
        margin: const EdgeInsets.only(left: 30),
        color: isActive ? c.primary.withValues(alpha: 0.45) : c.border,
      ),
    );
  }

  Widget _buildBadge({required String label, required Color color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
