import 'dart:convert';
import 'package:first_ring/models/alarm_group.dart';
import 'package:first_ring/platform/native_api.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(NativeApi.channel, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'getGroups':
          return '[{"id":1,"single":true,"enabled":false,"alarms":[{"id":2,"hour":6,"minute":30}]}]';
        case 'getTimer':
          return '{"end":0,"left":5000,"total":60000}';
        case 'getStopwatch':
          return '{"init":true,"running":true,"start":10,"acc":20,"laps":[1,2]}';
        case 'missingPermissions':
          return ['notifications'];
      }
      return null;
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(NativeApi.channel, null));

  test('getGroups returns typed groups', () async {
    final g = (await NativeApi.getGroups()).single;
    expect(g.isEnabled, isFalse);
    expect(g.alarms.single.hour, 6);
  });

  test('createSingle sends the expected arguments', () async {
    await NativeApi.createSingle(
      hour: 7,
      minute: 15,
      days: 3,
      opts: const AlarmOpts(snoozeMin: 5, maxSnoozes: 2, barriers: [Barrier.mathTask(count: 2)], askIntention: true),
    );
    expect(calls.single.method, 'createSingle');
    final args = Map<String, dynamic>.from(calls.single.arguments as Map);
    expect(args..remove('opts'), {'hour': 7, 'minute': 15, 'label': null, 'days': 3});
    final opts = jsonDecode((calls.single.arguments as Map)['opts'] as String) as Map;
    expect(opts['snoozeMin'], 5);
    expect(opts['maxSnoozes'], 2);
    expect(opts['barriers'], [
      {'type': 'math', 'count': 2},
    ]);
    expect(opts['askIntention'], true);
    expect(opts.containsKey('volume'), isFalse); // null = phone volume: not sent
  });

  test('timer and stopwatch round-trip', () async {
    final t = await NativeApi.getTimer();
    expect((t.end, t.left, t.total), (0, 5000, 60000));
    final s = await NativeApi.getStopwatch();
    expect(s.init && s.running, isTrue);
    expect(s.laps, [1, 2]);
    await NativeApi.setStopwatch(s);
    expect(calls.last.arguments, {
      'running': true,
      'start': 10,
      'acc': 20,
      'laps': [1, 2],
    });
  });

  test('getRinging: null when quiet, typed info while ringing', () async {
    expect(await NativeApi.getRinging(), isNull);
    messenger.setMockMethodCallHandler(NativeApi.channel, (call) async {
      if (call.method == 'getRinging') return '{"id":100001,"title":"Gym","hour":6,"minute":20}';
      return null;
    });
    final r = (await NativeApi.getRinging())!;
    expect((r.id, r.title, r.hour, r.minute), (100001, 'Gym', 6, 20));
  });

  test('ringChanged event bumps the notifier', () async {
    NativeApi.listen();
    final before = NativeApi.ringChanged.value;
    await messenger.handlePlatformMessage(
      NativeApi.channel.name,
      NativeApi.channel.codec.encodeMethodCall(const MethodCall('ringChanged')),
      (_) {},
    );
    expect(NativeApi.ringChanged.value, before + 1);
  });

  test('missingPermissions', () async {
    expect(await NativeApi.missingPermissions(), ['notifications']);
  });

  test('vibrate: defaults to on, sends the new value', () async {
    expect(await NativeApi.getVibrate(), isTrue); // native returned null
    await NativeApi.setVibrate(false);
    expect(calls.last.method, 'setVibrate');
    expect(calls.last.arguments, {'on': false});
  });

  test('openTab event re-fires for the same tab', () async {
    NativeApi.listen();
    var fired = 0;
    void l() => fired++;
    NativeApi.openTab.addListener(l);
    for (var i = 0; i < 2; i++) {
      await messenger.handlePlatformMessage(
        NativeApi.channel.name,
        NativeApi.channel.codec.encodeMethodCall(const MethodCall('openTab', 2)),
        (_) {},
      );
    }
    NativeApi.openTab.removeListener(l);
    expect(NativeApi.openTab.value, 2);
    expect(fired, greaterThanOrEqualTo(2));
  });
}
