// lib/ui/components/choices.dart
// A wrap of single-choice pills ("Off · 5 · 10 · 15 min").
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../app_colors.dart';
import '../tokens.dart';

class ChoicePills<T> extends StatelessWidget {
  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onChanged;

  const ChoicePills({super.key, required this.options, required this.selected, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    return Wrap(
      spacing: Space.s,
      runSpacing: Space.s,
      children: [
        for (final (value, label) in options)
          Semantics(
            button: true,
            selected: value == selected,
            child: Material(
              color: value == selected ? accent.withValues(alpha: 0.16) : c.surface,
              shape: StadiumBorder(
                side: BorderSide(color: value == selected ? accent.withValues(alpha: 0.55) : c.outline),
              ),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: () {
                  HapticFeedback.selectionClick();
                  onChanged(value);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: value == selected ? accent : c.dim,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
