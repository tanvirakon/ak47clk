// lib/onboarding/onboarding_page.dart
// First-run flow: Welcome -> one page per missing permission (only those this phone needs) -> Ready.
// Shown once; afterwards anything still missing lives in the Alarm tab's setup chip.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../alarm/alarm_page.dart';
import '../clock_widgets.dart';
import '../home_shell.dart';
import '../platform/native_api.dart';
import '../ui/ui.dart';
import 'setup.dart';

/// SharedPreferences flag: onboarding finished (or skipped through).
const onboardedPref = 'onboarded';

class OnboardingPage extends StatefulWidget {
  final SharedPreferences prefs;
  const OnboardingPage({super.key, required this.prefs});

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> with WidgetsBindingObserver {
  final _pager = PageController();
  int _page = 0;

  /// Missing permission keys when the flow started. Kept fixed so pages don't vanish once granted.
  List<String> _steps = const [];
  late final Future<void> _loaded;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SetupStatus.missing.addListener(_onMissingChanged);
    _loaded = SetupStatus.refresh().then((_) {
      if (mounted) setState(() => _steps = List.of(SetupStatus.missing.value));
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    SetupStatus.missing.removeListener(_onMissingChanged);
    _testTimer?.cancel();
    _pager.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) SetupStatus.refreshSoon();
  }

  bool _granted(String key) => !SetupStatus.missing.value.contains(key);

  /// A permission came through: tick, then move on by itself.
  void _onMissingChanged() {
    if (!mounted) return;
    setState(() {});
    final i = _page - 1;
    if (i < 0 || i >= _steps.length || !_granted(_steps[i])) return;
    unawaited(HapticFeedback.mediumImpact());
    final from = _page;
    Future.delayed(const Duration(milliseconds: 700), () {
      if (mounted && _page == from) _go(from + 1);
    });
  }

  void _go(int page) {
    unawaited(_pager.animateToPage(page, duration: const Duration(milliseconds: 380), curve: Curves.easeOutCubic));
  }

  Future<void> _finish({bool newAlarm = false}) async {
    await widget.prefs.setBool(onboardedPref, true);
    pendingNewAlarm = newAlarm;
    if (!mounted) return;
    unawaited(Navigator.of(context).pushReplacement(PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 400),
      pageBuilder: (_, __, ___) => const HomeShell(),
      transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
    )));
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _page == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _go(_page - 1);
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              _topBar(),
              Expanded(
                child: PageView(
                  controller: _pager,
                  physics: const NeverScrollableScrollPhysics(), // buttons drive it
                  onPageChanged: (i) => setState(() => _page = i),
                  children: [
                    _welcome(),
                    for (final (i, key) in _steps.indexed) _stepPage(i, key),
                    _ready(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Back arrow + progress bar on the permission pages; empty space elsewhere (keeps layout steady).
  Widget _topBar() {
    final onStep = _page >= 1 && _page <= _steps.length;
    final accent = accentOf(context);
    return SizedBox(
      height: 56,
      child: AnimatedOpacity(
        opacity: onStep ? 1 : 0,
        duration: const Duration(milliseconds: 200),
        child: IgnorePointer(
          ignoring: !onStep,
          child: Row(
            children: [
              const SizedBox(width: 4),
              IconButton(icon: const Icon(Icons.arrow_back_rounded), tooltip: 'Back', onPressed: () => _go(_page - 1)),
              const SizedBox(width: 8),
              Expanded(
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: _steps.isEmpty ? 0 : _page.clamp(1, _steps.length) / _steps.length),
                  duration: const Duration(milliseconds: 380),
                  curve: Curves.easeOutCubic,
                  builder: (_, v, __) => ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: v,
                      minHeight: 6,
                      color: accent,
                      backgroundColor: accent.withValues(alpha: 0.15),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 44,
                child: Text('${_page.clamp(1, _steps.isEmpty ? 1 : _steps.length)}/${_steps.length}',
                    style: TextStyle(color: dimOf(context), fontSize: 13, fontFeatures: const [FontFeature.tabularFigures()])),
              ),
              const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }

  /// Scrollable body (small phones / large fonts) with buttons pinned at the bottom.
  Widget _frame({required Widget body, required List<Widget> buttons, bool center = true}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 0, 28, 20),
      child: Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) => SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: box.maxHeight),
                  child: Align(alignment: center ? Alignment.center : Alignment.centerLeft, child: body),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          ...buttons,
        ],
      ),
    );
  }

  Widget _welcome() {
    final dim = dimOf(context);
    final fg = Theme.of(context).colorScheme.onSurface;
    return _frame(
      center: false,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const AppLogo(size: 44),
              const SizedBox(width: Space.m),
              Flexible(child: Text('First Ring', style: AppType.title.copyWith(fontSize: 22, color: fg))),
            ],
          ),
          const SizedBox(height: 36),
          const _LiveClock(),
          const SizedBox(height: 40),
          Text('Alarms that actually\nget you up.',
              style: TextStyle(fontSize: 32, height: 1.15, fontWeight: FontWeight.w500, color: fg)),
          const SizedBox(height: 14),
          Text('A minute of setup so every alarm rings on time, even when your phone is asleep.',
              style: TextStyle(fontSize: 16, height: 1.4, color: dim)),
        ],
      ),
      buttons: [
        PillButton(
          'Get started',
          onPressed: () async {
            await _loaded;
            _go(1); // first permission page, or Ready if nothing is missing
          },
        ),
      ],
    );
  }

  Widget _stepPage(int i, String key) {
    final step = permissionSteps[key]!;
    final granted = _granted(key);
    final dim = dimOf(context);
    return _frame(
      body: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          StepHero(icon: step.icon, done: granted),
          const SizedBox(height: 28),
          Text(step.title,
              textAlign: TextAlign.center, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w500)),
          const SizedBox(height: 12),
          Text(step.why,
              textAlign: key == 'miuiLockScreen' ? TextAlign.start : TextAlign.center,
              style: TextStyle(fontSize: 16, height: 1.45, color: dim)),
        ],
      ),
      buttons: [
        PillButton(
          granted ? 'Continue' : 'Allow',
          onPressed: granted ? () => _go(i + 2) : () => SetupStatus.open(key),
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 48,
          child: AnimatedOpacity(
            opacity: granted ? 0 : 1,
            duration: Motion.normal,
            child: PillButton.text('Not now', onPressed: granted ? null : () => _go(i + 2)),
          ),
        ),
      ],
    );
  }

  // Test alarm countdown (seconds left; 0 = idle)
  int _testLeft = 0;
  Timer? _testTimer;

  Future<void> _testAlarm() async {
    unawaited(HapticFeedback.lightImpact());
    try {
      await NativeApi.testAlarm(seconds: 5);
      if (!mounted) return;
      setState(() => _testLeft = 5);
      _testTimer?.cancel();
      _testTimer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) return t.cancel();
        setState(() => _testLeft--);
        if (_testLeft <= 0) t.cancel();
      });
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not set test alarm: $e')));
    }
  }

  Widget _ready() {
    final left = _steps.where((k) => !_granted(k)).length;
    final dim = dimOf(context);
    return _frame(
      body: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          StepHero(icon: left == 0 ? Icons.alarm_on_rounded : Icons.alarm_rounded, done: left == 0),
          const SizedBox(height: 28),
          Text(left == 0 ? 'You\'re all set' : 'Almost ready',
              textAlign: TextAlign.center, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w500)),
          const SizedBox(height: 12),
          Text(
            left == 0
                ? 'Your alarms will ring on time, even on the lock screen. Try a test alarm and lock your phone to see it.'
                : '$left step${left == 1 ? '' : 's'} left. Tap "Setup" at the top of the Alarm tab whenever you\'re ready.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, height: 1.45, color: dim),
          ),
        ],
      ),
      buttons: [
        PillButton('Set my first alarm', onPressed: () => _finish(newAlarm: true)),
        const SizedBox(height: 10),
        PillButton.outlined(
          _testLeft > 0 ? 'Rings in $_testLeft s… lock your phone' : 'Test alarm in 5 s',
          icon: _testLeft > 0 ? Icons.lock_clock_outlined : Icons.play_arrow_rounded,
          onPressed: _testLeft > 0 ? null : _testAlarm,
        ),
        const SizedBox(height: 4),
        PillButton.text('Go to app', onPressed: _finish),
      ],
    );
  }
}

/// Big current time + date for the welcome page. Ticks on the minute.
class _LiveClock extends StatefulWidget {
  const _LiveClock();

  @override
  State<_LiveClock> createState() => _LiveClockState();
}

class _LiveClockState extends State<_LiveClock> {
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  void _schedule() {
    final now = DateTime.now();
    _t = Timer(Duration(seconds: 60 - now.second, milliseconds: -now.millisecond), () {
      if (!mounted) return;
      setState(() {});
      _schedule();
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final accent = accentOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(DateFormat('EEEE, d MMM').format(now).toUpperCase(), style: capsLabel(accent)),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(DateFormat('h:mm').format(now), style: bigDigits(context, 88).copyWith(height: 1, letterSpacing: -2)),
              const SizedBox(width: 8),
              Text(DateFormat('a').format(now), style: TextStyle(fontSize: 22, color: dimOf(context))),
            ],
          ),
        ),
      ],
    );
  }
}
