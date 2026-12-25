import 'dart:math' as math;

import '../geometry/vec2.dart';
import '../model/surface.dart';

/// A point in space, in millimetres. X across, Y down the elevation, Z out
/// towards the viewer.
class Vec3 {
  final double x;
  final double y;
  final double z;

  const Vec3(this.x, this.y, this.z);

  static const Vec3 zero = Vec3(0, 0, 0);

  Vec3 operator +(Vec3 o) => Vec3(x + o.x, y + o.y, z + o.z);
  Vec3 operator -(Vec3 o) => Vec3(x - o.x, y - o.y, z - o.z);
  Vec3 operator *(double f) => Vec3(x * f, y * f, z * f);

  double dot(Vec3 o) => x * o.x + y * o.y + z * o.z;

  Vec3 cross(Vec3 o) =>
      Vec3(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x);

  double get length => math.sqrt(x * x + y * y + z * z);

  Vec3 get normalised {
    final l = length;
    return l == 0 ? zero : Vec3(x / l, y / l, z / l);
  }

  Vec2 get flat => Vec2(x, y);

  @override
  String toString() =>
      'Vec3(${x.toStringAsFixed(1)}, ${y.toStringAsFixed(1)}, '
      '${z.toStringAsFixed(1)})';
}

/// One flat face of the model.
///
/// A face knows which element of the design it came from, so tapping it in
/// the 3D view selects the same part the user would tap in the drawing, and
/// so a colour change on one shows on the other.
class Facet {
  final List<Vec3> corners;

  /// The element this face belongs to.
  final String elementId;

  /// 0xAARRGGBB, as the user set it — never darkened or lightened here.
  /// How it looks under the light is the renderer's business, worked out
  /// from [surface]; a colour with shading baked into it is no longer the
  /// user's colour.
  final int colour;

  /// What the face is made of, physically: how it behaves in light. Read
  /// only by the renderer, never by anything that places a corner.
  final Surface surface;

  /// Whether this is the thin side of a sheet or a slab — a pane's edge, a
  /// panel's edge — rather than one of its faces. Float glass seen edge on
  /// is green; seen face on it is clear.
  final bool isSide;

  /// How far what stands round this face stands proud of it, edge by edge —
  /// the edge from corner `i` to the next — in millimetres: the step down
  /// from the sash or the frame to a panel set in it. Empty for a face with
  /// nothing round it. It is what the renderer shades the recess by — the
  /// darker band where the step hides part of the sky, and the shadow the
  /// step throws — so a panel reads as a solid thing set in its frame and
  /// not a colour laid in it. It moves nothing.
  final List<double> recesses;

  /// 0 opaque to 1 clear.
  final double transparency;

  /// 0 matt to 1 mirror.
  final double gloss;

  /// What the face is, for the renderer to treat glass differently from a
  /// frame without having to look the material up again.
  final FacetRole role;

  /// Which part of its element this face is, where an element is built in
  /// more than one place — a door's lever, which is on both faces of the
  /// leaf. Null for an element built as one piece. The painter orders each
  /// part by itself, because a lever in front of the leaf and its twin
  /// behind it are, taken together, neither in front of nor behind anything.
  final String? part;

  /// Which way the surface itself faces at each corner, in the order of
  /// [corners] — for a face that is one facet of something round, a lever or
  /// a knuckle, whose surface curves on across it. Empty for a face that is
  /// flat, which is every face that is not ironmongery. The renderer lights
  /// the face by these, blending between them, so a round bar reads as round
  /// and polished metal carries its highlight along it rather than lighting
  /// in steps, facet by facet. It moves nothing.
  final List<Vec3> normals;

  /// The face of the leaf this face's piece is fixed to — a point on it, and
  /// the way out of it towards the piece — or null for anything not fixed to
  /// a face. What the renderer casts the piece's shadow onto, so a handle
  /// reads as mounted on its door rather than floating in front of it. It
  /// moves nothing.
  final Vec3? mountAt;
  final Vec3? mountNormal;

  /// For a face of glass, how many faces of glass a line of sight through
  /// the whole unit crosses — two for a single sheet, four for a sealed
  /// unit of two panes — so each lets through its share of what the glass
  /// lets through and the unit as a whole is the glass the user chose.
  final int glassFaces;

  /// Which side of the face is the outside of what it is part of: 1 where
  /// [normal] points out of the solid, -1 where it points into it, 0 where
  /// it is not known. The order a face's corners are listed in follows the
  /// outline it was built from, which the user may have drawn either way
  /// round, so it says nothing by itself; the builder, which has the whole
  /// solid in hand, says it. It moves nothing: it lets a view leave out the
  /// far side of a solid, which is hidden behind its near side.
  final int facing;

  const Facet({
    required this.corners,
    required this.elementId,
    required this.colour,
    this.surface = Surfaces.pvc,
    this.isSide = false,
    this.recesses = const [],
    this.transparency = 0,
    this.gloss = 0.3,
    this.role = FacetRole.frame,
    this.part,
    this.normals = const [],
    this.mountAt,
    this.mountNormal,
    this.glassFaces = 2,
    this.facing = 0,
  });

  Facet _with({
    List<Vec3>? corners,
    String? part,
    Vec3? mountAt,
    Vec3? mountNormal,
    int? glassFaces,
    Surface? surface,
    int? facing,
  }) => Facet(
    corners: corners ?? this.corners,
    elementId: elementId,
    colour: colour,
    surface: surface ?? this.surface,
    isSide: isSide,
    recesses: recesses,
    transparency: surface?.transmission ?? transparency,
    gloss: surface == null ? gloss : 1 - surface.roughness,
    role: role,
    part: part ?? this.part,
    normals: normals,
    mountAt: mountAt ?? this.mountAt,
    mountNormal: mountNormal ?? this.mountNormal,
    glassFaces: glassFaces ?? this.glassFaces,
    facing: facing ?? this.facing,
  );

  /// The same face, said to be [part] of its element.
  Facet inPart(String part) => _with(part: part);

  /// The same face, fixed to the face of a leaf at [at], facing [normal].
  Facet mountedOn(Vec3 at, Vec3 normal) =>
      _with(mountAt: at, mountNormal: normal);

  /// The same face, carried [by] whole, with whatever it is fixed to.
  Facet moved(Vec3 by) => _with(
    corners: [for (final c in corners) c + by],
    mountAt: mountAt == null ? null : mountAt! + by,
  );

  /// The same face, one of [faces] faces of glass a line of sight crosses.
  Facet throughFaces(int faces) => _with(glassFaces: faces);

  /// The same face, made of [surface]: the same corners and colour.
  Facet madeOf(Surface surface) => _with(surface: surface);

  /// The same face, seen upside down in a floor at [level]. What was out of
  /// it still is, though its corners now run the other way round.
  Facet mirroredIn(double level) => Facet(
    corners: [for (final c in corners) Vec3(c.x, 2 * level - c.y, c.z)],
    elementId: elementId,
    colour: colour,
    surface: surface,
    isSide: isSide,
    transparency: transparency,
    gloss: gloss,
    role: role,
    part: part,
    glassFaces: glassFaces,
    facing: -facing,
  );

  /// The same face, with its outside known: see [facing].
  Facet facingOut(int facing) => _with(facing: facing);

  Vec3 get centre {
    var sum = Vec3.zero;
    for (final c in corners) {
      sum = sum + c;
    }
    return sum * (1 / corners.length);
  }

  /// The outward normal, from the first three corners.
  Vec3 get normal {
    if (corners.length < 3) return const Vec3(0, 0, 1);
    return (corners[1] - corners[0]).cross(corners[2] - corners[0]).normalised;
  }
}

enum FacetRole {
  frame,
  bar,
  sash,
  glazing,
  panel,
  hardware,

  /// A glazing bead: the strip of the frame's material that holds a sealed
  /// unit in, round the glass on the room side.
  bead,
}

/// The whole model: every face of it, and where it sits.
class Mesh {
  final List<Facet> facets;

  const Mesh(this.facets);

  static const Mesh empty = Mesh([]);

  bool get isEmpty => facets.isEmpty;

  /// The middle of the model, to turn the view about.
  Vec3 get centre => _extent.centre;

  /// How big the model is, corner to corner.
  double get span => _extent.span;

  /// The least and the greatest corner of the box the model fills.
  Vec3 get least => _extent.least;
  Vec3 get greatest => _extent.greatest;

  /// Worked out once for a mesh and kept while it is: a mesh is never
  /// changed in place, and every view of it asks — the projection, the
  /// framing, the floor and the figures — for every frame.
  _Extent get _extent => _extents[this] ??= _Extent.of(facets);
  static final Expando<_Extent> _extents = Expando();
}

class _Extent {
  final Vec3 least, greatest, centre;
  final double span;

  const _Extent(this.least, this.greatest, this.centre, this.span);

  factory _Extent.of(List<Facet> facets) {
    if (facets.isEmpty) {
      return const _Extent(Vec3.zero, Vec3.zero, Vec3.zero, 0);
    }
    var minX = double.infinity, maxX = -double.infinity;
    var minY = double.infinity, maxY = -double.infinity;
    var minZ = double.infinity, maxZ = -double.infinity;
    for (final facet in facets) {
      for (final c in facet.corners) {
        minX = math.min(minX, c.x);
        maxX = math.max(maxX, c.x);
        minY = math.min(minY, c.y);
        maxY = math.max(maxY, c.y);
        minZ = math.min(minZ, c.z);
        maxZ = math.max(maxZ, c.z);
      }
    }
    final w = maxX - minX, h = maxY - minY, d = maxZ - minZ;
    return _Extent(
      Vec3(minX, minY, minZ),
      Vec3(maxX, maxY, maxZ),
      Vec3((minX + maxX) / 2, (minY + maxY) / 2, (minZ + maxZ) / 2),
      math.sqrt(w * w + h * h + d * d),
    );
  }
}
