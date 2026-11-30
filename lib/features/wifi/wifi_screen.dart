import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../data/router_provider.dart';
import '../../models/wifi_config.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_top_bar.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/device_tile.dart';
import '../../widgets/hero_banner_card.dart';
import '../../widgets/status_card.dart';

/// Screen Pengelolaan Wi-Fi bergaya Fiberly (Tab 3).
/// - Hero Blue Card (SSID utama, kata sandi hasil dekripsi, salin, kode QR)
/// - Seksi Bands: 2.4 GHz, 5 GHz, dan Wi-Fi Tamu (SSID Slot 2 dengan Client Isolation)
/// - Seksi Smart Features: Smart Wi-Fi (Dual-Band Sync), Kanal, & Keamanan
class WifiScreen extends ConsumerStatefulWidget {
  const WifiScreen({super.key});

  @override
  ConsumerState<WifiScreen> createState() => _WifiScreenState();
}

class _WifiScreenState extends ConsumerState<WifiScreen> {
  bool _showPassword = false;

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    final state = ref.watch(routerStateProvider);
    final notifier = ref.read(routerStateProvider.notifier);

    final main24 = state.primary24Ghz;
    final main5 = state.primary5Ghz;
    final guest = state.guestWifi;
    final primaryWifi = main5 ?? main24 ?? state.wifiConfigs.firstOrNull;

    return Scaffold(
      backgroundColor: c.background,
      appBar: AppTopBar(
        title: 'Wi-Fi',
        subtitle: 'Dual-Band ${AppConstants.routerModelName}',
        isLoading: state.isLoading,
        onRefresh: () => notifier.refresh(),
        extraActions: [
          if (primaryWifi != null)
            IconButton(
              icon: AppIcon(AppIcons.share, color: c.textPrimary, size: 20),
              tooltip: 'Bagikan QR Wi-Fi',
              onPressed: () => _showQrModal(context, primaryWifi),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => notifier.refresh(),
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
            if (primaryWifi == null)
              Padding(
                padding: const EdgeInsets.all(32),
                child: Center(
                  child: Column(
                    children: [
                      AppIcon(AppIcons.wifiOff, size: 48, color: c.textDisabled),
                      const SizedBox(height: 12),
                      Text(
                        state.isLoading
                            ? 'Memuat konfigurasi Wi-Fi dari modem...'
                            : 'Belum ada data Wi-Fi. Tarik layar untuk memuat.',
                        style: AppTheme.bodyMediumOf(context),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              )
            else ...[
              // 1. Hero Blue Network Card (seperti referensi Fiberly Wi-Fi)
              _buildHeroWifiCard(context, ref, primaryWifi),

              // 2. Seksi Bands (2.4 GHz, 5 GHz, Guest Network)
              const SectionHeader(title: 'Pita Jaringan (Bands)'),

              if (main24 != null)
                _buildBandToggleCard(
                  context,
                  ref,
                  wifi: main24,
                  subtitle: 'Jangkauan terluas • ${state.count24Ghz} perangkat',
                  accentColor: c.primary,
                ),

              if (main5 != null)
                _buildBandToggleCard(
                  context,
                  ref,
                  wifi: main5,
                  subtitle: 'Tercepat untuk streaming • ${state.count5Ghz} perangkat',
                  accentColor: c.accent,
                ),

              _buildGuestWifiCard(context, ref, state, guest),

              // 3. Seksi Smart Features
              const SectionHeader(title: 'Fitur Pintar (Smart Features)'),

              StatusCard(
                leading: _buildIconTile(AppIcons.wifiSettings, c.primary),
                title: 'Smart Wi-Fi',
                subtitle: state.smartWifiEnabled
                    ? 'Aktif — SSID & sandi 2.4G & 5G disinkronkan'
                    : 'Sinkronkan 2.4 GHz & 5 GHz dalam satu nama Wi-Fi',
                trailing: Switch(
                  value: state.smartWifiEnabled,
                  onChanged: state.isLoading
                      ? null
                      : (val) async {
                          final ok = await notifier.toggleSmartWifi(val);
                          if (!context.mounted) return;
                          final err = ref.read(routerStateProvider).errorMessage;
                          ScaffoldMessenger.of(context)
                            ..hideCurrentSnackBar()
                            ..showSnackBar(
                              SnackBar(
                                content: Text(
                                  ok
                                      ? (val
                                          ? 'Smart Wi-Fi diaktifkan: 5 GHz disamakan dengan 2.4 GHz.'
                                          : 'Mode pita terpisah diaktifkan.')
                                      : (err ?? 'Gagal mengubah Smart Wi-Fi.'),
                                ),
                              ),
                            );
                        },
                ),
              ),

              StatusCard(
                leading: _buildIconTile(AppIcons.tuning, c.info),
                title: 'Kanal (Channel)',
                subtitle:
                    '${primaryWifi.autoChannel ? "Otomatis" : "Manual"} • 2.4G Ch ${main24?.channel ?? "-"} • 5G Ch ${main5?.channel ?? "-"}',
                trailing: AppIcon(AppIcons.chevronRight, size: 18, color: c.textSecondary),
                onTap: () => _showChannelModal(context, ref, main24, main5),
              ),

              StatusCard(
                leading: _buildIconTile(AppIcons.shieldCheck, c.success),
                title: 'Keamanan (Security)',
                subtitle:
                    '${primaryWifi.securityMode} (${primaryWifi.encryptionMode})',
                trailing: AppIcon(AppIcons.chevronRight, size: 18, color: c.textSecondary),
                onTap: () => _showSecurityModal(context, ref, primaryWifi, main24, main5),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildHeroWifiCard(
    BuildContext context,
    WidgetRef ref,
    WifiConfig wifi,
  ) {
    final hasPassword = wifi.psk != null && wifi.psk!.isNotEmpty;
    final displayedPass = hasPassword
        ? (_showPassword ? wifi.psk! : '••••••••••••')
        : 'Tidak ada kata sandi / Terenkripsi';

    return HeroBannerCard(
      variant: HeroBannerVariant.cobaltBlue,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const AppIcon(
                  AppIcons.wifiSignal,
                  color: Colors.white,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'NAMA JARINGAN (SSID)',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.72),
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      wifi.ssid,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 21,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: () => _showEditWifiModal(context, ref, wifi),
                icon: const AppIcon(AppIcons.edit, color: Colors.white, size: 20),
                tooltip: 'Ubah SSID & Sandi',
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Pill Password Row
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.22),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                const AppIcon(AppIcons.lock, color: Colors.white, size: 17),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    displayedPass,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
                if (hasPassword) ...[
                  InkWell(
                    onTap: () => setState(() => _showPassword = !_showPassword),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: AppIcon(
                        _showPassword ? AppIcons.eyeClosed : AppIcons.eye,
                        color: Colors.white,
                        size: 18,
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: wifi.psk!));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Kata sandi Wi-Fi disalin ke clipboard'),
                        ),
                      );
                    },
                    borderRadius: BorderRadius.circular(8),
                    child: const Padding(
                      padding: EdgeInsets.all(6),
                      child: AppIcon(
                        AppIcons.copy,
                        color: Colors.white,
                        size: 18,
                      ),
                    ),
                  ),
                ],
                InkWell(
                  onTap: () => _showQrModal(context, wifi),
                  borderRadius: BorderRadius.circular(8),
                  child: const Padding(
                    padding: EdgeInsets.all(6),
                    child: AppIcon(
                      AppIcons.qrCode,
                      color: Colors.white,
                      size: 19,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBandToggleCard(
    BuildContext context,
    WidgetRef ref, {
    required WifiConfig wifi,
    required String subtitle,
    required Color accentColor,
  }) {
    final c = context.appColors;
    final state = ref.watch(routerStateProvider);
    final notifier = ref.read(routerStateProvider.notifier);

    return StatusCard(
      leading: _buildIconTile(AppIcons.wifiSignal, accentColor),
      title: wifi.band.label,
      subtitle: '$subtitle • ${wifi.ssid}',
      onTap: () => _showEditWifiModal(context, ref, wifi),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: AppIcon(AppIcons.qrCode, color: c.primary, size: 20),
            onPressed: () => _showQrModal(context, wifi),
            tooltip: 'Kode QR',
          ),
          Switch(
            value: wifi.isEnabled,
            onChanged: state.isLoading
                ? null
                : (val) async {
                    final ok = await notifier.toggleWifiBand(wifi, val);
                    if (!context.mounted) return;
                    final err = ref.read(routerStateProvider).errorMessage;
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(
                          content: Text(
                            ok
                                ? '${wifi.band.label} ${val ? "diaktifkan" : "dinonaktifkan"}.'
                                : (err ?? 'Gagal mengubah pita Wi-Fi.'),
                          ),
                        ),
                      );
                  },
          ),
        ],
      ),
    );
  }

  Widget _buildGuestWifiCard(
    BuildContext context,
    WidgetRef ref,
    RouterDashboardState state,
    WifiConfig? guest,
  ) {
    final c = context.appColors;
    final isGuestOn = guest?.isEnabled ?? false;
    final guestName = guest != null && !guest.ssid.startsWith('ALHN-')
        ? guest.ssid
        : '${state.primary24Ghz?.ssid ?? AppConstants.defaultWifiFallbackSsid}_Guest';

    return StatusCard(
      leading: _buildIconTile(
        AppIcons.guest,
        isGuestOn ? c.success : c.textSecondary,
      ),
      title: 'Wi-Fi Tamu (Guest Network)',
      subtitle: isGuestOn
          ? '$guestName • Client Isolation aktif'
          : 'Slot SSID 2 nonaktif • Aman untuk tamu',
      onTap: guest != null ? () => _showEditWifiModal(context, ref, guest) : null,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isGuestOn && guest != null)
            IconButton(
              icon: AppIcon(AppIcons.qrCode, color: c.primary, size: 20),
              onPressed: () => _showQrModal(context, guest),
              tooltip: 'QR Tamu',
            ),
          Switch(
            value: isGuestOn,
            onChanged: state.isLoading
                ? null
                : (val) async {
                    final ok = await ref
                        .read(routerStateProvider.notifier)
                        .toggleGuestWifi(
                          enable: val,
                          ssid: guestName,
                          psk: guest?.psk ?? AppConstants.defaultGuestPsk,
                        );
                    if (!context.mounted) return;
                    final err = ref.read(routerStateProvider).errorMessage;
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(
                          content: Text(
                            ok
                                ? 'Wi-Fi Tamu ${val ? "diaktifkan" : "dinonaktifkan"}.'
                                : (err ?? 'Gagal mengubah Wi-Fi Tamu.'),
                          ),
                        ),
                      );
                  },
          ),
        ],
      ),
    );
  }

  Widget _buildIconTile(String iconName, Color color) {
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      alignment: Alignment.center,
      child: AppIcon(iconName, color: color, size: 21),
    );
  }

  void _showQrModal(BuildContext context, WifiConfig wifi) {
    final c = context.appColors;
    AppBottomSheet.show(
      context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppBottomSheet.dragHandle(ctx),
            const SizedBox(height: 18),
            Text(
              'Bagikan Wi-Fi ${wifi.band.label}',
              style: AppTheme.headingLargeOf(ctx).copyWith(fontSize: 20),
            ),
            const SizedBox(height: 6),
            Text(
              'Pindai kode QR untuk langsung tersambung ke jaringan',
              style: AppTheme.bodyMediumOf(ctx),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            Center(
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: c.border),
                ),
                child: QrImageView(
                  data: wifi.qrWifiString,
                  version: QrVersions.auto,
                  size: 196.0,
                  backgroundColor: Colors.white,
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'SSID: ${wifi.ssid}',
              style: AppTheme.headingMediumOf(ctx).copyWith(fontSize: 16),
            ),
            if (wifi.psk != null && wifi.psk!.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                'Sandi: ${wifi.psk}',
                style: AppTheme.bodyMediumOf(ctx),
              ),
            ],
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: () {
                Clipboard.setData(
                  ClipboardData(text: wifi.psk?.isNotEmpty == true ? wifi.psk! : wifi.ssid),
                );
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      wifi.psk?.isNotEmpty == true
                          ? 'Kata sandi Wi-Fi disalin ke clipboard'
                          : 'Nama Wi-Fi disalin ke clipboard',
                    ),
                  ),
                );
              },
              icon: AppIcon(AppIcons.copy, size: 17, color: c.textPrimary),
              label: Text(
                wifi.psk?.isNotEmpty == true ? 'Salin Kata Sandi' : 'Salin Nama Wi-Fi',
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showEditWifiModal(
    BuildContext context,
    WidgetRef ref,
    WifiConfig wifi,
  ) {
    final c = context.appColors;
    final formKey = GlobalKey<FormState>();
    final ssidCtrl = TextEditingController(text: wifi.ssid);
    final pskCtrl = TextEditingController(text: wifi.psk ?? '');
    bool obscurePsk = true;

    AppBottomSheet.show(
      context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(
            24,
            16,
            24,
            MediaQuery.of(context).viewInsets.bottom + 24,
          ),
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppBottomSheet.dragHandle(ctx),
                const SizedBox(height: 16),
                Text(
                  'Ubah Pengaturan Wi-Fi (${wifi.band.label})',
                  style: AppTheme.headingLargeOf(ctx).copyWith(fontSize: 18),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: c.warning.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: c.warning.withValues(alpha: 0.35)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppIcon(AppIcons.warning, color: c.warning, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Koneksi HP ke Wi-Fi dapat terputus sesaat saat modem menerapkan pengaturan baru. Kode QR baru akan disiapkan otomatis.',
                          style: TextStyle(
                            fontSize: 12,
                            color: c.textPrimary,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: ssidCtrl,
                  decoration: InputDecoration(
                    labelText: 'Nama Wi-Fi (SSID)',
                    prefixIcon: Padding(
                      padding: const EdgeInsets.all(12),
                      child: AppIcon(AppIcons.wifiSignal, size: 18, color: c.textSecondary),
                    ),
                  ),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) {
                      return 'Nama Wi-Fi wajib diisi';
                    }
                    if (v.trim().length > 32) return 'Maksimal 32 karakter';
                    return null;
                  },
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: pskCtrl,
                  obscureText: obscurePsk,
                  decoration: InputDecoration(
                    labelText: 'Kata Sandi (minimal 8 karakter)',
                    prefixIcon: Padding(
                      padding: const EdgeInsets.all(12),
                      child: AppIcon(AppIcons.lock, size: 18, color: c.textSecondary),
                    ),
                    suffixIcon: IconButton(
                      icon: AppIcon(
                        obscurePsk ? AppIcons.eyeClosed : AppIcons.eye,
                        size: 18,
                        color: c.textSecondary,
                      ),
                      onPressed: () =>
                          setModalState(() => obscurePsk = !obscurePsk),
                    ),
                  ),
                  validator: (v) {
                    if (v != null && v.isNotEmpty && v.length < 8) {
                      return 'Kata sandi minimal 8 karakter';
                    }
                    if (v != null && v.length > 63) {
                      return 'Maksimal 63 karakter';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () async {
                      if (!formKey.currentState!.validate()) return;

                      final newSsid = ssidCtrl.text.trim();
                      final newPsk =
                          pskCtrl.text.isNotEmpty ? pskCtrl.text : wifi.psk;

                      Navigator.pop(ctx);

                      final notifier = ref.read(routerStateProvider.notifier);
                      final success = await notifier.updateWifiConfig(
                        id: wifi.id,
                        band: wifi.band,
                        newSsid: newSsid,
                        newPsk: pskCtrl.text.isNotEmpty ? pskCtrl.text : null,
                      );

                      if (context.mounted) {
                        if (success) {
                          _showQrModal(
                            context,
                            wifi.copyWith(ssid: newSsid, psk: newPsk),
                          );
                        } else {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Gagal menerapkan konfigurasi Wi-Fi. Periksa koneksi ke modem.',
                              ),
                            ),
                          );
                        }
                      }
                    },
                    child: const Text('Simpan & Terapkan'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ).whenComplete(() {
      ssidCtrl.dispose();
      pskCtrl.dispose();
    });
  }

  void _showChannelModal(
    BuildContext context,
    WidgetRef ref,
    WifiConfig? main24,
    WifiConfig? main5,
  ) {
    final c = context.appColors;
    final availableBands = <WifiConfig>[
      ?main24,
      ?main5,
    ];
    if (availableBands.isEmpty) return;

    var selectedWifi = availableBands.first;
    var isAuto = selectedWifi.autoChannel;
    int? selectedCh = int.tryParse(selectedWifi.channel ?? '');

    const channels24 = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13];
    const channels5 = [36, 40, 44, 48, 149, 153, 157, 161, 165];

    AppBottomSheet.show(
      context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final chOptions =
              selectedWifi.band == WifiBand.ghz5 ? channels5 : channels24;
          return Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppBottomSheet.dragHandle(ctx),
                const SizedBox(height: 14),
                Text('Atur Kanal (Channel)', style: AppTheme.headingMediumOf(ctx)),
                const SizedBox(height: 6),
                Text(
                  'Pilih mode Otomatis atau kanal manual untuk mengurangi interferensi sinyal.',
                  style: AppTheme.bodyMediumOf(ctx),
                ),
                const SizedBox(height: 16),
                if (availableBands.length > 1) ...[
                  SegmentedButton<int>(
                    segments: availableBands
                        .map(
                          (b) => ButtonSegment<int>(
                            value: b.id,
                            label: Text(b.band.label),
                          ),
                        )
                        .toList(),
                    selected: {selectedWifi.id},
                    onSelectionChanged: (sel) {
                      final next = availableBands
                          .firstWhere((b) => b.id == sel.first);
                      setModalState(() {
                        selectedWifi = next;
                        isAuto = next.autoChannel;
                        selectedCh = int.tryParse(next.channel ?? '');
                      });
                    },
                  ),
                  const SizedBox(height: 14),
                ],
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Kanal Otomatis (Auto)'),
                  subtitle: Text(
                    isAuto
                        ? 'Router memilih kanal terbaik secara otomatis'
                        : 'Gunakan kanal manual pilihan Anda',
                    style: AppTheme.bodyMediumOf(ctx),
                  ),
                  value: isAuto,
                  onChanged: (v) => setModalState(() {
                    isAuto = v;
                    if (!v && (selectedCh == null || !chOptions.contains(selectedCh))) {
                      selectedCh = chOptions.first;
                    }
                  }),
                ),
                if (!isAuto) ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<int>(
                    initialValue: chOptions.contains(selectedCh)
                        ? selectedCh
                        : chOptions.first,
                    decoration: const InputDecoration(
                      labelText: 'Nomor Kanal',
                    ),
                    items: chOptions
                        .map(
                          (ch) => DropdownMenuItem<int>(
                            value: ch,
                            child: Text('Channel $ch'),
                          ),
                        )
                        .toList(),
                    onChanged: (val) => setModalState(() => selectedCh = val),
                  ),
                ],
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: c.primary,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () async {
                      Navigator.pop(ctx);
                      final ok = await ref
                          .read(routerStateProvider.notifier)
                          .updateWifiChannel(
                            wifi: selectedWifi,
                            autoChannel: isAuto,
                            channel: selectedCh,
                          );
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              ok
                                  ? 'Kanal ${selectedWifi.band.label} berhasil diperbarui.'
                                  : 'Gagal memperbarui kanal Wi-Fi.',
                            ),
                          ),
                        );
                      }
                    },
                    child: const Text('Simpan Kanal'),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showSecurityModal(
    BuildContext context,
    WidgetRef ref,
    WifiConfig primaryWifi,
    WifiConfig? main24,
    WifiConfig? main5,
  ) {
    final c = context.appColors;
    final currentRaw = primaryWifi.securityMode.toUpperCase();
    var selectedMode = currentRaw.contains('WPA3') && currentRaw.contains('WPA2')
        ? '11iandWPA3'
        : (currentRaw.contains('WPA3') ? 'WPA3' : '11i');

    AppBottomSheet.show(
      context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppBottomSheet.dragHandle(ctx),
              const SizedBox(height: 14),
              Text('Keamanan Wi-Fi (Security)', style: AppTheme.headingMediumOf(ctx)),
              const SizedBox(height: 6),
              Text(
                'Terapkan standar enkripsi langsung ke router ${AppConstants.routerModelName}.',
                style: AppTheme.bodyMediumOf(ctx),
              ),
              const SizedBox(height: 14),
              RadioGroup<String>(
                groupValue: selectedMode,
                onChanged: (v) {
                  if (v != null) setModalState(() => selectedMode = v);
                },
                child: Column(
                  children: const [
                    RadioListTile<String>(
                      contentPadding: EdgeInsets.zero,
                      value: '11i',
                      title: Text('WPA2-PSK (AES)'),
                      subtitle: Text('Kompatibel dengan semua perangkat lama & baru'),
                    ),
                    RadioListTile<String>(
                      contentPadding: EdgeInsets.zero,
                      value: '11iandWPA3',
                      title: Text('WPA2 / WPA3 Mixed'),
                      subtitle: Text('Direkomendasikan — keamanan modern tetap kompatibel'),
                    ),
                    RadioListTile<String>(
                      contentPadding: EdgeInsets.zero,
                      value: 'WPA3',
                      title: Text('WPA3-SAE'),
                      subtitle: Text('Keamanan tertinggi untuk perangkat terbaru'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: c.primary,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () async {
                    Navigator.pop(ctx);
                    final notifier = ref.read(routerStateProvider.notifier);
                    final targets = <WifiConfig>[
                      ?main24,
                      ?main5,
                      if (main24 == null && main5 == null) primaryWifi,
                    ];
                    var allOk = true;
                    for (final target in targets) {
                      final ok = await notifier.updateWifiSecurity(
                        wifi: target,
                        securityMode: selectedMode,
                      );
                      if (!ok) allOk = false;
                    }
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            allOk
                                ? 'Mode keamanan Wi-Fi berhasil diterapkan.'
                                : 'Sebagian/seluruh mode keamanan gagal diterapkan.',
                          ),
                        ),
                      );
                    }
                  },
                  child: const Text('Terapkan Keamanan'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
