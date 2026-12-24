import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../domain/geometry/vec2.dart';
import '../../domain/model/design.dart';
import '../../domain/site/homography.dart';
import '../../domain/solid/camera.dart';
import '../../domain/solid/mesh.dart';
import '../../domain/solid/mesh_builder.dart';
import '../theme/app_theme.dart';
import '../viewer/model_painter.dart';
import '../viewer/view_mode.dart';

/// A design standing in the place marked for it on a photograph.
///
/// It is the 3D model, seen square on and put into the four corners by the
/// one perspective that takes the frame's corners there — the same solid the
/// 3D view builds, so what is seen in the wall is what was drawn. What is
/// behind its glass is the photograph, because the glass is laid over it as
/// glass is.
class DesignInPlace {
  final Design design;
  final Size _size;
  final List<ProjectedFacet> _faces;
  final double _span;

  /// The frame's own corners, on [_size].
  final List<Vec2> _corners;

  DesignInPlace._(
    this.design,
    this._size,
    this._faces,
    this._span,
    this._corners,
  );

  /// Null where the design has nothing to show yet.
  static DesignInPlace? of(Design design) {
    final outline = design.frame?.outline;
    if (outline == null || outline.isEmpty) return null;
    final mesh = MeshBuilder.build(design);
    if (mesh.isEmpty) return null;
    // As large as a design is looked at, whatever its real size.
    final by = 900 / math.max(outline.width, outline.height);
    final size = Size(outline.width * by, outline.height * by);
    final camera = Camera.front
        .copyWith(projection: Projection.parallel)
        .framing(mesh, width: size.width, height: size.height, fill: 1);
    final painter = ModelPainter(
      faces: const [],
      size: size,
      viewSpan: Camera.viewSpan(mesh),
      mode: ViewMode.realistic,
    );
    final eye = camera.eyeSpaceFor(mesh);
    final corners = <Vec2>[];
    for (final (x, y) in [
      (outline.left, outline.top),
      (outline.right, outline.top),
      (outline.right, outline.bottom),
      (outline.left, outline.bottom),
    ]) {
      final at = eye.place(Vec3(x, y, 0));
      if (at == null) return null;
      final on = painter.place(at);
      corners.add(Vec2(on.dx, on.dy));
    }
    return DesignInPlace._(
      design,
      size,
      camera.project(mesh),
      Camera.viewSpan(mesh),
      corners,
    );
  }

  /// Paints the design into [corners], top left first and going round.
  /// [moving] while they are being dragged.
  void paint(Canvas canvas, List<Offset> corners, {bool moving = false}) {
    final onto = Homography.between(_corners, [
      for (final c in corners) Vec2(c.dx, c.dy),
    ]);
    if (onto == null) return;
    canvas
      ..save()
      ..transform(Float64List.fromList(onto.columns));
    ModelPainter(
      faces: _faces,
      size: _size,
      viewSpan: _span,
      mode: ViewMode.realistic,
      groundPlane: false,
      backdrop: false,
      // In daylight whatever the application's appearance: it stands in a
      // photograph.
      palette: Palette.light,
      moving: moving,
    ).paint(canvas, _size);
    canvas.restore();
  }
}
