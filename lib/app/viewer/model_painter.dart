import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../domain/geometry/vec2.dart';
import '../../domain/solid/camera.dart';
import '../../domain/solid/mesh.dart';
import '../../domain/solid/shading.dart';
import '../../domain/solid/studio.dart';
import '../canvas/cad_style.dart';
import '../theme/app_theme.dart';
import 'view_mode.dart';

/// Paints the projected model, far faces first.
///
/// The scale is fixed by the model and the zoom, not by what happens to be
/// on screen. A painter that refits every frame cancels out panning and
/// zooming, and makes the model feel like a picture being resized rather
/// than an object being looked at.
class ModelPainter extends CustomPainter {
  final List<ProjectedFacet> faces;
  final Size size;
  final String? selectedId;

  /// Everything else outlined with the selection.
  ///
  /// An opening is one thing made of several: its sash, the bars drawn in
  /// it, the panes those bars make, its hinges and its handle. Picking it
  /// picks all of that, so all of it is outlined — otherwise the model shows
  /// a sash ring lit up with its own glass and its own panel dark inside it,
  /// which says the opposite of what the design means. The set comes from
  /// the design's own hierarchy; nothing here works out what belongs to what.
  final Set<String> highlighted;

  /// How the model is shown. Every mode paints these same [faces]: a mode
  /// chooses how, never what.
  final ViewMode mode;
  final bool groundPlane;

  /// The overall sizes written on the model in [ViewMode.technical], each
  /// from the design's own figures and placed where the camera puts its
  /// edge. Nothing in any other mode.
  final List<ModelDimension> dimensions;

  /// The floor the model stands on, as the eye sees it — its grid and its
  /// shadow. Null where there is none to show: seen from beneath, or not
  /// asked for.
  final ProjectedFloor? floor;

  /// The colours of the appearance in effect — for what the application
  /// draws over the model, the outline of what is picked. The model itself
  /// is shown in the [studio], never in these.
  final Palette palette;

  /// View units across the model. Fixed by the model, not by the zoom and
  /// not by what happens to be on screen.
  final double viewSpan;

  /// Whether the model is on the move — being turned under a finger, or a
  /// leaf on its way open — and this picture is one of many a second. The
  /// same faces at the same places in the same colours; what is left out is
  /// what cannot be seen in a thirtieth of a second and costs the most: the
  /// soft shadow under each handle, and the finest shading across a lever.
  /// The moment it stops it is painted whole.
  final bool moving;

  /// How much of the floor's shadow is there, 0 to 1: a design being put
  /// together casts none until it is.
  final double shade;

  /// Whether [dimensions] are written in a mode other than technical, as
  /// the welcome page does and the 3D view does not.
  final bool sized;

  /// The studio to show the model in where it is not the appearance's own,
  /// and the ink its sizes are written in: the welcome page's, which is a
  /// page of the application. The 3D view gives neither.
  final Studio? setting;
  final Color? measuring;

  /// Whether the studio is painted behind the model. Not where the model
  /// stands in the user's own photograph of the place it is for.
  final bool backdrop;

  const ModelPainter({
    required this.faces,
    required this.size,
    required this.viewSpan,
    required this.mode,
    this.groundPlane = true,
    this.dimensions = const [],
    this.floor,
    this.selectedId,
    this.highlighted = const {},
    this.palette = Palette.light,
    this.moving = false,
    this.shade = 1,
    this.sized = false,
    this.setting,
    this.measuring,
    this.backdrop = true,
    this.outlineOnly = false,
  });

  /// Whether only the outline of what is picked is painted: over the
  /// graphics chip's picture of the model, which has everything else.
  final bool outlineOnly;

  /// Pixels per view unit.
  double get _scale {
    final fit = math.min(size.width, size.height);
    if (viewSpan <= 0 || fit <= 0) return 1;
    return fit * Camera.spanShare / viewSpan;
  }

  Offset get _centre => Offset(size.width / 2, size.height / 2);

  /// Where [at], as the camera projects it, is on the view.
  Offset place(Vec2 at) => _place(at);

  Offset _place(Vec2 at) =>
      Offset(_centre.dx + at.x * _scale, _centre.dy + at.y * _scale);

  Path _pathOf(ProjectedFacet face) {
    final path = Path();
    final first = _place(face.corners.first);
    path.moveTo(first.dx, first.dy);
    for (final corner in face.corners.skip(1)) {
      final at = _place(corner);
      path.lineTo(at.dx, at.dy);
    }
    path.close();
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (outlineOnly) {
      final picked = _outsideOf(faces, {...highlighted, ?selectedId});
      for (final MapEntry(key: i, value: outside) in picked.entries) {
        _picked(canvas, _pathOf(faces[i]), faces[i], outside);
      }
      return;
    }
    if (backdrop) _backdrop(canvas, size);
    if (faces.isEmpty) return;
    if (mode.drawsFloor && groundPlane && floor != null) {
      _floor(canvas, floor!);
    }

    final lit = {...highlighted, ?selectedId};
    // Each piece of ironmongery's shadow, gathered by what it falls on —
    // the leaf, for a plate; the plate, for what stands on it — and laid
    // down just before the first of what casts it is painted: after what it
    // falls on, and under what casts it.
    final shadows = <String, List<ProjectedFacet>>{};
    final known = <ProjectedFacet, Rect>{};
    if (mode.castsShadows && !moving) {
      for (final face in faces) {
        if (face.shadow != null) {
          (shadows[_castOnto(face)] ??= []).add(face);
        }
      }
    }
    final light = _Falloff.over(this);
    final solids = _Solids(canvas);
    final creases = mode.isTechnical ? _creasesOf(faces) : null;
    final picked = lit.isEmpty
        ? const <int, List<bool>>{}
        : _outsideOf(faces, lit);
    // The far side of a solid is hidden behind its near side, so it is laid
    // down first and flat, in the part's own colour: a backing, so where two
    // thin faces meet the hair between them shows the part and not the
    // floor. A handle's hundreds need none — it stands on a leaf.
    if (mode.drawsFaces) {
      for (final face in faces) {
        if (!face.isFarSide || face.source.role == FacetRole.hardware) {
          continue;
        }
        canvas.drawPath(
          _pathOf(face),
          creases == null
              ? light.paint(shadeOf(face).colour)
              : (Paint()..color = _tone(face)),
        );
      }
    }
    for (var i = 0; i < faces.length; i++) {
      final face = faces[i];
      if (face.shadow != null && !face.isFarSide) {
        if (shadows.remove(_castOnto(face)) case final cast?) {
          solids.lay();
          _shadow(canvas, cast, faces.sublist(0, i), known);
        }
      }
      if (mode.drawsFaces && face.isFarSide) continue;
      // What is shaded across — a panel, a lever, a plate — is gathered and
      // laid down together, and everything gathered goes down before
      // anything painted after it.
      if (mode.drawsFaces &&
          creases == null &&
          !mode.drawsEdges &&
          picked[i] == null &&
          !face.source.surface.isTransparent &&
          (_setIn(face) || _isSmooth(face) || _mirrors(face))) {
        _shadedAcross(solids, face, light);
        continue;
      }
      solids.lay();
      final path = _pathOf(face);
      // A sheet of glass is kept off what lies in front of it, whatever
      // order the sort gave the two (see `ProjectedFacet.hiders`).
      final keptOff = mode.drawsFaces && face.hiders.isNotEmpty;
      if (keptOff) {
        // One clip for each face in front — the view with that face's
        // outline cut out, filled even-odd — and clips meet, so what is left
        // is the view with all of them cut out. No path difference: the
        // web's renderer does not take one the way the others do.
        canvas.save();
        for (final hider in face.hiders) {
          if (hider.length < 3) continue;
          canvas.clipPath(
            Path()
              ..fillType = PathFillType.evenOdd
              ..addRect(Offset.zero & size)
              ..addPolygon([for (final c in hider) _place(c)], true),
          );
        }
      }
      if (creases != null) {
        _drawn(canvas, path, face, creases[i]);
      } else {
        if (mode.drawsFaces) _face(canvas, path, face, solids, light);
        if (mode.drawsEdges && !_isSmooth(face)) _edges(canvas, path, face);
        if (mode == ViewMode.wireframe) _edges(canvas, path, face);
      }
      if (keptOff) canvas.restore();
      if (picked[i] case final outside?) _picked(canvas, path, face, outside);
    }
    solids.lay();
    if (mode.isTechnical || sized) {
      for (final dimension in dimensions) {
        _dimension(canvas, dimension);
      }
    }
  }

  /// The studio the model is shown in: light or dark as the application
  /// is, and neutral either way.
  Studio get studio => setting ?? Studio.of(dark: palette.isDark);

  /// A seamless sweep, lighter above, with no horizon drawn on it: nothing
  /// behind the model to look at but the model.
  void _backdrop(Canvas canvas, Size size) {
    if (mode.isTechnical) {
      canvas.drawRect(Offset.zero & size, Paint()..color = ink.sheet);
      return;
    }
    final all = Offset.zero & size;
    canvas.drawRect(
      all,
      Paint()
        ..shader = ui.Gradient.linear(Offset.zero, Offset(0, size.height), [
          Color(studio.backdropTop),
          Color(studio.backdropBottom),
        ]),
    );
    // A pool of light behind the model, and the corners falling away.
    final pool = Offset(size.width * 0.5, size.height * 0.42);
    final far = size.longestSide * 0.72;
    canvas.drawRect(
      all,
      Paint()
        ..shader = ui.Gradient.radial(
          pool,
          far,
          [
            Color(studio.glow).withValues(alpha: 0.95),
            Color(studio.glow).withValues(alpha: 0),
            Color(studio.corner).withValues(alpha: 0),
            Color(studio.corner).withValues(alpha: 0.75),
          ],
          const [0, 0.52, 0.55, 1],
        ),
    );
  }

  /// The floor the model stands on: its shadow, then its grid, all before
  /// the model, so neither can lie over any part of the design.
  ///
  /// The shadow is laid down point by point across the floor, as dark as
  /// `Floor` says the light it takes away is, and blended between them. The
  /// grid fades as the floor does, and as the floor turns edge on — where
  /// its lines would crowd into one — and its ten-centimetre lines only
  /// show where they are far enough apart to be told from each other.
  void _floor(Canvas canvas, ProjectedFloor floor) {
    _reflected(canvas, floor);
    final seen = _smoothstep(0.03, 0.25, floor.facing);
    final minorApart = _smoothstep(5, 12, floor.stepSeen * _scale);
    final ink = Color(studio.lines);
    for (final major in [false, true]) {
      final strength =
          seen * (major ? studio.majorLines : studio.minorLines * minorApart);
      if (strength <= 0.002) continue;
      // Gathered by how strongly each piece shows, a few steps of it, and
      // each step drawn at once.
      const steps = 12;
      final paths = List.generate(steps + 1, (_) => Path());
      for (final line in floor.lines) {
        if (line.major != major) continue;
        final from = _place(line.from), to = _place(line.to);
        paths[(line.weight * steps).round()]
          ..moveTo(from.dx, from.dy)
          ..lineTo(to.dx, to.dy);
      }
      for (var k = 1; k <= steps; k++) {
        canvas.drawPath(
          paths[k],
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = major ? 1.0 : 0.8
            ..color = ink.withValues(alpha: strength * k / steps),
        );
      }
    }

    if (!mode.castsShadows) return;
    final across = floor.columns;
    final rows = floor.rows;
    if (across < 2 || rows < 2) return;
    // Where the points stand changes with every view; how dark each is and
    // which three make a triangle do not, so those are made ready once for a
    // floor and kept while it is the one shown.
    final ready = identical(_shade?.of, floor.darkness)
        ? _shade!
        : _shade = _FloorShade.of(floor.darkness, across, rows);
    final places = Float32List(floor.points.length * 2);
    final scale = _scale, centre = _centre;
    for (var k = 0; k < floor.points.length; k++) {
      final at = floor.points[k];
      // A point too near the eye to be seen: the floor under the lens.
      if (at == null) return;
      places[2 * k] = centre.dx + at.x * scale;
      places[2 * k + 1] = centre.dy + at.y * scale;
    }
    if (ready.triangles.isEmpty || shade <= 0) return;
    if (shade < 1) {
      canvas.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, shade));
    }
    canvas.drawVertices(
      ui.Vertices.raw(
        ui.VertexMode.triangles,
        places,
        colors: ready.colours,
        indices: ready.triangles,
      ),
      BlendMode.dst,
      Paint(),
    );
    if (shade < 1) canvas.restore();
  }

  static _FloorShade? _shade;

  /// The model in the polished floor: its own faces, upside down beneath
  /// it, in their own colours under the same light, fading out below the
  /// foot. Laid down as one picture and faded as one, so nothing behind a
  /// part of it shows through that part.
  void _reflected(Canvas canvas, ProjectedFloor floor) {
    final faces = floor.reflection;
    final fade = floor.fade;
    if (faces.isEmpty || fade.length < 8 || fade.any((f) => f == null)) return;
    canvas.saveLayer(null, Paint());
    for (final face in faces) {
      if (face.isFarSide) continue;
      final glass = face.source.surface.isTransparent;
      final shaded = shadeOf(face);
      canvas.drawPath(
        _pathOf(face),
        Paint()
          ..color = glass
              ? Color(shaded.filter ?? shaded.colour).withValues(alpha: 0.12)
              : Color(shaded.colour),
      );
    }
    final whole = Color.fromRGBO(0, 0, 0, studio.polish);
    const gone = Color(0x00000000);
    canvas.drawVertices(
      ui.Vertices(
        ui.VertexMode.triangles,
        [for (final f in fade) _place(f!)],
        colors: [whole, whole, whole, whole, gone, gone, gone, gone],
        indices: const [
          0, 1, 2, 0, 2, 3, //
          3, 2, 4, 3, 4, 5,
          5, 4, 6, 5, 6, 7,
        ],
      ),
      BlendMode.dst,
      Paint()..blendMode = BlendMode.dstIn,
    );
    canvas.restore();
  }

  static double _smoothstep(double from, double to, double v) {
    final t = ((v - from) / (to - from)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  /// How [face] looks: its material under the light, from `Shading.of` —
  /// the one place that decides how glass, panel, frame, metal and rubber
  /// look. Nothing here chooses a colour.
  ///
  /// The light is the same in either appearance: the backdrop darkens with
  /// the app, the design's own finishes do not.
  ///
  /// [corner] shades the face as seen at that corner, along the eye's own
  /// ray to it; without it, the face is shaded as seen at its middle.
  Shaded shadeOf(
    ProjectedFacet face, {
    int? corner,
    Vec3? view,
    Vec3? normal,
    double occlusion = 0,
    double shadowed = 0,
  }) {
    final source = face.source;
    return Shading.of(
      surface: mode.usesFinishes
          ? source.surface
          : Shading.clay(source.surface),
      colour: mode.usesFinishes ? source.colour : _clay,
      normal: normal ?? face.normal,
      environment: Environment.daylight,
      side: source.isSide,
      view:
          view ??
          (corner == null ? _towardsEye(face) : face.towardsEyeFrom(corner)),
      skyward: face.skyward,
      occlusion: occlusion,
      shadowed: shadowed,
      glassFaces: source.glassFaces,
    );
  }

  /// The way to the eye from the middle of [face].
  static Vec3 _towardsEye(ProjectedFacet face) {
    final n = face.eyeCorners.length;
    if (n == 0) return const Vec3(0, 0, 1);
    var sum = Vec3.zero;
    for (var k = 0; k < n; k++) {
      sum = sum + face.towardsEyeFrom(k);
    }
    return sum.normalised;
  }

  /// Whether [face] is seen through — the face of a pane, not its thin side
  /// — and so is shaded at every corner rather than once.
  static bool _seenThrough(ProjectedFacet face) =>
      face.source.surface.isTransparent &&
      !face.source.isSide &&
      face.eyeCorners.length == face.corners.length &&
      face.corners.length >= 3;

  /// Whether [face] is a flat face of metal, turned to be seen: a surface
  /// whose look is what it reflects, and so shaded point by point.
  static bool _mirrors(ProjectedFacet face) =>
      face.source.surface.metallic >= 0.5 &&
      !face.source.isSide &&
      face.eyeCorners.length == face.corners.length &&
      face.corners.length >= 3;

  /// How finely a flat metal face is shaded: as finely as it is large on the
  /// screen, a point every [_smoothCell] pixels and never more than a pane
  /// has — a hinge leaf a few pixels across is shaded at its corners, a plate
  /// filling the view across a grid.
  int _mirrorGrid(ProjectedFacet face) {
    var left = double.infinity, top = double.infinity;
    var right = -double.infinity, bottom = -double.infinity;
    for (final c in face.corners) {
      final at = _place(c);
      left = math.min(left, at.dx);
      right = math.max(right, at.dx);
      top = math.min(top, at.dy);
      bottom = math.max(bottom, at.dy);
    }
    final span = math.max(right - left, bottom - top);
    return (span / _cell).ceil().clamp(1, _grid);
  }

  /// The one colour a monochrome view is in: the studio's grey.
  static const _clay = Studio.clay;

  /// A face, in the three layers `Shaded` describes: what it lets through
  /// multiplies what is behind it, what it shows of itself is laid over,
  /// and what it reflects is added.
  void _face(
    Canvas canvas,
    Path path,
    ProjectedFacet face,
    _Solids solids,
    _Falloff light,
  ) {
    if (_seenThrough(face)) {
      _pane(canvas, face, light);
      return;
    }
    if (_setIn(face) || _isSmooth(face) || _mirrors(face)) {
      _shadedAcross(solids, face, light);
      solids.lay();
      return;
    }
    final shaded = shadeOf(face);
    if (shaded.filter == null && shaded.opacity >= 1) {
      // Drawn a hair wider than it is in its own colour, so two faces that
      // meet leave no thread of what is behind them between their edges.
      final paint = light.paint(shaded.colour);
      canvas
        ..drawPath(path, paint)
        ..drawPath(path, light.seam(shaded.colour));
      return;
    }
    if (shaded.filter case final filter?) {
      canvas.drawPath(
        path,
        Paint()
          ..blendMode = BlendMode.multiply
          ..color = Color(filter),
      );
    }
    if (shaded.opacity > 0) {
      canvas.drawPath(
        path,
        Paint()..color = Color(shaded.colour).withValues(alpha: shaded.opacity),
      );
    }
    if (shaded.reflection case final reflection?) {
      canvas.drawPath(
        path,
        Paint()
          ..blendMode = BlendMode.plus
          ..color = Color(reflection),
      );
    }
  }

  /// A solid face whose look changes across it, added to [solids].
  void _shadedAcross(_Solids solids, ProjectedFacet face, _Falloff light) {
    final (points, shades, triangles) = _setIn(face)
        ? _recessed(face)
        : _isSmooth(face)
        ? _smooth(face)
        : _across(face, _mirrorGrid(face));
    solids.add(points, [
      for (var k = 0; k < shades.length; k++)
        Color(light.on(shades[k].colour, points[k])),
    ], triangles);
  }

  /// A face of a pane, shaded point by point.
  ///
  /// Glass is the one surface whose look changes across a single flat face.
  /// In a perspective view the eye meets each point of it at its own angle,
  /// so what it reflects — the studio's softbox as a sheen, the sky, the
  /// ground — lies across the pane where it really falls, and moves as the
  /// view turns; and how much it reflects rather than lets through, more at
  /// a glance than square on, changes from one side of it to the other.
  /// Shaded once, a pane is a flat tinted card.
  ///
  /// So a four-sided face is shaded at every point of a fine grid across it
  /// and blended between them — in the same three layers as every face
  /// (`Shaded`): what it lets through multiplies what is behind, what it
  /// scatters is laid over, what it reflects is added.
  ///
  /// A flat face of metal is shaded the same way, and for the same reason:
  /// what a metal shows is what it reflects, so its look changes across a
  /// flat face just as a pane's does. Shaded once, a metal plate was a
  /// painted card of one colour — see [_mirrors].
  void _pane(Canvas canvas, ProjectedFacet face, _Falloff known) {
    // The four faces of a sealed unit lie millimetres apart and face the
    // same way, so what one shows at a point the next shows there too: the
    // light is worked out for the first and kept for the rest of its unit.
    final key = (face.elementId, face.source.glassFaces, face.corners.length);
    final e = face.eyeCorners;
    final grid = moving ? 6 : _paneGrid;
    var like = known.panes[key];
    if (like != null && like.normal.dot(face.normal).abs() < 0.9999) {
      like = null;
    }
    final (points, shades, triangles) = _across(
      face,
      grid,
      like: like == null
          ? null
          // The far face of a sheet lists its corners the other way round.
          : (like.first - e.first).length <= (like.first - e.last).length
          ? like.shades
          : e.length == 4
          ? [
              for (var j = grid; j >= 0; j--)
                ...like.shades.sublist(j * (grid + 1), (j + 1) * (grid + 1)),
            ]
          : like.shades.reversed.toList(),
    );
    known.panes[key] ??= (normal: face.normal, first: e.first, shades: shades);

    void layer(List<Color> colours, BlendMode mode) => canvas.drawVertices(
      ui.Vertices(
        ui.VertexMode.triangles,
        points,
        colors: colours,
        indices: triangles,
      ),
      // The vertices' own colours, laid on the canvas by [mode].
      BlendMode.dst,
      Paint()..blendMode = mode,
    );

    if (shades.every((s) => s.filter != null)) {
      layer([for (final s in shades) Color(s.filter!)], BlendMode.multiply);
    }
    if (shades.any((s) => s.opacity > 0)) {
      layer([
        for (final s in shades) Color(s.colour).withValues(alpha: s.opacity),
      ], BlendMode.srcOver);
    }
    if (shades.every((s) => s.reflection != null)) {
      layer([for (final s in shades) Color(s.reflection!)], BlendMode.plus);
    }
  }

  /// [face] shaded at every point of a [grid] across it, as the eye meets
  /// each: the points, how each looks, and the triangles between them.
  ///
  /// [like] is how the points look where that is already known; only where
  /// they stand is worked out then.
  (List<Offset>, List<Shaded>, List<int>) _across(
    ProjectedFacet face,
    int grid, {
    List<Shaded>? like,
  }) {
    final n = face.corners.length;
    final at = [for (final c in face.corners) _place(c)];
    final List<Offset> points;
    final List<Shaded> shades;
    final List<int> triangles;
    if (n == 4) {
      points = [];
      shades = like ?? [];
      final eye = face.viewer;
      final e = face.eyeCorners;
      for (var j = 0; j <= grid; j++) {
        for (var i = 0; i <= grid; i++) {
          final u = i / grid, v = j / grid;
          Offset flat(List<Offset> c) =>
              (c[0] * (1 - u) + c[1] * u) * (1 - v) +
              (c[3] * (1 - u) + c[2] * u) * v;
          points.add(flat(at));
          final where =
              e[0] * ((1 - u) * (1 - v)) +
              e[1] * (u * (1 - v)) +
              e[2] * (u * v) +
              e[3] * ((1 - u) * v);
          if (like != null) continue;
          shades.add(
            shadeOf(
              face,
              view: eye == null
                  ? const Vec3(0, 0, 1)
                  : (eye - where).normalised,
            ),
          );
        }
      }
      triangles = [
        for (var j = 0; j < grid; j++)
          for (var i = 0; i < grid; i++) ...[
            j * (grid + 1) + i,
            j * (grid + 1) + i + 1,
            (j + 1) * (grid + 1) + i + 1,
            j * (grid + 1) + i,
            (j + 1) * (grid + 1) + i + 1,
            (j + 1) * (grid + 1) + i,
          ],
      ];
    } else {
      points = at;
      shades = like ?? [for (var k = 0; k < n; k++) shadeOf(face, corner: k)];
      triangles = [
        for (var k = 1; k + 1 < n; k++) ...[0, k, k + 1],
      ];
    }
    return (points, shades, triangles);
  }

  /// Whether [face] is set below what stands round it — a panel in its
  /// sash — and so is shaded across for the step it is set in.
  static bool _setIn(ProjectedFacet face) =>
      !face.source.surface.isTransparent &&
      face.corners.length == 4 &&
      face.source.recesses.length == 4 &&
      face.source.recesses.any((r) => r > 0) &&
      face.eyeCorners.length == 4;

  /// A face set in a recess — a panel in its sash or its frame — shaded
  /// point by point for the step round it.
  ///
  /// A solid panel reads as one because of what its surroundings do to the
  /// light on it: towards each edge, the sash or the frame standing proud of
  /// it hides part of the sky, so it darkens gently into the corner; and on
  /// the side the light comes from, the step throws a sharp shadow across
  /// it. Neither is painted on: both are worked out at every point from how
  /// far it is from each edge, how high that edge's step is
  /// (`Facet.recesses`) and where the light is. The grid is fine near the
  /// edges, where that changes within millimetres, and coarse across the
  /// middle, where it does not.
  (List<Offset>, List<Shaded>, List<int>) _recessed(ProjectedFacet face) {
    final e = face.eyeCorners;
    final at = [for (final c in face.corners) _place(c)];
    final steps = face.source.recesses;
    final light = Environment.daylight.light;
    final eye = face.viewer;

    // The face's own way out towards the viewer, and each edge's way out of
    // the face, across its step.
    final centre = (e[0] + e[1] + e[2] + e[3]) * 0.25;
    var normal = face.normal.normalised;
    final toViewer = eye == null ? const Vec3(0, 0, 1) : eye - centre;
    if (normal.dot(toViewer) < 0) normal = normal * -1;
    final outs = <Vec3>[];
    for (var k = 0; k < 4; k++) {
      final a = e[k], b = e[(k + 1) % 4];
      final along = (b - a).normalised;
      var out = normal.cross(along).normalised;
      if (out.dot(centre - a) > 0) out = out * -1;
      outs.add(out);
    }

    List<double> spacing(double length) {
      if (moving) {
        // The step's own shade and the middle, and nothing between.
        return [
          for (final mm in const [0.0, 2.0, 7.0, 22.0])
            if (mm < length / 2) mm / length,
          0.5,
          for (final mm in const [22.0, 7.0, 2.0, 0.0])
            if (mm < length / 2) 1 - mm / length,
        ];
      }
      final half = length / 2;
      final near = <double>[
        for (final mm in const [
          0.0,
          0.6,
          1.3,
          2,
          3,
          4.5,
          6.5,
          9,
          12,
          16,
          22,
          30,
          42,
          60,
          85,
          120,
        ])
          if (mm < half) mm / length,
      ];
      return {
        ...near,
        for (var i = 1; i < 8; i++) i / 8,
        for (final t in near) 1 - t,
      }.toList()..sort();
    }

    final us = spacing((e[1] - e[0]).length);
    final vs = spacing((e[3] - e[0]).length);
    final points = <Offset>[];
    final shades = <Shaded>[];
    for (final v in vs) {
      for (final u in us) {
        Offset flat(List<Offset> c) =>
            (c[0] * (1 - u) + c[1] * u) * (1 - v) +
            (c[3] * (1 - u) + c[2] * u) * v;
        final p =
            e[0] * ((1 - u) * (1 - v)) +
            e[1] * (u * (1 - v)) +
            e[2] * (u * v) +
            e[3] * ((1 - u) * v);
        var occlusion = 0.0, shadowed = 0.0;
        for (var k = 0; k < 4; k++) {
          final step = recess(
            depth: steps[k],
            away: (p - e[k]).dot(outs[k] * -1),
            out: outs[k],
            normal: normal,
            light: light,
          );
          occlusion += step.occlusion;
          shadowed = math.max(shadowed, step.shadowed);
        }
        points.add(flat(at));
        shades.add(
          shadeOf(
            face,
            view: eye == null ? const Vec3(0, 0, 1) : (eye - p).normalised,
            occlusion: math.min(occlusion, 0.75),
            shadowed: shadowed,
          ),
        );
      }
    }
    final across = us.length;
    return (
      points,
      shades,
      [
        for (var j = 0; j + 1 < vs.length; j++)
          for (var i = 0; i + 1 < across; i++) ...[
            j * across + i,
            j * across + i + 1,
            (j + 1) * across + i + 1,
            j * across + i,
            (j + 1) * across + i + 1,
            (j + 1) * across + i,
          ],
      ],
    );
  }

  /// How finely a pane is shaded across: a point every tenth of the way,
  /// enough for a sheen to have a shape and too few to cost anything.
  static const _grid = 10;

  /// A pane's own grid: finer, because a slanting sheen crosses its cells
  /// at an angle and a coarse one would show as steps along its edge.
  static const _paneGrid = 18;

  /// Which piece of ironmongery [face] is part of — the part, where a piece
  /// is built on both faces of its leaf — and what it casts its shadow on.
  static String _castOnto(ProjectedFacet face) {
    final on = face.source.mountAt;
    return '${face.elementId}|${face.source.part ?? ''}|'
        '${on?.x},${on?.y},${on?.z}';
  }

  /// Whether [face] is one facet of a curved surface — it carries the way
  /// the surface faces at each of its corners, and they differ — and so is
  /// shaded across by them rather than once.
  static bool _isSmooth(ProjectedFacet face) {
    final normals = face.cornerNormals;
    if (normals.length != face.corners.length ||
        face.corners.length < 3 ||
        face.eyeCorners.length != face.corners.length ||
        face.source.surface.isTransparent) {
      return false;
    }
    for (final n in normals) {
      if (n.dot(normals.first) < 0.9999) return true;
    }
    return false;
  }

  /// One facet of a curved surface — a lever, a knuckle, the rounded rim of
  /// a plate — shaded point by point from the way the surface faces there.
  ///
  /// The surface is round; the facet only stands in for part of it. Lit once,
  /// a lever is a prism with a stripe on each flat, and a polished one never
  /// shows the one thing that says it is polished: a highlight running along
  /// it where the light and the eye meet. So the way the surface faces is
  /// blended across the facet from its corners, and every point is lit by
  /// `Shading.of` as it faces — including what it mirrors of the studio.
  (List<Offset>, List<Shaded>, List<int>) _smooth(ProjectedFacet face) {
    final n = face.corners.length;
    final at = [for (final c in face.corners) _place(c)];
    final normals = face.cornerNormals;
    final e = face.eyeCorners;
    final eye = face.viewer;

    Shaded shadeAt(Vec3 where, Vec3 facing) {
      final view = eye == null ? const Vec3(0, 0, 1) : (eye - where).normalised;
      // At the silhouette the surface turns away from the eye; what is seen
      // there is the surface edge on, not its far side lit from behind.
      var normal = facing.normalised;
      final towards = normal.dot(view);
      if (towards < 0.02) {
        normal = (normal + view * (0.02 - towards)).normalised;
      }
      return shadeOf(face, view: view, normal: normal);
    }

    final List<Offset> points;
    final List<Shaded> shades;
    final List<int> triangles;
    if (n == 4) {
      // As finely as the facet is large on the screen: a cell never finer
      // than [_smoothCell] pixels, and never coarser than [_smoothSteps]
      // across. A knuckle's facet a few pixels wide is lit at its corners;
      // a lever filling the view gets the whole grid, where its highlight is
      // seen. The grid was the whole grid for every facet, and lighting a
      // few thousand points nobody could tell apart was most of what a
      // frame of the model cost.
      var span = 0.0;
      for (var k = 0; k < 4; k++) {
        span = math.max(span, (at[k] - at[(k + 1) % 4]).distance);
      }
      final steps = (span / _cell).ceil().clamp(1, _smoothSteps);
      points = [];
      shades = [];
      for (var j = 0; j <= steps; j++) {
        for (var i = 0; i <= steps; i++) {
          final u = i / steps, v = j / steps;
          final w = [(1 - u) * (1 - v), u * (1 - v), u * v, (1 - u) * v];
          var where = Vec3.zero, facing = Vec3.zero;
          var flat = Offset.zero;
          for (var k = 0; k < 4; k++) {
            where = where + e[k] * w[k];
            facing = facing + normals[k] * w[k];
            flat = flat + at[k] * w[k];
          }
          points.add(flat);
          shades.add(shadeAt(where, facing));
        }
      }
      triangles = [
        for (var j = 0; j < steps; j++)
          for (var i = 0; i < steps; i++) ...[
            j * (steps + 1) + i,
            j * (steps + 1) + i + 1,
            (j + 1) * (steps + 1) + i + 1,
            j * (steps + 1) + i,
            (j + 1) * (steps + 1) + i + 1,
            (j + 1) * (steps + 1) + i,
          ],
      ];
    } else {
      // A fan from the middle, so a many-sided face is shaded from its
      // centre out.
      var middle = Vec3.zero, facing = Vec3.zero;
      var flat = Offset.zero;
      for (var k = 0; k < n; k++) {
        middle = middle + e[k] * (1 / n);
        facing = facing + normals[k];
        flat = flat + at[k] / n.toDouble();
      }
      points = [flat, ...at];
      shades = [
        shadeAt(middle, facing),
        for (var k = 0; k < n; k++) shadeAt(e[k], normals[k]),
      ];
      triangles = [
        for (var k = 0; k < n; k++) ...[0, k + 1, (k + 1) % n + 1],
      ];
    }
    return (points, shades, triangles);
  }

  /// How finely a curved facet is shaded across, each way: enough that a
  /// highlight a few degrees wide lands between its corners and is seen.
  static const _smoothSteps = 6;

  /// The smallest cell, in pixels, a curved facet is shaded across in: a
  /// highlight narrower than this is not seen on a screen.
  static const _smoothCell = 4.0;
  double get _cell => moving ? _smoothCell * 4 : _smoothCell;

  /// A piece of ironmongery's shadow on the face of the leaf it is fixed to.
  ///
  /// Where the key light is stopped by the piece, the leaf behind it gets
  /// only the light the rest of the sky gives it — so the shadow takes away
  /// the key light's share of what that face is lit by, and no more: a
  /// multiply, never a painted black. Its edge is soft by the size of the
  /// light, and a piece fixed to a face the light does not reach casts none
  /// (`Camera.project` leaves its shadow out).
  void _shadow(
    Canvas canvas,
    List<ProjectedFacet> cast,
    List<ProjectedFacet> beneath,
    Map<ProjectedFacet, Rect> known,
  ) {
    // What the shadow takes away is the key light's share of what that face
    // is lit by — the same light `Shading.of` lights it with — and no more.
    final environment = Environment.daylight;
    final onto = cast.first.shadowNormal ?? const Vec3(0, 0, 1);
    final up = cast.first.skyward;
    final all = environment.lightOn(onto, up: up);
    final kept = all <= 0
        ? 1.0
        : environment.lightOn(onto, up: up, shadowed: 1) / all;
    final g = (kept * 255).round().clamp(0, 255);
    // Soft by the size of the light: a shadow cast close is crisp, one cast
    // far spreads and fades, because the key light is a window of sky and
    // not a point.
    var reach = 0.0;
    for (final face in cast) {
      reach += face.shadowReach / cast.length;
    }
    final soft = (_scale * (_penumbra + reach * environment.keySize / 2)).clamp(
      0.6,
      24.0,
    );

    // The facets of a round part face both ways once flattened, so their
    // shadows are drawn one by one, opaque, into a layer of their own —
    // which makes them one shadow, never two overlapping ones or a hole
    // where a front and a back cancel — and the layer is then laid on the
    // leaf softened, by multiplying.
    var left = double.infinity, top = double.infinity;
    var right = -double.infinity, bottom = -double.infinity;
    final paths = <Path>[];
    for (final face in cast) {
      final path = Path();
      final corners = face.shadow!;
      final first = _place(corners.first);
      path.moveTo(first.dx, first.dy);
      for (final c in corners) {
        final at = _place(c);
        path.lineTo(at.dx, at.dy);
        left = math.min(left, at.dx);
        top = math.min(top, at.dy);
        right = math.max(right, at.dx);
        bottom = math.max(bottom, at.dy);
      }
      path.close();
      paths.add(path);
    }
    if (!left.isFinite) return;
    final bounds = Rect.fromLTRB(left, top, right, bottom).inflate(soft * 3);

    // **A shadow falls only on what can take one.** Light passes through
    // clear glass, so a pane takes no shadow, and what is seen through it
    // is not in the shadow either. So the shadow is kept to the solid faces
    // already painted where it falls, less any glass painted over them —
    // as a mask, in the order they were painted: each solid face laid into
    // it, each pane of glass cleared out of it. It used to be one clip made
    // by joining and cutting paths (`Path.combine`), which cost more than
    // painting the rest of the model, and which the web's renderer does not
    // take the way the others do.
    var any = false;
    canvas.saveLayer(bounds, Paint()..blendMode = BlendMode.multiply);
    final solid = Paint()..color = Colors.white;
    final clear = Paint()..blendMode = BlendMode.clear;
    for (final face in beneath) {
      if (!_boundsOf(face, known).overlaps(bounds)) continue;
      if (face.source.surface.isTransparent && !face.source.isSide) {
        if (any) canvas.drawPath(_pathOf(face), clear);
      } else {
        canvas.drawPath(_pathOf(face), solid);
        any = true;
      }
    }
    if (any) {
      canvas.saveLayer(
        bounds,
        Paint()
          ..blendMode = BlendMode.srcIn
          ..imageFilter = ui.ImageFilter.blur(sigmaX: soft, sigmaY: soft),
      );
      canvas.drawRect(bounds, Paint()..color = Colors.white);
      final dark = Paint()..color = Color.fromARGB(255, g, g, g);
      for (final path in paths) {
        canvas.drawPath(path, dark);
      }
      canvas.restore();
    }
    canvas.restore();
  }

  /// Where [face] lands on the screen, kept in [known] — every shadow asks
  /// it of every face painted before it, so each is worked out once a
  /// picture.
  Rect _boundsOf(ProjectedFacet face, Map<ProjectedFacet, Rect> known) =>
      known[face] ??= () {
        var left = double.infinity, top = double.infinity;
        var right = -double.infinity, bottom = -double.infinity;
        for (final c in face.corners) {
          final at = _place(c);
          left = math.min(left, at.dx);
          top = math.min(top, at.dy);
          right = math.max(right, at.dx);
          bottom = math.max(bottom, at.dy);
        }
        return Rect.fromLTRB(left, top, right, bottom);
      }();

  /// How soft a shadow's edge is where it touches what casts it, in
  /// millimetres of the model.
  static const _penumbra = 0.8;

  /// A face of what is picked, outlined only along the outside of the
  /// pick — not round every face it is built from, which drew a sash as a
  /// heavy band of rings, one for every arris.
  ///
  /// Only outlined, never tinted: a tint over a finish reads as another
  /// finish — anthracite went olive — and over glass it gathers once for
  /// every face of the unit. The part keeps the look it is made in, and the
  /// line says it is the one picked. Painted in turn with the rest, so what
  /// stands in front of the pick still stands in front of it.
  void _picked(
    Canvas canvas,
    Path path,
    ProjectedFacet face,
    List<bool> outside,
  ) {
    final edges = Path();
    final at = [for (final c in face.corners) _place(c)];
    for (var k = 0; k < at.length && k < outside.length; k++) {
      if (!outside[k]) continue;
      final a = at[k], b = at[(k + 1) % at.length];
      edges
        ..moveTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy);
    }
    canvas.drawPath(
      edges,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..color = palette.selection,
    );
  }

  /// The technical drawing's inks: paper in the light appearance, the
  /// night sheet in the dark — the very colours the CAD view is drawn in.
  CadColours get ink => palette.isDark ? Cad.night : Cad.paper;

  /// How far apart two faces' directions must be for the edge they share to
  /// be drawn: where the form turns, and not along a curve made of flats.
  static const _creaseCosine = 0.94; // twenty degrees

  /// For each face, whether each of its edges is drawn in the technical
  /// mode, and how: `null` where the face runs on smoothly into its
  /// neighbour, `true` where nothing seen shares the edge — the outline of
  /// the part as seen, or where it butts against another — and `false`
  /// where it shares the edge with a face turned away from it.
  ///
  /// Worked out from the faces being painted, in the model's own
  /// millimetres: an edge is two corners, and two faces share it when they
  /// have both. A face the camera does not see is not among them, so the
  /// edge it shared with one that is seen is the silhouette.
  /// An edge between two corners of the model, the same whichever way
  /// round it is walked — to the hundredth of a millimetre, so two faces
  /// that share it find each other.
  static ((int, int, int), (int, int, int)) _edgeKey(Vec3 a, Vec3 b) {
    int q(double v) => (v * 100).round();
    final p = (q(a.x), q(a.y), q(a.z)), r = (q(b.x), q(b.y), q(b.z));
    final first = p.$1 != r.$1
        ? p.$1 < r.$1
        : p.$2 != r.$2
        ? p.$2 < r.$2
        : p.$3 <= r.$3;
    return first ? (p, r) : (r, p);
  }

  /// Whether [face] is turned towards the eye. Every face of the model is
  /// painted, the far side of each part too, so this is what tells the
  /// side of a part that is seen from the side behind it.
  static bool _facesEye(ProjectedFacet face) => face.source.facing == 0
      ? face.normal.dot(_towardsEye(face)) > 0
      : !face.isFarSide;

  /// For each face of what is picked that is turned to the eye, which of
  /// its edges are the outside of the pick: an edge no other such face
  /// shares — the pick's outline as seen, and where it meets what is not
  /// picked. Every other edge lies between two faces of the same part,
  /// where a line would only say how the part happens to be built.
  static Map<int, List<bool>> _outsideOf(
    List<ProjectedFacet> faces,
    Set<String> lit,
  ) {
    bool counted(ProjectedFacet face) =>
        lit.contains(face.elementId) && _facesEye(face);
    final count = <((int, int, int), (int, int, int)), int>{};
    for (final face in faces) {
      if (!counted(face)) continue;
      final c = face.source.corners;
      for (var k = 0; k < c.length; k++) {
        final key = _edgeKey(c[k], c[(k + 1) % c.length]);
        count[key] = (count[key] ?? 0) + 1;
      }
    }
    return {
      for (var i = 0; i < faces.length; i++)
        if (counted(faces[i]))
          i: [
            for (var k = 0; k < faces[i].source.corners.length; k++)
              count[_edgeKey(
                    faces[i].source.corners[k],
                    faces[i].source.corners[(k + 1) %
                        faces[i].source.corners.length],
                  )] ==
                  1,
          ],
    };
  }

  static List<List<bool?>> _creasesOf(List<ProjectedFacet> faces) {
    final edge = _edgeKey;
    final sharing = <((int, int, int), (int, int, int)), List<int>>{};
    for (var i = 0; i < faces.length; i++) {
      final c = faces[i].source.corners;
      for (var k = 0; k < c.length; k++) {
        (sharing[edge(c[k], c[(k + 1) % c.length])] ??= []).add(i);
      }
    }
    return [
      for (var i = 0; i < faces.length; i++)
        () {
          final c = faces[i].source.corners;
          final n = faces[i].normal;
          return [
            for (var k = 0; k < c.length; k++)
              () {
                final others = [
                  for (final j in sharing[edge(c[k], c[(k + 1) % c.length])]!)
                    if (j != i) j,
                ];
                if (others.isEmpty) return true;
                // Seen on one side of the edge and not the other: the
                // outline of the part as it stands against what is behind.
                final seen = _facesEye(faces[i]);
                for (final j in others) {
                  if (_facesEye(faces[j]) != seen) return true;
                }
                for (final j in others) {
                  if (n.dot(faces[j].normal) < _creaseCosine) return false;
                }
                return null;
              }(),
          ];
        }(),
    ];
  }

  /// A face as the technical mode draws it: filled flat in what the
  /// drawing shows it as — glass its tint, the frame, a sash and a bar
  /// their structural tone, everything else the paper — and its edges
  /// where the form turns, each in the pen its part is drawn with.
  ///
  /// Filled, so what is behind it is hidden as the eye would find it, and
  /// the drawing is of the faces seen and nothing through them.
  void _drawn(
    Canvas canvas,
    Path path,
    ProjectedFacet face,
    List<bool?> edges,
  ) {
    final source = face.source;
    final glass = source.surface.isTransparent && !source.isSide;
    canvas.drawPath(path, Paint()..color = _tone(face));
    final outline = Path(), creases = Path();
    final at = [for (final c in face.corners) _place(c)];
    for (var k = 0; k < at.length && k < edges.length; k++) {
      final seen = edges[k];
      if (seen == null) continue;
      final a = at[k], b = at[(k + 1) % at.length];
      (seen ? outline : creases)
        ..moveTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy);
    }
    final (outer, inner) = penOf(source.role, glass: glass);
    canvas.drawPath(outline, Cad.stroke(outer.$2, outer.$1, round: true));
    canvas.drawPath(creases, Cad.stroke(inner.$2, inner.$1, round: true));
  }

  /// The flat tone the technical mode fills a face with.
  Color _tone(ProjectedFacet face) {
    final source = face.source;
    if (source.surface.isTransparent && !source.isSide) return ink.glass;
    return switch (source.role) {
      FacetRole.frame ||
      FacetRole.sash ||
      FacetRole.bar ||
      FacetRole.bead => ink.structure,
      // In the user's own colour, as the technical drawing shows it.
      FacetRole.panel => Color(source.colour),
      _ => ink.sheet,
    };
  }

  /// The pens a part is drawn with in the technical mode — for its outline
  /// as seen, then for where its form turns — ranked as the technical
  /// drawing ranks its lines (`Cad.outline` down to `Cad.detail`): the
  /// frame heaviest, a sash and a bar next, glass, a panel and the bead
  /// the finest, and the ironmongery a fine line in the middle ink.
  ((double, Color), (double, Color)) penOf(
    FacetRole role, {
    bool glass = false,
  }) {
    if (glass) {
      return ((Cad.detail, ink.glassLine), (Cad.detail, ink.glassLine));
    }
    return switch (role) {
      FacetRole.frame => (
        (Cad.outline * 0.75, ink.heavy),
        (Cad.glazingBar, ink.medium),
      ),
      FacetRole.sash => (
        (Cad.profile, ink.heavy),
        (Cad.glazingBar, ink.medium),
      ),
      FacetRole.bar => ((Cad.glazingBar, ink.medium), (Cad.detail, ink.medium)),
      FacetRole.hardware => (
        (Cad.detail, ink.medium),
        (Cad.detail, ink.medium),
      ),
      _ => ((Cad.detail, ink.light), (Cad.detail, ink.light)),
    };
  }

  /// An overall size written on the model, as the technical drawing writes
  /// one: witness lines out from the edge it measures, the dimension line
  /// a little past them ending in the building drawing's slash, and the
  /// figure beyond it — all in the one ink that measures.
  void _dimension(Canvas canvas, ModelDimension dimension) {
    final a = _place(dimension.from), b = _place(dimension.to);
    final along = b - a;
    final length = along.distance;
    if (length < _shortestDimension) return;
    final u = along / length;
    var n = Offset(-u.dy, u.dx);
    final middle = (a + b) / 2;
    final away = middle - _place(dimension.awayFrom);
    if (away.dx * n.dx + away.dy * n.dy < 0) n = -n;

    // As the technical drawing writes one: a line with a slash at each end
    // and the figure beside it.
    final known = !dimension.label.startsWith('?');
    final overall = measuring ?? ink.overall;
    final from = a + n * _dimensionOff, to = b + n * _dimensionOff;
    final witness = Cad.stroke(overall.withValues(alpha: 0.45), Cad.detail);
    canvas
      ..drawLine(a + n * Cad.witnessGap, from, witness)
      ..drawLine(b + n * Cad.witnessGap, to, witness)
      ..drawLine(from, to, Cad.stroke(overall, Cad.glazingBar));
    Cad.slash(canvas, from, overall);
    Cad.slash(canvas, to, overall);

    // Read up the page where the line runs up it, as the drawing does.
    final turned = u.dy.abs() > u.dx.abs() * 2;
    final text = Cad.label(dimension.label, weight: FontWeight.w700);
    final long = text.width + 2 * Cad.pillPadding.width;
    final high = text.height + 2 * Cad.pillPadding.height;
    final w = turned ? high : long, h = turned ? long : high;
    final reach = n.dx.abs() * w / 2 + n.dy.abs() * h / 2;
    if (known) {
      Cad.write(
        canvas,
        dimension.label,
        (from + to) / 2 + n * (reach + 2),
        colour: overall,
        paper: measuring == null ? ink.sheet : const Color(0x00000000),
        size: Cad.overallTextSize,
        weight: FontWeight.w600,
        turned: turned,
      );
      return;
    }
    Cad.pill(
      canvas,
      dimension.label,
      (from + to) / 2 + n * (reach + 4),
      colour: ink.unknown,
      ink: ink,
      turned: turned,
    );
  }

  /// How far out from the edge it measures a dimension line stands, and
  /// the shortest edge on the screen worth measuring: an edge seen end on
  /// is a point, and a figure written on it says nothing.
  static const _dimensionOff = 24.0;
  static const _shortestDimension = 18.0;

  /// A face's edges, as its material shows them: hard and dark on an
  /// extrusion or a metal, barely there on glass, which is seen through.
  void _edges(Canvas canvas, Path path, ProjectedFacet face) {
    if (mode == ViewMode.wireframe) {
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0
          // A wireframe has no faces; its edges are read against the
          // studio's backdrop.
          ..color = Color(studio.lines).withValues(alpha: 0.5),
      );
      return;
    }
    final darkness = face.source.surface.edge.darkness;
    final own = Color(shadeOf(face).colour);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        // Edges between faces are dark in either appearance, because the
        // faces are the design's own colours — and neutral, because they
        // are the model's and not the application's.
        ..color = Color.lerp(
          own,
          const Color(Studio.edgeInk),
          darkness,
        )!.withValues(alpha: 0.35 + 0.45 * darkness),
    );
  }

  /// Which part of the design is under [pixel] — the nearest face, since the
  /// list is painted far to near.
  String? elementAt(Offset pixel) => faceAt(pixel)?.elementId;

  /// The face painted uppermost at [pixel]: the nearest, since the list is
  /// painted far to near — and never a sheet of glass where it is kept off
  /// what lies in front of it.
  ProjectedFacet? faceAt(Offset pixel) {
    for (final face in faces.reversed) {
      if (!_pathOf(face).contains(pixel)) continue;
      if (mode.drawsFaces &&
          face.hiders.isNotEmpty &&
          _outlinesOf(face.hiders).contains(pixel)) {
        continue;
      }
      return face;
    }
    return null;
  }

  /// [outlines] as one shape: every one turned the same way round, so where
  /// they overlap is still inside rather than cancelling out.
  Path _outlinesOf(List<List<Vec2>> outlines) {
    final path = Path();
    for (final outline in outlines) {
      if (outline.length < 3) continue;
      var area = 0.0;
      for (var k = 0; k < outline.length; k++) {
        final a = outline[k], b = outline[(k + 1) % outline.length];
        area += a.x * b.y - b.x * a.y;
      }
      final points = [
        for (final c in area < 0 ? outline.reversed : outline) _place(c),
      ];
      path.addPolygon(points, true);
    }
    return path;
  }

  /// How many millimetres of model one pixel covers, for turning a drag into
  /// a pan.
  double get millimetresPerPixel => _scale <= 0 ? 1 : 1 / _scale;

  /// Whether what is on the screen is still this picture.
  ///
  /// Asked of everything painted, face by face. It used to look at the
  /// number of faces and the first face alone, and a change of colour, of
  /// glass, or of where a handle is leaves both of those as they were — so
  /// the model on the screen went on showing the design as it had been. The
  /// comparison is a pass over the faces, far cheaper than painting them.
  @override
  bool shouldRepaint(ModelPainter old) =>
      old.selectedId != selectedId ||
      !setEquals(old.highlighted, highlighted) ||
      old.size != size ||
      old.mode != mode ||
      old.groundPlane != groundPlane ||
      !listEquals(old.dimensions, dimensions) ||
      old.floor != floor ||
      old.palette != palette ||
      old.viewSpan != viewSpan ||
      old.moving != moving ||
      old.shade != shade ||
      old.sized != sized ||
      old.setting != setting ||
      old.measuring != measuring ||
      !_samePicture(old.faces, faces);

  static bool _samePicture(List<ProjectedFacet> a, List<ProjectedFacet> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final p = a[i], q = b[i];
      if (identical(p, q)) continue;
      final f = p.source, g = q.source;
      if (p.depth != q.depth ||
          p.light != q.light ||
          p.hiders.length != q.hiders.length ||
          (p.shadow == null) != (q.shadow == null) ||
          p.corners.length != q.corners.length ||
          f.elementId != g.elementId ||
          f.colour != g.colour ||
          f.surface != g.surface ||
          f.transparency != g.transparency ||
          f.gloss != g.gloss ||
          f.role != g.role ||
          f.part != g.part ||
          f.isSide != g.isSide ||
          f.glassFaces != g.glassFaces) {
        return false;
      }
      for (var k = 0; k < p.corners.length; k++) {
        if (p.corners[k].x != q.corners[k].x ||
            p.corners[k].y != q.corners[k].y) {
          return false;
        }
      }
    }
    return true;
  }
}

/// One overall size written on the model in the technical mode: the edge
/// it measures, where the camera puts its two ends, and the figure — which
/// is the design's own, never read back off the picture.
@immutable
class ModelDimension {
  /// The two ends of the measured edge, in view units.
  final Vec2 from;
  final Vec2 to;

  /// The figure, as the technical drawing writes it.
  final String label;

  /// The middle of the model on the screen, in view units: the dimension
  /// stands out from the edge on the side away from it.
  final Vec2 awayFrom;

  const ModelDimension({
    required this.from,
    required this.to,
    required this.label,
    required this.awayFrom,
  });

  @override
  bool operator ==(Object other) =>
      other is ModelDimension &&
      other.from == from &&
      other.to == to &&
      other.label == label &&
      other.awayFrom == awayFrom;

  @override
  int get hashCode => Object.hash(from, to, label, awayFrom);
}

/// The key light falling off across the model: brightest where the soft box
/// stands nearest it, over the viewer's left shoulder, and a little less
/// with every step away.
///
/// A soft box stands a metre or two from what it lights, not as far as the
/// sun, so a long flat member photographed under one is never one even tone
/// from end to end — and lit as though it were, a frame is a shape cut from
/// coloured card. The same slope of light lies across the whole model, so
/// it says one thing: where the light is. It is the light, and only the
/// light, that changes; every part's colour is the one it was given.
class _Falloff {
  final Offset near, far;

  /// Whether there is any: the technical mode and the wireframe are not lit.
  final bool lit;

  _Falloff._(this.near, this.far, {required this.lit});

  /// How much more and how much less than at the middle of the model.
  static const most = 1.07, least = 0.91;

  factory _Falloff.over(ModelPainter painter) {
    var left = double.infinity, top = double.infinity;
    var right = -double.infinity, bottom = -double.infinity;
    for (final face in painter.faces) {
      if (face.isFarSide) continue;
      for (final c in face.corners) {
        if (c.x < left) left = c.x;
        if (c.x > right) right = c.x;
        if (c.y < top) top = c.y;
        if (c.y > bottom) bottom = c.y;
      }
    }
    if (!left.isFinite) {
      return _Falloff._(Offset.zero, Offset.zero, lit: false);
    }
    return _Falloff._(
      painter._place(Vec2(left, top)),
      painter._place(Vec2(right, bottom)),
      lit: painter.mode.usesFinishes || painter.mode == ViewMode.shaded,
    );
  }

  double _at(Offset p) {
    final along = far - near;
    final length = along.distanceSquared;
    if (!lit || length == 0) return 1;
    final off = p - near;
    final t = ((off.dx * along.dx + off.dy * along.dy) / length).clamp(
      0.0,
      1.0,
    );
    return most + (least - most) * t;
  }

  static int _scaled(int argb, double by) {
    int c(int shift) =>
        (((argb >> shift) & 0xFF) * by).round().clamp(0, 255) << shift;
    return (argb & 0xFF000000) | c(16) | c(8) | c(0);
  }

  /// [argb] as it is seen at [p].
  int on(int argb, Offset p) => lit ? _scaled(argb, _at(p)) : argb;

  /// How each pane met so far in this picture looks, by its own part.
  final Map<
    (String, int, int),
    ({Vec3 normal, Vec3 first, List<Shaded> shades})
  >
  panes = {};

  final Map<int, ui.Shader> _shaders = {};

  void _fill(Paint paint, int argb) {
    if (!lit || near == far) {
      paint.color = Color(argb);
    } else {
      paint.shader = _shaders[argb] ??= ui.Gradient.linear(near, far, [
        Color(_scaled(argb, most)),
        Color(_scaled(argb, least)),
      ]);
    }
  }

  Paint paint(int argb) {
    final paint = Paint();
    _fill(paint, argb);
    return paint;
  }

  Paint seam(int argb) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7
      ..strokeJoin = StrokeJoin.bevel;
    _fill(paint, argb);
    return paint;
  }
}

/// Faces shaded across, gathered and drawn at once: a lever is a hundred of
/// them, and each its own call to the screen is a hundred calls for a thing
/// a thumb wide.
class _Solids {
  final Canvas canvas;
  _Solids(this.canvas);

  final List<Offset> _points = [];
  final List<Color> _colours = [];
  final List<int> _triangles = [];

  void add(List<Offset> points, List<Color> colours, List<int> triangles) {
    // Sixteen bits of index: laid down before they run out.
    if (_points.length + points.length > 60000) lay();
    final base = _points.length;
    _points.addAll(points);
    _colours.addAll(colours);
    for (final t in triangles) {
      _triangles.add(base + t);
    }
  }

  void lay() {
    if (_triangles.isEmpty) return;
    canvas.drawVertices(
      ui.Vertices(
        ui.VertexMode.triangles,
        _points,
        colors: _colours,
        indices: _triangles,
      ),
      BlendMode.dst,
      Paint(),
    );
    _points.clear();
    _colours.clear();
    _triangles.clear();
  }
}

/// The floor's shadow, ready to be laid down: how dark each point of its
/// sampling grid is and the triangles between them, without those that no
/// shadow reaches.
class _FloorShade {
  final List<double> of;
  final Int32List colours;
  final Uint16List triangles;

  _FloorShade._(this.of, this.colours, this.triangles);

  factory _FloorShade.of(List<double> darkness, int across, int rows) {
    final colours = Int32List(darkness.length);
    for (var k = 0; k < darkness.length; k++) {
      colours[k] = (darkness[k] * 255).round() << 24;
    }
    final triangles = <int>[];
    for (var j = 0; j + 1 < rows; j++) {
      for (var i = 0; i + 1 < across; i++) {
        final a = j * across + i, b = a + 1;
        final c = a + across, d = c + 1;
        if (colours[a] == 0 &&
            colours[b] == 0 &&
            colours[c] == 0 &&
            colours[d] == 0) {
          continue;
        }
        triangles.addAll([a, b, d, a, d, c]);
      }
    }
    return _FloorShade._(darkness, colours, Uint16List.fromList(triangles));
  }
}
