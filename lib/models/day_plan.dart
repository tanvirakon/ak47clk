// lib/models/day_plan.dart
// Today's plan ("morning intention"), mirrored from native Intentions.kt.
import 'dart:convert';

class PlanItem {
  final String text;
  final bool done;
  const PlanItem(this.text, {this.done = false});

  factory PlanItem.fromJson(Map<String, dynamic> j) => PlanItem(j['t'] as String? ?? '', done: j['d'] == true);
}

enum PlanStatus { open, done, skipped }

/// One day's plan: 1 main thing + up to 2 small ones.
class DayPlan {
  /// yyyy-MM-dd
  final String day;
  final PlanItem main;
  final List<PlanItem> extras;
  final PlanStatus status;

  /// Moved to the next day at the night check-in.
  final bool carried;

  /// Came over from an earlier day.
  final String? from;

  const DayPlan({
    required this.day,
    required this.main,
    this.extras = const [],
    this.status = PlanStatus.open,
    this.carried = false,
    this.from,
  });

  /// Item by index: 0 = main, 1..2 = extras.
  List<PlanItem> get items => [main, ...extras];

  int get doneCount => items.where((i) => i.done).length;

  factory DayPlan.fromJson(String day, Map<String, dynamic> j) => DayPlan(
        day: day,
        main: PlanItem.fromJson(Map<String, dynamic>.from(j['main'] as Map? ?? const {})),
        extras: [
          for (final e in (j['extras'] as List? ?? const [])) PlanItem.fromJson(Map<String, dynamic>.from(e as Map)),
        ],
        status: switch (j['status']) {
          'done' => PlanStatus.done,
          'skipped' => PlanStatus.skipped,
          _ => PlanStatus.open,
        },
        carried: j['carried'] == true,
        from: j['from'] as String?,
      );

  /// Parses native `getIntentions`: {day: plan}. Broken days are skipped.
  static Map<String, DayPlan> mapFromJson(String raw) {
    final out = <String, DayPlan>{};
    final m = jsonDecode(raw) as Map;
    for (final e in m.entries) {
      try {
        final p = DayPlan.fromJson(e.key as String, Map<String, dynamic>.from(e.value as Map));
        if (p.main.text.isNotEmpty) out[p.day] = p;
      } catch (_) {}
    }
    return out;
  }

  static String keyOf(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

/// Settings > Today's plan.
class IntentionSettings {
  final bool enabled;
  final int middayMin, nightMin;
  const IntentionSettings({this.enabled = true, this.middayMin = 13 * 60, this.nightMin = 21 * 60 + 30});

  factory IntentionSettings.fromJson(Map<String, dynamic> j) => IntentionSettings(
        enabled: j['enabled'] as bool? ?? true,
        middayMin: (j['middayMin'] as num?)?.toInt() ?? 13 * 60,
        nightMin: (j['nightMin'] as num?)?.toInt() ?? 21 * 60 + 30,
      );

  Map<String, dynamic> toJson() => {'enabled': enabled, 'middayMin': middayMin, 'nightMin': nightMin};

  IntentionSettings copyWith({bool? enabled, int? middayMin, int? nightMin}) => IntentionSettings(
        enabled: enabled ?? this.enabled,
        middayMin: middayMin ?? this.middayMin,
        nightMin: nightMin ?? this.nightMin,
      );
}
