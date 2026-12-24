import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'logo_motion.dart';

/// The shapes of the application's mark, in a 200 × 200 square: a calliper
/// measuring a door and a window held between its jaws, with a drill bit
/// for the rod at its end.
///
/// Each is the `d` of an SVG path, because the mark is drawn in two places
/// that cannot share code — here, and on the page the browser shows before
/// the application has arrived (`web/index.html`) — and is to be one mark.
/// `test/app/the_logo_test.dart` holds the page to these very strings.
abstract final class LogoShapes {
  /// The calliper's beam and the jaw that is one with it.
  static const beam =
      'M3 30.5 H131 V53.5 H35.5 V175 Q35.5 178 33 176 L20.5 164.6 '
      'Q19.5 163.6 19.5 162 V67.5 H3 Q0.5 67.5 0.5 65 V33 Q0.5 30.5 3 30.5 Z';

  /// The jaw that runs along the beam.
  static const jaw =
      'M135 22.5 H162 Q164.5 22.5 164.5 25 V63 Q164.5 65.5 162 65.5 H150.5 '
      'V162 Q150.5 163.6 149.5 164.6 L137 176 Q134.5 178 134.5 175 V65.5 '
      'Q132.5 65.5 132.5 63 V25 Q132.5 22.5 135 22.5 Z';

  static const doorFrame = 'M41 66 H84 V172 H79.5 V70.5 H45.5 V172 H41 Z';
  static const doorLeaf = 'M47 72 H79 V172 H47 Z';

  /// The window with its six panes cut out of it: they run the other way
  /// round, so what is behind the mark shows through them.
  static const window =
      'M88 66 H129 V172 H88 Z '
      'M92.5 70.5 V100.5 H106.8 V70.5 Z M110.2 70.5 V100.5 H124.5 V70.5 Z '
      'M92.5 104 V134 H106.8 V104 Z M110.2 104 V134 H124.5 V104 Z '
      'M92.5 137.5 V167.5 H106.8 V137.5 Z '
      'M110.2 137.5 V167.5 H124.5 V137.5 Z';

  static const bit = 'M167.5 36.2 H194.5 L201.5 42 L194.5 47.8 H167.5 Z';

  /// Every shape that is the same wherever the mark is drawn.
  static const all = [beam, jaw, doorFrame, doorLeaf, window, bit];

  static final _read = <String, Path>{};

  /// The path [d] writes: absolute moves, lines and quadratic curves, which
  /// is all the mark is made of.
  static Path pathOf(String d) => _read.putIfAbsent(d, () {
    final path = Path();
    var x = 0.0, y = 0.0;
    for (final step in RegExp('([MHVLQZ])([^MHVLQZ]*)').allMatches(d)) {
      final n = [
        for (final f in RegExp(r'-?[\d.]+').allMatches(step.group(2)!))
          double.parse(f.group(0)!),
      ];
      switch (step.group(1)) {
        case 'M':
          path.moveTo(x = n[0], y = n[1]);
        case 'H':
          path.lineTo(x = n[0], y);
        case 'V':
          path.lineTo(x, y = n[0]);
        case 'L':
          path.lineTo(x = n[0], y = n[1]);
        case 'Q':
          path.quadraticBezierTo(n[0], n[1], x = n[2], y = n[3]);
        case 'Z':
          path.close();
      }
    }
    return path;
  });
}

/// The parts of the mark in the order they come together, each as a share
/// of the building of it: what measures, then what it measures, and the
/// drill bit last.
abstract final class LogoTiming {
  static const beam = Interval(0, 0.24, curve: Curves.easeOutCubic);

  /// The measure along the beam, a mark at a time.
  static const marks = Interval(0.14, 0.42);
  static const jaw = Interval(0.28, 0.5, curve: Curves.easeOutCubic);

  static const doorFrame = Interval(0.42, 0.58, curve: Curves.easeOutCubic);

  /// The door hung in its frame, and opening.
  static const door = Interval(0.52, 0.82, curve: Curves.easeInOutCubic);
  static const window = Interval(0.6, 0.76, curve: Curves.easeOutCubic);

  /// The bit turning in at the end of it.
  static const bit = Interval(0.74, 0.94, curve: Curves.easeOutCubic);

  /// The glint at its point.
  static const glint = Interval(0.86, 1);

  static const all = [
    beam, marks, jaw, doorFrame, door, window, bit, glint, //
  ];
}

/// The application's mark, painted.
///
/// [build] is how far it has been put together, a part at a time, and
/// [working] how far through showing how it works: the jaw running out
/// along the beam and closing again, the door opening wider, the window
/// tilting, the bit turning. At 1 and 1 — what it is without either said —
/// it is the finished mark, still.
class BrandLogoPainter extends CustomPainter {
  final double build;
  final double working;

  /// The fine lines on it. Off, for a mark too small to show them.
  final bool detail;

  const BrandLogoPainter({
    this.build = 1,
    this.working = 1,
    this.detail = true,
  });

  static const dark = AppTheme.primary;

  /// The two colours it is made of: pearl for what measures, and rose gold
  /// for what is measured and the bit.
  static const pearl = [
    Color(0xFFFFFFFF),
    Color(0xFFF3EDE0),
    Color(0xFFFFFFFF),
    Color(0xFFDCD2BE),
  ];
  static const rose = [
    Color(0xFFFFE3D6),
    Color(0xFFE3A48F),
    Color(0xFFFBD3C3),
    Color(0xFFB9705E),
  ];

  /// The square the mark fills, about the middle of what is drawn.
  static const bounds = Rect.fromLTRB(-1, -2, 203, 202);

  static Paint _metal(List<Color> colours) => Paint()
    ..shader = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: colours,
      stops: const [0, 0.35, 0.55, 1],
    ).createShader(const Rect.fromLTRB(10, 10, 190, 190));
  static final _pearl = _metal(pearl);
  static final _rose = _metal(rose);

  static Paint _line(double width) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..color = dark;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(size.width / bounds.width, size.height / bounds.height)
      ..translate(-bounds.left, -bounds.top);

    // The jaw runs along the beam and carries the bit with it; the beam runs
    // on to wherever the jaw has got to.
    final out = LaunchMotion.jaw(working);
    _part(canvas, LogoTiming.beam, (c, t) {
      c.translate(-46 * (1 - t), 0);
      _solid(c, LogoShapes.beam, _pearl);
      if (out > 0) {
        c.drawRect(Rect.fromLTRB(130, 30.5, 131 + out, 53.5), _pearl);
      }
      _marks(c);
    });
    _part(canvas, LogoTiming.doorFrame, (c, t) {
      c.translate(0, 18 * (1 - t));
      _solid(c, LogoShapes.doorFrame, _rose);
    });
    _part(canvas, LogoTiming.door, _door);
    _part(canvas, LogoTiming.window, _window);

    _part(canvas, LogoTiming.jaw, (c, t) {
      c.translate(46 * (1 - t) + out, 0);
      _solid(c, LogoShapes.jaw, _pearl);
      for (final y in const [33.5, 40.5, 47.5]) {
        c.drawLine(Offset(142.5, y), Offset(154.5, y), _line(detail ? 3 : 3.6));
      }
    });
    _part(canvas, LogoTiming.bit, (c, t) {
      c.translate(36 * (1 - t) + out, 0);
      _bit(c);
    });

    final glint = LogoTiming.glint.transform(build);
    if (glint > 0 && glint < 1) {
      final strength = math.sin(glint * math.pi);
      _star(canvas, const Offset(200, 42), 13 * strength, strength);
      _star(canvas, const Offset(8, 33), 10 * strength, strength);
    }
    canvas.restore();
  }

  /// One part on its way in, faded up over the first of its way.
  void _part(
    Canvas canvas,
    Interval when,
    void Function(Canvas c, double t) draw,
  ) {
    final share = when.transform(build);
    final along = ((build - when.begin) / (when.end - when.begin)).clamp(0, 1);
    if (along <= 0) return;
    final shown = (along * 2.5).clamp(0.0, 1.0);
    if (shown < 1) {
      canvas.saveLayer(
        const Rect.fromLTRB(-60, -60, 270, 260),
        Paint()..color = Colors.black.withValues(alpha: shown),
      );
    } else {
      canvas.save();
    }
    draw(canvas, share);
    canvas.restore();
  }

  void _solid(Canvas c, String d, Paint paint) =>
      c.drawPath(LogoShapes.pathOf(d), paint);

  /// The measure cut along the top of the beam, every fifth mark a long one.
  /// Too small to see each of them, every second one is left off.
  void _marks(Canvas c) {
    const count = 13;
    final cut = LogoTiming.marks.transform(build) * count;
    for (var i = 0; i < count; i += detail ? 1 : 2) {
      final share = (cut - i).clamp(0.0, 1.0);
      if (share == 0) return;
      final deep = (i % 5 == 0 ? 12.0 : 6.6) * share;
      final width = detail ? 2.0 : 3.4;
      c.drawRect(
        Rect.fromLTWH(40.8 + 7.2 * i - width / 2, 30, width, deep + 0.5),
        Paint()..color = dark,
      );
    }
  }

  void _door(Canvas c, double t) {
    final leaf = LaunchMotion.doorLeaf(
      hingeX: 47,
      top: 72,
      bottom: 172,
      width: 32,
      angle: LaunchMotion.doorAngle(working) * t,
      viewer: LaunchMotion.doorViewer,
      eye: 172,
    );
    c.drawPath(Path()..addPolygon(leaf, true), _rose);
    // On the leaf, 0.82 across and 0.56 down it, wherever it has turned to.
    final handle = Offset.lerp(
      Offset.lerp(leaf[0], leaf[1], 0.82),
      Offset.lerp(leaf[3], leaf[2], 0.82),
      0.56,
    )!;
    c.drawCircle(handle, detail ? 2 : 2.8, Paint()..color = dark);
  }

  void _window(Canvas c, double t) {
    const all = Rect.fromLTRB(88, 66, 129, 172);
    c
      ..translate(0, -22 * (1 - t))
      ..transform(
        LaunchMotion.windowTurn(
          all,
          LaunchMotion.windowTilt(working),
          LaunchMotion.doorViewer,
        ).storage,
      );
    _solid(c, LogoShapes.window, _rose);
    // Light passing across the glass, once.
    final at = LaunchMotion.sweep(working);
    if (at <= -0.35 || at >= 1.35) return;
    Offset on(double u, double v) =>
        Offset(all.left + all.width * u, all.top + all.height * v);
    c
      ..save()
      ..clipRect(all.deflate(4.5))
      ..drawPath(
        Path()..addPolygon([
          on(at + 0.05, 0),
          on(at + 0.35, 0),
          on(at - 0.05, 1),
          on(at - 0.35, 1),
        ], true),
        Paint()..color = Colors.white.withValues(alpha: 0.35),
      )
      ..restore();
  }

  /// The bit, its flutes running along it as it turns: a few turns as it
  /// comes in, and a few more while the rest is working.
  void _bit(Canvas c) {
    final turned =
        3 * LogoTiming.bit.transform(build) +
        5 * Curves.easeOut.transform(working.clamp(0.0, 1.0));
    _solid(c, LogoShapes.bit, _rose);
    c
      ..save()
      ..clipPath(LogoShapes.pathOf(LogoShapes.bit));
    const pitch = 11.0;
    for (var i = -1; i < 4; i++) {
      final x = 165.2 + pitch * (i + turned % 1);
      c.drawPath(
        Path()
          ..moveTo(x + 6.8, 49)
          ..cubicTo(x + 6.8, 43, x, 41, x, 35),
        _line(detail ? 2.3 : 2.8),
      );
    }
    c.restore();
  }

  /// A four-pointed glint.
  void _star(Canvas c, Offset at, double reach, double strength) {
    final path = Path()..moveTo(at.dx, at.dy - reach);
    for (final to in [
      at + Offset(reach, 0),
      at + Offset(0, reach),
      at + Offset(-reach, 0),
      at + Offset(0, -reach),
    ]) {
      path.quadraticBezierTo(at.dx, at.dy, to.dx, to.dy);
    }
    c
      ..drawCircle(
        at,
        reach * 0.9,
        Paint()
          ..color = rose[2].withValues(alpha: 0.35 * strength)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      )
      ..drawPath(path, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(BrandLogoPainter old) =>
      old.build != build || old.working != working || old.detail != detail;
}

/// The mark [size] across, still: the fine lines on it only where they are
/// big enough to be seen.
class BrandLogo extends StatelessWidget {
  final double size;

  const BrandLogo({super.key, required this.size});

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: BrandLogoPainter(detail: size >= 72),
  );
}
