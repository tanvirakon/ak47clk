// lib/ui/components/app_card.dart
// Card, section header and list row: the building blocks of every list-like screen.
import 'package:flutter/material.dart';
import '../app_colors.dart';
import '../tokens.dart';

/// Rounded surface card. Tappable when [onTap] / [onLongPress] is given.
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap, onLongPress;
  final Color? color;
  final BorderRadius borderRadius;

  /// Draw a hairline border (helps cards read on the ink background).
  final bool outlined;

  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(Space.l),
    this.onTap,
    this.onLongPress,
    this.color,
    this.borderRadius = Radii.card,
    this.outlined = true,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Material(
      color: color ?? c.surface,
      shape: RoundedRectangleBorder(
        borderRadius: borderRadius,
        side: outlined ? BorderSide(color: c.outline) : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// Section title above a group of cards / rows, with an optional line under it and a trailing action.
class SectionHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  const SectionHeader(
    this.title, {
    super.key,
    this.subtitle,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(4, Space.xl, 4, Space.s),
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title.toUpperCase(), style: AppType.caps(c.dim)),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!, style: AppType.sub.copyWith(color: c.faint)),
                ],
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// One row: icon, title + subtitle, trailing widget (switch, value, chevron).
class ListRow extends StatelessWidget {
  final IconData? icon;
  final Color? iconColor;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool enabled;

  /// Show a chevron when tappable and no [trailing] is given.
  final bool chevron;

  const ListRow({
    super.key,
    this.icon,
    this.iconColor,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.enabled = true,
    this.chevron = true,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final trail = trailing ?? (onTap != null && chevron ? Icon(Icons.chevron_right_rounded, color: c.faint) : null);
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: InkWell(
        onTap: enabled ? onTap : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.m),
            child: Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 22, color: iconColor ?? Theme.of(context).colorScheme.primary),
                  const SizedBox(width: Space.l),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(title, style: AppType.body.copyWith(color: c.text)),
                      if (subtitle != null && subtitle!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(subtitle!, style: AppType.sub.copyWith(color: c.dim)),
                      ],
                    ],
                  ),
                ),
                if (trail != null) ...[const SizedBox(width: Space.m), trail],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Several [ListRow]s in one card, split by hairlines.
class RowGroup extends StatelessWidget {
  final List<Widget> children;
  const RowGroup({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final rows = children.where((w) => w is! SizedBox || (w.height ?? 1) > 0).toList();
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, indent: Space.l, endIndent: Space.l, color: c.outline),
            rows[i],
          ],
        ],
      ),
    );
  }
}
