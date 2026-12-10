// lib/timer_tab.dart
// Timer tab: a Timer | Stopwatch switch on top (tap only; swiping still changes tabs), both kept alive.
import 'package:flutter/material.dart';
import 'stopwatch_page.dart';
import 'timer_page.dart';
import 'ui/ui.dart';

/// 0 = Timer, 1 = Stopwatch. HomeShell sets it when a stopwatch notification opens the app.
final ValueNotifier<int> timerSegment = ValueNotifier(0);

class TimerTab extends StatelessWidget {
  const TimerTab({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          const PageGlow(height: 300),
          SafeArea(
            child: ValueListenableBuilder<int>(
              valueListenable: timerSegment,
              builder: (context, seg, _) => Column(
                children: [
                  // Right pad clears the fixed settings gear.
                  Padding(
                    padding: const EdgeInsets.fromLTRB(Space.page, 6, 64, 0),
                    child: Segmented<int>(
                      values: const [0, 1],
                      labels: const ['Timer', 'Stopwatch'],
                      selected: seg,
                      onChanged: (v) => timerSegment.value = v,
                    ),
                  ),
                  Expanded(
                    child: IndexedStack(
                      index: seg,
                      children: [
                        TickerMode(enabled: seg == 0, child: const TimerPage()),
                        TickerMode(enabled: seg == 1, child: const StopwatchPage()),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
