import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/theme_provider.dart';
import '../../data/router_provider.dart';
import '../../widgets/action_button.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_top_bar.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/device_tile.dart';
import '../../widgets/status_card.dart';
import '../auth/login_screen.dart';

/// Halaman Pengaturan terpisah dari Hub (Tema Aplikasi, Spesifikasi Router, Akun).
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.appColors;
    final routerState = ref.watch(routerStateProvider);
    final router = routerState.routerStatus;
    final themeMode = ref.watch(themeModeProvider);

    return Scaffold(
      backgroundColor: c.background,
      appBar: AppTopBar(
        title: 'Pengaturan',
        subtitle: router.modelName ?? AppConstants.routerModelName,
        showThemeToggle: false,
      ),
      body: ListView(
        padding: const EdgeInsets.only(top: 6, bottom: 32),
        children: [
          const SectionHeader(title: 'Tampilan'),
          StatusCard(
            leading: _iconBadge(
              context.isDarkMode ? AppIcons.moon : AppIcons.sun,
              c.primary,
            ),
            title: 'Tema Aplikasi',
            subtitle: 'Pilih tampilan Siang, Malam, atau ikuti sistem ponsel',
            content: Row(
              children: [
                _buildThemeOptionChip(
                  context,
                  ref,
                  'Sistem',
                  ThemeMode.system,
                  themeMode,
                ),
                const SizedBox(width: 8),
                _buildThemeOptionChip(
                  context,
                  ref,
                  'Siang',
                  ThemeMode.light,
                  themeMode,
                ),
                const SizedBox(width: 8),
                _buildThemeOptionChip(
                  context,
                  ref,
                  'Malam',
                  ThemeMode.dark,
                  themeMode,
                ),
              ],
            ),
          ),

          const SectionHeader(title: 'Perangkat & Firmware'),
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
                _specRow(
                  context,
                  'Hardware Ver',
                  router.hardwareVersion ?? '--',
                ),
                _specRow(context, 'Firmware', router.firmwareVersion ?? '--'),
                _specRow(
                  context,
                  'Serial Number',
                  router.serialNumber ?? '--',
                ),
              ],
            ),
          ),

          const SectionHeader(title: 'Akun Router'),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: ActionButton(
              iconName: AppIcons.logout,
              label: 'Keluar dari Router',
              subtitle: 'Hapus kredensial tersimpan di perangkat ini',
              color: c.danger,
              onTap: () => _handleLogout(context, ref),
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
    WidgetRef ref,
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
        onSelected: (_) =>
            ref.read(themeModeProvider.notifier).setThemeMode(mode),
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

  Future<void> _handleLogout(BuildContext context, WidgetRef ref) async {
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
