import 'package:ak47clk/models/alarm_group.dart';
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

  test('repeatText', () {
    expect(AlarmGroup.repeatText(0), 'Once');
    expect(AlarmGroup.repeatText(AlarmGroup.daily), 'Daily');
    // Sat (bit 6) is listed first, then Mon (bit 1).
    expect(AlarmGroup.repeatText((1 << 6) | (1 << 1)), 'Sat, Mon');
  });
}
