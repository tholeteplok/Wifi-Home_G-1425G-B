import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../data/parental_provider.dart';
import '../../data/router_provider.dart';
import '../../models/device.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_top_bar.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/device_tile.dart';
import '../../widgets/status_card.dart';
import '../parental/service_schedule_screen.dart';
import '../parental/web_activity_screen.dart';

enum DeviceGroupingMode {
  byGroup,
  byBand,
}

enum DeviceStatusFilter {
  all,
  active,
  offline,
}

/// Screen Daftar Perangkat Terhubung bergaya Fiberly (Tab 2).
/// Mendukung pengelompokan per Grup Profil atau per Pita Koneksi,
/// pencarian cepat, ganti nama lokal, pindah grup, dan jeda perangkat.
class DevicesScreen extends ConsumerStatefulWidget {
  const DevicesScreen({super.key});

  @override
  ConsumerState<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends ConsumerState<DevicesScreen> {
  String _searchQuery = '';
  DeviceGroupingMode _groupingMode = DeviceGroupingMode.byGroup;
  DeviceStatusFilter _statusFilter = DeviceStatusFilter.all;

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    final state = ref.watch(routerStateProvider);
    final notifier = ref.read(routerStateProvider.notifier);
    final parentalState = ref.watch(parentalStateProvider);

    // Kumpulkan MAC perangkat yang berada di grup terjeda (AccessInternet == 0)
    // atau sedang dalam jendela waktu Bedtime aktif
    final pausedMacs = <String>{};
    final bedtimeUntilByMac = <String, String>{};
    for (final g in parentalState.groups) {
      if (g.isPaused) {
        pausedMacs.addAll(g.deviceMacs.map((m) => m.toLowerCase()));
      } else if (g.isInBedtimeNow() && g.sleepSchedule != null) {
        for (final m in g.deviceMacs) {
          bedtimeUntilByMac[m.toLowerCase()] = g.sleepSchedule!.endTime;
        }
      }
    }

    // Filter daftar perangkat
    final filteredDevices = state.devices.where((d) {
      if (_statusFilter == DeviceStatusFilter.active && !d.isActive) {
        return false;
      }
      if (_statusFilter == DeviceStatusFilter.offline && d.isActive) {
        return false;
      }
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final matchesName = d.displayName.toLowerCase().contains(q);
        final matchesIp = (d.ip ?? '').toLowerCase().contains(q);
        final matchesMac = d.mac.toLowerCase().contains(q);
        return matchesName || matchesIp || matchesMac;
      }
      return true;
    }).toList();

    final sections = _buildSections(filteredDevices, parentalState);

    DeviceTile buildTile(Device dev) {
      final macLower = dev.mac.toLowerCase();
      final isPaused = pausedMacs.contains(macLower);
      final bedtimeEnd = bedtimeUntilByMac[macLower];
      return DeviceTile(
        device: dev,
        isPaused: isPaused,
        bedtimeEndTime: bedtimeEnd,
        onTap: () => _showDeviceDetails(
          dev,
          isPaused: isPaused,
          bedtimeEndTime: bedtimeEnd,
        ),
        onMoreTap: () => _showRenameDialog(dev),
      );
    }

    return Scaffold(
      backgroundColor: c.background,
      appBar: AppTopBar(
        title: 'Perangkat',
        subtitle: '${state.activeDeviceCount} online dari ${state.devices.length} tercatat',
        isLoading: state.isLoading,
        onRefresh: () async {
          await notifier.refresh();
          await ref.read(parentalStateProvider.notifier).refresh();
        },
      ),
      body: Column(
        children: [
          if (state.errorMessage != null)
            AppErrorBanner(
              message: state.errorMessage!,
              onDismiss: notifier.clearError,
            ),

          // Search Bar
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            child: TextField(
              decoration: InputDecoration(
                hintText: 'Cari nama perangkat, IP, atau MAC...',
                prefixIcon: Padding(
                  padding: const EdgeInsets.all(12),
                  child: AppIcon(AppIcons.search, size: 18, color: c.textSecondary),
                ),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: AppIcon(AppIcons.close, size: 18, color: c.textSecondary),
                        onPressed: () => setState(() => _searchQuery = ''),
                      )
                    : null,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              ),
              onChanged: (val) => setState(() => _searchQuery = val),
            ),
          ),

          // Segmented Switcher (Grup Profil vs Pita Koneksi)
          AppSegmentTabs(
            labels: const ['Per Grup Profil', 'Per Pita Koneksi'],
            selectedIndex: _groupingMode == DeviceGroupingMode.byGroup ? 0 : 1,
            onSelected: (idx) => setState(
              () => _groupingMode = idx == 0
                  ? DeviceGroupingMode.byGroup
                  : DeviceGroupingMode.byBand,
            ),
          ),

          // Status Filter Chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
            child: Row(
              children: [
                _buildStatusChip('Semua (${state.devices.length})', DeviceStatusFilter.all),
                const SizedBox(width: 8),
                _buildStatusChip('Online (${state.activeDeviceCount})', DeviceStatusFilter.active),
                const SizedBox(width: 8),
                _buildStatusChip(
                  'Offline (${state.devices.length - state.activeDeviceCount})',
                  DeviceStatusFilter.offline,
                ),
              ],
            ),
          ),

          // Daftar Seksi Perangkat
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => notifier.refresh(),
              color: c.primary,
              child: filteredDevices.isEmpty
                  ? ListView(
                      children: [
                        const SizedBox(height: 80),
                        Center(
                          child: Column(
                            children: [
                              AppIcon(
                                AppIcons.devices,
                                size: 48,
                                color: c.textDisabled,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                state.isLoading
                                    ? 'Memuat daftar perangkat...'
                                    : 'Tidak ada perangkat ditemukan',
                                style: AppTheme.bodyMediumOf(context),
                              ),
                            ],
                          ),
                        ),
                      ],
                    )
                  : ListView(
                      padding: const EdgeInsets.only(bottom: 28),
                      children: [
                        for (final sec in sections) ...[
                          SectionHeader(
                            title: '${sec.title} (${sec.devices.length})',
                          ),
                          ...sec.devices.map(buildTile),
                        ],
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }

  List<_DeviceSection> _buildSections(
    List<Device> devices,
    ParentalDashboardState parentalState,
  ) {
    final map = <String, List<Device>>{};

    if (_groupingMode == DeviceGroupingMode.byGroup) {
      // Gunakan urutan grup parental dari router jika tersedia
      final groupNameByMac = <String, String>{};
      for (final g in parentalState.groups) {
        for (final mac in g.deviceMacs) {
          groupNameByMac[mac.toLowerCase()] = g.displayName;
        }
      }

      for (final dev in devices) {
        final key =
            groupNameByMac[dev.mac.toLowerCase()] ?? dev.groupLabel;
        map.putIfAbsent(key, () => []).add(dev);
      }
    } else {
      for (final dev in devices) {
        final key = switch (dev.band) {
          DeviceBand.wifi5ghz => 'Wi-Fi 5 GHz',
          DeviceBand.wifi24ghz => 'Wi-Fi 2.4 GHz',
          DeviceBand.wired => 'Ethernet (Kabel LAN)',
          DeviceBand.unknown => 'Lainnya',
        };
        map.putIfAbsent(key, () => []).add(dev);
      }
    }

    return map.entries
        .map((e) => _DeviceSection(title: e.key, devices: e.value))
        .toList();
  }

  Widget _buildStatusChip(String label, DeviceStatusFilter filter) {
    final c = context.appColors;
    final isSelected = _statusFilter == filter;
    return FilterChip(
      label: Text(label),
      selected: isSelected,
      showCheckmark: false,
      onSelected: (_) => setState(() => _statusFilter = filter),
      selectedColor: c.primary.withValues(alpha: 0.14),
      side: BorderSide(
        color: isSelected ? c.primary.withValues(alpha: 0.4) : c.border,
      ),
      labelStyle: TextStyle(
        color: isSelected ? c.primary : c.textSecondary,
        fontSize: 12,
        fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
      ),
    );
  }

  void _showDeviceDetails(
    Device device, {
    required bool isPaused,
    String? bedtimeEndTime,
  }) {
    final c = context.appColors;
    AppBottomSheet.show(
      context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppBottomSheet.dragHandle(ctx),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        device.displayName,
                        style: AppTheme.headingLargeOf(ctx).copyWith(fontSize: 20),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${device.band.label} • ${device.ip ?? "--"}',
                        style: AppTheme.bodySmallOf(ctx),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: AppIcon(AppIcons.edit, size: 20, color: c.textPrimary),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _showRenameDialog(device);
                  },
                  tooltip: 'Ganti nama',
                ),
              ],
            ),
            const SizedBox(height: 16),
            _buildDetailRow(ctx, 'Alamat IP', device.ip ?? '--'),
            _buildDetailRow(ctx, 'Alamat MAC', device.mac.toUpperCase()),
            _buildDetailRow(ctx, 'Koneksi', device.band.label),
            _buildDetailRow(
              ctx,
              'Status',
              isPaused
                  ? 'Dijeda'
                  : (bedtimeEndTime != null
                      ? 'Dijeda otomatis (Bedtime s/d $bedtimeEndTime)'
                      : (device.isActive ? 'Online' : 'Offline')),
            ),
            _buildDetailRow(ctx, 'Grup Parental', device.groupLabel),
            if (device.hostname != null)
              _buildDetailRow(ctx, 'Hostname Bawaan', device.hostname!),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => WebActivityScreen(initialDevice: device),
                    ),
                  );
                },
                icon: AppIcon(AppIcons.globe, size: 17, color: c.primary),
                label: const Text('Pantau Web & Aplikasi Perangkat Ini'),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          ServiceScheduleScreen(initialDevice: device),
                    ),
                  );
                },
                icon: AppIcon(AppIcons.clock, size: 17, color: c.purple),
                label: const Text('Jadwal Blokir Aplikasi'),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _showMoveGroupDialog(device);
                    },
                    icon: AppIcon(AppIcons.userPlus, size: 17, color: c.textPrimary),
                    label: const Text('Pindah Grup'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _runRouterAction(
                        busyMessage: isPaused
                            ? 'Melanjutkan akses ${device.displayName}...'
                            : 'Menjeda akses ${device.displayName}...',
                        action: () => ref
                            .read(parentalStateProvider.notifier)
                            .toggleDevicePause(device.mac, !isPaused),
                        successMessage:
                            'Akses internet ${device.displayName} ${!isPaused ? "dijeda" : "dilanjutkan"}.',
                        failureFallback:
                            'Gagal mengubah status internet perangkat.',
                      );
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: isPaused ? c.success : c.warning,
                    ),
                    icon: AppIcon(
                      isPaused ? AppIcons.play : AppIcons.pause,
                      size: 17,
                      color: Colors.white,
                    ),
                    label: Text(isPaused ? 'Lanjutkan' : 'Jeda Akses'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Jalankan aksi ke router dengan umpan balik jujur: pesan sibuk, lalu hasil
  /// terverifikasi (sukses) atau alasan kegagalan dari router.
  Future<void> _runRouterAction({
    required String busyMessage,
    required Future<bool> Function() action,
    required String successMessage,
    required String failureFallback,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 30),
          content: Row(
            children: [
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 12),
              Expanded(child: Text(busyMessage)),
            ],
          ),
        ),
      );

    final ok = await action();
    if (!mounted) return;
    final error = ref.read(parentalStateProvider).errorMessage;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(ok ? successMessage : (error ?? failureFallback))),
      );
    // Sinkronkan daftar perangkat dengan kondisi router terbaru
    if (ok) {
      await ref.read(routerStateProvider.notifier).refresh(isSilent: true);
    }
  }

  void _showMoveGroupDialog(Device device) {
    final c = context.appColors;
    final parentalState = ref.read(parentalStateProvider);
    final List<Map<String, dynamic>> options = parentalState.groups.isNotEmpty
        ? parentalState.groups
            .map((g) => {'oid': g.oid, 'name': g.displayName})
            .toList()
        : [
            {'oid': 1, 'name': 'Rumah'},
            {'oid': 2, 'name': 'Anak'},
          ];

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Pindah Grup Parental', style: AppTheme.headingMediumOf(ctx)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Pilih grup untuk "${device.displayName}":',
              style: AppTheme.bodyMediumOf(ctx),
            ),
            const SizedBox(height: 12),
            ...options.map((opt) {
              final oid = opt['oid'] as int;
              final name = opt['name'] as String;
              final isCurrent = device.groupId == oid;

              return ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                title: Text(
                  name,
                  style: AppTheme.bodyMediumOf(ctx).copyWith(
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                  ),
                ),
                trailing: isCurrent
                    ? AppIcon(AppIcons.check, color: c.primary, size: 20)
                    : null,
                onTap: () {
                  Navigator.pop(ctx);
                  _runRouterAction(
                    busyMessage: 'Memindahkan ke grup $name...',
                    action: () async {
                      final ok = await ref
                          .read(parentalStateProvider.notifier)
                          .moveDeviceByMac(mac: device.mac, toGroupOid: oid);
                      // Simpan lokal hanya jika router benar-benar menerapkan
                      if (ok) {
                        await ref
                            .read(routerStateProvider.notifier)
                            .setDeviceGroup(device.mac, oid);
                      }
                      return ok;
                    },
                    successMessage: 'Perangkat dipindahkan ke grup $name',
                    failureFallback:
                        'Gagal memindahkan perangkat. Pastikan router terjangkau.',
                  );
                },
              );
            }),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailRow(BuildContext context, String label, String value) {
    final c = context.appColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: AppTheme.bodyMediumOf(context)),
          Text(
            value,
            style: AppTheme.bodyMediumOf(context).copyWith(
              fontWeight: FontWeight.w600,
              color: c.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  void _showRenameDialog(Device device) {
    final controller = TextEditingController(text: device.displayName);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Ganti Nama Perangkat', style: AppTheme.headingMediumOf(ctx)),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Nama Perangkat',
            hintText: 'Mis. HP Ayah, TV Ruang Tamu',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () {
              final newName = controller.text.trim();
              if (newName.isNotEmpty) {
                ref
                    .read(routerStateProvider.notifier)
                    .setDeviceFriendlyName(device.mac, newName);
              }
              Navigator.pop(ctx);
            },
            child: const Text('Simpan'),
          ),
        ],
      ),
    ).whenComplete(controller.dispose);
  }
}

class _DeviceSection {
  final String title;
  final List<Device> devices;

  const _DeviceSection({required this.title, required this.devices});
}
