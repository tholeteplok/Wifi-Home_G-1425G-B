import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import 'app_icon.dart';

/// Kartu status terpusat (Design System Fiberly — Adaptif Mode Siang/Malam).
/// Digunakan di semua screen agar visual konsisten dan tidak ada hardcoded warna/style.
class StatusCard extends StatelessWidget {
  final Widget? leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget? content;
  final VoidCallback? onTap;
  final Color? backgroundColor;
  final BorderSide? border;
  final EdgeInsetsGeometry? margin;
  final EdgeInsetsGeometry? padding;

  const StatusCard({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.content,
    this.onTap,
    this.backgroundColor,
    this.border,
    this.margin,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    final isDark = context.isDarkMode;

    return Container(
      margin: margin ?? const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: BoxDecoration(
        color: backgroundColor ?? c.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.fromBorderSide(
          border ?? BorderSide(color: c.border),
        ),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.03),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Padding(
            padding: padding ?? const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    if (leading != null) ...[
                      leading!,
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: c.textPrimary,
                            ),
                          ),
                          if (subtitle != null) ...[
                            const SizedBox(height: 2),
                            Text(
                              subtitle!,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: c.textSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    ?trailing,
                  ],
                ),
                if (content != null) ...[
                  const SizedBox(height: 12),
                  content!,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Kartu status yang dapat diperluas (expandable) secara terpusat.
class ExpandableStatusCard extends StatefulWidget {
  final Widget? leading;
  final String title;
  final String? subtitle;
  final Widget? badge;
  final Widget expandedChild;
  final bool initiallyExpanded;
  final EdgeInsetsGeometry? margin;

  const ExpandableStatusCard({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.badge,
    required this.expandedChild,
    this.initiallyExpanded = false,
    this.margin,
  });

  @override
  State<ExpandableStatusCard> createState() => _ExpandableStatusCardState();
}

class _ExpandableStatusCardState extends State<ExpandableStatusCard> {
  late bool _isExpanded;

  @override
  void initState() {
    super.initState();
    _isExpanded = widget.initiallyExpanded;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;

    return StatusCard(
      margin: widget.margin,
      leading: widget.leading,
      title: widget.title,
      subtitle: widget.subtitle,
      onTap: () => setState(() => _isExpanded = !_isExpanded),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.badge != null) ...[
            widget.badge!,
            const SizedBox(width: 6),
          ],
          AnimatedRotation(
            turns: _isExpanded ? 0.25 : 0,
            duration: const Duration(milliseconds: 200),
            child: AppIcon(
              AppIcons.chevronRight,
              size: 18,
              color: c.textSecondary,
            ),
          ),
        ],
      ),
      content: _isExpanded ? widget.expandedChild : null,
    );
  }
}

/// Lencana status pill terpusat (`Online`, `Bedtime`, `Dijeda`, `Optik Baik`, dsb.).
class StatusBadge extends StatelessWidget {
  final String label;
  final Color color;
  final String? iconName;

  const StatusBadge({
    super.key,
    required this.label,
    required this.color,
    this.iconName,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: context.isDarkMode ? 0.2 : 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (iconName != null) ...[
            AppIcon(iconName!, size: 13, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// Banner error terpusat yang adaptif terhadap Mode Siang/Malam.
class AppErrorBanner extends StatelessWidget {
  final String message;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onDismiss;

  const AppErrorBanner({
    super.key,
    required this.message,
    this.margin,
    this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    return Container(
      margin: margin ?? const EdgeInsets.fromLTRB(16, 4, 16, 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.danger.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.danger.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          AppIcon(AppIcons.error, color: c.danger, size: 19),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: c.danger, fontSize: 13),
            ),
          ),
          if (onDismiss != null) ...[
            const SizedBox(width: 6),
            IconButton(
              onPressed: onDismiss,
              tooltip: 'Tutup',
              icon: AppIcon(AppIcons.close, color: c.danger, size: 17),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              visualDensity: VisualDensity.compact,
            ),
          ],
        ],
      ),
    );
  }
}

/// Segmented tab switcher terpusat untuk konsistensi antar-screen.
class AppSegmentTabs extends StatelessWidget {
  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final EdgeInsetsGeometry? padding;

  const AppSegmentTabs({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onSelected,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    final isDark = context.isDarkMode;

    return Padding(
      padding: padding ?? const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: c.surfaceVariant,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: c.border),
        ),
        child: Row(
          children: List.generate(labels.length, (i) {
            final isSelected = i == selectedIndex;
            return Expanded(
              child: GestureDetector(
                onTap: () => onSelected(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  decoration: BoxDecoration(
                    color: isSelected ? c.surface : Colors.transparent,
                    borderRadius: BorderRadius.circular(11),
                    boxShadow: isSelected && !isDark
                        ? [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.05),
                              blurRadius: 4,
                              offset: const Offset(0, 1),
                            ),
                          ]
                        : null,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    labels[i],
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight:
                          isSelected ? FontWeight.w700 : FontWeight.w500,
                      color: isSelected ? c.primary : c.textSecondary,
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }
}

/// Baris status ramping terpusat (titik warna + teks ringkas + opsional badge/tautan).
/// Dipakai saat status normal agar tidak memakan ruang kartu besar.
class AppCompactStatusStrip extends StatelessWidget {
  final Color dotColor;
  final String text;
  final String? badgeLabel;
  final Color? badgeColor;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? margin;

  const AppCompactStatusStrip({
    super.key,
    required this.dotColor,
    required this.text,
    this.badgeLabel,
    this.badgeColor,
    this.onTap,
    this.margin,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: dotColor,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: c.textPrimary,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (badgeLabel != null) ...[
            const SizedBox(width: 8),
            StatusBadge(label: badgeLabel!, color: badgeColor ?? dotColor),
          ],
          if (onTap != null) ...[
            const SizedBox(width: 4),
            AppIcon(AppIcons.chevronRight, size: 16, color: c.textSecondary),
          ],
        ],
      ),
    );

    return Container(
      margin: margin ?? const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.border),
      ),
      child: onTap != null
          ? Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(14),
                child: content,
              ),
            )
          : content,
    );
  }
}
