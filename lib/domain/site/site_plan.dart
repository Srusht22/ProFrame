import 'dart:math' as math;

import '../dimensions/measurements.dart';
import '../editing/design_edits.dart';
import '../editing/ink_follows.dart';
import '../geometry/polygon.dart';
import '../geometry/segment.dart';
import '../geometry/tolerances.dart';
import '../geometry/vec2.dart';
import '../hardware/opening_hardware.dart';
import '../model/design.dart';
import '../model/elements.dart';
import '../model/infill.dart';
import '../model/materials.dart';
import '../recognition/interpreter.dart';
import '../sections/section_builder.dart';
import '../sketch/stroke.dart';
import 'homography.dart';
import 'site_photo.dart';
import 'site_to_design.dart';

/// What the user marked *inside* the place on a photograph: its lines, the
/// part that opens, what fills each part, and the handle.
///
/// **It is a sheet, and nothing new.** The place seen square on is a sheet
/// of its own; a line drawn across the photograph is that line on it, the
/// part said to open carries the mark the user would draw there, and it is
/// read by the reading every drawing is read by (`SketchInterpreter`). So a
/// line drawn inside an opening is the opening's, one drawn outside divides
/// the design, and a handle and hinges are the leaf's — by the rules that
/// already say so, and not by a second set written for photographs.
///
/// Every function here gives back another plan, or null where what was
/// marked cannot be: nothing is ever changed under the user.
abstract final class SitePlan {
  /// The plan of [place] as it is so far: its outline, and the way it opens
  /// where that was said of the whole of it. [design] is the one the
  /// photograph is for, which says what kind of thing is being made.
  static Design of(SitePlace place, Design design) {
    if (place.plan case final plan?) return plan;
    final strokes = SiteToDesign.strokes(
      place,
      widthMm: place.sizes[SiteSide.top] ?? place.sizes[SiteSide.bottom],
      heightMm: place.sizes[SiteSide.left] ?? place.sizes[SiteSide.right],
    );
    return _read(
      Design.empty(
        id: 'plan',
        kind: design.kind,
        name: '',
        measured: const {},
      ).copyWith(
        infill: design.infill,
        sketch: Sketch(
          strokes: [
            for (final (i, points) in strokes.indexed)
              _stroke('place-$i', points),
          ],
        ),
      ),
    );
  }

  static Stroke _stroke(String id, List<Vec2> points) => Stroke(
    id: id,
    samples: [for (final p in points) StrokeSample(p)],
    tool: StrokeTool.line,
  );

  static Design _read(Design plan) => Measurements.keepAfterReading(
    plan,
    SketchInterpreter.interpret(plan).design,
  );

  // ------------------------------------------------- where it is on a picture

  static List<Vec2>? _box(Design plan) {
    final at = plan.frame?.outline;
    return at == null
        ? null
        : [
            Vec2(at.left, at.top),
            Vec2(at.right, at.top),
            Vec2(at.right, at.bottom),
            Vec2(at.left, at.bottom),
          ];
  }

  /// The perspective that lays [plan] in [corners], and the one that takes a
  /// point of the picture back onto it. Null where the corners make no shape
  /// a door could be seen in.
  static ({Homography onto, Homography back})? laidIn(
    Design plan,
    SitePlace place,
  ) {
    final box = _box(plan);
    if (box == null || !place.isConvex) return null;
    final onto = Homography.between(box, place.corners);
    final back = Homography.between(place.corners, box);
    return onto == null || back == null ? null : (onto: onto, back: back);
  }

  /// The part at [at]: what is filled there, inside an opening as much as
  /// outside one. Null on a line, on the frame and outside the place.
  static SectionElement? partAt(Design plan, Vec2 at) {
    for (final part in Infill.partsOf(plan)) {
      if (part.outline.contains(at)) return part;
    }
    return null;
  }

  /// The opening [part] is, or is inside.
  static OpeningElement? openingOf(Design plan, SectionElement part) =>
      plan.openingOf(part.id) ?? plan.openingHolding(part.parentId);

  /// The way [opening] was marked.
  static SiteOpening? wayOf(OpeningElement opening) =>
      SiteOpening.values.where((w) => w.glyph == opening.markGlyph).firstOrNull;

  // ------------------------------------------------------------------ lines

  /// [plan] with a line from [a] to [b], as if it had been drawn on the
  /// sheet there: level, upright or at a slope as it was drawn, the
  /// opening's where it was started inside one, and completed to what it
  /// was heading for. Null where none of it is inside the place.
  static Design? withLine(Design plan, Vec2 a, Vec2 b, {required String id}) {
    final outline = plan.frame?.outline;
    final kept = outline == null ? null : _within(Segment(a, b), outline);
    if (kept == null) return null;
    final next = _read(
      plan.copyWith(sketch: plan.sketch.add(_stroke(id, [kept.a, kept.b]))),
    );
    return next.dividers.any((d) => d.fromStrokeId == id) ? next : null;
  }

  /// What of [line] is inside [box], or null where nothing is.
  static Segment? _within(Segment line, Polygon box) {
    var from = 0.0, to = 1.0;
    final d = line.b - line.a;
    for (final (at, along, low, high) in [
      (line.a.x, d.x, box.left, box.right),
      (line.a.y, d.y, box.top, box.bottom),
    ]) {
      if (along.abs() < 1e-9) {
        if (at < low || at > high) return null;
        continue;
      }
      final one = (low - at) / along, other = (high - at) / along;
      from = math.max(from, math.min(one, other));
      to = math.min(to, math.max(one, other));
    }
    return to <= from ? null : Segment(line.a + d * from, line.a + d * to);
  }

  /// [plan] with the line called [id] moved so that it passes through [to],
  /// at the angle it has, its ink with it.
  static Design moved(Design plan, String id, Vec2 to) =>
      InkFollows.edit(plan, DesignEdits.moveDividerAcross(plan, id, to));

  /// [plan] without the line called [id].
  static Design withoutLine(Design plan, String id) {
    final bar = plan.dividerById(id);
    if (bar == null) return plan;
    final ink = bar.fromStrokeId;
    return DesignEdits.delete(
      ink == null ? plan : plan.copyWith(sketch: plan.sketch.erase(ink)),
      id,
    );
  }

  // --------------------------------------------------------------- openings

  /// [plan] with the part from [from] to [to] opening [way]: one part, or
  /// several with the lines between them, which are then inside it.
  ///
  /// It is a mark drawn over the parts it is about, said by a finger: every
  /// line wholly between them is the opening's, as a line a mark is drawn
  /// through is. Null where no part is there, or where a line between them
  /// runs on past them, because then they are not one part.
  static Design? opened(
    Design plan,
    Vec2 from,
    Vec2 to,
    SiteOpening way, {
    required String id,
  }) {
    final chosen = partsBetween(plan, from, to);
    if (chosen.isEmpty) return null;
    // Whatever said how these opened before is said again now.
    final said = {for (final part in chosen) part.id};
    final marks = {
      for (final o in plan.openings)
        if (said.contains(o.sectionId)) o.id: o,
    };
    if (chosen.length == 1) {
      if (marks.values.firstOrNull case final already?) {
        return turned(plan, already.id, way);
      }
      return _marked(plan, chosen.single, way, id);
    }
    var clear = plan;
    for (final open in marks.keys) {
      clear = turned(clear, open, null);
    }

    final left = chosen.map((s) => s.outline.left).reduce(math.min);
    final right = chosen.map((s) => s.outline.right).reduce(math.max);
    final top = chosen.map((s) => s.outline.top).reduce(math.min);
    final bottom = chosen.map((s) => s.outline.bottom).reduce(math.max);
    final between = <DividerElement>[];
    for (final bar in clear.topLevelDividers) {
      // An end stands in the member it meets: the frame, or another bar.
      final reach =
          Tol.samePointMm +
          math.max(
            clear.frame!.profileMm,
            clear.dividers.map((d) => d.widthMm).reduce(math.max),
          );
      bool held(Vec2 p, double by) =>
          p.x > left - by &&
          p.x < right + by &&
          p.y > top - by &&
          p.y < bottom + by;
      if (!held(bar.segment.midpoint, 0) &&
          !_crosses(bar.segment, left, top, right, bottom)) {
        continue;
      }
      if (!held(bar.a, reach) || !held(bar.b, reach)) return null;
      between.add(bar);
    }
    final ids = {for (final bar in between) bar.id};
    final whole = SectionBuilder.rebuild(
      clear.copyWith(
        dividers: [
          for (final bar in clear.dividers)
            if (!ids.contains(bar.id)) bar,
        ],
      ),
    );
    final middle = Vec2((left + right) / 2, (top + bottom) / 2);
    final region = whole.topLevelSections
        .where((s) => s.outline.contains(middle))
        .firstOrNull;
    if (region == null ||
        (region.outline.width - (right - left)).abs() > 2 ||
        (region.outline.height - (bottom - top)).abs() > 2) {
      return null;
    }
    // A part nobody chose is never taken in with the ones they did.
    for (final other in clear.topLevelSections) {
      if (!said.contains(other.id) &&
          region.outline.contains(other.outline.centroid)) {
        return null;
      }
    }
    final mark = SiteToDesign.mark(way, middle, region.outline);
    final opening = 'opening-$id';
    var next = DesignEdits.setOpening(
      whole.copyWith(sketch: whole.sketch.add(_stroke(id, mark))),
      region.id,
      openingId: opening,
      mechanism: way.mechanism(sliding: plan.kind.slides),
      markAt: middle,
      markGlyph: way.glyph,
      fromStrokeId: id,
    );
    for (final bar in between) {
      final on = next.openingById(opening)?.sectionId;
      if (on == null) return null;
      next = DesignEdits.setDividerParent(
        next.copyWith(
          dividers: [...next.dividers, bar.copyWith(clearParent: true)],
        ),
        bar.id,
        on,
      );
      if (next.dividerById(bar.id)?.parentId == null) return null;
    }
    // What each part was made of is still what it is made of.
    final before = Infill.partsOf(plan);
    return Infill.fill(next, {
      for (final part in Infill.partsOf(next))
        part.id: ?before
            .where((b) => b.outline.contains(part.outline.centroid))
            .firstOrNull
            ?.finish,
    });
  }

  static bool _crosses(
    Segment bar,
    double left,
    double top,
    double right,
    double bottom,
  ) {
    for (var i = 1; i < 20; i++) {
      final p = bar.a + (bar.b - bar.a) * (i / 20);
      if (p.x > left + 1 &&
          p.x < right - 1 &&
          p.y > top + 1 &&
          p.y < bottom - 1) {
        return true;
      }
    }
    return false;
  }

  /// The main divisions a drag from [from] to [to] is about: the ones it
  /// goes through, and those mostly under it.
  static List<SectionElement> partsBetween(Design plan, Vec2 from, Vec2 to) {
    final left = math.min(from.x, to.x), right = math.max(from.x, to.x);
    final top = math.min(from.y, to.y), bottom = math.max(from.y, to.y);
    final along = [for (var i = 0; i <= 40; i++) from + (to - from) * (i / 40)];
    return [
      for (final section in plan.topLevelSections)
        if (along.any(section.outline.contains) ||
            _under(section.outline, left, right, top, bottom) > 0.5)
          section,
    ];
  }

  static double _under(
    Polygon at,
    double left,
    double right,
    double top,
    double bottom,
  ) {
    final across = math.min(right, at.right) - math.max(left, at.left);
    final down = math.min(bottom, at.bottom) - math.max(top, at.top);
    return across <= 0 || down <= 0
        ? 0
        : across * down / (at.width * at.height);
  }

  static Design? _marked(
    Design plan,
    SectionElement section,
    SiteOpening way,
    String id,
  ) {
    final next = _read(
      plan.copyWith(
        sketch: plan.sketch.add(
          _stroke(
            id,
            SiteToDesign.mark(way, section.outline.centroid, section.outline),
          ),
        ),
      ),
    );
    return next.openings.any((o) => o.fromStrokeId == id) ? next : null;
  }

  /// [plan] with the opening called [id] opening [way] instead, everything
  /// inside it as it was — or no longer an opening, where [way] is null. Its
  /// lines then stay in the part they are in.
  static Design turned(Design plan, String id, SiteOpening? way) {
    final opening = plan.openingById(id);
    if (opening == null) return plan;
    final ink = opening.fromStrokeId;
    if (way == null) {
      return DesignEdits.setOpeningMechanism(
        ink == null ? plan : plan.copyWith(sketch: plan.sketch.erase(ink)),
        id,
        OpeningMechanism.fixed,
      );
    }
    final region = plan.sectionById(opening.sectionId)!.outline;
    final at = opening.markAt ?? region.centroid;
    return DesignEdits.setOpening(
      ink == null
          ? plan
          : plan.copyWith(
              sketch: plan.sketch.replace(
                _stroke(ink, SiteToDesign.mark(way, at, region)),
              ),
            ),
      opening.sectionId,
      openingId: id,
      mechanism: way.mechanism(sliding: plan.kind.slides),
      direction: opening.direction,
      markAt: at,
      markGlyph: way.glyph,
      fromStrokeId: ink,
    );
  }

  // ---------------------------------------------------- what a part is made of

  /// [plan] with the part called [id] filled with [finish]. That the parts
  /// were said is kept, so they are not asked about again on the sheet.
  static Design filled(Design plan, String id, Finish finish) =>
      Infill.fill(plan, {id: finish}).copyWith(partsAsked: true);

  /// [plan] with the opening called [id] a door or a window, or worked by
  /// another handle.
  static Design furnished(
    Design plan,
    String id, {
    DesignKind? kind,
    HardwareKind? handle,
  }) => OpeningHardware.settle(
    plan.copyWith(
      openings: [
        for (final o in plan.openings)
          o.id == id ? o.copyWith(kind: kind, handleKind: handle) : o,
      ],
    ),
  );

  // -------------------------------------------------------- into the design

  /// [design] drawn as [plan] is: its lines, its openings, what fills them
  /// and what works them, with the ink they are read from. Who the design
  /// is for, what it is called, its price and its own frame's colour are
  /// left as they are; its sizes are the user's to give.
  static Design into(Design design, Design plan) {
    var drawn = plan;
    if (!plan.partsAsked) {
      if ((design.construction, design.infill) case (
        final construction?,
        final infill?,
      )) {
        drawn = Infill.fillWhole(plan, construction, infill);
      }
    }
    final finish = design.frame?.finish;
    return design.copyWith(
      sketch: drawn.sketch,
      frame: finish == null
          ? drawn.frame
          : drawn.frame?.copyWith(finish: finish),
      dividers: drawn.dividers,
      sections: drawn.sections,
      openings: drawn.openings,
      hardware: drawn.hardware,
      dimensions: const [],
      texts: const [],
      arrows: const [],
      measured: const {},
      construction: plan.partsAsked && design.kind.asksConstruction
          ? Construction.both
          : null,
      partsAsked: plan.partsAsked,
      sketchUnread: false,
    );
  }
}
