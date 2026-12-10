// lib/stats/stats_engine.dart
// Turns the native ring log into sessions, days, score, streaks and badges; and today's-plan history
// into plan stats. Pure Dart (no Flutter) so it is easy to unit test.
import 'dart:convert';
import 'dart:math' as math;
import '../models/day_plan.dart';

/// Today's-plan history -> kept rate, streak, last 4 weeks. Positive-only: a skipped day just doesn't count up.
class PlanStats {
  final Map<String, DayPlan> plans;
  final DateTime now;

  /// Days with a plan whose main thing got done, out of closed days with a plan (last 30 days).
  late final int planned, kept;

  /// Days in a row (ending today or yesterday) with the main thing done.
  late final int streak;

  /// Last 28 days, oldest first: null = no plan, else the plan.
  late final List<(DateTime, DayPlan?)> last28;

  PlanStats(this.plans, {DateTime? now}) : now = now ?? DateTime.now() {
    final today = DateTime(this.now.year, this.now.month, this.now.day);
    var p = 0, k = 0;
    for (var i = 0; i < 30; i++) {
      final d = DateTime(today.year, today.month, today.day - i);
      final plan = plans[DayPlan.keyOf(d)];
      if (plan == null) continue;
      final done = plan.main.done;
      // Today still open doesn't count against you.
      if (i == 0 && !done && plan.status == PlanStatus.open) continue;
      p++;
      if (done) k++;
    }
    planned = p;
    kept = k;

    var s = 0;
    for (var i = 0; i < 400; i++) {
      final d = DateTime(today.year, today.month, today.day - i);
      final plan = plans[DayPlan.keyOf(d)];
      final done = plan?.main.done ?? false;
      if (done) {
        s++;
      } else if (i == 0) {
        continue; // today not done yet: the streak still stands from yesterday
      } else {
        break;
      }
    }
    streak = s;
    last28 = [
      for (var i = 27; i >= 0; i--)
        () {
          final d = DateTime(today.year, today.month, today.day - i);
          return (d, plans[DayPlan.keyOf(d)]);
        }(),
    ];
  }

  bool get isEmpty => plans.isEmpty;

  /// 0..1, or null if nothing closed yet.
  double? get rate => planned == 0 ? null : kept / planned;

  /// "Promise Keeper": 7 days in a row with the main thing done.
  bool get promiseKeeper => streak >= 7;
}

/// One logged event (see RingLog.kt).
class RingEvent {
  final int t; // ms
  final String type; // ring | snooze | off | auto (rang unanswered, auto-silenced) | wakeok (passed wake-up check)
  final int alarmId, groupId;
  final int run; // start of this run / morning (ms)
  final bool single;
  final bool fromSnooze; // ring came from a snooze
  final bool recheck; // ring came from an unanswered wake-up check
  final int snoozeMin;

  const RingEvent({
    required this.t,
    required this.type,
    required this.alarmId,
    required this.groupId,
    required this.run,
    this.single = true,
    this.fromSnooze = false,
    this.recheck = false,
    this.snoozeMin = 0,
  });

  factory RingEvent.fromJson(Map<String, dynamic> j) => RingEvent(
        t: (j['t'] as num).toInt(),
        type: j['type'] as String,
        alarmId: (j['a'] as num?)?.toInt() ?? -1,
        groupId: (j['g'] as num?)?.toInt() ?? -1,
        run: (j['run'] as num?)?.toInt() ?? (j['t'] as num).toInt(),
        single: j['single'] as bool? ?? true,
        fromSnooze: j['snz'] as bool? ?? false,
        recheck: j['rc'] as bool? ?? false,
        snoozeMin: (j['min'] as num?)?.toInt() ?? 0,
      );

  static List<RingEvent> listFromJson(String raw) {
    final out = <RingEvent>[];
    for (final o in (jsonDecode(raw) as List)) {
      try {
        out.add(RingEvent.fromJson((o as Map).cast<String, dynamic>()));
      } catch (_) {} // skip broken entries
    }
    out.sort((a, b) => a.t.compareTo(b.t));
    return out;
  }
}

/// Points.
const int kCleanWake = 100; // woke on the first ring
const int kLateWake = 60; // got up eventually
const int kSnoozePenalty = 15;
const int kExtraRingPenalty = 10;
const int kFastBonus = 20; // reacted within 30 s
const int kFastMs = 30 * 1000;

/// One run of a group (single alarm, or one morning of an interval series).
class Session {
  final int groupId;
  final DateTime start;
  final bool single;
  final List<RingEvent> events;

  // Everything is computed once here (one pass over the events), not on every read:
  // the Stats page reads these hundreds of times per build.
  late final int rings, alarmRings, snoozes, extraRings, rechecks, score;
  late final DateTime? firstRingAt;

  /// Last turn-off of the run = when you got up.
  late final DateTime? wokeAt;

  /// Time from the first ring to your first reaction (snooze / off).
  late final Duration? reaction;

  /// Single: snoozed at all. Series: snoozed, or a later alarm of the run rang.
  /// Also: fell back asleep after a wake-up check, or the ring went unanswered until auto-silence.
  late final bool sleptThrough;

  /// Answered "I'm up" on a wake-up check.
  late final bool wakeCheckPassed;

  /// Rang until auto-silence with nobody turning it off.
  late final bool unanswered;

  /// Woke on the first ring and turned it off.
  late final bool clean;
  late final bool fast;

  Session(this.groupId, this.start, this.single, this.events) {
    var r = 0, ar = 0, sn = 0, rc = 0;
    var ok = false, auto = false;
    int? firstRing, lastOff, firstAction;
    for (final e in events) {
      switch (e.type) {
        case 'ring':
          r++;
          if (!e.fromSnooze) ar++;
          if (e.recheck) rc++;
          firstRing ??= e.t;
        case 'snooze':
          sn++;
        case 'off':
          lastOff = e.t;
        case 'wakeok':
          ok = true;
        case 'auto':
          auto = true;
      }
      // Reaction = your first snooze / off (a wake check pass or auto-silence isn't one).
      if ((e.type == 'snooze' || e.type == 'off') && firstRing != null && e.t >= firstRing) firstAction ??= e.t;
    }
    rings = r;
    alarmRings = ar;
    snoozes = sn;
    rechecks = rc;
    extraRings = single ? 0 : math.max(0, ar - 1);
    firstRingAt = firstRing == null ? null : DateTime.fromMillisecondsSinceEpoch(firstRing);
    wokeAt = lastOff == null ? null : DateTime.fromMillisecondsSinceEpoch(lastOff);
    reaction = (firstRing == null || firstAction == null) ? null : Duration(milliseconds: firstAction - firstRing);
    wakeCheckPassed = ok;
    unanswered = auto;
    sleptThrough = sn > 0 || extraRings > 0 || rc > 0 || (auto && lastOff == null);
    clean = !sleptThrough && wokeAt != null;
    fast = (reaction?.inMilliseconds ?? 1 << 30) < kFastMs;
    score = wokeAt == null
        ? 0
        : clean
            ? kCleanWake + (fast ? kFastBonus : 0) + (ok ? kWakeCheckBonus : 0)
            : math.max(0, kLateWake - kSnoozePenalty * sn - kExtraRingPenalty * (extraRings + rc));
  }
}

/// Bonus for answering a wake-up check (only on an otherwise clean morning).
const int kWakeCheckBonus = 10;

class DayStats {
  final DateTime date; // midnight
  final List<Session> sessions;
  late final int rings, snoozes, extraRings, sleptThrough, cleanWakes, score;
  late final bool clean;

  /// When you got up: turn-off of the day's first session.
  late final DateTime? wokeAt;

  DayStats(this.date, this.sessions) {
    var r = 0, sn = 0, ex = 0, st = 0, cw = 0, sc = 0;
    for (final s in sessions) {
      r += s.rings;
      sn += s.snoozes;
      ex += s.extraRings;
      sc += s.score;
      if (s.sleptThrough) st++;
      if (s.clean) cw++;
    }
    rings = r;
    snoozes = sn;
    extraRings = ex;
    sleptThrough = st;
    cleanWakes = cw;
    score = sc;
    clean = sessions.isNotEmpty && cw == sessions.length;
    wokeAt = sessions.isEmpty ? null : sessions.first.wokeAt;
  }
}

class Achievement {
  final String id, title, hint;
  final bool unlocked;
  const Achievement(this.id, this.title, this.hint, this.unlocked);
}

class Stats {
  final List<Session> sessions;
  final List<DayStats> days; // oldest first, only days with alarms
  final DateTime now;

  final Map<DateTime, DayStats> _byDate;
  late final int totalXp, streak, bestStreak;

  /// Streak if today ends clean (cached natively for the "Good morning" screen after OFF).
  late final int streakIfCleanToday;

  /// Non-clean days forgiven by the grace rule (see [_walk]).
  late final Set<DateTime> graceDays;
  late final List<Achievement> badges;

  /// One non-clean day per 7 days doesn't break a running streak (it just doesn't add to it).
  static const graceEvery = 7;

  /// Walks [days] (oldest first) -> (current streak, best streak, grace days).
  /// A grace day only protects a streak that's running (cur > 0); there's nothing to save otherwise.
  static (int, int, Set<DateTime>) _walk(Iterable<DayStats> days) {
    var cur = 0, best = 0;
    final grace = <DateTime>{};
    DateTime? lastGrace;
    for (final d in days) {
      if (d.clean) {
        cur++;
      } else if (cur > 0 && (lastGrace == null || d.date.difference(lastGrace).inDays >= graceEvery)) {
        grace.add(d.date);
        lastGrace = d.date;
      } else {
        cur = 0;
      }
      best = math.max(best, cur);
    }
    return (cur, best, grace);
  }

  /// The newest grace day if it's within the last week (for "1 grace day used this week").
  DateTime? get recentGrace {
    if (graceDays.isEmpty) return null;
    final g = graceDays.reduce((a, b) => a.isAfter(b) ? a : b);
    return dayOf(now).difference(g).inDays < graceEvery ? g : null;
  }

  /// Wake-up times (minutes after midnight) of the last [n] days with a turn-off.
  List<int> wakeMinutes(int n) => [
        for (final (_, d) in lastDays(n))
          if (d?.wokeAt != null) d!.wokeAt!.hour * 60 + d.wokeAt!.minute,
      ];

  /// Average wake-up time over 14 days (minutes after midnight), or null with fewer than 2 mornings.
  int? get avgWake {
    final m = wakeMinutes(14);
    if (m.length < 2) return null;
    return (m.reduce((a, b) => a + b) / m.length).round();
  }

  /// How steady your wake-up time is: standard deviation in minutes over 14 days (null if < 3 mornings).
  int? get wakeSpread {
    final m = wakeMinutes(14);
    if (m.length < 3) return null;
    final avg = m.reduce((a, b) => a + b) / m.length;
    final variance = m.map((x) => (x - avg) * (x - avg)).reduce((a, b) => a + b) / m.length;
    return math.sqrt(variance).round();
  }

  /// Snoozes in the last 7 days vs the 7 before: (this week, last week).
  (int, int) get snoozeTrend {
    final last14 = lastDays(14);
    int sum(Iterable<(DateTime, DayStats?)> d) => d.fold(0, (a, e) => a + (e.$2?.snoozes ?? 0));
    return (sum(last14.skip(7)), sum(last14.take(7)));
  }

  /// Share of mornings (last 30 days) that were clean, 0..1, or null if none.
  double? get cleanRate {
    final d = lastDays(30).map((e) => e.$2).whereType<DayStats>().toList();
    if (d.isEmpty) return null;
    return d.where((x) => x.clean).length / d.length;
  }

  /// Weekday (1 = Mon) with the most clean mornings, or null.
  int? get bestWeekday {
    final count = <int, int>{};
    for (final d in days) {
      if (d.clean) count[d.date.weekday] = (count[d.date.weekday] ?? 0) + 1;
    }
    if (count.isEmpty) return null;
    return count.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  }

  Stats._(this.sessions, this.days, this.now) : _byDate = {for (final d in days) d.date: d} {
    var xp = 0;
    var comeback = false;
    for (var i = 0; i < days.length; i++) {
      final d = days[i];
      xp += d.score;
      if (i > 0 && d.clean && !days[i - 1].clean) comeback = true;
    }
    final (cur, best, grace) = _walk(days);
    totalXp = xp;
    bestStreak = best;
    streak = cur; // run of clean days ending at the newest day (grace days don't break it)
    graceDays = grace;
    streakIfCleanToday = streakIfCleanOn(dayOf(now));
    badges = [
      Achievement('first_ring', 'First Ring', 'Wake up on the first ring', sessions.any((s) => s.clean)),
      Achievement('lightning', 'Lightning', 'Turn an alarm off within 10 s',
          sessions.any((s) => s.clean && (s.reaction?.inSeconds ?? 99) < 10)),
      Achievement('early_bird', 'Early Bird', 'Get up before 6:00 on the first ring',
          sessions.any((s) => s.clean && s.wokeAt!.hour < 6)),
      Achievement('comeback', 'Comeback', 'A clean morning right after a sleepy one', comeback),
      Achievement('week', 'No-Snooze Week', '7 clean days in a row', best >= 7),
      Achievement('iron', 'Iron Will', '30 clean days in a row', best >= 30),
      Achievement('checked', 'Up and At \'Em', 'Pass 5 wake-up checks', sessions.where((s) => s.wakeCheckPassed).length >= 5),
    ];
  }

  factory Stats.fromEvents(List<RingEvent> events, {DateTime? now}) {
    final byKey = <String, List<RingEvent>>{};
    for (final e in events) {
      byKey.putIfAbsent('${e.groupId}@${e.run}', () => []).add(e);
    }
    final sessions = byKey.values.map((evs) {
      evs.sort((a, b) => a.t.compareTo(b.t));
      final first = evs.first;
      return Session(first.groupId, DateTime.fromMillisecondsSinceEpoch(first.run), first.single, evs);
    }).toList()
      ..sort((a, b) => a.start.compareTo(b.start));

    final byDay = <DateTime, List<Session>>{};
    for (final s in sessions) {
      byDay.putIfAbsent(dayOf(s.start), () => []).add(s);
    }
    final days = byDay.entries.map((e) => DayStats(e.key, e.value)).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    return Stats._(sessions, days, now ?? DateTime.now());
  }

  static DateTime dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

  /// Streak if [day] ends clean, counting the logged days before it as they are.
  int streakIfCleanOn(DateTime day) {
    final d0 = dayOf(day);
    return _walk([
      ...days.where((d) => d.date.isBefore(d0)),
      DayStats(d0, [_cleanPlaceholder(d0)]),
    ]).$1;
  }

  /// A made-up clean session on [day] (ring + off), to ask "what if today ends clean?".
  static Session _cleanPlaceholder(DateTime day) {
    final t = day.millisecondsSinceEpoch;
    return Session(-1, day, true, [
      RingEvent(t: t, type: 'ring', alarmId: -1, groupId: -1, run: t),
      RingEvent(t: t + 1, type: 'off', alarmId: -1, groupId: -1, run: t),
    ]);
  }

  bool get isEmpty => sessions.isEmpty;

  DayStats? day(DateTime d) => _byDate[dayOf(d)];

  int get level => math.sqrt(totalXp / 100).floor();
  int xpForLevel(int l) => l * l * 100;

  /// 0..1 progress from the current level to the next.
  double get levelProgress {
    final lo = xpForLevel(level), hi = xpForLevel(level + 1);
    return ((totalXp - lo) / (hi - lo)).clamp(0.0, 1.0);
  }

  /// Stats for the last [n] calendar days (oldest first), empty days included as null.
  List<(DateTime, DayStats?)> lastDays(int n) {
    final today = dayOf(now);
    return [
      for (var i = n - 1; i >= 0; i--)
        () {
          final d = DateTime(today.year, today.month, today.day - i);
          return (d, day(d));
        }(),
    ];
  }
}
