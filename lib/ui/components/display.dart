// lib/ui/components/display.dart
// Display pieces: glowing numbers, stat tiles, empty states, step heroes, the page glow.
import 'package:flutter/material.dart';
import '../app_colors.dart';
import '../tokens.dart';

/// Soft accent glow at the top of a page (the "Night calm" sky). Put it behind page content.
class PageGlow extends StatelessWidget {
  final double height;
  const PageGlow({super.key, this.height = 360});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return IgnorePointer(
      child: Container(
        height: height,
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(-0.6, -1.1),
            radius: 1.25,
            colors: [
              Color.lerp(c.glowBase, accent, 0.25)!.withValues(alpha: isDark ? 0.55 : 0.7),
              c.bg.withValues(alpha: 0),
            ],
          ),
        ),
      ),
    );
  }
}

/// Big thin number with a soft glow behind it.
class GlowNumber extends StatelessWidget {
  final String text;
  final double size;
  final Color? color;
  final bool glow;

  const GlowNumber(this.text, {super.key, this.size = 46, this.color, this.glow = true});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    final style = AppType.time(size, color: color ?? c.text);
    return Text(
      text,
      maxLines: 1,
      style: glow
          ? style.copyWith(shadows: [Shadow(color: accent.withValues(alpha: 0.45), blurRadius: size * 0.6)])
          : style,
    );
  }
}

/// Small tile: label, big value (+ unit), optional icon.
class StatTile extends StatelessWidget {
  final String label;
  final String value;
  final String? unit;
  final IconData? icon;
  final Color? color;

  const StatTile({super.key, required this.label, required this.value, this.unit, this.icon, this.color});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final accent = color ?? Theme.of(context).colorScheme.primary;
    return Container(
      padding: const EdgeInsets.all(Space.l),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: Radii.card,
        border: Border.all(color: c.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (icon != null) ...[Icon(icon, size: 16, color: accent), const SizedBox(width: 6)],
              Expanded(
                child: Text(label.toUpperCase(),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.caps(c.dim)),
              ),
            ],
          ),
          const SizedBox(height: Space.s),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text.rich(TextSpan(children: [
              TextSpan(text: value, style: AppType.stat(color: c.text)),
              if (unit != null) TextSpan(text: ' $unit', style: TextStyle(fontSize: 14, color: c.dim)),
            ])),
          ),
        ],
      ),
    );
  }
}

/// Centered art + title + body + optional action.
class EmptyState extends StatelessWidget {
  final Widget art;
  final String title;
  final String? body;
  final Widget? action;

  const EmptyState({super.key, required this.art, required this.title, this.body, this.action});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.xxl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          art,
          const SizedBox(height: Space.l),
          Text(title, textAlign: TextAlign.center, style: AppType.title.copyWith(color: c.text)),
          if (body != null) ...[
            const SizedBox(height: 6),
            Text(body!, textAlign: TextAlign.center, style: AppType.sub.copyWith(color: c.dim, fontSize: 14)),
          ],
          if (action != null) ...[const SizedBox(height: Space.l), action!],
        ],
      ),
    );
  }
}

/// Big round picture for a step page: soft accent glow, icon in a disc, check badge that pops in when [done].
class StepHero extends StatelessWidget {
  final IconData icon;
  final bool done;
  final double size;
  const StepHero({super.key, required this.icon, this.done = false, this.size = 180});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    final disc = size * 0.58;
    return SizedBox.square(
      dimension: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(colors: [accent.withValues(alpha: 0.30), accent.withValues(alpha: 0)]),
            ),
            child: const SizedBox.expand(),
          ),
          Container(
            width: disc,
            height: disc,
            decoration: BoxDecoration(
              color: c.surface,
              shape: BoxShape.circle,
              border: Border.all(color: accent.withValues(alpha: 0.35), width: 1.5),
            ),
            child: Icon(icon, size: disc * 0.44, color: accent),
          ),
          Positioned(
            right: size * 0.21,
            bottom: size * 0.21,
            child: AnimatedScale(
              scale: done ? 1 : 0,
              duration: const Duration(milliseconds: 450),
              curve: Curves.elasticOut,
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: c.ok,
                  shape: BoxShape.circle,
                  border: Border.all(color: c.bg, width: 3),
                ),
                child: Icon(Icons.check_rounded, size: 20, color: c.bg),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Small rounded tag ("Gym", "Snoozed 6:40", "Math ×3").
class TagChip extends StatelessWidget {
  final String text;
  final IconData? icon;
  final Color? color;
  const TagChip(this.text, {super.key, this.icon, this.color});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final fg = color ?? c.dim;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: (color ?? c.text).withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 13, color: fg), const SizedBox(width: 4)],
          Flexible(
            child: Text(text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: fg)),
          ),
        ],
      ),
    );
  }
}
