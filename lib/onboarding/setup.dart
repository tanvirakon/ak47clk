// lib/onboarding/setup.dart
// Permission setup shared by onboarding, the Alarm-tab setup chip and Settings:
// what each permission is for, which are still missing, and the "Finish setting up" sheet.
import 'dart:async';
import 'package:flutter/material.dart';
import '../platform/native_api.dart';
import '../ui/ui.dart';

class PermissionStep {
  final IconData icon;
  final String title;

  /// Full reason, shown on the onboarding page.
  final String why;

  /// One line, shown in the setup sheet.
  final String short;

  /// Without it alarms can fail or be late: the chip turns amber.
  final bool critical;

  const PermissionStep(this.icon, this.title, this.why, this.short, {this.critical = false});
}

/// Permission keys from native (`missingPermissions`), in display order. Unknown keys are ignored.
const permissionSteps = <String, PermissionStep>{
  'notifications': PermissionStep(
    Icons.notifications_active_outlined,
    'Let alarms be heard',
    'Android needs this to show a ringing alarm, plus the timer and stopwatch in your notification bar.',
    'Shows the ringing alarm and the timer',
    critical: true,
  ),
  'exactAlarm': PermissionStep(
    Icons.alarm_on_outlined,
    'Ring right on time',
    'Without "Alarms & reminders", Android may delay an alarm by several minutes to save battery.',
    'So alarms are never late',
    critical: true,
  ),
  'fullScreen': PermissionStep(
    Icons.fullscreen_rounded,
    'Wake up the screen',
    'Lets the ring screen open over the lock screen, instead of only a small notification.',
    'Opens the ring screen on the lock screen',
  ),
  'overlay': PermissionStep(
    Icons.layers_outlined,
    'Open over other apps',
    'So the alarm can take over the screen even while you\'re using another app.',
    'Shows the alarm on top of other apps',
  ),
  'battery': PermissionStep(
    Icons.battery_charging_full_rounded,
    'Keep running overnight',
    'Some phones close apps in the background to save battery. This keeps your alarms safe while you sleep.',
    'Stops the phone from killing alarms',
  ),
  'miuiLockScreen': PermissionStep(
    Icons.lock_outline_rounded,
    'One more for Xiaomi',
    'Xiaomi phones hide two switches. On the next screen, turn on:\n'
        '•  Show on Lock screen\n'
        '•  Display pop-up windows while running in the background',
    'Show on lock screen + pop-up windows',
  ),
};

/// Which permissions are still missing. One shared list for every screen that shows setup state.
class SetupStatus {
  static final ValueNotifier<List<String>> missing = ValueNotifier(const []);

  /// Re-reads from native. Returns true if the list changed. Never throws.
  static Future<bool> refresh() async {
    try {
      final list = (await NativeApi.missingPermissions()).where(permissionSteps.containsKey).toList();
      if (list.join(',') != missing.value.join(',')) {
        missing.value = list;
        return true;
      }
    } catch (_) {}
    return false;
  }

  /// Re-check now and once more a moment later (some phones report the new state late).
  static void refreshSoon() {
    unawaited(refresh());
    Future.delayed(const Duration(milliseconds: 800), refresh);
  }

  static Timer? _watch;

  /// Opens the settings screen / system dialog for [key]. Some of them are dialogs over the app
  /// (e.g. battery) that don't resume it when closed, so poll every second for up to 30 s.
  static Future<void> open(String key) async {
    try {
      await NativeApi.openPermission(key);
    } catch (_) {}
    _watch?.cancel();
    var ticks = 0;
    _watch = Timer.periodic(const Duration(seconds: 1), (t) async {
      if (++ticks > 30 || await refresh()) t.cancel();
    });
  }

  static bool get hasCritical => missing.value.any((k) => permissionSteps[k]!.critical);
}

/// Amber when something critical is missing, otherwise the accent.
Color setupColorOf(BuildContext context, {required bool critical}) =>
    critical ? AppColors.of(context).warn : Theme.of(context).colorScheme.primary;

/// Small pill for the Alarm tab header: "Setup · 2". Hidden when nothing is missing.
class SetupChip extends StatelessWidget {
  const SetupChip({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<String>>(
      valueListenable: SetupStatus.missing,
      builder: (context, missing, _) {
        final show = missing.isNotEmpty;
        final color = setupColorOf(context, critical: SetupStatus.hasCritical);
        return AnimatedSwitcher(
          duration: Motion.normal,
          transitionBuilder: (c, a) => FadeTransition(opacity: a, child: ScaleTransition(scale: a, child: c)),
          child: !show
              ? const SizedBox.shrink(key: ValueKey('none'))
              : Semantics(
                  key: const ValueKey('chip'),
                  button: true,
                  label: 'Finish setting up, ${missing.length} left',
                  excludeSemantics: true,
                  child: Material(
                    color: color.withValues(alpha: 0.14),
                    shape: const StadiumBorder(),
                    child: InkWell(
                      customBorder: const StadiumBorder(),
                      onTap: () => showSetupSheet(context),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(10, 6, 12, 6),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(SetupStatus.hasCritical ? Icons.error_outline_rounded : Icons.tune_rounded,
                                size: 16, color: color),
                            const SizedBox(width: 6),
                            Text('Setup · ${missing.length}',
                                style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w600)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
        );
      },
    );
  }
}

/// "Finish setting up" checklist. Rows granted while it's open get a tick instead of vanishing.
Future<void> showSetupSheet(BuildContext context) {
  final keys = List.of(SetupStatus.missing.value);
  return showAppSheet<void>(
    context,
    builder: (c) => ValueListenableBuilder<List<String>>(
      valueListenable: SetupStatus.missing,
      builder: (c, missing, _) {
        final colors = AppColors.of(c);
        final done = keys.where((k) => !missing.contains(k)).length;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.l),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _SetupRing(done: done, total: keys.length),
              const SizedBox(height: 14),
              Text(done == keys.length ? 'All set' : 'Finish setting up',
                  style: AppType.title.copyWith(fontSize: 22, color: colors.text)),
              const SizedBox(height: 4),
              Text('So every alarm rings on time', style: AppType.sub.copyWith(color: colors.dim, fontSize: 14)),
              const SizedBox(height: Space.l),
              AppCard(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: [
                    for (final k in keys)
                      _SetupRow(step: permissionSteps[k]!, granted: !missing.contains(k), onTap: () => SetupStatus.open(k)),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

class _SetupRow extends StatelessWidget {
  final PermissionStep step;
  final bool granted;
  final VoidCallback onTap;
  const _SetupRow({required this.step, required this.granted, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final iconColor = setupColorOf(context, critical: step.critical);
    return InkWell(
      onTap: granted ? null : onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.m, Space.m),
        child: Row(
          children: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              transitionBuilder: (w, a) => ScaleTransition(scale: a, child: w),
              child: granted
                  ? Icon(Icons.check_circle_rounded, key: const ValueKey('ok'), color: c.ok)
                  : Icon(step.icon, key: const ValueKey('todo'), color: iconColor),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 300),
                opacity: granted ? 0.5 : 1,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(step.title, style: AppType.body.copyWith(color: c.text)),
                    const SizedBox(height: 2),
                    Text(step.short, style: AppType.sub.copyWith(color: c.dim)),
                  ],
                ),
              ),
            ),
            if (!granted) Icon(Icons.chevron_right_rounded, color: c.faint),
          ],
        ),
      ),
    );
  }
}

/// "2/5" inside a progress ring.
class _SetupRing extends StatelessWidget {
  final int done, total;
  const _SetupRing({required this.done, required this.total});

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return SizedBox.square(
      dimension: 76,
      child: Stack(
        fit: StackFit.expand,
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(end: total == 0 ? 1 : done / total),
            duration: const Duration(milliseconds: 500),
            curve: Motion.standard,
            builder: (_, v, __) => CircularProgressIndicator(
              value: v,
              strokeWidth: 6,
              strokeCap: StrokeCap.round,
              color: accent,
              backgroundColor: accent.withValues(alpha: 0.15),
            ),
          ),
          Center(
            child: Text('$done/$total',
                style: AppType.stat().copyWith(fontSize: 20, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}
