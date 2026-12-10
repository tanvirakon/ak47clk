// lib/alarm/editor/editor_sheets.dart
// Option sheets of the alarm editor: sound, snooze, wake-up check, wake-up tasks.
// Each returns the edited options (or null if dismissed without changes).
import 'package:flutter/material.dart';
import '../../models/alarm_group.dart';
import '../../platform/native_api.dart';
import '../../ui/ui.dart';

/// Sound: tone, loud mode (volume), fade-in.
Future<AlarmOpts?> showSoundSheet(BuildContext context, AlarmOpts opts) {
  var o = opts;
  return showAppSheet<AlarmOpts>(
    context,
    title: 'Sound',
    builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
      final c = AppColors.of(ctx);
      final accent = Theme.of(ctx).colorScheme.primary;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            RowGroup(children: [
              ListRow(
                icon: Icons.music_note_outlined,
                title: 'Tone',
                subtitle: o.toneName ?? (o.tone == null ? 'Default (from Settings)' : 'Custom tone'),
                onTap: () async {
                  final picked = await NativeApi.pickAlarmTone(current: o.tone);
                  if (picked != null) {
                    set(() => o = o.copyWith(tone: picked.uri, toneName: picked.uri == null ? null : picked.name));
                  }
                },
              ),
              ListRow(
                icon: Icons.campaign_outlined,
                title: 'Loud mode',
                subtitle: o.loud
                    ? 'Rings at ${o.volume}% even if your alarm volume is lower'
                    : 'Uses your phone\'s alarm volume',
                trailing: Switch(
                  value: o.loud,
                  onChanged: (v) => set(() => o = o.copyWith(volume: v ? 90 : null)),
                ),
              ),
            ]),
            if (o.loud) ...[
              const SizedBox(height: Space.s),
              Row(
                children: [
                  Icon(Icons.volume_down_rounded, color: c.dim),
                  Expanded(
                    child: Slider(
                      value: (o.volume ?? 90).toDouble(),
                      min: 10,
                      max: 100,
                      divisions: 9,
                      label: '${o.volume}%',
                      activeColor: accent,
                      onChanged: (v) => set(() => o = o.copyWith(volume: v.round())),
                    ),
                  ),
                  Icon(Icons.volume_up_rounded, color: c.dim),
                ],
              ),
            ],
            const SectionHeader('Rise gently', subtitle: 'Starts quiet and gets louder'),
            ChoicePills<int>(
              options: const [(0, 'Off'), (30, '30 s'), (60, '1 min'), (120, '2 min'), (300, '5 min')],
              selected: o.fadeInSec,
              onChanged: (v) => set(() => o = o.copyWith(fadeInSec: v)),
            ),
            const SizedBox(height: Space.xl),
            PillButton('Done', onPressed: () => Navigator.pop(ctx, o)),
          ],
        ),
      );
    }),
  );
}

/// Snooze length + how many times.
Future<AlarmOpts?> showSnoozeSheet(BuildContext context, AlarmOpts opts) {
  var o = opts;
  return showAppSheet<AlarmOpts>(
    context,
    title: 'Snooze',
    subtitle: 'Fewer snoozes = an easier morning. Your stats will thank you.',
    builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const SectionHeader('Length', padding: EdgeInsets.fromLTRB(4, Space.s, 4, Space.s)),
            ChoicePills<int>(
              options: const [(0, 'No snooze'), (5, '5 min'), (10, '10 min'), (15, '15 min'), (20, '20 min'), (30, '30 min')],
              selected: o.snoozeMin,
              onChanged: (v) => set(() => o = o.copyWith(snoozeMin: v)),
            ),
            if (o.snoozeMin > 0) ...[
              const SectionHeader('How many times'),
              ChoicePills<int>(
                options: const [(0, 'Unlimited'), (1, 'Once'), (2, '2×'), (3, '3×'), (5, '5×')],
                selected: o.maxSnoozes,
                onChanged: (v) => set(() => o = o.copyWith(maxSnoozes: v)),
              ),
            ],
            const SizedBox(height: Space.xl),
            PillButton('Done', onPressed: () => Navigator.pop(ctx, o)),
          ],
        ),
      );
    }),
  );
}

/// Wake-up check: "Still up?" N minutes after OFF.
Future<int?> showWakeCheckSheet(BuildContext context, int current) => showAppSheet<int>(
      context,
      title: 'Wake-up check',
      subtitle: 'After you turn the alarm off, a "Still up?" notice appears. '
          'No tap within 90 seconds and the alarm rings again.',
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (m, t, s) in const [
            (0, 'Off', 'No check'),
            (3, 'After 3 min', 'Catches falling back asleep right away'),
            (5, 'After 5 min', 'A good default'),
            (10, 'After 10 min', 'For slow starters'),
          ])
            SheetOption(
              icon: m == 0 ? Icons.notifications_off_outlined : Icons.verified_user_outlined,
              title: t,
              subtitle: s,
              selected: current == m,
              onTap: () => Navigator.pop(ctx, m),
            ),
        ],
      ),
    );

/// Wake-up tasks: math sums and/or typing, in order. Max 3 tasks.
Future<List<Barrier>?> showBarrierSheet(BuildContext context, List<Barrier> current) {
  final tasks = List<Barrier>.of(current);
  final phraseCtl = <int, TextEditingController>{};
  final retired = <TextEditingController>[];
  TextEditingController ctl(int i) =>
      phraseCtl.putIfAbsent(i, () => TextEditingController(text: tasks[i].phrase ?? ''));

  return showAppSheet<List<Barrier>>(
    context,
    title: 'Wake-up tasks',
    subtitle: 'Finish these before the alarm turns off. Best for morning alarms.',
    builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
      final c = AppColors.of(ctx);
      final accent = Theme.of(ctx).colorScheme.primary;

      List<Barrier> result() => [
            for (var i = 0; i < tasks.length; i++)
              tasks[i].isMath ? tasks[i] : Barrier.typingTask(phrase: ctl(i).text.trim().isEmpty ? null : ctl(i).text.trim()),
          ];

      Widget taskCard(int i) {
        final b = tasks[i];
        return Padding(
          padding: const EdgeInsets.only(bottom: Space.m),
          child: AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(b.isMath ? Icons.calculate_outlined : Icons.keyboard_alt_outlined, color: accent),
                    const SizedBox(width: Space.m),
                    Expanded(
                      child: Text('${i + 1}. ${b.isMath ? 'Solve sums' : 'Type a phrase'}',
                          style: AppType.body.copyWith(color: c.text)),
                    ),
                    IconButton(
                      tooltip: 'Remove',
                      icon: Icon(Icons.close_rounded, color: c.dim),
                      onPressed: () => set(() {
                        // Keep what was typed in the other tasks, then rebuild controllers (indexes moved).
                        final kept = result()..removeAt(i);
                        tasks
                          ..clear()
                          ..addAll(kept);
                        retired.addAll(phraseCtl.values); // still attached this frame: dispose at the end
                        phraseCtl.clear();
                      }),
                    ),
                  ],
                ),
                const SizedBox(height: Space.s),
                if (b.isMath) ...[
                  Text('Like 4821 + 1376 or 7210 − 2589. Plus and minus only.',
                      style: AppType.sub.copyWith(color: c.dim)),
                  const SizedBox(height: Space.m),
                  ChoicePills<int>(
                    options: const [(1, '1 sum'), (2, '2'), (3, '3'), (4, '4'), (5, '5')],
                    selected: b.count,
                    onChanged: (v) => set(() => tasks[i] = Barrier.mathTask(count: v)),
                  ),
                ] else ...[
                  TextField(
                    controller: ctl(i),
                    maxLength: 120,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      hintText: 'Your own phrase, e.g. "Let\'s do it"',
                      counterText: '',
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text('Leave empty for a random motivational quote each morning.',
                      style: AppType.sub.copyWith(color: c.dim)),
                ],
              ],
            ),
          ),
        );
      }

      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < tasks.length; i++) taskCard(i),
            if (tasks.length < 3)
              Row(
                children: [
                  Expanded(
                    child: PillButton.outlined('Math', icon: Icons.add_rounded,
                        onPressed: () => set(() => tasks.add(const Barrier.mathTask()))),
                  ),
                  const SizedBox(width: Space.m),
                  Expanded(
                    child: PillButton.outlined('Typing', icon: Icons.add_rounded,
                        onPressed: () => set(() => tasks.add(const Barrier.typingTask()))),
                  ),
                ],
              ),
            if (tasks.isNotEmpty) ...[
              const SizedBox(height: Space.s),
              PillButton.text('Try it now', icon: Icons.play_arrow_rounded, color: accent,
                  onPressed: () => NativeApi.previewBarriers(result())),
            ],
            const SizedBox(height: Space.m),
            PillButton('Done', onPressed: () => Navigator.pop(ctx, result())),
          ],
        ),
      );
    }),
  ).whenComplete(() {
    // After the sheet's closing animation nothing is attached any more.
    Future.delayed(const Duration(milliseconds: 500), () {
      for (final t in [...phraseCtl.values, ...retired]) {
        t.dispose();
      }
    });
  });
}
