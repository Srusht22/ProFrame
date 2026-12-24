// Draws the application's icons from its own mark, and nothing else: the
// browser tab, the home screen, and the Android and iOS launchers.
//
//     flutter test tool/render_logo_icons_test.dart
//
// It is a test only because that is how Flutter paints without a device.
// Run it after changing `BrandLogoPainter`; it writes over the icons.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proframe/app/brand/brand_logo.dart';

/// An icon [px] across. [bleed] fills the whole square, for a system that
/// cuts its own shape out of it; otherwise it is a rounded tile. [mark] is
/// how much of it the mark fills.
Future<void> _icon(
  String path,
  int px, {
  required double mark,
  bool bleed = false,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(px / 100);
  const all = Rect.fromLTWH(0, 0, 100, 100);
  final tile = bleed
      ? RRect.fromRectAndRadius(all, Radius.zero)
      : RRect.fromRectAndRadius(all, const Radius.circular(22));
  canvas.drawRRect(
    tile,
    Paint()
      ..shader = const RadialGradient(
        colors: [Color(0xFF14594F), Color(0xFF013E37), Color(0xFF012B26)],
        stops: [0, 0.65, 1],
        radius: 0.75,
      ).createShader(all),
  );
  if (px >= 72 && !bleed) {
    canvas.drawRRect(
      tile.deflate(3),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = const Color(0xFFE9CF8B).withValues(alpha: 0.75),
    );
  }
  final side = 100 * mark;
  canvas.translate((100 - side) / 2, (100 - side) / 2);
  BrandLogoPainter(detail: px * mark >= 72).paint(canvas, Size.square(side));
  final image = await recorder.endRecording().toImage(px, px);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  File(path).writeAsBytesSync(bytes!.buffer.asUint8List());
}

void main() => testWidgets('the icons', (tester) async {
  await tester.runAsync(() async {
    await _icon('web/favicon.png', 48, mark: 0.84);
    for (final px in [192, 512]) {
      await _icon('web/icons/Icon-$px.png', px, mark: 0.74);
      await _icon(
        'web/icons/Icon-maskable-$px.png',
        px,
        mark: 0.58,
        bleed: true,
      );
    }
    const android = 'android/app/src/main/res/mipmap-';
    for (final (name, px) in const [
      ('mdpi', 48),
      ('hdpi', 72),
      ('xhdpi', 96),
      ('xxhdpi', 144),
      ('xxxhdpi', 192),
    ]) {
      await _icon('$android$name/ic_launcher.png', px, mark: 0.76);
    }
    const ios = 'ios/Runner/Assets.xcassets/AppIcon.appiconset/';
    for (final file in Directory(ios).listSync().whereType<File>()) {
      final size = RegExp(r'Icon-App-([\d.]+)x[\d.]+@(\d)x\.png$')
          .firstMatch(file.path);
      if (size == null) continue;
      final px = double.parse(size.group(1)!) * int.parse(size.group(2)!);
      await _icon(file.path, px.round(), mark: 0.74, bleed: true);
    }
  });
});
