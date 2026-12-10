// lib/ui/components/buttons.dart
// Full-width pill buttons + a segmented switch.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../app_colors.dart';
import '../tokens.dart';

enum PillKind { filled, outlined, text }

/// Full-width stadium button. Filled = the one main action on a screen.
class PillButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final PillKind kind;

  /// Optional colour override (e.g. danger for "Delete").
  final Color? color;

  const PillButton(this.label, {super.key, this.icon, this.onPressed, this.kind = PillKind.filled, this.color});

  const PillButton.outlined(this.label, {super.key, this.icon, this.onPressed, this.color})
      : kind = PillKind.outlined;

  const PillButton.text(this.label, {super.key, this.icon, this.onPressed, this.color}) : kind = PillKind.text;

  @override
  Widget build(BuildContext context) {
    final accent = color ?? Theme.of(context).colorScheme.primary;
    final c = AppColors.of(context);
    const shape = StadiumBorder();
    const text = TextStyle(fontSize: 16, fontWeight: FontWeight.w600);
    final child = icon == null
        ? Text(label)
        : Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 20),
            const SizedBox(width: Space.s),
            Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
          ]);
    void tap() {
      HapticFeedback.lightImpact();
      onPressed!();
    }

    final cb = onPressed == null ? null : tap;
    return switch (kind) {
      PillKind.filled => FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(56),
            shape: shape,
            textStyle: text,
            backgroundColor: accent,
            foregroundColor: ThemeData.estimateBrightnessForColor(accent) == Brightness.dark
                ? Colors.white
                : const Color(0xFF0A0D18),
          ),
          onPressed: cb,
          child: child,
        ),
      PillKind.outlined => OutlinedButton(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
            shape: shape,
            textStyle: text.copyWith(fontWeight: FontWeight.w500, fontSize: 15),
            foregroundColor: accent,
            side: BorderSide(color: accent.withValues(alpha: 0.45)),
          ),
          onPressed: cb,
          child: child,
        ),
      PillKind.text => TextButton(
          style: TextButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            shape: shape,
            foregroundColor: color ?? c.dim,
            textStyle: text.copyWith(fontWeight: FontWeight.w500, fontSize: 15),
          ),
          onPressed: cb,
          child: child,
        ),
    };
  }
}

/// Pill-shaped segmented switch with a sliding indicator ("Single | Series", "Timer | Stopwatch").
class Segmented<T> extends StatelessWidget {
  final List<T> values;
  final List<String> labels;
  final T selected;
  final ValueChanged<T> onChanged;

  const Segmented({
    super.key,
    required this.values,
    required this.labels,
    required this.selected,
    required this.onChanged,
  }) : assert(values.length == labels.length);

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    final index = values.indexOf(selected).clamp(0, values.length - 1);
    return Container(
      height: 44,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: c.surfaceHigh, borderRadius: BorderRadius.circular(22)),
      child: LayoutBuilder(builder: (context, box) {
        final w = box.maxWidth / values.length;
        return Stack(
          children: [
            AnimatedPositioned(
              duration: Motion.normal,
              curve: Motion.standard,
              left: w * index,
              top: 0,
              bottom: 0,
              width: w,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: accent.withValues(alpha: 0.35)),
                ),
              ),
            ),
            Row(
              children: [
                for (var i = 0; i < values.length; i++)
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: i == index,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: () {
                          if (i == index) return;
                          HapticFeedback.selectionClick();
                          onChanged(values[i]);
                        },
                        child: Center(
                          child: AnimatedDefaultTextStyle(
                            duration: Motion.fast,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: i == index ? FontWeight.w600 : FontWeight.w500,
                              color: i == index ? accent : c.dim,
                            ),
                            child: Text(labels[i], maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        );
      }),
    );
  }
}
