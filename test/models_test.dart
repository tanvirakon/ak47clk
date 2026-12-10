// Pure model logic: alarm options JSON, the editor draft, day plans, bedtime maths.
import 'package:first_ring/alarm/editor/alarm_draft.dart';
import 'package:first_ring/models/alarm_group.dart';
import 'package:first_ring/models/bedtime.dart';
import 'package:first_ring/models/day_plan.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AlarmOpts', () {
    test('round-trips through JSON (same keys as native)', () {
      const o = AlarmOpts(
        tone: 'content://t',
        volume: 80,
        fadeInSec: 60,
        vibrate: false,
        snoozeMin: 5,
        maxSnoozes: 2,
        barriers: [Barrier.mathTask(count: 3), Barrier.typingTask(phrase: "Let's do it")],
        wakeCheckMin: 5,
        askIntention: true,
      );
      final back = AlarmOpts.fromJson(o.toJson());
      expect(back.tone, o.tone);
      expect(back.volume, 80);
      expect(back.fadeInSec, 60);
      expect(back.vibrate, false);
      expect(back.snoozeMin, 5);
      expect(back.maxSnoozes, 2);
      expect(back.barriers, o.barriers);
      expect(back.wakeCheckMin, 5);
      expect(back.askIntention, isTrue);
    });

    test('missing JSON = old behaviour (10 min snooze, unlimited, no tasks)', () {
      final o = AlarmOpts.fromJson(null);
      expect(o.snoozeMin, 10);
      expect(o.maxSnoozes, 0);
      expect(o.barriers, isEmpty);
      expect(o.loud, isFalse);
    });

    test('unknown barrier types are dropped, empty phrase = random quote', () {
      final o = AlarmOpts.fromJson({
        'barriers': [
          {'type': 'dance'},
          {'type': 'type', 'phrase': '  '},
          {'type': 'math', 'count': 9},
        ],
      });
      expect(o.barriers, [const Barrier.typingTask(), const Barrier.mathTask(count: 5)]);
      expect(o.barriersText, 'Typing + Math ×5');
    });

    test('copyWith can clear nullable fields', () {
      const o = AlarmOpts(volume: 70, tone: 'x');
      expect(o.copyWith(volume: null).volume, isNull);
      expect(o.copyWith(volume: null).tone, 'x');
      expect(o.copyWith(fadeInSec: 30).volume, 70);
    });

    test('display texts', () {
      expect(const AlarmOpts(snoozeMin: 0).snoozeText, 'Off');
      expect(const AlarmOpts(snoozeMin: 10, maxSnoozes: 3).snoozeText, '10 min · max 3');
      expect(const AlarmOpts(volume: 80, fadeInSec: 120).soundText, 'Default tone · Loud 80% · Rises over 2 min');
    });
  });

  group('AlarmDraft', () {
    test('series ring count matches native interval expansion', () {
      final d = AlarmDraft()
        ..single = false
        ..from = const TimeOfDay(hour: 6, minute: 0)
        ..to = const TimeOfDay(hour: 7, minute: 0)
        ..interval = 10;
      expect(d.ringCount, 7);
      expect(d.spanMinutes, 60);
      d.to = const TimeOfDay(hour: 0, minute: 30);
      d.from = const TimeOfDay(hour: 23, minute: 30);
      d.interval = 30;
      expect(d.ringCount, 3); // 23:30, 0:00, 0:30
    });

    test('reset from an edited series keeps its settings and options', () {
      final g = AlarmGroup(
        id: 1,
        fromHour: 5,
        fromMinute: 30,
        toHour: 6,
        toMinute: 0,
        interval: 5,
        days: 0x3E,
        label: 'Gym',
        isEnabled: true,
        opts: const AlarmOpts(wakeCheckMin: 5),
        alarms: const [Alarm(id: 2, hour: 5, minute: 30)],
      );
      final d = AlarmDraft()..reset(edit: g);
      expect(d.single, isFalse);
      expect(d.from, const TimeOfDay(hour: 5, minute: 30));
      expect(d.interval, 5);
      expect(d.label, 'Gym');
      expect(d.opts.wakeCheckMin, 5);
      expect(d.isMorning, isTrue);
    });

    test('new alarm takes defaults and template time', () {
      final d = AlarmDraft()..reset(defaults: const AlarmOpts(snoozeMin: 5), at: const TimeOfDay(hour: 7, minute: 0));
      expect(d.opts.snoozeMin, 5);
      expect(d.singleTime, const TimeOfDay(hour: 7, minute: 0));
      expect(d.cleanLabel, isNull);
    });
  });

  group('DayPlan', () {
    test('parses native JSON and skips broken days', () {
      final m = DayPlan.mapFromJson('{"2026-12-10":{"main":{"t":"Ship it","d":true},"extras":[{"t":"Gym","d":false}],'
          '"status":"done"},"2026-12-11":{"bad":1},"2026-12-12":{"main":{"t":"Read","d":false},"from":"2026-12-11"}}');
      expect(m.keys, ['2026-12-10', '2026-12-12']);
      final p = m['2026-12-10']!;
      expect(p.status, PlanStatus.done);
      expect(p.doneCount, 1);
      expect(p.items.length, 2);
      expect(m['2026-12-12']!.from, '2026-12-11');
      expect(DayPlan.keyOf(DateTime(2026, 1, 5)), '2026-01-05');
    });
  });

  group('Bedtime', () {
    test('bedtime = wake - sleep goal, per night (Sun..Sat)', () {
      const c = BedtimeConfig(wakeWeekday: 7 * 60, sleepGoal: 8 * 60);
      // Night starting Sunday -> Monday 7:00 -> bed 23:00 Sunday (1380).
      expect(c.bedtimes, List.filled(7, 23 * 60));
    });

    test('weekend wake time only for Saturday / Sunday mornings', () {
      const c = BedtimeConfig(wakeWeekday: 7 * 60, wakeWeekend: 9 * 60, weekendDiffers: true, sleepGoal: 8 * 60);
      // Fri night (5) -> Sat morning: 1440 + 60 = 1:00 after midnight; Sat night (6) -> Sun: also 1:00.
      expect(c.bedtimeForNightStarting(5), 1440 + 60);
      expect(c.bedtimeForNightStarting(6), 1440 + 60);
      // Sun night (0) -> Mon 7:00 -> 23:00.
      expect(c.bedtimeForNightStarting(0), 23 * 60);
    });

    test('sleep cycle suggestions', () {
      // Wake 6:30 (390): 6 cycles + 15 min -> 390 - 15 - 540 = -165 -> 21:15.
      expect(BedtimeConfig.cycleBedtimes(390), [21 * 60 + 15, 22 * 60 + 45, 15 + 1440 - 1440]);
      final now = DateTime(2026, 12, 10, 23, 0);
      expect(BedtimeConfig.cycleWakeTimes(now).first, DateTime(2026, 12, 11, 5, 15));
    });

    test('formatting', () {
      expect(fmtMinutes(23 * 60 + 5), '11:05 PM');
      expect(fmtMinutes(1440 + 30), '12:30 AM');
      expect(fmtDuration(450), '7h 30m');
      expect(fmtDuration(480), '8h');
    });
  });
}
