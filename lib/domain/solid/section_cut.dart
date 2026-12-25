import '../geometry/vec2.dart';
import '../model/surface.dart';
import 'mesh.dart';

/// One piece of the design as a saw would leave it: the shape of the cut
/// through it, and what it is made of.
class CutPiece {
  final String elementId;
  final FacetRole role;
  final Surface surface;

  /// The part's own colour, as the user set it.
  final int colour;

  /// The outline of the cut: across and, for a level cut, back from the
  /// drawn face; for an upright one, back from the drawn face and down.
  final List<Vec2> outline;

  const CutPiece({
    required this.elementId,
    required this.role,
    required this.surface,
    required this.colour,
    required this.outline,
  });
}

/// The solid cut through, for the sections an architect draws beside an
/// elevation.
///
/// **Cut from the solid, and nothing else**: every line of a section is
/// where the plane meets a face `MeshBuilder` built from the design, so the
/// section, the elevation and the model are one design. What is hung on the
/// design — its ironmongery — is left out, as a section leaves it out.
abstract final class SectionCut {
  /// Cut level at [y], looked down on: x across, z towards whoever stands
  /// in front.
  static List<CutPiece> level(Mesh mesh, double y) => _cut(
    mesh,
    (p) => p.y - y,
    (p) => Vec2(p.x, p.z),
  );

  /// Cut upright at [x], looked at from its side: z across, y down.
  static List<CutPiece> upright(Mesh mesh, double x) => _cut(
    mesh,
    (p) => p.x - x,
    (p) => Vec2(p.z, p.y),
  );

  static List<CutPiece> _cut(
    Mesh mesh,
    double Function(Vec3) side,
    Vec2 Function(Vec3) flat,
  ) {
    final runs = <(String, FacetRole, String, int, String?), _Runs>{};
    for (final facet in mesh.facets) {
      if (facet.role == FacetRole.hardware) continue;
      final c = facet.corners;
      final met = <Vec2>[];
      for (var i = 0; i < c.length; i++) {
        final a = c[i], b = c[(i + 1) % c.length];
        final sa = side(a), sb = side(b);
        if ((sa >= 0) == (sb >= 0)) continue;
        final t = sa / (sa - sb);
        met.add(flat(a + (b - a) * t));
      }
      if (met.length < 2) continue;
      final key = (
        facet.elementId,
        facet.role,
        facet.surface.id,
        facet.colour,
        facet.part,
      );
      final into = runs[key] ??= _Runs(facet);
      // Two crossings a pair, in the order they lie along the cut.
      if (met.length > 2) {
        final way = met.last - met.first;
        met.sort((a, b) => a.dot(way).compareTo(b.dot(way)));
      }
      for (var i = 0; i + 1 < met.length; i += 2) {
        into.runs.add((met[i], met[i + 1]));
      }
    }
    return [
      for (final r in runs.values)
        for (final loop in _loops(r.runs))
          CutPiece(
            elementId: r.facet.elementId,
            role: r.facet.role,
            surface: r.facet.surface,
            colour: r.facet.colour,
            outline: loop,
          ),
    ];
  }

  /// Runs meeting end to end, joined into the outlines they make.
  static List<List<Vec2>> _loops(List<(Vec2, Vec2)> runs) {
    bool meet(Vec2 a, Vec2 b) => a.distanceTo(b) < 0.05;
    final left = [
      for (final r in runs)
        if (!meet(r.$1, r.$2)) r,
    ];
    final out = <List<Vec2>>[];
    while (left.isNotEmpty) {
      final first = left.removeLast();
      final loop = [first.$1, first.$2];
      var more = true;
      while (more && !meet(loop.first, loop.last)) {
        more = false;
        for (var i = 0; i < left.length; i++) {
          final (a, b) = left[i];
          if (meet(a, loop.last)) {
            loop.add(b);
          } else if (meet(b, loop.last)) {
            loop.add(a);
          } else {
            continue;
          }
          left.removeAt(i);
          more = true;
          break;
        }
      }
      if (loop.length > 3) out.add(loop..removeLast());
    }
    return out;
  }
}

class _Runs {
  final Facet facet;
  final List<(Vec2, Vec2)> runs = [];
  _Runs(this.facet);
}
