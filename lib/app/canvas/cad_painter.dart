import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../domain/dimensions/dimension_chain.dart';
import '../../domain/dimensions/measurements.dart';
import '../../domain/dimensions/units.dart';
import '../../domain/geometry/polygon.dart';
import '../../domain/geometry/segment.dart';
import '../../domain/geometry/vec2.dart';
import '../../domain/hardware/furniture.dart';
import '../../domain/hardware/opening_hardware.dart';
import '../../domain/model/design.dart';
import '../../domain/model/design_geometry.dart';
import '../../domain/model/design_tree.dart';
import '../../domain/model/elements.dart';
import '../../domain/model/materials.dart';
import '../../domain/model/opening_leaf.dart';
import '../../domain/model/surface.dart';
import '../../domain/solid/depth_layout.dart';
import '../../domain/text/names.dart';
import '../../domain/text/words.dart';
import 'cad_layers.dart';
import 'cad_style.dart';
import 'dimension_handles.dart';
import 'dimension_layout.dart';
import 'view_transform.dart';

/// Draws the design as a technical drawing.
///
/// It draws the geometry that is there and nothing else. There is no second
/// version of the design for this view to show: the same frame, the same
/// bars at the same angles, the same sections, straight out of the document.
/// What this painter adds is the language of a drawing — line weights that
/// mean something, hatching that says what a thing is made of, dimensions
/// that measure what is in front of them.
class CadPainter extends CustomPainter {
  final Design design;
  final ViewTransform view;
  final CadLayers layers;
  final String? selectedId;
  final Set<String> highlighted;

  /// Where the pointer is, in millimetres, for the snap marker.
  final Vec2? snapAt;

  /// The grips of the selected object, in millimetres.
  final List<Grip> grips;

  /// Where a line tool would put a line if the user clicked now, and the
  /// opening it would go in. Shown as a ghost, so the user places the line
  /// having seen exactly where it lands.
  final Segment? guide;
  final Polygon? guideWithin;

  /// The colours the drawing is drawn in: paper, unless the appearance in
  /// effect is dark.
  final CadColours ink;

  const CadPainter({
    required this.design,
    required this.view,
    required this.layers,
    this.selectedId,
    this.highlighted = const {},
    this.snapAt,
    this.grips = const [],
    this.guide,
    this.guideWithin,
    this.ink = Cad.paper,
    this.words = const EnglishWords(),
  });

  /// The language the drawing's words are written in: what fills a part,
  /// which way a leaf opens and what a row of figures measures. Every
  /// figure and line is the same in any.
  final Words words;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Cad.fill(ink.sheet));
    if (layers.grid) _grid(canvas, size);

    if (design.frame == null) return;

    // The drawing is built up the way the design is put together, not by
    // sweeping flat lists: the frame, the bars that divide the design, its
    // main divisions, and inside each of those whatever the user drew there.
    // The tree is the model's own hierarchy read once — the solid walks the
    // same one — so the elevation cannot decide that something is inside
    // something else by a route the model does not have.
    final tree = DesignTree.of(design);

    if (layers.sketch) _sketch(canvas);
    _infill(canvas, tree.sections);
    _frame(canvas);
    _bars(canvas, tree.barIds, inside: false);
    for (final section in tree.everySection) {
      _bars(canvas, section.barIds, inside: true);
    }
    if (layers.openings) _openings(canvas, tree);
    if (layers.annotations) _materialNames(canvas, tree.sections);
    _hardware(canvas);
    if (layers.dimensions) {
      _chains(canvas, size, tree);
      _userDimensions(canvas);
    }
    if (layers.annotations) _annotations(canvas);
    _selection(canvas);
    if (layers.grips) _grips(canvas);
    _guide(canvas);
    _snap(canvas);
  }

  /// The opening being drawn inside, and where the line would land.
  ///
  /// The opening is outlined so it is plain what the line will belong to,
  /// because a line drawn inside an opening is that opening's and nothing
  /// about the drawing afterwards would say so more clearly than this does
  /// beforehand.
  void _guide(Canvas canvas) {
    final within = guideWithin;
    if (within != null && !within.isEmpty) {
      canvas.drawPath(
        view.pathOf(within),
        Cad.stroke(ink.selection, Cad.profile),
      );
    }
    final line = guide;
    if (line == null) return;
    canvas.drawLine(
      view.toScreen(line.a),
      view.toScreen(line.b),
      Cad.stroke(ink.selection, Cad.outline),
    );
  }

  // ------------------------------------------------------------------ paper

  /// The sheet's dots: one every ten centimetres and a stronger one every
  /// metre, to measure by eye without a line crossing the drawing.
  void _grid(Canvas canvas, Size size) {
    for (final (step, colour, wide) in [
      (100.0, ink.grid, 1.8),
      (1000.0, ink.gridStrong, 2.6),
    ]) {
      final spacing = view.lengthToScreen(step);
      if (spacing < 12) continue;
      final dots = <Offset>[
        for (var y = view.origin.dy % spacing; y < size.height; y += spacing)
          for (var x = view.origin.dx % spacing; x < size.width; x += spacing)
            Offset(x, y),
      ];
      canvas.drawPoints(
        ui.PointMode.points,
        dots,
        Cad.stroke(colour, wide, round: true),
      );
    }
  }

  /// The user's own marks, as an underlay — the drafting equivalent of the
  /// pencil under the ink. Faint, so the drawing reads, and there so the
  /// user can check the drawing against what they actually drew.
  void _sketch(Canvas canvas) {
    for (final stroke in design.sketch.strokes) {
      if (stroke.isEmpty) continue;
      final path = Path();
      final first = view.toScreen(stroke.samples.first.at);
      path.moveTo(first.dx, first.dy);
      for (final sample in stroke.samples.skip(1)) {
        final at = view.toScreen(sample.at);
        path.lineTo(at.dx, at.dy);
      }
      canvas.drawPath(
        path,
        Cad.stroke(ink.hidden.withValues(alpha: 0.4), 1.1, round: true),
      );
    }
  }

  // --------------------------------------------------------------- geometry

  /// What fills each section, drawn the way a drawing shows a material
  /// rather than the way a photograph shows it.
  ///
  /// Down the tree: a section the user drew lines in is filled by the panes
  /// those lines make, not by a pane of its own painted over them, and each
  /// of those panes may have been divided again.
  void _infill(Canvas canvas, List<TreeSection> branches) {
    for (final branch in branches) {
      if (!branch.isLeaf) {
        _infill(canvas, branch.panes);
        continue;
      }
      final section = design.sectionById(branch.sectionId);
      if (section == null) continue;

      // A section that opens — and every pane the user divided it into — is
      // filled to the daylight of its own leaf, not to the edge of the
      // region: the sash is real material and the glass stops at it, as it
      // does in the model and as it will on the bench.
      final outline = OpeningLeaf.fillOf(design, section);
      if (outline.isEmpty) continue;
      final path = view.pathOf(outline);

      // **The material says how it is indicated** — glass by the sheet's
      // pale glass tint and the light lying across it, anything solid by a
      // line set in from its edge — from its [CadIndication], the same
      // description the solid is shaded from. **A panel is in the colour
      // the user gave it**, the one the solid is built in, and its name is
      // written on it as well (see `_materialNames`).
      final cad = section.finish.material.surface.cad;
      final ground = _groundOf(section);
      canvas.drawPath(path, Cad.fill(ground));
      if (layers.hatching && cad.inGlassTint) _sky(canvas, path);
      if (layers.hatching) {
        if (cad.stipple) _stipple(canvas, outline);
        _indicate(canvas, outline, path, cad.hatch);
        // How far back it sits in what holds it.
        final layout = DepthLayout.of(design);
        final holder = DesignGeometry.of(design).isInLeaf(section)
            ? layout.leaf
            : layout.frame;
        final band = cad.inGlassTint
            ? layout.glazingIn(holder)
            : layout.panelIn(holder);
        _castOn(canvas, path, holder.front - band.front);
      }

      canvas.drawPath(path, Cad.stroke(ink.medium, Cad.detail));

      // The glazing bead, where it is on the face this is a drawing of: the
      // line it stops at on the glass, from the one answer the solid runs
      // its bead to. A fine line, because it is an edge of a strip of the
      // frame, not an outline.
      final bead = DesignGeometry.of(design).beadLineOf(section, outline);
      if (bead != null) {
        canvas.drawPath(
          view.pathOf(bead),
          Cad.stroke(ink.light.withValues(alpha: 0.8), Cad.hairline),
        );
      }
    }
  }

  /// What fills each part, written on it — GLASS, PANEL — as a joiner's
  /// elevation says it, so the drawing carries what the user chose and not
  /// only the hatching that stands for it.
  ///
  /// Written above where the part's size goes, and only where the part is
  /// big enough on the screen to hold both; the part itself is drawn from
  /// the design's outline, so nothing here can move a line.
  void _materialNames(Canvas canvas, List<TreeSection> branches) {
    for (final branch in branches) {
      if (!branch.isLeaf) {
        _materialNames(canvas, branch.panes);
        continue;
      }
      final section = design.sectionById(branch.sectionId);
      if (section == null) continue;
      final name = _nameOf(section);
      if (name == null) continue;
      Cad.write(
        canvas,
        name.word,
        name.at.center,
        colour: readableOn(_groundOf(section), ink.medium),
        paper: _groundOf(section),
        size: Cad.smallTextSize,
        weight: FontWeight.w500,
        spacing: _nameSpacing,
      );
    }
  }

  static const double _nameSpacing = 1.3;

  /// What fills [section] in a word or two, and where it is written; null
  /// where there is no room for it.
  ({String word, Rect at})? _nameOf(SectionElement section) {
    if (view.lengthToScreen(section.widthMm) < 62) return null;
    if (view.lengthToScreen(section.heightMm) < 44) return null;

    final finish = section.finish;
    final look = GlassLook.of(finish);
    // A panel's colour is named as well as shown, as a joiner's schedule
    // names it: PANEL · BROWN. A colour of the user's own has no name to
    // give.
    final colour = PanelColour.of(finish);
    final word = finish.material.surface.cad.inGlassTint
        ? (look == null || look == GlassLook.clear
              ? words.cadGlass
              : words.cadLookGlass(look.labelIn(words).toUpperCase()))
        : [
            finish.material
                .labelIn(words)
                .toUpperCase()
                .replaceFirst('SOLID ', ''),
            ?colour?.labelIn(words).toUpperCase(),
          ].join(' · ');
    // Only where the word fits inside the part it names.
    final wide = Cad.label(
      word,
      size: Cad.smallTextSize,
      weight: FontWeight.w500,
      spacing: _nameSpacing,
    ).width;
    if (view.lengthToScreen(section.widthMm) < wide + 10) return null;
    final marked = design.openingOf(section.id)?.markAt != null;
    final at =
        view.toScreen(section.outline.centroid) +
        Offset(0, marked ? -37 : -18);
    // Inside what fills the part, and clear of any mark on it: a name
    // over a sash or under a badge says less than none.
    final written = Rect.fromCenter(center: at, width: wide + 6, height: 14);
    final within = view.pathOf(OpeningLeaf.fillOf(design, section));
    if (![
      written.topLeft,
      written.topRight,
      written.bottomLeft,
      written.bottomRight,
    ].every(within.contains)) {
      return null;
    }
    if (design.openings.any((o) {
      final on = design.sectionById(o.sectionId);
      final mark = on == null ? null : _badgeAt(o, on);
      return mark != null &&
          Rect.fromCircle(center: mark, radius: 13).overlaps(written);
    })) {
      return null;
    }
    return (word: word, at: written);
  }

  /// The tone a part is laid in, which lettering on it is masked by.
  Color _groundOf(SectionElement section) {
    final cad = section.finish.material.surface.cad;
    if (cad.inGlassTint) {
      final tint =
          Color.lerp(ink.glass, Color(section.finish.colour), cad.shade)!;
      // Frosted glass holds the light, so it is paler than clear.
      return cad.stipple
          ? Color.lerp(tint, const Color(0xFFFFFFFF), ink.isDark ? 0.14 : 0.5)!
          : tint;
    }
    return layers.hatching ? Color(section.finish.colour) : ink.sheet;
  }

  /// A part's material indicated inside [outline] as a drafting convention.
  void _indicate(
    Canvas canvas,
    Polygon outline,
    Path path,
    CadHatch hatch,
  ) {
    switch (hatch) {
      case CadHatch.glazing:
        _glazingMark(canvas, outline);
      case CadHatch.diagonal:
        // The panel's own colour says it, and its name on it.
        break;
      case CadHatch.solid:
        canvas.drawPath(path, Cad.fill(ink.heavy.withValues(alpha: 0.85)));
      case CadHatch.none:
        break;
    }
  }

  /// Fine dots across a part: the drawing's mark for obscured glass, which
  /// lets light through and no view. Light enough that every line drawn
  /// over the part still reads.
  void _stipple(Canvas canvas, Polygon outline) {
    final path = view.pathOf(outline);
    final bounds = path.getBounds();
    if (bounds.width < 6 || bounds.height < 6) return;
    canvas.save();
    canvas.clipPath(path);
    final dot = Paint()..color = ink.glassLine.withValues(alpha: 0.55);
    const spacing = 7.0;
    var row = 0;
    for (var y = bounds.top + spacing / 2; y < bounds.bottom; y += spacing) {
      final offset = row.isEven ? 0.0 : spacing / 2;
      for (var x = bounds.left + offset; x < bounds.right; x += spacing) {
        canvas.drawCircle(Offset(x, y), 0.7, dot);
      }
      row++;
    }
    canvas.restore();
  }

  /// Glass is not one tone from head to foot: it takes the sky at the top
  /// and the ground at the bottom.
  void _sky(Canvas canvas, Path path) {
    final box = path.getBounds();
    if (box.height < 4) return;
    canvas.drawPath(
      path,
      Paint()
        ..shader = ui.Gradient.linear(box.topCenter, box.bottomCenter, [
          Color.fromRGBO(70, 120, 150, ink.isDark ? 0.22 : 0.16),
          const Color.fromRGBO(255, 255, 255, 0),
          Color.fromRGBO(255, 255, 255, ink.isDark ? 0.03 : 0.34),
        ], const [0, 0.5, 1]),
    );
  }

  /// The light lying across a pane: two slanting bands over its upper
  /// corner, a broad one and a narrow one beside it, with a fine edge — what
  /// says glass at a glance on any elevation.
  void _glazingMark(Canvas canvas, Polygon outline) {
    final across = view.lengthToScreen(outline.width);
    final down = view.lengthToScreen(outline.height);
    final reach = math.min(across, down) * 0.62;
    if (reach < 14) return;

    final corner = view.toScreen(Vec2(outline.left, outline.top));
    // A band between two slanting lines, [near] and [far] of the way out
    // from the corner.
    Path band(double near, double far) => Path()
      ..moveTo(corner.dx + reach * near, corner.dy)
      ..lineTo(corner.dx + reach * far, corner.dy)
      ..lineTo(corner.dx, corner.dy + reach * far)
      ..lineTo(corner.dx, corner.dy + reach * near)
      ..close();
    canvas
      ..save()
      ..clipPath(view.pathOf(outline));
    final light = Cad.fill(ink.shine);
    canvas
      ..drawPath(band(0.44, 0.8), light)
      ..drawPath(band(0.88, 1), light)
      ..restore();
  }

  /// The frame, drawn as a profile: the outside heavy, the daylight edge
  /// lighter, exactly on the outline the user drew.
  void _frame(Canvas canvas) {
    final frame = design.frame!;
    // Side by side rather than as two closed outlines, because a side the
    // user left open has no member and so no line.
    final lines = frame.lines;
    final inner = frame.innerOutline;
    // The frame is structure: laid in the structural tone, whatever it is
    // made of, under its lines — which is what tells it at a glance from
    // the glass and the panels it holds.
    if (layers.hatching && !inner.isEmpty) {
      _structure(canvas, frame.outline, inner, frame.finish.colour);
      _sightline(canvas);
    }
    final heavy = Cad.stroke(ink.heavy, Cad.outline, round: true);
    for (final edge in lines.outside) {
      canvas.drawLine(view.toScreen(edge.a), view.toScreen(edge.b), heavy);
    }
    if (!inner.isEmpty) {
      final on = _edgeOn(frame.finish.colour);
      final medium = Cad.stroke(on, Cad.profile, round: true);
      for (final edge in lines.daylight) {
        canvas.drawLine(view.toScreen(edge.a), view.toScreen(edge.b), medium);
      }
      // What a joiner's elevation shows of the profile between the two: the
      // line where the frame's face turns into its sightline — the slope of
      // a PVC profile, an extrusion's shadow step. Fine lines, because they
      // are edges of the face and not its outline; from the same profile the
      // solid is swept along, so the two show one frame.
      final sightline = Cad.stroke(
        on.withValues(alpha: 0.72),
        Cad.hairline,
      );
      // The mitre two members meet on, at every corner that has both.
      if (frame.openEdges.isEmpty &&
          inner.corners.length == frame.outline.corners.length) {
        final joint = Cad.stroke(on, Cad.annotation);
        for (var i = 0; i < inner.corners.length; i++) {
          canvas.drawLine(
            view.toScreen(frame.outline.corners[i]),
            view.toScreen(inner.corners[i]),
            joint,
          );
        }
      }
      for (final edge in DesignGeometry.of(design).frameSightlines) {
        canvas.drawLine(
          view.toScreen(edge.a),
          view.toScreen(edge.b),
          sightline,
        );
      }
    }
  }

  /// The ring between [outer] and [inner] — a frame's or a sash's members —
  /// laid in the structural tone: flat, with no lines of its own, so the
  /// structure reads as one band and its sightlines as edges on it.
  ///
  /// The ring is one path holding both outlines, filled even-odd: the inner
  /// lies wholly within the outer, so that is exactly the band between them
  /// on every renderer. A path difference was tried first and is not to come
  /// back — the web's renderer filled the whole of the outer with it, over
  /// the glass and the panels.
  ///
  /// **In the colour the members are made in**, as the glass and the panels
  /// are in theirs: an elevation shows the thing as it will stand there.
  void _structure(Canvas canvas, Polygon outer, Polygon inner, int colour) {
    final ring = Path()
      ..fillType = PathFillType.evenOdd
      ..addPath(view.pathOf(outer), Offset.zero)
      ..addPath(view.pathOf(inner), Offset.zero);
    canvas.drawPath(ring, Cad.fill(Color(colour)));
  }

  /// The ink an edge is drawn in on a member of [colour]: the drawing's own
  /// wherever it reads there, and on a dark member a line of light, as the
  /// edge of a dark frame catches it.
  Color _edgeOn(int colour) {
    final on = Color(colour);
    final light = on.computeLuminance();
    if (light > 0.18) {
      return ink.isDark ? const Color(0xFF343C47) : ink.medium;
    }
    return Color.lerp(on, const Color(0xFFFFFFFF), 0.5)!;
  }

  /// The part of the frame's face that falls away to the daylight, a shade
  /// lighter where it is turned up to the light and darker where it is
  /// turned from it — the light of every elevation, over the left shoulder.
  /// It is the band between the profile's own sightline and the daylight, so
  /// it is as wide as the solid's.
  void _sightline(Canvas canvas) {
    final geometry = DesignGeometry.of(design);
    final profile = geometry.frameProfile;
    if (profile == null || profile.sightlines.isEmpty) return;
    final from = geometry.frameLineAt(profile.sightlines.first);
    final to = geometry.frameLineAt(profile.width);
    if (from.length != to.length) return;
    final middle = design.frame!.outline.centroid;
    for (var i = 0; i < from.length; i++) {
      final a = view.toScreen(from[i].a), b = view.toScreen(from[i].b);
      final c = view.toScreen(to[i].b), d = view.toScreen(to[i].a);
      final into = view.toScreen(middle) - (a + b) / 2;
      final run = b - a;
      var across = Offset(-run.dy, run.dx);
      if (across.distance == 0) continue;
      across = across / across.distance;
      if (across.dx * into.dx + across.dy * into.dy < 0) across = -across;
      _shade(canvas, Path()..addPolygon([a, b, c, d], true), across);
    }
  }

  /// [path], a slope whose way out is [out] across the drawing, in the light.
  void _shade(Canvas canvas, Path path, Offset out) {
    final lit = -(out.dx * 0.6 + out.dy * 0.8);
    canvas.drawPath(
      path,
      Cad.fill(
        (lit > 0 ? const Color(0xFFFFFFFF) : const Color(0xFF000000))
            .withValues(alpha: lit.abs() * (lit > 0 ? 0.30 : 0.22)),
      ),
    );
  }

  /// The shadow what stands proud of [outline] lays on it: down and to the
  /// right, at forty-five degrees and as long as the step is deep, as an
  /// architect casts the shadows of an elevation. What it says is depth —
  /// how far back the glass and the panels sit — and it is measured, from
  /// the solid's own layout.
  void _castOn(Canvas canvas, Path path, double stepMm, {double by = 1}) {
    final off = view.lengthToScreen(stepMm);
    if (off < 0.6) return;
    canvas
      ..save()
      ..clipPath(path)
      ..drawPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(path.getBounds().inflate(off + 2))
          ..addPath(path, Offset(off, off)),
        Paint()
          ..color = Color.fromRGBO(16, 24, 36, (ink.isDark ? 0.42 : 0.2) * by)
          ..maskFilter = MaskFilter.blur(
            BlurStyle.normal,
            math.min(1.6, off * 0.12),
          ),
      )
      ..restore();
  }

  /// Each bar as its two faces, at the angle it was drawn at.
  ///
  /// [inside] says which level of the tree these are: a bar that divides the
  /// design is a mullion or a transom and carries a mullion's weight, while a
  /// bar drawn inside a section is a glazing bar within it and is drawn
  /// lighter. That is what a drawing does with a smaller member, and it is
  /// what lets somebody reading the elevation see which bars belong to a
  /// sash without being told.
  void _bars(Canvas canvas, List<String> barIds, {required bool inside}) {
    for (final id in barIds) {
      final divider = design.dividerById(id);
      if (divider == null) continue;
      final body = _barBody(divider);
      if (body.isEmpty) continue;
      // A bar is structure too — the frame's own tone, so a mullion reads
      // as part of what holds the glass and the panels and never as one of
      // them.
      canvas.drawPath(
        view.pathOf(body),
        Cad.fill(
          layers.hatching ? Color(divider.finish.colour) : ink.sheet,
        ),
      );
      canvas.drawPath(
        view.pathOf(body),
        Cad.stroke(
          inside ? ink.medium : ink.heavy,
          inside ? Cad.glazingBar : Cad.bar,
        ),
      );

      // The centre line, as a drawing shows the axis of a member.
      if (layers.centreLines) {
        final line = Path()
          ..moveTo(view.toScreen(divider.a).dx, view.toScreen(divider.a).dy)
          ..lineTo(view.toScreen(divider.b).dx, view.toScreen(divider.b).dy);
        canvas.drawPath(
          Cad.dashed(line, dash: 12, gap: 3),
          Cad.stroke(ink.light.withValues(alpha: 0.75), Cad.hairline),
        );
      }
    }
  }

  /// The body a bar occupies: [DesignGeometry.barBody], the one the solid
  /// builds — stopped at the frame's inner face, or at the sash when it is a
  /// bar inside an opening, because a glazing bar runs between the faces of
  /// the sash it is in and not over them.
  Polygon _barBody(DividerElement divider) =>
      DesignGeometry.of(design).barBody(divider);

  /// The swing lines: the standard elevation symbol, dashed, pointing at the
  /// hinge.
  void _openings(Canvas canvas, DesignTree tree) {
    for (final branch in tree.openings) {
      final opening = design.openingById(branch.openingId!);
      final section = design.sectionById(branch.sectionId);
      if (opening == null || section == null) continue;
      _leaf(canvas, section);
      final box = section.outline;
      final edge = opening.mechanism.hingeEdge;
      // How a leaf opens is a reference line, not the leaf: thin, and in the
      // lighter ink, so the swing never reads as a member.
      Paint pen(Color colour) => Cad.stroke(colour, 0.9);
      // And it breaks round whatever is written in the leaf, as a drawing's
      // lines do: no line runs through a figure.
      final written = layers.annotations || layers.dimensions
          ? _writtenIn(tree, branch)
          : <Rect>[];
      void clear(Canvas canvas) {
        for (final words in written) {
          canvas.clipPath(
            Path()
              ..fillType = PathFillType.evenOdd
              ..addRect(view.pathOf(section.outline).getBounds().inflate(60))
              ..addRect(words),
          );
        }
      }

      if (edge == null) {
        final middle = view.toScreen(box.centroid);
        final reach = view.lengthToScreen(box.width * 0.28);
        final towards =
            opening.mechanism == OpeningMechanism.slidingLeft ? -1.0 : 1.0;
        final tip = middle + Offset(reach * towards, 0);
        final arrow = Path()
          ..moveTo(middle.dx - reach * towards, middle.dy)
          ..lineTo(tip.dx, tip.dy)
          ..moveTo(tip.dx, tip.dy)
          ..relativeLineTo(-reach * towards * 0.24, -reach * 0.18)
          ..moveTo(tip.dx, tip.dy)
          ..relativeLineTo(-reach * towards * 0.24, reach * 0.18);
        _overTheParts(canvas, branch, ink.opening, (canvas, colour) {
          canvas.save();
          clear(canvas);
          canvas
            ..drawPath(arrow, pen(colour))
            ..restore();
        });
        continue;
      }

      // On the leaf's own edges, so a raked leaf's swing starts on the
      // stile it hangs on rather than at the corners of its box.
      final (hingeA, hingeB, apex) = OpeningHardware.swingOf(box, edge);

      final swing = Path()
        ..moveTo(view.toScreen(hingeA).dx, view.toScreen(hingeA).dy)
        ..lineTo(view.toScreen(apex).dx, view.toScreen(apex).dy)
        ..lineTo(view.toScreen(hingeB).dx, view.toScreen(hingeB).dy);
      final dashes = Cad.dashed(swing, dash: 9, gap: 4);

      // Which way it opens, in words, because a triangle alone does not say.
      TextPainter tagIn(Color colour) => Cad.label(
        opening.direction == OpeningDirection.outward
            ? words.cadOut
            : words.cadIn,
        colour: colour,
        size: Cad.smallTextSize,
        weight: FontWeight.w600,
        spacing: 1.1,
      );
      final tag = tagIn(ink.opening);
      // Inside the section, not hanging off the apex — the apex sits on the
      // section's own edge, so anything placed outside it lands on the frame
      // or off the drawing altogether.
      // The apex sits on the edge opposite the hinge, so the tag steps back
      // towards the middle of the section: away from the apex, not past it.
      final inward = switch (edge) {
        OpeningEdge.left => Offset(-tag.width - 8, -tag.height / 2),
        OpeningEdge.right => Offset(8, -tag.height / 2),
        OpeningEdge.top => Offset(-tag.width / 2, -tag.height - tagGap),
        OpeningEdge.bottom => Offset(-tag.width / 2, tagGap),
      };
      // The apex is on the stile the handle is on, half way along it — where
      // the handle is — so the word steps along that stile until it is clear
      // of every piece of this leaf's ironmongery, rather than lying on it.
      var word = (view.toScreen(apex) + inward) & Size(tag.width, tag.height);
      final pieces = [
        for (final piece in design.hardware)
          if (design.openingHolding(piece.parentId)?.id == opening.id &&
              (layers.hiddenDetail || !design.isConcealed(piece)))
            for (final shape in DesignGeometry.of(design).hardwareOf(piece))
              if (!shape.isEmpty) view.pathOf(shape).getBounds().inflate(3),
      ]..sort((a, b) => a.top.compareTo(b.top));
      final sideHung = edge == OpeningEdge.left || edge == OpeningEdge.right;
      for (var round = 0; round < pieces.length; round++) {
        final hit = pieces.where((p) => p.overlaps(word)).toList();
        if (hit.isEmpty) break;
        word = sideHung
            ? word.translate(
                0,
                hit.map((p) => p.bottom).reduce(math.max) - word.top,
              )
            : word.translate(
                hit.map((p) => p.right).reduce(math.max) - word.left,
                0,
              );
      }
      // Left off a leaf too small on the screen to hold it beside its mark.
      final mark = _badgeAt(opening, section);
      final said =
          mark == null ||
          !Rect.fromCircle(
            center: mark,
            radius: _badgeOf(section),
          ).overlaps(word);
      if (said) written.add(word.inflate(3));
      _overTheParts(canvas, branch, ink.opening, (canvas, colour) {
        canvas.save();
        clear(canvas);
        canvas
          ..drawPath(dashes, pen(colour))
          ..restore();
      });
      if (said) {
        _overTheParts(canvas, branch, ink.opening, (canvas, colour) {
          tagIn(colour).paint(canvas, word.topLeft);
        });
      }

      _openingMark(canvas, opening, section);
    }
  }

  /// Where anything is written on the parts inside [branch]: their names and
  /// their sizes.
  List<Rect> _writtenIn(DesignTree tree, TreeSection branch) {
    final sizes = Measurements.of(design);
    final out = <Rect>[];
    void walk(TreeSection at) {
      if (!at.isLeaf) return at.panes.forEach(walk);
      final section = design.sectionById(at.sectionId);
      if (section == null) return;
      if (layers.annotations) {
        if (_nameOf(section) case final name?) out.add(name.at.inflate(3));
      }
      if (layers.dimensions) {
        final on = CadDimensions.sectionSizeAt(design, view, section);
        if (on == null) return;
        final text = Measurements.sizeOf(
          design,
          section,
          sizes,
          DimensionLayout.places,
        );
        final words = Cad.label(
          text,
          size: _sizeOfSize(section, text),
          weight: FontWeight.w600,
        );
        out.add(
          Rect.fromCenter(
            center: on,
            width: words.width + 8,
            height: words.height + 8,
          ),
        );
      }
    }

    walk(branch);
    return out;
  }

  /// How large a part's own size is written: as every other figure where the
  /// part has the room, and smaller in a narrow one rather than out over its
  /// edge.
  double _sizeOfSize(SectionElement section, String text) {
    final wide = Cad.label(text, weight: FontWeight.w600).width + 6;
    final room = view.lengthToScreen(
      OpeningLeaf.fillOf(design, section).width,
    );
    return Cad.textSize * (room / wide).clamp(0.6, 1.0);
  }

  /// Draws over the parts inside [branch] in [colour], and again over each
  /// panel it could not be read on, in a colour that can: a panel is in the
  /// user's own colour, and a dark line on a dark panel says nothing.
  void _overTheParts(
    Canvas canvas,
    TreeSection branch,
    Color colour,
    void Function(Canvas canvas, Color colour) draw,
  ) {
    final hidden = <(Path, Color)>[];
    void walk(TreeSection at) {
      if (!at.isLeaf) {
        at.panes.forEach(walk);
        return;
      }
      final section = design.sectionById(at.sectionId);
      if (section == null) return;
      final ground = _groundOf(section);
      final shown = readableOn(ground, colour);
      if (shown == colour) return;
      final fill = OpeningLeaf.fillOf(design, section);
      if (!fill.isEmpty) hidden.add((view.pathOf(fill), shown));
    }

    walk(branch);
    if (hidden.isEmpty) return draw(canvas, colour);
    // Everywhere else in its own colour, then on each of those panels in
    // the one that reads there.
    canvas.save();
    for (final (fill, _) in hidden) {
      canvas.clipPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(view.pathOf(design.frame!.outline).getBounds().inflate(40))
          ..addPath(fill, Offset.zero),
      );
    }
    draw(canvas, colour);
    canvas.restore();
    for (final (fill, shown) in hidden) {
      canvas
        ..save()
        ..clipPath(fill);
      draw(canvas, shown);
      canvas.restore();
    }
  }

  /// The `<` or `>` the user drew, shown where they drew it.
  ///
  /// Not decoration: it is the record of who decided this section opens. The
  /// mark stays at the point it was made, so the drawing can be checked
  /// against the instruction it came from.
  /// How far above a bottom-hinged apex the direction tag sits.
  static const double tagGap = 18;

  /// The boundary of the leaf: its own frame, inside the region that opens.
  ///
  /// An opening is a specific region of the design and the leaf filling it is
  /// a thing of its own, with an edge of its own. Drawing that edge is what
  /// makes the elevation say where the opening stops — and it stops at the
  /// section, never at the window. It is the same leaf the solid builds, from
  /// the same description, so the two cannot disagree about where it is.
  void _leaf(Canvas canvas, SectionElement section) {
    final frame = design.frame;
    if (frame == null) return;
    final inner = OpeningLeaf.innerOf(section, frame);
    if (inner == null) return;

    final outer = OpeningLeaf.outerOf(section);
    final colour = frame.finish.colour;
    if (layers.hatching) {
      _structure(canvas, outer, inner, colour);
      _bevel(canvas, outer, inner);
    }
    canvas.drawPath(view.pathOf(outer), Cad.stroke(ink.heavy, Cad.profile));
    canvas.drawPath(
      view.pathOf(inner),
      Cad.stroke(_edgeOn(colour), Cad.glazingBar),
    );
    if (outer.corners.length == inner.corners.length) {
      final joint = Cad.stroke(_edgeOn(colour), Cad.annotation);
      for (var i = 0; i < outer.corners.length; i++) {
        canvas.drawLine(
          view.toScreen(outer.corners[i]),
          view.toScreen(inner.corners[i]),
          joint,
        );
      }
    }
  }

  /// The sash's sightline, as [_sightline] is the frame's: the last of the
  /// way across it, turned to the glass.
  void _bevel(Canvas canvas, Polygon outer, Polygon inner) {
    final n = inner.corners.length;
    if (outer.corners.length != n) return;
    final profile = DesignGeometry.of(design).frameProfile;
    if (profile == null || profile.sightlines.isEmpty) return;
    final at = (profile.sightlines.first / profile.width).clamp(0.0, 1.0);
    final middle = view.toScreen(inner.centroid);
    Offset mark(int i) => Offset.lerp(
      view.toScreen(outer.corners[i % n]),
      view.toScreen(inner.corners[i % n]),
      at,
    )!;
    for (var i = 0; i < n; i++) {
      final a = mark(i), b = mark(i + 1);
      final run = b - a;
      if (run.distance == 0) continue;
      var across = Offset(-run.dy, run.dx) / run.distance;
      final into = middle - (a + b) / 2;
      if (across.dx * into.dx + across.dy * into.dy < 0) across = -across;
      _shade(
        canvas,
        Path()..addPolygon([
          a,
          b,
          view.toScreen(inner.corners[(i + 1) % n]),
          view.toScreen(inner.corners[i]),
        ], true),
        across,
      );
    }
  }

  /// How big the badge on [section]'s mark is: a thumb's tip on a leaf of any
  /// size, and smaller on one that is itself small on the screen.
  double _badgeOf(SectionElement section) => (view.lengthToScreen(
    math.min(section.widthMm, section.heightMm),
  ) * 0.13).clamp(7.0, 12.0);

  /// Where the badge on [opening]'s mark stands: where the user made it,
  /// stepped off a line drawn inside the opening only as far as it takes not
  /// to cover that line, and to the side of it the mark is on.
  Offset? _badgeAt(OpeningElement opening, SectionElement section) {
    final at = opening.markAt;
    if (at == null) return null;
    final radius = _badgeOf(section);
    var on = view.toScreen(at);
    final region = view.pathOf(OpeningLeaf.outerOf(section));
    for (final bar in design.dividers) {
      if (design.openingHolding(bar.parentId)?.id != opening.id) continue;
      final a = view.toScreen(bar.segment.a), b = view.toScreen(bar.segment.b);
      final along = b - a;
      final long = along.distance;
      if (long == 0) continue;
      final unit = along / long;
      final from = on - a;
      final run = from.dx * unit.dx + from.dy * unit.dy;
      if (run < -radius || run > long + radius) continue;
      final across = Offset(-unit.dy, unit.dx);
      final off = from.dx * across.dx + from.dy * across.dy;
      final clear = radius + view.lengthToScreen(bar.widthMm) / 2 + 3;
      if (off.abs() >= clear) continue;
      final moved = on + across * ((off < 0 ? -clear : clear) - off);
      if (region.contains(moved)) on = moved;
    }
    return on;
  }

  void _openingMark(
    Canvas canvas,
    OpeningElement opening,
    SectionElement section,
  ) {
    final at = opening.markAt;
    // The glyph of what the opening does now. Where the user has changed it
    // since drawing the mark, the drawing shows what is built rather than
    // what was first asked for — the inspector keeps the record of both.
    final glyph = opening.mechanism.glyph ?? opening.markGlyph;
    if (at == null || glyph == null) return;

    final chosen = opening.id == selectedId;

    // The glyph in a drawing's own round tag, in the openings' ink, where it
    // was drawn.
    final on = _badgeAt(opening, section)!;
    final radius = _badgeOf(section);
    final text = Cad.label(
      glyph,
      colour: ink.opening,
      size: radius * 1.25,
      weight: FontWeight.w600,
    );
    // On the sheet's own ground, so it reads on a panel of any colour.
    canvas
      ..drawCircle(on, radius, Cad.fill(ink.sheet))
      ..drawCircle(on, radius, Cad.stroke(ink.opening, Cad.bar));
    if (chosen) {
      canvas.drawCircle(on, radius + 2, Cad.stroke(ink.selection, 2.2));
    }
    text.paint(
      canvas,
      Offset(on.dx - text.width / 2, on.dy - text.height / 2),
    );
  }

  void _hardware(Canvas canvas) {
    final geometry = DesignGeometry.of(design);
    for (final piece in design.hardware) {
      // **A piece on the face this drawing is not of is hidden detail.** A
      // door is drawn from outside, so its hinges are round the back and
      // cannot be seen standing where this elevation is drawn from — so by
      // default they are not drawn, as they are not seen in the solid. The
      // **Hidden** layer puts them back dashed, as a joiner's hidden
      // detail, because somebody still has to fit them. A window is drawn
      // from inside, where its hinges are, so they are solid.
      // `Design.isConcealed` is the one answer, read here and by the solid
      // alike.
      final concealed = design.isConcealed(piece);
      if (concealed && !layers.hiddenDetail) continue;

      // **Drawn as the shapes it is built as**, from the one description
      // the solid stands off the leaf: a lever's backplate, rose and arm, a
      // window handle's base, boss and arm, a hinge's leaf and knuckle, each
      // sized from the leaf it is on. A screen's cassette and a sensor are
      // fixed to the frame and drawn as their footprints.
      final onFrame = OpeningHardware.footprintOf(design, piece) != null;
      final shapes = geometry.hardwareOf(piece);
      final bores = geometry.boresOf(piece);
      for (final shape in shapes) {
        if (shape.isEmpty) continue;
        final path = view.pathOf(shape);
        if (!concealed && bores.contains(shape)) {
          // A hole through the piece — a keyhole — is drawn solid, as a
          // hole is on a drawing.
          canvas.drawPath(path, Cad.fill(ink.heavy));
          continue;
        }
        if (concealed) {
          canvas.drawPath(
            Cad.dashed(path, dash: 6, gap: 4),
            Cad.stroke(ink.hidden, Cad.hairline),
          );
        } else {
          // In the finish it is bought in, edged so it stands off whatever
          // it is on.
          final colour = Color(piece.finish.colour);
          canvas.drawPath(
            path,
            Cad.fill(layers.hatching ? colour : ink.sheet),
          );
          canvas.drawPath(
            path,
            onFrame
                ? Cad.stroke(ink.medium, Cad.hairline)
                : Cad.stroke(
                    layers.hatching && colour.computeLuminance() < 0.18
                        ? Color.lerp(colour, const Color(0xFFFFFFFF), 0.62)!
                        : const Color(0xFF12161C),
                    Cad.detail,
                  ),
          );
        }
      }
      // A cross at the exact point it is centred on, because that is where
      // it goes.
      final centre = Furniture.of(design, piece)?.at ?? piece.at;
      if (onFrame || !shapes.any((s) => s.contains(centre))) continue;
      final at = view.toScreen(centre);
      final scale = math.max(design.widthMm, design.heightMm);
      final tick = view.lengthToScreen(math.max(scale * 0.006, 8));
      final paint = Cad.stroke(
          concealed ? ink.hidden : ink.medium, Cad.hairline);
      canvas.drawLine(at - Offset(tick, 0), at + Offset(tick, 0), paint);
      canvas.drawLine(at - Offset(0, tick), at + Offset(0, tick), paint);
    }
  }

  // ------------------------------------------------------------- dimensions

  /// Every chain of dimensions, where [DimensionLayout] puts it — the same
  /// answer the figures are tapped by.
  void _chains(Canvas canvas, Size size, DesignTree tree) {
    final layout = DimensionLayout.of(
      design,
      view,
      canvas: size,
      words: words,
    );
    for (final placed in layout.figures) {
      final colour = ink.measuring(placed.run.of);
      final paint = Cad.stroke(colour, Cad.detail);
      final witness = Cad.stroke(colour.withValues(alpha: 0.5), Cad.hairline);
      // Witness lines, standing off the geometry so they never touch it.
      canvas
        ..drawLine(placed.witnessFrom.$1, placed.witnessFrom.$2, witness)
        ..drawLine(placed.witnessTo.$1, placed.witnessTo.$2, witness);
      canvas.drawLine(placed.from, placed.to, paint);
      // Where the figure stands beyond a run too short to hold it, the line
      // is carried on to it.
      if (placed.leader case (final from, final to)) {
        canvas.drawLine(from, to, paint);
      }
      Cad.slash(canvas, placed.from, colour);
      Cad.slash(canvas, placed.to, colour);
      if (!placed.known) {
        // A size nobody has given is asked for in its own colour.
        Cad.pill(
          canvas,
          placed.text,
          placed.figure,
          colour: ink.unknown,
          ink: ink,
          turned: placed.turned,
        );
        continue;
      }
      Cad.write(
        canvas,
        placed.text,
        placed.figure,
        colour: colour,
        paper: ink.sheet,
        size: placed.run.of == ChainRunOf.overall
            ? Cad.overallTextSize
            : Cad.textSize,
        weight: FontWeight.w600,
        turned: placed.turned,
      );
    }
    for (final name in layout.names) {
      Cad.write(
        canvas,
        name.text,
        name.at,
        colour: ink.measuring(name.of),
        paper: ink.sheet,
        size: DimensionLayout.nameSize,
        weight: FontWeight.w500,
        spacing: DimensionLayout.nameSpacing,
        turned: name.turned,
      );
    }
    _sectionSizes(
      canvas,
      tree.sections,
      Measurements.of(design),
      DimensionLayout.places,
    );
  }

  /// Every section's own size, written in it.
  ///
  /// The chains give the story along each edge; this gives the figure for
  /// each pane, including the ones no chain can reach — a section in a
  /// column of its own, or one bounded by a bar that stops part way.
  ///
  /// Down the tree, like every other pass: a branch is labelled by its
  /// panes, not by a figure of its own written across them. Asking the tree
  /// is asking the design; working it out here would be a second opinion
  /// about the same thing.
  void _sectionSizes(
    Canvas canvas,
    List<TreeSection> branches,
    List<Measure> sizes,
    int places,
  ) {
    for (final branch in branches) {
      if (!branch.isLeaf) {
        _sectionSizes(canvas, branch.panes, sizes, places);
        continue;
      }
      final section = design.sectionById(branch.sectionId);
      if (section == null) continue;

      // A width and a height describe a rectangle. On a triangle they would
      // be the box around it, which is not the pane and not what anybody
      // would cut — so a section that is not a rectangle is left to the
      // dimensions and the inspector rather than being labelled wrongly.
      final at = CadDimensions.sectionSizeAt(design, view, section);
      if (at == null) continue;

      final text = Measurements.sizeOf(design, section, sizes, places);
      Cad.write(
        canvas,
        text,
        at,
        colour: readableOn(_groundOf(section), ink.heavy),
        paper: _groundOf(section),
        size: _sizeOfSize(section, text),
        weight: FontWeight.w600,
      );
    }
  }

  /// The dimensions the user drew themselves, where they put them.
  void _userDimensions(Canvas canvas) {
    for (final dimension in design.dimensions) {
      final line = Segment(dimension.a, dimension.b);
      if (line.length < 1e-6) continue;
      final off = line.unit.perpendicular * dimension.offsetMm;
      final from = view.toScreen(dimension.a + off);
      final to = view.toScreen(dimension.b + off);
      final paint = Cad.stroke(ink.dimension, Cad.glazingBar);

      canvas.drawLine(view.toScreen(dimension.a), from, paint);
      canvas.drawLine(view.toScreen(dimension.b), to, paint);
      canvas.drawLine(from, to, paint);
      Cad.slash(canvas, from, ink.dimension);
      Cad.slash(canvas, to, ink.dimension);

      // A dimension the user drew measures the sketch, which has a scale
      // only once the design's sizes are given; one they typed is theirs.
      final text = dimension.isStated
          ? Units.label(dimension.valueMm)
          : Measurements.complete(design)
              ? '${Units.label(dimension.valueMm)} ~'
              : '? ${Units.symbol}';
      Cad.write(
        canvas,
        text,
        Offset((from.dx + to.dx) / 2, (from.dy + to.dy) / 2),
        colour: ink.dimension,
        paper: ink.sheet,
        weight: FontWeight.w600,
        turned: (to.dy - from.dy).abs() >= (to.dx - from.dx).abs(),
      );
    }
  }

  void _annotations(Canvas canvas) {
    for (final note in design.texts) {
      // The same size on the sheet as the drawing gives it, so the two views
      // agree about how big the note is and it shrinks with the zoom.
      final size = view.letteringFor(note.sizeMm);
      if (size < 1) continue;
      final painter =
          Cad.label(
            note.text,
            colour: ink.legible(Color(note.colour)),
            size: size,
          );
      final at = view.toScreen(note.at);
      canvas.drawRect(
        Rect.fromLTWH(
          at.dx - 3,
          at.dy - painter.height / 2 - 2,
          painter.width + 6,
          painter.height + 4,
        ),
        Cad.fill(ink.sheet),
      );
      painter.paint(canvas, Offset(at.dx, at.dy - painter.height / 2));
      canvas.drawCircle(at, 2.2, Cad.fill(ink.heavy));
    }

    for (final arrow in design.arrows) {
      final from = view.toScreen(arrow.from);
      final to = view.toScreen(arrow.to);
      final paint = Cad.stroke(
        ink.legible(Color(arrow.colour)),
        Cad.annotation,
      );
      canvas.drawLine(from, to, paint);
      final delta = to - from;
      final length = delta.distance;
      if (length < 1) continue;
      final unit = delta / length;
      final across = Offset(-unit.dy, unit.dx);
      final head = math.min(11.0, length * 0.3);
      canvas.drawLine(to, to - unit * head + across * head * 0.38, paint);
      canvas.drawLine(to, to - unit * head - across * head * 0.38, paint);
    }
  }

  // -------------------------------------------------------------- selection

  void _selection(Canvas canvas) {
    final ids = {...highlighted, ?selectedId};
    for (final id in ids) {
      final element = design.elementById(id);
      if (element == null) continue;
      final chosen = id == selectedId;
      final paint = Cad.stroke(
        ink.selection.withValues(alpha: chosen ? 1 : 0.55),
        chosen ? 2.2 : 1.6,
      );

      switch (element) {
        case FrameElement():
          canvas.drawPath(view.pathOf(element.outline), paint);
        case FrameMemberElement():
          // The one side, drawn as thick as the profile it is, so picking a
          // jamb shows the jamb rather than a line through the middle of it.
          canvas.drawLine(
            view.toScreen(element.run.a),
            view.toScreen(element.run.b),
            paint
              ..strokeWidth = math.max(
                3,
                view.lengthToScreen(design.frame?.profileMm ?? 60),
              )
              ..color = ink.selection.withValues(alpha: 0.4),
          );
        case SectionElement():
          canvas.drawPath(view.pathOf(element.outline), paint);
        case DividerElement():
          canvas.drawPath(view.pathOf(_barBody(element)), paint);
        case HardwareElement():
          canvas.drawCircle(view.toScreen(element.at), 14, paint);
        case DimensionElement():
          canvas.drawLine(
            view.toScreen(element.a),
            view.toScreen(element.b),
            paint,
          );
        case ArrowElement():
          canvas.drawLine(
            view.toScreen(element.from),
            view.toScreen(element.to),
            paint,
          );
        case TextElement():
          canvas.drawCircle(view.toScreen(element.at), 13, paint);
        case OpeningElement():
          final section = design.sectionById(element.sectionId);
          if (section != null) {
            canvas.drawPath(view.pathOf(section.outline), paint);
          }
      }
    }
  }

  /// The little handles you take hold of to change a boundary.
  void _grips(Canvas canvas) {
    for (final grip in grips) {
      final at = view.toScreen(grip.at);
      canvas
        ..drawCircle(at, 5.5, Cad.fill(ink.sheet))
        ..drawCircle(at, 5.5, Cad.stroke(ink.grip, 2));
    }
  }

  void _snap(Canvas canvas) {
    final at = snapAt;
    if (at == null) return;
    final on = view.toScreen(at);
    final paint = Cad.stroke(ink.snap, 1.6);
    canvas.drawCircle(on, 7, paint);
    canvas.drawLine(on - const Offset(11, 0), on + const Offset(11, 0), paint);
    canvas.drawLine(on - const Offset(0, 11), on + const Offset(0, 11), paint);
  }

  @override
  bool shouldRepaint(CadPainter old) =>
      old.design != design ||
      old.view.scale != view.scale ||
      old.view.origin != view.origin ||
      old.selectedId != selectedId ||
      old.layers != layers ||
      old.ink != ink ||
      old.words != words ||
      old.snapAt != snapAt ||
      old.grips.length != grips.length ||
      !setEquals(old.highlighted, highlighted);
}

/// A point you can take hold of to change the geometry.
///
/// A grip says what it moves, not what it belongs to: taking hold of the
/// edge of a pane moves the bar that makes that edge, because the pane is
/// the space between the bars and has no edges of its own to move.
class Grip {
  final Vec2 at;

  /// The element the grip is shown on.
  final String elementId;

  final GripKind kind;

  /// The bar this grip actually moves, where it moves one.
  final String? dividerId;

  /// The frame edge this grip actually moves, where it moves one.
  final int? memberIndex;

  const Grip({
    required this.at,
    required this.elementId,
    required this.kind,
    this.dividerId,
    this.memberIndex,
  });

  /// True where the grip moves something square to itself rather than to a
  /// point — a boundary, which has one direction that means anything.
  bool get isBoundary => kind == GripKind.boundary;
}

enum GripKind {
  /// Moves the whole thing.
  move,

  /// Moves one end of a bar, or one end of a dimension.
  endStart,
  endFinish,

  /// Moves a boundary square to itself: a bar, or one side of the frame.
  boundary,

  /// Slides a dimension line away from what it measures.
  offset,
}
