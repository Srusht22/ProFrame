import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proframe/app/brand/brand_logo.dart';
import 'package:proframe/app/brand/logo_motion.dart';
import 'package:proframe/app/screens/launch_screen.dart';
import 'package:proframe/app/theme/app_theme.dart';

/// The application's mark: a calliper measuring a door and a window held
/// between its jaws, with a drill bit for the rod at its end.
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
    'the beam': Offset(27, 120),
    'the jaw': Offset(143, 120),
    'the door frame': Offset(82, 120),
    'the door': Offset(55, 140),
    'the window': Offset(108.5, 90),
    'the drill bit': Offset(198, 42),
  };

  test('everything in it is there when it is whole', () async {
    final whole = await paint(const BrandLogoPainter());
    for (final MapEntry(:key, :value) in parts.entries) {
      expect(drawn(whole, value.dx, value.dy), isTrue, reason: key);
    }
    expect(drawn(whole, 40.8, 35), isFalse, reason: 'the measure is cut in');
    expect(drawn(whole, 99, 85), isFalse, reason: 'its panes are open');
    expect(drawn(whole, 77, 100), isFalse, reason: 'the door stands ajar');
  });

  test(
    'it comes together a part at a time, each staying once it is in',
    () async {
      final nothing = await paint(const BrandLogoPainter(build: 0, working: 0));
      for (final at in parts.values) {
        expect(drawn(nothing, at.dx, at.dy), isFalse);
      }
      // When each part is in for good: one still on its way may pass over
      // the place another will rest in.
      final since = <String, int>{};
      for (var step = 1; step <= 50; step++) {
        final now = await paint(BrandLogoPainter(build: step / 50, working: 0));
        for (final MapEntry(:key, :value) in parts.entries) {
          if (drawn(now, value.dx, value.dy)) {
            since.putIfAbsent(key, () => step);
          } else {
            since.remove(key);
          }
        }
      }
      expect(since.keys, hasLength(parts.length));
      final order = [...since.keys]
        ..sort((a, b) => since[a]!.compareTo(since[b]!));
      expect(
        order,
        parts.keys,
        reason: 'what measures, what it measures, the drill bit',
      );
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
      ('the door', Rect.fromLTRB(47, 72, 79, 172)),
      ('the window', Rect.fromLTRB(88, 66, 129, 172)),
      ('the jaw', Rect.fromLTRB(134, 70, 170, 170)),
      ('the drill bit', Rect.fromLTRB(168, 37, 200, 47)),
    ]) {
      expect(changed(shut, half, bay), greaterThan(100), reason: name);
    }
    // What holds them does not move.
    expect(
      changed(shut, half, const Rect.fromLTRB(0, 24, 129, 64)),
      0,
      reason: 'the beam',
    );
    expect(changed(shut, half, const Rect.fromLTRB(20, 70, 46, 178)), 0);
    // And the jaw and the door come back to where they were.
    final whole = await paint(const BrandLogoPainter());
    for (final bay in const [
      Rect.fromLTRB(130, 20, 166, 178),
      Rect.fromLTRB(47, 72, 79, 172),
      Rect.fromLTRB(88, 66, 129, 172),
    ]) {
      expect(changed(shut, whole, bay), 0);
    }
  });

  /// Rose gold is a pale, quiet red; an orange is strong in its colour.
  void notOrange(Color colour, [String? reason]) {
    final hue = HSLColor.fromColor(colour).hue;
    final channels = [colour.r, colour.g, colour.b]..sort();
    if (hue < 15 || hue > 48) return;
    expect(channels.last - channels.first, lessThan(0.4), reason: reason);
  }

  test('pearl and rose gold on the house green, and no orange', () async {
    final whole = await paint(const BrandLogoPainter());
    for (var i = 0; i < whole.lengthInBytes; i += 4) {
      notOrange(
        Color.fromARGB(
          255,
          whole.getUint8(i),
          whole.getUint8(i + 1),
          whole.getUint8(i + 2),
        ),
      );
    }
    // Two colours: what measures is pearl, what is measured is rose.
    Color of(String part) {
      final (x, y) = spot(parts[part]!.dx, parts[part]!.dy);
      return at(whole, x, y);
    }

    for (final part in ['the beam', 'the jaw']) {
      expect(of(part).r - of(part).b, lessThan(0.15), reason: part);
    }
    for (final part in ['the door', 'the door frame', 'the window']) {
      expect(of(part).r - of(part).b, greaterThan(0.15), reason: part);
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
          'beam', 'marks', 'jaw', 'frame', 'door', 'window', 'bit', //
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
        notOrange(
          Color(0xFF000000 | int.parse(match.group(1)!, radix: 16)),
          match.group(0),
        );
      }
      for (final colour in [
        ...BrandLogoPainter.pearl,
        ...BrandLogoPainter.rose,
      ]) {
        final hex = colour.toARGB32().toRadixString(16).substring(2);
        expect(page, contains('stop-color="#${hex.toUpperCase()}"'));
      }
    });

    test('leaves the door ajar just as the application takes it over', () {
      final degrees = LaunchMotion.doorResting * 180 / math.pi;
      expect(page, contains('--rest: rotateY(${degrees.round()}deg)'));
      expect(
        page,
        contains('calc(var(--size) * ${LaunchMotion.doorViewer / 200})'),
      );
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
