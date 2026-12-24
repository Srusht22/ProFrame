import '../geometry/vec2.dart';

/// The one perspective that puts four corners on four others: how a design
/// drawn square-on is seen standing in a place photographed at an angle.
///
/// A point `(x, y)` goes to `(ax + by + c, dx + ey + f) / (gx + hy + 1)`,
/// and the eight figures are the ones that carry each corner exactly.
class Homography {
  final double a, b, c, d, e, f, g, h;

  const Homography._(
    this.a,
    this.b,
    this.c,
    this.d,
    this.e,
    this.f,
    this.g,
    this.h,
  );

  /// The one taking each of [from] to the same one of [to], or null where
  /// the corners do not make a shape.
  static Homography? between(List<Vec2> from, List<Vec2> to) {
    assert(from.length == 4 && to.length == 4);
    // Eight equations in eight unknowns, two for each corner.
    final m = [
      for (var i = 0; i < 4; i++) ...[
        [
          from[i].x, from[i].y, 1.0, 0.0, 0.0, 0.0, //
          -from[i].x * to[i].x, -from[i].y * to[i].x, to[i].x,
        ],
        [
          0.0, 0.0, 0.0, from[i].x, from[i].y, 1.0, //
          -from[i].x * to[i].y, -from[i].y * to[i].y, to[i].y,
        ],
      ],
    ];
    for (var col = 0; col < 8; col++) {
      var best = col;
      for (var row = col + 1; row < 8; row++) {
        if (m[row][col].abs() > m[best][col].abs()) best = row;
      }
      if (m[best][col].abs() < 1e-9) return null;
      final swap = m[col];
      m[col] = m[best];
      m[best] = swap;
      for (var row = 0; row < 8; row++) {
        if (row == col) continue;
        final by = m[row][col] / m[col][col];
        for (var k = col; k < 9; k++) {
          m[row][k] -= by * m[col][k];
        }
      }
    }
    final s = [for (var i = 0; i < 8; i++) m[i][8] / m[i][i]];
    if (s.any((v) => !v.isFinite)) return null;
    return Homography._(s[0], s[1], s[2], s[3], s[4], s[5], s[6], s[7]);
  }

  Vec2 apply(Vec2 p) {
    final w = g * p.x + h * p.y + 1;
    return Vec2((a * p.x + b * p.y + c) / w, (d * p.x + e * p.y + f) / w);
  }

  /// As a four by four, column by column, as a canvas takes it.
  List<double> get columns => [
    a, d, 0, g, //
    b, e, 0, h,
    0, 0, 1, 0,
    c, f, 0, 1,
  ];
}
