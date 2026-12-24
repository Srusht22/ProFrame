import 'dart:math' as math;

import '../geometry/polygon.dart';
import '../geometry/vec2.dart';
import '../model/design.dart';
import 'site_photo.dart';

/// What the user marked on a photograph, as something they could have drawn
/// on the sheet themselves.
///
/// **Nothing is read out of the picture.** The four sides they marked are
/// four lines, the way they said it opens is the mark they would draw for
/// it, and the sizes are the ones they typed. A size they did not give stays
/// a proportion on the sheet, asked for as any other is — and a design that
/// already has its drawing is never drawn over.
abstract final class SiteToDesign {
  /// How long the longer side is drawn where neither size was given: a
  /// drawing's own scale, which says nothing about the real one.
  static const _drawn = 2000.0;

  /// Whether [design] has nothing on its sheet, so the place can be drawn on
  /// it. A design with anything drawn is the user's drawing, and stays it.
  static bool canDraw(Design design) =>
      design.frame == null && design.sketch.strokes.isEmpty;

  /// The strokes for [place], [widthMm] by [heightMm] where they are given:
  /// its outline as one line going round, and then the mark of how it opens.
  static List<List<Vec2>> strokes(
    SitePlace place, {
    double? widthMm,
    double? heightMm,
  }) {
    final across = place.seen(level: true), down = place.seen(level: false);
    // A size not given keeps the proportion the place has in the picture.
    final w =
        widthMm ??
        (heightMm != null
            ? heightMm * across / down
            : _drawn * across / math.max(across, down));
    final h = heightMm ?? w * down / across;
    return [
      [Vec2.zero, Vec2(w, 0), Vec2(w, h), Vec2(0, h), Vec2.zero],
      if (place.opens case final way?) _mark(way, Vec2(w / 2, h / 2), w, h),
    ];
  }

  /// The mark for [way] at [at], as large as [region] takes without coming
  /// near its edges.
  static List<Vec2> mark(SiteOpening way, Vec2 at, Polygon region) {
    final least = math.max(140.0, math.min(region.width, region.height));
    return _mark(way, at, least, least);
  }

  static List<Vec2> _mark(SiteOpening way, Vec2 at, double w, double h) {
    final r = math.min(w, h) * 0.16;
    Vec2 by(double x, double y) => at + Vec2(x * r, y * r);
    return switch (way) {
      SiteOpening.left => [by(0.6, -1), by(-0.6, 0), by(0.6, 1)],
      SiteOpening.right => [by(-0.6, -1), by(0.6, 0), by(-0.6, 1)],
      SiteOpening.up => [by(-1, 0.6), by(0, -0.6), by(1, 0.6)],
      SiteOpening.down => [by(-1, -0.6), by(0, 0.6), by(1, -0.6)],
    };
  }
}
