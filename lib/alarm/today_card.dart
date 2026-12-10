// lib/alarm/today_card.dart
// "Today" card on the Alarm tab: today's plan (1 main thing + up to 2 small ones) with checkboxes.
// Data lives natively (Intentions.kt); the ring screen, notifications and this card all edit the same plan.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/day_plan.dart';
import '../platform/native_api.dart';
import '../ui/ui.dart';

class TodayCard extends StatefulWidget {
  const TodayCard({super.key});

  @override
  State<TodayCard> createState() => _TodayCardState();
}

class _TodayCardState extends State<TodayCard> with WidgetsBindingObserver {
  DayPlan? _plan;
  IntentionSettings _settings = const IntentionSettings();
  bool _loaded = false;

  String get _today => DayPlan.keyOf(DateTime.now());

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    NativeApi.intentionChanged.addListener(_load);
    unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    NativeApi.intentionChanged.removeListener(_load);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_load()); // a new day, or a notification button
  }

  Future<void> _load() async {
    try {
      final plans = await NativeApi.getPlans(DateTime.now());
      final s = await NativeApi.getIntentionSettings();
      if (mounted) {
        setState(() {
          _plan = plans[_today];
          _settings = s;
          _loaded = true;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  Future<void> _toggle(int index, bool done) async {
    unawaited(HapticFeedback.lightImpact());
    await NativeApi.setPlanDone(_today, index, done);
    await _load();
    if (done && index == 0 && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Main thing done. That\'s the day won')));
    }
  }

  Future<void> _edit() async {
    final saved = await showPlanSheet(context, _plan);
    if (saved) await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded || !_settings.enabled) return const SizedBox.shrink();
    final c = AppColors.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    final p = _plan;

    if (p == null) {
      // Empty: a slim invitation, not a big empty box.
      return Padding(
        padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.m),
        child: AppCard(
          onTap: _edit,
          padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: 14),
          child: Row(
            children: [
              Icon(Icons.flag_outlined, color: accent),
              const SizedBox(width: Space.m),
              Expanded(
                child: Text('Plan today: what\'s the one thing?', style: AppType.body.copyWith(color: c.text)),
              ),
              Icon(Icons.add_rounded, color: accent),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.m),
      child: AppCard(
        onTap: _edit,
        padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.s, Space.s),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('TODAY', style: AppType.caps(accent)),
                const SizedBox(width: Space.s),
                if (p.from != null) const TagChip('From yesterday', icon: Icons.redo_rounded),
                const Spacer(),
                Text('${p.doneCount}/${p.items.length}', style: AppType.sub.copyWith(color: c.dim)),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Edit today\'s plan',
                  icon: Icon(Icons.edit_outlined, size: 18, color: c.dim),
                  onPressed: _edit,
                ),
              ],
            ),
            _item(p.main, 0, main: true, c: c, accent: accent),
            for (var i = 0; i < p.extras.length; i++) _item(p.extras[i], i + 1, c: c, accent: accent),
          ],
        ),
      ),
    );
  }

  Widget _item(PlanItem it, int index, {bool main = false, required AppColors c, required Color accent}) {
    return Semantics(
      checked: it.done,
      label: main ? 'Main thing: ${it.text}' : it.text,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.s),
        onTap: () => _toggle(index, !it.done),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              AnimatedContainer(
                duration: Motion.fast,
                width: main ? 26 : 22,
                height: main ? 26 : 22,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: it.done ? c.ok : Colors.transparent,
                  border: Border.all(color: it.done ? c.ok : (main ? accent : c.faint), width: 2),
                ),
                child: it.done ? Icon(Icons.check_rounded, size: main ? 18 : 15, color: c.bg) : null,
              ),
              const SizedBox(width: Space.m),
              Expanded(
                child: AnimatedDefaultTextStyle(
                  duration: Motion.fast,
                  style: (main ? AppType.title.copyWith(fontSize: 17) : AppType.body.copyWith(fontWeight: FontWeight.w400))
                      .copyWith(
                    color: it.done ? c.faint : c.text,
                    decoration: it.done ? TextDecoration.lineThrough : null,
                    decorationColor: c.faint,
                  ),
                  child: Text(it.text, maxLines: 2, overflow: TextOverflow.ellipsis),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Edit / create today's plan. Returns true if something was saved or cleared.
Future<bool> showPlanSheet(BuildContext context, DayPlan? plan) async {
  final main = TextEditingController(text: plan?.main.text ?? '');
  final extras = [
    for (var i = 0; i < 2; i++) TextEditingController(text: plan != null && i < plan.extras.length ? plan.extras[i].text : ''),
  ];
  var showExtras = plan?.extras.isNotEmpty ?? false;
  final today = DayPlan.keyOf(DateTime.now());

  final r = await showAppSheet<bool>(
    context,
    title: 'Today\'s plan',
    subtitle: 'One main thing. Up to two small ones. That\'s it.',
    builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
      final c = AppColors.of(ctx);
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: main,
              autofocus: plan == null,
              maxLength: 80,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                hintText: 'The one main thing',
                counterText: '',
                prefixIcon: Icon(Icons.flag_outlined),
              ),
            ),
            if (showExtras)
              for (final e in extras) ...[
                const SizedBox(height: Space.s),
                TextField(
                  controller: e,
                  maxLength: 80,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    hintText: 'A small one (optional)',
                    counterText: '',
                    prefixIcon: Icon(Icons.radio_button_unchecked_rounded, size: 18),
                  ),
                ),
              ]
            else
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => set(() => showExtras = true),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add small ones'),
                ),
              ),
            const SizedBox(height: Space.l),
            PillButton('Save', onPressed: () async {
              final m = main.text.trim();
              if (m.isEmpty) return;
              await NativeApi.savePlan(m, [for (final e in extras) e.text.trim()]..removeWhere((t) => t.isEmpty), day: today);
              if (ctx.mounted) Navigator.pop(ctx, true);
            }),
            if (plan != null)
              PillButton.text('Clear today\'s plan', color: c.danger, onPressed: () async {
                await NativeApi.clearPlan(today);
                if (ctx.mounted) Navigator.pop(ctx, true);
              }),
          ],
        ),
      );
    }),
  );
  Future.delayed(const Duration(milliseconds: 500), () {
    main.dispose();
    for (final e in extras) {
      e.dispose();
    }
  });
  return r == true;
}
