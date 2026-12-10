// lib/models/alarm_opts.dart
// Per-alarm ring options, mirrored from native AlarmStore.Opts (same JSON keys and defaults).
import 'dart:convert';

/// A wake-up task before OFF. [type] is [Barrier.math] or [Barrier.typing].
class Barrier {
  static const math = 'math';
  static const typing = 'type';

  final String type;

  /// Math: number of sums (1..5).
  final int count;

  /// Typing: own phrase; null = random motivational quote.
  final String? phrase;

  const Barrier.mathTask({this.count = 3})
      : type = math,
        phrase = null;

  const Barrier.typingTask({this.phrase})
      : type = typing,
        count = 1;

  const Barrier._(this.type, this.count, this.phrase);

  bool get isMath => type == math;

  Map<String, dynamic> toJson() => {
        'type': type,
        'count': count,
        if (phrase != null) 'phrase': phrase,
      };

  static Barrier? fromJson(Map<String, dynamic> j) {
    final type = j['type'];
    if (type == math) return Barrier._(math, ((j['count'] as num?)?.toInt() ?? 3).clamp(1, 5), null);
    if (type == typing) {
      final p = (j['phrase'] as String?)?.trim();
      return Barrier._(typing, 1, (p == null || p.isEmpty) ? null : p);
    }
    return null;
  }

  /// "Math · 3 sums", "Type · your phrase", "Type · random quote".
  String get summary => isMath
      ? 'Math · $count sum${count == 1 ? '' : 's'}'
      : phrase == null
          ? 'Type · random quote'
          : 'Type · “$phrase”';

  @override
  bool operator ==(Object other) =>
      other is Barrier && other.type == type && other.count == count && other.phrase == phrase;

  @override
  int get hashCode => Object.hash(type, count, phrase);
}

class AlarmOpts {
  /// Ringtone uri; null = default tone from Settings. [toneName] is only for display.
  final String? tone;
  final String? toneName;

  /// Loud mode 1..100 %; null = phone's alarm volume.
  final int? volume;
  final int fadeInSec;

  /// null = Settings vibration.
  final bool? vibrate;

  /// 0 = no snooze.
  final int snoozeMin;

  /// 0 = unlimited.
  final int maxSnoozes;
  final List<Barrier> barriers;

  /// 0 = off.
  final int wakeCheckMin;
  final bool askIntention;
  final bool deleteAfterRing;

  const AlarmOpts({
    this.tone,
    this.toneName,
    this.volume,
    this.fadeInSec = 0,
    this.vibrate,
    this.snoozeMin = 10,
    this.maxSnoozes = 0,
    this.barriers = const [],
    this.wakeCheckMin = 0,
    this.askIntention = false,
    this.deleteAfterRing = false,
  });

  bool get loud => volume != null;

  AlarmOpts copyWith({
    Object? tone = _keep,
    Object? toneName = _keep,
    Object? volume = _keep,
    int? fadeInSec,
    Object? vibrate = _keep,
    int? snoozeMin,
    int? maxSnoozes,
    List<Barrier>? barriers,
    int? wakeCheckMin,
    bool? askIntention,
    bool? deleteAfterRing,
  }) =>
      AlarmOpts(
        tone: tone == _keep ? this.tone : tone as String?,
        toneName: toneName == _keep ? this.toneName : toneName as String?,
        volume: volume == _keep ? this.volume : volume as int?,
        fadeInSec: fadeInSec ?? this.fadeInSec,
        vibrate: vibrate == _keep ? this.vibrate : vibrate as bool?,
        snoozeMin: snoozeMin ?? this.snoozeMin,
        maxSnoozes: maxSnoozes ?? this.maxSnoozes,
        barriers: barriers ?? this.barriers,
        wakeCheckMin: wakeCheckMin ?? this.wakeCheckMin,
        askIntention: askIntention ?? this.askIntention,
        deleteAfterRing: deleteAfterRing ?? this.deleteAfterRing,
      );

  static const _keep = Object();

  Map<String, dynamic> toJson() => {
        if (tone != null) 'tone': tone,
        if (volume != null) 'volume': volume,
        'fadeInSec': fadeInSec,
        if (vibrate != null) 'vibrate': vibrate,
        'snoozeMin': snoozeMin,
        'maxSnoozes': maxSnoozes,
        if (barriers.isNotEmpty) 'barriers': [for (final b in barriers) b.toJson()],
        'wakeCheckMin': wakeCheckMin,
        if (askIntention) 'askIntention': true,
        if (deleteAfterRing) 'deleteAfterRing': true,
      };

  String encode() => jsonEncode(toJson());

  factory AlarmOpts.fromJson(Map<String, dynamic>? j) {
    if (j == null) return const AlarmOpts();
    return AlarmOpts(
      tone: j['tone'] as String?,
      volume: (j['volume'] as num?)?.toInt(),
      fadeInSec: (j['fadeInSec'] as num?)?.toInt() ?? 0,
      vibrate: j['vibrate'] as bool?,
      snoozeMin: (j['snoozeMin'] as num?)?.toInt() ?? 10,
      maxSnoozes: (j['maxSnoozes'] as num?)?.toInt() ?? 0,
      barriers: [
        for (final b in (j['barriers'] as List? ?? const []))
          if (Barrier.fromJson(Map<String, dynamic>.from(b as Map)) case final x?) x,
      ],
      wakeCheckMin: (j['wakeCheckMin'] as num?)?.toInt() ?? 0,
      askIntention: j['askIntention'] == true,
      deleteAfterRing: j['deleteAfterRing'] == true,
    );
  }

  /// New-alarm defaults from Settings > Alarm defaults.
  factory AlarmOpts.fromDefaults(AlarmDefaults d) =>
      AlarmOpts(snoozeMin: d.snoozeMin, maxSnoozes: d.maxSnoozes, fadeInSec: d.fadeInSec, volume: d.volume);

  // ---- display text (editor rows, cards) ----

  String get snoozeText {
    if (snoozeMin == 0) return 'Off';
    final limit = maxSnoozes == 0 ? '' : ' · max $maxSnoozes';
    return '$snoozeMin min$limit';
  }

  String get soundText {
    final parts = <String>[toneName ?? (tone == null ? 'Default tone' : 'Custom tone')];
    if (volume != null) parts.add('Loud $volume%');
    if (fadeInSec > 0) parts.add('Rises over ${fadeText(fadeInSec)}');
    return parts.join(' · ');
  }

  static String fadeText(int sec) => sec < 60 ? '$sec s' : '${sec ~/ 60} min';

  String get wakeCheckText => wakeCheckMin == 0 ? 'Off' : '$wakeCheckMin min after you turn it off';

  String get barriersText {
    if (barriers.isEmpty) return 'None';
    return barriers.map((b) => b.isMath ? 'Math ×${b.count}' : 'Typing').join(' + ');
  }
}

/// Settings > Alarm defaults (native AlarmPrefs).
class AlarmDefaults {
  final int snoozeMin, maxSnoozes, fadeInSec, autoSilenceMin, upcomingMin;
  final int? volume;

  const AlarmDefaults({
    this.snoozeMin = 10,
    this.maxSnoozes = 0,
    this.fadeInSec = 0,
    this.volume,
    this.autoSilenceMin = 10,
    this.upcomingMin = 30,
  });

  factory AlarmDefaults.fromJson(Map<String, dynamic> j) => AlarmDefaults(
        snoozeMin: (j['snoozeMin'] as num?)?.toInt() ?? 10,
        maxSnoozes: (j['maxSnoozes'] as num?)?.toInt() ?? 0,
        fadeInSec: (j['fadeInSec'] as num?)?.toInt() ?? 0,
        volume: (j['volume'] as num?)?.toInt(),
        autoSilenceMin: (j['autoSilenceMin'] as num?)?.toInt() ?? 10,
        upcomingMin: (j['upcomingMin'] as num?)?.toInt() ?? 30,
      );

  Map<String, dynamic> toJson() => {
        'snoozeMin': snoozeMin,
        'maxSnoozes': maxSnoozes,
        'fadeInSec': fadeInSec,
        'volume': volume,
        'autoSilenceMin': autoSilenceMin,
        'upcomingMin': upcomingMin,
      };

  AlarmDefaults copyWith({
    int? snoozeMin,
    int? maxSnoozes,
    int? fadeInSec,
    Object? volume = _keep,
    int? autoSilenceMin,
    int? upcomingMin,
  }) =>
      AlarmDefaults(
        snoozeMin: snoozeMin ?? this.snoozeMin,
        maxSnoozes: maxSnoozes ?? this.maxSnoozes,
        fadeInSec: fadeInSec ?? this.fadeInSec,
        volume: volume == _keep ? this.volume : volume as int?,
        autoSilenceMin: autoSilenceMin ?? this.autoSilenceMin,
        upcomingMin: upcomingMin ?? this.upcomingMin,
      );

  static const _keep = Object();
}
