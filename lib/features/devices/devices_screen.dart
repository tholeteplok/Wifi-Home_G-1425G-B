import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../data/parental_provider.dart';
import '../../data/router_provider.dart';
import '../../models/device.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_top_bar.dart';
import '../../widgets/device_detail_sheet.dart';
import '../../widgets/device_tile.dart';
import '../../widgets/status_card.dart';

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
        onTap: () => DeviceDetailSheet.show(
          context,
          ref,
          device: dev,
          isPaused: isPaused,
          bedtimeEndTime: bedtimeEnd,
        ),
        onMoreTap: () => DeviceDetailSheet.showRenameDialog(context, ref, dev),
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
}

class _DeviceSection {
  final String title;
  final List<Device> devices;

  const _DeviceSection({required this.title, required this.devices});
}
