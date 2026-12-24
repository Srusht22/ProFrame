import 'dart:math' as math;

import '../geometry/vec2.dart';
import 'camera.dart';
import 'mesh.dart';
import 'shading.dart';

/// What the model is shown in: a photographer's studio, and nothing else.
///
/// **This is not the application's palette.** The house green and cream are
/// the application — its bars, its buttons, what is chosen — and they stay
/// there. What stands behind the model and what it stands on are the
/// studio's, and a studio is neutral: every colour here has its red, green
/// and blue equal, so nothing in the model borrows a tint from the screen
/// round it. Glass shows what is behind it, and what is behind it is grey,
/// not green. The design's own finishes are the customer's and come from
/// the design alone.
///
/// The appearance chooses between the light studio and the dark one, as it
/// chooses the page a drawing is read on; it never supplies a colour.
class Studio {
  /// The backdrop, top to bottom: a seamless sweep with no horizon drawn on
  /// it, lighter above as a studio's paper is under its lights.
  final int backdropTop;
  final int backdropBottom;

  /// The pool of light on the backdrop behind the model, and the shade the
  /// corners of the picture fall away to: a spot on a seamless sweep, which
  /// lifts the model off what is behind it. Neutral, as the rest is.
  final int glow;
  final int corner;

  /// How much of the model the polished floor gives back, at the foot,
  /// where it gives back the most.
  final double polish;

  /// What the floor's grid and a wireframe are drawn in, against the
  /// backdrop.
  final int lines;

  /// How strongly the floor's metre lines and its ten-centimetre lines show,
  /// where the floor is seen square on and near the model. Faint: they give
  /// the model a size and a place to stand, and must never compete with it.
  final double majorLines;
  final double minorLines;

  const Studio({
    required this.backdropTop,
    required this.backdropBottom,
    required this.glow,
    required this.corner,
    required this.polish,
    required this.lines,
    required this.majorLines,
    required this.minorLines,
  });

  static const light = Studio(
    backdropTop: 0xFFF2F2F2,
    backdropBottom: 0xFFE0E0E0,
    glow: 0xFFFFFFFF,
    corner: 0xFFCFCFCF,
    polish: 0.26,
    lines: 0xFF000000,
    majorLines: 0.13,
    minorLines: 0.05,
  );

  static const dark = Studio(
    backdropTop: 0xFF2E2E2E,
    backdropBottom: 0xFF161616,
    glow: 0xFF4A4A4A,
    corner: 0xFF0B0B0B,
    polish: 0.34,
    lines: 0xFFFFFFFF,
    majorLines: 0.14,
    minorLines: 0.05,
  );

  static Studio of({required bool dark}) => dark ? Studio.dark : Studio.light;

  /// The line between two faces of the model: dark in either studio,
  /// because the faces either side are the design's own colours, and
  /// neutral, because it is the model's.
  static const int edgeInk = 0xFF0A0A0A;

  /// The one colour a monochrome view is in: a grey, not the application's.
  static const int clay = 0xFFDEDEDE;
}

/// The floor a design stands on in the 3D view.
///
/// It is at the model's lowest point, level, and it is there to say four
/// things: **where** the model is (it stands on something), **how big** it
/// is (a grid of ten-centimetre squares, a stronger line every metre, laid
/// from the model's own left side and drawn face), **that it touches** the
/// floor, and **how deep** the space is (the grid runs away from the eye).
///
/// Its shadows are worked out, not painted on: at each point of the floor,
/// how much of the room's light from above the model shuts out
/// ([occlusionAt]) and how much of the key light ([keyShutAt]), both by
/// rays against the model's own envelope. The floor is then lit by the same
/// `Environment.lightOn` every face of the model is, so a shadow on the
/// floor is exactly as dark as the light it takes away. It is dark at the
/// foot, where the model shuts out half the sky, and falls away from it —
/// sharp at the contact and soft further out, as a large light's shadow is.
///
/// Everything on the floor is drawn before the model, so no shadow and no
/// line can ever lie over a part of the design.
class Floor {
  /// The floor's height: the model's lowest point, in millimetres down.
  final double level;

  /// How tall the model stands on it.
  final double height;

  /// The plan of what stands on the floor — across and in depth.
  final double minX, maxX, minZ, maxZ;

  /// The model's envelope: what shuts light out.
  final List<Block> blocks;

  Floor._({
    required this.level,
    required this.height,
    required this.minX,
    required this.maxX,
    required this.minZ,
    required this.maxZ,
    required this.blocks,
  });

  /// The grid's squares, in millimetres, and how many make a metre line.
  static const double gridStep = 100;
  static const int majorEvery = 10;

  /// How far out from the model the floor is shown, in shares of the
  /// model's own size: far enough for its shadow and a metre or two of
  /// grid, fading to nothing so it has no edge.
  static const double reachShare = 1.2;

  /// A face this close to the floor, in shares of the model's height,
  /// stands on it.
  static const double standingShare = 0.02;

  /// The floor under [mesh]; null for a model with nothing in it.
  ///
  /// The envelope is the design's opaque members, each as the box it
  /// fills: the frame's head, sill and two sides, a sash's the same —
  /// wherever the leaf has swung to — each panel and each bar, with one
  /// inside another left out, since it shuts out nothing the other does
  /// not. A ring is taken side by side rather than as one box, because the
  /// light comes through the middle of it. **Glass lets the light
  /// through**, so it shuts none out: the floor behind a pane is lit, and
  /// the shadow on the floor is the shape of what the design is made of.
  /// Ironmongery is left out: a handle a metre up shuts out nothing the
  /// floor would show.
  static Floor? under(Mesh mesh) {
    if (mesh.isEmpty) return null;
    final facetsOf = <String, List<Facet>>{};
    var top = double.infinity, level = -double.infinity;
    var plan = Block.around(mesh.facets.first.corners);
    for (final facet in mesh.facets) {
      for (final c in facet.corners) {
        top = math.min(top, c.y);
        level = math.max(level, c.y);
      }
      plan = plan.join(Block.around(facet.corners));
      if (_shutsOutNothing(facet)) continue;
      (facetsOf[facet.elementId] ??= []).add(facet);
    }
    if (!level.isFinite) return null;
    // Each part's faces, taken by the side of the part they are nearest —
    // measured along the part's own directions, so a leaf swung open is
    // its own stiles and rails wherever it has swung to.
    final byMember = <String, Block>{};
    for (final MapEntry(key: id, value: facets) in facetsOf.entries) {
      final axes = _axesOf(facets);
      final part = Block.around([
        for (final f in facets) ...f.corners,
      ], axes: axes);
      for (final facet in facets) {
        final box = Block.around(facet.corners, axes: axes);
        final cx = (box.minX + box.maxX) / 2, cy = (box.minY + box.maxY) / 2;
        final sides = [
          cx - part.minX,
          part.maxX - cx,
          cy - part.minY,
          part.maxY - cy,
        ];
        var side = 0;
        for (var k = 1; k < 4; k++) {
          if (sides[k] < sides[side]) side = k;
        }
        final key = '$id|$side';
        byMember[key] = byMember[key]?.join(box) ?? box;
      }
    }
    final all = byMember.values.toList();
    final blocks = [
      for (var i = 0; i < all.length; i++)
        if (!_heldByAnother(all, i)) all[i],
    ];
    final height = math.max(level - top, 1.0);
    final standing = height * standingShare;
    var minX = double.infinity, maxX = -double.infinity;
    var minZ = double.infinity, maxZ = -double.infinity;
    for (final block in blocks) {
      final b = block.square;
      if (level - b.maxY > standing) continue;
      minX = math.min(minX, b.minX);
      maxX = math.max(maxX, b.maxX);
      minZ = math.min(minZ, b.minZ);
      maxZ = math.max(maxZ, b.maxZ);
    }
    if (!minX.isFinite) {
      // Nothing opaque reaches the floor: the plan of the whole.
      minX = plan.minX;
      maxX = plan.maxX;
      minZ = plan.minZ;
      maxZ = plan.maxZ;
    }
    return Floor._(
      level: level,
      height: height,
      minX: minX,
      maxX: maxX,
      minZ: minZ,
      maxZ: maxZ,
      blocks: blocks,
    );
  }

  static bool _shutsOutNothing(Facet facet) =>
      facet.role == FacetRole.hardware || facet.surface.isTransparent;

  /// The directions [facets] — one part — are square to: its broad faces
  /// facing along the third, found as the direction most of their area
  /// faces along, either way; the second as near the model's upright as
  /// that allows. Null where that is the model's own facing, as it is for
  /// everything but a leaf swung or tilted open, so everything else is the
  /// plain box it always was.
  static (Vec3, Vec3, Vec3)? _axesOf(List<Facet> facets) {
    // The spread of the faces' directions, weighted by area; the direction
    // it is greatest along is the one the part faces.
    final c = List<double>.filled(9, 0);
    for (final f in facets) {
      final n = f.normal;
      var area = 0.0;
      for (var i = 1; i + 1 < f.corners.length; i++) {
        area +=
            (f.corners[i] - f.corners[0])
                .cross(f.corners[i + 1] - f.corners[0])
                .length /
            2;
      }
      final v = [n.x, n.y, n.z];
      for (var i = 0; i < 3; i++) {
        for (var j = 0; j < 3; j++) {
          c[i * 3 + j] += area * v[i] * v[j];
        }
      }
    }
    var w = const Vec3(0, 0, 1);
    for (var round = 0; round < 40; round++) {
      final next = Vec3(
        c[0] * w.x + c[1] * w.y + c[2] * w.z,
        c[3] * w.x + c[4] * w.y + c[5] * w.z,
        c[6] * w.x + c[7] * w.y + c[8] * w.z,
      );
      if (next.length < 1e-12) return null;
      w = next.normalised;
    }
    if (w.z < 0) w = w * -1;
    if (w.z > 0.9995) return null;
    var v = const Vec3(0, 1, 0) - w * w.y;
    if (v.length < 1e-6) v = const Vec3(1, 0, 0) - w * w.x;
    v = v.normalised;
    return (v.cross(w).normalised, v, w);
  }

  static bool _heldByAnother(List<Block> all, int i) {
    for (var j = 0; j < all.length; j++) {
      if (j == i) continue;
      if (all[j].holds(all[i]) && (!all[i].holds(all[j]) || j < i)) {
        return true;
      }
    }
    return false;
  }

  /// Every block at once: a ray that misses this misses them all, which is
  /// most rays from most of the floor.
  late final Block? _all = blocks.isEmpty
      ? null
      : blocks.map((b) => b.square).reduce((a, b) => a.join(b));

  /// How far the floor is shown beyond the model's plan.
  double get reach =>
      reachShare * math.max(height, math.max(maxX - minX, maxZ - minZ));

  /// Where the grid's lines across the floor stand, running away from the
  /// eye — each at a whole number of squares from the model's own left
  /// side, and whether it is a metre line.
  List<(double, bool)> get linesAcross =>
      _lines(minX, minX - reach, maxX + reach);

  /// Where its lines along the floor stand — each at a whole number of
  /// squares from the model's drawn face.
  List<(double, bool)> get linesDeep =>
      _lines(maxZ, minZ - reach, maxZ + reach);

  static List<(double, bool)> _lines(double from, double low, double high) => [
    for (
      var k = ((low - from) / gridStep).ceil();
      from + k * gridStep <= high;
      k++
    )
      (from + k * gridStep, k % majorEvery == 0),
  ];

  /// How far [x], [z] is from the plan of what stands on the floor; 0 on it.
  double fromPlan(double x, double z) {
    final dx = math.max(0.0, math.max(minX - x, x - maxX));
    final dz = math.max(0.0, math.max(minZ - z, z - maxZ));
    return math.sqrt(dx * dx + dz * dz);
  }

  /// How much of the floor is shown at [x], [z], 1 near the model and 0 at
  /// [reach], smoothly, so the floor never has an edge.
  double fadeAt(double x, double z) {
    final t = (fromPlan(x, z) / reach).clamp(0.0, 1.0);
    final u = ((t - 0.3) / 0.7).clamp(0.0, 1.0);
    return 1 - u * u * (3 - 2 * u);
  }

  /// The share of the room's light from above that the model shuts out at
  /// [x], [z] on the floor, 0 to 1: the light from every direction of the
  /// sky, as much from each as it falls on a level floor, asked whether the
  /// model is in the way.
  double occlusionAt(double x, double z, {int every = 1}) {
    var shut = 0, asked = 0;
    for (var i = 0; i < _sky.length; i += every) {
      asked++;
      if (_blockedAt(x, z, _sky[i])) shut++;
    }
    return shut / asked;
  }

  /// The share of the key light, of [angularSize] across and coming from
  /// [towardsKey] in the model's space, that the model shuts out at [x],
  /// [z] on the floor. Sharp where the model touches the floor, softer the
  /// further its shadow falls, as the shadow of a large light is.
  double keyShutAt(
    double x,
    double z, {
    required Vec3 towardsKey,
    required double angularSize,
    int every = 1,
  }) {
    final rays = _keyRays(towardsKey, angularSize);
    if (rays.isEmpty) return 0;
    var shut = 0, asked = 0;
    for (var i = 0; i < rays.length; i += every) {
      asked++;
      if (_blockedAt(x, z, rays[i])) shut++;
    }
    return shut / asked;
  }

  List<double>? _xs, _zs;

  /// Directions spread across the key light — its middle and two rings —
  /// worked out once for a light and kept while it stays where it is.
  /// None where the light is below the floor's horizon: it lights nothing.
  static List<_Ray> _keyRays(Vec3 towardsKey, double angularSize) {
    final last = _lastKey;
    if (last != null &&
        last.$1 == towardsKey.x &&
        last.$2 == towardsKey.y &&
        last.$3 == towardsKey.z &&
        last.$4 == angularSize) {
      return last.$5;
    }
    final k = towardsKey.normalised;
    final rays = <_Ray>[];
    if (k.y < 0) {
      // Two directions square to the light, to spread samples across it.
      final side = k.cross(const Vec3(0, 1, 0)).normalised;
      final other = k.cross(side).normalised;
      final radius = math.tan(angularSize / 2);
      for (final (r, n) in const [(0.0, 1), (0.36, 7), (0.7, 12), (1.0, 17)]) {
        for (var i = 0; i < n; i++) {
          final a = 2 * math.pi * (i + 0.5 * r) / n;
          final d =
              k +
              side * (radius * r * math.cos(a)) +
              other * (radius * r * math.sin(a));
          rays.add(_Ray(d.normalised));
        }
      }
    }
    _lastKey = (towardsKey.x, towardsKey.y, towardsKey.z, angularSize, rays);
    return rays;
  }

  static (double, double, double, double, List<_Ray>)? _lastKey;

  /// How far above the floor a ray starts, in millimetres: clear of the
  /// floor's own plane, so the underside of what stands on it is not taken
  /// for something in the way.
  static const double _lift = 0.5;

  /// [_blocked] for a ray from the floor at [x], [z], without making
  /// anything on the way: it is asked tens of thousands of times a view.
  bool _blockedAt(double x, double z, _Ray d) {
    final all = _all;
    final y = level - _lift;
    if (all == null || !all._hit(x, y, z, d)) return false;
    for (final b in blocks) {
      if (b._hit(x, y, z, d)) return true;
    }
    return false;
  }

  /// Directions over the sky, as many towards each part of it as it lights
  /// a level floor by — more overhead than along the horizon — spread
  /// evenly so the answer is the same every time. Up is −y.
  static final List<_Ray> _sky = [
    for (var i = 0; i < 8; i++)
      for (var j = 0; j < 12; j++)
        () {
          final u = (i + 0.5) / 8;
          final a = 2 * math.pi * (j + 0.5 * (i % 2)) / 12;
          final r = math.sqrt(u);
          return _Ray(
            Vec3(r * math.cos(a), -math.sqrt(1 - u), r * math.sin(a)),
          );
        }(),
  ];

  /// Where the floor is sampled across, in millimetres: close together at
  /// the edges of the plan, where the shadow changes fastest, further apart
  /// out towards [reach] — and never further apart than a share of it, so a
  /// shadow cast some way out is still sampled closely enough to keep its
  /// shape.
  List<double> _samplesAcross(double low, double high) {
    final spread = _spreadAcross(low, high);
    final widest = reach / 34;
    final out = <double>[spread.first];
    for (final next in spread.skip(1)) {
      final gap = next - out.last;
      final pieces = (gap / widest).ceil();
      for (var k = 1; k < pieces; k++) {
        out.add(out.last + gap / pieces);
      }
      out.add(next);
    }
    return out;
  }

  List<double> _spreadAcross(double low, double high) {
    final out = <double>{low, high};
    const n = 12;
    for (var k = 1; k <= n; k++) {
      final d = reach * (k / n) * (k / n);
      out
        ..add(low - d)
        ..add(high + d);
      if (d < (high - low) / 2) {
        out
          ..add(low + d)
          ..add(high - d);
      }
    }
    return out.toList()..sort();
  }

  /// Towards the key light as it stands in the studio: over the left
  /// shoulder of somebody at the view a design is first shown from
  /// ([Camera.presentation]).
  ///
  /// **The light stands still while the model is walked round**, as a light
  /// in a room does, so the shadow it throws on the floor stays where it
  /// falls. It used to travel with the eye, which cast every ray against
  /// every member again — tens of thousands of them — for each step of a
  /// drag, and slid the shadow about under a model that had not moved.
  static final Vec3 standingKey = Camera.presentation
      .eyeSpaceOf(centre: Vec3.zero, span: 1)
      .turnBack(Environment.keyLight.normalised);

  /// The shadow, worked out once for a light and kept with the floor.
  final Map<(Environment, bool), List<double>> _darkness = {};

  /// How much darker the floor is at each point of the sampling grid than
  /// where nothing stands in the light. [quick] asks fewer rays, for a floor
  /// that will be looked at for one frame — a leaf on its way open.
  List<double> _darknessGrid(
    Environment env,
    List<double> xs,
    List<double> zs, {
    required bool quick,
  }) => _darkness[(env, quick)] ??= () {
    const up = Vec3(0, -1, 0);
    // Lit in the model's own space, where the floor and its light both
    // stand still.
    double lit({double occlusion = 0, double shut = 0}) =>
        env.ambient * (1 + env.ambientSpread) * (1 - occlusion) +
        env.key * math.max(0.0, up.dot(standingKey)) * (1 - shut);
    final full = lit();
    if (full <= 0) return List<double>.filled(xs.length * zs.length, 0);
    final occlusion = _occlusionGrid(xs, zs, every: quick ? 4 : 1);
    final out = <double>[];
    var i = 0;
    for (final z in zs) {
      for (final x in xs) {
        final fade = fadeAt(x, z);
        final hidden = occlusion[i++];
        if (fade <= 0) {
          out.add(0);
          continue;
        }
        final shut = keyShutAt(
          x,
          z,
          towardsKey: standingKey,
          angularSize: env.keySize,
          every: quick ? 5 : 1,
        );
        final dark = 1 - lit(occlusion: hidden, shut: shut) / full;
        out.add(dark.clamp(0.0, 1.0) * fade);
      }
    }
    return out;
  }();

  /// The model as the polished floor gives it back: [mesh] upside down
  /// beneath it. Its solid members and panes, not its ironmongery, which is
  /// too small to be read in a floor.
  Mesh reflectionOf(Mesh mesh) {
    if (identical(_reflected, mesh)) return _reflection!;
    _reflected = mesh;
    return _reflection = Mesh([
      for (final facet in mesh.facets)
        if (facet.role != FacetRole.hardware &&
            !(facet.isSide && facet.surface.isTransparent))
          facet.mirroredIn(level),
    ]);
  }

  Mesh? _reflection, _reflected;

  /// The floor as it is seen by [camera], lit by [environment]; null where
  /// the eye is level with the floor or below it, where there is no floor to
  /// show — a floor seen from beneath would stand in front of the model.
  ///
  /// [grid] asks for its squares; [polished] for the model's reflection in
  /// it; [quick] for a shadow of fewer rays, while a leaf is moving. [from]
  /// is the space to see it in where that is not [mesh]'s own.
  ProjectedFloor? seenBy(
    Camera camera,
    Mesh mesh, {
    Environment? environment,
    bool grid = true,
    bool polished = false,
    bool quick = false,
    EyeSpace? from,
  }) {
    final env = environment ?? Environment.daylight;
    final space = from ?? camera.eyeSpaceFor(mesh);
    final foot = Vec3((minX + maxX) / 2, level, (minZ + maxZ) / 2);
    final looking = space.lookingAt(foot);
    // Looking down onto the floor is looking along +y.
    final facing = looking.y;
    if (facing <= 0) return null;
    if (space.eye case final eye? when eye.y >= level) return null;

    final xs = _xs ??= _samplesAcross(minX, maxX);
    final zs = _zs ??= _samplesAcross(minZ, maxZ);
    final darkness = _darknessGrid(env, xs, zs, quick: quick);
    final points = <Vec2?>[
      for (final z in zs)
        for (final x in xs) space.place(Vec3(x, level, z)),
    ];

    // How the reflection fades: all of it at the foot, none of it a third
    // of the model's height down — a sheet standing on the floor through
    // the middle of the model, seen as everything else is.
    final down = height * 0.42;
    final wide = math.max(maxX - minX, height) * 2;
    final middle = (minZ + maxZ) / 2;
    final fade = [
      for (final (y, x) in [
        (level - height, minX - wide),
        (level - height, maxX + wide),
        (level, maxX + wide),
        (level, minX - wide),
        (level + down, maxX + wide),
        (level + down, minX - wide),
        (level + height * 1.5, maxX + wide),
        (level + height * 1.5, minX - wide),
      ])
        space.place(Vec3(x, y, middle)),
    ];

    if (!grid) {
      return ProjectedFloor(
        columns: xs.length,
        points: points,
        darkness: darkness,
        lines: const [],
        facing: facing,
        stepSeen: 0,
        reflection: polished
            ? camera.project(reflectionOf(mesh), from: space)
            : const [],
        fade: fade,
      );
    }

    final lines = <FloorLine>[];
    final r = reach;
    void line(Vec3 a, Vec3 b, bool major) {
      final length = (b - a).length;
      final pieces = math.max(1, (length / gridStep).ceil());
      for (var k = 0; k < pieces; k++) {
        final p = a + (b - a) * (k / pieces);
        final q = a + (b - a) * ((k + 1) / pieces);
        final mid = (p + q) * 0.5;
        final weight = fadeAt(mid.x, mid.z);
        if (weight <= 0.004) continue;
        final from = space.place(p), to = space.place(q);
        if (from == null || to == null) continue;
        lines.add(FloorLine(from, to, weight: weight, major: major));
      }
    }

    final x0 = minX - r, x1 = maxX + r, z0 = minZ - r, z1 = maxZ + r;
    for (final (x, major) in linesAcross) {
      line(Vec3(x, level, z0), Vec3(x, level, z1), major);
    }
    for (final (z, major) in linesDeep) {
      line(Vec3(x0, level, z), Vec3(x1, level, z), major);
    }

    // How big one square of the grid is seen at the model's foot, the
    // narrower way — what decides whether its ten-centimetre lines are far
    // enough apart to draw.
    final at = space.place(foot);
    final across = space.place(foot + const Vec3(gridStep, 0, 0));
    final deep = space.place(foot + const Vec3(0, 0, gridStep));
    var stepSeen = 0.0;
    if (at != null && across != null && deep != null) {
      stepSeen = math.min((across - at).length, (deep - at).length);
    }

    return ProjectedFloor(
      columns: xs.length,
      points: points,
      darkness: darkness,
      lines: lines,
      facing: facing,
      stepSeen: stepSeen,
      fade: fade,
    );
  }

  /// [occlusionAt] at every point of the sampling grid — the same for every
  /// view, since the room's light comes from all round, so it is kept for
  /// the envelope it was worked out for and not asked again while only the
  /// view changes.
  List<double> _occlusionGrid(
    List<double> xs,
    List<double> zs, {
    int every = 1,
  }) {
    final key = [
      every.toDouble(),
      level,
      height,
      minX,
      maxX,
      minZ,
      maxZ,
      for (final b in blocks) ...[
        b.minX,
        b.minY,
        b.minZ,
        b.maxX,
        b.maxY,
        b.maxZ,
        // A leaf swung further has the same bounds along its own axes: the
        // axes are part of what the box is.
        if (b.axes case (final u, final v, final w)) ...[
          u.x,
          u.y,
          u.z,
          v.x,
          v.y,
          v.z,
          w.x,
          w.y,
          w.z,
        ],
      ],
    ];
    final last = _lastOcclusion;
    if (last != null && _same(last.$1, key)) return last.$2;
    final grid = [
      for (final z in zs)
        for (final x in xs) occlusionAt(x, z, every: every),
    ];
    _lastOcclusion = (key, grid);
    return grid;
  }

  static (List<double>, List<double>)? _lastOcclusion;

  static bool _same(List<double> a, List<double> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// A box in the model's space: square to the model's own axes, or — for a
/// part turned out of them, a leaf swung open — square to the part's own
/// ([axes]), so a swung rail is the rail and not the far larger box square to
/// the model that would hold it.
class Block {
  /// The bounds, measured along [axes] where it has them.
  final double minX, minY, minZ, maxX, maxY, maxZ;

  /// The part's own three directions, or null for the model's.
  final (Vec3, Vec3, Vec3)? axes;

  const Block(
    this.minX,
    this.minY,
    this.minZ,
    this.maxX,
    this.maxY,
    this.maxZ, {
    this.axes,
  });

  factory Block.around(List<Vec3> points, {(Vec3, Vec3, Vec3)? axes}) {
    Vec3 local(Vec3 p) =>
        axes == null ? p : Vec3(p.dot(axes.$1), p.dot(axes.$2), p.dot(axes.$3));
    var a = local(points.first), b = a;
    for (final q in points) {
      final p = local(q);
      a = Vec3(math.min(a.x, p.x), math.min(a.y, p.y), math.min(a.z, p.z));
      b = Vec3(math.max(b.x, p.x), math.max(b.y, p.y), math.max(b.z, p.z));
    }
    return Block(a.x, a.y, a.z, b.x, b.y, b.z, axes: axes);
  }

  /// Both boxes at once; the two are measured along the same axes.
  Block join(Block o) => Block(
    math.min(minX, o.minX),
    math.min(minY, o.minY),
    math.min(minZ, o.minZ),
    math.max(maxX, o.maxX),
    math.max(maxY, o.maxY),
    math.max(maxZ, o.maxZ),
    axes: axes,
  );

  /// Whether [o] lies wholly within this box — asked only of two boxes
  /// measured along the same axes.
  bool holds(Block o) =>
      identical(axes, o.axes) &&
      o.minX >= minX &&
      o.maxX <= maxX &&
      o.minY >= minY &&
      o.maxY <= maxY &&
      o.minZ >= minZ &&
      o.maxZ <= maxZ;

  /// The box square to the model's axes that holds this one.
  Block get square {
    final frame = axes;
    if (frame == null) return this;
    final corners = [
      for (final x in [minX, maxX])
        for (final y in [minY, maxY])
          for (final z in [minZ, maxZ])
            frame.$1 * x + frame.$2 * y + frame.$3 * z,
    ];
    return Block.around(corners);
  }

  /// [hitBy] for a ray from [x], [y], [z] along [d], with nothing made on
  /// the way — the same slab test, three axes written out.
  bool _hit(double x, double y, double z, _Ray d) {
    final frame = axes;
    if (frame != null) {
      // Turned into the part's own directions first.
      final from = Vec3(x, y, z);
      final along = Vec3(d.x, d.y, d.z);
      return _slab(
        from.dot(frame.$1),
        from.dot(frame.$2),
        from.dot(frame.$3),
        _Ray(
          Vec3(along.dot(frame.$1), along.dot(frame.$2), along.dot(frame.$3)),
        ),
      );
    }
    return _slab(x, y, z, d);
  }

  bool _slab(double x, double y, double z, _Ray d) {
    var near = 0.0, far = double.infinity;
    if (d.x == 0) {
      if (x < minX || x > maxX) return false;
    } else {
      var t0 = (minX - x) * d.ix, t1 = (maxX - x) * d.ix;
      if (t0 > t1) (t0, t1) = (t1, t0);
      if (t0 > near) near = t0;
      if (t1 < far) far = t1;
      if (near > far) return false;
    }
    if (d.y == 0) {
      if (y < minY || y > maxY) return false;
    } else {
      var t0 = (minY - y) * d.iy, t1 = (maxY - y) * d.iy;
      if (t0 > t1) (t0, t1) = (t1, t0);
      if (t0 > near) near = t0;
      if (t1 < far) far = t1;
      if (near > far) return false;
    }
    if (d.z == 0) {
      if (z < minZ || z > maxZ) return false;
    } else {
      var t0 = (minZ - z) * d.iz, t1 = (maxZ - z) * d.iz;
      if (t0 > t1) (t0, t1) = (t1, t0);
      if (t0 > near) near = t0;
      if (t1 < far) far = t1;
      if (near > far) return false;
    }
    return true;
  }

  /// Whether a ray from [from] along [d] passes through the box.
  bool hitBy(Vec3 from, Vec3 d) => _hit(from.x, from.y, from.z, _Ray(d));
}

/// A direction a ray is cast in, with its reciprocals kept beside it.
class _Ray {
  final double x, y, z, ix, iy, iz;

  _Ray(Vec3 d)
    : x = d.x,
      y = d.y,
      z = d.z,
      ix = d.x == 0 ? 0 : 1 / d.x,
      iy = d.y == 0 ? 0 : 1 / d.y,
      iz = d.z == 0 ? 0 : 1 / d.z;
}

/// The floor as the eye sees it, in view units as the model's faces are.
class ProjectedFloor {
  /// How many sampling points there are across; the rest of [points] are
  /// the rows behind and in front of them.
  final int columns;

  /// Each sampling point on the screen; null for one too near the eye.
  final List<Vec2?> points;

  /// How much darker the floor is at each point than where nothing stands
  /// in the light, 0 to 1 — its shadow, faded out towards the floor's edge.
  final List<double> darkness;

  final List<FloorLine> lines;

  /// How square on the floor is seen at the model's foot, 0 edge on to 1
  /// looking straight down.
  final double facing;

  /// How big one square of the grid is seen at the model's foot, in view
  /// units, the narrower way.
  final double stepSeen;

  /// The model's reflection in the floor, far faces first; empty for a
  /// floor that gives nothing back.
  final List<ProjectedFacet> reflection;

  /// Where the reflection fades: two rows across it where it is whole — the
  /// model's top and the floor's own line — and one below where it is gone.
  final List<Vec2?> fade;

  const ProjectedFloor({
    required this.columns,
    required this.points,
    required this.darkness,
    required this.lines,
    required this.facing,
    required this.stepSeen,
    this.reflection = const [],
    this.fade = const [],
  });

  int get rows => columns == 0 ? 0 : points.length ~/ columns;
}

/// A piece of one of the floor's grid lines, and how strongly it shows.
class FloorLine {
  final Vec2 from, to;

  /// 1 near the model, falling to 0 where the floor fades out.
  final double weight;

  /// A metre line rather than a ten-centimetre one.
  final bool major;

  const FloorLine(
    this.from,
    this.to, {
    required this.weight,
    required this.major,
  });
}
