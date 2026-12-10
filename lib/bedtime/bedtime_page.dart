// lib/bedtime/bedtime_page.dart
// Bedtime tab: tonight's sleep, wake-up schedule + sleep goal, wind-down / bedtime reminders,
// sleep-cycle suggestions, naps. Settings are stored natively (Bedtime.kt), which posts the reminders.
// No sleep tracking: this is planning, not measuring.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../clock_widgets.dart';
import '../models/alarm_group.dart';
import '../models/bedtime.dart';
import '../platform/native_api.dart';
import '../ui/ui.dart';
import '../wheel_time_picker.dart';

class BedtimePage extends StatefulWidget {
  const BedtimePage({super.key});

  @override
  State<BedtimePage> createState() => _BedtimePageState();
}

class _BedtimePageState extends State<BedtimePage> with WidgetsBindingObserver {
  BedtimeConfig _cfg = const BedtimeConfig();
  DateTime? _nextAlarm;
  bool _loaded = false;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    NativeApi.alarmsChanged.addListener(_loadAlarm);
    unawaited(_load());
    _tick = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    NativeApi.alarmsChanged.removeListener(_loadAlarm);
    _tick?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_loadAlarm());
  }

  Future<void> _load() async {
    try {
      final cfg = await NativeApi.getBedtime();
      if (mounted) setState(() => _cfg = cfg);
    } catch (_) {}
    await _loadAlarm();
    if (mounted) setState(() => _loaded = true);
  }

  Future<void> _loadAlarm() async {
    try {
      final groups = await NativeApi.getGroups();
      final now = DateTime.now().millisecondsSinceEpoch;
      final next = groups
          .where((g) => g.isEnabled && g.nextAt != null && g.nextAt! > now)
          .map((g) => g.nextAt!)
          .fold<int?>(null, (a, b) => a == null || b < a ? b : a);
      if (mounted) setState(() => _nextAlarm = next == null ? null : DateTime.fromMillisecondsSinceEpoch(next));
    } catch (_) {}
  }

  void _set(BedtimeConfig c) {
    setState(() => _cfg = c);
    unawaited(NativeApi.setBedtime(c).catchError((_) {}));
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context)..hideCurrentSnackBar()..showSnackBar(SnackBar(content: Text(m)));

  Future<void> _pickWake(bool weekend) async {
    final m = weekend ? _cfg.wakeWeekend : _cfg.wakeWeekday;
    final t = await showWheelTimePicker(
      context,
      initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60),
      title: weekend ? 'Wake up on weekends' : (_cfg.weekendDiffers ? 'Wake up on weekdays' : 'Wake up'),
    );
    if (t == null) return;
    final v = t.hour * 60 + t.minute;
    _set(weekend ? _cfg.copyWith(wakeWeekend: v) : _cfg.copyWith(wakeWeekday: v));
  }

  /// Creates the alarm(s) that match this schedule.
  Future<void> _makeAlarms() async {
    try {
      final defaults = AlarmOpts.fromDefaults(await NativeApi.getAlarmDefaults()).copyWith(askIntention: true);
      if (_cfg.weekendDiffers) {
        await NativeApi.createSingle(
            hour: _cfg.wakeWeekday ~/ 60, minute: _cfg.wakeWeekday % 60, label: 'Wake up', days: Days.weekdays, opts: defaults);
        await NativeApi.createSingle(
            hour: _cfg.wakeWeekend ~/ 60, minute: _cfg.wakeWeekend % 60, label: 'Wake up', days: Days.weekends, opts: defaults);
        _toast('Weekday and weekend alarms set');
      } else {
        await NativeApi.createSingle(
            hour: _cfg.wakeWeekday ~/ 60, minute: _cfg.wakeWeekday % 60, label: 'Wake up', days: Days.daily, opts: defaults);
        _toast('Daily alarm set for ${fmtMinutes(_cfg.wakeWeekday)}');
      }
      NativeApi.alarmsChanged.value++; // Alarm tab reloads
    } catch (e) {
      _toast('Couldn\'t set the alarm: $e');
    }
  }

  Future<void> _alarmAt(DateTime t) async {
    try {
      final defaults = AlarmOpts.fromDefaults(await NativeApi.getAlarmDefaults());
      await NativeApi.createSingle(hour: t.hour, minute: t.minute, days: 0, opts: defaults);
      NativeApi.alarmsChanged.value++;
      _toast('Alarm set for ${DateFormat('h:mm a').format(t)}');
    } catch (e) {
      _toast('Couldn\'t set the alarm: $e');
    }
  }

  Future<void> _nap(int minutes) async {
    unawaited(HapticFeedback.lightImpact());
    try {
      await NativeApi.createNap(minutes);
      NativeApi.alarmsChanged.value++;
      _toast('Nap alarm in $minutes min. Sleep well');
    } catch (e) {
      _toast('Couldn\'t set the nap: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Scaffold(
      body: Stack(
        children: [
          const PageGlow(),
          SafeArea(
            child: !_loaded
                ? const SizedBox.shrink()
                : ListView(
                    padding: const EdgeInsets.fromLTRB(Space.page, 56, Space.page, Space.xxl),
                    children: [
                      Text('Bedtime', style: AppType.pageTitle.copyWith(color: c.text)),
                      const SizedBox(height: Space.l),
                      _tonight(c),
                      const SectionHeader('Your schedule'),
                      _schedule(c),
                      const SectionHeader('Reminders', subtitle: 'Small nudges so the morning starts the night before'),
                      _reminders(c),
                      const SectionHeader('Sleep cycles', subtitle: 'Waking at the end of a ~90 min cycle feels easier'),
                      _cycles(c),
                      const SectionHeader('Nap'),
                      _naps(c),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _tonight(AppColors c) {
    final accent = accentOf(context);
    final now = DateTime.now();
    final next = _nextAlarm;
    final tonight = _cfg.tonight(now);
    String big, sub;
    if (next != null && next.difference(now).inHours < 18) {
      final asleep = next.difference(now).inMinutes - BedtimeConfig.fallAsleep;
      big = asleep > 0 ? fmtDuration(asleep) : '—';
      sub = 'of sleep if you go to bed now · alarm ${DateFormat('h:mm a').format(next)}';
    } else {
      big = fmtDuration(_cfg.sleepGoal);
      sub = 'is your sleep goal · no alarm in the next 18 h';
    }
    return AppCard(
      padding: const EdgeInsets.all(Space.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.nightlight_round, color: accent, size: 20),
            const SizedBox(width: Space.s),
            Text('TONIGHT', style: AppType.caps(accent)),
          ]),
          const SizedBox(height: Space.m),
          GlowNumber(big, size: 48),
          const SizedBox(height: 4),
          Text(sub, style: AppType.sub.copyWith(color: c.dim, fontSize: 14)),
          const SizedBox(height: Space.l),
          Row(
            children: [
              Expanded(child: _miniStat(c, 'BEDTIME', fmtMinutes(tonight))),
              Expanded(child: _miniStat(c, 'WIND DOWN', _cfg.windDown ? fmtMinutes(tonight - _cfg.windDownMin) : 'Off')),
              Expanded(child: _miniStat(c, 'WAKE', fmtMinutes(_cfg.wakeFor(now.add(const Duration(days: 1)).weekday)))),
            ],
          ),
        ],
      ),
    );
  }

  Widget _miniStat(AppColors c, String label, String value) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppType.caps(c.faint)),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: AppType.body.copyWith(color: c.text, fontFeatures: const [FontFeature.tabularFigures()])),
          ),
        ],
      );

  Widget _schedule(AppColors c) {
    final accent = accentOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RowGroup(children: [
          ListRow(
            icon: Icons.wb_twilight_rounded,
            title: _cfg.weekendDiffers ? 'Wake up · weekdays' : 'Wake up',
            subtitle: fmtMinutes(_cfg.wakeWeekday),
            onTap: () => _pickWake(false),
          ),
          ListRow(
            icon: Icons.weekend_outlined,
            title: 'Different time on weekends',
            trailing: Switch(
              value: _cfg.weekendDiffers,
              onChanged: (v) => _set(_cfg.copyWith(weekendDiffers: v)),
            ),
            onTap: () => _set(_cfg.copyWith(weekendDiffers: !_cfg.weekendDiffers)),
          ),
          if (_cfg.weekendDiffers)
            ListRow(
              icon: Icons.wb_sunny_outlined,
              title: 'Wake up · weekends',
              subtitle: fmtMinutes(_cfg.wakeWeekend),
              onTap: () => _pickWake(true),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.s, Space.m),
            child: Row(
              children: [
                Icon(Icons.hotel_rounded, color: accent, size: 22),
                const SizedBox(width: Space.l),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Sleep goal', style: AppType.body.copyWith(color: c.text)),
                      Text('Bedtime ${fmtMinutes(_cfg.bedtimeBefore(DateTime.monday) + 1440)} on weeknights',
                          style: AppType.sub.copyWith(color: c.dim)),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Less sleep',
                  onPressed: _cfg.sleepGoal <= 360 ? null : () => _set(_cfg.copyWith(sleepGoal: _cfg.sleepGoal - 30)),
                  icon: const Icon(Icons.remove_rounded),
                ),
                Text(fmtDuration(_cfg.sleepGoal), style: AppType.body.copyWith(color: c.text)),
                IconButton(
                  tooltip: 'More sleep',
                  onPressed: _cfg.sleepGoal >= 600 ? null : () => _set(_cfg.copyWith(sleepGoal: _cfg.sleepGoal + 30)),
                  icon: const Icon(Icons.add_rounded),
                ),
              ],
            ),
          ),
        ]),
        const SizedBox(height: Space.m),
        PillButton.outlined(
          _cfg.weekendDiffers ? 'Set weekday + weekend alarms' : 'Set a daily alarm for ${fmtMinutes(_cfg.wakeWeekday)}',
          icon: Icons.alarm_add_outlined,
          onPressed: _makeAlarms,
        ),
      ],
    );
  }

  Widget _reminders(AppColors c) {
    final on = _cfg.enabled;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RowGroup(children: [
          ListRow(
            icon: Icons.notifications_active_outlined,
            title: 'Bedtime reminders',
            subtitle: on ? 'On · based on your schedule' : 'Off',
            trailing: Switch(value: on, onChanged: (v) => _set(_cfg.copyWith(enabled: v))),
            onTap: () => _set(_cfg.copyWith(enabled: !on)),
          ),
          ListRow(
            icon: Icons.self_improvement_rounded,
            title: 'Wind-down',
            subtitle: 'Time to dim the lights and put the phone away',
            enabled: on,
            trailing: Switch(value: _cfg.windDown, onChanged: on ? (v) => _set(_cfg.copyWith(windDown: v)) : null),
          ),
          ListRow(
            icon: Icons.bedtime_outlined,
            title: 'Bedtime',
            subtitle: 'A gentle nudge when it\'s time for bed',
            enabled: on,
            trailing: Switch(value: _cfg.remind, onChanged: on ? (v) => _set(_cfg.copyWith(remind: v)) : null),
          ),
        ]),
        if (on && _cfg.windDown) ...[
          const SizedBox(height: Space.m),
          Text('Wind-down starts', style: AppType.sub.copyWith(color: c.dim)),
          const SizedBox(height: Space.s),
          ChoicePills<int>(
            options: const [(15, '15 min before'), (30, '30 min'), (45, '45 min'), (60, '1 h')],
            selected: _cfg.windDownMin,
            onChanged: (v) => _set(_cfg.copyWith(windDownMin: v)),
          ),
        ],
      ],
    );
  }

  Widget _cycles(AppColors c) {
    final accent = accentOf(context);
    final now = DateTime.now();
    final wake = _cfg.wakeFor(now.add(const Duration(days: 1)).weekday);
    final beds = BedtimeConfig.cycleBedtimes(wake);
    final wakes = BedtimeConfig.cycleWakeTimes(now);
    Widget chip(String text, {VoidCallback? onTap, String? tip}) => ActionChip(
          label: Text(text),
          tooltip: tip,
          onPressed: onTap ?? () {},
          shape: StadiumBorder(side: BorderSide(color: onTap != null ? accent.withValues(alpha: 0.5) : c.outline)),
          backgroundColor: onTap != null ? accent.withValues(alpha: 0.10) : c.surface,
          labelStyle: TextStyle(color: onTap != null ? accent : c.text, fontWeight: FontWeight.w500),
        );
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('To wake at ${fmtMinutes(wake)}, go to bed at', style: AppType.body.copyWith(color: c.text)),
          const SizedBox(height: Space.s),
          Wrap(spacing: Space.s, runSpacing: Space.s, children: [for (final b in beds) chip(fmtMinutes(b))]),
          const SizedBox(height: Space.l),
          Text('Going to bed now? Wake rested at', style: AppType.body.copyWith(color: c.text)),
          const SizedBox(height: 2),
          Text('Tap one to set an alarm', style: AppType.sub.copyWith(color: c.dim)),
          const SizedBox(height: Space.s),
          Wrap(
            spacing: Space.s,
            runSpacing: Space.s,
            children: [
              for (final w in wakes)
                chip(DateFormat('h:mm a').format(w), onTap: () => _alarmAt(w), tip: 'Set an alarm for this time'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _naps(AppColors c) => Row(
        children: [
          for (final (m, label) in const [(20, 'Power nap\n20 min'), (30, 'Short\n30 min'), (90, 'Full cycle\n90 min')]) ...[
            Expanded(
              child: AppCard(
                onTap: () => _nap(m),
                padding: const EdgeInsets.symmetric(vertical: Space.l, horizontal: Space.s),
                child: Column(
                  children: [
                    Icon(Icons.airline_seat_flat_outlined, color: accentOf(context)),
                    const SizedBox(height: 6),
                    Text(label, textAlign: TextAlign.center, style: AppType.sub.copyWith(color: c.text)),
                  ],
                ),
              ),
            ),
            if (m != 90) const SizedBox(width: Space.s),
          ],
        ],
      );
}
