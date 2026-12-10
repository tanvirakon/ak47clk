// lib/ui/components/sheets.dart
// One bottom-sheet style for the whole app: drag handle, optional title + subtitle, scrollable body.
import 'package:flutter/material.dart';
import '../app_colors.dart';
import '../tokens.dart';

/// Shows a modal sheet. [builder] gets the sheet's context (use it for Navigator.pop with a result).
Future<T?> showAppSheet<T>(
  BuildContext context, {
  String? title,
  String? subtitle,
  required WidgetBuilder builder,
  bool scrollable = true,
}) {
  final c = AppColors.of(context);
  return showModalBottomSheet<T>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: c.surfaceHigh,
    shape: const RoundedRectangleBorder(borderRadius: Radii.sheet),
    builder: (ctx) {
      final body = Padding(
        // lift above the keyboard when typing in a sheet
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xs),
                child: Text(title, style: AppType.title.copyWith(fontSize: 20, color: c.text)),
              ),
            if (subtitle != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.s),
                child: Text(subtitle, style: AppType.sub.copyWith(color: c.dim, fontSize: 14)),
              ),
            if (title != null || subtitle != null) const SizedBox(height: Space.s),
            Flexible(child: builder(ctx)),
          ],
        ),
      );
      return SafeArea(
        child: scrollable
            ? SingleChildScrollView(padding: const EdgeInsets.only(bottom: Space.l), child: body)
            : body,
      );
    },
  );
}

/// A tappable option inside a sheet: icon, title, subtitle; ticked when [selected].
class SheetOption extends StatelessWidget {
  final IconData? icon;
  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;
  final Color? color;

  const SheetOption({
    super.key,
    this.icon,
    required this.title,
    this.subtitle,
    this.selected = false,
    required this.onTap,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final accent = color ?? Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.m),
      child: Material(
        color: selected ? accent.withValues(alpha: 0.12) : Colors.transparent,
        borderRadius: BorderRadius.circular(Radii.m),
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.m),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.m),
            child: Row(
              children: [
                if (icon != null) ...[Icon(icon, color: accent), const SizedBox(width: Space.l)],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: AppType.body.copyWith(color: color ?? c.text)),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(subtitle!, style: AppType.sub.copyWith(color: c.dim)),
                      ],
                    ],
                  ),
                ),
                if (selected) Icon(Icons.check_rounded, color: accent),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Confirm dialog with one destructive / main action. Returns true if confirmed.
Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  String? body,
  required String action,
  bool destructive = false,
}) async {
  final c = AppColors.of(context);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: body == null ? null : Text(body, style: TextStyle(color: c.dim)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        TextButton(
          style: destructive ? TextButton.styleFrom(foregroundColor: c.danger) : null,
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return ok == true;
}
