// lib/wheel_time_picker.dart
// Wheel time pickers: TimeWheels (inline, used by the alarm editor) and showWheelTimePicker (bottom sheet).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'models/alarm_group.dart';
import 'platform/native_api.dart';
import 'ui/ui.dart';

/// Dial "tick": short click sound (native SoundPool, system volume) + light haptic.
void _wheelTick() {
  HapticFeedback.selectionClick();
  NativeApi.wheelTick();
}

/// Standalone looping number wheel (same look + tick as the time picker). Used by Timer.
class DialWheel extends StatelessWidget {
  final FixedExtentScrollController controller;
  final int count;
  final int value;
  final ValueChanged<int> onChanged;
  final double itemExtent;
  final double selectedSize;

  const DialWheel({
    super.key,
    required this.controller,
    required this.count,
    required this.value,
    required this.onChanged,
    this.itemExtent = 64,
    this.selectedSize = 44,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return ListWheelScrollView.useDelegate(
      controller: controller,
      itemExtent: itemExtent,
      physics: const FixedExtentScrollPhysics(),
      diameterRatio: 2.5,
      perspective: 0.002,
      overAndUnderCenterOpacity: 0.8,
      onSelectedItemChanged: (raw) {
        _wheelTick();
        onChanged(((raw % count) + count) % count);
      },
      childDelegate: ListWheelChildLoopingListDelegate(
        children: List.generate(count, (i) {
          final sel = i == value;
          return Center(
            child: Text(
              i.toString().padLeft(2, '0'),
              style: TextStyle(
                fontSize: sel ? selectedSize : selectedSize * 0.75,
                color: sel ? c.text : c.faint,
                fontWeight: sel ? FontWeight.w500 : FontWeight.w300,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          );
        }),
      ),
    );
  }
}

/// Inline AM/PM | hour | minute wheels. Reports every change through [onChanged].
class TimeWheels extends StatefulWidget {
  final TimeOfDay initial;
  final ValueChanged<TimeOfDay> onChanged;
  final double itemExtent;
  final double selectedSize;

  const TimeWheels({
    super.key,
    required this.initial,
    required this.onChanged,
    this.itemExtent = 60,
    this.selectedSize = 42,
  });

  @override
  State<TimeWheels> createState() => _TimeWheelsState();
}

class _TimeWheelsState extends State<TimeWheels> {
  late int _hour12; // 1..12
  late int _minute; // 0..59
  late bool _isPm;

  late final FixedExtentScrollController _ampmCtrl;
  late final FixedExtentScrollController _hourCtrl;
  late final FixedExtentScrollController _minuteCtrl;

  @override
  void initState() {
    super.initState();
    final h = widget.initial.hour;
    _isPm = h >= 12;
    _hour12 = h % 12 == 0 ? 12 : h % 12;
    _minute = widget.initial.minute;
    _ampmCtrl = FixedExtentScrollController(initialItem: _isPm ? 1 : 0);
    // Large offset so looping wheels can scroll both ways from start.
    _hourCtrl = FixedExtentScrollController(initialItem: 1200 + (_hour12 - 1));
    _minuteCtrl = FixedExtentScrollController(initialItem: 6000 + _minute);
  }

  @override
  void dispose() {
    _ampmCtrl.dispose();
    _hourCtrl.dispose();
    _minuteCtrl.dispose();
    super.dispose();
  }

  void _emit() => widget.onChanged(TimeOfDay(hour: (_hour12 % 12) + (_isPm ? 12 : 0), minute: _minute));

  String _two(int n) => n.toString().padLeft(2, '0');

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    return SizedBox(
      height: widget.itemExtent * 3,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Selection band behind the middle row.
          Container(
            height: widget.itemExtent,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(Radii.s + 4),
              border: Border.all(color: accent.withValues(alpha: 0.25)),
            ),
          ),
          Row(
            children: [
              Expanded(
                flex: 4,
                child: _wheel(
                  controller: _hourCtrl,
                  count: 12,
                  looping: true,
                  label: (i) => _two(i + 1),
                  isSelected: (i) => i + 1 == _hour12,
                  onChanged: (i) {
                    setState(() => _hour12 = i + 1);
                    _emit();
                  },
                  c: c,
                ),
              ),
              Text(':', style: TextStyle(fontSize: widget.selectedSize * 0.8, color: c.dim)),
              Expanded(
                flex: 4,
                child: _wheel(
                  controller: _minuteCtrl,
                  count: 60,
                  looping: true,
                  label: _two,
                  isSelected: (i) => i == _minute,
                  onChanged: (i) {
                    setState(() => _minute = i);
                    _emit();
                  },
                  c: c,
                ),
              ),
              Expanded(
                flex: 3,
                child: _wheel(
                  controller: _ampmCtrl,
                  count: 2,
                  looping: false,
                  label: (i) => i == 0 ? 'AM' : 'PM',
                  isSelected: (i) => (i == 1) == _isPm,
                  onChanged: (i) {
                    setState(() => _isPm = i == 1);
                    _emit();
                  },
                  c: c,
                  size: widget.selectedSize * 0.55,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _wheel({
    required FixedExtentScrollController controller,
    required int count,
    required bool looping,
    required String Function(int) label,
    required bool Function(int) isSelected,
    required ValueChanged<int> onChanged,
    required AppColors c,
    double? size,
  }) {
    final s = size ?? widget.selectedSize;
    final children = List.generate(count, (i) {
      final sel = isSelected(i);
      return Center(
        child: Text(
          label(i),
          style: TextStyle(
            fontSize: sel ? s : s * 0.72,
            color: sel ? c.text : c.faint,
            fontWeight: sel ? FontWeight.w400 : FontWeight.w300,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      );
    });
    return Semantics(
      container: true,
      child: ListWheelScrollView.useDelegate(
        controller: controller,
        itemExtent: widget.itemExtent,
        physics: const FixedExtentScrollPhysics(),
        diameterRatio: 2.2,
        perspective: 0.003,
        overAndUnderCenterOpacity: 0.85,
        onSelectedItemChanged: (raw) {
          _wheelTick();
          onChanged(((raw % count) + count) % count);
        },
        childDelegate: looping
            ? ListWheelChildLoopingListDelegate(children: children)
            : ListWheelChildListDelegate(children: children),
      ),
    );
  }
}

/// Bottom-sheet wheel time picker. With [ringDays] (repeat bitmask, 0 = once) it shows a live
/// "Rings in 4h 57m · today 5:52 PM" line that updates while the wheels turn.
Future<TimeOfDay?> showWheelTimePicker(
  BuildContext context, {
  required TimeOfDay initialTime,
  String title = 'Select time',
  int? ringDays,
}) {
  var value = initialTime;
  return showAppSheet<TimeOfDay>(
    context,
    title: title,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheet) {
        final c = AppColors.of(ctx);
        String ringsIn() {
          final now = DateTime.now();
          final at = AlarmGroup.nextRing(value.hour, value.minute, ringDays ?? 0, now);
          return 'Rings ${AlarmGroup.inText(at.difference(now))} · ${AlarmGroup.dayWord(at)} ${AlarmGroup.fmt(at.hour, at.minute)}';
        }

        return Padding(
          padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.s),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (ringDays != null)
                Text(ringsIn(), style: AppType.sub.copyWith(color: Theme.of(ctx).colorScheme.primary, fontSize: 14)),
              const SizedBox(height: Space.m),
              TimeWheels(initial: initialTime, onChanged: (t) => setSheet(() => value = t)),
              const SizedBox(height: Space.l),
              Row(
                children: [
                  Expanded(child: PillButton.text('Cancel', onPressed: () => Navigator.pop(ctx), color: c.dim)),
                  const SizedBox(width: Space.m),
                  Expanded(child: PillButton('Done', onPressed: () => Navigator.pop(ctx, value))),
                ],
              ),
            ],
          ),
        );
      },
    ),
  );
}
