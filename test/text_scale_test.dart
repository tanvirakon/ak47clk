// Large phone font sizes must not overflow (the app caps scaling at 1.4x in main.dart).
import 'package:first_ring/alarm/alarm_card.dart';
import 'package:first_ring/alarm/editor/alarm_editor_page.dart';
import 'package:first_ring/bedtime/bedtime_page.dart';
import 'package:first_ring/models/alarm_group.dart';
import 'package:first_ring/settings_page.dart';
import 'package:first_ring/theme_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget scaled(Widget child) => MaterialApp(home: child);

/// Narrow phone with the system font size at 1.4x (MaterialApp reads both from the view).
void bigFontPhone(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 780);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = 1.4;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('alarm cards at 1.4x on a narrow phone', (tester) async {
    bigFontPhone(tester);

    final interval = AlarmGroup.fromJson({
      'id': 1, 'fromHour': 23, 'fromMinute': 45, 'toHour': 12, 'toMinute': 45, 'interval': 5,
      'enabled': true, 'days': (1 << 6) | (1 << 1) | (1 << 3),
      'alarms': [for (var i = 0; i < 3; i++) {'id': 100000 + i, 'hour': 23, 'minute': 45}],
    });
    final single = AlarmGroup.fromJson({
      'id': 2, 'single': true, 'label': 'A rather long label for the gym', 'days': (1 << 6) | (1 << 2),
      'alarms': [{'id': 100010, 'hour': 12, 'minute': 45}],
    });
    await tester.pumpWidget(scaled(Scaffold(
      body: ListView(children: [
        for (final g in [interval, single])
          AlarmCard(
            group: g, selecting: false, selected: false,
            onTap: () {}, onLongPress: null, onSwitch: () {}, onDeleteAlarm: (_) {},
          ),
      ]),
    )));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('alarm editor (single + series) at 1.4x', (tester) async {
    bigFontPhone(tester);
    final draft = AlarmDraft()..opts = const AlarmOpts(barriers: [Barrier.mathTask()], wakeCheckMin: 5, volume: 80);
    await tester.pumpWidget(scaled(AlarmEditorPage(draft: draft)));
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Series'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('bedtime tab at 1.4x', (tester) async {
    bigFontPhone(tester);
    await tester.pumpWidget(scaled(const BedtimePage()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings at 1.4x', (tester) async {
    bigFontPhone(tester);

    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => ThemeProvider(prefs),
      child: scaled(const SettingsPage()),
    ));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
