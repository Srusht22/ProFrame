import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'logo_motion.dart';

/// The shapes of the application's mark, in a 200 × 200 square: a drill
/// press standing over a frame that holds a door, a window and a sliding
/// panel, and a hand drill at work on the frame's side.
///
/// Each is the `d` of an SVG path, because the mark is drawn in two places
/// that cannot share code — here, and on the page the browser shows before
/// the application has arrived (`web/index.html`) — and is to be one mark.
/// `test/app/the_logo_test.dart` holds the page to these very strings.
abstract final class LogoShapes {
  static const base =
      'M14 173 H190 Q194 173 194 177 V181 Q194 185 190 185 H14 Q10 185 10 181 '
      'V177 Q10 173 14 173 Z';
  static const column = 'M24 44 H37 V173 H24 Z';
  static const head =
      'M20 14 H50 Q56 14 58 20 H108 Q117 20 117 29 V38 Q117 47 108 47 H22 '
      'Q14 47 14 39 V20 Q14 14 20 14 Z';
  static const quill = 'M83 45 H97 V55 H83 Z';
  static const chuck = 'M81 57 H99 L95.5 69 H84.5 Z';
  static const bit = 'M87.6 69 H92.4 V77 L90 82 L87.6 77 Z';

  static const sill = 'M48 168 H130 V173 H48 Z';
  static const jambLeft = 'M48 82 H53 V173 H48 Z';
  static const jambRight = 'M125 82 H130 V173 H125 Z';
  static const rail = 'M48 82 H130 V87 H48 Z';
  static const mullion = 'M82 87 H86 V168 H82 Z';
  static const transom = 'M86 125 H125 V129 H86 Z';

  static const drillGrip = 'M165 124 H183 L187 154 H168 Z';
  static const drillTrigger = 'M164 127 Q156 131 161 138 L166 137 Z';
  static const drillBattery =
      'M164 153 H190 Q194 153 194 157 V166 Q194 170 190 170 H164 '
      'Q160 170 160 166 V157 Q160 153 164 153 Z';
  static const drillBody =
      'M157 99 H178 Q193 99 193 112 Q193 125 178 125 H157 Z';
  static const drillChuck = 'M155 103.5 V120.5 L145 116.5 V107.5 Z';
  static const drillBit = 'M145 109.8 V114.2 H136 L131 112 L136 109.8 Z';

  /// Every shape that is the same wherever the mark is drawn.
  static const all = [
    base, column, head, quill, chuck, bit, //
    sill, jambLeft, jambRight, rail, mullion, transom, //
    drillGrip, drillTrigger, drillBattery, drillBody, drillChuck, drillBit,
  ];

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
/// of the building of it.
abstract final class LogoTiming {
  static const base = Interval(0, 0.16, curve: Curves.easeOutCubic);
  static const column = Interval(0.08, 0.26, curve: Curves.easeOutCubic);
  static const head = Interval(0.2, 0.38, curve: Curves.easeOutBack);
  static const wheel = Interval(0.32, 0.52, curve: Curves.easeOutBack);

  static const sill = Interval(0.26, 0.38, curve: Curves.easeOutCubic);
  static const jambs = Interval(0.32, 0.46, curve: Curves.easeOutCubic);
  static const rail = Interval(0.38, 0.52, curve: Curves.easeOutCubic);
  static const bars = Interval(0.44, 0.56, curve: Curves.easeOutCubic);

  static const door = Interval(0.5, 0.64, curve: Curves.easeOutCubic);
  static const window = Interval(0.56, 0.7, curve: Curves.easeOutCubic);
  static const sliding = Interval(0.62, 0.76, curve: Curves.easeOutCubic);

  /// The chuck coming down onto the frame, its wheel turning to bring it.
  static const quill = Interval(0.66, 0.84, curve: Curves.easeInOutCubic);

  /// The hand drill coming in from the side.
  static const drill = Interval(0.74, 0.94, curve: Curves.easeOutCubic);

  /// The glint where the two bits meet the frame.
  static const glint = Interval(0.86, 1);

  static const all = [
    base, column, head, wheel, sill, jambs, rail, bars, //
    door, window, sliding, quill, drill, glint,
  ];
}

/// The application's mark, painted.
///
/// [build] is how far it has been put together, a part at a time, and
/// [working] how far through showing how it works: the door turning on its
/// hinge, the window tilting, the panel running along its track, the two
/// bits spinning. At 1 and 1 — what it is without either said — it is the
/// finished mark, still.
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
  static const _light = Color(0xFFFFF6D6);

  /// The square the mark fills, a little inside the 200 × 200 it is drawn in.
  static const bounds = Rect.fromLTRB(4, 2, 200, 198);

  static final _gold = Paint()
    ..shader = const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        Color(0xFFFFF4CC),
        Color(0xFFE9CF8B),
        Color(0xFFFFF1C2),
        Color(0xFFCDAA5C),
        Color(0xFFF6E3A8),
      ],
      stops: [0, 0.28, 0.5, 0.74, 1],
    ).createShader(const Rect.fromLTRB(10, 10, 194, 186));
  static final _pale = Paint()..color = _light;

  static Paint _line(double width, [Color colour = dark, double alpha = 1]) =>
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = colour.withValues(alpha: alpha);

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(size.width / bounds.width, size.height / bounds.height)
      ..translate(-bounds.left, -bounds.top);

    // How far the two bits have turned: a few turns as they bite, and a few
    // more while the rest is working.
    final turned =
        3 * LogoTiming.quill.transform(build) +
        5 * Curves.easeOut.transform(working.clamp(0.0, 1.0));

    _part(canvas, LogoTiming.column, (c, t) {
      c
        ..translate(0, 173 * (1 - t))
        ..scale(1, math.max(t, 0.001));
      _solid(c, LogoShapes.column);
      if (!detail) return;
      for (var y = 53.0; y < 168; y += 5.4) {
        c.drawLine(Offset(30.5, y), Offset(30.5, y + 0.6), _line(2, dark, .45));
      }
    });
    _part(canvas, LogoTiming.head, (c, t) {
      final down = LogoTiming.quill.transform(build);
      c
        ..translate(0, -34 * (1 - t))
        ..save()
        ..translate(0, -11 * (1 - down));
      _bitAndChuck(c, turned);
      c.restore();
      _solid(c, LogoShapes.head);
      if (detail) {
        for (final y in [22.0, 27.0, 32.0]) {
          c.drawLine(Offset(22, y), Offset(44, y), _line(2, dark, .7));
        }
      }
    });
    _part(canvas, LogoTiming.wheel, _wheel);

    _frame(canvas);

    _part(canvas, LogoTiming.drill, (c, t) {
      c.translate(56 * (1 - t), 0);
      _drill(c, turned);
    });
    _part(canvas, LogoTiming.base, (c, t) {
      c
        ..translate(102 * (1 - t), 0)
        ..scale(math.max(t, 0.001), 1);
      _solid(c, LogoShapes.base);
      if (detail) {
        c.drawLine(
          const Offset(16, 176),
          const Offset(188, 176),
          _line(1, Colors.white, .5),
        );
      }
    });

    final glint = LogoTiming.glint.transform(build);
    if (glint > 0 && glint < 1) {
      final strength = math.sin(glint * math.pi);
      _star(canvas, const Offset(90, 82), 13 * strength, strength);
      _star(canvas, const Offset(130, 112), 10 * strength, strength);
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
        const Rect.fromLTRB(-60, -60, 260, 260),
        Paint()..color = Colors.black.withValues(alpha: shown),
      );
    } else {
      canvas.save();
    }
    draw(canvas, share);
    canvas.restore();
  }

  void _solid(Canvas c, String d, {bool parted = false, Paint? paint}) {
    final path = LogoShapes.pathOf(d);
    c.drawPath(path, paint ?? _gold);
    // Where two gold parts meet, the ground shows between them.
    if (parted) c.drawPath(path, _line(1.6));
  }

  void _bitAndChuck(Canvas c, double turned) {
    _solid(c, LogoShapes.quill);
    _solid(c, LogoShapes.chuck);
    _solid(c, LogoShapes.bit, paint: _pale);
    if (!detail) return;
    for (final (a, b) in const [
      (Offset(86, 60), Offset(87.4, 67)),
      (Offset(90, 60), Offset(90, 67)),
      (Offset(94, 60), Offset(92.6, 67)),
    ]) {
      c.drawLine(a, b, _line(1.2));
    }
    // The flutes run down the bit as it turns.
    c
      ..save()
      ..clipPath(LogoShapes.pathOf(LogoShapes.bit));
    for (var i = -1; i < 4; i++) {
      final y = 68 + 4 * (i + turned % 1);
      c.drawLine(Offset(87, y + 2.2), Offset(93, y), _line(1.1));
    }
    c.restore();
  }

  /// The three-spoked wheel that brings the chuck down, turned as it does.
  void _wheel(Canvas c, double t) {
    const hub = Offset(104, 33);
    final down = LogoTiming.quill.transform(build);
    final turn = -2.6 * (1 - t) - 2 * math.pi / 3 * (1 - down);
    c
      ..translate(hub.dx, hub.dy)
      ..scale(math.max(t, 0.001))
      ..rotate(turn);
    final ends = [
      for (final degrees in const [-42, 78, 198])
        Offset.fromDirection(degrees * math.pi / 180, 27),
    ];
    for (final end in ends) {
      c.drawLine(Offset.zero, end, _line(6));
    }
    for (final end in ends) {
      c.drawLine(Offset.zero, end, _line(detail ? 3 : 3.8, _light));
      _knob(c, end, 4.6);
    }
    _knob(c, Offset.zero, 6.5);
  }

  void _knob(Canvas c, Offset at, double radius) {
    final circle = Rect.fromCircle(center: at, radius: radius);
    c
      ..drawCircle(
        at,
        radius,
        Paint()
          ..shader = const RadialGradient(
            center: Alignment(-0.3, -0.4),
            radius: 0.8,
            colors: [Colors.white, Color(0xFFF6E3A8), Color(0xFFC4A052)],
            stops: [0, 0.5, 1],
          ).createShader(circle),
      )
      ..drawCircle(at, radius, _line(1.6));
  }

  /// The frame's sides in from their own sides, and then what it holds.
  void _frame(Canvas canvas) {
    _part(canvas, LogoTiming.door, _door);
    _part(canvas, LogoTiming.window, _window);
    _part(canvas, LogoTiming.sliding, _sliding);
    void side(Interval when, Offset from, List<String> shapes) =>
        _part(canvas, when, (c, t) {
          c.translate(from.dx * (1 - t), from.dy * (1 - t));
          for (final d in shapes) {
            _solid(c, d);
          }
        });
    side(LogoTiming.sill, const Offset(0, 14), const [LogoShapes.sill]);
    side(LogoTiming.jambs, const Offset(-22, 0), const [LogoShapes.jambLeft]);
    side(LogoTiming.jambs, const Offset(22, 0), const [LogoShapes.jambRight]);
    side(LogoTiming.rail, const Offset(0, -18), const [LogoShapes.rail]);
    side(LogoTiming.bars, const Offset(0, -12), const [LogoShapes.mullion]);
    side(LogoTiming.bars, const Offset(16, 0), const [LogoShapes.transom]);
  }

  static const _doorBay = Rect.fromLTRB(55, 89, 80, 166);
  static const _windowBay = Rect.fromLTRB(88, 89, 123, 123);
  static const _slidingBay = Rect.fromLTRB(88, 131, 123, 166);

  void _door(Canvas c, double t) {
    c.drawRect(_doorBay, Paint()..color = const Color(0xFF012B26));
    final leaf = LaunchMotion.doorLeaf(
      hingeX: _doorBay.left,
      top: _doorBay.top,
      bottom: _doorBay.bottom,
      width: _doorBay.width * t,
      angle: LaunchMotion.doorAngle(working),
      viewer: 130,
    );
    c.drawPath(
      Path()..addPolygon(leaf, true),
      Paint()
        ..shader =
            const LinearGradient(colors: [Color(0xFFFFF8E0), Color(0xFFE2C680)])
                .createShader(
                  Rect.fromLTRB(
                    leaf[0].dx,
                    leaf[0].dy,
                    leaf[1].dx + .01,
                    leaf[3].dy,
                  ),
                ),
    );
    // On the leaf, [u] across and [v] down it, wherever it has turned to.
    Offset on(double u, double v) => Offset.lerp(
      Offset.lerp(leaf[0], leaf[1], u),
      Offset.lerp(leaf[3], leaf[2], u),
      v,
    )!;
    if (detail) {
      for (final (top, bottom) in const [(0.09, 0.42), (0.5, 0.91)]) {
        c.drawPath(
          Path()..addPolygon([
            on(0.2, top),
            on(0.8, top),
            on(0.8, bottom),
            on(0.2, bottom),
          ], true),
          Paint()..color = dark.withValues(alpha: 0.28),
        );
      }
    }
    c.drawCircle(on(0.87, 0.53), detail ? 1.7 : 2.4, Paint()..color = dark);
  }

  static Paint _glass(Rect r) => Paint()
    ..shader = const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0x80CFEDE4), Color(0x297FC4B4)],
    ).createShader(r);

  static Paint _goldLine(double width) => Paint()
    ..shader = _gold.shader
    ..style = PaintingStyle.stroke
    ..strokeWidth = width;

  void _window(Canvas c, double t) {
    c.translate(0, -16 * (1 - t));
    final sash = LaunchMotion.windowSash(
      _windowBay,
      LaunchMotion.windowTilt(working),
      130,
    );
    final outline = Path()..addPolygon(sash, true);
    Offset on(double u, double v) => Offset.lerp(
      Offset.lerp(sash[0], sash[1], u),
      Offset.lerp(sash[3], sash[2], u),
      v,
    )!;
    c.drawPath(outline, _glass(_windowBay));
    // The light across the glass: passing over it once, and then resting.
    final sweep = LaunchMotion.sweep(working);
    final at = working >= 1 ? 0.4 : sweep;
    c
      ..save()
      ..clipPath(outline)
      ..drawPath(
        Path()..addPolygon([
          on(at + 0.05, 0),
          on(at + 0.22, 0),
          on(at - 0.16, 1),
          on(at - 0.33, 1),
        ], true),
        Paint()..color = Colors.white.withValues(alpha: 0.28),
      )
      ..restore();
    final bars = _goldLine(2);
    c
      ..drawLine(on(0.5, 0), on(0.5, 1), bars)
      ..drawLine(on(0, 0.5), on(1, 0.5), bars)
      ..drawPath(outline, _goldLine(2.4));
  }

  void _sliding(Canvas c, double t) {
    c.translate(16 * (1 - t), 0);
    const width = 21.0;
    final fixed = Rect.fromLTWH(
      _slidingBay.left,
      _slidingBay.top,
      width,
      _slidingBay.height,
    );
    final along =
        LaunchMotion.slide(working) * (_slidingBay.width - width) * 0.35;
    final panel = fixed.shift(Offset(_slidingBay.width - width - along, 0));
    c
      ..drawRect(fixed, _glass(fixed))
      ..drawRect(fixed, _goldLine(2))
      ..drawRect(panel, _glass(panel))
      ..drawRect(panel, _goldLine(2.4))
      ..drawLine(
        panel.centerLeft + const Offset(4.2, -4.5),
        panel.centerLeft + const Offset(4.2, 4.5),
        _line(2.2, _light),
      );
  }

  void _drill(Canvas c, double turned) {
    _solid(c, LogoShapes.drillGrip);
    _solid(c, LogoShapes.drillTrigger, paint: _pale);
    _solid(c, LogoShapes.drillBattery, parted: true);
    _solid(c, LogoShapes.drillBit, paint: _pale);
    _solid(c, LogoShapes.drillChuck);
    _solid(c, LogoShapes.drillBody, parted: true);
    if (!detail) return;
    void lines(double width, double alpha, List<(Offset, Offset)> all) {
      for (final (a, b) in all) {
        c.drawLine(a, b, _line(width, dark, alpha));
      }
    }

    lines(1.2, 1, const [
      (Offset(147, 110), Offset(153, 110)),
      (Offset(147, 114), Offset(153, 114)),
    ]);
    lines(2, .7, const [
      (Offset(176, 106), Offset(186, 106)),
      (Offset(176, 112), Offset(188, 112)),
      (Offset(176, 118), Offset(186, 118)),
    ]);
    lines(1.6, .5, const [
      (Offset(170, 133), Offset(181, 133)),
      (Offset(171, 139), Offset(182, 139)),
      (Offset(172, 145), Offset(183, 145)),
    ]);
    lines(2, .6, const [(Offset(168, 161.5), Offset(182, 161.5))]);
    c
      ..save()
      ..clipPath(LogoShapes.pathOf(LogoShapes.drillBit));
    for (var i = -1; i < 5; i++) {
      final x = 130 + 3.6 * (i + turned % 1);
      c.drawLine(Offset(x, 114.6), Offset(x + 2, 109.4), _line(1));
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
          ..color = AppTheme.accent.withValues(alpha: 0.35 * strength)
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
