// Smoke tests: first run shows onboarding; after that the app starts on the tab bar.
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:first_ring/main.dart';
import 'package:first_ring/onboarding/onboarding_page.dart';
import 'package:first_ring/platform/native_api.dart';
import 'package:first_ring/wavy_nav_bar.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Native says these permissions are missing; everything else returns null.
  void mockNative(List<String> missing) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(NativeApi.channel, (call) async {
      if (call.method == 'missingPermissions') return missing;
      return null;
    });
  }

  testWidgets('App starts with the tab bar', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({onboardedPref: true});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(MyApp(prefs: prefs));
    await tester.pump();
    expect(find.byType(WavyNavBar), findsOneWidget);
  });

  testWidgets('First run: welcome -> missing permission -> ready -> tabs', (WidgetTester tester) async {
    mockNative(['exactAlarm']);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(MyApp(prefs: prefs));
    await tester.pump();
    expect(find.byType(OnboardingPage), findsOneWidget);

    await tester.tap(find.text('Get started'));
    await tester.pumpAndSettle();
    expect(find.text('Ring right on time'), findsOneWidget);

    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(find.text('Almost ready'), findsOneWidget);

    await tester.tap(find.text('Go to app'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1)); // home has looping art, so no pumpAndSettle
    expect(find.byType(WavyNavBar), findsOneWidget);
    expect(prefs.getBool(onboardedPref), isTrue);
    expect(find.text('Setup · 1'), findsOneWidget); // leftover step lives in the chip now
  });

  testWidgets('Nothing missing: welcome goes straight to ready', (WidgetTester tester) async {
    mockNative([]);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(MyApp(prefs: prefs));
    await tester.pump();
    await tester.tap(find.text('Get started'));
    await tester.pumpAndSettle();
    expect(find.text('You\'re all set'), findsOneWidget);
  });
}
