import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/theme_provider.dart';
import '../../data/parental_provider.dart';
import '../../data/router_provider.dart';
import '../../data/traffic_monitor.dart';
import '../../models/router_status.dart';
import '../../models/wan_status.dart';
import '../../widgets/action_button.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_top_bar.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/device_tile.dart';
import '../../widgets/status_card.dart';
import '../../widgets/traffic_chart_card.dart';
import '../auth/login_screen.dart';

enum HubStatsViewMode {
  usage,
  hub,
}

/// Screen Tab ke-5: Hub Nokia G-1425G-B, Statistik Penggunaan Data (Usage),
/// Diagnostik Ping/Optik/Port LAN, Pengaturan Tema Siang/Malam, dan Logout.
class HubStatsScreen extends ConsumerStatefulWidget {
  /// True saat tab Hub sedang terlihat → polling trafik dipercepat untuk laju live.
  final bool isActive;

  const HubStatsScreen({super.key, this.isActive = false});

  @override
  ConsumerState<HubStatsScreen> createState() => _HubStatsScreenState();
}

class _HubStatsScreenState extends ConsumerState<HubStatsScreen> {
  static const Duration _livePollInterval = Duration(seconds: 5);

  HubStatsViewMode _viewMode = HubStatsViewMode.usage;
  TrafficRange _range = TrafficRange.today;
  Timer? _liveTimer;

  @override
  void initState() {
    super.initState();
    _syncLivePolling();
  }

  @override
  void didUpdateWidget(covariant HubStatsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive != widget.isActive) _syncLivePolling();
  }

  void _syncLivePolling() {
    _liveTimer?.cancel();
    _liveTimer = null;
    if (!widget.isActive) return;
    ref.read(routerStateProvider.notifier).pollTraffic();
    _liveTimer = Timer.periodic(_livePollInterval, (_) {
      if (_viewMode == HubStatsViewMode.usage) {
        ref.read(routerStateProvider.notifier).pollTraffic();
      }
    });
  }

  @override
  void dispose() {
    _liveTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    final routerState = ref.watch(routerStateProvider);
    final routerNotifier = ref.read(routerStateProvider.notifier);
    final parentalState = ref.watch(parentalStateProvider);
    final themeMode = ref.watch(themeModeProvider);

    return Scaffold(
      backgroundColor: c.background,
      appBar: AppTopBar(
        title: _viewMode == HubStatsViewMode.usage
            ? 'Penggunaan Data'
            : 'Hub ${AppConstants.routerModelName}',
        subtitle: routerState.routerStatus.modelName ?? AppConstants.routerModelName,
        isLoading: routerState.isLoading,
        onRefresh: () => routerNotifier.refresh(),
      ),
      body: RefreshIndicator(
        onRefresh: () => routerNotifier.refresh(),
        color: c.primary,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(top: 6, bottom: 32),
          children: [
            if (routerState.errorMessage != null)
              AppErrorBanner(
                message: routerState.errorMessage!,
                onDismiss: routerNotifier.clearError,
              ),

            // Segmented Switcher: Usage vs Hub Hardware & Settings
            AppSegmentTabs(
              labels: const ['Penggunaan (Usage)', 'Hub & Pengaturan'],
              selectedIndex: _viewMode == HubStatsViewMode.usage ? 0 : 1,
              onSelected: (idx) => setState(
                () => _viewMode = idx == 0
                    ? HubStatsViewMode.usage
                    : HubStatsViewMode.hub,
              ),
            ),
            const SizedBox(height: 12),

            if (_viewMode == HubStatsViewMode.usage)
              _buildUsageView(context, routerState, parentalState)
            else
              _buildHubView(
                context,
                routerState,
                routerNotifier,
                themeMode,
              ),
          ],
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────
  // VIEW 1: USAGE / TRAFFIC ANALYTICS
  // ─────────────────────────────────────────────

  Widget _buildUsageView(
    BuildContext context,
    RouterDashboardState routerState,
    ParentalDashboardState parentalState,
  ) {
    final c = context.appColors;
    final router = routerState.routerStatus;
    final wan = routerState.wanStatus;
    final traffic = ref.watch(trafficMonitorProvider);

    final totalTraffic =
        (router.wifi5TotalBytes + router.wifi24TotalBytes + router.lanTotalBytes)
            .clamp(1, 1 << 62);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Kartu trafik WAN nyata (laju live + total per rentang + grafik 24 jam)
        TrafficUsageCard(
          traffic: traffic,
          range: _range,
          wanConnected: wan.isConnected,
          onRangeChanged: (r) => setState(() => _range = r),
        ),

        // 3 Metric Boxes Row: Downloaded, Uploaded, Uptime
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Row(
            children: [
              Expanded(
                child: MetricStatBox(
                  iconName: AppIcons.arrowDown,
                  iconColor: c.primary,
                  value: router.trafficInFormatted,
                  label: 'Unduh sejak boot',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: MetricStatBox(
                  iconName: AppIcons.arrowUp,
                  iconColor: c.accent,
                  value: router.trafficOutFormatted,
                  label: 'Unggah sejak boot',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: MetricStatBox(
                  iconName: AppIcons.clock,
                  iconColor: c.warning,
                  value: wan.uptimeFormatted,
                  label: 'Uptime',
                ),
              ),
            ],
          ),
        ),

        const SectionHeader(title: 'Distribusi per Antarmuka'),

        _buildInterfaceProgressCard(
          context,
          title: 'Wi-Fi 5 GHz',
          subtitle: 'Kecepatan tinggi & latensi rendah',
          bytes: router.wifi5TotalBytes,
          ratio: router.wifi5TotalBytes / totalTraffic,
          color: c.primary,
          iconName: AppIcons.wifiSignal,
        ),
        _buildInterfaceProgressCard(
          context,
          title: 'Wi-Fi 2.4 GHz',
          subtitle: 'Jangkauan luas & IoT',
          bytes: router.wifi24TotalBytes,
          ratio: router.wifi24TotalBytes / totalTraffic,
          color: c.accent,
          iconName: AppIcons.wifiSignal,
        ),
        _buildInterfaceProgressCard(
          context,
          title: 'Ethernet Kabel (LAN 1–4)',
          subtitle: 'Port LAN fisik modem',
          bytes: router.lanTotalBytes,
          ratio: router.lanTotalBytes / totalTraffic,
          color: c.success,
          iconName: AppIcons.lanPort,
        ),

        if (parentalState.isServiceOnline &&
            parentalState.dnsTopApps.isNotEmpty) ...[
          const SectionHeader(title: 'Aplikasi Terpopuler (AdGuard DNS)'),
          ...parentalState.dnsTopApps.take(5).map((app) {
            final name = app['name']?.toString() ?? 'Aplikasi';
            final count = app['count'] is int
                ? app['count'] as int
                : int.tryParse(app['count'].toString()) ?? 0;
            return StatusCard(
              leading: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: c.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(11),
                ),
                alignment: Alignment.center,
                child: AppIcon(AppIcons.bolt, color: c.primary, size: 19),
              ),
              title: name,
              subtitle: 'Aktivitas DNS AdGuard Home',
              trailing: Text(
                '$count kueri',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: c.textPrimary,
                  fontSize: 13,
                ),
              ),
            );
          }),
        ],
      ],
    );
  }

  Widget _buildInterfaceProgressCard(
    BuildContext context, {
    required String title,
    required String subtitle,
    required int bytes,
    required double ratio,
    required Color color,
    required String iconName,
  }) {
    final c = context.appColors;
    return StatusCard(
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
        ),
        alignment: Alignment.center,
        child: AppIcon(iconName, color: color, size: 20),
      ),
      title: title,
      subtitle: subtitle,
      trailing: Text(
        RouterStatus.formatBytes(bytes),
        style: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w700,
          color: c.textPrimary,
        ),
      ),
      content: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: LinearProgressIndicator(
          value: ratio.clamp(0.03, 1.0),
          minHeight: 5,
          backgroundColor: c.surfaceVariant,
          valueColor: AlwaysStoppedAnimation<Color>(color),
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────
  // VIEW 2: HUB HARDWARE NOKIA & SETTINGS
  // ─────────────────────────────────────────────

  Widget _buildHubView(
    BuildContext context,
    RouterDashboardState routerState,
    RouterStateNotifier routerNotifier,
    ThemeMode themeMode,
  ) {
    final c = context.appColors;
    final router = routerState.routerStatus;
    final wan = routerState.wanStatus;

    final rxStr = wan.gponRxPower != null
        ? '${wan.gponRxPower!.toStringAsFixed(1)} dBm'
        : '--';
    final cpuStr =
        router.cpuTemp != null ? '${router.cpuTemp!.toStringAsFixed(1)}°C' : '--';
    final ramStr =
        router.memUsagePercent != null ? '${router.memUsagePercent}%' : '--';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Hub Visual Card (seperti layar "Hub 3" di gambar referensi)
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          padding: const EdgeInsets.all(20),
          decoration: AppTheme.statusCardDecorationOf(context),
          child: Column(
            children: [
              StatusBadge(
                label:
                    '${wan.isConnected ? "Online" : "Offline"} • ${wan.uptimeFormatted}',
                color: wan.isConnected ? c.success : c.danger,
              ),
              const SizedBox(height: 16),
              Container(
                width: 84,
                height: 84,
                decoration: BoxDecoration(
                  color: c.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: c.primary.withValues(alpha: 0.25)),
                ),
                alignment: Alignment.center,
                child: AppIcon(AppIcons.router, color: c.primary, size: 42),
              ),
              const SizedBox(height: 12),
              Text(
                router.modelName ?? AppConstants.routerModelName,
                style: AppTheme.headingMediumOf(context),
              ),
              const SizedBox(height: 4),
              Text(
                'IP: ${router.ipAddress ?? AppConstants.defaultRouterIp}${router.serialNumber != null ? " • SN: ${router.serialNumber}" : ""}',
                style: AppTheme.bodySmallOf(context),
              ),
              const SizedBox(height: 14),
              // LED Indikator Modem
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _buildLedDot(context, 'PWR', true),
                  _buildLedDot(context, 'PON', wan.isOpticalHealthy),
                  _buildLedDot(context, 'NET', wan.isConnected),
                  _buildLedDot(context, 'WLAN', routerState.wifiConfigs.isNotEmpty),
                ],
              ),
            ],
          ),
        ),

        // 3 Metrik Hardware: Optik Rx, Suhu CPU, RAM
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          child: Row(
            children: [
              Expanded(
                child: MetricStatBox(
                  iconName: AppIcons.bolt,
                  iconColor: wan.isOpticalHealthy ? c.success : c.warning,
                  value: rxStr,
                  label: 'Optik Rx',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: MetricStatBox(
                  iconName: AppIcons.temperature,
                  iconColor: c.warning,
                  value: cpuStr,
                  label: 'Suhu CPU',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: MetricStatBox(
                  iconName: AppIcons.memory,
                  iconColor: c.primary,
                  value: ramStr,
                  label: 'Pakai RAM',
                ),
              ),
            ],
          ),
        ),

        // Perbaikan Cepat (Quick Fixes 2x2)
        const SectionHeader(title: 'Perbaikan Cepat & Diagnostik'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: QuickActionSquareCard(
                      iconName: AppIcons.speed,
                      label: 'Uji Ping & Jalur',
                      color: c.primary,
                      onTap: () => _runPingDiagnosticModal(context, routerNotifier),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: QuickActionSquareCard(
                      iconName: AppIcons.cpu,
                      label: 'Detail Optik GPON',
                      color: wan.isOpticalHealthy ? c.success : c.warning,
                      onTap: () => _showOpticalDetailSheet(context, wan, router),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: QuickActionSquareCard(
                      iconName: AppIcons.lanPort,
                      label: 'Port LAN 1–4',
                      color: c.accent,
                      onTap: () => _showLanPortsSheet(context, router.lanPorts),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: QuickActionSquareCard(
                      iconName: AppIcons.restart,
                      label: 'Mulai Ulang Modem',
                      color: c.danger,
                      onTap: () async {
                        final confirmed = await ConfirmDialog.show(
                          context,
                          title: 'Mulai Ulang Router?',
                          message:
                              'Internet di seluruh rumah akan mati selama ±2 menit saat router melakukan restart.',
                          confirmLabel: 'Mulai Ulang',
                          isDestructive: true,
                          iconName: AppIcons.restart,
                        );
                        if (confirmed) {
                          await routerNotifier.rebootRouter();
                        }
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        // Pengaturan Tema Siang / Malam & Akun
        const SectionHeader(title: 'Tampilan & Akun'),

        StatusCard(
          leading: _iconBadge(
            context.isDarkMode ? AppIcons.moon : AppIcons.sun,
            c.primary,
          ),
          title: 'Tema Aplikasi',
          subtitle: 'Pilih tampilan Siang, Malam, atau ikuti sistem ponsel',
          content: Row(
            children: [
              _buildThemeOptionChip(context, 'Sistem', ThemeMode.system, themeMode),
              const SizedBox(width: 8),
              _buildThemeOptionChip(context, 'Siang', ThemeMode.light, themeMode),
              const SizedBox(width: 8),
              _buildThemeOptionChip(context, 'Malam', ThemeMode.dark, themeMode),
            ],
          ),
        ),

        ExpandableStatusCard(
          leading: _iconBadge(AppIcons.info, c.textSecondary),
          title: 'Spesifikasi Firmware & Hardware',
          subtitle: router.firmwareVersion ?? AppConstants.routerModelName,
          expandedChild: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Divider(height: 16),
              _specRow(context, 'Model', router.modelName ?? 'G-1425G-B'),
              _specRow(context, 'Chipset', router.chipset ?? '--'),
              _specRow(context, 'Hardware Ver', router.hardwareVersion ?? '--'),
              _specRow(context, 'Firmware', router.firmwareVersion ?? '--'),
              _specRow(context, 'Serial Number', router.serialNumber ?? '--'),
            ],
          ),
        ),

        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: ActionButton(
            iconName: AppIcons.logout,
            label: 'Keluar dari Router',
            subtitle: 'Hapus kredensial tersimpan di perangkat ini',
            color: c.danger,
            onTap: () => _handleLogout(context),
          ),
        ),
      ],
    );
  }

  Widget _buildLedDot(BuildContext context, String label, bool isOn) {
    final c = context.appColors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: isOn ? c.success : c.offline,
              shape: BoxShape.circle,
              boxShadow: isOn
                  ? [
                      BoxShadow(
                        color: c.success.withValues(alpha: 0.6),
                        blurRadius: 6,
                      ),
                    ]
                  : null,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: c.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _iconBadge(String iconName, Color color) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      alignment: Alignment.center,
      child: AppIcon(iconName, color: color, size: 20),
    );
  }

  Widget _buildThemeOptionChip(
    BuildContext context,
    String label,
    ThemeMode mode,
    ThemeMode current,
  ) {
    final c = context.appColors;
    final selected = mode == current;
    return Expanded(
      child: ChoiceChip(
        label: Center(child: Text(label)),
        selected: selected,
        showCheckmark: false,
        onSelected: (_) => ref.read(themeModeProvider.notifier).setThemeMode(mode),
        selectedColor: c.primary.withValues(alpha: 0.16),
        side: BorderSide(
          color: selected ? c.primary : c.border,
        ),
        labelStyle: TextStyle(
          fontSize: 12.5,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? c.primary : c.textSecondary,
        ),
      ),
    );
  }

  Widget _specRow(BuildContext context, String label, String val) {
    final c = context.appColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: AppTheme.bodySmallOf(context)),
          Text(
            val,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: c.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _runPingDiagnosticModal(
    BuildContext context,
    RouterStateNotifier notifier,
  ) async {
    final c = context.appColors;
    AppBottomSheet.show(
      context,
      builder: (ctx) => FutureBuilder<PingDiagnosticResult>(
        future: notifier.runDiagnosticsPing(),
        builder: (ctx, snap) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppBottomSheet.dragHandle(ctx),
                const SizedBox(height: 18),
                Text(
                  'Diagnostik Ping & Jalur',
                  style: AppTheme.headingMediumOf(ctx),
                ),
                const SizedBox(height: 16),
                if (!snap.hasData)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: CircularProgressIndicator(),
                    ),
                  )
                else ...[
                  Row(
                    children: [
                      Expanded(
                        child: MetricStatBox(
                          iconName: AppIcons.router,
                          iconColor: snap.data!.isRouterReachable
                              ? c.success
                              : c.danger,
                          value: snap.data!.routerLatencyMs != null
                              ? '${snap.data!.routerLatencyMs} ms'
                              : 'Timeout',
                          label: 'Latensi Router LAN',
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: MetricStatBox(
                          iconName: AppIcons.globe,
                          iconColor: snap.data!.isInternetReachable
                              ? c.success
                              : c.danger,
                          value: snap.data!.internetLatencyMs != null
                              ? '${snap.data!.internetLatencyMs} ms'
                              : 'Terputus',
                          label: 'Latensi Internet WAN',
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Tutup'),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showOpticalDetailSheet(
    BuildContext context,
    WanStatus wan,
    RouterStatus router,
  ) {
    final c = context.appColors;
    AppBottomSheet.show(
      context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppBottomSheet.dragHandle(ctx),
            const SizedBox(height: 18),
            Row(
              children: [
                Text('Kesehatan Optik GPON', style: AppTheme.headingMediumOf(ctx)),
                const Spacer(),
                StatusBadge(
                  label: wan.isOpticalHealthy ? 'Normal' : 'Peringatan',
                  color: wan.isOpticalHealthy ? c.success : c.warning,
                ),
              ],
            ),
            const SizedBox(height: 16),
            _specRow(
              ctx,
              'Daya Terima (Rx Power)',
              wan.gponRxPower != null
                  ? '${wan.gponRxPower!.toStringAsFixed(2)} dBm'
                  : '--',
            ),
            _specRow(
              ctx,
              'Daya Pancar (Tx Power)',
              wan.gponTxPower != null
                  ? '${wan.gponTxPower!.toStringAsFixed(2)} dBm'
                  : '--',
            ),
            _specRow(
              ctx,
              'Suhu Transceiver',
              wan.gponTemp != null
                  ? '${wan.gponTemp!.toStringAsFixed(1)} °C'
                  : '--',
            ),
            _specRow(ctx, 'Rentang Sehat GPON', '-8.0 dBm s/d -27.0 dBm'),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Mengerti'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showLanPortsSheet(BuildContext context, List<LanPortStatus> ports) {
    final c = context.appColors;
    AppBottomSheet.show(
      context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppBottomSheet.dragHandle(ctx),
            const SizedBox(height: 18),
            Text('Status Port Fisik LAN 1–4', style: AppTheme.headingMediumOf(ctx)),
            const SizedBox(height: 12),
            if (ports.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'Data port LAN belum dimuat. Tarik layar Hub untuk menyegarkan.',
                  style: AppTheme.bodySmallOf(ctx),
                ),
              )
            else
              ...ports.map(
                (p) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: _iconBadge(
                    AppIcons.lanPort,
                    p.isUp ? c.success : c.offline,
                  ),
                  title: Text('LAN ${p.port}'),
                  subtitle: Text(
                    '↓ ${RouterStatus.formatBytes(p.bytesReceived)} • ↑ ${RouterStatus.formatBytes(p.bytesSent)}',
                  ),
                  trailing: StatusBadge(
                    label: p.speedLabel,
                    color: p.isUp ? c.success : c.offline,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _handleLogout(BuildContext context) async {
    final confirmed = await ConfirmDialog.show(
      context,
      title: 'Keluar dari Aplikasi?',
      message:
          'Kredensial tersimpan akan dihapus dari perangkat dan Anda perlu login kembali.',
      confirmLabel: 'Keluar',
      isDestructive: true,
      iconName: AppIcons.logout,
    );
    if (!confirmed || !context.mounted) return;

    ref.read(nokiaClientProvider).invalidateSession();
    await ref.read(secureStorageProvider).clearCredentials();
    if (context.mounted) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (_) => false,
      );
    }
  }
}
