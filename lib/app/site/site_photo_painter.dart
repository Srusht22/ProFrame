import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../domain/dimensions/units.dart';
import '../../domain/geometry/polygon.dart';
import '../../domain/geometry/vec2.dart';
import '../../domain/model/design.dart';
import '../../domain/model/design_geometry.dart';
import '../../domain/model/elements.dart';
import '../../domain/model/infill.dart';
import '../../domain/model/materials.dart';
import '../../domain/site/site_photo.dart';
import '../../domain/site/site_plan.dart';
import '../canvas/view_transform.dart';
import '../theme/app_theme.dart';
import 'design_in_place.dart';

/// What a label on the photograph is of: a side of the place, a measuring
/// line or a note.
typedef SiteTarget = ({String id, SiteSide? side});

/// A label where it is written, which is also where it is tapped.
class SiteLabel {
  final SiteTarget target;
  final String text;
  final Rect box;

  /// Whether it is a size nobody has written yet.
  final bool isAsking;

  const SiteLabel(this.target, this.text, this.box, {this.isAsking = false});
}

/// Where everything marked on [photo] is on the screen: one answer, for what
/// is drawn and for what can be tapped.
class SiteLayout {
  final SitePhoto photo;
  final ViewTransform view;

  /// The room there is, which no label is written outside of.
  final Size room;

  /// Whether the design is shown in the place: then nothing is written or
  /// gripped over it, so all of it is seen, its handle too.
  final bool designShown;

  /// What glass and a panel are called, written on each part that is one.
  final ({String glass, String panel})? names;

  SiteLayout(
    this.photo,
    this.view,
    this.room, {
    this.designShown = false,
    this.names,
  });

  /// What is marked inside the place, while it is shown.
  Design? get plan => designShown ? null : photo.place?.plan;

  late final _laid = switch (plan) {
    final plan? => SitePlan.laidIn(plan, photo.place!),
    null => null,
  };

  /// Whether what is inside the place can be drawn in it as it is marked.
  bool get hasPlan => _laid != null;

  /// A point of the plan, on the screen.
  Offset laid(Vec2 at) => on(_laid!.onto.apply(at));

  /// A shape of the plan, on the screen.
  Path laidPath(Polygon shape) =>
      Path()..addPolygon([for (final c in shape.corners) laid(c)], true);

  /// Where [at] is on the plan.
  Vec2? planAt(Offset at) => _laid?.back.apply(view.toSheet(at));

  /// The line inside the place under [at], with a finger's margin.
  DividerElement? barAt(Offset at) {
    if (!hasPlan) return null;
    DividerElement? found;
    var nearest = 16.0;
    for (final bar in plan!.dividers) {
      final a = laid(bar.a), along = laid(bar.b) - a;
      final long = along.distanceSquared;
      if (long < 1) continue;
      final t = ((at - a).dx * along.dx + (at - a).dy * along.dy) / long;
      final far = (a + along * t.clamp(0.0, 1.0) - at).distance;
      if (far < nearest) {
        nearest = far;
        found = bar;
      }
    }
    return found;
  }

  static const inkOnLabel = AppTheme.accent;
  static const ink = AppTheme.primary;

  static TextPainter words(String text, {double most = 240}) => TextPainter(
    text: TextSpan(
      text: text,
      style: const TextStyle(
        fontFamily: 'Noto Sans',
        fontFamilyFallback: ['Noto Sans Arabic'],
        fontSize: 14,
        height: 1.2,
        fontWeight: FontWeight.w700,
        color: inkOnLabel,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
    ),
    textDirection: _isRightToLeft(text) ? TextDirection.rtl : TextDirection.ltr,
    maxLines: 3,
    ellipsis: '…',
  )..layout(maxWidth: most);

  static bool _isRightToLeft(String text) =>
      RegExp(r'^[^A-Za-z]*[\u0590-\u08FF]').hasMatch(text);

  static String size(double? mm) =>
      mm == null ? '? ${Units.symbol}' : Units.label(mm);

  Offset on(Vec2 at) => view.toScreen(at);

  List<Offset> get corners => [
    if (photo.place case final place?)
      for (final c in place.corners) on(c),
  ];

  late final List<SiteLabel> labels = _labels();

  List<SiteLabel> _labels() {
    final out = <SiteLabel>[];
    void put(SiteTarget target, String text, Offset at, {bool asks = false}) {
      final wide = words(text);
      final box = Rect.fromCenter(
        center: at,
        width: wide.width + 18,
        height: wide.height + 10,
      );
      // Whole while what it is about is on the screen, however near the
      // edge that is.
      final seen = (Offset.zero & room).contains(at);
      double held(double from, double long, double most) =>
          from.clamp(4.0, math.max(4.0, most - long - 4));
      out.add(
        SiteLabel(
          target,
          text,
          seen
              ? Offset(
                      held(box.left, box.width, room.width),
                      held(box.top, box.height, room.height),
                    ) &
                    box.size
              : box,
          isAsking: asks,
        ),
      );
    }

    if (photo.place case final place? when !designShown) {
      for (final side in SiteSide.values) {
        final mm = place.sizes[side];
        // The width and the height are asked for once each, along the top
        // and down the left. The other two sides, for a hole in a wall that
        // is not square, are there to tap and ask nothing.
        final asked = side == SiteSide.top || side == SiteSide.left;
        final (a, b) = place.ends(side);
        put(
          (id: SitePlace.id, side: side),
          mm == null && !asked ? '+' : size(mm),
          (on(a) + on(b)) / 2,
          asks: mm == null,
        );
      }
    }
    for (final line in photo.lines) {
      put(
        (id: line.id, side: null),
        size(line.valueMm),
        (on(line.a) + on(line.b)) / 2,
        asks: line.valueMm == null,
      );
    }
    for (final note in photo.notes) {
      put((id: note.id, side: null), note.text, on(note.at));
    }
    return out;
  }

  /// The label under [at], the last drawn first, with a finger's margin.
  SiteLabel? labelAt(Offset at) {
    for (final label in labels.reversed) {
      if (label.box.inflate(8).contains(at)) return label;
    }
    return null;
  }
}

/// The photograph itself, and the design standing in it where the user has
/// asked to see it: the one is painted with the other, because the glass
/// lets the photograph through.
class SitePicturePainter extends CustomPainter {
  final ui.Image picture;
  final ViewTransform view;
  final DesignInPlace? design;
  final List<Offset> corners;
  final bool moving;

  const SitePicturePainter({
    required this.picture,
    required this.view,
    required this.design,
    required this.corners,
    required this.moving,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..clipRect(Offset.zero & size)
      ..drawImageRect(
        picture,
        Offset.zero & Size(picture.width.toDouble(), picture.height.toDouble()),
        view.origin &
            Size(picture.width * view.scale, picture.height * view.scale),
        Paint()..filterQuality = FilterQuality.medium,
      );
    if (corners.length == 4) design?.paint(canvas, corners, moving: moving);
  }

  @override
  bool shouldRepaint(SitePicturePainter old) =>
      old.picture != picture ||
      !old.view.isSameAs(view) ||
      old.design != design ||
      old.moving != moving ||
      old.corners.length != corners.length ||
      [for (var i = 0; i < corners.length; i++) old.corners[i] != corners[i]]
          .any((moved) => moved);
}

/// What the user marked on the photograph: the place, their measuring lines
/// and their notes, each with its label.
class SiteMarksPainter extends CustomPainter {
  final SiteLayout layout;
  final String? selected;

  /// The line or the corner-to-corner drag being made, on the screen.
  final (Offset, Offset)? drawing;
  final bool drawingPlace;

  /// Whether it is a line being drawn inside the place, and not measured.
  final bool drawingLine;

  /// The parts a finger is going over, on the screen: the ones that will
  /// open together.
  final List<Path> over;

  /// Whether what is marked can be changed, and so has grips.
  final bool canEdit;

  const SiteMarksPainter({
    required this.layout,
    this.selected,
    this.drawing,
    this.drawingPlace = false,
    this.drawingLine = false,
    this.over = const [],
    this.canEdit = true,
  });

  static const _line = 3.0;

  void _stroke(Canvas canvas, Path path, {double alpha = 1}) {
    // Light under dark, so it is seen on a white wall and on a black one.
    canvas
      ..drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = _line + 3
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round
          ..color = const Color(0xFFFFFFFF).withValues(alpha: 0.9 * alpha),
      )
      ..drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = _line
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round
          ..color = SiteLayout.ink.withValues(alpha: alpha),
      );
  }

  void _grip(Canvas canvas, Offset at, {bool large = false}) {
    canvas
      ..drawCircle(at, large ? 9 : 6.5, Paint()..color = SiteLayout.ink)
      ..drawCircle(
        at,
        large ? 6.5 : 4,
        Paint()..color = const Color(0xFFFFFFFF),
      );
  }

  /// A measuring line, with a short bar across each end as a tape is read.
  void _measure(Canvas canvas, Offset a, Offset b) {
    final along = b - a;
    final long = along.distance;
    final path = Path()
      ..moveTo(a.dx, a.dy)
      ..lineTo(b.dx, b.dy);
    if (long > 1) {
      final across = Offset(-along.dy, along.dx) / long * 8;
      for (final end in [a, b]) {
        path
          ..moveTo(end.dx - across.dx, end.dy - across.dy)
          ..lineTo(end.dx + across.dx, end.dy + across.dy);
      }
    }
    _stroke(canvas, path);
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final photo = layout.photo;
    if (photo.place case final place? when !layout.designShown) {
      final at = layout.corners;
      if (layout.hasPlan) _plan(canvas, layout.plan!);
      _stroke(canvas, Path()..addPolygon(at, true));
      if (place.opens case final way?) _opens(canvas, way, at);
      if (canEdit) {
        for (final corner in at) {
          _grip(canvas, corner, large: true);
        }
      }
    }
    for (final line in photo.lines) {
      _measure(canvas, layout.on(line.a), layout.on(line.b));
      if (canEdit && line.id == selected) {
        _grip(canvas, layout.on(line.a), large: true);
        _grip(canvas, layout.on(line.b), large: true);
      }
    }
    if (drawing case (final from, final to)) {
      if (over.isNotEmpty) {
        for (final part in over) {
          _pick(canvas, part);
        }
      } else if (drawingPlace) {
        _stroke(canvas, Path()..addRect(Rect.fromPoints(from, to)));
      } else if (drawingLine) {
        _stroke(
          canvas,
          Path()
            ..moveTo(from.dx, from.dy)
            ..lineTo(to.dx, to.dy),
        );
      } else {
        _measure(canvas, from, to);
      }
    }
    for (final label in layout.labels) {
      _label(canvas, label);
    }
  }

  void _pick(Canvas canvas, Path shape) => canvas
    ..drawPath(shape, Paint()..color = AppTheme.accent.withValues(alpha: 0.35))
    ..drawPath(
      shape,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeJoin = StrokeJoin.round
        ..color = AppTheme.accent,
    );

  /// What is marked inside the place, laid in it as it is seen: every shape
  /// is the one the sheet draws (`DesignGeometry`), so what is on the
  /// photograph is what will be on the sheet.
  void _plan(Canvas canvas, Design plan) {
    final geometry = DesignGeometry.of(plan);
    void outline(Path path, double wide) {
      canvas
        ..drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = wide + 1.6
            ..color = const Color(0xCCFFFFFF),
        )
        ..drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = wide
            ..color = SiteLayout.ink,
        );
    }

    for (final part in Infill.partsOf(plan)) {
      final finish = part.finish;
      canvas.drawPath(
        layout.laidPath(geometry.fillOf(part)),
        Paint()
          ..color = Color(finish.colour).withValues(
            alpha: switch (finish.material) {
              MaterialKind.clearGlass => 0.22,
              MaterialKind.tintedGlass => 0.55,
              MaterialKind.frostedGlass => 0.6,
              _ => 0.88,
            },
          ),
      );
    }
    for (final opening in plan.openings) {
      final section = plan.sectionById(opening.sectionId);
      if (section == null) continue;
      outline(layout.laidPath(geometry.leafOuter(section)), 1.4);
      if (geometry.leafInner(section) case final inner?) {
        outline(layout.laidPath(inner), 1);
      }
    }
    for (final bar in plan.dividers) {
      final body = layout.laidPath(geometry.barBody(bar));
      canvas
        ..drawPath(body, Paint()..color = SiteLayout.ink)
        ..drawPath(
          body,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = const Color(0xFFFFFFFF),
        );
    }
    if (plan.dividerById(selected ?? '') case final bar?) {
      _pick(canvas, layout.laidPath(geometry.barBody(bar)));
    } else if (plan.sectionById(selected ?? '') case final part?) {
      canvas.drawPath(
        layout.laidPath(part.outline),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..color = AppTheme.accent,
      );
    }
    for (final opening in plan.openings) {
      final mark = plan.sketch.byId(opening.fromStrokeId ?? '');
      if (mark == null) continue;
      _stroke(
        canvas,
        Path()
          ..addPolygon([for (final p in mark.points) layout.laid(p)], false),
      );
    }
    for (final piece in plan.hardware) {
      if (plan.isConcealed(piece)) continue;
      for (final shape in geometry.hardwareOf(piece)) {
        final at = layout.laidPath(shape);
        canvas
          ..drawPath(
            at,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3
              ..strokeJoin = StrokeJoin.round
              ..color = const Color(0xFFFFFFFF),
          )
          ..drawPath(at, Paint()..color = SiteLayout.ink);
      }
    }
    final names = layout.names;
    if (names == null) return;
    for (final part in Infill.partsOf(plan)) {
      final at = part.outline;
      final low = Vec2(at.centroid.x, at.bottom - at.height * 0.17);
      final wide =
          (layout.laid(Vec2(at.right, low.y)) -
                  layout.laid(Vec2(at.left, low.y)))
              .distance;
      final tall =
          (layout.laid(Vec2(low.x, at.bottom)) -
                  layout.laid(Vec2(low.x, at.top)))
              .distance;
      final name = SiteLayout.words(
        Infill.isPanel(part.finish) ? names.panel : names.glass,
      );
      if (name.width + 20 > wide || tall < name.height * 2.4) continue;
      final box = Rect.fromCenter(
        center: layout.laid(low),
        width: name.width + 14,
        height: name.height + 4,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, const Radius.circular(7)),
        Paint()..color = const Color(0xB30B1512),
      );
      name.paint(canvas, box.topLeft + const Offset(7, 2));
    }
  }

  void _label(Canvas canvas, SiteLabel label) {
    final chosen = selected != null && label.target.id == selected;
    final shape = RRect.fromRectAndRadius(label.box, const Radius.circular(9));
    canvas
      ..drawRRect(
        shape.inflate(chosen ? 3 : 1.5),
        Paint()..color = chosen ? AppTheme.accent : const Color(0xFFFFFFFF),
      )
      ..drawRRect(
        shape,
        Paint()
          ..color = label.isAsking
              ? SiteLayout.ink.withValues(alpha: 0.82)
              : SiteLayout.ink,
      );
    SiteLayout.words(label.text)
        .paint(canvas, label.box.topLeft + const Offset(9, 5));
  }

  /// The mark of how it opens, in the middle of the place: the one the user
  /// would draw.
  void _opens(Canvas canvas, SiteOpening way, List<Offset> at) {
    final middle = at.reduce((a, b) => a + b) / 4;
    final r =
        math.min((at[1] - at[0]).distance, (at[3] - at[0]).distance) * 0.14;
    Offset by(double x, double y) => middle + Offset(x * r, y * r);
    final points = switch (way) {
      SiteOpening.left => [by(0.6, -1), by(-0.6, 0), by(0.6, 1)],
      SiteOpening.right => [by(-0.6, -1), by(0.6, 0), by(-0.6, 1)],
      SiteOpening.up => [by(-1, 0.6), by(0, -0.6), by(1, 0.6)],
      SiteOpening.down => [by(-1, -0.6), by(0, 0.6), by(1, -0.6)],
    };
    _stroke(canvas, Path()..addPolygon(points, false));
  }

  @override
  bool shouldRepaint(SiteMarksPainter old) =>
      !identical(old.layout.photo, layout.photo) ||
      !old.layout.view.isSameAs(layout.view) ||
      old.selected != selected ||
      old.drawing != drawing ||
      old.drawingPlace != drawingPlace ||
      old.drawingLine != drawingLine ||
      old.over.length != over.length ||
      old.layout.names != layout.names ||
      old.layout.designShown != layout.designShown ||
      old.canEdit != canEdit;
}
