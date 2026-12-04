// lib/alarm/alarm_page.dart
// Alarm tab: "Rings in" header, permission banners, alarm list, multi-select delete, + button.
// All alarm state lives natively (AlarmStore); this page reads / writes through NativeApi.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../clock_widgets.dart';
import '../models/alarm_group.dart';
import '../platform/native_api.dart';
import 'alarm_card.dart';
import 'alarm_editor_sheet.dart';
import 'bubble_fab.dart';
import 'permission_banner.dart';
import 'ringing_banner.dart';

/// True while alarm cards are being selected (HomeShell hides the tab bar + gear, locks swiping).
final ValueNotifier<bool> alarmSelecting = ValueNotifier(false);

class AlarmPage extends StatefulWidget {
  const AlarmPage({super.key});

  @override
  State<AlarmPage> createState() => _AlarmPageState();
}

class _AlarmPageState extends State<AlarmPage> with WidgetsBindingObserver {
  List<AlarmGroup> _alarmGroups = [];

  /// Missing permission keys from native, shown as tappable banners (no popups on launch).
  List<String> _missingPerms = [];

  final _draft = AlarmDraft();

  // Long-press selection (delete several at once)
  bool _selecting = false;
  final Set<int> _selected = {};
  Timer? _heroTick;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkPermissions();
    _loadAlarms();
    NativeApi.ringChanged.addListener(_onRingChanged);
    // Keep the "Rings in" header current.
    _heroTick = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted && !_selecting && _alarmGroups.isNotEmpty) setState(() {});
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    NativeApi.ringChanged.removeListener(_onRingChanged);
    _heroTick?.cancel();
    _permWatch?.cancel();
    alarmSelecting.value = false;
    super.dispose();
  }

  // Re-check when the user comes back from a settings screen.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkPermissions();
      // Some phones report the new state a moment late; look once more.
      Future.delayed(const Duration(milliseconds: 800), () {
        if (mounted) _checkPermissions();
      });
      _loadAlarms(); // a single alarm may have rung and switched itself off
    }
  }

  // ---------- data ----------

  /// A ring started / stopped: a Once alarm may have switched itself off, a snooze may be pending.
  void _onRingChanged() => unawaited(_loadAlarms());

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  /// Re-reads missing permissions. Returns true if the list changed.
  Future<bool> _checkPermissions() async {
    try {
      final list = (await NativeApi.missingPermissions()).where(permissionInfo.containsKey).toList();
      if (mounted && list.join(',') != _missingPerms.join(',')) {
        setState(() => _missingPerms = list);
        return true;
      }
    } catch (_) {}
    return false;
  }

  Timer? _permWatch;

  /// A banner was tapped. Some screens are dialogs over the app (e.g. battery) and closing them doesn't
  /// resume the app, so poll every second for up to 30 s and stop as soon as the list changes.
  void _watchPermissions() {
    _permWatch?.cancel();
    var ticks = 0;
    _permWatch = Timer.periodic(const Duration(seconds: 1), (t) async {
      if (!mounted || ++ticks > 30 || await _checkPermissions()) t.cancel();
    });
  }

  Future<void> _loadAlarms() async {
    try {
      final expanded = {for (final g in _alarmGroups) g.id: g.isExpanded};
      final groups = await NativeApi.getGroups();
      for (final g in groups) {
        g.isExpanded = expanded[g.id] ?? false;
      }
      groups.sort((a, b) => a.sortKey.compareTo(b.sortKey)); // one list, by time
      if (mounted) {
        setState(() {
          _alarmGroups = groups;
          _selected.removeWhere((id) => !groups.any((g) => g.id == id));
        });
      }
    } catch (e) {
      debugPrint('Failed to load alarms: $e');
    }
  }

  /// Switch tapped. Turning OFF a repeating alarm asks: off for the next ring only, or fully off.
  Future<void> _onSwitch(AlarmGroup group) async {
    // Once alarm that already rang but is snoozed: switch off = stop the snooze.
    if (!group.isEnabled && group.isSnoozed) {
      await _cancelSnooze(group);
      return;
    }
    if (!group.isEnabled || !group.repeats) {
      final wasSnoozed = group.isSnoozed;
      await _toggleAlarmGroup(group); // turning off also cancels its snooze (native)
      if (wasSnoozed) _toast('Alarm off, snooze cancelled');
      return;
    }
    final next = group.nextAt == null ? null : DateTime.fromMillisecondsSinceEpoch(group.nextAt!);
    final choice = await _offSheet(group, next, group.isSkipping);
    if (choice == 'snooze') {
      await _cancelSnooze(group);
    } else if (choice == 'off') {
      await _toggleAlarmGroup(group);
    } else if (choice == 'skip' && next != null) {
      try {
        await NativeApi.skipNext(group.id);
        _toast('Skipping ${AlarmGroup.dayWord(next)} ${DateFormat('h:mm a').format(next)}');
      } catch (e) {
        _toast('Failed: $e');
      }
      await _loadAlarms();
    } else if (choice == 'undo') {
      await NativeApi.setGroupEnabled(group.id, true);
      await _loadAlarms();
      _toast('Skip cancelled');
    }
  }

  Future<void> _cancelSnooze(AlarmGroup group) async {
    try {
      await NativeApi.cancelSnooze(group.id);
      _toast('Snooze cancelled');
    } catch (e) {
      _toast('Failed: $e');
    }
    await _loadAlarms();
  }

  Future<void> _toggleAlarmGroup(AlarmGroup group) async {
    final newState = !group.isEnabled;
    setState(() => group.isEnabled = newState);
    try {
      await NativeApi.setGroupEnabled(group.id, newState);
    } catch (e) {
      setState(() => group.isEnabled = !newState); // revert
      _toast('Failed to update alarm: $e');
    }
    await _loadAlarms(); // refresh next ring / skip note
  }

  Future<void> _deleteAlarm(Alarm alarm) async {
    try {
      await NativeApi.deleteAlarm(alarm.id);
    } catch (e) {
      _toast('Failed to delete alarm: $e');
    }
    await _loadAlarms();
  }

  Future<void> _setIntervalAlarms() async {
    final d = _draft;
    try {
      final count = await NativeApi.createGroup(
        fromHour: d.from.hour,
        fromMinute: d.from.minute,
        toHour: d.to.hour,
        toMinute: d.to.minute,
        interval: d.interval,
        days: d.days,
      );
      await _loadAlarms();
      _toast('$count alarms set, every ${d.interval} min');
    } catch (e) {
      _toast('Failed to set alarms: $e');
    }
  }

  Future<void> _saveSingle({AlarmGroup? edit}) async {
    final d = _draft;
    final label = d.label?.trim();
    final cleanLabel = (label == null || label.isEmpty) ? null : label;
    try {
      final int? id;
      if (edit == null) {
        id = await NativeApi.createSingle(
            hour: d.singleTime.hour, minute: d.singleTime.minute, label: cleanLabel, days: d.days);
      } else {
        await NativeApi.updateSingle(edit.id,
            hour: d.singleTime.hour, minute: d.singleTime.minute, label: cleanLabel, days: d.days);
        id = edit.id;
      }
      await _loadAlarms();
      final g = _alarmGroups.where((g) => g.id == id).firstOrNull;
      final now = DateTime.now();
      final at = g?.nextAt != null
          ? DateTime.fromMillisecondsSinceEpoch(g!.nextAt!) // native also knows skips
          : AlarmGroup.nextRing(d.singleTime.hour, d.singleTime.minute, d.days, now);
      _toast('Alarm ${AlarmGroup.inText(at.difference(now))}');
    } catch (e) {
      _toast('Failed to set alarm: $e');
    }
  }

  /// Opens the add card, or the edit card for a single alarm.
  Future<void> _openEditor({AlarmGroup? edit}) async {
    _draft.reset(edit: edit);
    if (!await showAlarmEditor(context, _draft, editing: edit != null)) return;
    if (_draft.single) {
      await _saveSingle(edit: edit);
    } else {
      await _setIntervalAlarms();
    }
  }

  // ---------- selection ----------

  void _enterSelect(AlarmGroup g) {
    HapticFeedback.mediumImpact();
    setState(() {
      _selecting = true;
      _selected
        ..clear()
        ..add(g.id);
    });
    alarmSelecting.value = true;
  }

  void _exitSelect() {
    setState(() {
      _selecting = false;
      _selected.clear();
    });
    alarmSelecting.value = false;
  }

  void _toggleSelected(AlarmGroup g) {
    HapticFeedback.selectionClick();
    setState(() => _selected.contains(g.id) ? _selected.remove(g.id) : _selected.add(g.id));
  }

  void _toggleSelectAll() {
    setState(() {
      if (_selected.length == _alarmGroups.length) {
        _selected.clear();
      } else {
        _selected.addAll(_alarmGroups.map((g) => g.id));
      }
    });
  }

  Future<void> _deleteSelected() async {
    final ids = _selected.toSet();
    if (ids.isEmpty) return;
    final count = _alarmGroups.where((g) => ids.contains(g.id)).fold<int>(0, (n, g) => n + g.alarms.length);
    setState(() => _alarmGroups.removeWhere((g) => ids.contains(g.id)));
    _exitSelect();
    try {
      for (final id in ids) {
        await NativeApi.deleteGroup(id);
      }
      _toast(count == 1 ? 'Alarm deleted' : '$count alarms deleted');
    } catch (e) {
      _toast('Failed to delete: $e');
    }
    await _loadAlarms();
  }

  // ---------- UI ----------

  Future<String?> _offSheet(AlarmGroup group, DateTime? next, bool skipping) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dim = dimOf(context);
    final accent = accentOf(context);
    Widget option(BuildContext c, IconData icon, String title, String sub, String value) => ListTile(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          leading: Icon(icon, color: accent),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w500)),
          subtitle: Text(sub, style: TextStyle(color: dim)),
          onTap: () => Navigator.pop(c, value),
        );
    return showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: isDark ? const Color(0xFF1E1F23) : Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(group.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500)),
              const SizedBox(height: 2),
              Text(AlarmGroup.repeatText(group.days), style: TextStyle(color: dim)),
              const SizedBox(height: 12),
              if (group.isSnoozed)
                option(c, Icons.snooze_rounded, 'Cancel snooze',
                    'Stops the ${DateFormat('h:mm a').format(DateTime.fromMillisecondsSinceEpoch(group.snoozeAt!))} snooze, alarm stays on',
                    'snooze'),
              if (skipping)
                option(c, Icons.undo_rounded, 'Undo skip', 'Ring as usual again', 'undo')
              else if (next != null)
                option(c, Icons.event_busy_outlined, 'Off for ${AlarmGroup.dayWord(next)} only',
                    'Skips ${DateFormat('EEE h:mm a').format(next)}, then rings as usual', 'skip'),
              option(c, Icons.alarm_off_rounded, 'Turn off', 'Stays off until you switch it on', 'off'),
            ],
          ),
        ),
      ),
    );
  }

  /// Next upcoming ring across enabled groups and pending snoozes.
  DateTime? _nextAlarm() {
    final now = DateTime.now();
    DateTime? best;
    for (final g in _alarmGroups.where((g) => g.isSnoozed)) {
      final t = DateTime.fromMillisecondsSinceEpoch(g.snoozeAt!);
      if (best == null || t.isBefore(best)) best = t;
    }
    for (final g in _alarmGroups.where((g) => g.isEnabled)) {
      // Native knows repeat days + skips; use its answer while it's still ahead.
      if (g.nextAt != null && g.nextAt! > now.millisecondsSinceEpoch) {
        final t = DateTime.fromMillisecondsSinceEpoch(g.nextAt!);
        if (best == null || t.isBefore(best)) best = t;
        continue;
      }
      for (final a in g.alarms) {
        // Approximation for series (native uses the run's start day); only until native's nextAt arrives.
        final t = AlarmGroup.nextRing(a.hour, a.minute, g.days, now);
        if (best == null || t.isBefore(best)) best = t;
      }
    }
    return best;
  }

  /// Top of the Alarm tab: big "time until next ring", then the actual day + time.
  Widget _hero(Color fg, Color dim) {
    final next = _nextAlarm();
    final String lead, big, foot;
    if (next == null) {
      lead = 'Next alarm';
      big = 'All off';
      foot = 'Switch an alarm on below';
    } else {
      final d = next.difference(DateTime.now());
      final days = d.inDays, h = d.inHours % 24, m = d.inMinutes % 60;
      lead = 'Rings in';
      big = days > 0
          ? '${days}d ${h}h'
          : h > 0
              ? '${h}h ${m}m'
              : '${m == 0 ? 1 : m} min';
      final day = AlarmGroup.dayWord(next);
      foot = '${day[0].toUpperCase()}${day.substring(1)}, ${DateFormat('h:mm a').format(next)}';
    }
    return Semantics(
      label: next == null ? 'All alarms off' : '$lead $big, $foot',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 14, 64, 20), // right pad clears the gear
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(lead, style: TextStyle(color: dim, fontSize: 15)),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown, // large phone font sizes
              alignment: Alignment.centerLeft,
              child: Text(big,
                  style: TextStyle(
                    fontSize: 46,
                    height: 1.1,
                    fontWeight: FontWeight.w300,
                    letterSpacing: -1,
                    color: next == null ? dim : fg,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  )),
            ),
            const SizedBox(height: 4),
            Text(foot, style: TextStyle(color: next == null ? dim : accentOf(context), fontSize: 15)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dim = dimOf(context);

    return PopScope(
      canPop: !_selecting, // back button leaves selection first
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selecting) _exitSelect();
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Settings gear lives in HomeShell (fixed across tabs). Right pad clears it.
              if (_selecting)
                SizedBox(height: 56, child: _selectionHeader())
              else if (_alarmGroups.isEmpty)
                const SizedBox(height: 56) // empty state art says it all
              else
                _hero(theme.colorScheme.onSurface, dim),
              if (!_selecting) ...[
                const RingingBanner(),
                for (final key in _missingPerms) PermissionBanner(permission: key, onOpened: _watchPermissions),
                if (_missingPerms.isNotEmpty) const SizedBox(height: 4),
              ],
              Expanded(child: _buildAlarmsList()),
            ],
          ),
        ),
        // RepaintBoundary: the breathing glow repaints only the button, not the whole page.
        floatingActionButton: _selecting
            ? null
            : RepaintBoundary(child: BubbleFab(color: accentOf(context), onTap: _openEditor)),
        bottomNavigationBar: _selecting ? _deleteBar() : null,
      ),
    );
  }

  /// ✕ | "N items selected" | select all
  Widget _selectionHeader() {
    final n = _selected.length;
    final all = n == _alarmGroups.length && n > 0;
    return Row(
      children: [
        const SizedBox(width: 4),
        IconButton(icon: const Icon(Icons.close), tooltip: 'Cancel', onPressed: _exitSelect),
        Expanded(
          child: Text(
            n == 0 ? 'Select items' : '$n item${n == 1 ? '' : 's'} selected',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
          ),
        ),
        IconButton(
          icon: Icon(all ? Icons.remove_done_rounded : Icons.checklist_rounded),
          tooltip: all ? 'Deselect all' : 'Select all',
          onPressed: _toggleSelectAll,
        ),
        const SizedBox(width: 4),
      ],
    );
  }

  /// Bottom bar in selection mode (replaces the tab bar).
  Widget _deleteBar() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final enabled = _selected.isNotEmpty;
    final fg = (isDark ? Colors.white : Colors.black87).withValues(alpha: enabled ? 1 : 0.35);
    return Material(
      color: Theme.of(context).navigationBarTheme.backgroundColor ??
          (isDark ? const Color(0xFF16171A) : const Color(0xFFF7F8FA)),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 64,
          child: Center(
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: enabled ? _deleteSelected : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.delete_outline_rounded, color: fg),
                    const SizedBox(height: 2),
                    Text('Delete', style: TextStyle(color: fg, fontSize: 12)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAlarmsList() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dim = isDark ? Colors.white38 : Colors.black38;

    if (_alarmGroups.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SleepyClock(),
            const SizedBox(height: 16),
            Text('No alarms yet',
                style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface, fontSize: 18, fontWeight: FontWeight.w500)),
            const SizedBox(height: 6),
            Text('Tap + to set your first alarm', style: TextStyle(color: dim, fontSize: 14)),
            const SizedBox(height: 60), // keeps art above the + button visually
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
      itemCount: _alarmGroups.length,
      itemBuilder: (context, i) {
        final g = _alarmGroups[i];
        return AlarmCard(
          key: ValueKey(g.id),
          group: g,
          selecting: _selecting,
          selected: _selected.contains(g.id),
          onLongPress: _selecting ? null : () => _enterSelect(g),
          onTap: _selecting
              ? () => _toggleSelected(g)
              : g.single
                  ? () => _openEditor(edit: g)
                  : () => setState(() => g.isExpanded = !g.isExpanded),
          onSwitch: () => _onSwitch(g),
          onDeleteAlarm: _deleteAlarm,
        );
      },
    );
  }
}
