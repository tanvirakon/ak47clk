// lib/alarm/alarm_page.dart
// Alarm tab: "Rings in" hero (+ sleep hint), setup chip, quick actions (Nap, Pause all), Today card,
// alarm list, multi-select delete (with Undo), + button. All alarm state lives natively (AlarmStore);
// this page reads / writes through NativeApi.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../clock_widgets.dart';
import '../models/alarm_group.dart';
import '../onboarding/setup.dart';
import '../platform/native_api.dart';
import '../ui/ui.dart';
import 'alarm_card.dart';
import 'bubble_fab.dart';
import 'editor/alarm_editor_page.dart';
import 'ringing_banner.dart';
import 'today_card.dart';

/// True while alarm cards are being selected (HomeShell hides the tab bar + gear, locks swiping).
final ValueNotifier<bool> alarmSelecting = ValueNotifier(false);

/// Set by onboarding's "Set my first alarm": open the add page once the Alarm tab is up.
bool pendingNewAlarm = false;

class AlarmPage extends StatefulWidget {
  const AlarmPage({super.key});

  @override
  State<AlarmPage> createState() => _AlarmPageState();
}

class _AlarmPageState extends State<AlarmPage> with WidgetsBindingObserver {
  List<AlarmGroup> _alarmGroups = [];
  bool _loaded = false;

  /// Groups removed from the list but not yet deleted natively (Undo window).
  final Set<int> _pendingDelete = {};

  final _draft = AlarmDraft();

  // Long-press selection (delete several at once)
  bool _selecting = false;
  final Set<int> _selected = {};
  Timer? _heroTick;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(SetupStatus.refresh());
    _loadAlarms();
    NativeApi.ringChanged.addListener(_onRingChanged);
    NativeApi.alarmsChanged.addListener(_onRingChanged);
    // Keep the "Rings in" header current.
    _heroTick = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted && !_selecting && _alarmGroups.isNotEmpty) setState(() {});
    });
    if (pendingNewAlarm) {
      pendingNewAlarm = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_openEditor());
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    NativeApi.ringChanged.removeListener(_onRingChanged);
    NativeApi.alarmsChanged.removeListener(_onRingChanged);
    _heroTick?.cancel();
    alarmSelecting.value = false;
    super.dispose();
  }

  // Re-check when the user comes back from a settings screen.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      SetupStatus.refreshSoon();
      _loadAlarms(); // a single alarm may have rung and switched itself off
    }
  }

  // ---------- data ----------

  /// A ring started / stopped, or alarms changed outside the app.
  void _onRingChanged() => unawaited(_loadAlarms());

  void _toast(String msg, {SnackBarAction? action}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg), action: action));
  }

  Future<void> _loadAlarms() async {
    try {
      final expanded = {for (final g in _alarmGroups) g.id: g.isExpanded};
      final groups = (await NativeApi.getGroups()).where((g) => !_pendingDelete.contains(g.id)).toList();
      for (final g in groups) {
        g.isExpanded = expanded[g.id] ?? false;
      }
      groups.sort((a, b) => a.sortKey.compareTo(b.sortKey)); // one list, by time
      if (mounted) {
        setState(() {
          _alarmGroups = groups;
          _loaded = true;
          _selected.removeWhere((id) => !groups.any((g) => g.id == id));
        });
      }
    } catch (e) {
      debugPrint('Failed to load alarms: $e');
      if (mounted) setState(() => _loaded = true);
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
    if (newState && mounted) {
      final g = _alarmGroups.where((x) => x.id == group.id).firstOrNull;
      if (g?.nextAt != null) {
        _toast('Alarm ${AlarmGroup.inText(DateTime.fromMillisecondsSinceEpoch(g!.nextAt!).difference(DateTime.now()))}');
      }
    }
  }

  Future<void> _deleteAlarm(Alarm alarm) async {
    try {
      await NativeApi.deleteAlarm(alarm.id);
    } catch (e) {
      _toast('Failed to delete alarm: $e');
    }
    await _loadAlarms();
  }

  /// Removes groups from the list right away; deletes them natively when the Undo window closes.
  void _deleteWithUndo(Set<int> ids) {
    if (ids.isEmpty) return;
    final count = _alarmGroups.where((g) => ids.contains(g.id)).length;
    setState(() {
      _pendingDelete.addAll(ids);
      _alarmGroups.removeWhere((g) => ids.contains(g.id));
    });
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    messenger
        .showSnackBar(SnackBar(
          content: Text(count == 1 ? 'Alarm deleted' : '$count alarms deleted'),
          duration: const Duration(seconds: 4),
          action: SnackBarAction(label: 'Undo', onPressed: () {}),
        ))
        .closed
        .then((reason) async {
      if (reason == SnackBarClosedReason.action) {
        _pendingDelete.removeAll(ids);
        await _loadAlarms();
        return;
      }
      try {
        for (final id in ids) {
          await NativeApi.deleteGroup(id);
        }
      } catch (e) {
        _toast('Failed to delete: $e');
      }
      _pendingDelete.removeAll(ids);
      await _loadAlarms();
    });
  }

  Future<void> _saveDraft({AlarmGroup? edit}) async {
    final d = _draft;
    try {
      if (d.single) {
        final int? id;
        if (edit == null) {
          id = await NativeApi.createSingle(
              hour: d.singleTime.hour, minute: d.singleTime.minute, label: d.cleanLabel, days: d.days, opts: d.opts);
        } else {
          await NativeApi.updateSingle(edit.id,
              hour: d.singleTime.hour, minute: d.singleTime.minute, label: d.cleanLabel, days: d.days, opts: d.opts);
          id = edit.id;
        }
        await _loadAlarms();
        final g = _alarmGroups.where((g) => g.id == id).firstOrNull;
        final now = DateTime.now();
        final at = g?.nextAt != null
            ? DateTime.fromMillisecondsSinceEpoch(g!.nextAt!) // native also knows skips
            : AlarmGroup.nextRing(d.singleTime.hour, d.singleTime.minute, d.days, now);
        _toast('Alarm ${AlarmGroup.inText(at.difference(now))}');
      } else {
        final int? count;
        if (edit == null) {
          count = await NativeApi.createGroup(
            fromHour: d.from.hour,
            fromMinute: d.from.minute,
            toHour: d.to.hour,
            toMinute: d.to.minute,
            interval: d.interval,
            days: d.days,
            label: d.cleanLabel,
            opts: d.opts,
          );
        } else {
          count = await NativeApi.updateGroup(
            edit.id,
            fromHour: d.from.hour,
            fromMinute: d.from.minute,
            toHour: d.to.hour,
            toMinute: d.to.minute,
            interval: d.interval,
            days: d.days,
            label: d.cleanLabel,
            opts: d.opts,
          );
        }
        await _loadAlarms();
        _toast('$count alarms set, every ${d.interval} min');
      }
    } catch (e) {
      _toast('Failed to save alarm: $e');
    }
  }

  /// Opens the editor: add (optionally prefilled from a template) or edit.
  Future<void> _openEditor({AlarmGroup? edit, TimeOfDay? at, int? days}) async {
    var defaults = const AlarmOpts();
    if (edit == null) {
      try {
        defaults = AlarmOpts.fromDefaults(await NativeApi.getAlarmDefaults());
      } catch (_) {}
    }
    _draft.reset(edit: edit, defaults: defaults, at: at);
    if (edit == null) {
      _draft.single = at != null || _draft.single;
      if (days != null) _draft.days = days;
    }
    if (!mounted) return;
    final r = await openAlarmEditor(context, _draft, editing: edit);
    if (r == EditorResult.saved) {
      await _saveDraft(edit: edit);
    } else if (r == EditorResult.deleted && edit != null) {
      _deleteWithUndo({edit.id});
    }
  }

  // ---------- quick actions ----------

  Future<void> _nap() async {
    final minutes = await showAppSheet<int>(
      context,
      title: 'Nap',
      subtitle: 'A one-off alarm that deletes itself after it rings.',
      builder: (ctx) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        child: ChoicePills<int>(
          options: const [(10, '10 min'), (20, '20 min'), (30, '30 min'), (45, '45 min'), (60, '1 h'), (90, '1.5 h')],
          selected: -1,
          onChanged: (v) => Navigator.pop(ctx, v),
        ),
      ),
    );
    if (minutes == null) return;
    try {
      await NativeApi.createNap(minutes);
      await _loadAlarms();
      _toast('Nap alarm in $minutes min. Sleep well');
    } catch (e) {
      _toast('Failed: $e');
    }
  }

  bool get _anyPaused => _alarmGroups.any((g) => g.isPaused);

  Future<void> _pause() async {
    if (_anyPaused) {
      await NativeApi.resumeAll();
      await _loadAlarms();
      _toast('Alarms back on schedule');
      return;
    }
    final now = DateTime.now();
    DateTime endOf(int days) => DateTime(now.year, now.month, now.day + days, 23, 59);
    final until = await showAppSheet<DateTime>(
      context,
      title: 'Pause repeating alarms',
      subtitle: 'For holidays and days off. One-time alarms still ring.',
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SheetOption(icon: Icons.today_outlined, title: 'Until end of tomorrow', onTap: () => Navigator.pop(ctx, endOf(1))),
          SheetOption(icon: Icons.weekend_outlined, title: 'For 3 days', onTap: () => Navigator.pop(ctx, endOf(3))),
          SheetOption(icon: Icons.beach_access_outlined, title: 'For a week', onTap: () => Navigator.pop(ctx, endOf(7))),
          SheetOption(
            icon: Icons.event_outlined,
            title: 'Pick a date…',
            onTap: () async {
              final d = await showDatePicker(
                context: ctx,
                firstDate: now,
                lastDate: now.add(const Duration(days: 365)),
                initialDate: now.add(const Duration(days: 7)),
                helpText: 'Pause until (and including)',
              );
              if (d != null && ctx.mounted) Navigator.pop(ctx, DateTime(d.year, d.month, d.day, 23, 59));
            },
          ),
        ],
      ),
    );
    if (until == null) return;
    await NativeApi.pauseAll(until);
    await _loadAlarms();
    _toast('Paused until ${DateFormat('EEE d MMM').format(until)}');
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

  void _deleteSelected() {
    final ids = _selected.toSet();
    if (ids.isEmpty) return;
    _exitSelect();
    _deleteWithUndo(ids);
  }

  // ---------- UI ----------

  Future<String?> _offSheet(AlarmGroup group, DateTime? next, bool skipping) {
    return showAppSheet<String>(
      context,
      title: group.title,
      subtitle: AlarmGroup.repeatText(group.days),
      builder: (c) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (group.isSnoozed)
            SheetOption(
              icon: Icons.snooze_rounded,
              title: 'Cancel snooze',
              subtitle:
                  'Stops the ${DateFormat('h:mm a').format(DateTime.fromMillisecondsSinceEpoch(group.snoozeAt!))} snooze, alarm stays on',
              onTap: () => Navigator.pop(c, 'snooze'),
            ),
          if (skipping)
            SheetOption(icon: Icons.undo_rounded, title: 'Undo skip', subtitle: 'Ring as usual again', onTap: () => Navigator.pop(c, 'undo'))
          else if (next != null)
            SheetOption(
              icon: Icons.event_busy_outlined,
              title: 'Off for ${AlarmGroup.dayWord(next)} only',
              subtitle: 'Skips ${DateFormat('EEE h:mm a').format(next)}, then rings as usual',
              onTap: () => Navigator.pop(c, 'skip'),
            ),
          SheetOption(
            icon: Icons.alarm_off_rounded,
            title: 'Turn off',
            subtitle: 'Stays off until you switch it on',
            onTap: () => Navigator.pop(c, 'off'),
          ),
        ],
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

  /// Top of the Alarm tab: big "time until next ring", the actual day + time, and a sleep hint at night.
  Widget _hero(AppColors c) {
    final next = _nextAlarm();
    final now = DateTime.now();
    final String lead, big, foot;
    String? sleep;
    if (next == null) {
      lead = 'Next alarm';
      big = 'All off';
      foot = 'Switch an alarm on below';
    } else {
      final d = next.difference(now);
      final days = d.inDays, h = d.inHours % 24, m = d.inMinutes % 60;
      lead = 'Rings in';
      big = days > 0
          ? '${days}d ${h}h'
          : h > 0
              ? '${h}h ${m}m'
              : '${m == 0 ? 1 : m} min';
      final day = AlarmGroup.dayWord(next);
      foot = '${day[0].toUpperCase()}${day.substring(1)}, ${DateFormat('h:mm a').format(next)}';
      // Evening / night: how much sleep you'd get going to bed now (15 min to fall asleep).
      final asleep = d.inMinutes - 15;
      if ((now.hour >= 19 || now.hour < 4) && asleep > 60 && d.inHours < 14) {
        sleep = 'Sleep now → ${asleep ~/ 60}h ${(asleep % 60).toString().padLeft(2, '0')}m of sleep';
      }
    }
    final accent = accentOf(context);
    return Semantics(
      label: next == null ? 'All alarms off' : '$lead $big, $foot${sleep == null ? '' : ', $sleep'}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.xl, 14, 64, Space.l), // right pad clears the gear
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(lead.toUpperCase(), style: AppType.caps(c.dim)),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown, // large phone font sizes
              alignment: Alignment.centerLeft,
              child: GlowNumber(big, size: 52, color: next == null ? c.dim : c.text, glow: next != null),
            ),
            const SizedBox(height: 4),
            Text(foot, style: TextStyle(color: next == null ? c.dim : accent, fontSize: 15, fontWeight: FontWeight.w500)),
            if (sleep != null) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Icon(Icons.bedtime_outlined, size: 15, color: c.dim),
                  const SizedBox(width: 6),
                  Flexible(child: Text(sleep, style: AppType.sub.copyWith(color: c.dim))),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _quickActions(AppColors c) {
    Widget chip(IconData icon, String text, VoidCallback onTap, {bool on = false}) {
      final accent = accentOf(context);
      return Material(
        color: on ? accent.withValues(alpha: 0.16) : c.surface,
        shape: StadiumBorder(side: BorderSide(color: on ? accent.withValues(alpha: 0.5) : c.outline)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 14, 8),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 17, color: on ? accent : c.dim),
              const SizedBox(width: 6),
              Text(text, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: on ? accent : c.text)),
            ]),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.m),
      child: Wrap(
        spacing: Space.s,
        runSpacing: Space.s,
        children: [
          chip(Icons.airline_seat_flat_outlined, 'Nap', _nap),
          if (_alarmGroups.any((g) => g.repeats))
            chip(_anyPaused ? Icons.play_arrow_rounded : Icons.beach_access_outlined, _anyPaused ? 'Resume all' : 'Pause all',
                _pause,
                on: _anyPaused),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);

    return PopScope(
      canPop: !_selecting, // back button leaves selection first
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selecting) _exitSelect();
      },
      child: Scaffold(
        body: Stack(
          children: [
            const PageGlow(),
            SafeArea(
              child: _selecting
                  ? Column(
                      children: [
                        SizedBox(height: 56, child: _selectionHeader()),
                        Expanded(child: _buildAlarmsList(header: const [])),
                      ],
                    )
                  : _buildAlarmsList(header: [
                      SizedBox(
                        width: double.infinity, // so the chip is placed against the screen edge
                        child: Stack(
                          children: [
                            if (_alarmGroups.isEmpty && _loaded) const SizedBox(height: 56) else _hero(c),
                            // Setup chip sits just left of the gear (same vertical centre).
                            const Positioned(top: 14, right: 60, child: SizedBox(height: 28, child: SetupChip())),
                          ],
                        ),
                      ),
                      const RingingBanner(),
                      if (_alarmGroups.isNotEmpty) _quickActions(c),
                      const TodayCard(),
                    ]),
            ),
          ],
        ),
        // RepaintBoundary: the breathing glow repaints only the button, not the whole page.
        floatingActionButton: _selecting
            ? null
            : RepaintBoundary(child: BubbleFab(color: accentOf(context), onTap: () => _openEditor())),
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
            style: AppType.title,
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
    final c = AppColors.of(context);
    final enabled = _selected.isNotEmpty;
    final fg = c.danger.withValues(alpha: enabled ? 1 : 0.35);
    return Material(
      color: c.surface,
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

  /// Header widgets scroll with the list (small phones / big fonts never overflow).
  Widget _buildAlarmsList({required List<Widget> header}) {
    if (_alarmGroups.isEmpty) {
      if (!_loaded) return ListView(children: header);
      return LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight),
            child: Column(
              children: [
                ...header,
                const SizedBox(height: Space.xl),
                _emptyState(),
                const SizedBox(height: 100), // keeps art above the + button
              ],
            ),
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 100),
      itemCount: header.length + _alarmGroups.length,
      itemBuilder: (context, i) {
        if (i < header.length) return header[i];
        final g = _alarmGroups[i - header.length];
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.l),
          child: AlarmCard(
            key: ValueKey(g.id),
            group: g,
            selecting: _selecting,
            selected: _selected.contains(g.id),
            onLongPress: _selecting ? null : () => _enterSelect(g),
            onTap: _selecting ? () => _toggleSelected(g) : () => _openEditor(edit: g),
            onExpand: () => setState(() => g.isExpanded = !g.isExpanded),
            onSwitch: () => _onSwitch(g),
            onDeleteAlarm: _deleteAlarm,
          ),
        );
      },
    );
  }

  Widget _emptyState() {
    final c = AppColors.of(context);
    Widget template(String title, String sub, TimeOfDay t, int days) => Padding(
          padding: const EdgeInsets.only(bottom: Space.s),
          child: AppCard(
            onTap: () => _openEditor(at: t, days: days),
            padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.m),
            child: Row(
              children: [
                Icon(Icons.alarm_add_outlined, color: accentOf(context)),
                const SizedBox(width: Space.m),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: AppType.body.copyWith(color: c.text)),
                    Text(sub, style: AppType.sub.copyWith(color: c.dim)),
                  ]),
                ),
                Icon(Icons.chevron_right_rounded, color: c.faint),
              ],
            ),
          ),
        );

    return Column(
      children: [
        const EmptyState(
          art: SleepyClock(),
          title: 'No alarms yet',
          body: 'Start with one of these, or tap + for your own.',
        ),
        const SizedBox(height: Space.l),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.page),
          child: Column(children: [
            template('Weekdays at 7:00', 'Mon – Fri', const TimeOfDay(hour: 7, minute: 0), Days.weekdays),
            template('Every day at 6:30', 'Daily', const TimeOfDay(hour: 6, minute: 30), Days.daily),
          ]),
        ),
      ],
    );
  }
}
