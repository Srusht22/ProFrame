import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proframe/app/brand/brand_logo.dart';
import 'package:proframe/app/screens/launch_screen.dart';
import 'package:proframe/app/theme/app_theme.dart';

/// The application's mark: a drill press standing over a frame with a door,
/// a window and a sliding panel in it, and a hand drill at work on its side.
/// It is one mark wherever it is drawn, it is drawn and never a picture, and
/// it comes together a part at a time while the page loads.
void main() {
  const px = 400;

  Future<ByteData> paint(BrandLogoPainter painter) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..drawColor(AppTheme.primary, BlendMode.src);
    painter.paint(canvas, const Size.square(px * 1.0));
    final image = await recorder.endRecording().toImage(px, px);
    return (await image.toByteData())!;
  }

  Color at(ByteData data, int x, int y) {
    final i = (y * px + x) * 4;
    return Color.fromARGB(
      255,
      data.getUint8(i),
      data.getUint8(i + 1),
      data.getUint8(i + 2),
    );
  }

  /// Where a point of the 200 × 200 drawing is on the picture.
  (int, int) spot(double x, double y) {
    const b = BrandLogoPainter.bounds;
    return (
      ((x - b.left) / b.width * px).round(),
      ((y - b.top) / b.height * px).round(),
    );
  }

  bool drawn(ByteData data, double x, double y) {
    final (px, py) = spot(x, y);
    return at(data, px, py) != const Color(0xFF013E37);
  }

  /// A point on each part, clear of every other.
  const parts = {
    'the base': Offset(140, 180),
    'the column': Offset(27, 120),
    'the head': Offset(68, 40),
    'the frame': Offset(127.5, 140),
    'the door': Offset(58, 125),
    'the window': Offset(96, 97),
    'the sliding panel': Offset(116, 140),
    'the hand drill': Offset(165, 104),
  };

  test('everything in it is there when it is whole', () async {
    final whole = await paint(const BrandLogoPainter());
    for (final MapEntry(:key, :value) in parts.entries) {
      expect(drawn(whole, value.dx, value.dy), isTrue, reason: key);
    }
    expect(drawn(whole, 90, 63), isTrue, reason: "the press's chuck");
    expect(drawn(whole, 104, 33), isTrue, reason: "the press's wheel");
  });

  test(
    'it comes together a part at a time, each staying once it is in',
    () async {
      final nothing = await paint(const BrandLogoPainter(build: 0, working: 0));
      for (final at in parts.values) {
        expect(drawn(nothing, at.dx, at.dy), isFalse);
      }
      final order = <String>[];
      for (var step = 1; step <= 50; step++) {
        final now = await paint(BrandLogoPainter(build: step / 50, working: 0));
        for (final MapEntry(:key, :value) in parts.entries) {
          final there = drawn(now, value.dx, value.dy);
          if (order.contains(key)) {
            // A part on its way in may pass over a place before it rests
            // there, so what is held is that it is never gone at the end.
            if (step == 50) expect(there, isTrue, reason: key);
          } else if (there) {
            order.add(key);
          }
        }
      }
      expect(order, parts.keys, reason: 'the press, the frame, what it holds');
    },
  );

  test('each piece shows how it works, and it ends still', () async {
    final shut = await paint(const BrandLogoPainter(working: 0));
    final half = await paint(const BrandLogoPainter(working: 0.35));
    int changed(ByteData a, ByteData b, Rect where) {
      var count = 0;
      final (l, t) = spot(where.left, where.top);
      final (r, bottom) = spot(where.right, where.bottom);
      for (var y = t; y < bottom; y++) {
        for (var x = l; x < r; x++) {
          if (at(a, x, y) != at(b, x, y)) count++;
        }
      }
      return count;
    }

    for (final (name, bay) in const [
      ('the door', Rect.fromLTRB(55, 89, 80, 166)),
      ('the window', Rect.fromLTRB(88, 89, 123, 123)),
      ('the sliding panel', Rect.fromLTRB(88, 131, 123, 166)),
    ]) {
      expect(changed(shut, half, bay), greaterThan(100), reason: name);
    }
    // What holds them does not move.
    expect(
      changed(shut, half, const Rect.fromLTRB(12, 175, 192, 184)),
      0,
      reason: 'the base',
    );
    expect(changed(shut, half, const Rect.fromLTRB(25, 60, 36, 170)), 0);
  });

  test('gold and cream on the house green, and no orange', () async {
    final whole = await paint(const BrandLogoPainter());
    for (var i = 0; i < whole.lengthInBytes; i += 4) {
      final hsl = HSLColor.fromColor(
        Color.fromARGB(
          255,
          whole.getUint8(i),
          whole.getUint8(i + 1),
          whole.getUint8(i + 2),
        ),
      );
      if (hsl.saturation < 0.25 || hsl.lightness < 0.2) continue;
      expect(hsl.hue, inInclusiveRange(36, 185));
    }
  });

  test('small, it is the same mark with its fine lines left off', () async {
    final whole = await paint(const BrandLogoPainter());
    final small = await paint(const BrandLogoPainter(detail: false));
    for (final at in parts.values) {
      expect(drawn(whole, at.dx, at.dy), drawn(small, at.dx, at.dy));
    }
  });

  group('the page shown while the application loads', () {
    final page = File('web/index.html').readAsStringSync();
    final start = File('web/flutter_bootstrap.js').readAsStringSync();

    test('draws the same mark, shape for shape', () {
      for (final shape in LogoShapes.all) {
        expect(page, contains('d="$shape"'));
      }
    });

    test('puts it together a part at a time, in the same order', () {
      double begins(String part) => double.parse(
        RegExp('#opening \\.$part \\{ --at: ([\\d.]+)s')
            .firstMatch(page)!
            .group(1)!,
      );
      final order = [
        for (final part in const [
          'base', 'column', 'head', 'sill', 'left', 'rail', //
          'mullion', 'door', 'window', 'sliding', 'drill',
        ])
          begins(part),
      ];
      expect(order, [...order]..sort());
      expect(order.toSet(), hasLength(order.length));
    });

    test('is drawn, not a picture, and in no colour but the house ones', () {
      expect(page, isNot(contains('<img')));
      expect(page, isNot(contains('url("')));
      for (final match in RegExp('#([0-9A-Fa-f]{6})').allMatches(page)) {
        final colour = HSLColor.fromColor(
          Color(0xFF000000 | int.parse(match.group(1)!, radix: 16)),
        );
        if (colour.saturation < 0.25) continue;
        expect(colour.hue, inInclusiveRange(36, 185), reason: match.group(0));
      }
    });

    test('is still for whoever asked for less motion', () {
      expect(page, contains('prefers-reduced-motion: reduce'));
    });

    test('the application starts once the mark is whole, and never stops '
        'waiting for good', () {
      expect(page, contains('window.markIsWhole = new Promise'));
      expect(page, contains('setTimeout(go,'));
      expect(start, contains('await window.markIsWhole'));
      // The page lets go when the application says it is on the screen.
      expect(page, contains('window.takeMarkAway = function'));
      expect(
        File('lib/app/brand/page_mark_web.dart').readAsStringSync(),
        contains("@JS('takeMarkAway')"),
      );
      // The renderer is the bundled one, both where it is fetched and where
      // it is started.
      expect(start, contains('config: settings'));
      expect(start, contains('initializeEngine(settings)'));
      expect(start, contains('canvasKitBaseUrl: "canvaskit/"'));
    });
  });

  group('the launch, after that page', () {
    BrandLogoPainter mark(WidgetTester tester) => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((paint) => paint.painter)
        .whereType<BrandLogoPainter>()
        .single;

    testWidgets('does not build the mark a second time', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: LaunchScreen(markBuilt: true, next: (_) => const Text('home')),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(mark(tester).build, 1);
      await tester.pump(LaunchScreen.duration * 0.2);
      expect(mark(tester).working, inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(find.text('home'), findsOneWidget);
    });

    testWidgets('waits, whole, until it has really taken the page over', (
      tester,
    ) async {
      final taken = Completer<void>();
      await tester.pumpWidget(
        MaterialApp(
          home: LaunchScreen(
            markBuilt: true,
            takeOver: () => taken.future,
            next: (_) => const Text('home'),
          ),
        ),
      );
      await tester.pump(LaunchScreen.duration * 2);
      expect(mark(tester).build, 1);
      expect(mark(tester).working, 0, reason: 'nothing plays unseen');
      expect(find.text('home'), findsNothing);
      taken.complete();
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.text('home'), findsOneWidget);
    });

    testWidgets('builds it where nothing has yet', (tester) async {
      await tester.pumpWidget(
        MaterialApp(home: LaunchScreen(next: (_) => const Text('home'))),
      );
      await tester.pump(LaunchScreen.duration * 0.2);
      expect(mark(tester).build, inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(find.text('home'), findsOneWidget);
    });
  });
}
