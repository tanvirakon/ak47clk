// lib/ui/components/day_chips.dart
// Repeat-day picker: 7 round day chips (week starts Saturday, like the rest of the app)
// plus Once / Weekdays / Weekends / Daily presets.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../app_colors.dart';
import '../tokens.dart';

/// Repeat bitmask helpers: bit = weekday % 7 (Sun 0 .. Sat 6); 0 = once.
abstract final class Days {
  static const daily = 0x7F;
  static const weekdays = 0x3E; // Mon..Fri
  static const weekends = 0x41; // Sat + Sun

  /// Display order Sat → Fri as (bit, one-letter, short name).
  static const order = [
    (6, 'S', 'Sat'),
    (0, 'S', 'Sun'),
    (1, 'M', 'Mon'),
    (2, 'T', 'Tue'),
    (3, 'W', 'Wed'),
    (4, 'T', 'Thu'),
    (5, 'F', 'Fri'),
  ];

  static bool has(int mask, int bit) => mask & (1 << bit) != 0;
}

class DayChips extends StatelessWidget {
  final int days;
  final ValueChanged<int> onChanged;

  /// Show the Once / Weekdays / Weekends / Daily row.
  final bool presets;

  const DayChips({super.key, required this.days, required this.onChanged, this.presets = true});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (final (bit, letter, name) in Days.order)
              _DayDot(
                letter: letter,
                name: name,
                on: Days.has(days, bit),
                accent: accent,
                c: c,
                onTap: () {
                  HapticFeedback.selectionClick();
                  onChanged(days ^ (1 << bit));
                },
              ),
          ],
        ),
        if (presets) ...[
          const SizedBox(height: Space.m),
          Wrap(
            spacing: Space.s,
            runSpacing: Space.s,
            children: [
              for (final (mask, label) in const [
                (0, 'Once'),
                (Days.weekdays, 'Weekdays'),
                (Days.weekends, 'Weekends'),
                (Days.daily, 'Daily'),
              ])
                _Preset(
                  label: label,
                  on: days == mask,
                  accent: accent,
                  c: c,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onChanged(mask);
                  },
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _DayDot extends StatelessWidget {
  final String letter, name;
  final bool on;
  final Color accent;
  final AppColors c;
  final VoidCallback onTap;
  const _DayDot(
      {required this.letter, required this.name, required this.on, required this.accent, required this.c, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      toggled: on,
      label: name,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: Motion.fast,
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: on ? accent : c.surfaceHigh,
            border: Border.all(color: on ? accent : c.outline),
          ),
          child: Text(
            letter,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: on
                  ? (ThemeData.estimateBrightnessForColor(accent) == Brightness.dark ? Colors.white : c.bg)
                  : c.dim,
            ),
          ),
        ),
      ),
    );
  }
}

class _Preset extends StatelessWidget {
  final String label;
  final bool on;
  final Color accent;
  final AppColors c;
  final VoidCallback onTap;
  const _Preset({required this.label, required this.on, required this.accent, required this.c, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: on ? accent.withValues(alpha: 0.16) : Colors.transparent,
      shape: StadiumBorder(side: BorderSide(color: on ? accent.withValues(alpha: 0.5) : c.outline)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          child: Text(label,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: on ? accent : c.dim)),
        ),
      ),
    );
  }
}

/// Read-only week row for cards: the 7 letters, active ones in the accent.
class DayLetters extends StatelessWidget {
  final int days;
  final bool bright;
  const DayLetters({super.key, required this.days, this.bright = true});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (bit, letter, _) in Days.order)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Text(
              letter,
              style: TextStyle(
                fontSize: 12,
                fontWeight: Days.has(days, bit) ? FontWeight.w700 : FontWeight.w500,
                color: Days.has(days, bit) ? (bright ? accent : c.dim) : c.faint.withValues(alpha: 0.5),
              ),
            ),
          ),
      ],
    );
  }
}
