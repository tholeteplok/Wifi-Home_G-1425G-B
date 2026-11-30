import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_theme.dart';
import '../core/theme/theme_provider.dart';
import 'app_icon.dart';

/// AppBar terpusat untuk seluruh halaman utama Home Wi-Fi.
/// Mendukung judul, subjudul opsional, indikator refresh, pergantian tema Siang/Malam,
/// dan tombol aksi tambahan secara seragam.
class AppTopBar extends ConsumerWidget implements PreferredSizeWidget {
  final String title;
  final String? subtitle;
  final bool isLoading;
  final VoidCallback? onRefresh;
  final bool showThemeToggle;
  final bool showBrandIcon;
  final List<Widget>? extraActions;

  const AppTopBar({
    super.key,
    required this.title,
    this.subtitle,
    this.isLoading = false,
    this.onRefresh,
    this.showThemeToggle = true,
    this.showBrandIcon = false,
    this.extraActions,
  });

  @override
  Size get preferredSize => Size.fromHeight(subtitle != null ? 64 : kToolbarHeight);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.appColors;
    final isDark = context.isDarkMode;

    return AppBar(
      backgroundColor: c.background,
      elevation: 0,
      titleSpacing: ModalRoute.of(context)?.canPop == true ? 0 : 20,
      title: Row(
        children: [
          if (showBrandIcon) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.asset(
                'assets/icons/home_icon.webp',
                width: 34,
                height: 34,
                fit: BoxFit.cover,
              ),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (subtitle != null) ...[
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 1),
                ],
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                    letterSpacing: -0.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        ...?extraActions,
        if (showThemeToggle)
          AppTopBarActionButton(
            tooltip: isDark ? 'Beralih ke Mode Siang' : 'Beralih ke Mode Malam',
            onTap: () {
              final brightness = MediaQuery.platformBrightnessOf(context);
              ref.read(themeModeProvider.notifier).toggleLightDark(brightness);
            },
            child: AppIcon(
              isDark ? AppIcons.sun : AppIcons.moon,
              size: 20,
              color: isDark ? c.warning : c.textSecondary,
            ),
          ),
        if (onRefresh != null)
          AppTopBarActionButton(
            tooltip: 'Segarkan data',
            onTap: isLoading ? null : onRefresh,
            child: isLoading
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: c.primary,
                    ),
                  )
                : AppIcon(
                    AppIcons.refresh,
                    size: 20,
                    color: c.textPrimary,
                  ),
          ),
        const SizedBox(width: 12),
      ],
    );
  }
}

/// Tombol ikon terpusat untuk action di [AppTopBar].
class AppTopBarActionButton extends StatelessWidget {
  final String tooltip;
  final VoidCallback? onTap;
  final Widget child;

  const AppTopBarActionButton({
    super.key,
    required this.tooltip,
    required this.onTap,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: c.surface,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: c.border),
              ),
              alignment: Alignment.center,
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
