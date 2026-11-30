// lib/alarm/bubble_fab.dart
import 'package:flutter/material.dart';

/// Round + button with a soft "breathing" glow and a squishy press.
class BubbleFab extends StatefulWidget {
  final Color color;
  final VoidCallback onTap;
  const BubbleFab({super.key, required this.color, required this.onTap});

  @override
  State<BubbleFab> createState() => _BubbleFabState();
}

class _BubbleFabState extends State<BubbleFab> with SingleTickerProviderStateMixin {
  late final AnimationController _breath =
      AnimationController(vsync: this, duration: const Duration(seconds: 3))..repeat(reverse: true);
  bool _pressed = false;

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) {
        setState(() => _pressed = false);
        widget.onTap();
      },
      child: AnimatedScale(
        scale: _pressed ? 0.88 : 1.0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutBack,
        child: AnimatedBuilder(
          animation: _breath,
          builder: (_, child) => Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                center: const Alignment(-0.3, -0.4),
                colors: [Color.lerp(widget.color, Colors.white, 0.35)!, widget.color],
              ),
              boxShadow: [
                BoxShadow(
                  color: widget.color.withValues(alpha: 0.25 + 0.2 * _breath.value),
                  blurRadius: 18 + 10 * _breath.value,
                  spreadRadius: 1,
                ),
              ],
            ),
            child: child,
          ),
          child: Icon(
            Icons.add,
            size: 30,
            color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF0E0F12) : Colors.white,
          ),
        ),
      ),
    );
  }
}
