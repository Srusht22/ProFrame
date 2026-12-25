import 'dart:math' as math;
import 'dart:typed_data';

import '../../../domain/model/surface.dart';
import '../../../domain/solid/mesh.dart';

/// The solid, laid out the way the graphics chip reads it.
///
/// **Nothing here is geometry of its own.** Every corner is a corner of a
/// [Facet] `MeshBuilder` built from the design, carried across unchanged but
/// for one turn of hand — the design's y runs down the drawing and the
/// chip's runs up — and every colour and material is the facet's own. A face
/// is cut into triangles along its own corners, never between new ones.
class StudioMesh {
  /// One corner after another, [stride] figures each: where it is, which way
  /// the surface faces there, its colour, and what it is made of.
  final Float32List vertices;

  /// The triangles of everything solid, and of everything seen through.
  final Uint32List solid, glass;

  final Mesh _mesh;

  /// The box the model fills, in the chip's own y.
  final Float32List bounds;

  /// Whether any glass in it is frosted, which has to look at what is
  /// behind it rather than only tint it.
  final bool hasFrosted;

  StudioMesh._(
    this._mesh, {
    required this.vertices,
    required this.solid,
    required this.glass,
    required this.bounds,
    required this.hasFrosted,
  });

  /// Position 3, normal 3, colour 3, then roughness, metallic, reflectivity
  /// and spare, then transmission, scatter, the faces of glass a line of
  /// sight crosses, and spare.
  static const stride = 17;

  /// Two faces meeting at more than this turn the form, so the edge between
  /// them is drawn.
  static final double _turns = math.cos(20 * math.pi / 180);

  factory StudioMesh.of(Mesh mesh) {
    final put = _Corners();
    final solid = _Places(), glass = _Places();
    var frosted = false;

    for (final facet in mesh.facets) {
      final corners = facet.corners;
      if (corners.length < 3) continue;
      final surface = facet.surface;
      // The thin side of a sheet of glass is its body end on, in the green
      // of the iron in it: not seen through.
      final through = surface.isTransparent && !facet.isSide;
      final colour = surface.isTransparent && facet.isSide
          ? surface.edge.sideTint ?? facet.colour
          : facet.colour;
      final out = facet.facing == 0
          ? facet.normal
          : facet.normal * facet.facing.toDouble();
      final smooth = facet.normals.length == corners.length;
      if (through && surface.scatter > 0) frosted = true;
      final into = through ? glass : solid;
      final faces = facet.glassFaces.toDouble();
      void corner(Vec3 at, Vec3 n) =>
          put.add(at, n, colour, surface, through: through, faces: faces);

      if (smooth && corners.length <= 4) {
        _rounded(facet, put.length, corner, into);
        continue;
      }
      final first = put.length;
      for (final (i, c) in corners.indexed) {
        corner(c, smooth ? facet.normals[i].normalised : out);
      }
      for (final t in trianglesOf(corners, facet.normal)) {
        into.add(first + t);
      }
    }

    final l = mesh.isEmpty ? Vec3.zero : mesh.least;
    final g = mesh.isEmpty ? Vec3.zero : mesh.greatest;
    return StudioMesh._(
      mesh,
      vertices: put.done,
      solid: solid.done,
      glass: glass.done,
      bounds: Float32List.fromList([l.x, -g.y, l.z, g.x, -l.y, g.z]),
      hasFrosted: frosted,
    );
  }

  /// How many pieces a side of a facet of something round is drawn in.
  static const _roundIn = 3;

  /// One facet of something turned — a lever, a rose, a knuckle — drawn as
  /// round as it is. The solid says which way the surface faces at each
  /// corner; between the corners it is drawn curving from one to the next,
  /// so the edge of a handle is a curve and not a dozen flats. Every corner
  /// is where the solid has it.
  static void _rounded(
    Facet facet,
    int first,
    void Function(Vec3 at, Vec3 n) corner,
    _Places into,
  ) {
    final c = facet.corners;
    final n = [for (final v in facet.normals) v.normalised];
    const k = _roundIn;
    final quad = c.length == 4;
    void point(double u, double v) {
      final w = quad
          ? [(1 - u) * (1 - v), u * (1 - v), u * v, (1 - u) * v]
          : [1 - u - v, u, v];
      var p = Vec3.zero, m = Vec3.zero;
      for (var i = 0; i < c.length; i++) {
        p = p + c[i] * w[i];
        m = m + n[i] * w[i];
      }
      var bulge = Vec3.zero;
      for (var i = 0; i < c.length; i++) {
        bulge = bulge + n[i] * ((p - c[i]).dot(n[i]) * w[i]);
      }
      // Half of the way to the planes the corners face along is, for an
      // arc, on the arc.
      corner(p - bulge * 0.5, m.normalised);
    }

    if (quad) {
      for (var j = 0; j <= k; j++) {
        for (var i = 0; i <= k; i++) {
          point(i / k, j / k);
        }
      }
      for (var j = 0; j < k; j++) {
        for (var i = 0; i < k; i++) {
          final a = first + j * (k + 1) + i, b = a + k + 1;
          into
            ..add(a)
            ..add(a + 1)
            ..add(b + 1)
            ..add(a)
            ..add(b + 1)
            ..add(b);
        }
      }
      return;
    }
    // A triangle, row by row, each a point shorter than the last.
    var row = first;
    for (var j = 0; j <= k; j++) {
      for (var i = 0; i <= k - j; i++) {
        point(i / k, j / k);
      }
      if (j == k) break;
      final next = row + k - j + 1;
      for (var i = 0; i < k - j; i++) {
        into
          ..add(row + i)
          ..add(row + i + 1)
          ..add(next + i);
        if (i < k - j - 1) {
          into
            ..add(row + i + 1)
            ..add(next + i + 1)
            ..add(next + i);
        }
      }
      row = next;
    }
  }

  /// The edges where the form turns, two points each: x, y, z. Worked out
  /// only where they are drawn.
  late final Float32List edges = _edgesOf(_mesh);

  static Float32List _edgesOf(Mesh mesh) {
    final joins = <((int, int, int), (int, int, int)), _Edge>{};
    for (final facet in mesh.facets) {
      final corners = facet.corners;
      final smooth = facet.normals.length == corners.length;
      final out = facet.facing == 0
          ? facet.normal
          : facet.normal * facet.facing.toDouble();
      for (var i = 0; i < corners.length; i++) {
        final a = corners[i], b = corners[(i + 1) % corners.length];
        final j = smooth ? facet.normals[i].normalised : out;
        final ka = _key(a), kb = _key(b);
        if (ka == kb) continue;
        final met = joins[(ka, kb)] ?? joins[(kb, ka)];
        if (met == null) {
          joins[(ka, kb)] = _Edge(a, b, j);
        } else if (met.normal.dot(j) > _turns) {
          met.flat = true;
        }
      }
    }
    return Float32List.fromList([
      for (final e in joins.values)
        if (!e.flat) ...[e.a.x, -e.a.y, e.a.z, e.b.x, -e.b.y, e.b.z],
    ]);
  }

  static (int, int, int) _key(Vec3 p) =>
      ((p.x * 10).round(), (p.y * 10).round(), (p.z * 10).round());

  /// [corners] cut into triangles between themselves, as places in the list
  /// — by clipping ears, since a face under a stair or round a step need not
  /// be convex.
  static List<int> trianglesOf(List<Vec3> corners, Vec3 normal) {
    final n = corners.length;
    if (n < 3) return const [];
    if (n == 3) return const [0, 1, 2];
    // Laid flat on the plane it is most nearly in.
    final ax = normal.x.abs(), ay = normal.y.abs(), az = normal.z.abs();
    (double, double) flat(Vec3 p) => az >= ax && az >= ay
        ? (p.x, p.y)
        : ay >= ax
        ? (p.x, p.z)
        : (p.y, p.z);
    final at = [for (final c in corners) flat(c)];
    double cross((double, double) o, (double, double) a, (double, double) b) =>
        (a.$1 - o.$1) * (b.$2 - o.$2) - (a.$2 - o.$2) * (b.$1 - o.$1);
    var area = 0.0;
    for (var i = 0; i < n; i++) {
      final a = at[i], b = at[(i + 1) % n];
      area += a.$1 * b.$2 - b.$1 * a.$2;
    }
    final turn = area < 0 ? -1.0 : 1.0;
    final left = [for (var i = 0; i < n; i++) i];
    final out = <int>[];
    while (left.length > 3) {
      var cut = -1;
      for (var i = 0; i < left.length && cut < 0; i++) {
        final p = left[(i - 1 + left.length) % left.length];
        final q = left[i], r = left[(i + 1) % left.length];
        if (cross(at[p], at[q], at[r]) * turn <= 1e-9) continue;
        final clear = left.every((k) {
          if (k == p || k == q || k == r) return true;
          final a = cross(at[p], at[q], at[k]) * turn;
          final b = cross(at[q], at[r], at[k]) * turn;
          final c = cross(at[r], at[p], at[k]) * turn;
          return a < 0 || b < 0 || c < 0;
        });
        if (clear) cut = i;
      }
      // Corners in one line, or doubled: nothing there to cut off.
      if (cut < 0) cut = 1;
      out.addAll([
        left[(cut - 1 + left.length) % left.length],
        left[cut],
        left[(cut + 1) % left.length],
      ]);
      left.removeAt(cut);
    }
    out.addAll(left);
    return out;
  }
}

class _Edge {
  final Vec3 a, b;
  final Vec3 normal;
  bool flat = false;
  _Edge(this.a, this.b, this.normal);
}

/// Corners, gathered in the chip's own figures as they come.
class _Corners {
  Float32List _all = Float32List(StudioMesh.stride * 4096);
  int length = 0;

  void add(
    Vec3 at,
    Vec3 n,
    int colour,
    Surface surface, {
    required bool through,
    required double faces,
  }) {
    var i = length * StudioMesh.stride;
    if (i + StudioMesh.stride > _all.length) {
      _all = Float32List(_all.length * 2)..setAll(0, _all);
    }
    _all[i++] = at.x;
    _all[i++] = -at.y;
    _all[i++] = at.z;
    _all[i++] = n.x;
    _all[i++] = -n.y;
    _all[i++] = n.z;
    _all[i++] = ((colour >> 16) & 0xFF) / 255;
    _all[i++] = ((colour >> 8) & 0xFF) / 255;
    _all[i++] = (colour & 0xFF) / 255;
    _all[i++] = surface.roughness;
    _all[i++] = surface.metallic;
    _all[i++] = surface.reflectivity;
    _all[i++] = 1;
    _all[i++] = through ? surface.transmission : 0;
    _all[i++] = through ? surface.scatter : 0;
    _all[i++] = faces;
    _all[i++] = 0;
    length++;
  }

  Float32List get done =>
      Float32List.sublistView(_all, 0, length * StudioMesh.stride);
}

class _Places {
  Uint32List _all = Uint32List(8192);
  int _length = 0;

  void add(int place) {
    if (_length == _all.length) {
      _all = Uint32List(_all.length * 2)..setAll(0, _all);
    }
    _all[_length++] = place;
  }

  Uint32List get done => Uint32List.sublistView(_all, 0, _length);
}
