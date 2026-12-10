// lib/timer_page.dart
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'clock_widgets.dart';
import 'platform/native_api.dart';
import 'ui/ui.dart';
import 'wheel_time_picker.dart';

/// Countdown timer. Native side owns the state + rings (works locked / app killed / after reboot).
class TimerPage extends StatefulWidget {
  const TimerPage({super.key});

  @override
  State<TimerPage> createState() => _TimerPageState();
}

class _TimerPageState extends State<TimerPage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  int _end = 0; // >0 running: epoch ms when it rings
  int _left = 0; // >0 paused: ms left
  int _total = 0; // full duration for the ring

  // wheel draft (idle view)
  int _h = 0, _m = 5, _s = 0;
  late FixedExtentScrollController _hc, _mc, _sc;

  late final Ticker _ticker = createTicker((_) => _onTick());
  final ValueNotifier<int> _remaining = ValueNotifier(0);

  bool get _isRunning => _end > 0;
  bool get _isPaused => _end == 0 && _left > 0;
  bool get _isIdle => !_isRunning && !_isPaused;
  int get _draftMs => ((_h * 60 + _m) * 60 + _s) * 1000;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _makeWheels();
    _load();
    unawaited(_loadPresets());
    NativeApi.clockChanged.addListener(_load); // paused / +1 / cancelled from the notification
  }

  @override
  void dispose() {
    NativeApi.clockChanged.removeListener(_load);
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    _remaining.dispose();
    _hc.dispose();
    _mc.dispose();
    _sc.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load(); // timer may have rung while away
  }

  /// Fresh controllers each time the wheels are shown (big offset = loops both ways).
  void _makeWheels() {
    _hc = FixedExtentScrollController(initialItem: 2400 + _h);
    _mc = FixedExtentScrollController(initialItem: 6000 + _m);
    _sc = FixedExtentScrollController(initialItem: 6000 + _s);
  }

  void _resetWheels() {
    final old = [_hc, _mc, _sc];
    _makeWheels();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final c in old) {
        c.dispose();
      }
    });
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final last = p.getInt('timer_last_ms');
    try {
      final t = await NativeApi.getTimer();
      if (!mounted) return;
      final wasIdle = _isIdle;
      setState(() {
        _end = t.end > DateTime.now().millisecondsSinceEpoch ? t.end : 0;
        _left = _end == 0 ? t.left : 0;
        _total = t.total;
        if (_isIdle && last != null && last > 0 && wasIdle) {
          final sec = last ~/ 1000;
          _h = sec ~/ 3600;
          _m = (sec ~/ 60) % 60;
          _s = sec % 60;
        }
      });
      if (_isIdle) _resetWheels();
      _sync();
    } catch (e) {
      debugPrint('getTimer failed: $e');
    }
  }

  /// Push state to native (schedules / cancels the ring + notification).
  Future<void> _push() async {
    try {
      await NativeApi.setTimer(TimerState(end: _end, left: _left, total: _total));
    } catch (e) {
      debugPrint('setTimer failed: $e');
    }
  }

  void _sync() {
    _onTick();
    if (_isRunning && !_ticker.isActive) _ticker.start();
    if (!_isRunning && _ticker.isActive) _ticker.stop();
  }

  void _onTick() {
    if (_isRunning) {
      final r = _end - DateTime.now().millisecondsSinceEpoch;
      if (r <= 0) {
        // Native rings now; just show idle again. (Don't call native: it would cancel the ring.)
        _remaining.value = 0;
        _ticker.stop();
        setState(() {
          _end = 0;
          _left = 0;
        });
        _resetWheels();
        return;
      }
      _remaining.value = r;
    } else {
      _remaining.value = _left;
    }
  }

  Future<void> _start(int ms) async {
    if (ms <= 0) return;
    final p = await SharedPreferences.getInstance();
    await p.setInt('timer_last_ms', ms);
    setState(() {
      _total = ms;
      _left = 0;
      _end = DateTime.now().millisecondsSinceEpoch + ms;
    });
    _sync();
    unawaited(_push());
    if (mounted) unawaited(nudgeNotifications(context));
  }

  void _pauseResume() {
    setState(() {
      if (_isRunning) {
        _left = _end - DateTime.now().millisecondsSinceEpoch;
        _end = 0;
      } else {
        _end = DateTime.now().millisecondsSinceEpoch + _left;
        _left = 0;
      }
    });
    _sync();
    _push();
  }

  void _addMinute() {
    setState(() {
      if (_isRunning) {
        _end += 60000;
      } else {
        _left += 60000;
      }
      _total += 60000;
    });
    _sync();
    _push();
  }

  void _cancel() {
    setState(() {
      _end = 0;
      _left = 0;
    });
    _resetWheels();
    _sync();
    _push();
  }

  static String fmt(int ms) {
    final sec = (ms + 999) ~/ 1000; // round up: shows 00:01 until it really ends
    final h = sec ~/ 3600, m = (sec ~/ 60) % 60, s = sec % 60;
    String two(int n) => n.toString().padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(child: _isIdle ? _idleView() : _runningView()),
        Padding(
          padding: const EdgeInsets.fromLTRB(32, 8, 32, 20),
          child: _controls(),
        ),
      ],
    );
  }

  // ---------------- presets (seconds; saved in prefs, long-press removes) ----------------

  static const _defaultPresets = [60, 300, 600, 900, 1500];
  List<int> _presets = _defaultPresets;

  Future<void> _loadPresets() async {
    final p = await SharedPreferences.getInstance();
    final saved = p.getStringList('timer_presets');
    if (saved != null && mounted) {
      setState(() => _presets = saved.map(int.tryParse).whereType<int>().where((s) => s > 0).toList());
    }
  }

  Future<void> _savePresets() async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList('timer_presets', _presets.map((s) => '$s').toList());
  }

  static String presetText(int sec) {
    final h = sec ~/ 3600, m = (sec ~/ 60) % 60, s = sec % 60;
    if (h > 0) return m == 0 ? '$h h' : '${h}h ${m}m';
    if (s == 0) return '$m min';
    return m == 0 ? '$s s' : '${m}m ${s}s';
  }

  void _addPreset() {
    final sec = _draftMs ~/ 1000;
    if (sec <= 0 || _presets.contains(sec)) return;
    HapticFeedback.lightImpact();
    setState(() => _presets = [..._presets, sec]..sort());
    unawaited(_savePresets());
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Saved ${presetText(sec)} preset')));
  }

  void _removePreset(int sec) {
    HapticFeedback.mediumImpact();
    final before = _presets;
    setState(() => _presets = [..._presets]..remove(sec));
    unawaited(_savePresets());
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('Removed ${presetText(sec)}'),
      action: SnackBarAction(label: 'Undo', onPressed: () {
        setState(() => _presets = before);
        unawaited(_savePresets());
      }),
    ));
  }

  Widget _idleView() {
    final c = AppColors.of(context);
    final accent = accentOf(context);
    final draftSec = _draftMs ~/ 1000;

    Widget unit(String t) => Padding(
          padding: const EdgeInsets.only(left: 2, right: 6, top: 8),
          child: Text(t, style: TextStyle(color: c.dim, fontSize: 15)),
        );

    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                height: 64.0 * 3,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Row(
                    children: [
                      Expanded(
                        child: DialWheel(controller: _hc, count: 24, value: _h, onChanged: (v) => setState(() => _h = v)),
                      ),
                      unit('h'),
                      Expanded(
                        child: DialWheel(controller: _mc, count: 60, value: _m, onChanged: (v) => setState(() => _m = v)),
                      ),
                      unit('m'),
                      Expanded(
                        child: DialWheel(controller: _sc, count: 60, value: _s, onChanged: (v) => setState(() => _s = v)),
                      ),
                      unit('s'),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 28),
              Text('PRESETS · TAP TO START', style: AppType.caps(c.faint)),
              const SizedBox(height: 10),
              // Presets: tap = start right away, long-press = remove, + = save the wheels' time.
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.page),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final sec in _presets)
                      GestureDetector(
                        onLongPress: () => _removePreset(sec),
                        child: ActionChip(
                          label: Text(presetText(sec)),
                          tooltip: 'Start ${presetText(sec)} · long-press to remove',
                          shape: StadiumBorder(side: BorderSide(color: c.outline)),
                          backgroundColor: c.surface,
                          labelStyle: TextStyle(color: c.text, fontWeight: FontWeight.w500),
                          onPressed: () {
                            HapticFeedback.lightImpact();
                            setState(() {
                              _h = sec ~/ 3600;
                              _m = (sec ~/ 60) % 60;
                              _s = sec % 60;
                            });
                            _start(sec * 1000);
                          },
                        ),
                      ),
                    if (draftSec > 0 && !_presets.contains(draftSec))
                      ActionChip(
                        avatar: Icon(Icons.add_rounded, size: 18, color: accent),
                        label: Text('Save ${presetText(draftSec)}'),
                        shape: StadiumBorder(side: BorderSide(color: accent.withValues(alpha: 0.5))),
                        backgroundColor: accent.withValues(alpha: 0.10),
                        labelStyle: TextStyle(color: accent, fontWeight: FontWeight.w500),
                        onPressed: _addPreset,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _runningView() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = accentOf(context);
    final dim = dimOf(context);

    return Center(
      child: AspectRatio(
        aspectRatio: 1,
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: RepaintBoundary(
            child: ValueListenableBuilder<int>(
              valueListenable: _remaining,
              builder: (context, ms, _) => CustomPaint(
                painter: WatchDialPainter(
                  lit: _total > 0 ? ms / _total : 0, // ticks switch off as time passes
                  litColor: _isPaused ? dim : accent,
                  isDark: isDark,
                  dots: [
                    // seconds left: sweeps backwards once a minute, inside the ticks
                    DialDot(
                      turn: (ms % 60000) / 60000,
                      radius: 0.775,
                      size: 0.030,
                      color: _isPaused ? dim : hueShift(accent, 150),
                    ),
                    DialDot(
                      turn: _total > 0 ? (ms / _total).clamp(0.0, 1.0) : 0,
                      radius: WatchDialPainter.tickRing,
                      size: 0.042,
                      color: _isPaused ? dim : accent,
                    ),
                  ],
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FittedBox(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 60),
                          child: Text(fmt(ms), style: bigDigits(context, 60)),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _isPaused
                            ? 'Paused'
                            : 'Ends ${DateFormat('h:mm a').format(DateTime.fromMillisecondsSinceEpoch(_end))}',
                        style: TextStyle(color: dim, fontSize: 14),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _controls() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = accentOf(context);
    final fg = Theme.of(context).colorScheme.onSurface;
    final softBg = softSurfaceOf(context);
    final onAccent = isDark ? Colors.black : Colors.white;

    if (_isIdle) {
      return Center(
        child: RoundButton(
          size: 80,
          bg: accent,
          onTap: _draftMs > 0 ? () => _start(_draftMs) : null,
          child: Icon(Icons.play_arrow_rounded, size: 40, color: onAccent),
        ),
      );
    }
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        RoundButton(size: 64, bg: softBg, onTap: _cancel, child: Icon(Icons.close_rounded, color: fg)),
        RoundButton(
          size: 80,
          bg: accent,
          onTap: _pauseResume,
          child: Icon(_isRunning ? Icons.pause_rounded : Icons.play_arrow_rounded,
              size: 40, color: onAccent),
        ),
        RoundButton(
          size: 64,
          bg: softBg,
          onTap: _addMinute,
          child: Text('+1:00', style: TextStyle(color: fg, fontWeight: FontWeight.w500)),
        ),
      ],
    );
  }
}
