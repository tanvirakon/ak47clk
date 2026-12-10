// lib/models/bedtime.dart
// Bedtime schedule (Bedtime tab). The maths lives here (pure, unit-tested); native only stores the
// computed bedtimes and posts the reminders (Bedtime.kt).

/// Minutes after midnight helpers.
String fmtMinutes(int m) {
  final h = (m ~/ 60) % 24, mi = m % 60;
  final ap = h < 12 ? 'AM' : 'PM';
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return '$h12:${mi.toString().padLeft(2, '0')} $ap';
}

/// "7h 30m" / "8h"
String fmtDuration(int minutes) {
  final h = minutes ~/ 60, m = minutes % 60;
  if (h == 0) return '${m}m';
  return m == 0 ? '${h}h' : '${h}h ${m}m';
}

class BedtimeConfig {
  /// Reminders on.
  final bool enabled;

  /// Wake time on weekdays (Mon–Fri) and on weekends (Sat, Sun), minutes after midnight.
  final int wakeWeekday, wakeWeekend;

  /// Separate weekend wake time.
  final bool weekendDiffers;

  /// Sleep goal in minutes (6–10 h).
  final int sleepGoal;
  final bool windDown;
  final int windDownMin;
  final bool remind;

  const BedtimeConfig({
    this.enabled = false,
    this.wakeWeekday = 7 * 60,
    this.wakeWeekend = 8 * 60 + 30,
    this.weekendDiffers = false,
    this.sleepGoal = 8 * 60,
    this.windDown = true,
    this.windDownMin = 30,
    this.remind = true,
  });

  /// Minutes it usually takes to fall asleep (used for cycle suggestions).
  static const fallAsleep = 15;

  /// One sleep cycle.
  static const cycle = 90;

  int wakeFor(int weekday) => weekendDiffers && (weekday == DateTime.saturday || weekday == DateTime.sunday)
      ? wakeWeekend
      : wakeWeekday;

  /// Bedtime the evening before waking on [weekday] (minutes after midnight, can be negative = previous day).
  int bedtimeBefore(int weekday) => wakeFor(weekday) - sleepGoal;

  /// Bedtime for the night that STARTS on day-of-week index [dow] (0 = Sunday .. 6 = Saturday), in minutes
  /// after that day's midnight (may be ≥ 1440 when it's after midnight). This is what native stores.
  int bedtimeForNightStarting(int dow) {
    // The morning after a night starting on Sunday (0) is Monday (weekday 1), ..., Saturday (6) -> Sunday (7).
    final morning = dow == 6 ? DateTime.sunday : dow + 1;
    return 1440 + bedtimeBefore(morning);
  }

  /// Native config: bedtimes[0..6] for nights starting Sun..Sat.
  List<int> get bedtimes => [for (var d = 0; d < 7; d++) bedtimeForNightStarting(d)];

  /// Tonight's bedtime (night starting on [now]'s date), minutes after midnight (may be ≥ 1440).
  int tonight(DateTime now) => bedtimeForNightStarting(now.weekday % 7);

  /// Bed times that fit whole sleep cycles before waking at [wake]: 6, 5, 4 cycles (latest last).
  static List<int> cycleBedtimes(int wake) =>
      [for (final n in const [6, 5, 4]) ((wake - fallAsleep - n * cycle) % 1440 + 1440) % 1440];

  /// Wake times that fit whole cycles when going to sleep at [now] (4, 5, 6 cycles).
  static List<DateTime> cycleWakeTimes(DateTime now) =>
      [for (final n in const [4, 5, 6]) now.add(Duration(minutes: fallAsleep + n * cycle))];

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'wakeWeekday': wakeWeekday,
        'wakeWeekend': wakeWeekend,
        'weekendDiffers': weekendDiffers,
        'sleepGoal': sleepGoal,
        'windDown': windDown,
        'windDownMin': windDownMin,
        'remind': remind,
        'bedtimes': bedtimes,
      };

  factory BedtimeConfig.fromJson(Map<String, dynamic> j) {
    const d = BedtimeConfig();
    return BedtimeConfig(
      enabled: j['enabled'] as bool? ?? d.enabled,
      wakeWeekday: (j['wakeWeekday'] as num?)?.toInt() ?? d.wakeWeekday,
      wakeWeekend: (j['wakeWeekend'] as num?)?.toInt() ?? d.wakeWeekend,
      weekendDiffers: j['weekendDiffers'] as bool? ?? d.weekendDiffers,
      sleepGoal: (j['sleepGoal'] as num?)?.toInt() ?? d.sleepGoal,
      windDown: j['windDown'] as bool? ?? d.windDown,
      windDownMin: (j['windDownMin'] as num?)?.toInt() ?? d.windDownMin,
      remind: j['remind'] as bool? ?? d.remind,
    );
  }

  BedtimeConfig copyWith({
    bool? enabled,
    int? wakeWeekday,
    int? wakeWeekend,
    bool? weekendDiffers,
    int? sleepGoal,
    bool? windDown,
    int? windDownMin,
    bool? remind,
  }) =>
      BedtimeConfig(
        enabled: enabled ?? this.enabled,
        wakeWeekday: wakeWeekday ?? this.wakeWeekday,
        wakeWeekend: wakeWeekend ?? this.wakeWeekend,
        weekendDiffers: weekendDiffers ?? this.weekendDiffers,
        sleepGoal: sleepGoal ?? this.sleepGoal,
        windDown: windDown ?? this.windDown,
        windDownMin: windDownMin ?? this.windDownMin,
        remind: remind ?? this.remind,
      );
}
