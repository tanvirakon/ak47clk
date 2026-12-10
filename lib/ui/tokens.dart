// lib/ui/tokens.dart
// Design tokens: spacing, radii, motion and the type scale. Every screen uses these
// instead of inline numbers, so the whole app keeps one rhythm.
import 'package:flutter/material.dart';

/// Spacing scale (dp).
abstract final class Space {
  static const double xs = 4, s = 8, m = 12, l = 16, xl = 24, xxl = 32;

  /// Side padding of a page.
  static const double page = 20;
}

/// Corner radii.
abstract final class Radii {
  static const double s = 12, m = 20, l = 28;

  static const BorderRadius card = BorderRadius.all(Radius.circular(m));
  static const BorderRadius sheet = BorderRadius.vertical(top: Radius.circular(l));
}

/// Motion: durations + curves.
abstract final class Motion {
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration normal = Duration(milliseconds: 250);
  static const Duration slow = Duration(milliseconds: 400);

  static const Curve standard = Curves.easeOutCubic;
  static const Curve emphasized = Curves.easeOutBack;
}

/// Type scale. Clocks always use tabular figures so digits don't jitter.
abstract final class AppType {
  static const _tabular = [FontFeature.tabularFigures()];

  /// Big clock digits (thin). [size] e.g. 88 for the timer, 46 for the alarm hero.
  static TextStyle time(double size, {Color? color, FontWeight weight = FontWeight.w200}) => TextStyle(
        fontSize: size,
        height: 1.05,
        fontWeight: weight,
        letterSpacing: size > 40 ? -1.5 : -0.5,
        color: color,
        fontFeatures: _tabular,
      );

  /// Page title ("Stats", "Settings").
  static const TextStyle pageTitle = TextStyle(fontSize: 30, fontWeight: FontWeight.w400, letterSpacing: -0.5);

  /// Card / section title.
  static const TextStyle title = TextStyle(fontSize: 18, fontWeight: FontWeight.w500);

  /// Row title.
  static const TextStyle body = TextStyle(fontSize: 16, fontWeight: FontWeight.w500);

  /// Secondary line under a title.
  static const TextStyle sub = TextStyle(fontSize: 13.5, height: 1.3);

  /// Small spaced capitals above numbers ("RINGS IN", "MON · WED").
  static TextStyle caps(Color color) =>
      TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 1.4);

  /// Numbers inside stat tiles.
  static TextStyle stat({Color? color}) => TextStyle(
        fontSize: 26,
        fontWeight: FontWeight.w500,
        letterSpacing: -0.5,
        color: color,
        fontFeatures: _tabular,
      );
}
