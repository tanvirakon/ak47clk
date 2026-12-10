import 'package:first_ring/models/alarm_group.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses an interval group from native JSON', () {
    final groups = AlarmGroup.listFromJson('[{"id":100000,"fromHour":23,"fromMinute":0,"toHour":1,'
        '"toMinute":0,"interval":60,"enabled":true,"days":127,'
        '"alarms":[{"id":100001,"hour":23,"minute":0},{"id":100002,"hour":0,"minute":0},'
        '{"id":100003,"hour":1,"minute":0}]}]');
    final g = groups.single;
    expect(g.isInterval, isTrue);
    expect(g.crossesMidnight, isTrue);
    expect(g.repeats, isTrue);
    expect(g.alarms.map((a) => a.id), [100001, 100002, 100003]);
    expect(g.alarms.first.formattedTime, '11:00 PM');
    expect(g.title, '11:00 PM – 1:00 AM');
    expect(g.sortKey, 23 * 60);
  });

  test('single alarm defaults', () {
    final g = AlarmGroup.fromJson({
      'id': 5,
      'single': true,
      'alarms': [
        {'id': 6, 'hour': 7, 'minute': 5}
      ],
    });
    expect(g.isEnabled, isTrue);
    expect(g.days, 0);
    expect(g.repeats, isFalse);
    expect(g.isSnoozed, isFalse);
    expect(g.title, '7:05 AM');
  });

  group('nextRing', () {
    final wed = DateTime(2026, 3, 4, 8, 0); // Wednesday 8:00

    test('once: later today, else tomorrow', () {
      expect(AlarmGroup.nextRing(9, 0, 0, wed), DateTime(2026, 3, 4, 9, 0));
      expect(AlarmGroup.nextRing(7, 0, 0, wed), DateTime(2026, 3, 5, 7, 0));
      expect(AlarmGroup.nextRing(8, 0, 0, wed), DateTime(2026, 3, 5, 8, 0)); // exactly now = passed
    });

    test('daily', () {
      expect(AlarmGroup.nextRing(7, 0, AlarmGroup.daily, wed), DateTime(2026, 3, 5, 7, 0));
    });

    test('picked weekday skips ahead (bit = weekday % 7)', () {
      const fri = 1 << (DateTime.friday % 7);
      expect(AlarmGroup.nextRing(7, 0, fri, wed), DateTime(2026, 3, 6, 7, 0));
      const wedBit = 1 << (DateTime.wednesday % 7);
      expect(AlarmGroup.nextRing(7, 0, wedBit, wed), DateTime(2026, 3, 11, 7, 0)); // passed today -> next week
      const sun = 1 << (DateTime.sunday % 7);
      expect(AlarmGroup.nextRing(7, 0, sun, wed), DateTime(2026, 3, 8, 7, 0));
    });
  });

  test('inText', () {
    expect(AlarmGroup.inText(const Duration(seconds: 30)), 'in 1 min');
    expect(AlarmGroup.inText(const Duration(minutes: 45)), 'in 45 min');
    expect(AlarmGroup.inText(const Duration(hours: 7, minutes: 20)), 'in 7h 20m');
    expect(AlarmGroup.inText(const Duration(days: 2, hours: 4, minutes: 10)), 'in 2d 4h');
  });

  test('repeatText', () {
    expect(AlarmGroup.repeatText(0), 'Once');
    expect(AlarmGroup.repeatText(AlarmGroup.daily), 'Daily');
    // Sat (bit 6) is listed first, then Mon (bit 1).
    expect(AlarmGroup.repeatText((1 << 6) | (1 << 1)), 'Sat, Mon');
  });
}
