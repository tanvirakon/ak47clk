// lib/alarm/alarm_card.dart
// One card in the Alarm list: big time, label · repeat, status tags (snoozed / skipping / paused),
// day letters + feature icons (wake-up tasks, check, loud, plan), switch. Series expand to show every ring.
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../clock_widgets.dart';
import '../models/alarm_group.dart';
import '../ui/ui.dart';

class AlarmCard extends StatelessWidget {
  final AlarmGroup group;
  final bool selecting, selected;
  final VoidCallback onTap, onSwitch;
  final VoidCallback? onLongPress, onExpand;
  final ValueChanged<Alarm> onDeleteAlarm;

  const AlarmCard({
    super.key,
    required this.group,
    required this.selecting,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    required this.onSwitch,
    required this.onDeleteAlarm,
    this.onExpand,
  });

  /// "Daily" / "Weekdays" / "Sat, Mon" / "Once · tomorrow".
  static String repeatLine(AlarmGroup g) {
    if (g.days == Days.daily) return 'Daily';
    if (g.days == Days.weekdays) return 'Weekdays';
    if (g.days == Days.weekends) return 'Weekends';
    if (g.days != 0) return AlarmGroup.repeatText(g.days);
    final next = g.isEnabled && g.nextAt != null ? DateTime.fromMillisecondsSinceEpoch(g.nextAt!) : null;
    return next == null ? 'Once' : 'Once · ${AlarmGroup.dayWord(next)}';
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final accent = accentOf(context);
    final bright = group.switchOn && !group.isSkipping; // skipped = switch on, text dimmed
    final title = group.label?.isNotEmpty == true ? group.label! : (group.single ? 'Alarm' : 'Series');

    return Padding(
      padding: const EdgeInsets.only(bottom: Space.m),
      child: Semantics(
        label: '${_spoken()}, $title, ${repeatLine(group)}, ${group.switchOn ? 'on' : 'off'}',
        child: AppCard(
          padding: const EdgeInsets.fromLTRB(Space.l + 2, Space.l, Space.s, Space.m),
          color: selected ? accent.withValues(alpha: 0.12) : null,
          onTap: onTap,
          onLongPress: onLongPress,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: AnimatedOpacity(
                      duration: Motion.fast,
                      opacity: bright ? 1 : 0.55,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _time(c),
                          const SizedBox(height: 2),
                          Text(
                            '$title · ${repeatLine(group)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppType.sub.copyWith(color: c.dim, fontSize: 14),
                          ),
                        ],
                      ),
                    ),
                  ),
                  selecting
                      ? _SelectMark(selected: selected)
                      : Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: BouncySwitch(value: group.switchOn, onChanged: (_) => onSwitch()),
                        ),
                ],
              ),
              ..._tags(context, c, accent),
              const SizedBox(height: Space.m),
              Row(
                children: [
                  if (group.days != 0) DayLetters(days: group.days, bright: bright),
                  const Spacer(),
                  ..._featureIcons(c, bright ? accent : c.faint),
                  if (!group.single && !selecting)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: group.isExpanded ? 'Hide rings' : 'Show every ring',
                      onPressed: onExpand,
                      icon: AnimatedRotation(
                        turns: group.isExpanded ? 0.5 : 0,
                        duration: Motion.normal,
                        child: Icon(Icons.expand_more_rounded, color: c.dim),
                      ),
                    )
                  else
                    const SizedBox(width: Space.s),
                ],
              ),
              if (!group.single)
                AnimatedSize(
                  duration: Motion.normal,
                  curve: Motion.standard,
                  child: group.isExpanded
                      ? Padding(
                          padding: const EdgeInsets.only(top: Space.s, right: Space.s),
                          child: Wrap(
                            spacing: Space.s,
                            runSpacing: Space.s,
                            children: [for (final a in group.alarms) _alarmChip(a, c)],
                          ),
                        )
                      : const SizedBox(width: double.infinity),
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _spoken() => group.isInterval
      ? 'Series ${AlarmGroup.fmt(group.fromHour!, group.fromMinute!)} to ${AlarmGroup.fmt(group.toHour!, group.toMinute!)}'
      : group.title;

  /// Big time: "6:30 AM" for a single alarm, "6:00 – 7:00 AM" for a series.
  Widget _time(AppColors c) {
    final big = AppType.time(group.single ? 44 : 34, color: c.text, weight: FontWeight.w300);
    final period = TextStyle(fontSize: 14, color: c.dim, fontWeight: FontWeight.w500);
    List<Widget> part(int h, int m, {bool showPeriod = true}) {
      final dt = DateTime(2000, 1, 1, h, m);
      return [
        Text(DateFormat('h:mm').format(dt), style: big),
        if (showPeriod) ...[const SizedBox(width: 4), Text(DateFormat('a').format(dt), style: period)],
      ];
    }

    final List<Widget> children;
    if (group.isInterval) {
      final samePeriod = (group.fromHour! < 12) == (group.toHour! < 12);
      children = [
        ...part(group.fromHour!, group.fromMinute!, showPeriod: !samePeriod),
        Text(' – ', style: big.copyWith(color: c.faint)),
        ...part(group.toHour!, group.toMinute!),
      ];
    } else if (group.alarms.isNotEmpty && (group.single || group.alarms.length == 1)) {
      children = part(group.alarms.first.hour, group.alarms.first.minute);
    } else {
      children = [Text(group.title, style: big.copyWith(fontSize: 22))]; // legacy "Individual alarms"
    }
    return FittedBox(
      fit: BoxFit.scaleDown, // long ranges + large phone fonts
      alignment: Alignment.centerLeft,
      child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: children),
    );
  }

  /// Status tags under the title; none for a plain alarm.
  List<Widget> _tags(BuildContext context, AppColors c, Color accent) {
    String hm(int ms) => DateFormat('h:mm a').format(DateTime.fromMillisecondsSinceEpoch(ms));
    final tags = <Widget>[
      if (group.isSnoozed) TagChip('Snoozed · ${hm(group.snoozeAt!)}', icon: Icons.snooze_rounded, color: accent),
      if (group.isPaused)
        TagChip('Paused until ${DateFormat('EEE d MMM').format(DateTime.fromMillisecondsSinceEpoch(group.skipUntil))}',
            icon: Icons.beach_access_outlined, color: accent)
      else if (group.isSkipping && group.skipAt > 0)
        TagChip('Skipping ${AlarmGroup.dayWord(DateTime.fromMillisecondsSinceEpoch(group.skipAt))}',
            icon: Icons.event_busy_outlined, color: accent),
      if (group.isInterval) TagChip('${group.alarms.length} rings · every ${group.interval} min', icon: Icons.repeat_rounded),
      if (group.crossesMidnight) const TagChip('Overnight', icon: Icons.bedtime_outlined),
      if (group.opts.deleteAfterRing) const TagChip('Nap', icon: Icons.airline_seat_flat_outlined),
    ];
    if (tags.isEmpty) return const [];
    return [const SizedBox(height: Space.s), Wrap(spacing: 6, runSpacing: 6, children: tags)];
  }

  /// Small icons for what's special about this alarm.
  List<Widget> _featureIcons(AppColors c, Color color) {
    final o = group.opts;
    Widget icon(IconData i, String tip) => Padding(
          padding: const EdgeInsets.only(left: 6),
          child: Tooltip(message: tip, child: Icon(i, size: 17, color: color)),
        );
    return [
      if (o.barriers.isNotEmpty) icon(Icons.psychology_alt_outlined, 'Wake-up tasks: ${o.barriersText}'),
      if (o.wakeCheckMin > 0) icon(Icons.verified_user_outlined, 'Wake-up check'),
      if (o.askIntention) icon(Icons.flag_outlined, 'Asks for today\'s plan'),
      if (o.loud) icon(Icons.campaign_outlined, 'Loud mode ${o.volume}%'),
      if (o.snoozeMin == 0) icon(Icons.snooze_outlined, 'No snooze'),
    ];
  }

  Widget _alarmChip(Alarm alarm, AppColors c) {
    return Container(
      padding: const EdgeInsets.only(left: 12, right: 2),
      decoration: BoxDecoration(color: c.surfaceHigh, borderRadius: BorderRadius.circular(Radii.m)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(alarm.formattedTime, style: TextStyle(fontSize: 13, color: c.text)),
          IconButton(
            visualDensity: VisualDensity.compact,
            iconSize: 16,
            tooltip: 'Delete ${alarm.formattedTime}',
            icon: Icon(Icons.close, color: c.dim),
            onPressed: () => onDeleteAlarm(alarm),
          ),
        ],
      ),
    );
  }
}

/// Round check marker shown in place of the switch while selecting.
class _SelectMark extends StatelessWidget {
  final bool selected;
  const _SelectMark({required this.selected});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final accent = accentOf(context);
    return SizedBox(
      width: 60,
      height: 48,
      child: Center(
        child: AnimatedContainer(
          duration: Motion.fast,
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: selected ? accent : Colors.transparent,
            border: Border.all(color: selected ? accent : c.faint, width: 2),
          ),
          child: selected ? Icon(Icons.check_rounded, size: 18, color: c.bg) : null,
        ),
      ),
    );
  }
}
