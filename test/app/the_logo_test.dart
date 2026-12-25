import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proframe/app/brand/brand_logo.dart';
import 'package:proframe/app/screens/launch_screen.dart';
import 'package:proframe/app/theme/app_theme.dart';

/// The application's mark: a white frame with a cream door standing open in
/// it. The user's first one, gone back to after two others.
/// It is one mark wherever it is drawn, and it is drawn, never a picture.
void main() {
  const w = 152, h = 176;

  test('a white frame and a cream door standing open in it', () async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..drawColor(AppTheme.primary, BlendMode.src);
    const BrandLogoPainter().paint(canvas, const Size(w * 1.0, h * 1.0));
    final image = await recorder.endRecording().toImage(w, h);
    final data = (await image.toByteData())!;
    // At twice its own size, so a point of it is two pixels along.
    int at(double x, double y) {
      final i = ((y * 2).round() * w + (x * 2).round()) * 4;
      return data.getUint8(i) << 16 |
          data.getUint8(i + 1) << 8 |
          data.getUint8(i + 2);
    }

    for (final (x, y) in [(4.0, 44.0), (72.0, 44.0), (38.0, 4.0)]) {
      expect(at(x, y), 0xFFFFFF, reason: 'the frame at $x, $y');
    }
    expect(at(30, 44), 0xFFEFB3, reason: 'the door');
    expect(at(60, 44), 0x013E37, reason: 'the way through beside it');
    expect(at(44, 17), 0x013E37, reason: 'the door is turned away');
  });

  group('the page shown while the application loads', () {
    final page = File('web/index.html').readAsStringSync();
    final start = File('web/flutter_bootstrap.js').readAsStringSync();
    String n(double v) => v.toStringAsFixed(0);
    String hex(Color c) =>
        '#${c.toARGB32().toRadixString(16).substring(2).toUpperCase()}';

    test('draws the same mark, shape for shape and in its colours', () {
      const f = LogoShapes.frame;
      expect(page, contains('viewBox="0 0 76 88"'));
      expect(
        page,
        contains(
          'x="${n(f.left)}" y="${n(f.top)}" width="${n(f.width)}" '
          'height="${n(f.height)}" rx="${n(LogoShapes.frameRound)}" '
          'fill="none" stroke="${hex(BrandLogoPainter.frameColour)}" '
          'stroke-width="${n(LogoShapes.frameWidth)}"',
        ),
      );
      final door = [for (final p in LogoShapes.door) '${n(p.dx)} ${n(p.dy)}']
          .join(' L');
      expect(
        page,
        contains('d="M$door Z" fill="${hex(BrandLogoPainter.doorColour)}"'),
      );
    });

    test('is drawn, not a picture, and is still where that is asked for', () {
      expect(page, isNot(contains('<img')));
      expect(page, isNot(contains('url("')));
      expect(page, contains('prefers-reduced-motion: reduce'));
    });

    test('stands until the application is laid over it, then goes', () {
      expect(page, contains("addEventListener('flutter-first-frame'"));
      expect(page, contains('o.remove()'));
      expect(start, contains('canvasKitBaseUrl: "canvaskit/"'));
    });
  });

  testWidgets('the launch comes up on that page\'s green, at once', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: LaunchScreen(next: (_) => const Text('home'))),
    );
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
      AppTheme.primary,
    );
    LaunchEmblemPainter mark() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((paint) => paint.painter)
        .whereType<LaunchEmblemPainter>()
        .single;
    await tester.pump(LaunchScreen.duration * 0.3);
    expect(mark().frame, 1);
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
  });
}
