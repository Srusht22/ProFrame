import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:proframe/domain/geometry/vec2.dart';
import 'package:proframe/domain/sketch/stroke.dart';

import '../mixed_door_and_window_test.dart' as mixed;

// The ink is written small when a design is kept, and nothing of the drawing
// is lost by it: every point the hand made comes back, in order, with its
// time and its pressure, to a thousandth of a millimetre.

/// A line as a hand draws it: [n] points, each a little out.
List<StrokeSample> hand(int n, {bool pressed = false}) {
  final r = math.Random(4);
  return [
    for (var i = 0; i < n; i++)
      StrokeSample(
        Vec2(-1200 + i * 7.3 + r.nextDouble(), 2200 - i * 3.1 - r.nextDouble()),
        atMs: i * 8,
        pressure: pressed ? 0.2 + r.nextDouble() * 0.8 : 1,
      ),
  ];
}

Stroke again(Stroke s) => Stroke.fromJson(jsonDecode(jsonEncode(s.toJson())));

void main() {
  for (final pressed in [false, true]) {
    test('every point comes back${pressed ? ', with its pressure' : ''}', () {
      final drawn = Stroke(id: 's', samples: hand(400, pressed: pressed));
      final back = again(drawn);
      expect(back.samples, hasLength(400));
      for (var i = 0; i < 400; i++) {
        final a = drawn.samples[i], b = back.samples[i];
        expect((a.at - b.at).length, lessThan(0.001));
        expect(b.atMs, a.atMs);
        expect(b.pressure, closeTo(a.pressure, 0.003));
      }
    });
  }

  test('kept and read again and again it is the same to the letter', () {
    final once = jsonEncode(again(Stroke(id: 's', samples: hand(90))).toJson());
    var s = Stroke.fromJson(jsonDecode(once));
    for (var i = 0; i < 5; i++) {
      s = again(s);
      expect(jsonEncode(s.toJson()), once);
    }
  });

  test('a point on a whole or a tenth of a millimetre is exact', () {
    final s = Stroke(
      id: 's',
      samples: const [
        StrokeSample(Vec2(0, 0)),
        StrokeSample(Vec2(-6000, 2200.1), atMs: 3),
        StrokeSample(Vec2(722.5, -0.3), atMs: 9000000),
        StrokeSample(Vec2(722.5, -0.3), atMs: 9000000),
      ],
    );
    expect(
      [for (final p in again(s).samples) (p.at, p.atMs)],
      [for (final p in s.samples) (p.at, p.atMs)],
    );
  });

  test('it takes less than a sixth of the room it took written out', () {
    final samples = hand(400);
    final small = jsonEncode(Stroke(id: 's', samples: samples).toJson()).length;
    final before = jsonEncode([for (final p in samples) p.toJson()]).length;
    expect(small, lessThan(before / 6));
  });

  test('a design kept before, its points written out, reads as it did', () {
    final design = mixed.theScreen();
    for (final s in design.sketch.strokes) {
      final before = {
        'id': s.id,
        'tool': s.tool.name,
        'colour': s.colour,
        'widthMm': s.widthMm,
        'samples': [for (final p in s.samples) p.toJson()],
      };
      final read = Stroke.fromJson(jsonDecode(jsonEncode(before)));
      expect(
        [for (final p in read.samples) p.at],
        [for (final p in s.samples) p.at],
      );
    }
  });

  test('ink that ends part way through a point is not read as a drawing', () {
    expect(
      () => Stroke.fromJson({'id': 's', 'ink': base64.encode([4, 6])}),
      throwsFormatException,
    );
  });

  test('a stroke with no points, and one that is not a number, are kept', () {
    expect(again(const Stroke(id: 's', samples: [])).samples, isEmpty);
    expect(
      const Stroke(
        id: 's',
        samples: [StrokeSample(Vec2(double.nan, 0))],
      ).toJson(),
      contains('samples'),
    );
  });
}
