import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../data/parental_provider.dart';
import '../../data/router_provider.dart';
import '../../models/group.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_top_bar.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/device_tile.dart';
import '../../widgets/hero_banner_card.dart';
import '../../widgets/status_card.dart';
import 'service_schedule_screen.dart';
import 'web_activity_screen.dart';

/// Screen Kontrol Keluarga & Keamanan Jaringan bergaya Fiberly (Tab 4).
/// Mode Hybrid Otomatis:
/// - Fitur native Nokia (`/parental_control.cgi`): Pause Grup, Jadwal Tidur, Pindah Grup,
///   Tambah Profil, & URL Filter berfungsi langsung ke router tanpa perlu PC.
/// - Fitur ekstra (Timer Durasi Harian, Proteksi Anti-VPN, DNS AdGuard) aktif otomatis
///   saat PC pendamping (`home-server:8090`) menyala.
class ParentalScreen extends ConsumerStatefulWidget {
  const ParentalScreen({super.key});

  @override
  ConsumerState<ParentalScreen> createState() => _ParentalScreenState();
}

class _ParentalScreenState extends ConsumerState<ParentalScreen> {
  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    final state = ref.watch(parentalStateProvider);
    final notifier = ref.read(parentalStateProvider.notifier);

    final childGroup = state.groups
            .where((g) => !g.isHomeGroup && g.name.toLowerCase() != 'paused')
            .firstOrNull ??
        state.groups.where((g) => !g.isHomeGroup).firstOrNull;

    return Scaffold(
      backgroundColor: c.background,
      appBar: AppTopBar(
        title: 'Kontrol Keluarga',
        subtitle: state.isServiceOnline
            ? 'Mode Hybrid (Router + PC Aktif)'
            : (state.isRouterOnline
                ? 'Mode Mandiri (Langsung ke Router Nokia)'
                : 'Belum terhubung ke kontrol router'),
        isLoading: state.isLoading,
        onRefresh: () => notifier.refresh(),
        extraActions: [
          IconButton(
            icon: AppIcon(AppIcons.add, color: c.textPrimary, size: 22),
            tooltip: 'Tambah Profil Grup',
            onPressed: () => _showCreateGroupDialog(notifier),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => notifier.refresh(),
        color: c.primary,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(top: 4, bottom: 32),
          children: [
            // 1. Dark Navy Pause Banner (Fiberly Reference)
            _buildPauseHouseBanner(context, childGroup, state, notifier),

            // 2. Status Banner Koneksi
            _buildConnectionBanner(context, state, notifier),

            // 3. Seksi Profil Keluarga
            if (!state.hasAnyControl && state.groups.isEmpty)
              _buildOfflineHelper(context)
            else ...[
              SectionHeader(
                title: 'Profil Keluarga (${state.groups.length})',
                actionLabel: 'Tambah',
                onActionTap: () => _showCreateGroupDialog(notifier),
              ),
              if (state.groups.isEmpty)
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                  child: Text(
                    'Tidak ada grup parental control ditemukan di router.',
                    style: AppTheme.bodyMediumOf(context),
                  ),
                )
              else
                ...state.groups.map(
                  (group) => _buildGroupCard(context, group, state, notifier),
                ),

              // 4. Kartu Guard & Anti-VPN (Fiberly Shield Box + AdGuard)
              const SectionHeader(title: 'Perlindungan & Keamanan'),
              _buildShieldGuardCard(context, state, notifier),

              // 5. Wawasan DNS, Web & Aplikasi (Live + Cache Offline)
              SectionHeader(
                title: 'Wawasan DNS & Aplikasi',
                actionLabel: 'Pantau Lengkap',
                onActionTap: () => _openWebActivityScreen(context),
              ),
              _buildDnsInsightsCard(context, state, notifier),
            ],
          ],
        ),
      ),
    );
  }

  void _openWebActivityScreen(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const WebActivityScreen(),
      ),
    );
  }

  Widget _buildPauseHouseBanner(
    BuildContext context,
    DeviceGroup? targetGroup,
    ParentalDashboardState state,
    ParentalStateNotifier notifier,
  ) {
    final c = context.appColors;
    final isPaused = targetGroup?.isPaused ?? false;
    final groupLabel = targetGroup?.displayName ?? 'Anak';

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
                  isPaused
                      ? 'Grup $groupLabel sedang dijeda'
                      : 'Jeda internet waktu keluarga',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  isPaused
                      ? 'Ketuk tombol untuk mengaktifkan kembali akses.'
                      : 'Waktu belajar atau makan? Jeda perangkat grup $groupLabel.',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.7),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          ElevatedButton.icon(
            onPressed: targetGroup == null
                ? null
                : () => _confirmToggleGroup(targetGroup, !isPaused, notifier),
            style: ElevatedButton.styleFrom(
              backgroundColor: isPaused ? c.success : c.primary,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            icon: AppIcon(
              isPaused ? AppIcons.play : AppIcons.pause,
              color: Colors.white,
              size: 17,
            ),
            label: Text(
              isPaused ? 'Lanjut' : 'Jeda',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConnectionBanner(
    BuildContext context,
    ParentalDashboardState state,
    ParentalStateNotifier notifier,
  ) {
    final c = context.appColors;

    if (state.isServiceOnline) {
      final isLan = state.serviceConnectionType == 'lan';
      return StatusCard(
        leading: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: c.online.withValues(alpha: 0.14),
            shape: BoxShape.circle,
          ),
          child: AppIcon(AppIcons.cloudOnline, color: c.online, size: 20),
        ),
        title: 'Layanan Pendamping Terhubung',
        subtitle: isLan
            ? 'Mode Hybrid penuh via LAN (${AppConstants.companionDisplayHost}:8090)'
            : 'Mode Hybrid penuh via Tailscale (${AppConstants.companionDisplayHost})',
        trailing: StatusBadge(
          label: isLan ? 'LAN' : 'REMOTE',
          color: c.online,
        ),
      );
    }

    if (state.isRouterOnline) {
      return StatusCard(
        leading: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: c.primary.withValues(alpha: 0.14),
            shape: BoxShape.circle,
          ),
          child: AppIcon(AppIcons.router, color: c.primary, size: 20),
        ),
        title: 'Kontrol Langsung ke Router Nokia',
        subtitle:
            'Pause, Jadwal Tidur, Pindah Grup & Filter URL aktif. Nyalakan PC untuk Timer & Anti-VPN.',
        trailing: StatusBadge(label: 'DIRECT', color: c.primary),
      );
    }

    return StatusCard(
      backgroundColor: c.warning.withValues(alpha: 0.08),
      border: BorderSide(color: c.warning.withValues(alpha: 0.35)),
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: c.warning.withValues(alpha: 0.16),
          shape: BoxShape.circle,
        ),
        child: AppIcon(AppIcons.cloudOffline, color: c.warning, size: 20),
      ),
      title: 'Layanan Pendamping Offline',
      subtitle: state.errorMessage ??
          'PC rumah (${AppConstants.companionDisplayHost}) tidak terjangkau. Pastikan terhubung ke Wi-Fi rumah.',
      content: Align(
        alignment: Alignment.centerRight,
        child: TextButton.icon(
          onPressed: state.isLoading ? null : () => notifier.refresh(),
          icon: AppIcon(AppIcons.refresh, size: 17, color: c.primary),
          label: const Text('Coba Lagi'),
        ),
      ),
    );
  }

  Widget _buildOfflineHelper(BuildContext context) {
    final c = context.appColors;
    return Container(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: c.surfaceVariant,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppIcon(AppIcons.info, color: c.textSecondary, size: 20),
              const SizedBox(width: 8),
              Text(
                'Kontrol Tidak Terjangkau',
                style: AppTheme.headingMediumOf(context).copyWith(fontSize: 15),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '• Pastikan ponsel terhubung ke Wi-Fi rumah untuk mengatur parental control langsung di router ${AppConstants.routerModelName}.\n'
            '• Untuk akses jarak jauh & fitur Anti-VPN / Timer Durasi, pastikan PC rumah (${AppConstants.companionDisplayHost}) menyala dan VPN Tailscale aktif.',
            style: AppTheme.bodySmallOf(context),
          ),
        ],
      ),
    );
  }

  Widget _buildGroupCard(
    BuildContext context,
    DeviceGroup group,
    ParentalDashboardState state,
    ParentalStateNotifier notifier,
  ) {
    final c = context.appColors;
    final isPaused = group.isPaused;
    final inBedtimeNow = group.isInBedtimeNow();
    final bedtimeEnd = group.sleepSchedule?.endTime;
    final isAnak = group.name.toLowerCase().contains('anak') ||
        group.name.toLowerCase().contains('children');
    final avatarColor = isPaused
        ? c.warning
        : (inBedtimeNow ? c.purple : (isAnak ? c.purple : c.primary));
    final initials = group.displayName.length >= 2
        ? group.displayName.substring(0, 2).toUpperCase()
        : group.displayName.toUpperCase();

    return StatusCard(
      leading: CircleAvatar(
        radius: 21,
        backgroundColor: avatarColor.withValues(alpha: 0.16),
        child: Text(
          initials,
          style: TextStyle(
            color: avatarColor,
            fontWeight: FontWeight.w700,
            fontSize: 14,
          ),
        ),
      ),
      title: group.displayName,
      subtitle: '${group.deviceMacs.length} Perangkat Terdaftar',
      trailing: StatusBadge(
        label: isPaused
            ? 'DIJEDA'
            : (inBedtimeNow && bedtimeEnd != null
                ? 'BEDTIME • s/d $bedtimeEnd'
                : 'AKTIF'),
        color: isPaused
            ? c.danger
            : (inBedtimeNow ? c.purple : c.online),
      ),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!isPaused && inBedtimeNow && bedtimeEnd != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: c.purple.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: c.purple.withValues(alpha: 0.32)),
              ),
              child: Row(
                children: [
                  AppIcon(AppIcons.bedtime, size: 16, color: c.purple),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Akses internet dijeda otomatis hingga pukul $bedtimeEnd',
                      style: TextStyle(
                        color: c.purple,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const Divider(height: 16),
          // Jadwal Tidur & Filter URL
          _buildBedtimeSection(context, group, notifier),
          const SizedBox(height: 8),
          _buildUrlFilterRow(context, group, notifier),
          const SizedBox(height: 12),

          // Tombol Aksi Cepat Grup
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  icon: AppIcon(
                    isPaused
                        ? AppIcons.play
                        : (inBedtimeNow ? AppIcons.bedtime : AppIcons.pause),
                    size: 17,
                    color: Colors.white,
                  ),
                  label: Text(
                    isPaused
                        ? 'Lanjutkan'
                        : (inBedtimeNow && bedtimeEnd != null
                            ? 'Atur Bedtime'
                            : 'Jeda Internet'),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isPaused
                        ? c.online
                        : (inBedtimeNow ? c.purple : c.warning),
                    minimumSize: const Size(0, 42),
                  ),
                  onPressed: () {
                    if (!isPaused && inBedtimeNow) {
                      _showScheduleEditorModal(group, notifier);
                    } else {
                      _confirmToggleGroup(group, !isPaused, notifier);
                    }
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () =>
                      _showDurationLimitModal(group, state, notifier),
                  icon: AppIcon(AppIcons.timer, size: 17, color: c.textPrimary),
                  label: const Text('Batas Waktu'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 42),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBedtimeSection(
    BuildContext context,
    DeviceGroup group,
    ParentalStateNotifier notifier,
  ) {
    final c = context.appColors;
    final sched = group.sleepSchedule;
    final hasSchedule = sched != null && sched.isEnabled;
    final isHome = group.isHomeGroup;

    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: c.surfaceVariant,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Row(
        children: [
          AppIcon(
            AppIcons.bedtime,
            size: 19,
            color: hasSchedule ? c.purple : c.textSecondary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Jadwal Tidur (Bedtime)',
                  style: AppTheme.bodyMediumOf(context).copyWith(
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                    fontSize: 13,
                  ),
                ),
                Text(
                  isHome
                      ? 'Diproteksi (server rumah ${AppConstants.companionDisplayHost} ada di grup ini)'
                      : (hasSchedule
                          ? (sched.isInBedtimeNow()
                              ? '${sched.startTime} – ${sched.endTime} • Dijeda hingga ${sched.endTime}'
                              : '${sched.startTime} – ${sched.endTime} (Terjadwal)')
                          : (sched != null
                              ? '${sched.startTime} – ${sched.endTime} (Nonaktif)'
                              : 'Belum diatur')),
                  style: AppTheme.bodySmallOf(context).copyWith(
                    color: hasSchedule && sched.isInBedtimeNow()
                        ? c.purple
                        : null,
                    fontWeight: hasSchedule && sched.isInBedtimeNow()
                        ? FontWeight.w600
                        : null,
                  ),
                ),
              ],
            ),
          ),
          if (!isHome) ...[
            Switch(
              value: hasSchedule,
              onChanged: (val) async {
                if (val && sched == null) {
                  _showScheduleEditorModal(group, notifier);
                } else if (sched != null) {
                  final ok = await notifier.setBedtimeSchedule(
                    groupId: group.oid,
                    startTime: sched.startTime,
                    endTime: sched.endTime,
                    days: '0,1,2,3,4,5,6',
                    enable: val,
                  );
                  if (!context.mounted) return;
                  final err = ref.read(parentalStateProvider).errorMessage;
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      SnackBar(
                        content: Text(
                          ok
                              ? 'Jadwal tidur ${val ? "diaktifkan" : "dinonaktifkan"}.'
                              : (err ?? 'Gagal mengubah jadwal tidur.'),
                        ),
                      ),
                    );
                }
              },
            ),
            IconButton(
              icon: AppIcon(AppIcons.edit, size: 18, color: c.textSecondary),
              tooltip: 'Ubah jadwal tidur',
              onPressed: () => _showScheduleEditorModal(group, notifier),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildUrlFilterRow(
    BuildContext context,
    DeviceGroup group,
    ParentalStateNotifier notifier,
  ) {
    final c = context.appColors;
    final urlCount = group.blockedUrls.length;
    final hitCount = group.blockedUrlCount;

    return InkWell(
      onTap: () => _showUrlFilterModal(group, notifier),
      borderRadius: BorderRadius.circular(13),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: c.surfaceVariant,
          borderRadius: BorderRadius.circular(13),
        ),
        child: Row(
          children: [
            AppIcon(
              AppIcons.shieldWarning,
              size: 18,
              color: group.urlFilterEnabled ? c.primary : c.textSecondary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Filter Situs Web (URL Block)',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: c.textPrimary,
                    ),
                  ),
                  if (hitCount > 0)
                    Text(
                      '$hitCount× akses ditolak router',
                      style: AppTheme.bodySmallOf(context),
                    ),
                ],
              ),
            ),
            StatusBadge(
              label: urlCount > 0 ? '$urlCount Situs' : 'Atur',
              color: urlCount > 0 ? c.primary : c.textSecondary,
            ),
            const SizedBox(width: 4),
            AppIcon(AppIcons.chevronRight, size: 16, color: c.textSecondary),
          ],
        ),
      ),
    );
  }

  Widget _buildShieldGuardCard(
    BuildContext context,
    ParentalDashboardState state,
    ParentalStateNotifier notifier,
  ) {
    final c = context.appColors;
    final totalBlocked = state.totalBlockedUrls;
    final totalHits = state.totalBlockedHits;
    final isAntiVpnOn = state.antiVpnEnabled;

    return Column(
      children: [
        StatusCard(
          backgroundColor: c.primary.withValues(alpha: 0.08),
          border: BorderSide(color: c.primary.withValues(alpha: 0.25)),
          leading: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: c.primary.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
            ),
            child: AppIcon(AppIcons.shieldCheck, color: c.primary, size: 22),
          ),
          title: 'Guard Pelindung Keluarga',
          subtitle: totalBlocked > 0
              ? (totalHits > 0
                  ? 'Router memblokir $totalBlocked situs ($totalHits× akses ditolak).'
                  : 'Router memblokir $totalBlocked situs pada daftar filter keluarga.')
              : 'Tambahkan situs yang ingin diblokir lewat masing-masing profil grup.',
        ),
        StatusCard(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const ServiceScheduleScreen()),
          ),
          leading: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: c.purple.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: AppIcon(AppIcons.clock, color: c.purple, size: 22),
          ),
          title: 'Jadwal Blokir Aplikasi',
          subtitle:
              'Batasi Minecraft, Roblox, YouTube, TikTok per hari & jam (mis. Senin–Jumat)',
          trailing: AppIcon(
            AppIcons.chevronRight,
            size: 18,
            color: c.textSecondary,
          ),
        ),
        if (state.isServiceOnline)
          StatusCard(
            leading: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: (isAntiVpnOn ? c.primary : c.offline)
                    .withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: AppIcon(
                AppIcons.shield,
                color: isAntiVpnOn ? c.primary : c.offline,
                size: 22,
              ),
            ),
            title: 'Proteksi Anti-VPN & DoH',
            subtitle: isAntiVpnOn
                ? 'Memblokir WireGuard, OpenVPN, WARP, dan DoH via AdGuard'
                : 'Proteksi nonaktif — perangkat dapat menggunakan VPN',
            trailing: Switch(
              value: isAntiVpnOn,
              onChanged: (val) async {
                final ok = await notifier.toggleAntiVpn(val);
                if (!context.mounted) return;
                final err = ref.read(parentalStateProvider).errorMessage;
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(
                      content: Text(
                        ok
                            ? 'Proteksi Anti-VPN ${val ? "diaktifkan" : "dinonaktifkan"}.'
                            : (err ?? 'Gagal mengubah proteksi Anti-VPN.'),
                      ),
                    ),
                  );
              },
            ),
            content: state.vpnClients.isNotEmpty
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Divider(height: 16),
                      Row(
                        children: [
                          AppIcon(AppIcons.warning, color: c.warning, size: 17),
                          const SizedBox(width: 6),
                          Text(
                            'Terdeteksi ${state.vpnClients.length} Perangkat Memakai VPN:',
                            style: TextStyle(
                              color: c.warning,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ...state.vpnClients.entries.map(
                        (e) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                            '• ${e.key.toUpperCase()} (${e.value})',
                            style: AppTheme.bodySmallOf(context),
                          ),
                        ),
                      ),
                    ],
                  )
                : null,
          ),
      ],
    );
  }

  Widget _buildDnsInsightsCard(
    BuildContext context,
    ParentalDashboardState state,
    ParentalStateNotifier notifier,
  ) {
    final c = context.appColors;
    final topApps = state.dnsTopApps;
    final topDomains = state.dnsTopDomains;

    if (topApps.isEmpty && topDomains.isEmpty) {
      return StatusCard(
        leading: AppIcon(AppIcons.chart, color: c.textSecondary, size: 22),
        title: 'Statistik Web & Aplikasi Belum Tersedia',
        subtitle: state.isServiceOnline
            ? 'AdGuard Home sedang mengumpulkan log kueri DNS.'
            : 'Nyalakan PC rumah (${AppConstants.companionDisplayHost}) untuk melihat log kunjungan web, atau buka layar pantau untuk kelola blokir link.',
        content: Column(
          children: [
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => _openWebActivityScreen(context),
                icon: AppIcon(AppIcons.globe, size: 17, color: c.primary),
                label: const Text('Buka Pemantauan Web & Blokir Link'),
              ),
            ),
          ],
        ),
      );
    }

    return StatusCard(
      leading: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: c.accent.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(12),
        ),
        child: AppIcon(AppIcons.graphUp, color: c.accent, size: 22),
      ),
      title: 'Aplikasi & Laman Sering Diakses',
      subtitle: state.isServiceOnline
          ? 'Berdasarkan statistik kueri AdGuard Home (Live)'
          : 'Menampilkan cache riwayat terakhir (PC offline)',
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Divider(height: 16),
          if (topApps.isNotEmpty) ...[
            Text(
              'Aplikasi Terpopuler',
              style: AppTheme.bodyMediumOf(context).copyWith(
                fontWeight: FontWeight.w600,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            ...topApps.take(5).map((app) {
              final name = app['name']?.toString() ?? 'Aplikasi';
              final count = app['count'] is int
                  ? app['count'] as int
                  : int.tryParse(app['count'].toString()) ?? 0;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    AppIcon(AppIcons.bolt, size: 16, color: c.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        name,
                        style: AppTheme.bodyMediumOf(context)
                            .copyWith(color: c.textPrimary),
                      ),
                    ),
                    Text(
                      '$count kueri',
                      style: AppTheme.bodySmallOf(context)
                          .copyWith(fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              );
            }),
          ],
          if (topDomains.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'Domain Teratas',
              style: AppTheme.bodyMediumOf(context).copyWith(
                fontWeight: FontWeight.w600,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            ...topDomains.take(5).map((dom) {
              final domain = dom['domain']?.toString() ??
                  dom['name']?.toString() ??
                  'Domain';
              final count = dom['count'] is int
                  ? dom['count'] as int
                  : int.tryParse(dom['count'].toString()) ?? 0;
              final isBlocked = state.isDomainBlocked(domain);
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    AppIcon(
                      isBlocked ? AppIcons.shieldWarning : AppIcons.globe,
                      size: 15,
                      color: isBlocked ? c.danger : c.textSecondary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        domain,
                        style: AppTheme.bodySmallOf(context)
                            .copyWith(color: c.textPrimary),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text('$count kali', style: AppTheme.bodySmallOf(context)),
                    const SizedBox(width: 6),
                    if (isBlocked)
                      StatusBadge(label: 'DIBLOKIR', color: c.danger)
                    else
                      InkWell(
                        onTap: () => _openWebActivityScreen(context),
                        borderRadius: BorderRadius.circular(8),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          child: Text(
                            'Blokir',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: c.warning,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            }),
          ],
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () => _openWebActivityScreen(context),
              icon: AppIcon(AppIcons.globe, size: 17, color: Colors.white),
              label: const Text('Buka Pemantauan Web & Aplikasi'),
            ),
          ),
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────
  // Dialogs & Modals
  // ─────────────────────────────────────────────

  Future<void> _confirmToggleGroup(
    DeviceGroup group,
    bool shouldPause,
    ParentalStateNotifier notifier,
  ) async {
    final confirmed = await ConfirmDialog.show(
      context,
      title: shouldPause
          ? 'Jeda Akses Internet?'
          : 'Lanjutkan Akses Internet?',
      message: shouldPause
          ? 'Akses internet untuk semua perangkat dalam grup "${group.displayName}" akan diputus sementara.'
          : 'Akses internet untuk semua perangkat dalam grup "${group.displayName}" akan diaktifkan kembali.',
      confirmLabel: shouldPause ? 'Jeda Sekarang' : 'Lanjutkan',
      isDestructive: shouldPause,
      iconName: shouldPause ? AppIcons.pause : AppIcons.play,
    );
    if (confirmed && mounted) {
      final success = await notifier.toggleGroupPause(group.oid, shouldPause);
      if (mounted && !success) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              ref.read(parentalStateProvider).errorMessage ??
                  'Gagal mengubah status internet grup.',
            ),
          ),
        );
      }
    }
  }

  void _showCreateGroupDialog(ParentalStateNotifier notifier) {
    final ctrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Buat Profil Grup Baru', style: AppTheme.headingMediumOf(ctx)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Nama Profil',
            hintText: 'Mis. Anak, Tamu, Ruang Tamu',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () async {
              final name = ctrl.text.trim();
              if (name.isEmpty) return;
              Navigator.pop(ctx);
              final ok = await notifier.createGroup(name);
              if (mounted) {
                final err = ref.read(parentalStateProvider).errorMessage;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      ok
                          ? 'Profil "$name" berhasil ditambahkan ke router.'
                          : (err ?? 'Gagal membuat profil "$name".'),
                    ),
                  ),
                );
              }
            },
            child: const Text('Buat Profil'),
          ),
        ],
      ),
    ).whenComplete(ctrl.dispose);
  }

  void _showUrlFilterModal(
    DeviceGroup group,
    ParentalStateNotifier notifier,
  ) {
    final c = context.appColors;
    final urlCtrl = TextEditingController();

    AppBottomSheet.show(
      context,
      builder: (ctx) => Padding(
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
            const SizedBox(height: 16),
            Text(
              'Filter Situs — ${group.displayName}',
              style: AppTheme.headingMediumOf(ctx),
            ),
            const SizedBox(height: 4),
            Text(
              'Blokir domain langsung pada router Nokia G-1425G-B.',
              style: AppTheme.bodySmallOf(ctx),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: urlCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Domain untuk diblokir',
                      hintText: 'contoh: tiktok.com',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                ElevatedButton(
                  onPressed: () async {
                    final u = urlCtrl.text.trim();
                    if (u.isEmpty) return;
                    Navigator.pop(ctx);
                    final ok = await notifier.addBlockedUrl(
                      groupOid: group.oid,
                      url: u,
                    );
                    if (!mounted) return;
                    final err = ref.read(parentalStateProvider).errorMessage;
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(
                          content: Text(
                            ok
                                ? 'Domain "$u" ditambahkan ke daftar blokir.'
                                : (err ?? 'Gagal memblokir "$u".'),
                          ),
                        ),
                      );
                  },
                  child: const Text('Blokir'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (group.blockedUrls.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  group.blockedUrlCount > 0
                      ? 'Total ${group.blockedUrlCount} aturan URL aktif di router.'
                      : 'Belum ada domain dalam daftar blokir grup ini.',
                  style: AppTheme.bodySmallOf(ctx),
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 220),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: group.blockedUrls.length,
                  itemBuilder: (iCtx, i) {
                    final item = group.blockedUrls[i];
                    final oid = item['oid'] as int?;
                    final addr = item['address']?.toString() ?? '';
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: AppIcon(AppIcons.globe, size: 17, color: c.danger),
                      title: Text(addr),
                      trailing: oid != null
                          ? IconButton(
                              icon: AppIcon(AppIcons.delete,
                                  size: 18, color: c.textSecondary),
                              onPressed: () async {
                                Navigator.pop(ctx);
                                final ok = await notifier.deleteBlockedUrl(
                                  groupOid: group.oid,
                                  urlOid: oid,
                                );
                                if (!mounted) return;
                                final err =
                                    ref.read(parentalStateProvider).errorMessage;
                                ScaffoldMessenger.of(context)
                                  ..hideCurrentSnackBar()
                                  ..showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        ok
                                            ? 'Aturan blokir "$addr" dihapus.'
                                            : (err ??
                                                'Gagal menghapus aturan "$addr".'),
                                      ),
                                    ),
                                  );
                              },
                            )
                          : null,
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    ).whenComplete(urlCtrl.dispose);
  }

  void _showDurationLimitModal(
    DeviceGroup group,
    ParentalDashboardState state,
    ParentalStateNotifier notifier,
  ) {
    final c = context.appColors;
    final routerState = ref.read(routerStateProvider);
    final groupDevices = routerState.devices
        .where(
          (d) =>
              d.groupId == group.oid ||
              group.deviceMacs.contains(d.mac.toLowerCase()),
        )
        .toList();

    AppBottomSheet.show(
      context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppBottomSheet.dragHandle(ctx),
            const SizedBox(height: 16),
            Row(
              children: [
                AppIcon(AppIcons.timer, color: c.primary, size: 22),
                const SizedBox(width: 8),
                Text(
                  'Batas Durasi — ${group.displayName}',
                  style: AppTheme.headingMediumOf(ctx),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              state.isServiceOnline
                  ? 'Pilih durasi aktif internet. Setelah habis, perangkat otomatis dijeda.'
                  : 'Timer batas durasi membutuhkan PC rumah (${AppConstants.companionDisplayHost}) menyala.',
              style: AppTheme.bodySmallOf(ctx),
            ),
            const SizedBox(height: 16),
            if (groupDevices.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text('Tidak ada perangkat terdaftar pada grup ini.'),
              )
            else
              ...groupDevices.map((dev) {
                final mac = dev.mac.toLowerCase();
                final limitInfo = state.activeLimits[mac];
                final remainingSec = limitInfo?['remainingSeconds'] as int?;
                final totalMins = limitInfo?['durationMinutes'] as int?;
                final remainingMin =
                    remainingSec != null ? (remainingSec / 60).ceil() : null;
                final progress = (remainingMin != null &&
                        totalMins != null &&
                        totalMins > 0)
                    ? (remainingMin / totalMins).clamp(0.05, 1.0)
                    : 0.0;

                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  dev.displayName,
                                  style: AppTheme.bodyMediumOf(ctx).copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: c.textPrimary,
                                  ),
                                ),
                                Text(
                                  remainingMin != null
                                      ? 'Sisa waktu: $remainingMin menit'
                                      : 'Tanpa batas waktu aktif',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: remainingMin != null
                                        ? c.primary
                                        : c.textSecondary,
                                    fontWeight: remainingMin != null
                                        ? FontWeight.w600
                                        : FontWeight.normal,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (remainingMin != null)
                            TextButton(
                              onPressed: () async {
                                Navigator.pop(ctx);
                                final ok =
                                    await notifier.cancelDurationLimit(mac);
                                if (!mounted) return;
                                final err =
                                    ref.read(parentalStateProvider).errorMessage;
                                ScaffoldMessenger.of(context)
                                  ..hideCurrentSnackBar()
                                  ..showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        ok
                                            ? 'Batas durasi dibatalkan.'
                                            : (err ??
                                                'Gagal membatalkan batas durasi.'),
                                      ),
                                    ),
                                  );
                              },
                              child: Text(
                                'Batal',
                                style: TextStyle(color: c.danger),
                              ),
                            ),
                          if (state.isServiceOnline)
                            PopupMenuButton<int>(
                              icon: AppIcon(
                                AppIcons.add,
                                color: c.primary,
                                size: 22,
                              ),
                              tooltip: 'Atur menit',
                              onSelected: (minutes) async {
                                Navigator.pop(ctx);
                                final ok = await notifier.setDurationLimit(
                                  mac,
                                  minutes,
                                );
                                if (!mounted) return;
                                final err =
                                    ref.read(parentalStateProvider).errorMessage;
                                ScaffoldMessenger.of(context)
                                  ..hideCurrentSnackBar()
                                  ..showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        ok
                                            ? 'Batas durasi $minutes menit diterapkan.'
                                            : (err ??
                                                'Gagal mengatur batas durasi.'),
                                      ),
                                    ),
                                  );
                              },
                              itemBuilder: (context) => const [
                                PopupMenuItem(value: 30, child: Text('30 Menit')),
                                PopupMenuItem(
                                    value: 60, child: Text('1 Jam (60 Menit)')),
                                PopupMenuItem(
                                    value: 120, child: Text('2 Jam (120 Menit)')),
                                PopupMenuItem(
                                    value: 180, child: Text('3 Jam (180 Menit)')),
                              ],
                            ),
                        ],
                      ),
                      if (remainingMin != null) ...[
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 5,
                            backgroundColor: c.surfaceVariant,
                            valueColor: AlwaysStoppedAnimation<Color>(c.primary),
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  void _showScheduleEditorModal(
    DeviceGroup group,
    ParentalStateNotifier notifier,
  ) {
    final sched = group.sleepSchedule;
    var startTime = sched?.startTime ?? '22:00';
    var endTime = sched?.endTime ?? '06:00';
    var isEnabled = sched?.isEnabled ?? true;

    AppBottomSheet.show(
      context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.only(
            left: 24,
            right: 24,
            top: 16,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppBottomSheet.dragHandle(ctx),
              const SizedBox(height: 16),
              Text(
                'Atur Jadwal Tidur — ${group.displayName}',
                style: AppTheme.headingMediumOf(ctx),
              ),
              const SizedBox(height: 6),
              Text(
                'Internet akan otomatis dijeda di router pada rentang jam berikut setiap hari.',
                style: AppTheme.bodySmallOf(ctx),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: _buildTimePickerTile(
                      ctx,
                      label: 'Mulai Jeda',
                      time: startTime,
                      onTap: () async {
                        final picked = await showTimePicker(
                          context: ctx,
                          initialTime: _parseTime(startTime),
                        );
                        if (picked != null) {
                          setModalState(() {
                            startTime =
                                '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
                          });
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: _buildTimePickerTile(
                      ctx,
                      label: 'Selesai Jeda',
                      time: endTime,
                      onTap: () async {
                        final picked = await showTimePicker(
                          context: ctx,
                          initialTime: _parseTime(endTime),
                        );
                        if (picked != null) {
                          setModalState(() {
                            endTime =
                                '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
                          });
                        }
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              SwitchListTile(
                title: Text(
                  'Aktifkan Jadwal',
                  style: AppTheme.bodyMediumOf(ctx),
                ),
                value: isEnabled,
                contentPadding: EdgeInsets.zero,
                onChanged: (val) => setModalState(() => isEnabled = val),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Batal'),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton(
                    onPressed: () async {
                      Navigator.pop(ctx);
                      final ok = await notifier.setBedtimeSchedule(
                        groupId: group.oid,
                        startTime: startTime,
                        endTime: endTime,
                        days: '0,1,2,3,4,5,6',
                        enable: isEnabled,
                      );
                      if (!mounted) return;
                      final err = ref.read(parentalStateProvider).errorMessage;
                      ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          SnackBar(
                            content: Text(
                              ok
                                  ? 'Jadwal tidur tersimpan ($startTime–$endTime).'
                                  : (err ?? 'Gagal menyimpan jadwal tidur.'),
                            ),
                          ),
                        );
                    },
                    child: const Text('Simpan Jadwal'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTimePickerTile(
    BuildContext context, {
    required String label,
    required String time,
    required VoidCallback onTap,
  }) {
    final c = context.appColors;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          border: Border.all(color: c.border),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: AppTheme.bodySmallOf(context)),
            const SizedBox(height: 4),
            Row(
              children: [
                AppIcon(AppIcons.clock, size: 18, color: c.primary),
                const SizedBox(width: 8),
                Text(
                  time,
                  style: AppTheme.headingMediumOf(context).copyWith(fontSize: 18),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  TimeOfDay _parseTime(String timeStr) {
    final parts = timeStr.split(':');
    final hour = int.tryParse(parts[0]) ?? 22;
    final minute = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;
    return TimeOfDay(hour: hour, minute: minute);
  }
}
