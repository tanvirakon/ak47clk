// lib/alarm/interval_widgets.dart
// Interval editor: the "Every − 5 min +" stepper.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../clock_widgets.dart';

/// "Every   (−)  5 min  (+)" — steps through sensible interval values.
class IntervalStepper extends StatelessWidget {
  static const values = [1, 2, 3, 5, 8, 10, 15, 20, 30, 45, 60];
  final int value;
  final ValueChanged<int> onChanged;
  final Color accent, fg, dim, buttonBg;
  const IntervalStepper({
    super.key,
    required this.value,
    required this.onChanged,
    required this.accent,
    required this.fg,
    required this.dim,
    required this.buttonBg,
  });

  int get _index {
    final i = values.indexWhere((v) => v >= value);
    return i < 0 ? values.length - 1 : i;
  }

  @override
  Widget build(BuildContext context) {
    final i = _index;
    Widget round(IconData icon, String tip, int? to) => Material(
      color: buttonBg,
      shape: const CircleBorder(),
      child: IconButton(
        tooltip: tip,
        visualDensity: VisualDensity.compact,
        icon: Icon(icon, size: 20, color: to == null ? dim.withValues(alpha: 0.4) : fg),
        onPressed:
            to == null
                ? null
                : () {
                  HapticFeedback.selectionClick();
                  onChanged(to);
                },
      ),
    );
    return Row(
      children: [
        Expanded(child: Text('EVERY', maxLines: 1, overflow: TextOverflow.ellipsis, style: capsLabel(dim))),
        round(Icons.remove_rounded, 'Shorter interval', i > 0 ? values[i - 1] : null),
        const SizedBox(width: 8),
        Flexible(
          flex: 2,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            constraints: const BoxConstraints(minWidth: 64),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: accent),
            ),
            alignment: Alignment.center,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('$value min', style: TextStyle(color: fg, fontSize: 16, fontWeight: FontWeight.w600)),
            ),
          ),
        ),
        const SizedBox(width: 8),
        round(Icons.add_rounded, 'Longer interval', i < values.length - 1 ? values[i + 1] : null),
      ],
    );
  }
}
