// The logo painter (also the source of the launcher icons) paints in every style without errors.
import 'package:first_ring/ui/components/app_logo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('AppLogo paints in every style and size', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Wrap(children: [
          for (final style in DawnStyle.values)
            for (final size in const [16.0, 48.0, 192.0]) AppLogo(size: size, style: style),
        ]),
      ),
    ));
    expect(tester.takeException(), isNull);
    expect(find.bySemanticsLabel('First Ring logo'), findsNWidgets(DawnStyle.values.length * 3));
  });

  test('repaints only when style or scale change', () {
    const a = DawnDialPainter();
    expect(a.shouldRepaint(const DawnDialPainter()), isFalse);
    expect(a.shouldRepaint(const DawnDialPainter(style: DawnStyle.glyph)), isTrue);
    expect(a.shouldRepaint(const DawnDialPainter(glyphScale: 0.85)), isTrue);
  });
}
