import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../data/parental_provider.dart';
import '../../data/router_provider.dart';
import '../../data/service/speedtest_service.dart';
import '../../data/traffic_monitor.dart';
import '../../models/router_status.dart';
import '../../models/wan_status.dart';
import '../../widgets/action_button.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_top_bar.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/device_tile.dart';
import '../../widgets/hero_banner_card.dart';
import '../../widgets/status_card.dart';
import '../../widgets/traffic_chart_card.dart';

/// Screen Utama Beranda bergaya Fiberly (Tab 1).
class DashboardScreen extends ConsumerWidget {
  final VoidCallback onNavigateToDevices;
  final VoidCallback onNavigateToWifi;
  final VoidCallback onNavigateToControls;
  final VoidCallback onNavigateToHub;

  const DashboardScreen({
    super.key,
    required this.onNavigateToDevices,
    required this.onNavigateToWifi,
    required this.onNavigateToControls,
    required this.onNavigateToHub,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.appColors;
    final state = ref.watch(routerStateProvider);
    final notifier = ref.read(routerStateProvider.notifier);
    final parentalState = ref.watch(parentalStateProvider);
    final parentalNotifier = ref.read(parentalStateProvider.notifier);

    if (state.isRebooting) {
      return Scaffold(
        backgroundColor: c.background,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  width: 56,
                  height: 56,
                  child: CircularProgressIndicator(
                    strokeWidth: 3,
                    color: c.warning,
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  'Router Sedang Memulai Ulang',
                  style: AppTheme.headingMediumOf(context),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 10),
                Text(
                  'Koneksi internet akan terputus ±2 menit.\nAplikasi otomatis memeriksa saat router kembali online.',
                  style: AppTheme.bodyMediumOf(context),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      );
    }

    final router = state.routerStatus;
    final wan = state.wanStatus;
    final activeDevices = state.devices.where((d) => d.isActive).toList();
    final targetChildGroup = parentalState.groups
            .where((g) => !g.isHomeGroup && g.name.toLowerCase() != 'paused')
            .firstOrNull ??
        parentalState.groups.where((g) => !g.isHomeGroup).firstOrNull;
    final isKidsPaused = targetChildGroup?.isPaused ?? false;
    final isGuestActive = state.guestWifi?.isEnabled ?? false;

    return Scaffold(
      backgroundColor: c.background,
      appBar: AppTopBar(
        title: 'Home Wi-Fi',
        subtitle: wan.publicIp != null
            ? 'WAN IP: ${wan.publicIp}'
            : (router.modelName ?? AppConstants.routerModelName),
        showBrandIcon: true,
        isLoading: state.isLoading,
        onRefresh: () async {
          await notifier.refresh(forceFull: true);
          await parentalNotifier.refresh();
        },
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await notifier.refresh(forceFull: true);
          await parentalNotifier.refresh();
        },
        color: c.primary,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(top: 4, bottom: 28),
          children: [
            if (state.errorMessage != null)
              AppErrorBanner(
                message: state.errorMessage!,
                onDismiss: notifier.clearError,
              ),

            // 1. Hero Blue Card (Fiberly Header + Mini Chart + Uji Kecepatan)
            _buildHeroHomeCard(context, ref, wan, router, state),

            const SizedBox(height: 8),

            // 2. Baris 4 Tombol Aksi Cepat (Pause, Guest, Controls, Hub)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: QuickActionSquareCard(
                      iconName:
                          isKidsPaused ? AppIcons.play : AppIcons.pause,
                      label: isKidsPaused ? 'Lanjut' : 'Jeda',
                      color: isKidsPaused ? c.success : c.primary,
                      isActive: isKidsPaused,
                      onTap: () => _handleQuickPause(
                        context,
                        parentalNotifier,
                        targetChildGroup?.oid,
                        targetChildGroup?.displayName ?? 'Anak',
                        !isKidsPaused,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: QuickActionSquareCard(
                      iconName: AppIcons.guest,
                      label: 'Tamu',
                      color: isGuestActive ? c.success : c.primary,
                      isActive: isGuestActive,
                      onTap: () => _showGuestWifiQuickSheet(context, ref, state),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: QuickActionSquareCard(
                      iconName: AppIcons.controls,
                      label: 'Kontrol',
                      color: c.primary,
                      onTap: onNavigateToControls,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: QuickActionSquareCard(
                      iconName: AppIcons.hub,
                      label: 'Hub',
                      color: c.primary,
                      onTap: onNavigateToHub,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 12),

            // 3. Kartu Kesehatan Optik & Trafik Ringkas (Dark Navy Card)
            _buildOpticalHealthCard(context, wan, router),

            // 4. Seksi "Online Sekarang"
            SectionHeader(
              title: 'Online Sekarang (${activeDevices.length})',
              actionLabel: 'Lihat semua',
              onActionTap: onNavigateToDevices,
            ),

            if (activeDevices.isEmpty)
              StatusCard(
                leading: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: c.surfaceVariant,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: AppIcon(
                    AppIcons.devices,
                    color: c.textSecondary,
                    size: 20,
                  ),
                ),
                title: state.isLoading
                    ? 'Memindai perangkat terhubung...'
                    : 'Belum ada data perangkat aktif',
                subtitle: 'Tarik layar ke bawah untuk menyegarkan dari router.',
                onTap: () => notifier.refresh(),
              )
            else ...[
              for (final dev in activeDevices.take(4))
                Builder(
                  builder: (context) {
                    final macLower = dev.mac.toLowerCase();
                    final isPaused = parentalState.groups.any(
                      (g) =>
                          g.isPaused &&
                          g.deviceMacs.any((m) => m.toLowerCase() == macLower),
                    );
                    final bedtimeGroup = parentalState.groups
                        .where(
                          (g) =>
                              !g.isPaused &&
                              g.isInBedtimeNow() &&
                              g.deviceMacs
                                  .any((m) => m.toLowerCase() == macLower),
                        )
                        .firstOrNull;
                    return DeviceTile(
                      device: dev,
                      isPaused: isPaused,
                      bedtimeEndTime: bedtimeGroup?.sleepSchedule?.endTime,
                      onTap: onNavigateToDevices,
                    );
                  },
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildHeroHomeCard(
    BuildContext context,
    WidgetRef ref,
    WanStatus wan,
    RouterStatus router,
    RouterDashboardState state,
  ) {
    final c = context.appColors;
    final traffic = ref.watch(trafficMonitorProvider);
    final todayTotals = traffic.today();

    return HeroBannerCard(
      variant: HeroBannerVariant.cobaltBlue,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: wan.isConnected ? c.online : c.danger,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      wan.isConnected ? 'Internet Online' : 'Internet Offline',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              if (wan.gponRxPower != null)
                Text(
                  '${wan.gponRxPower!.toStringAsFixed(1)} dBm',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.85),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (traffic.hasData)
            MiniBarChartWidget(
              bars: trafficHourlyBars(traffic),
              height: 74,
              highlightColor: Colors.white,
              defaultBarColor: Colors.white.withValues(alpha: 0.25),
              minFraction: 0.02,
              barSpacing: 1.5,
            )
          else
            SizedBox(
              height: 74,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Mengumpulkan data trafik…',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.75),
                    fontSize: 12.5,
                  ),
                ),
              ),
            ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: LiveRateRow(traffic: traffic)),
              if (traffic.hasData)
                Text(
                  'Hari ini ${RouterStatus.formatBytes(todayTotals.total)}',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.85),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      router.modelName ?? AppConstants.routerModelName,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${state.activeDeviceCount} aktif • 5G (${state.count5Ghz}) • 2.4G (${state.count24Ghz}) • Kabel (${state.countWired})',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.8),
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              ElevatedButton.icon(
                onPressed: () => _showSpeedtestSheet(context, ref, router),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: c.primary,
                  minimumSize: const Size(0, 38),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                ),
                icon: AppIcon(
                  AppIcons.speed,
                  color: c.primary,
                  size: 16,
                ),
                label: const Text(
                  'Uji Speed',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildOpticalHealthCard(
    BuildContext context,
    WanStatus wan,
    RouterStatus router,
  ) {
    final c = context.appColors;
    final rxText = wan.gponRxPower != null
        ? '${wan.gponRxPower!.toStringAsFixed(1)} dBm'
        : '--';
    final totalTraffic = router.trafficInBytes != null
        ? RouterStatus.formatBytes(
            (router.trafficInBytes ?? 0) + (router.trafficOutBytes ?? 0),
          )
        : '--';

    return HeroBannerCard(
      variant: HeroBannerVariant.darkNavy,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'KESEHATAN OPTIK & TRAFIK',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.6),
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.7,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Text(
                      totalTraffic,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(width: 10),
                    StatusBadge(
                      label: wan.isOpticalHealthy ? 'Optik Baik' : 'Cek Serat',
                      color: wan.isOpticalHealthy ? c.success : c.warning,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Rx: $rxText • Uptime: ${wan.uptimeFormatted}${router.cpuTemp != null ? ' • CPU: ${router.cpuTemp!.toStringAsFixed(0)}°C' : ''}',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.7),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          ElevatedButton(
            onPressed: onNavigateToHub,
            style: ElevatedButton.styleFrom(
              backgroundColor: c.primary,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 38),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: const Text(
              'Detail',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _handleQuickPause(
    BuildContext context,
    ParentalStateNotifier parentalNotifier,
    int? groupOid,
    String groupName,
    bool shouldPause,
  ) async {
    if (groupOid == null) {
      onNavigateToControls();
      return;
    }

    final confirmed = await ConfirmDialog.show(
      context,
      title: shouldPause
          ? 'Jeda Internet Grup "$groupName"?'
          : 'Lanjutkan Internet Grup "$groupName"?',
      message: shouldPause
          ? 'Semua perangkat dalam grup "$groupName" akan dijeda langsung dari router Nokia.'
          : 'Akses internet grup "$groupName" akan diaktifkan kembali.',
      confirmLabel: shouldPause ? 'Jeda Sekarang' : 'Lanjutkan',
      isDestructive: shouldPause,
      iconName: shouldPause ? AppIcons.pause : AppIcons.play,
    );

    if (confirmed && context.mounted) {
      final ok = await parentalNotifier.toggleGroupPause(groupOid, shouldPause);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              ok
                  ? 'Internet grup $groupName ${shouldPause ? "dijeda" : "dilanjutkan"}.'
                  : 'Gagal mengubah status grup $groupName.',
            ),
          ),
        );
      }
    }
  }

  void _showGuestWifiQuickSheet(
    BuildContext context,
    WidgetRef ref,
    RouterDashboardState state,
  ) {
    final c = context.appColors;
    final guest = state.guestWifi;
    final guestEnabled = guest?.isEnabled ?? false;
    final guestSsid = guest != null && !guest.ssid.startsWith('ALHN-')
        ? guest.ssid
        : '${state.primary24Ghz?.ssid ?? AppConstants.defaultWifiFallbackSsid}_Guest';
    final guestPskCtrl =
        TextEditingController(text: guest?.psk ?? AppConstants.defaultGuestPsk);

    AppBottomSheet.show(
      context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          bool isOn = guestEnabled;
          return Padding(
            padding: EdgeInsets.fromLTRB(
              24,
              16,
              24,
              MediaQuery.of(ctx).viewInsets.bottom + 24,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppBottomSheet.dragHandle(ctx),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: c.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: AppIcon(AppIcons.guest, color: c.primary, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Wi-Fi Tamu (SSID Slot 2)',
                            style: AppTheme.headingMediumOf(ctx),
                          ),
                          Text(
                            'Client Isolation aktif otomatis demi keamanan LAN',
                            style: AppTheme.bodySmallOf(ctx),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                if (isOn && guest != null) ...[
                  Center(
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: c.border),
                      ),
                      child: QrImageView(
                        data: guest.qrWifiString,
                        size: 160,
                        backgroundColor: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Center(
                    child: Text(
                      'SSID: ${guest.ssid}${guest.psk != null ? " • Sandi: ${guest.psk}" : ""}',
                      style: AppTheme.bodyMediumOf(ctx)
                          .copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(height: 16),
                ] else ...[
                  TextField(
                    controller: guestPskCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Sandi Wi-Fi Tamu (minimal 8 karakter)',
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          Navigator.pop(ctx);
                          onNavigateToWifi();
                        },
                        child: const Text('Kelola di Wi-Fi'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () async {
                          final nextEnable = !isOn;
                          Navigator.pop(ctx);
                          final ok = await ref
                              .read(routerStateProvider.notifier)
                              .toggleGuestWifi(
                                enable: nextEnable,
                                ssid: guestSsid,
                                psk: nextEnable ? guestPskCtrl.text.trim() : null,
                              );
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  ok
                                      ? 'Wi-Fi Tamu ${nextEnable ? "diaktifkan" : "dinonaktifkan"}.'
                                      : 'Gagal mengubah Wi-Fi Tamu.',
                                ),
                              ),
                            );
                          }
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: isOn ? c.danger : c.primary,
                        ),
                        child: Text(isOn ? 'Matikan Tamu' : 'Aktifkan Tamu'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    ).whenComplete(guestPskCtrl.dispose);
  }

  void _showSpeedtestSheet(
    BuildContext context,
    WidgetRef ref,
    RouterStatus router,
  ) {
    AppBottomSheet.show(
      context,
      builder: (ctx) => _SpeedtestSheetWidget(
        speedtestService: ref.read(speedtestServiceProvider),
        routerModel: router.modelName ?? AppConstants.routerModelName,
      ),
    );
  }
}

/// Modal Speedtest Dark Gauge bergaya referensi Fiberly ke-2.
class _SpeedtestSheetWidget extends StatefulWidget {
  final SpeedtestService speedtestService;
  final String routerModel;

  const _SpeedtestSheetWidget({
    required this.speedtestService,
    required this.routerModel,
  });

  @override
  State<_SpeedtestSheetWidget> createState() => _SpeedtestSheetWidgetState();
}

class _SpeedtestSheetWidgetState extends State<_SpeedtestSheetWidget> {
  StreamSubscription<SpeedtestProgress>? _sub;
  bool _isRunning = false;
  SpeedtestProgress? _progress;
  SpeedtestResult? _result;
  String? _error;

  @override
  void initState() {
    super.initState();
    _startTest();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _startTest() {
    _sub?.cancel();
    setState(() {
      _isRunning = true;
      _error = null;
      _result = null;
      _progress = const SpeedtestProgress(phase: SpeedtestPhase.connecting);
    });

    _sub = widget.speedtestService.runTestStream().listen(
      (event) {
        if (!mounted) return;
        setState(() {
          _progress = event;
          if (event.phase == SpeedtestPhase.done) {
            _isRunning = false;
            _result = SpeedtestResult(
              pingMs: event.pingMs ?? 0,
              downloadMbps: event.downloadMbps,
              uploadMbps: event.uploadMbps,
              quality: SpeedtestService.evaluateQuality(event.downloadMbps),
              source: event.source,
              serverName: event.serverName,
            );
          }
        });
      },
      onError: (Object e) {
        if (!mounted) return;
        setState(() {
          _isRunning = false;
          _error = 'Gagal mengukur kecepatan: $e';
        });
      },
      onDone: () {
        if (mounted && _isRunning) {
          setState(() => _isRunning = false);
        }
      },
    );
  }

  String _phaseLabel() {
    if (!_isRunning) {
      return _result?.quality ?? 'Selesai';
    }
    return switch (_progress?.phase) {
      SpeedtestPhase.connecting => 'Memilih server LibreSpeed...',
      SpeedtestPhase.ping => 'Mengukur latensi (Ping)...',
      SpeedtestPhase.download => 'Menguji kecepatan unduh...',
      SpeedtestPhase.upload => 'Menguji kecepatan unggah...',
      SpeedtestPhase.done || null => 'Selesai',
    };
  }

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    final activeMbps = _result?.downloadMbps ?? _progress?.activeMbps ?? 0.0;
    final gaugeProgress = (activeMbps / 250.0).clamp(0.05, 1.0);
    final dlVal = _result?.downloadMbps ?? _progress?.downloadMbps ?? 0.0;
    final ulVal = _result?.uploadMbps ?? _progress?.uploadMbps ?? 0.0;
    final pingVal = _result?.pingMs ?? _progress?.pingMs;
    final serverLabel = _result?.serverName.isNotEmpty == true
        ? '${_result!.source} • ${_result!.serverName}'
        : (_progress?.serverName ?? 'Mendeteksi server...');

    return Container(
      decoration: const BoxDecoration(
        gradient: AppTheme.heroDarkGradient,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIcon(
                  _progress?.phase == SpeedtestPhase.upload
                      ? AppIcons.arrowUp
                      : AppIcons.arrowDown,
                  size: 14,
                  color: c.primaryLight,
                ),
                const SizedBox(width: 6),
                Text(
                  _phaseLabel(),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),

          // Arc Gauge Speedometer
          SizedBox(
            width: 210,
            height: 170,
            child: CustomPaint(
              painter: _SpeedGaugePainter(
                progress: _isRunning && activeMbps <= 0 ? 0.2 : gaugeProgress,
                trackColor: Colors.white.withValues(alpha: 0.12),
                activeColor: _progress?.phase == SpeedtestPhase.upload
                    ? c.primaryLight
                    : c.accent,
              ),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_isRunning && activeMbps <= 0)
                        const SizedBox(
                          width: 34,
                          height: 34,
                          child: CircularProgressIndicator(
                            strokeWidth: 3,
                            color: Colors.white,
                          ),
                        )
                      else if (_error != null)
                        AppIcon(AppIcons.error, color: c.danger, size: 36)
                      else ...[
                        Text(
                          activeMbps.toStringAsFixed(1),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 42,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1,
                          ),
                        ),
                        Text(
                          _progress?.phase == SpeedtestPhase.upload
                              ? 'Mbps (Unggah)'
                              : 'Mbps',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.65),
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),

          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: TextStyle(color: c.danger, fontSize: 13),
            ),
          ] else ...[
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: MetricStatBox(
                    iconName: AppIcons.arrowDown,
                    iconColor: c.accent,
                    value: dlVal > 0 ? dlVal.toStringAsFixed(1) : '--',
                    label: 'Unduh Mbps',
                    darkSurface: true,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: MetricStatBox(
                    iconName: AppIcons.arrowUp,
                    iconColor: c.primaryLight,
                    value: ulVal > 0 ? ulVal.toStringAsFixed(1) : '--',
                    label: 'Unggah Mbps',
                    darkSurface: true,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: MetricStatBox(
                    iconName: AppIcons.timer,
                    iconColor: c.success,
                    value: pingVal != null ? '$pingVal ms' : '--',
                    label: 'Ping',
                    darkSurface: true,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  AppIcon(AppIcons.router, color: c.primaryLight, size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${widget.routerModel} → $serverLabel',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _isRunning ? null : _startTest,
              child: Text(_isRunning ? 'Mengukur...' : 'Uji Lagi'),
            ),
          ),
        ],
      ),
    );
  }
}

class _SpeedGaugePainter extends CustomPainter {
  final double progress;
  final Color trackColor;
  final Color activeColor;

  const _SpeedGaugePainter({
    required this.progress,
    required this.trackColor,
    required this.activeColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 0.56);
    final radius = math.min(size.width, size.height) * 0.48;
    const startAngle = math.pi * 0.78;
    const sweepAngle = math.pi * 1.44;

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14
      ..strokeCap = StrokeCap.round;

    final activePaint = Paint()
      ..shader = LinearGradient(
        colors: [activeColor, activeColor.withValues(alpha: 0.78)],
      ).createShader(Rect.fromCircle(center: center, radius: radius))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14
      ..strokeCap = StrokeCap.round;

    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawArc(rect, startAngle, sweepAngle, false, trackPaint);
    canvas.drawArc(
      rect,
      startAngle,
      sweepAngle * progress.clamp(0.05, 1.0),
      false,
      activePaint,
    );
  }

  @override
  bool shouldRepaint(covariant _SpeedGaugePainter oldDelegate) =>
      oldDelegate.progress != progress;
}
