import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../domain/geometry/vec2.dart';
import '../../domain/solid/camera.dart';
import '../../domain/solid/mesh.dart';
import '../../domain/solid/studio.dart';
import '../theme/app_theme.dart';
import '../viewer/model_painter.dart';
import '../viewer/model_view.dart';
import '../viewer/view_mode.dart';
import 'assembly.dart';
import 'welcome_look.dart';

/// A design being drawn, put together and opened, painted by the 3D view's
/// own painter, on the welcome page's own green.
class WelcomeStage extends StatelessWidget {
  final Assembly assembly;

  /// The moment, 0 to 1.
  final Animation<double> clock;

  /// What of the view's height the design is kept clear of.
  final double top, bottom;

  const WelcomeStage({
    super.key,
    required this.assembly,
    required this.clock,
    this.top = 0,
    this.bottom = 0,
  });

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: _StagePainter(assembly, clock, top: top, bottom: bottom),
      size: Size.infinite,
    ),
  );
}

class _StagePainter extends CustomPainter {
  final Assembly assembly;
  final Animation<double> clock;
  final double top, bottom;

  _StagePainter(
    this.assembly,
    this.clock, {
    required this.top,
    required this.bottom,
  }) : super(repaint: clock);

  /// The pen's ink.
  static const pen = WelcomeLook.cream;

  Camera? _framed;
  Size? _for;
  Floor? _floor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    // A part on its way in starts from out of sight, never over the words.
    canvas.clipRect(Offset.zero & size);
    final t = clock.value;
    final shut = assembly.shut;
    if (_for != size) {
      _for = size;
      final outline = assembly.design.frame!.outline;
      _framed = Camera.presentation.framing(
        shut,
        width: size.width,
        height: size.height,
        top: top,
        bottom: bottom,
        // Room at the side for the height's figure, where the width is what
        // is tight.
        fill: outline.height > outline.width * 1.4 ? 0.88 : 0.7,
      );
      _floor = Floor.under(shut);
    }
    // Coming round to the view it is left in, slower and slower.
    final round = math.pow(1 - t, 2.2).toDouble();
    final camera = _framed!.copyWith(
      yawDegrees: _framed!.yawDegrees + 26 * round,
      zoom: _framed!.zoom * (1 - 0.1 * round),
    );
    final space = camera.eyeSpaceFor(shut);
    final mesh = assembly.at(t);
    final painter = ModelPainter(
      faces: camera.project(mesh, from: space),
      floor: _floor?.seenBy(
        camera,
        mesh,
        from: space,
        grid: false,
        polished: true,
        quick: true,
      ),
      shade: const Interval(0.6, 0.78).transform(t),
      size: size,
      viewSpan: Camera.viewSpan(shut),
      mode: ViewMode.realistic,
      groundPlane: true,
      dimensions: t < 0.9
          ? const []
          : overallSizesOn(assembly.design, camera, shut),
      sized: true,
      palette: Palette.dark,
      setting: WelcomeLook.studio,
      measuring: WelcomeLook.cream,
      moving: t < 1,
    );
    painter.paint(canvas, size);
    _pen(canvas, painter, space, t);
  }

  /// The strokes the design was read from, drawn on by the pen in the plane
  /// of the frame's face.
  void _pen(Canvas canvas, ModelPainter painter, EyeSpace space, double t) {
    final (drawn, strength) = assembly.pen(t);
    if (drawn <= 0 || strength <= 0) return;
    Offset? at(Vec2 p) {
      final seen = space.place(Vec3(p.x, p.y, 0));
      return seen == null ? null : painter.place(seen);
    }

    final strokes = assembly.design.sketch.strokes;
    final total = strokes.fold<int>(0, (n, s) => n + s.samples.length);
    var left = (total * drawn).round();
    final glow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 9
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = pen.withValues(alpha: 0.16 * strength);
    final ink = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = pen.withValues(alpha: strength);
    Offset? tip;
    for (final stroke in strokes) {
      if (left <= 0) break;
      final path = Path();
      var begun = false;
      for (final sample in stroke.samples.take(left)) {
        final p = at(sample.at);
        if (p == null) continue;
        begun ? path.lineTo(p.dx, p.dy) : path.moveTo(p.dx, p.dy);
        begun = true;
        tip = p;
      }
      left -= stroke.samples.length;
      canvas
        ..drawPath(path, glow)
        ..drawPath(path, ink);
    }
    if (tip != null && drawn < 1) {
      canvas
        ..drawCircle(tip, 9, Paint()..color = pen.withValues(alpha: 0.3))
        ..drawCircle(tip, 4, Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(_StagePainter old) =>
      old.assembly != assembly ||
      old.clock != clock ||
      old.top != top ||
      old.bottom != bottom;
}
