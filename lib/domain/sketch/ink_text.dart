import 'dart:convert';

import '../geometry/vec2.dart';
import 'stroke.dart';

/// The user's ink, written small.
///
/// A line drawn by hand is a hundred points and more, and written out in
/// words — `{"at":{"x":104.16666666666666,"y":0.0},"atMs":8}` — the ink was
/// nine tenths of every design kept. Here each point is written as its step
/// from the one before: how far across, how far down and how long after,
/// as whole numbers, packed into one run of text. The same points in the
/// same order, about a tenth of the room.
///
/// **Nothing of the drawing is dropped or smoothed.** Every point is kept,
/// to a thousandth of a millimetre — far finer than any hand, any screen and
/// any saw — with its time and its pressure.
abstract final class InkText {
  /// How many steps there are to a millimetre.
  static const _perMm = 1000;

  static String write(List<StrokeSample> samples) {
    final bytes = <int>[];
    void put(int value) {
      // Folded, so a small step back is as short as a small step on. Worked
      // out by arithmetic: on the web a shift keeps only thirty-two bits.
      var rest = value < 0 ? -value * 2 - 1 : value * 2;
      while (rest >= 128) {
        bytes.add(rest % 128 + 128);
        rest = rest ~/ 128;
      }
      bytes.add(rest);
    }

    var x = 0, y = 0, at = 0;
    for (final s in samples) {
      final nowX = (s.at.x * _perMm).round();
      final nowY = (s.at.y * _perMm).round();
      put(nowX - x);
      put(nowY - y);
      put(s.atMs - at);
      (x, y, at) = (nowX, nowY, s.atMs);
    }
    return base64.encode(bytes);
  }

  /// The pressures, a letter and a third each — or null where every one is
  /// full, which is every device that does not feel pressure.
  static String? writePressures(List<StrokeSample> samples) =>
      samples.every((s) => s.pressure == 1)
      ? null
      : base64.encode([
          for (final s in samples)
            (s.pressure.clamp(0.0, 1.0) * 255).round(),
        ]);

  static List<StrokeSample> read(String text, [String? pressures]) {
    final bytes = base64.decode(text);
    final pressed = pressures == null ? null : base64.decode(pressures);
    var i = 0;
    int next() {
      var value = 0, place = 1;
      while (true) {
        if (i >= bytes.length) {
          throw const FormatException('The ink ends part way through a point');
        }
        final b = bytes[i++];
        value += (b % 128) * place;
        if (b < 128) break;
        place *= 128;
      }
      return value.isEven ? value ~/ 2 : -(value ~/ 2) - 1;
    }

    var x = 0, y = 0, at = 0;
    final samples = <StrokeSample>[];
    while (i < bytes.length) {
      x += next();
      y += next();
      at += next();
      samples.add(
        StrokeSample(
          Vec2(x / _perMm, y / _perMm),
          atMs: at,
          pressure: pressed != null && samples.length < pressed.length
              ? pressed[samples.length] / 255
              : 1,
        ),
      );
    }
    return samples;
  }

  /// Whether [samples] can be written this way: a point that is not a number
  /// has no step to it.
  static bool fits(List<StrokeSample> samples) =>
      samples.every((s) => s.at.x.isFinite && s.at.y.isFinite);
}
