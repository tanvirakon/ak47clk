// lib/alarm/ringing_banner.dart
// "Alarm ringing" banner at the top of the Alarm tab while an alarm rings, so it can always be
// turned off from the app (the ring screen is hidden from Recents once you leave it).
import 'dart:async';
import 'package:flutter/material.dart';
import '../clock_widgets.dart';
import '../models/alarm_group.dart';
import '../platform/native_api.dart';

class RingingBanner extends StatefulWidget {
  const RingingBanner({super.key});

  @override
  State<RingingBanner> createState() => _RingingBannerState();
}

class _RingingBannerState extends State<RingingBanner> with WidgetsBindingObserver {
  RingingInfo? _ring;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    NativeApi.ringChanged.addListener(_load);
    unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    NativeApi.ringChanged.removeListener(_load);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final r = await NativeApi.getRinging();
      if (mounted) setState(() => _ring = r);
    } catch (_) {}
  }

  Future<void> _turnOff() async {
    try {
      // false = it has wake-up tasks: native brought the ring screen to the front instead.
      await NativeApi.stopRinging();
    } catch (_) {}
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final r = _ring;
    final accent = accentOf(context);
    final onAccent = ThemeData.estimateBrightnessForColor(accent) == Brightness.dark ? Colors.white : Colors.black;
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
      child:
          r == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Material(
                  color: accent.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(20),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
                    child: Row(
                      children: [
                        Icon(Icons.notifications_active_rounded, color: accent),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('RINGING NOW', style: capsLabel(accent)),
                              const SizedBox(height: 2),
                              Text(
                                '${r.title} · ${AlarmGroup.fmt(r.hour, r.minute)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          style: FilledButton.styleFrom(backgroundColor: accent, foregroundColor: onAccent),
                          onPressed: _turnOff,
                          child: Text(r.barriers ? 'Open' : 'Turn off'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
    );
  }
}
