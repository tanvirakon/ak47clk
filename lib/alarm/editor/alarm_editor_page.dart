// lib/alarm/editor/alarm_editor_page.dart
// Full-screen alarm editor: time (inline wheels) or series (start/end/interval + timeline), repeat days,
// label, wake-up tasks / check / today's plan, sound, vibration, snooze.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/alarm_group.dart';
import '../../platform/native_api.dart';
import '../../ui/ui.dart';
import '../../wheel_time_picker.dart';
import '../interval_widgets.dart';
import 'alarm_draft.dart';
import 'editor_sheets.dart';

export 'alarm_draft.dart';

enum EditorResult { saved, deleted }

/// Opens the editor for [draft]. [editing] = the group being edited (null = new alarm).
Future<EditorResult?> openAlarmEditor(BuildContext context, AlarmDraft draft, {AlarmGroup? editing}) =>
    Navigator.of(context).push<EditorResult>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => AlarmEditorPage(draft: draft, editing: editing),
    ));

class AlarmEditorPage extends StatefulWidget {
  final AlarmDraft draft;
  final AlarmGroup? editing;
  const AlarmEditorPage({super.key, required this.draft, this.editing});

  @override
  State<AlarmEditorPage> createState() => _AlarmEditorPageState();
}

class _AlarmEditorPageState extends State<AlarmEditorPage> {
  AlarmDraft get d => widget.draft;
  bool get _editing => widget.editing != null;
  late final TextEditingController _label = TextEditingController(text: d.label);
  bool _vibrateDefault = true;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    unawaited(NativeApi.getVibrate().then((v) {
      if (mounted) setState(() => _vibrateDefault = v);
    }, onError: (_) {}));
    // Tone name for display (only the uri is stored).
    final tone = d.opts.tone;
    if (tone != null && d.opts.toneName == null) {
      unawaited(NativeApi.toneName(tone).then((n) {
        if (mounted && n != null) setState(() => d.opts = d.opts.copyWith(toneName: n));
      }, onError: (_) {}));
    }
    // "Rings in" stays right while the editor is open.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _label.dispose();
    super.dispose();
  }

  void _save() {
    d.label = _label.text;
    if (!d.single && d.spanMinutes > 0 && d.interval > d.spanMinutes) {
      _toast('The interval is longer than the series');
      return;
    }
    HapticFeedback.mediumImpact();
    Navigator.pop(context, EditorResult.saved);
  }

  Future<void> _delete() async {
    final ok = await confirmDialog(context,
        title: 'Delete this alarm?', body: 'It will stop ringing and be removed.', action: 'Delete', destructive: true);
    if (ok && mounted) Navigator.pop(context, EditorResult.deleted);
  }

  void _toast(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  // ---------------- build ----------------

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.close_rounded), tooltip: 'Cancel', onPressed: () => Navigator.pop(context)),
        title: Text(_editing ? 'Edit alarm' : 'New alarm', style: AppType.title.copyWith(color: c.text)),
        actions: [
          TextButton(onPressed: _save, child: const Text('Save', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
          const SizedBox(width: 8),
        ],
      ),
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(Space.page, Space.s, Space.page, 120),
          children: [
            if (!_editing) ...[
              Segmented<bool>(
                values: const [true, false],
                labels: const ['Single alarm', 'Series'],
                selected: d.single,
                onChanged: (v) => setState(() => d.single = v),
              ),
              const SizedBox(height: Space.l),
            ],
            AnimatedSize(
              duration: Motion.normal,
              curve: Motion.standard,
              alignment: Alignment.topCenter,
              child: d.single ? _singleTime(c) : _series(c),
            ),
            const SectionHeader('Repeat'),
            DayChips(days: d.days, onChanged: (v) => setState(() => d.days = v)),
            const SectionHeader('Label'),
            TextField(
              controller: _label,
              maxLength: 60,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(hintText: 'e.g. Gym, Work, Take meds', counterText: ''),
            ),
            SectionHeader('Wake-up', subtitle: d.isMorning ? 'Morning alarm: tasks help you really get up' : null),
            RowGroup(children: [
              ListRow(
                icon: Icons.psychology_alt_outlined,
                title: 'Wake-up tasks',
                subtitle: d.opts.barriers.isEmpty
                    ? (d.isMorning ? 'None · recommended for this one' : 'None')
                    : d.opts.barriersText,
                onTap: () async {
                  final b = await showBarrierSheet(context, d.opts.barriers);
                  if (b != null) setState(() => d.opts = d.opts.copyWith(barriers: b));
                },
              ),
              ListRow(
                icon: Icons.verified_user_outlined,
                title: 'Wake-up check',
                subtitle: d.opts.wakeCheckText,
                onTap: () async {
                  final m = await showWakeCheckSheet(context, d.opts.wakeCheckMin);
                  if (m != null) setState(() => d.opts = d.opts.copyWith(wakeCheckMin: m));
                },
              ),
              ListRow(
                icon: Icons.flag_outlined,
                title: 'Ask for today\'s plan',
                subtitle: 'After you turn it off: one thing you\'ll get done today',
                trailing: Switch(
                  value: d.opts.askIntention,
                  onChanged: (v) => setState(() => d.opts = d.opts.copyWith(askIntention: v)),
                ),
                onTap: () => setState(() => d.opts = d.opts.copyWith(askIntention: !d.opts.askIntention)),
              ),
            ]),
            const SectionHeader('Ringing'),
            RowGroup(children: [
              ListRow(
                icon: Icons.music_note_outlined,
                title: 'Sound',
                subtitle: d.opts.soundText,
                onTap: () async {
                  final o = await showSoundSheet(context, d.opts);
                  if (o != null) setState(() => d.opts = o);
                },
              ),
              ListRow(
                icon: Icons.vibration_rounded,
                title: 'Vibrate',
                trailing: Switch(
                  value: d.opts.vibrate ?? _vibrateDefault,
                  onChanged: (v) => setState(() => d.opts = d.opts.copyWith(vibrate: v)),
                ),
                onTap: () => setState(() => d.opts = d.opts.copyWith(vibrate: !(d.opts.vibrate ?? _vibrateDefault))),
              ),
              ListRow(
                icon: Icons.snooze_rounded,
                title: 'Snooze',
                subtitle: d.opts.snoozeText,
                onTap: () async {
                  final o = await showSnoozeSheet(context, d.opts);
                  if (o != null) setState(() => d.opts = o);
                },
              ),
            ]),
            if (_editing) ...[
              const SizedBox(height: Space.xl),
              PillButton.text('Delete alarm', icon: Icons.delete_outline_rounded, color: c.danger, onPressed: _delete),
            ],
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.page, Space.s, Space.page, Space.m),
          child: PillButton(_editing ? 'Save' : (d.single ? 'Set alarm' : 'Set ${d.ringCount} alarms'), onPressed: _save),
        ),
      ),
    );
  }

  /// "Rings in 7h 20m · tomorrow 6:30 AM" (and how much sleep that is from now).
  Widget _ringsIn(TimeOfDay t) {
    final now = DateTime.now();
    final at = AlarmGroup.nextRing(t.hour, t.minute, d.days, now);
    final accent = Theme.of(context).colorScheme.primary;
    return Semantics(
      liveRegion: true,
      child: Text(
        'Rings ${AlarmGroup.inText(at.difference(now))} · ${AlarmGroup.dayWord(at)} ${AlarmGroup.fmt(at.hour, at.minute)}',
        textAlign: TextAlign.center,
        style: AppType.sub.copyWith(color: accent, fontSize: 14, fontWeight: FontWeight.w500),
      ),
    );
  }

  Widget _singleTime(AppColors c) => Column(
        key: const ValueKey('single'),
        children: [
          TimeWheels(
            initial: d.singleTime,
            itemExtent: 64,
            selectedSize: 48,
            onChanged: (t) => setState(() => d.singleTime = t),
          ),
          const SizedBox(height: Space.s),
          _ringsIn(d.singleTime),
        ],
      );

  // ---------------- series ----------------

  Future<void> _pick(bool isFrom) async {
    final picked = await showWheelTimePicker(
      context,
      initialTime: isFrom ? d.from : d.to,
      title: isFrom ? 'Series starts' : 'Series ends',
      ringDays: isFrom ? d.days : null,
    );
    if (picked != null) setState(() => isFrom ? d.from = picked : d.to = picked);
  }

  /// End = start + [minutes].
  void _span(int minutes) {
    HapticFeedback.selectionClick();
    final t = d.from.hour * 60 + d.from.minute + minutes;
    setState(() => d.to = TimeOfDay(hour: (t ~/ 60) % 24, minute: t % 60));
  }

  Widget _series(AppColors c) {
    final accent = Theme.of(context).colorScheme.primary;
    return Column(
      key: const ValueKey('series'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: _TimeTile(label: 'STARTS', t: d.from, onTap: () => _pick(true))),
                  Icon(Icons.arrow_forward_rounded, color: c.faint),
                  Expanded(child: _TimeTile(label: 'ENDS', t: d.to, onTap: () => _pick(false), end: true)),
                ],
              ),
              const SizedBox(height: Space.m),
              Wrap(
                spacing: Space.s,
                children: [
                  for (final m in const [30, 60, 90])
                    ActionChip(
                      label: Text('+$m min'),
                      onPressed: () => _span(m),
                      shape: StadiumBorder(side: BorderSide(color: c.outline)),
                      backgroundColor: c.surfaceHigh,
                      labelStyle: TextStyle(color: c.dim, fontWeight: FontWeight.w500),
                    ),
                ],
              ),
              const SizedBox(height: Space.l),
              IntervalStepper(
                value: d.interval,
                onChanged: (v) => setState(() => d.interval = v),
                accent: accent,
                fg: c.text,
                dim: c.dim,
                buttonBg: c.surfaceHigh,
              ),
              const SizedBox(height: Space.l),
              _Timeline(draft: d),
            ],
          ),
        ),
        const SizedBox(height: Space.s),
        _ringsIn(d.from),
      ],
    );
  }
}

class _TimeTile extends StatelessWidget {
  final String label;
  final TimeOfDay t;
  final VoidCallback onTap;
  final bool end;
  const _TimeTile({required this.label, required this.t, required this.onTap, this.end = false});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final h = t.hourOfPeriod == 0 ? 12 : t.hourOfPeriod;
    return Semantics(
      button: true,
      label: '$label ${AlarmGroup.fmt(t.hour, t.minute)}',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.s),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
          child: Column(
            crossAxisAlignment: end ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              Text(label, style: AppType.caps(c.dim)),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text('$h:${t.minute.toString().padLeft(2, '0')}', style: AppType.time(36, color: c.text, weight: FontWeight.w300)),
                    const SizedBox(width: 4),
                    Text(t.period == DayPeriod.am ? 'AM' : 'PM', style: TextStyle(fontSize: 13, color: c.dim)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Horizontal preview of the series: one dot per ring between start and end.
class _Timeline extends StatelessWidget {
  final AlarmDraft draft;
  const _Timeline({required this.draft});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    final n = draft.ringCount;
    final shown = n.clamp(1, 40);
    return Semantics(
      label: '$n alarms, every ${draft.interval} minutes',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 22,
            child: CustomPaint(painter: _TimelinePainter(count: shown, accent: accent, line: c.outline)),
          ),
          const SizedBox(height: 6),
          Text(
            n == 1 ? '1 alarm' : '$n alarms · every ${draft.interval} min · ${draft.spanMinutes} min in total',
            style: AppType.sub.copyWith(color: c.dim),
          ),
        ],
      ),
    );
  }
}

class _TimelinePainter extends CustomPainter {
  final int count;
  final Color accent, line;
  _TimelinePainter({required this.count, required this.accent, required this.line});

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    canvas.drawLine(Offset(4, y), Offset(size.width - 4, y), Paint()
      ..color = line
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round);
    for (var i = 0; i < count; i++) {
      final x = count == 1 ? size.width / 2 : 6 + (size.width - 12) * i / (count - 1);
      final first = i == 0;
      canvas.drawCircle(Offset(x, y), first ? 6 : 4, Paint()..color = first ? accent : accent.withValues(alpha: 0.6));
    }
  }

  @override
  bool shouldRepaint(_TimelinePainter old) => old.count != count || old.accent != accent || old.line != line;
}
