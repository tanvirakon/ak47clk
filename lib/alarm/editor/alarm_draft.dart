// lib/alarm/editor/alarm_draft.dart
// What the alarm editor edits. The Alarm page keeps one draft, so the Single/Series choice and the
// series settings are remembered between opens.
import 'package:flutter/material.dart';
import '../../models/alarm_group.dart';

class AlarmDraft {
  bool single = true;
  TimeOfDay singleTime = TimeOfDay.now();
  String label = '';
  int days = 0; // repeat bitmask (0 = Once), shared by single + series
  TimeOfDay from, to;
  int interval = 5;
  AlarmOpts opts = const AlarmOpts();

  AlarmDraft()
      : from = TimeOfDay.now(),
        to = TimeOfDay(hour: (TimeOfDay.now().hour + 1) % 24, minute: TimeOfDay.now().minute);

  /// Fresh fields for "add" (options from Settings > Alarm defaults), or prefilled from [edit].
  void reset({AlarmGroup? edit, AlarmOpts defaults = const AlarmOpts(), TimeOfDay? at}) {
    if (edit != null && edit.alarms.isNotEmpty) {
      single = edit.single || !edit.isInterval;
      label = edit.label ?? '';
      days = edit.days;
      opts = edit.opts;
      if (single) {
        singleTime = TimeOfDay(hour: edit.alarms.first.hour, minute: edit.alarms.first.minute);
      } else {
        from = TimeOfDay(hour: edit.fromHour!, minute: edit.fromMinute!);
        to = TimeOfDay(hour: edit.toHour!, minute: edit.toMinute!);
        interval = edit.interval!;
      }
    } else {
      singleTime = at ?? TimeOfDay.now();
      label = '';
      days = 0;
      opts = defaults;
    }
  }

  /// Minutes of the series run (wraps past midnight), 0 if start == end.
  int get spanMinutes {
    final a = from.hour * 60 + from.minute, b = to.hour * 60 + to.minute;
    return (b - a + 1440) % 1440;
  }

  /// How many rings the series makes (same rule as native AlarmStore.intervalTimes).
  int get ringCount => interval <= 0 ? 1 : spanMinutes ~/ interval + 1;

  /// The time the alarm (or series) starts ringing.
  TimeOfDay get startTime => single ? singleTime : from;

  /// Morning alarm (4:00–11:59): where wake-up tasks make sense.
  bool get isMorning => startTime.hour >= 4 && startTime.hour < 12;

  String? get cleanLabel {
    final l = label.trim();
    return l.isEmpty ? null : l;
  }
}
