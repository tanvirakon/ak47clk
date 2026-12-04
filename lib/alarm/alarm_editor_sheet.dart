// lib/alarm/alarm_editor_sheet.dart
// The "liquid bubble" add / edit card that grows out of the + button.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../clock_widgets.dart';
import '../models/alarm_group.dart';
import '../wheel_time_picker.dart';
import 'interval_widgets.dart';

/// What the editor edits. The page keeps one draft, so interval settings and the
/// Single/Interval choice are remembered between opens.
class AlarmDraft {
  bool single = true;
  TimeOfDay singleTime = TimeOfDay.now();
  String? label; // no UI field for now; kept so editing doesn't drop a saved label
  int days = 0; // repeat bitmask (0 = Once), shared by single + interval
  TimeOfDay from, to;
  int interval = 2;

  AlarmDraft()
    : from = TimeOfDay.now(),
      to = TimeOfDay(hour: (TimeOfDay.now().hour + 1) % 24, minute: TimeOfDay.now().minute);

  /// Fresh single-alarm fields for "add", or prefilled from [edit].
  void reset({AlarmGroup? edit}) {
    if (edit != null && edit.alarms.isNotEmpty) {
      single = true;
      singleTime = TimeOfDay(hour: edit.alarms.first.hour, minute: edit.alarms.first.minute);
      label = edit.label;
      days = edit.days;
    } else {
      singleTime = TimeOfDay.now();
      label = null;
      days = 0;
    }
  }
}

/// Shows the editor. Edits [draft] in place; returns true if the user tapped Set / Save.
Future<bool> showAlarmEditor(BuildContext context, AlarmDraft draft, {bool editing = false}) async {
  final saved = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: 0.45),
    transitionDuration: const Duration(milliseconds: 320),
    // Card built once here (not every animation frame) and cached in its own layer.
    pageBuilder:
        (ctx, _, __) => Padding(
          // lift the card above the keyboard when typing
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: Align(
            alignment: Alignment.bottomCenter,
            child: RepaintBoundary(child: _EditorCard(draft: draft, editing: editing)),
          ),
        ),
    transitionBuilder: (ctx, anim, _, child) {
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutBack, reverseCurve: Curves.easeInCubic);
      return ScaleTransition(
        scale: curved,
        alignment: Alignment.bottomRight,
        child: FadeTransition(opacity: anim, child: child),
      );
    },
  );
  return saved == true;
}

class _EditorCard extends StatefulWidget {
  final AlarmDraft draft;
  final bool editing;
  const _EditorCard({required this.draft, required this.editing});

  @override
  State<_EditorCard> createState() => _EditorCardState();
}

class _EditorCardState extends State<_EditorCard> {
  AlarmDraft get d => widget.draft;

  Future<void> _pick(bool isFrom) async {
    final picked = await showWheelTimePicker(
      context,
      initialTime: isFrom ? d.from : d.to,
      title: isFrom ? 'Start time' : 'End time',
      ringDays: isFrom ? d.days : null, // the series starts ringing at From
    );
    if (picked != null) setState(() => isFrom ? d.from = picked : d.to = picked);
  }

  Future<void> _pickSingle() async {
    final picked = await showWheelTimePicker(context, initialTime: d.singleTime, title: 'Alarm time', ringDays: d.days);
    if (picked != null) setState(() => d.singleTime = picked);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : Colors.black87;
    final dim = isDark ? Colors.white54 : Colors.black54;
    final accent = accentOf(context);

    final singleBody = <Widget>[
      Center(child: _TimeTile(label: 'RINGS AT', t: d.singleTime, onTap: _pickSingle, fg: fg, dim: dim, big: true)),
      Center(child: _ringsIn(d.singleTime, accent)),
      const SizedBox(height: 16),
      _repeatPicker(isDark, accent, fg, dim),
    ];

    final soft = isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.06);

    // Start / end times (tap = wheel picker), then the interval stepper.
    final intervalBody = <Widget>[
      Row(
        children: [
          _TimeTile(
            label: 'START',
            t: d.from,
            onTap: () => _pick(true),
            fg: fg,
            dim: dim,
            align: CrossAxisAlignment.start,
          ),
          const Spacer(),
          _TimeTile(label: 'END', t: d.to, onTap: () => _pick(false), fg: fg, dim: dim, align: CrossAxisAlignment.end),
        ],
      ),
      _ringsIn(d.from, accent),
      const SizedBox(height: 20),
      IntervalStepper(
        value: d.interval,
        onChanged: (v) => setState(() => d.interval = v),
        accent: accent,
        fg: fg,
        dim: dim,
        buttonBg: soft,
      ),
      const SizedBox(height: 20),
      _repeatPicker(isDark, accent, fg, dim),
    ];

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(36),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.5 : 0.12),
                blurRadius: 32,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(36),
            child: Container(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(36),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors:
                      isDark
                          ? [const Color(0xFF2A2D35), const Color(0xFF1A1C21)]
                          : [const Color(0xFFFFFFFF), const Color(0xFFF1F3F8)],
                ),
                border: Border.all(color: isDark ? Colors.white12 : Colors.white, width: 1),
              ),
              child: Material(
                color: Colors.transparent,
                // Scrolls only if the phone is too short (small screen / big font) for the interval card.
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (widget.editing)
                          Text('Edit alarm', style: TextStyle(color: dim, fontSize: 14))
                        else
                          _modeSwitch(isDark, accent, dim),
                        const SizedBox(height: 16),
                        AnimatedSize(
                          duration: const Duration(milliseconds: 200),
                          curve: Curves.easeOut,
                          alignment: Alignment.topCenter,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: d.single ? singleBody : intervalBody,
                          ),
                        ),
                        const SizedBox(height: 24),
                        Row(
                          children: [
                            Expanded(
                              child: _Pill(
                                text: 'Cancel',
                                bg: isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.06),
                                fg: fg,
                                onTap: () => Navigator.pop(context, false),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _Pill(
                                text: widget.editing ? 'Save' : (d.single ? 'Set alarm' : 'Set alarms'),
                                bg: accent,
                                fg: isDark ? Colors.black : Colors.white,
                                onTap: () => Navigator.pop(context, true),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// "Rings in 7h 20m · tomorrow 6:30 AM", live as time / days change. Shows how much sleep you'll get.
  Widget _ringsIn(TimeOfDay t, Color accent) {
    final now = DateTime.now();
    final at = AlarmGroup.nextRing(t.hour, t.minute, d.days, now);
    final text =
        'Rings ${AlarmGroup.inText(at.difference(now))} · '
        '${AlarmGroup.dayWord(at)} ${AlarmGroup.fmt(at.hour, at.minute)}';
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text(text, style: TextStyle(color: accent, fontSize: 13)),
    );
  }

  Widget _choice(String text, bool sel, bool isDark, Color accent, VoidCallback onTap) => ChoiceChip(
    label: Text(text),
    selected: sel,
    showCheckmark: false,
    shape: const StadiumBorder(),
    selectedColor: accent.withValues(alpha: 0.25),
    side: BorderSide(color: sel ? accent : (isDark ? Colors.white24 : Colors.black12)),
    onSelected: (_) => onTap(),
  );

  /// Single | Interval segmented switch at the top of the add card.
  Widget _modeSwitch(bool isDark, Color accent, Color dim) {
    Widget seg(String text, bool single) {
      final sel = d.single == single;
      return Expanded(
        child: GestureDetector(
          onTap: () {
            FocusScope.of(context).unfocus();
            setState(() => d.single = single);
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: sel ? accent : Colors.transparent,
              borderRadius: BorderRadius.circular(24),
            ),
            alignment: Alignment.center,
            child: Text(
              text,
              style: TextStyle(fontWeight: FontWeight.w500, color: sel ? (isDark ? Colors.black : Colors.white) : dim),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(28),
      ),
      child: Row(children: [seg('Single', true), seg('Interval', false)]),
    );
  }

  /// Repeat section: Once | Daily chips, then Sat → Fri day circles.
  Widget _repeatPicker(bool isDark, Color accent, Color fg, Color dim) {
    final onAccent = isDark ? Colors.black : Colors.white;
    final off = isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.05);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('REPEAT', style: capsLabel(dim)),
        const SizedBox(height: 10),
        Row(
          children: [
            for (final (text, value) in const [('Once', 0), ('Daily', AlarmGroup.daily)])
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: _choice(text, d.days == value, isDark, accent, () => setState(() => d.days = value)),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            for (final (bit, name) in AlarmGroup.weekOrder)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => d.days ^= 1 << bit);
                    },
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: d.days & (1 << bit) != 0 ? accent : off,
                        ),
                        alignment: Alignment.center,
                        child: FittedBox(
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Text(
                              name,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: d.days & (1 << bit) != 0 ? onAccent : fg,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _TimeTile extends StatelessWidget {
  final String label;
  final TimeOfDay t;
  final VoidCallback onTap;
  final Color fg, dim;
  final bool big;
  final CrossAxisAlignment align;
  const _TimeTile({
    required this.label,
    required this.t,
    required this.onTap,
    required this.fg,
    required this.dim,
    this.big = false,
    this.align = CrossAxisAlignment.center,
  });

  @override
  Widget build(BuildContext context) {
    final h = t.hourOfPeriod == 0 ? 12 : t.hourOfPeriod;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Column(
          crossAxisAlignment: align,
          children: [
            Text(label, style: capsLabel(dim)),
            const SizedBox(height: 4),
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  '$h:${t.minute.toString().padLeft(2, '0')}',
                  style: TextStyle(fontSize: big ? 56 : 34, fontWeight: FontWeight.w300, color: fg),
                ),
                const SizedBox(width: 4),
                Text(t.period == DayPeriod.am ? 'AM' : 'PM', style: TextStyle(fontSize: 13, color: dim)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final String text;
  final Color bg, fg;
  final VoidCallback onTap;
  const _Pill({required this.text, required this.bg, required this.fg, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(32),
      child: InkWell(
        borderRadius: BorderRadius.circular(32),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Center(child: Text(text, style: TextStyle(color: fg, fontSize: 16, fontWeight: FontWeight.w500))),
        ),
      ),
    );
  }
}
