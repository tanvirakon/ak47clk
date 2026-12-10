// lib/ui/app_colors.dart
// "Night calm" palette: deep ink/navy surfaces at night, soft daylight in light mode.
// Read it with AppColors.of(context); the accent stays colorScheme.primary (chosen in Settings).
import 'package:flutter/material.dart';

@immutable
class AppColors extends ThemeExtension<AppColors> {
  /// Page background.
  final Color bg;

  /// Cards and panels.
  final Color surface;

  /// Raised things on top of cards: sheets, dialogs, inputs, pressed chips.
  final Color surfaceHigh;

  /// Hairlines and card borders.
  final Color outline;

  /// Main text.
  final Color text;

  /// Secondary text / icons.
  final Color dim;

  /// Tertiary text, disabled things.
  final Color faint;

  /// Granted / done / good.
  final Color ok;

  /// Needs attention (missing permission, warning).
  final Color warn;

  /// Destructive.
  final Color danger;

  /// Top-of-page glow tint (mixed with the accent at runtime).
  final Color glowBase;

  const AppColors({
    required this.bg,
    required this.surface,
    required this.surfaceHigh,
    required this.outline,
    required this.text,
    required this.dim,
    required this.faint,
    required this.ok,
    required this.warn,
    required this.danger,
    required this.glowBase,
  });

  static const night = AppColors(
    bg: Color(0xFF0A0D18),
    surface: Color(0xFF131A2B),
    surfaceHigh: Color(0xFF1B2338),
    outline: Color(0x14FFFFFF),
    text: Color(0xFFE8EBF5),
    dim: Color(0x99E8EBF5),
    faint: Color(0x61E8EBF5),
    ok: Color(0xFF7FD6A4),
    warn: Color(0xFFFFCC80),
    danger: Color(0xFFFF8A80),
    glowBase: Color(0xFF2A3A6E),
  );

  static const day = AppColors(
    bg: Color(0xFFF4F6FB),
    surface: Color(0xFFFFFFFF),
    surfaceHigh: Color(0xFFECEFF7),
    outline: Color(0x14000000),
    text: Color(0xFF151A2B),
    dim: Color(0x99151A2B),
    faint: Color(0x61151A2B),
    ok: Color(0xFF1E8E5A),
    warn: Color(0xFF9A5B00),
    danger: Color(0xFFC62828),
    glowBase: Color(0xFFDCE4FA),
  );

  static AppColors of(BuildContext context) =>
      Theme.of(context).extension<AppColors>() ??
      (Theme.of(context).brightness == Brightness.dark ? night : day);

  @override
  AppColors copyWith({
    Color? bg,
    Color? surface,
    Color? surfaceHigh,
    Color? outline,
    Color? text,
    Color? dim,
    Color? faint,
    Color? ok,
    Color? warn,
    Color? danger,
    Color? glowBase,
  }) =>
      AppColors(
        bg: bg ?? this.bg,
        surface: surface ?? this.surface,
        surfaceHigh: surfaceHigh ?? this.surfaceHigh,
        outline: outline ?? this.outline,
        text: text ?? this.text,
        dim: dim ?? this.dim,
        faint: faint ?? this.faint,
        ok: ok ?? this.ok,
        warn: warn ?? this.warn,
        danger: danger ?? this.danger,
        glowBase: glowBase ?? this.glowBase,
      );

  @override
  AppColors lerp(AppColors? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppColors(
      bg: l(bg, other.bg),
      surface: l(surface, other.surface),
      surfaceHigh: l(surfaceHigh, other.surfaceHigh),
      outline: l(outline, other.outline),
      text: l(text, other.text),
      dim: l(dim, other.dim),
      faint: l(faint, other.faint),
      ok: l(ok, other.ok),
      warn: l(warn, other.warn),
      danger: l(danger, other.danger),
      glowBase: l(glowBase, other.glowBase),
    );
  }
}
