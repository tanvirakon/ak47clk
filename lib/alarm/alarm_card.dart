// lib/alarm/alarm_card.dart
// One card in the Alarm list: a single alarm (big time) or an interval group (expandable chips).
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../clock_widgets.dart';
import '../models/alarm_group.dart';

class AlarmCard extends StatelessWidget {
  final AlarmGroup group;
  final bool selecting, selected;
  final VoidCallback onTap, onSwitch;
  final VoidCallback? onLongPress;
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
  });

  /// "Daily" / "Sat, Mon" / "Once", or the snooze / skip status while one is active.
  static String repeatSub(AlarmGroup g) {
    if (g.isSnoozed) {
      return 'Snoozed · rings ${DateFormat('h:mm a').format(DateTime.fromMillisecondsSinceEpoch(g.snoozeAt!))}';
    }
    if (g.isSkipping && g.skipAt > 0) {
      return 'Skipping ${AlarmGroup.dayWord(DateTime.fromMillisecondsSinceEpoch(g.skipAt))}';
    }
    return AlarmGroup.repeatText(g.days);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? const Color(0xFF1E1F23) : const Color(0xFFF3F4F7);
    final fg = isDark ? Colors.white : Colors.black87;
    final dim = isDark ? Colors.white54 : Colors.black54;

    // Long-press = select mode (delete); swiping left/right always changes tabs.
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(color: cardColor, borderRadius: BorderRadius.circular(24)),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onLongPress: onLongPress,
          onTap: onTap,
          child: group.single ? _singleContent(context, fg, dim) : _intervalContent(context, isDark, fg, dim),
        ),
      ),
    );
  }

  Widget _trailing() => selecting ? _SelectMark(selected: selected) : BouncySwitch(value: group.switchOn, onChanged: (_) => onSwitch());

  Widget _intervalContent(BuildContext context, bool isDark, Color fg, Color dim) {
    final bright = group.switchOn && !group.isSkipping; // skipped = switch on, text dimmed

    // Subtitle: "every 10 min · 7 alarms · Daily"
    String subtitle = '${group.alarms.length} alarm${group.alarms.length == 1 ? '' : 's'}';
    if (group.isInterval) {
      subtitle = 'every ${group.interval} min · $subtitle';
      if (group.crossesMidnight) subtitle += ' · overnight';
    }
    subtitle += ' · ${repeatSub(group)}';

    final timeStyle = TextStyle(fontSize: 34, fontWeight: FontWeight.w300, color: bright ? fg : dim);
    final periodStyle = TextStyle(fontSize: 13, color: dim);
    // Same visual weight as a single alarm: "6:00 AM – 7:00 AM" big, details below.
    final Widget title = group.isInterval
        ? FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                for (final (i, (h, m)) in [(group.fromHour!, group.fromMinute!), (group.toHour!, group.toMinute!)]
                    .indexed) ...[
                  if (i == 1) Text(' – ', style: timeStyle.copyWith(color: dim)),
                  Text(DateFormat('h:mm').format(DateTime(2000, 1, 1, h, m)), style: timeStyle),
                  const SizedBox(width: 4),
                  Text(DateFormat('a').format(DateTime(2000, 1, 1, h, m)), style: periodStyle),
                ],
              ],
            ),
          )
        : Text(group.title, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w300, color: bright ? fg : dim));

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 12, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    title,
                    const SizedBox(height: 2),
                    Text(subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: group.isSnoozed ? accentOf(context) : dim, fontSize: 13)),
                  ],
                ),
              ),
              if (!selecting)
                AnimatedRotation(
                  turns: group.isExpanded ? 0.5 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: Icon(Icons.expand_more_rounded, color: dim),
                ),
              _trailing(),
            ],
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            child: group.isExpanded
                ? Padding(
                    padding: const EdgeInsets.only(top: 14, right: 8),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [for (final a in group.alarms) _alarmChip(a, isDark, dim)],
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }

  /// Card body for a normal alarm: big time, label / repeat, switch.
  Widget _singleContent(BuildContext context, Color fg, Color dim) {
    final bright = group.switchOn && !group.isSkipping;
    final a = group.alarms.isNotEmpty ? group.alarms.first : null;
    final dt = DateTime(2000, 1, 1, a?.hour ?? 0, a?.minute ?? 0);
    final sub = (group.label?.isNotEmpty ?? false) ? '${group.label} · ${repeatSub(group)}' : repeatSub(group);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 12, 14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(DateFormat('h:mm').format(dt),
                          style: TextStyle(fontSize: 38, fontWeight: FontWeight.w300, color: bright ? fg : dim)),
                      const SizedBox(width: 6),
                      Text(DateFormat('a').format(dt), style: TextStyle(fontSize: 14, color: dim)),
                    ],
                  ),
                ),
                const SizedBox(height: 2),
                // Picked weekdays read faster as a letter row; status text (snooze/skip/Once/Daily) stays text.
                if (group.repeats && group.days != AlarmGroup.daily && !group.isSnoozed && !group.isSkipping)
                  Row(
                    children: [
                      if (group.label?.isNotEmpty ?? false)
                        Flexible(
                          child: Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: Text(group.label!,
                                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: dim, fontSize: 13)),
                          ),
                        ),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Opacity(opacity: bright ? 1 : 0.5, child: _DayLetters(days: group.days, dim: dim)),
                        ),
                      ),
                    ],
                  )
                else
                  Text(sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: group.isSnoozed ? accentOf(context) : dim, fontSize: 13)),
              ],
            ),
          ),
          _trailing(),
        ],
      ),
    );
  }

  Widget _alarmChip(Alarm alarm, bool isDark, Color dim) {
    return Container(
      padding: const EdgeInsets.only(left: 12, right: 4),
      decoration: BoxDecoration(
        color: isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(alarm.formattedTime, style: const TextStyle(fontSize: 13)),
          IconButton(
            visualDensity: VisualDensity.compact,
            iconSize: 16,
            icon: Icon(Icons.close, color: dim),
            onPressed: () => onDeleteAlarm(alarm),
          ),
        ],
      ),
    );
  }
}

/// S M T W T F S, ringing days in accent (Sat → Fri like the picker).
class _DayLetters extends StatelessWidget {
  final int days;
  final Color dim;
  const _DayLetters({required this.days, required this.dim});

  @override
  Widget build(BuildContext context) {
    final accent = accentOf(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (bit, name) in AlarmGroup.weekOrder)
          Padding(
            padding: const EdgeInsets.only(right: 7),
            child: Text(name[0],
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: days & (1 << bit) != 0 ? FontWeight.w700 : FontWeight.w400,
                  color: days & (1 << bit) != 0 ? accent : dim.withValues(alpha: 0.5),
                )),
          ),
      ],
    );
  }
}

/// Round check marker shown in place of the switch while selecting.
class _SelectMark extends StatelessWidget {
  final bool selected;
  const _SelectMark({required this.selected});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      width: 60,
      height: 48,
      child: Center(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: selected ? accentOf(context) : (isDark ? Colors.white24 : Colors.black12),
          ),
          child: selected ? Icon(Icons.check_rounded, size: 18, color: isDark ? Colors.black : Colors.white) : null,
        ),
      ),
    );
  }
}
