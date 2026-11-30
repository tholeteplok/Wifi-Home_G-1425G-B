import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_theme.dart';
import '../data/parental_provider.dart';
import '../data/router_provider.dart';
import '../features/parental/service_schedule_screen.dart';
import '../features/parental/web_activity_screen.dart';
import '../models/device.dart';
import 'app_icon.dart';
import 'confirm_dialog.dart';

/// Lembar detail & aksi perangkat terpusat yang dipakai bersama oleh
/// tab Beranda ("Online Sekarang") dan tab Perangkat.
class DeviceDetailSheet {
  DeviceDetailSheet._();

  static void show(
    BuildContext context,
    WidgetRef ref, {
    required Device device,
    required bool isPaused,
    String? bedtimeEndTime,
  }) {
    final initialParentalState =
        ProviderScope.containerOf(context, listen: false)
            .read(parentalStateProvider);
    final resolvedGroupLabel = initialParentalState.resolvedGroupLabel(device);

    AppBottomSheet.show(
      context,
      builder: (ctx) {
        final c = ctx.appColors;
        return Padding(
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
                          style: AppTheme.headingLargeOf(ctx)
                              .copyWith(fontSize: 20),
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
                      showRenameDialog(context, ref, device);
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
              _buildDetailRow(ctx, 'Grup Parental', resolvedGroupLabel),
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
                        builder: (_) =>
                            WebActivityScreen(initialDevice: device),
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
                        _showMoveGroupDialog(context, device);
                      },
                      icon: AppIcon(
                        AppIcons.userPlus,
                        size: 17,
                        color: c.textPrimary,
                      ),
                      label: const Text('Pindah Grup'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _runRouterAction(
                          context,
                          busyMessage: isPaused
                              ? 'Melanjutkan akses ${device.displayName}...'
                              : 'Menjeda akses ${device.displayName}...',
                          action: (container) => container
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
        );
      },
    );
  }

  static void showRenameDialog(
    BuildContext context,
    WidgetRef ref,
    Device device,
  ) {
    final controller = TextEditingController(text: device.displayName);
    final container = ProviderScope.containerOf(context, listen: false);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Ganti Nama Perangkat',
          style: AppTheme.headingMediumOf(ctx),
        ),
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
                container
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

  /// Jalankan aksi ke router dengan umpan balik jujur: pesan sibuk, lalu hasil
  /// terverifikasi (sukses) atau alasan kegagalan dari router.
  static Future<void> _runRouterAction(
    BuildContext context, {
    required String busyMessage,
    required Future<bool> Function(ProviderContainer container) action,
    required String successMessage,
    required String failureFallback,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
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

    final ok = await action(container);
    if (!context.mounted) return;
    final error = container.read(parentalStateProvider).errorMessage;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(ok ? successMessage : (error ?? failureFallback)),
        ),
      );
    // Sinkronkan daftar perangkat dengan kondisi router terbaru
    if (ok) {
      await container.read(routerStateProvider.notifier).refresh(isSilent: true);
    }
  }

  static void _showMoveGroupDialog(BuildContext context, Device device) {
    final container = ProviderScope.containerOf(context, listen: false);
    final parentalState = container.read(parentalStateProvider);
    final currentGroupOid = parentalState.resolvedGroupOid(device);
    final selectableGroups = parentalState.groups
        .where((g) => g.name.toLowerCase() != 'paused')
        .toList();
    final List<Map<String, dynamic>> options = selectableGroups.isNotEmpty
        ? selectableGroups
            .map((g) => {'oid': g.oid, 'name': g.displayName})
            .toList()
        : [
            {'oid': 1, 'name': 'Rumah'},
            {'oid': 2, 'name': 'Anak'},
          ];

    showDialog(
      context: context,
      builder: (ctx) {
        final c = ctx.appColors;
        return AlertDialog(
          title: Text(
            'Pindah Grup Parental',
            style: AppTheme.headingMediumOf(ctx),
          ),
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
                final isCurrent = currentGroupOid == oid;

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
                      context,
                      busyMessage: 'Memindahkan ke grup $name...',
                      action: (cContainer) async {
                        final ok = await cContainer
                            .read(parentalStateProvider.notifier)
                            .moveDeviceByMac(mac: device.mac, toGroupOid: oid);
                        // Simpan lokal hanya jika router benar-benar menerapkan
                        if (ok) {
                          await cContainer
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
        );
      },
    );
  }

  static Widget _buildDetailRow(
    BuildContext context,
    String label,
    String value,
  ) {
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
}
