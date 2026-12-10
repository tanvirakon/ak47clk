// lib/ui/components/app_logo.dart
// "First Ring" logo, the Dawn dial: clock ticks fanning out like sunrise rays over a horizon, with a warm
// sun rising. Single source of truth for the launcher icons (tool/render_icons.dart renders the PNGs),
// the status-bar icon (res/drawable/ic_stat_brand.xml uses the same geometry) and the in-app logo.
import 'dart:math' as math;
import 'package:flutter/material.dart';

/// What to draw.
enum DawnStyle {
  /// Rounded night tile + glyph (in-app logo, legacy launcher icon).
  tile,

  /// Full-bleed night sky, no glyph (adaptive icon background).
  background,

  /// Full-bleed sky + glyph (Play Store icon: the store applies its own mask).
  square,

  /// Coloured glyph on transparent (adaptive icon foreground).
  glyph,

  /// White glyph on transparent (Android 13+ themed icon, status bar).
  monochrome,
}

abstract final class DawnColors {
  static const skyTop = Color(0xFF1F2C5C);
  static const skyBottom = Color(0xFF0A0D18);
  static const glow = Color(0xFF5B78D6);
  static const ray = Color(0xFF8AB4F8); // the app's default accent (Blue, dark shade)
  static const rayTip = Color(0xFFEAF0FF);
  static const sunCore = Color(0xFFFFD9A8);
  static const sunEdge = Color(0xFFFF8A65);
  static const horizon = Color(0xFFE8EBF5);
}

/// Geometry in units of the canvas size. The glyph sits inside the centre 66 %, the adaptive-icon safe zone,
/// so no launcher mask (circle, squircle, teardrop) ever cuts it.
class DawnDialPainter extends CustomPainter {
  final DawnStyle style;

  /// Glyph size relative to the canvas (1 = safe-zone size; the tile icon draws it a bit bigger).
  final double glyphScale;

  const DawnDialPainter({this.style = DawnStyle.tile, this.glyphScale = 1});

  // Glyph geometry around the horizon centre, in units of the canvas.
  static const horizonY = 0.62;
  static const rayInner = 0.165, rayMajor = 0.31, rayMinor = 0.265;
  static const majorWidth = 0.046, minorWidth = 0.040;
  static const horizonHalf = 0.29, horizonWidth = 0.042;
  static const groundY = 0.07, groundHalf = 0.16;
  static const sunR = 0.105;

  /// Ray angles (degrees, 0 = right, counter-clockwise) and whether each one is a major tick.
  static const rays = [(22.5, false), (45.0, true), (67.5, false), (90.0, true), (112.5, false), (135.0, true), (157.5, false)];

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final rect = Offset.zero & size;
    switch (style) {
      case DawnStyle.tile:
        final inset = s * 0.03;
        final tile = RRect.fromRectAndRadius(rect.deflate(inset), Radius.circular(s * 0.23));
        canvas.save();
        canvas.clipRRect(tile);
        _sky(canvas, rect, s);
        canvas.restore();
        _glyph(canvas, s, glyphScale, mono: false);
      case DawnStyle.background:
        _sky(canvas, rect, s);
      case DawnStyle.square:
        _sky(canvas, rect, s);
        _glyph(canvas, s, glyphScale, mono: false);
      case DawnStyle.glyph:
        _glyph(canvas, s, glyphScale, mono: false);
      case DawnStyle.monochrome:
        _glyph(canvas, s, glyphScale, mono: true);
    }
  }

  /// Night gradient + a soft glow where the sun rises + a few faint stars.
  void _sky(Canvas canvas, Rect rect, double s) {
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [DawnColors.skyTop, DawnColors.skyBottom],
        ).createShader(rect),
    );
    final sun = Offset(s * 0.5, s * horizonY);
    canvas.drawCircle(
      sun,
      s * 0.55,
      Paint()
        ..shader = RadialGradient(colors: [
          DawnColors.glow.withValues(alpha: 0.55),
          DawnColors.glow.withValues(alpha: 0),
        ]).createShader(Rect.fromCircle(center: sun, radius: s * 0.55)),
    );
    final star = Paint()..color = Colors.white.withValues(alpha: 0.55);
    for (final (x, y, r) in const [(0.22, 0.18, 0.008), (0.78, 0.14, 0.006), (0.86, 0.30, 0.005), (0.13, 0.34, 0.005)]) {
      canvas.drawCircle(Offset(s * x, s * y), s * r, star);
    }
  }

  void _glyph(Canvas canvas, double s, double scale, {required bool mono}) {
    canvas.save();
    // Scale around the glyph's own centre so it grows evenly.
    final c = Offset(s * 0.5, s * (horizonY - 0.12));
    canvas.translate(c.dx, c.dy);
    canvas.scale(scale);
    canvas.translate(-c.dx, -c.dy);

    final cx = s * 0.5, hy = s * horizonY;
    const white = Colors.white;

    // Sun glow (colour only).
    if (!mono) {
      canvas.drawCircle(
        Offset(cx, hy),
        s * 0.2,
        Paint()
          ..shader = RadialGradient(colors: [
            DawnColors.sunEdge.withValues(alpha: 0.45),
            DawnColors.sunEdge.withValues(alpha: 0),
          ]).createShader(Rect.fromCircle(center: Offset(cx, hy), radius: s * 0.2)),
      );
    }

    // Rays = clock ticks.
    for (final (deg, major) in rays) {
      final a = deg * math.pi / 180;
      final dir = Offset(math.cos(a), -math.sin(a));
      final p1 = Offset(cx, hy) + dir * (s * rayInner);
      final p2 = Offset(cx, hy) + dir * (s * (major ? rayMajor : rayMinor));
      final paint = Paint()
        ..strokeWidth = s * (major ? majorWidth : minorWidth)
        ..strokeCap = StrokeCap.round;
      if (mono) {
        paint.color = white;
      } else {
        paint.shader = LinearGradient(colors: [DawnColors.ray, major ? DawnColors.rayTip : DawnColors.ray])
            .createShader(Rect.fromPoints(p1, p2));
      }
      canvas.drawLine(p1, p2, paint);
    }

    // Sun: half risen, cut at the horizon.
    final sunRect = Rect.fromCircle(center: Offset(cx, hy), radius: s * sunR);
    final sunPaint = Paint();
    if (mono) {
      sunPaint.color = white;
    } else {
      sunPaint.shader = const RadialGradient(
        center: Alignment(0, 0.3),
        colors: [DawnColors.sunCore, DawnColors.sunEdge],
      ).createShader(sunRect);
    }
    canvas.drawArc(sunRect, math.pi, math.pi, true, sunPaint);

    // Horizon + a shorter line below it (water / ground) for balance.
    final line = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = s * horizonWidth
      ..color = mono ? white : DawnColors.horizon;
    canvas.drawLine(Offset(cx - s * horizonHalf, hy), Offset(cx + s * horizonHalf, hy), line);
    canvas.drawLine(
      Offset(cx - s * groundHalf, hy + s * groundY),
      Offset(cx + s * groundHalf, hy + s * groundY),
      line..color = mono ? white : DawnColors.horizon.withValues(alpha: 0.45),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(DawnDialPainter old) => old.style != style || old.glyphScale != glyphScale;
}

/// The app logo as a widget (rounded night tile by default).
class AppLogo extends StatelessWidget {
  final double size;
  final DawnStyle style;
  const AppLogo({super.key, this.size = 48, this.style = DawnStyle.tile});

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'First Ring logo',
        image: true,
        child: SizedBox.square(
          dimension: size,
          child: CustomPaint(painter: DawnDialPainter(style: style, glyphScale: style == DawnStyle.tile ? 1.15 : 1)),
        ),
      );
}
