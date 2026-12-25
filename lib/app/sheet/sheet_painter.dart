import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../domain/dimensions/measurements.dart';
import '../../domain/geometry/polygon.dart';
import '../../domain/geometry/vec2.dart';
import '../../domain/hardware/opening_hardware.dart';
import '../../domain/model/design.dart';
import '../../domain/model/design_geometry.dart';
import '../../domain/model/elements.dart';
import '../../domain/model/surface.dart';
import '../../domain/solid/mesh.dart';
import '../../domain/solid/mesh_builder.dart';
import '../../domain/solid/section_cut.dart';
import '../../domain/text/words.dart';
import '../canvas/cad_layers.dart';
import '../canvas/cad_painter.dart';
import '../canvas/cad_style.dart';
import '../canvas/dimension_layout.dart';
import '../canvas/view_transform.dart';

/// One line of the sheet's information box.
typedef SheetFact = ({String label, String value});

/// What is written on the sheet that is not the drawing: in the language
/// the application is in.
class SheetLettering {
  final String elevation, plan, side, seenFrom, scale, notToScale;
  final List<SheetFact> facts;

  /// The workshop's name, a line at a time, and the hands it is written in.
  final List<(String, TextStyle)> maker;

  const SheetLettering({
    required this.elevation,
    required this.plan,
    required this.side,
    required this.seenFrom,
    required this.scale,
    required this.notToScale,
    required this.facts,
    required this.maker,
  });
}

/// The design on a sheet of paper, as an architect sets one out: the
/// elevation with its figures, a section looked down on beneath it and one
/// from the side beside it, each in line with the elevation, all at one
/// scale, and the box that says whose it is and what it is made of.
///
/// **Everything on it is the design's.** The elevation is the technical
/// drawing itself, painted by [CadPainter]; the sections are the solid cut
/// through ([SectionCut]). Nothing is measured, squared or placed here but
/// where on the paper each drawing goes.
class SheetPainter extends CustomPainter {
  final Design design;
  final Words words;
  final SheetLettering lettering;

  /// The solid the sections are cut from.
  final Mesh mesh;

  const SheetPainter({
    required this.design,
    required this.mesh,
    required this.words,
    required this.lettering,
  });

  /// A3, lying down, at four points to the millimetre of paper.
  static const double dot = 4;
  static const Size paper = Size(420 * dot, 297 * dot);
  static const double _margin = 10 * dot;
  static const double _box = 34 * dot;

  /// The scales a drawing is made at.
  static const scales = [2, 5, 10, 15, 20, 25, 30, 40, 50, 75, 100, 200, 500];

  static const _ink = Cad.paper;

  /// The room the elevation's own figures take round it.
  EdgeInsets get _figures =>
      const EdgeInsets.only(left: 126, right: 66, top: 34, bottom: 122) +
      DimensionLayout.roomFor(design);

  double get _depth => design.depthMm;

  /// How far a leaf reaches out of the wall as it opens, for the arc the
  /// plan shows it by: the widest side hung one.
  double get _reach {
    var most = 0.0;
    for (final opening in design.openings) {
      final edge = opening.mechanism.hingeEdge;
      if (edge != OpeningEdge.left && edge != OpeningEdge.right) continue;
      final on = design.sectionById(opening.sectionId);
      if (on != null) most = math.max(most, on.widthMm);
    }
    return most;
  }

  /// The scale the sheet is drawn at: the largest that fits.
  int get scale => _setOut.scale;

  /// How the sheet is set out: the section looked down on beneath the
  /// elevation, in line with it — or, for a design taller than it is wide,
  /// beyond the other section, where that lets all of it be drawn larger.
  ({int scale, bool beneath}) get _setOut {
    final box = design.frame!.outline;
    int fitting({required bool beneath}) {
      final wide = paper.width - 2 * _margin - _figures.horizontal - 60;
      final high =
          paper.height -
          2 * _margin -
          _box -
          _figures.vertical -
          (beneath ? 90 : 20);
      for (final s in scales) {
        const gap = _between;
        final k = dot / s;
        final across =
            (box.width + _depth) * k + (beneath ? 0 : box.width * k + 2 * gap);
        final down = beneath
            ? (box.height + _depth + _reach) * k
            : math.max(box.height, _depth + _reach) * k;
        if (across + gap <= wide && down <= high) return s;
      }
      return scales.last;
    }

    final under = fitting(beneath: true), beside = fitting(beneath: false);
    return beside < under
        ? (scale: beside, beneath: false)
        : (scale: under, beneath: true);
  }

  static const double _between = 44;

  /// Where the level section is cut: through as many openings as one line
  /// can go through, and clear of every level bar.
  double get cutLevel {
    final box = design.frame!.outline;
    return _best(
      [for (var i = 9; i > 1; i--) box.top + box.height * i / 11],
      (y, part) => part.top + 12 < y && part.bottom - 12 > y,
      (y, body) => body.top - 12 < y && body.bottom + 12 > y,
      level: true,
      middle: box.top + box.height * 0.6,
    );
  }

  /// Where the upright one is.
  double get cutUpright {
    final box = design.frame!.outline;
    return _best(
      [for (var i = 2; i < 20; i++) box.left + box.width * i / 21],
      (x, part) => part.left + 12 < x && part.right - 12 > x,
      (x, body) => body.left - 12 < x && body.right + 12 > x,
      level: false,
      middle: box.left + box.width * 0.5,
    );
  }

  double _best(
    List<double> at,
    bool Function(double, Polygon) through,
    bool Function(double, Polygon) onBar, {
    required bool level,
    required double middle,
  }) {
    final geometry = DesignGeometry.of(design);
    double worth(double p) {
      var w = 0.0;
      for (final o in design.openings) {
        final s = design.sectionById(o.sectionId);
        if (s == null) continue;
        if (through(p, s.outline)) w += 5;
        // Through what fills the leaf, not down one of its own stiles.
        final inner = geometry.leafInner(s);
        if (inner != null && through(p, inner)) w += 10;
      }
      for (final bar in design.dividers) {
        final body = geometry.barBody(bar);
        if (body.isEmpty) continue;
        final along = level
            ? body.width > body.height
            : body.height > body.width;
        if (along && onBar(p, body)) w -= 25;
        if (!along && onBar(p, body) == false) continue;
        if (!along) w += 1;
      }
      return w - (p - middle).abs() / 4000;
    }

    return at.reduce((a, b) => worth(b) > worth(a) ? b : a);
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(size.width / paper.width);
    canvas.drawRect(Offset.zero & paper, Cad.fill(_ink.sheet));
    if (design.frame != null) _drawings(canvas);
    _border(canvas);
    _information(canvas);
    canvas.restore();
  }

  void _drawings(Canvas canvas) {
    final box = design.frame!.outline;
    final (:scale, :beneath) = _setOut;
    final k = dot / scale;
    final figures = _figures;
    final w = box.width * k, h = box.height * k;
    final deep = _depth * k, reach = _reach * k;
    final high = figures.vertical + h + (beneath ? 40 + deep + reach : 0);
    final wide =
        figures.horizontal +
        w +
        _between +
        deep +
        (beneath ? 0 : 2 * _between + w);
    final room = Rect.fromLTRB(
      _margin,
      _margin,
      paper.width - _margin,
      paper.height - _margin - _box,
    );
    final left = room.left + (room.width - wide) / 2 + figures.left;
    final top = room.top + math.max(10, (room.height - high) / 2) + figures.top;
    final view = ViewTransform(
      scale: k,
      origin: Offset(left - box.left * k, top - box.top * k),
    );

    CadPainter(
      design: design,
      view: view,
      layers: const CadLayers(grid: false, grips: false, snap: false),
      words: words,
    ).paint(canvas, paper);

    final right = left + box.width * k, foot = top + box.height * k;

    // Beside: cut upright and looked at from its side, its drawn face to
    // the left, where the elevation is.
    final x = cutUpright;
    final sideLeft = right + figures.right + _between;
    Offset side(Vec2 p) =>
        Offset(sideLeft - p.x * k, top + (p.y - box.top) * k);
    _section(canvas, SectionCut.upright(mesh, x), side);
    _title(
      canvas,
      '${lettering.side}  B–B',
      Offset(sideLeft + deep / 2, foot + 26),
    );

    // The design cut level and looked down on, whoever stands in front of
    // it at the foot: beneath the elevation and in line with it, or beyond.
    final y = cutLevel;
    final planLeft = beneath ? left : sideLeft + deep + 2 * _between;
    final face = beneath
        ? foot + figures.bottom + 10 + (_swingsBack ? reach : 0) + deep
        : foot - (_swingsBack ? 0 : reach);
    Offset plan(Vec2 p) =>
        Offset(planLeft + (p.x - box.left) * k, face + p.y * k);
    _section(canvas, SectionCut.level(mesh, y), plan);
    _swings(canvas, plan, y);
    _title(
      canvas,
      '${lettering.plan}  A–A',
      Offset(planLeft + w / 2, face + (_swingsBack ? 0 : reach) + 26),
    );

    _title(
      canvas,
      '${lettering.elevation} — ${lettering.seenFrom}',
      Offset(left + w / 2, foot + figures.bottom - 8),
    );

    // Where each is cut, on the elevation.
    final dy = view.toScreen(Vec2(box.left, y)).dy;
    final dx = view.toScreen(Vec2(x, box.top)).dx;
    _cutMark(canvas, Offset(left - 14, dy), 'A');
    _cutMark(canvas, Offset(right + 14, dy), 'A');
    _cutMark(canvas, Offset(dx, top - 14), 'B');
    _cutMark(canvas, Offset(dx, foot + 14), 'B');
  }

  /// Whether the leaves open away from whoever stands in front.
  bool get _swingsBack => design.openings.any((o) {
    final edge = o.mechanism.hingeEdge;
    return (edge == OpeningEdge.left || edge == OpeningEdge.right) &&
        !MeshBuilder.swingsTowardViewer(design, o);
  });

  /// What is cut through: solid members dark, glass and panels as they are.
  void _section(
    Canvas canvas,
    List<CutPiece> pieces,
    Offset Function(Vec2) at,
  ) {
    Path path(CutPiece p) =>
        Path()..addPolygon([for (final c in p.outline) at(c)], true);
    for (final p in pieces) {
      final glass = p.surface.kind == MaterialClass.glass;
      final fill = switch (p.role) {
        _ when glass => const Color(0xFF7FB3CC),
        FacetRole.panel => Color(p.colour),
        _ => const Color(0xFF3B444F),
      };
      canvas
        ..drawPath(path(p), Cad.fill(fill))
        ..drawPath(path(p), Cad.stroke(_ink.heavy, glass ? 0.5 : Cad.detail));
    }
  }

  /// Each side hung leaf standing open, and the arc its edge goes through —
  /// or, for one that slides, which way.
  void _swings(Canvas canvas, Offset Function(Vec2) at, double y) {
    for (final opening in design.openings) {
      final section = design.sectionById(opening.sectionId);
      if (section == null) continue;
      final box = section.outline;
      if (y < box.top || y > box.bottom) continue;
      final pen = Cad.stroke(_ink.opening, 1);
      final slide = opening.mechanism.slideEdge;
      if (slide != null) {
        final way = slide == OpeningEdge.left ? -1.0 : 1.0;
        final from = at(Vec2(box.centroid.x - way * box.width * 0.25, 0));
        final to = at(Vec2(box.centroid.x + way * box.width * 0.25, 0));
        const down = Offset(0, 12);
        canvas
          ..drawLine(from + down, to + down, pen)
          ..drawLine(to + down, to + down + Offset(-9 * way, -4), pen)
          ..drawLine(to + down, to + down + Offset(-9 * way, 4), pen);
        continue;
      }
      final edge = opening.mechanism.hingeEdge;
      if (edge != OpeningEdge.left && edge != OpeningEdge.right) continue;
      final (a, b, _) = OpeningHardware.swingOf(box, edge!);
      final x = a.y == b.y ? a.x : a.x + (b.x - a.x) * (y - a.y) / (b.y - a.y);
      final toward = MeshBuilder.swingsTowardViewer(design, opening);
      final hinge = at(Vec2(x, toward ? 0 : -_depth));
      final reach = (at(Vec2(box.right, 0)) - at(Vec2(box.left, 0))).distance;
      final out = edge == OpeningEdge.left ? 1.0 : -1.0;
      final open = hinge + Offset(0, toward ? reach : -reach);
      canvas.drawLine(hinge, open, Cad.stroke(_ink.opening, 2.2));
      final shut = out > 0 ? 0.0 : math.pi;
      final turn = (toward ? 1.0 : -1.0) * out * math.pi / 2;
      canvas.drawPath(
        Cad.dashed(
          Path()
            ..addArc(Rect.fromCircle(center: hinge, radius: reach), shut, turn),
          dash: 8,
          gap: 4,
        ),
        pen,
      );
    }
  }

  void _title(Canvas canvas, String text, Offset at) {
    final label = Cad.label(
      text.toUpperCase(),
      colour: _ink.heavy,
      size: 14,
      weight: FontWeight.w600,
      spacing: 1.2,
    );
    label.paint(canvas, at - Offset(label.width / 2, label.height / 2));
    canvas.drawLine(
      at + Offset(-label.width / 2, 11),
      at + Offset(label.width / 2, 11),
      Cad.stroke(_ink.heavy, 1.4),
    );
  }

  /// Where a section is cut: its letter in a circle, between the design and
  /// the first of its figures.
  void _cutMark(Canvas canvas, Offset at, String letter) {
    canvas
      ..drawCircle(at, 8, Cad.fill(_ink.heavy))
      ..drawCircle(at, 8, Cad.stroke(_ink.sheet, 1));
    final text = Cad.label(
      letter,
      colour: _ink.sheet,
      size: 10.5,
      weight: FontWeight.w600,
    );
    text.paint(canvas, at - Offset(text.width / 2, text.height / 2));
  }

  void _border(Canvas canvas) {
    canvas.drawRect(
      Rect.fromLTRB(
        _margin,
        _margin,
        paper.width - _margin,
        paper.height - _margin,
      ),
      Cad.stroke(_ink.heavy, 2.2),
    );
  }

  /// Whose it is, what it is made of, when and at what scale.
  void _information(Canvas canvas) {
    final box = Rect.fromLTRB(
      _margin,
      paper.height - _margin - _box,
      paper.width - _margin,
      paper.height - _margin,
    );
    canvas.drawLine(box.topLeft, box.topRight, Cad.stroke(_ink.heavy, 1.6));
    const makerWide = 92 * dot;
    final inner = Cad.stroke(_ink.light, 0.8);
    canvas.drawLine(
      box.topLeft + const Offset(makerWide, 0),
      box.bottomLeft + const Offset(makerWide, 0),
      inner,
    );

    final lines = [
      for (final (text, style) in lettering.maker)
        TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: TextDirection.rtl,
        )..layout(maxWidth: makerWide - 24),
    ];
    final tall = lines.fold(0.0, (h, l) => h + l.height);
    var y = box.center.dy - tall / 2;
    for (final line in lines) {
      line.paint(canvas, Offset(box.left + (makerWide - line.width) / 2, y));
      y += line.height;
    }

    final facts = [
      ...lettering.facts,
      (
        label: lettering.scale,
        // A sketch has no scale until its sizes are given.
        value: Measurements.complete(design)
            ? '1:$scale  (A3)'
            : lettering.notToScale,
      ),
    ];
    const rows = 2;
    final columns = (facts.length / rows).ceil();
    final cell = Size((box.width - makerWide) / columns, box.height / rows);
    for (var i = 0; i < facts.length; i++) {
      final at = Offset(
        box.left + makerWide + (i % columns) * cell.width,
        box.top + (i ~/ columns) * cell.height,
      );
      canvas.drawRect(at & cell, inner);
      Cad.label(
        facts[i].label.toUpperCase(),
        colour: _ink.light,
        size: 11,
        spacing: 1.1,
      ).paint(canvas, at + const Offset(12, 9));
      final value = TextPainter(
        text: TextSpan(
          text: facts[i].value,
          style: TextStyle(
            fontFamily: Cad.family,
            fontFamilyFallback: Cad.fallback,
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: _ink.heavy,
          ),
        ),
        // Words in the direction they are read; it stands at the start of
        // its box either way.
        textDirection: Cad.directionOf(facts[i].value),
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: cell.width - 24);
      value.paint(canvas, at + const Offset(12, 27));
    }
  }

  @override
  bool shouldRepaint(SheetPainter old) =>
      old.design != design || old.words != words;
}
