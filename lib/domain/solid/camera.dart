import 'dart:math' as math;

import '../geometry/vec2.dart';
import 'mesh.dart';
import 'shading.dart';

/// How the model is flattened onto the screen.
enum Projection {
  /// What an eye sees: the near side of a reveal is wider than the far side.
  perspective('Perspective'),

  /// What a drawing uses: parallel edges stay parallel, so sizes can be
  /// compared across the model — an orthographic view, for inspecting it.
  parallel('Orthographic');

  const Projection(this.label);
  final String label;
}

/// A face ready to be painted: where it lands, how far away it is, and how
/// much light falls on it.
class ProjectedFacet {
  /// The corners in view units — millimetres at the model's own scale,
  /// before the viewport decides how many pixels a millimetre is.
  final List<Vec2> corners;

  /// How far the face is from the eye. Bigger is further away.
  final double depth;

  /// 0 to 1. How square-on the face is to the light.
  final double light;

  /// Which way the face points, turned into the eye's own space: x across,
  /// y down the screen, z towards the viewer. What the renderer lights the
  /// face's material by (see `Shading.of`).
  final Vec3 normal;

  final Facet source;

  /// The corners in the eye's own space, in the order of [corners] — where
  /// each actually is, so that a surface whose look depends on the angle it
  /// is seen at can be worked out at every corner rather than once.
  final List<Vec3> eyeCorners;

  /// Where the eye is, in the same space; null for a parallel view, which
  /// looks along the same direction everywhere.
  final Vec3? viewer;

  /// Which way is up in the world — towards the sky — in the eye's space.
  /// The sky stays overhead however the model is turned, so what a pane
  /// reflects of it changes as the view does.
  final Vec3 skyward;

  /// Which way the surface faces at each corner, in the eye's space and in
  /// the order of [corners] — `Facet.normals`, turned with the model. Empty
  /// for a flat face, which faces along [normal] everywhere.
  final List<Vec3> cornerNormals;

  /// Where this face's shadow falls on the face of the leaf its piece is
  /// fixed to, in view units as [corners] are — the face's corners carried
  /// along the key light onto that plane. Null for a face fixed to nothing,
  /// or one the light does not reach past.
  final List<Vec2>? shadow;

  /// How square the key light meets the face [shadow] falls on, 0 to 1:
  /// how much of that face's light the shadow takes away.
  final double shadowFacing;

  /// How far, on average, the light runs from this face to its [shadow], in
  /// millimetres — what decides how soft the shadow's edge is.
  final double shadowReach;

  /// Which way the face [shadow] falls on faces, in the eye's space — what
  /// decides how much light the shadow takes from it.
  final Vec3? shadowNormal;

  /// For a face of glass — a sheet, or the thin edge of one: the outlines,
  /// in view units, of the faces painted before it that lie wholly in front
  /// of its plane, which it must never be painted over whatever order the
  /// sort gave. Empty for anything else.
  final List<List<Vec2>> hiders;

  /// Whether this is the far side of something solid — it faces away from
  /// the eye, and what it is part of stands in front of it. Nothing sees it,
  /// so nothing has to paint it. Only where the solid said which way its
  /// faces face (`Facet.facing`), and never for a face of glass, which is
  /// seen through.
  bool get isFarSide {
    if (source.facing == 0 || eyeCorners.isEmpty) return false;
    if (source.surface.isTransparent) return false;
    final eye = viewer;
    final towards = eye == null
        ? normal.z
        : normal.dot(eye - eyeCorners.first);
    return towards * source.facing <= 0;
  }

  const ProjectedFacet({
    required this.corners,
    required this.depth,
    required this.light,
    required this.source,
    this.normal = const Vec3(0, 0, 1),
    this.eyeCorners = const [],
    this.viewer,
    this.skyward = const Vec3(0, -1, 0),
    this.cornerNormals = const [],
    this.shadow,
    this.shadowFacing = 0,
    this.shadowReach = 0,
    this.shadowNormal,
    this.hiders = const [],
  });

  ProjectedFacet _hiddenBy(List<List<Vec2>> by) => ProjectedFacet(
    corners: corners,
    depth: depth,
    light: light,
    source: source,
    normal: normal,
    eyeCorners: eyeCorners,
    viewer: viewer,
    skyward: skyward,
    cornerNormals: cornerNormals,
    shadow: shadow,
    shadowFacing: shadowFacing,
    shadowReach: shadowReach,
    shadowNormal: shadowNormal,
    hiders: by,
  );

  /// The way to the eye from corner [k]: different at every corner in a
  /// perspective view, which is why a pane's reflection changes across it.
  Vec3 towardsEyeFrom(int k) {
    final eye = viewer;
    if (eye == null || k >= eyeCorners.length) return const Vec3(0, 0, 1);
    return (eye - eyeCorners[k]).normalised;
  }

  String get elementId => source.elementId;
}

/// Where the model is being looked at from.
///
/// Yaw swings round it, pitch rises over it, the target is what the view is
/// centred on, and the zoom is how close it looks. The target is kept in the
/// model's own space rather than on the screen, so panning and then orbiting
/// leaves the view centred on the same part of the model — which is what a
/// modelling program does and what makes a model feel solid rather than like
/// a picture being dragged about.
class Camera {
  /// Degrees round the upright axis. 0 faces the front of the design.
  final double yawDegrees;

  /// Degrees above the horizon. Positive looks down on the model.
  final double pitchDegrees;

  /// How far back the eye sits, in model-widths. Only perspective uses it:
  /// smaller is a wider lens and a stronger effect.
  final double distanceInSpans;

  /// How close the view is. 1 fits the model.
  final double zoom;

  /// What the view is centred on, as an offset in millimetres from the
  /// middle of the model.
  final Vec3 target;

  final Projection projection;

  const Camera({
    this.yawDegrees = 30,
    this.pitchDegrees = 17,
    this.distanceInSpans = 4.2,
    this.zoom = 1,
    this.target = Vec3.zero,
    this.projection = Projection.perspective,
  });

  // The views a modelling program puts on its toolbar. Each keeps whatever
  // zoom and pan the user already had, so switching between them is a look
  // from a different side rather than a reset.
  static const Camera front = Camera(yawDegrees: 0, pitchDegrees: 0);
  static const Camera back = Camera(yawDegrees: 180, pitchDegrees: 0);
  static const Camera left = Camera(yawDegrees: -90, pitchDegrees: 0);
  static const Camera right = Camera(yawDegrees: 90, pitchDegrees: 0);
  static const Camera top = Camera(yawDegrees: 0, pitchDegrees: 89);
  static const Camera bottom = Camera(yawDegrees: 0, pitchDegrees: -89);

  /// The three-quarter view a model is usually shown in.
  static const Camera isometric = Camera(yawDegrees: 35, pitchDegrees: 25);

  /// **The view a design is first shown from, and the one Reset returns
  /// to**: as a door or a window is photographed for a catalogue.
  ///
  /// - **Turned a little under a third of the way round** (28°), so its
  ///   depth — the frame's side, the sash set back in it, the handle
  ///   standing off the leaf — is seen, while its face, which is the design,
  ///   is still read square enough to take in whole.
  /// - **From a little above its middle** (10°), as someone stands in front
  ///   of it, and not from above looking down on it.
  /// - **Through a long lens**: the eye five times the model's size away, so
  ///   the near jamb is barely taller than the far one. A short lens makes
  ///   a door lean out of the picture — what the user called distortion —
  ///   and a long one keeps it upright while still being a perspective.
  static const Camera presentation = Camera(
    yawDegrees: 28,
    pitchDegrees: 10,
    distanceInSpans: 5,
  );

  /// How much of the viewport's shorter side one [viewSpan] of the model
  /// covers at zoom 1 — the painter's scale, and what [framing] fits by.
  static const double spanShare = 0.92;

  /// How much of the viewport a framed model fills, in whichever direction
  /// is tighter: enough to see it whole with room round it, and the handle
  /// clear of the edge.
  static const double framedShare = 0.86;

  Camera copyWith({
    double? yawDegrees,
    double? pitchDegrees,
    double? distanceInSpans,
    double? zoom,
    Vec3? target,
    Projection? projection,
  }) =>
      Camera(
        yawDegrees: yawDegrees ?? this.yawDegrees,
        pitchDegrees: pitchDegrees ?? this.pitchDegrees,
        distanceInSpans: distanceInSpans ?? this.distanceInSpans,
        zoom: zoom ?? this.zoom,
        target: target ?? this.target,
        projection: projection ?? this.projection,
      );

  /// Swings the view, keeping everything else.
  ///
  /// Pitch stops just short of straight up and straight down, where the
  /// horizon would flip over and the model would appear to spin.
  Camera orbited(double byYaw, double byPitch) => copyWith(
        yawDegrees: _wrap(yawDegrees + byYaw),
        pitchDegrees: (pitchDegrees + byPitch).clamp(-89.0, 89.0),
      );

  /// Moves what the view is centred on, by a distance in millimetres across
  /// and down the screen.
  ///
  /// The move is worked out in the model's own space, so the view stays on
  /// the same part of the model when it is next orbited.
  Camera pannedBy(double acrossMm, double downMm) =>
      copyWith(target: target - screenRight * acrossMm - screenDown * downMm);

  Camera zoomedBy(double factor) =>
      copyWith(zoom: (zoom * factor).clamp(0.05, 60.0));

  /// Zooms by [factor] towards a point [acrossMm] right of and [downMm]
  /// below the middle of the view, in millimetres of model as the view is
  /// now — so what is under the pointer stays under it, as zooming does in
  /// any modelling program, rather than sliding away to the middle.
  Camera zoomedToward(
    double factor, {
    required double acrossMm,
    required double downMm,
  }) {
    final zoomed = zoomedBy(factor);
    // What the zoom actually was, once held to its limits.
    final by = zoomed.zoom / zoom;
    if ((by - 1).abs() < 1e-12) return zoomed;
    final keep = -(by - 1) / by;
    return zoomed.pannedBy(acrossMm * keep, downMm * keep);
  }

  /// This camera framing [mesh] in a viewport [width] by [height] pixels:
  /// centred on the model as it is seen from here, and as close as lets it
  /// fill [fill] of the view in whichever direction is tighter.
  ///
  /// **Only where it points and how close it is change** — its target and
  /// its zoom. Where it looks from and how it projects are the user's and
  /// are kept, so framing a model seen from the side frames it from the
  /// side. It is fitted to the viewport's own shape rather than to a square:
  /// a door on a phone held upright fills the height it has, and a wide
  /// window on a laptop the width.
  ///
  /// The model's own geometry is only read.
  ///
  /// [top] and [bottom] are bands of the view, in pixels, that controls lie
  /// over: the model is fitted between them and centred there, so nothing
  /// the user needs is under a button.
  Camera framing(
    Mesh mesh, {
    required double width,
    required double height,
    double top = 0,
    double bottom = 0,
    double fill = framedShare,
  }) {
    final free = height - top - bottom;
    if (mesh.isEmpty || width <= 0 || free <= 0) return this;
    final base = math.min(width, height) * spanShare / viewSpan(mesh);
    var camera = this;
    // Centring moves the eye with the target, so in perspective what is
    // seen shifts a little as it is centred: a few rounds settle it.
    for (var round = 0; round < 4; round++) {
      final seen = camera.copyWith(zoom: 1).boundsOf(mesh);
      if (seen == null) return camera;
      final (left, high, right, low) = seen;
      final wide = math.max(right - left, 1e-9);
      final tall = math.max(low - high, 1e-9);
      final zoom = math
          .min(fill * width / (wide * base), fill * free / (tall * base))
          .clamp(0.05, 60.0);
      // The middle of what is seen, brought to the middle of the room the
      // controls leave — in millimetres of model, at the new zoom.
      final lower = (top - bottom) / 2 / (base * zoom);
      camera = camera
          .pannedBy(-(left + right) / 2, lower - (high + low) / 2)
          .copyWith(zoom: zoom);
    }
    return camera;
  }

  /// Takes a named view and keeps the zoom, the pan and the projection.
  Camera lookingFrom(Camera view) => view.copyWith(
        zoom: zoom,
        target: target,
        projection: projection,
        distanceInSpans: distanceInSpans,
      );

  Camera reset() => copyWith(zoom: 1, target: Vec3.zero);

  /// The direction that is to the right on screen, in the model's space.
  Vec3 get screenRight {
    final yaw = yawDegrees * math.pi / 180;
    return Vec3(math.cos(yaw), 0, math.sin(yaw));
  }

  /// The direction that is down the screen, in the model's space.
  Vec3 get screenDown {
    final yaw = yawDegrees * math.pi / 180;
    final pitch = pitchDegrees * math.pi / 180;
    return Vec3(
      -math.sin(yaw) * math.sin(pitch),
      math.cos(pitch),
      math.cos(yaw) * math.sin(pitch),
    );
  }

  /// How [mesh]'s space is turned into the eye's, from here: the one
  /// transform every projection uses — the model's faces and the floor it
  /// stands on — so the two cannot be seen from two different places.
  EyeSpace eyeSpaceFor(Mesh mesh) => eyeSpaceOf(
    centre: mesh.centre,
    span: math.max(mesh.span, 1).toDouble(),
  );

  /// The same for anything [span] across about [centre].
  EyeSpace eyeSpaceOf({required Vec3 centre, required double span}) {
    final yaw = yawDegrees * math.pi / 180;
    final pitch = pitchDegrees * math.pi / 180;
    return EyeSpace._(
      centre: centre + target,
      span: span,
      eyeDistance: span * distanceInSpans,
      zoom: zoom,
      projection: projection,
      cosYaw: math.cos(yaw),
      sinYaw: math.sin(yaw),
      cosPitch: math.cos(pitch),
      sinPitch: math.sin(pitch),
    );
  }

  /// Every face of [mesh], projected, and sorted so the far ones are painted
  /// first.
  ///
  /// The sort is on the projected depth, not on the depth a face has in the
  /// model, because turning the model changes which jamb is the near one.
  /// Sorting on the wrong one is what makes a turned frame look inside out.
  ///
  /// [from] is the space to see it in where it is not the mesh's own: the
  /// model's reflection is seen from where the model is.
  List<ProjectedFacet> project(Mesh mesh, {Vec3? lightFrom, EyeSpace? from}) {
    if (mesh.isEmpty) return const [];

    final space = from ?? eyeSpaceFor(mesh);
    final span = space.span;
    final eyeDistance = space.eyeDistance;

    // Light from over the viewer's left shoulder, which is where a window is
    // usually photographed from.
    final light = (lightFrom ?? const Vec3(-0.45, -0.7, 1)).normalised;

    final toEye = space.toEye;

    // Up in the model is towards -y; turned as everything else is.
    final skyward = space.turn(const Vec3(0, -1, 0)).normalised;

    final onScreen = space.onScreen;

    // The key light, in the eye's space: the one `Shading.of` lights by,
    // so a shadow falls where that light says it does.
    final key = Environment.keyLight.normalised;

    final projected = <_Seen>[];
    for (final facet in mesh.facets) {
      if (facet.corners.length < 3) continue;

      final corners = <Vec2>[];
      final inEye = <Vec3>[];
      var depthSum = 0.0;
      var behind = false;
      for (final corner in facet.corners) {
        final eye = toEye(corner);
        inEye.add(eye);
        final away = eyeDistance - eye.z;
        if (projection == Projection.perspective && away <= span * 0.02) {
          behind = true;
          break;
        }
        final scale = projection == Projection.perspective
            ? eyeDistance / away
            : 1.0;
        corners.add(Vec2(eye.x * scale * zoom, eye.y * scale * zoom));
        depthSum += away;
      }
      if (behind || corners.length < 3) continue;

      // The normal has to be turned too, or the shading stays put while the
      // model moves.
      final turned = space.turn(facet.normal);
      final facing = turned.normalised;

      // Light either side: a face turned away from the viewer is the inside
      // of the reveal, and it is lit, not black.
      final lambert = facing.dot(light).abs();
      final shade = (0.32 + 0.68 * lambert).clamp(0.0, 1.0);

      final normals = facet.normals.length == facet.corners.length
          ? [
              for (final n in facet.normals)
                space.turn(n).normalised,
            ]
          : const <Vec3>[];

      // Its shadow on the face it is fixed to: every corner carried along
      // the light onto that plane. Only where the light falls on the plane
      // from the side the piece is on — otherwise the plane is in its own
      // shade and nothing is cast on it.
      List<Vec2>? shadow;
      var shadowFacing = 0.0;
      var shadowReach = 0.0;
      Vec3? shadowNormal;
      double? level;
      var seenFromAbove = true;
      if (facet.mountAt case final at?) {
        final o = toEye(at);
        final n = space.turn(facet.mountNormal!).normalised;
        level = at.dot(facet.mountNormal!);
        seenFromAbove = projection == Projection.perspective
            ? n.dot(Vec3(0, 0, eyeDistance) - o) > 0
            : n.z > 0;
        final towards = key.dot(n);
        if (towards > 0.05) {
          final cast = <Vec2>[];
          var reach = 0.0;
          for (final p in inEye) {
            final run = math.max(0.0, (p - o).dot(n)) / towards;
            final on = onScreen(p - key * run);
            if (on == null) break;
            cast.add(on);
            reach += run / inEye.length;
          }
          if (cast.length == inEye.length) {
            shadow = cast;
            shadowFacing = towards;
            shadowReach = reach;
            shadowNormal = n;
          }
        }
      }

      projected.add(_Seen(
        ProjectedFacet(
          corners: corners,
          depth: depthSum / corners.length,
          light: shade,
          normal: facing,
          source: facet,
          eyeCorners: inEye,
          viewer: projection == Projection.perspective
              ? Vec3(0, 0, eyeDistance)
              : null,
          skyward: skyward,
          cornerNormals: normals,
          shadow: shadow,
          shadowFacing: shadowFacing,
          shadowReach: shadowReach,
          shadowNormal: shadowNormal,
        ),
        inEye,
        level: level,
        seenFromAbove: seenFromAbove,
      ));
    }

    // The far side of a solid is hidden behind its near side, so it settles
    // nothing: only what is seen has to be told what it is in front of.
    final far = <ProjectedFacet>[];
    final seen = <_Seen>[];
    for (final face in projected) {
      if (face.facet.isFarSide) {
        far.add(face.facet);
      } else {
        seen.add(face);
      }
    }
    final eye =
        projection == Projection.perspective ? Vec3(0, 0, eyeDistance) : null;
    seen.sort((a, b) => b.facet.depth.compareTo(a.facet.depth));
    _ironmongeryWhereItIs(seen, eye);
    final near = _glassBehindWhatIsInFront(seen, eye);
    far.sort((a, b) => b.depth.compareTo(a.depth));
    final all = <ProjectedFacet>[];
    var next = 0;
    for (final face in near) {
      while (next < far.length && far[next].depth >= face.depth) {
        all.add(far[next++]);
      }
      all.add(face);
    }
    return all..addAll(far.skip(next));
  }

  /// The painted order, each sheet of glass told what it lies behind.
  ///
  /// Glass is a large flat face set back in a rebate behind the stiles and
  /// rails round it, and its average depth says little about what it is in
  /// front of: seen from a little above, a tall pane's middle is nearer the
  /// eye than the middle of the full-height stile beside it, and by depth
  /// alone the strip of glass running into the rebate was painted over the
  /// stile. A sheet is flat, and so is its edge, so its own plane settles
  /// it exactly: a face painted before it that lies wholly on the eye's side
  /// of that plane is in front of it wherever the two overlap, and the glass
  /// is kept off it. The dark seal round a unit's edge lies in the same
  /// rebate and is settled the same way: by depth alone it was painted down
  /// the side of a mullion that runs on past the light it closes.
  static List<ProjectedFacet> _glassBehindWhatIsInFront(
    List<_Seen> order,
    Vec3? eye,
  ) {
    final out = [for (final seen in order) seen.facet];
    for (var i = 0; i < order.length; i++) {
      final sheet = order[i];
      final source = sheet.facet.source;
      if (!source.surface.isTransparent && source.role != FacetRole.glazing) {
        continue;
      }
      final hiders = <List<Vec2>>[];
      for (var j = 0; j < i; j++) {
        final face = order[j];
        if (!sheet.box.overlaps(face.box)) continue;
        if (sheet.sideOf(face.eye, eye) == _Side.inFront) {
          hiders.add(face.facet.corners);
        }
      }
      if (hiders.isNotEmpty) out[i] = sheet.facet._hiddenBy(hiders);
    }
    return out;
  }

  /// Puts each piece of ironmongery where it actually is in the painting
  /// order: behind every face it is behind, in front of every face it is in
  /// front of.
  ///
  /// Sorting on each face's average distance is the painter's algorithm,
  /// and it is wrong exactly where a small thing sits against a long one. A
  /// door's hinges are round the back of the leaf, and a stile's face runs
  /// the height of the door, so its average distance is that of its middle:
  /// a hinge near the foot came out nearer than the stile it was behind and
  /// was painted over it, and hinges the drawing says cannot be seen from
  /// outside were on the front of the model.
  ///
  /// A plane settles it rather than an average. A piece lying wholly on the
  /// far side of a face's plane, from where the eye is, cannot be in front
  /// of that face, so it is painted first; wholly on the near side, it is
  /// painted after. Only faces that overlap the piece on the screen are
  /// asked, because nothing else can hide it or be hidden by it. Where the
  /// two cannot both be met the order is left as the sort had it.
  ///
  /// [eye] is the eye in eye space for a perspective view, and null for a
  /// parallel one, whose eye is infinitely far along +z.
  static void _ironmongeryWhereItIs(List<_Seen> order, Vec3? eye) {
    // A piece built on both faces of the leaf is two pieces here: taken
    // together they are neither in front of nor behind anything. Each is
    // gathered once and known by its number, never by a name made up again
    // for every face and every piece — which, a hundred thousand names a
    // frame, was most of what turning the model cost.
    final pieces = <(String, String?), List<_Seen>>{};
    for (final seen in order) {
      if (seen.facet.source.role != FacetRole.hardware) continue;
      final key = (seen.facet.elementId, seen.facet.source.part);
      (pieces[key] ??= []).add(seen);
    }

    var number = 0;
    for (var members in pieces.values) {
      number++;
      for (final member in members) {
        member.piece = number;
      }
      // **What stands on a plate is in front of the plate**, seen from the
      // side it stands out towards — a rose, a lever, a knuckle — however
      // the depths of their middles happen to compare. A rose's far side is
      // deeper than the middle of the long plate it stands on, and painted
      // by depth alone the plate went over it. So a piece is painted plate
      // first and what stands on it after — or, seen from behind, the other
      // way round — and by depth within each.
      if (members.every((m) => m.level != null)) {
        final upward = members.first.seenFromAbove;
        final ranked = [for (var k = 0; k < members.length; k++) k];
        final before = members;
        ranked.sort((a, b) {
          final byLevel = before[a].level!.compareTo(before[b].level!);
          if (byLevel != 0) return upward ? byLevel : -byLevel;
          return a.compareTo(b);
        });
        members = [for (final k in ranked) before[k]];
      }
      final mine = number;
      _placeByPlanes(order, members, (s) => s.piece == mine, eye);
    }
  }

  /// Puts [members] — one piece, in the order given — where it breaks the
  /// fewest of the planes it must be in front of or behind, as near as that
  /// allows to where the sort put it.
  static void _placeByPlanes(
    List<_Seen> order,
    List<_Seen> members,
    bool Function(_Seen) isMember,
    Vec3? eye,
  ) {
    final others = [
      for (final seen in order)
        if (!isMember(seen)) seen,
    ];
    // Where the piece sits among the rest, before anything is decided.
    final at = order.indexOf(members.first);
    var place = 0;
    for (var i = 0; i < at; i++) {
      if (!isMember(order[i])) place++;
    }

    final bounds = _Box.around(members);
    final corners = [for (final m in members) ...m.eye];
    // Faces the piece is wholly behind or in front of — which it must be
    // painted before or after — and faces whose plane only nicks the edge
    // of it, which it should be.
    final mustPrecede = <int>[], mustFollow = <int>[];
    final shouldPrecede = <int>[], shouldFollow = <int>[];
    for (var i = 0; i < others.length; i++) {
      final face = others[i];
      // Only a face the piece actually meets on the screen can hide it or
      // be hidden by it. Boxes are the quick answer; a long, thin face —
      // a sill's sightline running the width of the frame — has a box
      // far bigger than itself, and a constraint from a face the piece
      // never touches can only get in the way of the ones that matter.
      if (!bounds.overlaps(face.box) || !face.meets(members)) continue;
      switch (face.sideOf(corners, eye)) {
        case _Side.behind:
          mustPrecede.add(i);
        case _Side.inFront:
          mustFollow.add(i);
        case _Side.across:
          // A hinge's knuckle stands proud of the face it is screwed to,
          // so the plane of the stile it hangs on runs through the edge
          // of it. Mostly behind that plane is behind it.
          switch (face.leaningOf(corners, eye)) {
            case _Side.behind:
              shouldPrecede.add(i);
            case _Side.inFront:
              shouldFollow.add(i);
            case _Side.across:
              break;
          }
      }
    }

    // Where it breaks the fewest of what it must do, then the fewest of
    // what it should, as near as that allows to where the sort put it.
    // Where nothing disagrees this is the one place everything is met.
    // Counted in one sweep: moving the piece past a face breaks that face's
    // "precede" and mends its "follow".
    if (mustPrecede.isNotEmpty ||
        mustFollow.isNotEmpty ||
        shouldPrecede.isNotEmpty ||
        shouldFollow.isNotEmpty) {
      final n = others.length;
      final mustP = List<bool>.filled(n, false);
      final mustF = List<bool>.filled(n, false);
      final shouldP = List<bool>.filled(n, false);
      final shouldF = List<bool>.filled(n, false);
      for (final i in mustPrecede) {
        mustP[i] = true;
      }
      for (final i in mustFollow) {
        mustF[i] = true;
      }
      for (final i in shouldPrecede) {
        shouldP[i] = true;
      }
      for (final i in shouldFollow) {
        shouldF[i] = true;
      }
      var must = mustFollow.length, should = shouldFollow.length;
      var best = place;
      var bestCost = double.infinity;
      for (var at = 0; at <= n; at++) {
        final cost = must * 1000.0 + should;
        if (cost < bestCost ||
            (cost == bestCost && (at - place).abs() < (best - place).abs())) {
          best = at;
          bestCost = cost;
        }
        if (at == n) break;
        if (mustP[at]) must++;
        if (mustF[at]) must--;
        if (shouldP[at]) should++;
        if (shouldF[at]) should--;
      }
      place = best;
    }

    order
      ..clear()
      ..addAll(others)
      ..insertAll(place, members);
  }

  /// How many view units across the model is, looked at from any angle.
  ///
  /// Taken from the model's own diagonal rather than from what happens to be
  /// on screen, so the view does not quietly rescale itself every time it is
  /// orbited — which would make zooming and panning impossible.
  ///
  /// Deliberately independent of [zoom]. The zoom is already in the
  /// projected coordinates; putting it here too would divide it straight
  /// back out again and the zoom would do nothing at all.
  static double viewSpan(Mesh mesh) => math.max(mesh.span, 1);

  /// The zoom that makes the model fill [fraction] of the view from where it
  /// is being looked at now.
  ///
  /// Worked out from this view in particular, because a window seen from the
  /// side is seventy millimetres deep and would otherwise be a sliver.
  double zoomToFit(Mesh mesh, {double fraction = 0.9}) {
    final seen = copyWith(zoom: 1).boundsOf(mesh);
    if (seen == null) return zoom;
    final (left, top, right, bottom) = seen;
    final extent = math.max(right - left, bottom - top);
    if (extent <= 0) return zoom;
    return (viewSpan(mesh) / extent * fraction / spanShare).clamp(0.05, 60.0);
  }

  /// How far [mesh] reaches on the screen from here, in view units: left,
  /// top, right, bottom — and null where none of it is seen. The corners and
  /// nothing more, so fitting a model to a view does not light, order or
  /// shade it first.
  (double, double, double, double)? boundsOf(Mesh mesh) {
    if (mesh.isEmpty) return null;
    final space = eyeSpaceFor(mesh);
    var left = double.infinity, right = -double.infinity;
    var top = double.infinity, bottom = -double.infinity;
    for (final facet in mesh.facets) {
      for (final corner in facet.corners) {
        final at = space.place(corner);
        if (at == null) continue;
        left = math.min(left, at.x);
        right = math.max(right, at.x);
        top = math.min(top, at.y);
        bottom = math.max(bottom, at.y);
      }
    }
    return left.isFinite ? (left, top, right, bottom) : null;
  }

  static double _wrap(double degrees) {
    var value = degrees % 360;
    if (value > 180) value -= 360;
    if (value < -180) value += 360;
    return value;
  }
}

/// A projected face with its corners still in eye space, for the one
/// question an average depth cannot answer: which side of it something is.
/// The model's space as the eye has it: x across, y down the screen, z
/// towards the viewer, with the eye [eyeDistance] out along z for a
/// perspective and infinitely far for a parallel view.
class EyeSpace {
  /// The point the view turns about, in the model's space.
  final Vec3 centre;

  /// The model's size corner to corner, in millimetres.
  final double span;
  final double eyeDistance;
  final double zoom;
  final Projection projection;
  final double cosYaw, sinYaw, cosPitch, sinPitch;

  const EyeSpace._({
    required this.centre,
    required this.span,
    required this.eyeDistance,
    required this.zoom,
    required this.projection,
    required this.cosYaw,
    required this.sinYaw,
    required this.cosPitch,
    required this.sinPitch,
  });

  bool get isPerspective => projection == Projection.perspective;

  /// A point of the model, in the eye's space.
  Vec3 toEye(Vec3 point) {
    final p = point - centre;
    final x = p.x * cosYaw + p.z * sinYaw;
    final z = -p.x * sinYaw + p.z * cosYaw;
    // The model's y runs down, so rising over it (a positive pitch) turns
    // what is further down away from the eye and what is up towards it.
    final y = p.y * cosPitch + z * sinPitch;
    final zz = -p.y * sinPitch + z * cosPitch;
    return Vec3(x, y, zz);
  }

  /// A direction in the model's space, turned into the eye's.
  Vec3 turn(Vec3 d) {
    final z = -d.x * sinYaw + d.z * cosYaw;
    return Vec3(
      d.x * cosYaw + d.z * sinYaw,
      d.y * cosPitch + z * sinPitch,
      -d.y * sinPitch + z * cosPitch,
    );
  }

  /// A direction in the eye's space, turned back into the model's.
  Vec3 turnBack(Vec3 d) {
    final y = d.y * cosPitch - d.z * sinPitch;
    final z = d.y * sinPitch + d.z * cosPitch;
    return Vec3(d.x * cosYaw - z * sinYaw, y, d.x * sinYaw + z * cosYaw);
  }

  /// Where the eye is in the model's space; null for a parallel view.
  Vec3? get eye =>
      isPerspective ? centre + turnBack(Vec3(0, 0, eyeDistance)) : null;

  /// Which way the eye looks at [point], in the model's space.
  Vec3 lookingAt(Vec3 point) => switch (eye) {
    final at? => (point - at).normalised,
    null => turnBack(const Vec3(0, 0, -1)),
  };

  /// Where a point in the eye's space lands, in view units; null for one
  /// too near the eye, or behind it, to be seen.
  Vec2? onScreen(Vec3 eye) {
    final away = eyeDistance - eye.z;
    if (isPerspective && away <= span * 0.02) return null;
    final scale = isPerspective ? eyeDistance / away : 1.0;
    return Vec2(eye.x * scale * zoom, eye.y * scale * zoom);
  }

  /// Where a point of the model lands, in view units.
  Vec2? place(Vec3 point) => onScreen(toEye(point));
}

class _Seen {
  final ProjectedFacet facet;
  final List<Vec3> eye;
  final _Box box;

  /// For a piece of ironmongery, how far out along its face the plane it
  /// casts its shadow on stands: the leaf's face for a plate, the plate's
  /// top for what stands on it.
  final double? level;

  /// Whether the eye is on the side of that plane the piece stands out
  /// towards.
  final bool seenFromAbove;

  /// Which piece of ironmongery this face is part of; 0 for none.
  int piece = 0;

  _Seen(this.facet, this.eye, {this.level, this.seenFromAbove = true})
      : box = _Box.of(facet.corners);

  /// Where [points] lie against this face's plane, as seen [from] the eye —
  /// null for a parallel view, looking along -z.
  _Side sideOf(List<Vec3> points, Vec3? from) {
    if (eye.length < 3) return _Side.across;
    final normal = (eye[1] - eye[0]).cross(eye[2] - eye[0]);
    final size = normal.length;
    if (size == 0) return _Side.across;
    final n = normal * (1 / size);
    // Which way the eye is from the plane. Edge on, the plane hides
    // nothing and nothing hides it.
    final toEye = from == null ? n.z : n.dot(from - eye[0]);
    if (toEye.abs() < _onIt) return _Side.across;
    final facing = toEye > 0 ? 1.0 : -1.0;

    var allBehind = true;
    var allInFront = true;
    for (final p in points) {
      final d = n.dot(p - eye[0]) * facing;
      if (d > -_onIt) allBehind = false;
      if (d < _onIt) allInFront = false;
      if (!allBehind && !allInFront) return _Side.across;
    }
    return allBehind ? _Side.behind : _Side.inFront;
  }

  /// Which side of this face's plane nearly all of [points] are on, or
  /// [_Side.across] when the plane truly divides them.
  _Side leaningOf(List<Vec3> points, Vec3? from) {
    if (eye.length < 3) return _Side.across;
    final normal = (eye[1] - eye[0]).cross(eye[2] - eye[0]);
    final size = normal.length;
    if (size == 0) return _Side.across;
    final n = normal * (1 / size);
    final toEye = from == null ? n.z : n.dot(from - eye[0]);
    if (toEye.abs() < _onIt) return _Side.across;
    final facing = toEye > 0 ? 1.0 : -1.0;
    var behind = 0, inFront = 0;
    for (final p in points) {
      final d = n.dot(p - eye[0]) * facing;
      if (d < -_onIt) behind++;
      if (d > _onIt) inFront++;
    }
    final decided = behind + inFront;
    if (decided == 0) return _Side.across;
    if (behind >= decided * _mostly) return _Side.behind;
    if (inFront >= decided * _mostly) return _Side.inFront;
    return _Side.across;
  }

  /// How much of a piece must be on one side of a plane to lean that way.
  static const _mostly = 0.8;

  /// Whether this face and any of [piece] overlap on the screen: an edge of
  /// one crossing an edge of the other, or a corner of one inside the other.
  bool meets(List<_Seen> piece) {
    final mine = facet.corners;
    for (final part in piece) {
      if (!part.box.overlaps(box)) continue;
      final theirs = part.facet.corners;
      if (_inside(theirs.first, mine) || _inside(mine.first, theirs)) {
        return true;
      }
      for (var i = 0; i < mine.length; i++) {
        final a = mine[i], b = mine[(i + 1) % mine.length];
        for (var j = 0; j < theirs.length; j++) {
          if (_cross(a, b, theirs[j], theirs[(j + 1) % theirs.length])) {
            return true;
          }
        }
      }
    }
    return false;
  }

  /// Whether segment [a]–[b] crosses segment [c]–[d].
  static bool _cross(Vec2 a, Vec2 b, Vec2 c, Vec2 d) {
    double turn(Vec2 o, Vec2 p, Vec2 q) =>
        (p.x - o.x) * (q.y - o.y) - (p.y - o.y) * (q.x - o.x);
    final d1 = turn(c, d, a), d2 = turn(c, d, b);
    final d3 = turn(a, b, c), d4 = turn(a, b, d);
    return ((d1 > 0) != (d2 > 0)) && ((d3 > 0) != (d4 > 0));
  }

  /// Whether [point] is inside [polygon], strictly.
  static bool _inside(Vec2 point, List<Vec2> polygon) {
    var inside = false;
    for (var i = 0; i < polygon.length; i++) {
      final a = polygon[i], b = polygon[(i + 1) % polygon.length];
      if ((a.y > point.y) != (b.y > point.y) &&
          point.x < a.x + (point.y - a.y) / (b.y - a.y) * (b.x - a.x)) {
        inside = !inside;
      }
    }
    return inside;
  }

  /// A hundredth of a millimetre: a point closer than this to a plane is on
  /// it, not either side of it.
  static const _onIt = 0.01;
}

enum _Side { behind, inFront, across }

/// A face's extent on the screen.
class _Box {
  final double left, top, right, bottom;
  const _Box(this.left, this.top, this.right, this.bottom);

  factory _Box.of(List<Vec2> corners) {
    var l = double.infinity, t = double.infinity;
    var r = -double.infinity, b = -double.infinity;
    for (final c in corners) {
      l = math.min(l, c.x);
      r = math.max(r, c.x);
      t = math.min(t, c.y);
      b = math.max(b, c.y);
    }
    return _Box(l, t, r, b);
  }

  factory _Box.around(List<_Seen> faces) {
    var l = double.infinity, t = double.infinity;
    var r = -double.infinity, b = -double.infinity;
    for (final f in faces) {
      l = math.min(l, f.box.left);
      r = math.max(r, f.box.right);
      t = math.min(t, f.box.top);
      b = math.max(b, f.box.bottom);
    }
    return _Box(l, t, r, b);
  }

  bool overlaps(_Box o) =>
      left < o.right && o.left < right && top < o.bottom && o.top < bottom;
}
