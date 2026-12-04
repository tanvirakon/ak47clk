// lib/alarm/alarm_card.dart
// One card in the Alarm list. Layout for both kinds: days in small caps → big time → chips
// (label, interval, count, snooze / skip status), switch on the right. Interval groups expand
// to show every ring.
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

  /// Top line: "SAT · MON · TUE" / "DAILY" / "ONCE · TOMORROW".
  static String daysLine(AlarmGroup g) {
    if (g.days == AlarmGroup.daily) return 'DAILY';
    if (g.days != 0) {
      return AlarmGroup.weekOrder.where((d) => g.days & (1 << d.$1) != 0).map((d) => d.$2.toUpperCase()).join(' · ');
    }
    final next = g.isEnabled && g.nextAt != null ? DateTime.fromMillisecondsSinceEpoch(g.nextAt!) : null;
    return next == null ? 'ONCE' : 'ONCE · ${AlarmGroup.dayWord(next).toUpperCase()}';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : Colors.black87;
    final dim = dimOf(context);
    final bright = group.switchOn && !group.isSkipping; // skipped = switch on, text dimmed

    // Long-press = select mode (delete); swiping left/right always changes tabs.
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(color: softSurfaceOf(context), borderRadius: BorderRadius.circular(24)),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onLongPress: onLongPress,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            daysLine(group),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: capsLabel(bright ? accentOf(context) : dim),
                          ),
                          const SizedBox(height: 4),
                          _time(fg, dim, bright),
                          ..._chips(context, isDark, dim),
                        ],
                      ),
                    ),
                    if (!group.single && !selecting)
                      AnimatedRotation(
                        turns: group.isExpanded ? 0.5 : 0,
                        duration: const Duration(milliseconds: 200),
                        child: Icon(Icons.expand_more_rounded, color: dim),
                      ),
                    selecting
                        ? _SelectMark(selected: selected)
                        : BouncySwitch(value: group.switchOn, onChanged: (_) => onSwitch()),
                  ],
                ),
                if (!group.single)
                  AnimatedSize(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOut,
                    child:
                        group.isExpanded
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
          ),
        ),
      ),
    );
  }

  /// Big time: "6:30 AM" for a single alarm, "6:00 AM – 7:00 AM" for a series.
  Widget _time(Color fg, Color dim, bool bright) {
    final big = TextStyle(
      fontSize: group.single ? 40 : 34,
      height: 1.1,
      fontWeight: FontWeight.w300,
      color: bright ? fg : dim,
    );
    final period = TextStyle(fontSize: 13, color: dim);
    List<Widget> part(int h, int m) {
      final dt = DateTime(2000, 1, 1, h, m);
      return [
        Text(DateFormat('h:mm').format(dt), style: big),
        const SizedBox(width: 4),
        Text(DateFormat('a').format(dt), style: period),
      ];
    }

    final List<Widget> children;
    if (group.isInterval) {
      children = [
        ...part(group.fromHour!, group.fromMinute!),
        Text(' – ', style: big.copyWith(color: dim)),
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
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: children,
      ),
    );
  }

  /// Chip row under the time; empty (no gap) for a plain single alarm.
  List<Widget> _chips(BuildContext context, bool isDark, Color dim) {
    final accent = accentOf(context);
    final bg = isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.05);
    final chips = <Widget>[
      if (group.isSnoozed)
        _Chip(
          icon: Icons.snooze_rounded,
          text: 'SNOOZED · ${DateFormat('h:mm a').format(DateTime.fromMillisecondsSinceEpoch(group.snoozeAt!))}',
          fg: accent,
          bg: accent.withValues(alpha: 0.15),
        ),
      if (group.isSkipping && group.skipAt > 0)
        _Chip(
          icon: Icons.event_busy_outlined,
          text: 'SKIPPING ${AlarmGroup.dayWord(DateTime.fromMillisecondsSinceEpoch(group.skipAt)).toUpperCase()}',
          fg: accent,
          bg: accent.withValues(alpha: 0.15),
        ),
      if (group.label?.isNotEmpty ?? false)
        _Chip(icon: Icons.label_outline_rounded, text: group.label!, fg: dim, bg: bg, caps: false),
      if (group.isInterval) _Chip(icon: Icons.repeat_rounded, text: 'EVERY ${group.interval} MIN', fg: dim, bg: bg),
      if (!group.single)
        _Chip(text: '${group.alarms.length} ALARM${group.alarms.length == 1 ? '' : 'S'}', fg: dim, bg: bg),
      if (group.crossesMidnight) _Chip(icon: Icons.bedtime_outlined, text: 'OVERNIGHT', fg: dim, bg: bg),
    ];
    if (chips.isEmpty) return const [];
    return [const SizedBox(height: 10), Wrap(spacing: 6, runSpacing: 6, children: chips)];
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
            tooltip: 'Delete ${alarm.formattedTime}',
            icon: Icon(Icons.close, color: dim),
            onPressed: () => onDeleteAlarm(alarm),
          ),
        ],
      ),
    );
  }
}

/// Small rounded tag: optional icon + short (usually caps) text.
class _Chip extends StatelessWidget {
  final IconData? icon;
  final String text;
  final Color fg, bg;
  final bool caps;
  const _Chip({this.icon, required this.text, required this.fg, required this.bg, this.caps = true});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 14, color: fg), const SizedBox(width: 4)],
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: caps ? capsLabel(fg).copyWith(letterSpacing: 0.8) : TextStyle(color: fg, fontSize: 12),
            ),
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
