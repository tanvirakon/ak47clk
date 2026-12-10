// tool/render_icons.dart
// Renders the "First Ring" icon PNGs from the logo painter (lib/ui/components/app_logo.dart).
// Not part of the normal test run (lives outside test/). Run:
//   flutter test tool/render_icons.dart
//   dart run flutter_launcher_icons
import 'dart:io';
import 'dart:ui' as ui;

import 'package:first_ring/ui/components/app_logo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Glyph scale for the adaptive foreground / monochrome layers: launchers show only the inner 72 of
/// 108 dp (a circle of radius ~0.33 of the layer), so the glyph must sit well inside it.
const adaptiveScale = 0.85;

Future<void> _save(String path, ui.Picture picture, int px) async {
  final img = await picture.toImage(px, px);
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  File(path)
    ..createSync(recursive: true)
    ..writeAsBytesSync(data!.buffer.asUint8List());
  // ignore: avoid_print
  print('wrote $path (${px}px)');
}

Future<void> _render(String path, int px, DawnDialPainter painter) async {
  final rec = ui.PictureRecorder();
  painter.paint(Canvas(rec), Size(px.toDouble(), px.toDouble()));
  await _save(path, rec.endRecording(), px);
}

/// What a round-mask launcher shows of the adaptive icon (inner 72/108 dp circle), zoomed to fill [px].
Future<void> _renderRoundPreview(String path, int px) async {
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec);
  final full = px / (72 / 108);
  canvas.translate(-(full - px) / 2, -(full - px) / 2);
  canvas.clipPath(Path()..addOval(Rect.fromCircle(center: Offset(full / 2, full / 2), radius: px / 2)));
  const DawnDialPainter(style: DawnStyle.background).paint(canvas, Size(full, full));
  const DawnDialPainter(style: DawnStyle.glyph, glyphScale: adaptiveScale).paint(canvas, Size(full, full));
  await _save(path, rec.endRecording(), px);
}

void main() {
  testWidgets('render icons', (tester) async {
    await tester.runAsync(() async {
      const dir = 'assets/icon';
      // Legacy launcher icon (Android 5–7.1): rounded tile.
      await _render('$dir/icon.png', 1024, const DawnDialPainter(style: DawnStyle.tile, glyphScale: 1.15));
      // Adaptive icon (Android 8+): sky background + glyph foreground + monochrome (Android 13+ themed icons).
      await _render('$dir/icon_background.png', 1024, const DawnDialPainter(style: DawnStyle.background));
      await _render('$dir/icon_foreground.png', 1024,
          const DawnDialPainter(style: DawnStyle.glyph, glyphScale: adaptiveScale));
      await _render('$dir/icon_monochrome.png', 1024,
          const DawnDialPainter(style: DawnStyle.monochrome, glyphScale: adaptiveScale));
      // Play Store listing: full-bleed 512 (the store rounds it).
      await _render('$dir/play_store_512.png', 512, const DawnDialPainter(style: DawnStyle.square, glyphScale: 1.15));
      // Previews (build/, not shipped): launcher size, and a round-mask launcher.
      await _render('build/icon_preview_48.png', 48, const DawnDialPainter(style: DawnStyle.tile, glyphScale: 1.15));
      await _renderRoundPreview('build/icon_preview_round.png', 512);
    });
  });
}
