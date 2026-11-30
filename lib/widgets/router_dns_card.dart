import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants/app_constants.dart';
import '../core/theme/app_theme.dart';
import '../data/parental_provider.dart';
import 'app_icon.dart';
import 'confirm_dialog.dart';
import 'status_card.dart';

/// Kartu terpusat untuk memeriksa dan mengunci DNS DHCP Router Nokia ke AdGuard Home.
/// Rumah utamanya berada di Hub -> Diagnostik, dan dapat dibuka sebagai modal dari
/// strip status ringkas di Pantau Web & Aplikasi.
class RouterDnsCard extends ConsumerWidget {
  const RouterDnsCard({super.key});

  static void showSheet(BuildContext context) {
    AppBottomSheet.show(
      context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(0, 16, 0, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppBottomSheet.dragHandle(ctx),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                'Pengaturan DNS Router',
                style: AppTheme.headingMediumOf(ctx),
              ),
            ),
            const SizedBox(height: 8),
            const RouterDnsCard(),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.appColors;
    final state = ref.watch(parentalStateProvider);
    final notifier = ref.read(parentalStateProvider.notifier);

    final isAdGuardDns = state.isRouterDnsPointingToAdGuard;
    final currentDns = state.routerPrimaryDns ?? AppConstants.defaultRouterIp;
    final secDns = state.routerSecondaryDns ?? '--';
    final isSealed = isAdGuardDns &&
        state.routerSecondaryDns == AppConstants.companionLanHost;

    return StatusCard(
      backgroundColor: isSealed
          ? c.primary.withValues(alpha: 0.08)
          : c.warning.withValues(alpha: 0.08),
      border: BorderSide(
        color: isSealed
            ? c.primary.withValues(alpha: 0.28)
            : c.warning.withValues(alpha: 0.35),
      ),
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: (isSealed ? c.primary : c.warning).withValues(alpha: 0.14),
          shape: BoxShape.circle,
        ),
        child: AppIcon(
          AppIcons.router,
          color: isSealed ? c.primary : c.warning,
          size: 20,
        ),
      ),
      title: isSealed
          ? 'Sensor DNS Router Kedap ($currentDns)'
          : (isAdGuardDns
              ? 'Secondary DNS Masih Bocor ($currentDns / $secDns)'
              : 'DNS Router Belum Diarahkan ke AdGuard ($currentDns)'),
      subtitle: isSealed
          ? 'Primary & Secondary DNS terkunci ke ${AppConstants.companionLanHost}. Matikan & nyalakan ulang Wi-Fi HP jika baru diaktifkan.'
          : (isAdGuardDns
              ? 'Kunci Secondary DNS ke ${AppConstants.companionLanHost} agar Android/Windows tidak membypass blokir.'
              : 'Arahkan Primary & Secondary DNS router ke ${AppConstants.companionLanHost} agar pantauan & blokir URL bekerja penuh.${state.routerDnsLockedByIsp ? " (Catatan: akun userAdmin dibatasi ISP — jika gagal, atur via superadmin/AdGuard DHCP.)" : ""}'),
      trailing: isSealed
          ? TextButton(
              onPressed: () async {
                final container =
                    ProviderScope.containerOf(context, listen: false);
                final messenger = ScaffoldMessenger.of(context);
                bool allowReboot = false;
                if (state.routerDnsRequiresReboot) {
                  final confirmed = await ConfirmDialog.show(
                    context,
                    title: 'Router Perlu Restart',
                    message:
                        'Firmware ${AppConstants.routerModelName} memerlukan restart router (±1–2 menit) agar perubahan DNS DHCP aktif. Lanjutkan?',
                    confirmLabel: 'Lanjutkan & Restart',
                    isDestructive: false,
                  );
                  if (!confirmed || !context.mounted) return;
                  allowReboot = true;
                }
                final ok = await notifier.configureRouterAdGuardDns(
                  enable: false,
                  allowReboot: allowReboot,
                );
                if (!context.mounted) return;
                messenger.showSnackBar(
                  SnackBar(
                    content: Text(
                      ok
                          ? 'DNS router dikembalikan ke default (${AppConstants.defaultRouterIp}).'
                          : (container
                                  .read(parentalStateProvider)
                                  .errorMessage ??
                              'Gagal mengembalikan DNS router.'),
                    ),
                  ),
                );
              },
              child: const Text('Default'),
            )
          : ElevatedButton(
              onPressed: () async {
                final container =
                    ProviderScope.containerOf(context, listen: false);
                final messenger = ScaffoldMessenger.of(context);
                bool allowReboot = false;
                if (state.routerDnsRequiresReboot) {
                  final confirmed = await ConfirmDialog.show(
                    context,
                    title: 'Router Perlu Restart',
                    message:
                        'Firmware ${AppConstants.routerModelName} memerlukan restart router (±1–2 menit) agar perubahan DNS DHCP aktif. Lanjutkan?',
                    confirmLabel: 'Lanjutkan & Restart',
                    isDestructive: false,
                  );
                  if (!confirmed || !context.mounted) return;
                  allowReboot = true;
                }
                messenger
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    const SnackBar(
                      content: Text('Mengatur DNS router ke AdGuard Home...'),
                    ),
                  );
                final ok = await notifier.configureRouterAdGuardDns(
                  enable: true,
                  allowReboot: allowReboot,
                );
                if (!context.mounted) return;
                messenger
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(
                      content: Text(
                        ok
                            ? 'DNS router dikunci ke ${AppConstants.companionLanHost}. Matikan & nyalakan ulang Wi-Fi HP.'
                            : (container
                                    .read(parentalStateProvider)
                                    .errorMessage ??
                                'Gagal mengatur DNS router.'),
                      ),
                    ),
                  );
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: c.warning,
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 34),
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              child: Text(isAdGuardDns ? 'Kunci DNS' : 'Aktifkan'),
            ),
    );
  }
}
