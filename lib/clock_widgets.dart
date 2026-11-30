// lib/clock_widgets.dart
// Small shared pieces for the Timer / Stopwatch tabs.
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Native -> Flutter events from the timer / stopwatch notifications.
/// clockChanged bumps when a notification button changed state; openTab = tab to show.
final ValueNotifier<int> clockChanged = ValueNotifier(0);
final ValueNotifier<int> openTab = ValueNotifier(-1);

/// Bumps when native logged a ring / snooze / off (Stats tab reloads).
final ValueNotifier<int> statsChanged = ValueNotifier(0);

void initClockEvents() {
  const MethodChannel('com.example.ak47clk/alarm').setMethodCallHandler((call) async {
    switch (call.method) {
      case 'clockChanged':
        clockChanged.value++;
      case 'statsChanged':
        statsChanged.value++;
      case 'openTab':
        openTab.value = -1; // re-fire even if it's the same tab
        openTab.value = (call.arguments as num).toInt();
    }
    return null;
  });
}

bool _notifNudged = false;

/// Timer / stopwatch started: if notifications are off (Android 13+ starts with them off),
/// say so once per app run with a "Turn on" button. Without them there are no controls in the shade.
Future<void> nudgeNotifications(BuildContext context) async {
  if (_notifNudged) return;
  const ch = MethodChannel('com.example.ak47clk/alarm');
  try {
    final missing = await ch.invokeListMethod<String>('missingPermissions') ?? const [];
    if (!missing.contains('notifications') || !context.mounted) return;
    _notifNudged = true;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        duration: const Duration(seconds: 6),
        content: const Text('Notifications are off, so controls won\'t show in your notification bar'),
        action: SnackBarAction(
          label: 'Turn on',
          onPressed: () => ch.invokeMethod('openPermission', {'key': 'notifications'}),
        ),
      ));
  } catch (_) {}
}

/// App accent (chosen in Settings).
Color accentOf(BuildContext context) => Theme.of(context).colorScheme.primary;

/// Switch with a little bounce + haptic when flipped.
class BouncySwitch extends StatefulWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  const BouncySwitch({super.key, required this.value, required this.onChanged});

  @override
  State<BouncySwitch> createState() => _BouncySwitchState();
}

class _BouncySwitchState extends State<BouncySwitch> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 380));
  late final Animation<double> _scale = TweenSequence([
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.14).chain(CurveTween(curve: Curves.easeOut)), weight: 35),
    TweenSequenceItem(tween: Tween(begin: 1.14, end: 1.0).chain(CurveTween(curve: Curves.elasticOut)), weight: 65),
  ]).animate(_c);

  @override
  void didUpdateWidget(BouncySwitch old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) _c.forward(from: 0); // bounce on any change, incl. from outside
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScaleTransition(
      scale: _scale,
      child: Switch(
        value: widget.value,
        onChanged: widget.onChanged == null
            ? null
            : (v) {
                HapticFeedback.lightImpact();
                widget.onChanged!(v);
              },
      ),
    );
  }
}

/// Big thin digits that don't jitter while counting (tabular figures).
TextStyle bigDigits(BuildContext context, double size) => TextStyle(
      fontSize: size,
      fontWeight: FontWeight.w200,
      color: Theme.of(context).colorScheme.onSurface,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

/// Round button with a squishy press + light haptic.
class RoundButton extends StatefulWidget {
  final double size;
  final Color bg;
  final Widget child;
  final VoidCallback? onTap;
  const RoundButton({super.key, required this.size, required this.bg, required this.child, this.onTap});

  @override
  State<RoundButton> createState() => _RoundButtonState();
}

class _RoundButtonState extends State<RoundButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return GestureDetector(
      onTapDown: enabled ? (_) => setState(() => _down = true) : null,
      onTapCancel: enabled ? () => setState(() => _down = false) : null,
      onTapUp: enabled
          ? (_) {
              setState(() => _down = false);
              HapticFeedback.lightImpact();
              widget.onTap!();
            }
          : null,
      child: AnimatedScale(
        scale: _down ? 0.9 : 1,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutBack,
        child: AnimatedOpacity(
          opacity: enabled ? 1 : 0.4,
          duration: const Duration(milliseconds: 150),
          child: Container(
            width: widget.size,
            height: widget.size,
            decoration: BoxDecoration(color: widget.bg, shape: BoxShape.circle),
            alignment: Alignment.center,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// Empty-list art: a sleepy alarm clock gently floating, with "z"s drifting up.
class SleepyClock extends StatefulWidget {
  final double size;
  const SleepyClock({super.key, this.size = 150});

  @override
  State<SleepyClock> createState() => _SleepyClockState();
}

class _SleepyClockState extends State<SleepyClock> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(seconds: 4))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return RepaintBoundary(
      child: SizedBox.square(
        dimension: widget.size,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, __) => CustomPaint(
            painter: _SleepyClockPainter(
              t: _c.value,
              accent: accentOf(context),
              face: isDark ? const Color(0xFF1E1F23) : const Color(0xFFF3F4F7),
              ink: isDark ? Colors.white60 : Colors.black45,
            ),
          ),
        ),
      ),
    );
  }
}

class _SleepyClockPainter extends CustomPainter {
  final double t; // 0..1 loop
  final Color accent, face, ink;
  _SleepyClockPainter({required this.t, required this.accent, required this.face, required this.ink});

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final bob = math.sin(t * 2 * math.pi) * s * 0.025; // gentle float
    final c = Offset(s * 0.5, s * 0.58 + bob); // centered; z's float in the top-right corner
    final r = s * 0.27;

    // soft glow
    canvas.drawCircle(c, r * 1.35, Paint()..color = accent.withValues(alpha: 0.10));

    // bells
    final bell = Paint()..color = accent;
    for (final side in [-1, 1]) {
      final bc = c + Offset(side * r * 0.62, -r * 0.88);
      canvas.drawArc(Rect.fromCircle(center: bc, radius: r * 0.34), math.pi, math.pi, true, bell);
    }
    // legs
    final leg = Paint()
      ..color = accent
      ..strokeWidth = s * 0.03
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(c + Offset(-r * 0.55, r * 0.8), c + Offset(-r * 0.8, r * 1.12), leg);
    canvas.drawLine(c + Offset(r * 0.55, r * 0.8), c + Offset(r * 0.8, r * 1.12), leg);

    // face + rim
    canvas.drawCircle(c, r, Paint()..color = face);
    canvas.drawCircle(c, r, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.035
      ..color = accent);

    // sleepy closed eyes (little arcs) + hands
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.02
      ..strokeCap = StrokeCap.round
      ..color = ink;
    for (final side in [-1, 1]) {
      canvas.drawArc(Rect.fromCircle(center: c + Offset(side * r * 0.36, -r * 0.12), radius: r * 0.14),
          0.2, math.pi - 0.4, false, line);
    }
    canvas.drawArc(Rect.fromCircle(center: c + Offset(0, r * 0.3), radius: r * 0.12), 0.3, math.pi - 0.6, false, line);

    // three z's drifting up-right, staggered
    for (var i = 0; i < 3; i++) {
      final p = (t + i / 3) % 1.0;
      final opacity = math.sin(p * math.pi); // fade in, then out
      final pos = Offset(s * 0.70 + p * s * 0.14, s * 0.34 - p * s * 0.30);
      final tp = TextPainter(
        text: TextSpan(
          text: 'z',
          style: TextStyle(
            fontSize: s * (0.10 + 0.06 * p),
            fontWeight: FontWeight.w600,
            color: accent.withValues(alpha: 0.85 * opacity),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, pos);
    }
  }

  @override
  bool shouldRepaint(_SleepyClockPainter old) =>
      old.t != t || old.accent != accent || old.face != face || old.ink != ink;
}

/// Accent with its hue rotated by [deg] (for the stopwatch's extra dots).
Color hueShift(Color c, double deg) {
  final h = HSLColor.fromColor(c);
  return h.withHue((h.hue + deg) % 360).toColor();
}

/// A dot orbiting the dial. [turn] 0..1 from 12 o'clock clockwise, [radius] as a fraction of the dial radius.
class DialDot {
  final double turn, radius, size;
  final Color color;
  const DialDot({required this.turn, required this.radius, required this.size, required this.color});

  @override
  bool operator ==(Object other) =>
      other is DialDot &&
      other.turn == turn && other.radius == radius && other.size == size && other.color == color;
  @override
  int get hashCode => Object.hash(turn, radius, size, color);
}

/// Watch-style dial: ring of fine ticks and glowing dots, no background of its own.
/// [lit] (0..1) lights ticks clockwise from 12 o'clock in [litColor]; null = none lit.
class WatchDialPainter extends CustomPainter {
  final double? lit;
  final Color litColor;
  final List<DialDot> dots;
  final bool isDark;
  WatchDialPainter({this.lit, required this.litColor, required this.dots, required this.isDark});

  static const int _ticks = 120;
  static const double tickRing = 0.87; // radius fraction the outer dot rides on

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;

    // Only marks, straight on the page background: like a clock painted on a wall.
    // Ticks.
    final off = isDark ? Colors.white.withValues(alpha: 0.16) : Colors.black.withValues(alpha: 0.13);
    final litN = lit == null ? 0 : (lit!.clamp(0.0, 1.0) * _ticks).ceil();
    final tick = Paint()..strokeCap = StrokeCap.round;
    for (var i = 0; i < _ticks; i++) {
      final major = i % 10 == 0;
      final a = 2 * math.pi * i / _ticks - math.pi / 2;
      final dir = Offset(math.cos(a), math.sin(a));
      final outer = r * 0.90, inner = r * (major ? 0.81 : 0.84);
      tick
        ..color = i < litN ? litColor : off
        ..strokeWidth = r * (major ? 0.014 : 0.008);
      canvas.drawLine(c + dir * inner, c + dir * outer, tick);
    }

    // Dots with a glow.
    for (final d in dots) {
      final a = 2 * math.pi * d.turn - math.pi / 2;
      final p = c + Offset(math.cos(a), math.sin(a)) * r * d.radius;
      final s = r * d.size;
      canvas.drawCircle(p, s * 2.2, Paint()
        ..color = d.color.withValues(alpha: 0.35)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 1.4));
      canvas.drawCircle(p, s, Paint()..color = d.color);
    }
  }

  @override
  bool shouldRepaint(WatchDialPainter old) =>
      old.lit != lit ||
      old.litColor != litColor ||
      old.isDark != isDark ||
      !_sameDots(old.dots, dots);

  static bool _sameDots(List<DialDot> a, List<DialDot> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
