// lib/models/alarm_group.dart
import 'dart:convert';
import 'package:intl/intl.dart';
import 'alarm_opts.dart';

export 'alarm_opts.dart';

/// One ring time inside a group. [id] is unique and is also the native PendingIntent request code.
class Alarm {
  final int id, hour, minute;
  const Alarm({required this.id, required this.hour, required this.minute});

  /// "7:05 AM"
  String get formattedTime => AlarmGroup.fmt(hour, minute);

  factory Alarm.fromJson(Map<String, dynamic> j) =>
      Alarm(id: j['id'] as int, hour: j['hour'] as int, minute: j['minute'] as int);
}

/// One group as stored natively (AlarmStore): a single alarm, or an interval series from→to every N min.
class AlarmGroup {
  final int id;
  final int? fromHour, fromMinute, toHour, toMinute, interval;
  final List<Alarm> alarms;
  final bool single; // normal alarm (not an interval range)
  final String? label;
  final int days; // repeat bitmask: bit = weekday % 7 (Sun 0 .. Sat 6); 0 = Once
  final int skipUntil, skipAt; // "off for next ring only"
  final int? nextAt; // next ring (epoch ms) from native, after skips
  final int? snoozeAt; // pending snooze (epoch ms)
  final AlarmOpts opts; // per-alarm ring options (sound, snooze, wake-up tasks...)
  bool isEnabled;
  bool isExpanded;

  AlarmGroup({
    required this.id,
    this.single = false,
    this.label,
    this.days = 0,
    this.skipUntil = 0,
    this.skipAt = 0,
    this.nextAt,
    this.snoozeAt,
    this.fromHour,
    this.fromMinute,
    this.toHour,
    this.toMinute,
    this.interval,
    required this.alarms,
    required this.isEnabled,
    this.opts = const AlarmOpts(),
    this.isExpanded = false,
  });

  /// Skipped far ahead (vacation / "pause all"), not just the next ring.
  bool get isPaused => isSkipping && skipUntil - DateTime.now().millisecondsSinceEpoch > 36 * 3600 * 1000;

  static const daily = 0x7F;

  bool get isInterval => fromHour != null && toHour != null && interval != null;
  bool get repeats => days != 0;
  bool get isSkipping => isEnabled && skipUntil > DateTime.now().millisecondsSinceEpoch;
  bool get isSnoozed => snoozeAt != null && snoozeAt! > DateTime.now().millisecondsSinceEpoch;

  /// Switch shows ON while enabled, or while a snooze is still waiting (even if a Once alarm already rang).
  bool get switchOn => isEnabled || isSnoozed;

  /// Chip order Sat → Fri, as (bit, short name).
  static const weekOrder = [(6, 'Sat'), (0, 'Sun'), (1, 'Mon'), (2, 'Tue'), (3, 'Wed'), (4, 'Thu'), (5, 'Fri')];

  static String repeatText(int days) {
    if (days == 0) return 'Once';
    if (days == daily) return 'Daily';
    return weekOrder.where((d) => days & (1 << d.$1) != 0).map((d) => d.$2).join(', ');
  }

  /// "today" / "tomorrow" / "Thu"
  static String dayWord(DateTime t) {
    final now = DateTime.now();
    final d = DateTime(t.year, t.month, t.day).difference(DateTime(now.year, now.month, now.day)).inDays;
    if (d == 0) return 'today';
    if (d == 1) return 'tomorrow';
    return DateFormat('EEE').format(t);
  }

  /// Next time [hour]:[minute] rings after [now] on the picked [days] (0 = once: today, else tomorrow).
  /// Same rule as native nextTrigger, without skips (for the editor preview).
  static DateTime nextRing(int hour, int minute, int days, DateTime now) {
    for (var i = 0; i < 8; i++) {
      final t = DateTime(now.year, now.month, now.day + i, hour, minute);
      if (!t.isAfter(now)) continue;
      if (days == 0 || days & (1 << (t.weekday % 7)) != 0) return t;
    }
    return DateTime(now.year, now.month, now.day + 1, hour, minute); // unreachable for valid masks
  }

  /// "in 5 min" / "in 3h 20m" / "in 2d 4h"
  static String inText(Duration d) {
    final days = d.inDays, h = d.inHours % 24, m = d.inMinutes % 60;
    if (days > 0) return 'in ${days}d ${h}h';
    if (h == 0) return 'in ${m == 0 ? 1 : m} min';
    return 'in ${h}h ${m}m';
  }

  /// True if the range wraps past midnight (e.g. 11 PM – 1 AM).
  bool get crossesMidnight => isInterval && (toHour! * 60 + toMinute!) < (fromHour! * 60 + fromMinute!);

  String get title {
    if (single && alarms.isNotEmpty) return alarms.first.formattedTime;
    if (!isInterval) return 'Individual alarms';
    return '${fmt(fromHour!, fromMinute!)} – ${fmt(toHour!, toMinute!)}';
  }

  static String fmt(int h, int m) => DateFormat('h:mm a').format(DateTime(2000, 1, 1, h, m));

  /// Minutes past midnight of the first alarm (for sorting the list by time).
  int get sortKey {
    if (isInterval) return fromHour! * 60 + fromMinute!;
    if (alarms.isEmpty) return 0;
    return alarms.first.hour * 60 + alarms.first.minute;
  }

  factory AlarmGroup.fromJson(Map<String, dynamic> j) => AlarmGroup(
        id: j['id'] as int,
        single: j['single'] as bool? ?? false,
        label: j['label'] as String?,
        days: (j['days'] as num?)?.toInt() ?? 0,
        skipUntil: (j['skipUntil'] as num?)?.toInt() ?? 0,
        skipAt: (j['skipAt'] as num?)?.toInt() ?? 0,
        nextAt: (j['nextAt'] as num?)?.toInt(),
        snoozeAt: (j['snoozeAt'] as num?)?.toInt(),
        fromHour: j['fromHour'] as int?,
        fromMinute: j['fromMinute'] as int?,
        toHour: j['toHour'] as int?,
        toMinute: j['toMinute'] as int?,
        interval: j['interval'] as int?,
        isEnabled: j['enabled'] as bool? ?? true,
        opts: AlarmOpts.fromJson(j['opts'] == null ? null : Map<String, dynamic>.from(j['opts'] as Map)),
        alarms: [for (final a in j['alarms'] as List) Alarm.fromJson(Map<String, dynamic>.from(a as Map))],
      );

  /// Parses the JSON array from native `getGroups`.
  static List<AlarmGroup> listFromJson(String raw) => [
        for (final j in jsonDecode(raw) as List) AlarmGroup.fromJson(Map<String, dynamic>.from(j as Map)),
      ];
}
