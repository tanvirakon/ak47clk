// lib/settings_page.dart
// Settings, grouped: Appearance · Alarm defaults · When an alarm rings · Today's plan · Setup & help · About.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'alarm/editor/editor_sheets.dart';
// import 'buttons_page.dart'; // "Buttons while ringing" switched off for now
import 'clock_widgets.dart';
import 'models/alarm_group.dart';
import 'models/bedtime.dart' show fmtMinutes;
import 'models/day_plan.dart';
import 'onboarding/setup.dart';
import 'platform/native_api.dart';
import 'theme_provider.dart';
import 'ui/ui.dart';
import 'wheel_time_picker.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  String _ringtoneName = '';
  AlarmDefaults _defaults = const AlarmDefaults();
  IntentionSettings _plan = const IntentionSettings();

  @override
  void initState() {
    super.initState();
    _loadRingtoneName();
    _loadImageName();
    _loadVibrate();
    unawaited(_loadDefaults());
    // _loadButtons(); // "Buttons while ringing" switched off for now
    unawaited(SetupStatus.refresh());
  }

  Future<void> _loadDefaults() async {
    try {
      final d = await NativeApi.getAlarmDefaults();
      final p = await NativeApi.getIntentionSettings();
      if (mounted) {
        setState(() {
          _defaults = d;
          _plan = p;
        });
      }
    } catch (_) {}
  }

  void _setDefaults(AlarmDefaults d) {
    setState(() => _defaults = d);
    unawaited(NativeApi.setAlarmDefaults(d).catchError((_) {}));
  }

  void _setPlan(IntentionSettings s) {
    setState(() => _plan = s);
    unawaited(NativeApi.setIntentionSettings(s).catchError((_) {}));
  }

  /// Vibrate while ringing (native default: on).
  bool _vibrate = true;

  Future<void> _loadVibrate() async {
    try {
      final on = await NativeApi.getVibrate();
      if (mounted) setState(() => _vibrate = on);
    } catch (_) {}
  }

  Future<void> _setVibrate(bool on) async {
    setState(() => _vibrate = on);
    try {
      await NativeApi.setVibrate(on);
    } catch (e) {
      if (!mounted) return;
      setState(() => _vibrate = !on); // revert
      _toast('Could not change vibration: $e');
    }
  }

  // "Buttons while ringing" switched off for now (see the commented-out row in build()).
  // String _buttonsSummary = 'Off';
  //
  // Future<void> _loadButtons() async {
  //   final b = await loadButtons();
  //   if (mounted) setState(() => _buttonsSummary = buttonsSummary(b));
  // }

  void _toast(String m) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m)));

  Future<void> _loadRingtoneName() async {
    try {
      final name = await NativeApi.getRingtoneName();
      if (mounted) setState(() => _ringtoneName = name ?? 'Default');
    } catch (_) {
      if (mounted) setState(() => _ringtoneName = 'Default');
    }
  }

  bool _savingVideo = false;

  /// Ring screen image name, null = none.
  String? _imageName;
  bool _savingImage = false;

  /// Native labels video ringtones "Video: name" (RingtoneStore.name).
  bool get _videoMode => _ringtoneName.startsWith('Video:');

  Future<void> _loadImageName() async {
    try {
      final name = await NativeApi.getImageName();
      if (mounted) setState(() => _imageName = name);
    } catch (_) {}
  }

  Future<String?> _chooseFrom(String title, List<(IconData, String, String, String)> options) => showAppSheet<String>(
        context,
        title: title,
        builder: (ctx) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (icon, t, sub, value) in options)
              SheetOption(icon: icon, title: t, subtitle: sub, onTap: () => Navigator.pop(ctx, value)),
          ],
        ),
      );

  /// No image yet: open the picker. Otherwise ask Change or Remove.
  Future<void> _pickImage() async {
    if (_imageName != null) {
      final choice = await _chooseFrom('Ring screen image', [
        (Icons.image_outlined, 'Change image', 'Pick another picture', 'change'),
        (Icons.delete_outline_rounded, 'Remove image', 'Back to the plain ring screen', 'remove'),
      ]);
      if (choice == null) return;
      if (choice == 'remove') {
        await NativeApi.removeImage();
        if (mounted) setState(() => _imageName = null);
        return;
      }
    }
    setState(() => _savingImage = true);
    try {
      final name = await NativeApi.pickImage();
      if (name != null && mounted) setState(() => _imageName = name);
    } catch (e) {
      final msg = e is PlatformException ? (e.message ?? 'Could not use that image') : 'Could not open picker.';
      if (mounted) _toast(msg);
    } finally {
      if (mounted) setState(() => _savingImage = false);
    }
  }

  /// Confirm, then reset everything except dark mode.
  Future<void> _reset(ThemeProvider tp) async {
    const items = [
      'Default tone → system default',
      'Alarm video / ring screen image → removed',
      'Vibration → on',
      'Alarm defaults → 10 min snooze, no fade-in',
      'Accent colour → Blue',
    ];
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset settings?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final s in items) Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Text('•  $s')),
            const SizedBox(height: 12),
            const Text('Your alarms, their own settings and dark mode stay as they are.', style: TextStyle(fontSize: 13)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Reset')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await NativeApi.resetSettings();
      await tp.setAccent(0);
    } catch (e) {
      if (mounted) _toast('Reset failed: $e');
      return;
    }
    await Future.wait([_loadRingtoneName(), _loadImageName(), _loadVibrate(), _loadDefaults()]);
    if (mounted) _toast('Settings reset');
  }

  /// Ask Tone or Video, then open the matching native picker.
  Future<void> _pickRingtone() async {
    final choice = await _chooseFrom('Default alarm sound', [
      (Icons.music_note_outlined, 'Tone', 'System alarm sounds', 'tone'),
      (Icons.movie_outlined, 'Video', 'Plays fullscreen with sound', 'video'),
    ]);
    if (choice == null) return;

    if (choice == 'video') setState(() => _savingVideo = true);
    try {
      final name = await (choice == 'video' ? NativeApi.pickVideo() : NativeApi.pickRingtone());
      if (name != null && mounted) setState(() => _ringtoneName = name);
    } catch (e) {
      // Never fail silently (PlatformException, MissingPluginException, ...)
      final msg = e is PlatformException
          ? (e.message ?? 'Could not set ringtone')
          : 'Could not open picker. Restart the app and try again.';
      if (mounted) _toast(msg);
    } finally {
      if (mounted) setState(() => _savingVideo = false);
    }
  }

  // ---------------- small sheets ----------------

  Future<void> _snoozeDefaults() async {
    final o = await showSnoozeSheet(
        context, AlarmOpts(snoozeMin: _defaults.snoozeMin == 0 ? 10 : _defaults.snoozeMin, maxSnoozes: _defaults.maxSnoozes));
    if (o == null) return;
    _setDefaults(_defaults.copyWith(snoozeMin: o.snoozeMin == 0 ? 10 : o.snoozeMin, maxSnoozes: o.snoozeMin == 0 ? 0 : o.maxSnoozes));
    if (o.snoozeMin == 0) _toast('"No snooze" is set per alarm; the default stays 10 min');
  }

  Future<void> _pickInt(String title, String? sub, List<(int, String)> options, int current, ValueChanged<int> onPick) async {
    final v = await showAppSheet<int>(
      context,
      title: title,
      subtitle: sub,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        child: ChoicePills<int>(options: options, selected: current, onChanged: (v) => Navigator.pop(ctx, v)),
      ),
    );
    if (v != null) onPick(v);
  }

  Future<void> _pickPlanTime(bool midday) async {
    final m = midday ? _plan.middayMin : _plan.nightMin;
    final t = await showWheelTimePicker(context,
        initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60), title: midday ? 'Midday check-in' : 'Evening check-in');
    if (t == null) return;
    final v = t.hour * 60 + t.minute;
    _setPlan(midday ? _plan.copyWith(middayMin: v) : _plan.copyWith(nightMin: v));
  }

  // ---------------- build ----------------

  @override
  Widget build(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);
    final c = AppColors.of(context);
    final accent = accentOf(context);
    final d = _defaults;

    return Scaffold(
      appBar: AppBar(title: Text('Settings', style: AppType.title.copyWith(color: c.text, fontSize: 20))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.xxl),
        children: [
          // Only while something is missing (same list as the Alarm tab's setup chip).
          ValueListenableBuilder<List<String>>(
            valueListenable: SetupStatus.missing,
            builder: (context, missing, _) => missing.isEmpty
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(top: Space.s),
                    child: AppCard(
                      color: setupColorOf(context, critical: SetupStatus.hasCritical).withValues(alpha: 0.10),
                      onTap: () => showSetupSheet(context),
                      child: Row(children: [
                        Icon(Icons.error_outline_rounded, color: setupColorOf(context, critical: SetupStatus.hasCritical)),
                        const SizedBox(width: Space.m),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('Finish setting up', style: AppType.body.copyWith(color: c.text)),
                            Text('${missing.length} step${missing.length == 1 ? '' : 's'} left so alarms always ring',
                                style: AppType.sub.copyWith(color: c.dim)),
                          ]),
                        ),
                        Icon(Icons.chevron_right_rounded, color: c.dim),
                      ]),
                    ),
                  ),
          ),
          const SectionHeader('Appearance'),
          RowGroup(children: [
            ListRow(
              icon: Icons.dark_mode_outlined,
              title: 'Dark mode',
              subtitle: 'The calm night look. Light is the default.',
              trailing: BouncySwitch(value: themeProvider.isDarkMode, onChanged: themeProvider.toggleTheme),
              onTap: () => themeProvider.toggleTheme(!themeProvider.isDarkMode),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.l),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Icon(Icons.palette_outlined, color: accent, size: 22),
                    const SizedBox(width: Space.l),
                    Flexible(child: Text('Accent colour', style: AppType.body.copyWith(color: c.text))),
                  ]),
                  const SizedBox(height: 14),
                  _accentPicker(themeProvider),
                ],
              ),
            ),
          ]),
          const SectionHeader('Alarm defaults', subtitle: 'Used for new alarms. Each alarm can change them.'),
          RowGroup(children: [
            ListRow(
              icon: Icons.music_note_outlined,
              title: 'Sound',
              subtitle: _savingVideo
                  ? null
                  : _ringtoneName,
              trailing: ValueListenableBuilder<int>(
                valueListenable: NativeApi.videoProgress,
                builder: (_, p, __) => _savingVideo
                    ? Text(p >= 0 ? 'Converting… $p%' : 'Saving…', style: AppType.sub.copyWith(color: c.dim))
                    : Icon(Icons.chevron_right_rounded, color: c.faint),
              ),
              onTap: _pickRingtone,
            ),
            ListRow(
              icon: Icons.snooze_rounded,
              title: 'Snooze',
              subtitle: AlarmOpts(snoozeMin: d.snoozeMin, maxSnoozes: d.maxSnoozes).snoozeText,
              onTap: _snoozeDefaults,
            ),
            ListRow(
              icon: Icons.trending_up_rounded,
              title: 'Rise gently',
              subtitle: d.fadeInSec == 0 ? 'Off · full volume at once' : 'Over ${AlarmOpts.fadeText(d.fadeInSec)}',
              onTap: () => _pickInt('Rise gently', 'New alarms start quiet and get louder', const [
                (0, 'Off'),
                (30, '30 s'),
                (60, '1 min'),
                (120, '2 min'),
                (300, '5 min'),
              ], d.fadeInSec, (v) => _setDefaults(d.copyWith(fadeInSec: v))),
            ),
            ListRow(
              icon: Icons.vibration_rounded,
              title: 'Vibrate',
              subtitle: 'Alarms and timer',
              trailing: BouncySwitch(value: _vibrate, onChanged: _setVibrate),
              onTap: () => _setVibrate(!_vibrate),
            ),
          ]),
          const SectionHeader('When an alarm rings'),
          RowGroup(children: [
            ListRow(
              icon: Icons.timer_off_outlined,
              title: 'Silence after',
              subtitle: d.autoSilenceMin == 0
                  ? 'Never · rings until you turn it off'
                  : '${d.autoSilenceMin} min if nobody turns it off · you\'ll get a "missed" notice',
              onTap: () => _pickInt('Silence after', 'An alarm nobody answers stops after this long', const [
                (5, '5 min'),
                (10, '10 min'),
                (15, '15 min'),
                (30, '30 min'),
                (0, 'Never'),
              ], d.autoSilenceMin, (v) => _setDefaults(d.copyWith(autoSilenceMin: v))),
            ),
            ListRow(
              icon: Icons.notifications_none_rounded,
              title: 'Upcoming alarm notice',
              subtitle: d.upcomingMin == 0 ? 'Off' : '${d.upcomingMin} min before, with a Skip button',
              onTap: () => _pickInt('Upcoming alarm notice', 'Up early? Skip the alarm from the notification', const [
                (0, 'Off'),
                (15, '15 min'),
                (30, '30 min'),
                (60, '1 h'),
                (120, '2 h'),
              ], d.upcomingMin, (v) => _setDefaults(d.copyWith(upcomingMin: v))),
            ),
            ListRow(
              icon: Icons.image_outlined,
              title: 'Ring screen image',
              subtitle: _savingImage
                  ? 'Saving…'
                  : _videoMode
                      ? (_imageName == null ? 'Not used while a video is the sound' : 'Hidden while a video is the sound')
                      : (_imageName ?? 'None · the night sky look'),
              onTap: _pickImage,
            ),
            // "Buttons while ringing" is switched off for now (also ButtonPrefs.ENABLED in Kotlin).
            // ListRow(
            //   title: 'Buttons while ringing',
            //   subtitle: _buttonsSummary,
            //   onTap: () async {
            //     await Navigator.push(context, MaterialPageRoute(builder: (_) => const ButtonsPage()));
            //     unawaited(_loadButtons());
            //   },
            // ),
          ]),
          const SectionHeader('Today\'s plan', subtitle: 'Check-ins on the one thing you planned'),
          RowGroup(children: [
            ListRow(
              icon: Icons.flag_outlined,
              title: 'Plan check-ins',
              subtitle: _plan.enabled ? 'Today card + midday and evening notices' : 'Off',
              trailing: BouncySwitch(value: _plan.enabled, onChanged: (v) => _setPlan(_plan.copyWith(enabled: v))),
              onTap: () => _setPlan(_plan.copyWith(enabled: !_plan.enabled)),
            ),
            ListRow(
              icon: Icons.wb_sunny_outlined,
              title: 'Midday check-in',
              subtitle: '${fmtMinutes(_plan.middayMin)} · only if it\'s not done yet',
              enabled: _plan.enabled,
              onTap: () => _pickPlanTime(true),
            ),
            ListRow(
              icon: Icons.nights_stay_outlined,
              title: 'Evening check-in',
              subtitle: '${fmtMinutes(_plan.nightMin)} · Done, not today, or move to tomorrow',
              enabled: _plan.enabled,
              onTap: () => _pickPlanTime(false),
            ),
          ]),
          const SectionHeader('Help'),
          RowGroup(children: [
            ListRow(
              icon: Icons.play_circle_outline_rounded,
              title: 'Test alarm',
              subtitle: _testLeft > 0
                  ? 'Ringing in $_testLeft s… you may lock your phone.'
                  : 'Rings in 5 seconds. You may lock your phone.',
              trailing: _testCountdown(accent),
              onTap: _testLeft > 0 ? () {} : _testAlarm,
            ),
            ListRow(
              icon: Icons.checklist_rounded,
              title: 'Permissions',
              subtitle: 'What the app needs to ring on time',
              onTap: () => showSetupSheet(context),
            ),
          ]),
          const SectionHeader('About'),
          RowGroup(children: [
            Padding(
              padding: const EdgeInsets.all(Space.l),
              child: Row(
                children: [
                  const AppLogo(size: 52),
                  const SizedBox(width: Space.l),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('First Ring', style: AppType.title.copyWith(color: c.text, fontSize: 20)),
                        const SizedBox(height: 2),
                        Text('Get up on the first ring.', style: AppType.sub.copyWith(color: c.dim)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const ListRow(
              icon: Icons.lock_outline_rounded,
              title: 'Privacy',
              subtitle: 'Everything stays on this phone. No account, no ads, no tracking.',
              chevron: false,
            ),
            ListRow(
              icon: Icons.description_outlined,
              title: 'Open-source licences',
              onTap: () => showLicensePage(
                context: context,
                applicationName: 'First Ring',
                applicationIcon: const Padding(padding: EdgeInsets.all(Space.m), child: AppLogo(size: 64)),
              ),
            ),
            ListRow(
              icon: Icons.restart_alt_rounded,
              iconColor: c.danger,
              title: 'Reset settings',
              subtitle: 'Sound, image, vibration, defaults and accent. Not your alarms.',
              onTap: () => _reset(themeProvider),
            ),
          ]),
        ],
      ),
    );
  }

  // Test alarm countdown (seconds left; 0 = idle)
  int _testLeft = 0;
  Timer? _testTimer;

  @override
  void dispose() {
    _testTimer?.cancel();
    super.dispose();
  }

  /// Play icon when idle; while waiting, a draining ring with the seconds left.
  Widget _testCountdown(Color accent) {
    return SizedBox(
      width: 32,
      height: 32,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        child: _testLeft > 0
            ? Stack(
                key: const ValueKey('count'),
                alignment: Alignment.center,
                children: [
                  TweenAnimationBuilder<double>(
                    tween: Tween(end: _testLeft / 5),
                    duration: const Duration(milliseconds: 900),
                    builder: (_, v, __) => CircularProgressIndicator(
                      value: v,
                      strokeWidth: 2.5,
                      color: accent,
                      backgroundColor: accent.withValues(alpha: 0.15),
                    ),
                  ),
                  Text('$_testLeft', style: TextStyle(color: accent, fontSize: 13, fontWeight: FontWeight.w600)),
                ],
              )
            : Icon(Icons.chevron_right_rounded, key: const ValueKey('play'), color: AppColors.of(context).faint),
      ),
    );
  }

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
      if (mounted) _toast('Could not set test alarm: $e');
    }
  }

  /// Row of colour dots; the chosen one has a ring + check.
  Widget _accentPicker(ThemeProvider tp) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Wrap(
      spacing: 14,
      runSpacing: 12,
      children: [
        for (var i = 0; i < ThemeProvider.accents.length; i++)
          Builder(builder: (_) {
            final a = ThemeProvider.accents[i];
            final color = isDark ? a.dark : a.light;
            final sel = tp.accentIndex == i;
            return Tooltip(
              message: a.name,
              child: Semantics(
                button: true,
                selected: sel,
                label: '${a.name} accent',
                child: GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    tp.setAccent(i);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 40,
                    height: 40,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: sel ? color : Colors.transparent, width: 2),
                    ),
                    child: Container(
                      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                      child: sel ? Icon(Icons.check_rounded, size: 18, color: isDark ? Colors.black : Colors.white) : null,
                    ),
                  ),
                ),
              ),
            );
          }),
      ],
    );
  }
}
