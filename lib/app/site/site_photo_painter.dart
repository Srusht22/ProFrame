import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../domain/dimensions/units.dart';
import '../../domain/geometry/vec2.dart';
import '../../domain/site/site_photo.dart';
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

  SiteLayout(this.photo, this.view, this.room, {this.designShown = false});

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

  /// Whether what is marked can be changed, and so has grips.
  final bool canEdit;

  const SiteMarksPainter({
    required this.layout,
    this.selected,
    this.drawing,
    this.drawingPlace = false,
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
      drawingPlace
          ? _stroke(canvas, Path()..addRect(Rect.fromPoints(from, to)))
          : _measure(canvas, from, to);
    }
    for (final label in layout.labels) {
      _label(canvas, label);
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
      old.layout.designShown != layout.designShown ||
      old.canEdit != canEdit;
}
