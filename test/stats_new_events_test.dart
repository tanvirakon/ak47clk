// Stats engine with the wake-up features: recheck rings, auto-silence, wake-check passes; and plan stats.
import 'package:first_ring/models/day_plan.dart';
import 'package:first_ring/stats/stats_engine.dart';
import 'package:flutter_test/flutter_test.dart';

RingEvent ev(String type, DateTime t, {bool snz = false, bool rc = false}) => RingEvent(
      t: t.millisecondsSinceEpoch,
      type: type,
      alarmId: 10,
      groupId: 1,
      run: DateTime(t.year, t.month, t.day, 7).millisecondsSinceEpoch,
      fromSnooze: snz,
      recheck: rc,
    );

void main() {
  final day = DateTime(2026, 12, 10);
  DateTime at(int h, int m, [int s = 0]) => DateTime(day.year, day.month, day.day, h, m, s);

  test('wake-check pass on a clean morning adds a bonus', () {
    final s = Stats.fromEvents([
      ev('ring', at(7, 0)),
      ev('off', at(7, 0, 5)),
      ev('wakeok', at(7, 5, 20)),
    ], now: at(9, 0));
    final session = s.sessions.single;
    expect(session.clean, isTrue);
    expect(session.wakeCheckPassed, isTrue);
    expect(session.reaction, const Duration(seconds: 5)); // the wake check isn't the reaction
    expect(session.score, kCleanWake + kFastBonus + kWakeCheckBonus);
  });

  test('falling back asleep after a wake-up check = slept through', () {
    final s = Stats.fromEvents([
      ev('ring', at(7, 0)),
      ev('off', at(7, 0, 10)),
      ev('ring', at(7, 6, 30), snz: true, rc: true), // check not answered: rang again
      ev('off', at(7, 7)),
    ], now: at(9, 0));
    final session = s.sessions.single;
    expect(session.rechecks, 1);
    expect(session.sleptThrough, isTrue);
    expect(session.clean, isFalse);
    expect(session.alarmRings, 1); // the re-ring isn't a new alarm ring
  });

  test('a ring nobody answered (auto-silence) is not a wake-up', () {
    final s = Stats.fromEvents([ev('ring', at(7, 0)), ev('auto', at(7, 10))], now: at(9, 0));
    final session = s.sessions.single;
    expect(session.unanswered, isTrue);
    expect(session.wokeAt, isNull);
    expect(session.score, 0);
    expect(session.reaction, isNull);
    expect(s.days.single.clean, isFalse);
  });

  test('insights: average wake, spread, snooze trend', () {
    final events = <RingEvent>[];
    for (var i = 0; i < 5; i++) {
      final d = DateTime(2026, 12, 6 + i);
      events
        ..add(RingEvent(t: DateTime(d.year, d.month, d.day, 7).millisecondsSinceEpoch, type: 'ring', alarmId: 1, groupId: 1,
            run: DateTime(d.year, d.month, d.day, 7).millisecondsSinceEpoch))
        ..add(RingEvent(t: DateTime(d.year, d.month, d.day, 7, i * 2).millisecondsSinceEpoch, type: 'off', alarmId: 1,
            groupId: 1, run: DateTime(d.year, d.month, d.day, 7).millisecondsSinceEpoch));
    }
    final s = Stats.fromEvents(events, now: DateTime(2026, 12, 10, 12));
    expect(s.avgWake, 7 * 60 + 4); // 7:00, 7:02, 7:04, 7:06, 7:08
    expect(s.wakeSpread, 3); // sqrt(8) ≈ 2.8
    expect(s.snoozeTrend, (0, 0));
    expect(s.cleanRate, 1.0);
  });

  group('PlanStats', () {
    DayPlan plan(String day, {bool done = false, PlanStatus status = PlanStatus.open}) =>
        DayPlan(day: day, main: PlanItem('Thing', done: done), status: status);

    test('kept rate ignores today while it is still open', () {
      final p = PlanStats({
        '2026-12-08': plan('2026-12-08', done: true, status: PlanStatus.done),
        '2026-12-09': plan('2026-12-09', status: PlanStatus.skipped),
        '2026-12-10': plan('2026-12-10'), // today, open
      }, now: DateTime(2026, 12, 10, 12));
      expect(p.planned, 2);
      expect(p.kept, 1);
      expect(p.rate, 0.5);
    });

    test('streak counts done days back from yesterday when today is still open', () {
      final p = PlanStats({
        for (var d = 3; d <= 9; d++) '2026-12-0$d': plan('2026-12-0$d', done: true, status: PlanStatus.done),
        '2026-12-10': plan('2026-12-10'),
      }, now: DateTime(2026, 12, 10, 12));
      expect(p.streak, 7);
      expect(p.promiseKeeper, isTrue);
      expect(p.last28.length, 28);
      expect(p.last28.last.$1, DateTime(2026, 12, 10));
    });

    test('a missed day ends the streak', () {
      final p = PlanStats({
        '2026-12-07': plan('2026-12-07', done: true),
        '2026-12-09': plan('2026-12-09', done: true),
        '2026-12-10': plan('2026-12-10', done: true),
      }, now: DateTime(2026, 12, 10, 20));
      expect(p.streak, 2);
    });
  });
}
