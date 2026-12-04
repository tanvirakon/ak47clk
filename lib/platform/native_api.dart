// lib/platform/native_api.dart
// The only place Dart talks to Kotlin. Pages call these typed methods; nothing else
// should create a MethodChannel. Native owns all alarm/timer/stopwatch state (see CLAUDE.md).
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../models/alarm_group.dart';

/// Countdown timer as stored natively. end > 0 = running, left > 0 = paused.
class TimerState {
  final int end, left, total;
  const TimerState({this.end = 0, this.left = 0, this.total = 0});

  factory TimerState.fromJson(Map<String, dynamic> j) => TimerState(
    end: (j['end'] as num?)?.toInt() ?? 0,
    left: (j['left'] as num?)?.toInt() ?? 0,
    total: (j['total'] as num?)?.toInt() ?? 0,
  );
}

/// Stopwatch as stored natively. [init] is false until native has ever saved one.
class StopwatchState {
  final bool init, running;
  final int start, acc;
  final List<int> laps;
  const StopwatchState({this.init = false, this.running = false, this.start = 0, this.acc = 0, this.laps = const []});

  factory StopwatchState.fromJson(Map<String, dynamic> j) => StopwatchState(
    init: j['init'] == true,
    running: j['running'] == true,
    start: (j['start'] as num?)?.toInt() ?? 0,
    acc: (j['acc'] as num?)?.toInt() ?? 0,
    laps: [for (final e in (j['laps'] as List? ?? [])) (e as num).toInt()],
  );
}

/// An alarm that is ringing right now (native AlarmService / ring screen).
class RingingInfo {
  final int id, hour, minute;
  final String title;
  const RingingInfo({required this.id, required this.title, required this.hour, required this.minute});

  factory RingingInfo.fromJson(Map<String, dynamic> j) => RingingInfo(
    id: (j['id'] as num).toInt(),
    title: j['title'] as String? ?? 'Alarm',
    hour: (j['hour'] as num?)?.toInt() ?? 0,
    minute: (j['minute'] as num?)?.toInt() ?? 0,
  );
}

abstract final class NativeApi {
  @visibleForTesting
  static const channel = MethodChannel('com.example.ak47clk/alarm');

  // ---------------- native -> Dart events ----------------

  /// Bumps when a timer / stopwatch notification button changed state.
  static final clockChanged = ValueNotifier<int>(0);

  /// Bumps when native logged a ring / snooze / off (Stats tab reloads).
  static final statsChanged = ValueNotifier<int>(0);

  /// Tab to show (notification tapped while the app runs). -1 = none.
  static final openTab = ValueNotifier<int>(-1);

  /// Bumps when an alarm starts or stops ringing (Alarm tab shows / hides its "ringing" banner).
  static final ringChanged = ValueNotifier<int>(0);

  /// Picked video being converted to a format the phone can show: 0–100, -1 = not converting.
  static final videoProgress = ValueNotifier<int>(-1);

  /// Call once from main().
  static void listen() {
    channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'clockChanged':
          clockChanged.value++;
        case 'statsChanged':
          statsChanged.value++;
        case 'ringChanged':
          ringChanged.value++;
        case 'videoProgress':
          videoProgress.value = (call.arguments as num).toInt();
        case 'openTab':
          openTab.value = -1; // re-fire even if it's the same tab
          openTab.value = (call.arguments as num).toInt();
      }
      return null;
    });
  }

  static Map<String, dynamic> _obj(String? raw) => Map<String, dynamic>.from(jsonDecode(raw ?? '{}') as Map);

  // ---------------- alarms ----------------

  static Future<List<AlarmGroup>> getGroups() async {
    final raw = await channel.invokeMethod<String>('getGroups') ?? '[]';
    return AlarmGroup.listFromJson(raw);
  }

  /// Interval series; returns how many alarms were created.
  static Future<int?> createGroup({
    required int fromHour,
    required int fromMinute,
    required int toHour,
    required int toMinute,
    required int interval,
    required int days,
  }) => channel.invokeMethod<int>('createGroup', {
    'fromHour': fromHour,
    'fromMinute': fromMinute,
    'toHour': toHour,
    'toMinute': toMinute,
    'interval': interval,
    'days': days,
  });

  /// Returns the new group id.
  static Future<int?> createSingle({required int hour, required int minute, String? label, required int days}) =>
      channel.invokeMethod<int>('createSingle', {'hour': hour, 'minute': minute, 'label': label, 'days': days});

  static Future<bool?> updateSingle(
    int groupId, {
    required int hour,
    required int minute,
    String? label,
    required int days,
  }) => channel.invokeMethod<bool>('updateSingle', {
    'groupId': groupId,
    'hour': hour,
    'minute': minute,
    'label': label,
    'days': days,
  });

  static Future<void> setGroupEnabled(int groupId, bool enabled) =>
      channel.invokeMethod('setGroupEnabled', {'groupId': groupId, 'enabled': enabled});

  static Future<bool?> skipNext(int groupId) => channel.invokeMethod<bool>('skipNext', {'groupId': groupId});

  static Future<void> cancelSnooze(int groupId) => channel.invokeMethod('cancelSnooze', {'groupId': groupId});

  static Future<void> deleteGroup(int groupId) => channel.invokeMethod('deleteGroup', {'groupId': groupId});

  static Future<void> deleteAlarm(int alarmId) => channel.invokeMethod('deleteAlarm', {'alarmId': alarmId});

  static Future<void> testAlarm({int seconds = 10}) => channel.invokeMethod('testAlarm', {'seconds': seconds});

  /// The alarm ringing right now, or null.
  static Future<RingingInfo?> getRinging() async {
    final raw = await channel.invokeMethod<String>('getRinging');
    return raw == null ? null : RingingInfo.fromJson(_obj(raw));
  }

  /// Turns off the ringing alarm (this ring only, like OFF on the ring screen).
  static Future<void> stopRinging() => channel.invokeMethod('stopRinging');

  // ---------------- stats ----------------

  /// Raw JSON array of ring-log events since [since] (epoch ms); parsed by stats_engine.
  static Future<String> getRingLog(int since) async =>
      await channel.invokeMethod<String>('getRingLog', {'since': since}) ?? '[]';

  // ---------------- timer / stopwatch ----------------

  static Future<TimerState> getTimer() async =>
      TimerState.fromJson(_obj(await channel.invokeMethod<String>('getTimer')));

  static Future<void> setTimer(TimerState s) =>
      channel.invokeMethod('setTimer', {'end': s.end, 'left': s.left, 'total': s.total});

  static Future<StopwatchState> getStopwatch() async =>
      StopwatchState.fromJson(_obj(await channel.invokeMethod<String>('getStopwatch')));

  static Future<void> setStopwatch(StopwatchState s) =>
      channel.invokeMethod('setStopwatch', {'running': s.running, 'start': s.start, 'acc': s.acc, 'laps': s.laps});

  // ---------------- ringtone / buttons / misc ----------------

  static Future<String?> getRingtoneName() => channel.invokeMethod<String>('getRingtoneName');

  /// Opens the system tone picker; returns the new name, or null if cancelled.
  static Future<String?> pickRingtone() => channel.invokeMethod<String>('pickRingtone');

  /// Opens a video picker and copies the file (converting it first if the phone can't show it,
  /// see [videoProgress]); returns the new name, or null if cancelled.
  static Future<String?> pickVideo() => channel.invokeMethod<String>('pickVideo');

  /// Streaks for the native "Good morning" screen: day -> streak if that day ends clean.
  /// Native looks up the day of the OFF (yyyy-MM-dd) and shows nothing if it's missing.
  static Future<void> setStreakCache(Map<DateTime, int> ifClean) => channel.invokeMethod('setStreakCache', {
    'json': jsonEncode({
      for (final e in ifClean.entries)
        '${e.key.year}-${e.key.month.toString().padLeft(2, '0')}-${e.key.day.toString().padLeft(2, '0')}': e.value,
    }),
  });

  /// Ring screen image name, or null if none is set.
  static Future<String?> getImageName() => channel.invokeMethod<String>('getImageName');

  /// Opens an image picker and stores a resized copy; returns the new name, or null if cancelled.
  static Future<String?> pickImage() => channel.invokeMethod<String>('pickImage');

  /// Removes the ring screen image and deletes its file.
  static Future<void> removeImage() => channel.invokeMethod('removeImage');

  /// Ringtone, video, image and ring buttons back to defaults; stored media files are deleted.
  static Future<void> resetSettings() => channel.invokeMethod('resetSettings');

  /// Hardware button actions while ringing: key -> action value.
  static Future<Map<String, dynamic>> getButtons() async => _obj(await channel.invokeMethod<String>('getButtons'));

  static Future<void> setButton(String key, String value) =>
      channel.invokeMethod('setButton', {'key': key, 'value': value});

  /// Wheel picker click sound (native SoundPool, low latency). Never throws.
  static void wheelTick() => channel.invokeMethod('wheelTick').catchError((_) => null);

  /// Tab requested by the notification that launched the app (-1 = none). Consumed on read.
  static Future<int?> takeOpenTab() => channel.invokeMethod<int>('takeOpenTab');

  // ---------------- permissions ----------------

  static Future<List<String>> missingPermissions() async =>
      await channel.invokeListMethod<String>('missingPermissions') ?? const [];

  static Future<void> openPermission(String key) => channel.invokeMethod('openPermission', {'key': key});
}
