import '../../domain/dimensions/measurements.dart';
import '../../domain/editing/design_edits.dart';
import '../../domain/geometry/vec2.dart';
import '../../domain/model/design.dart';
import '../../domain/model/elements.dart';
import '../../domain/model/infill.dart';
import '../../domain/model/materials.dart';
import '../../domain/recognition/interpreter.dart';
import '../../domain/sections/section_builder.dart';
import '../../domain/sketch/stroke.dart';

/// The designs the welcome shows being built, one for each category.
///
/// **They are designs, not pictures.** Each is drawn here as strokes on a
/// sheet — an outline, the lines across it, a mark in each part that opens —
/// and read by the very reading a user's own drawing goes through, then
/// built by the same solid. So what somebody sees on their first screen is
/// exactly what the application does with a drawing, and nothing else.
abstract final class WelcomeDesigns {
  /// A door: frosted glass over a cream panel, in white.
  static final Design door = _made(
    DesignKind.door,
    1100,
    2200,
    marks: const [(550, 1100, true)],
    inside: 1450,
    glass: GlassLook.frosted,
    panel: 0xFFEFE2B4,
    frame: _white,
  );

  /// A window: two sashes that open away from each other, in white.
  static final Design window = _made(
    DesignKind.window,
    1900,
    1350,
    lines: const [
      [Vec2(950, 0), Vec2(950, 1350)],
    ],
    marks: const [(475, 675, true), (1425, 675, false)],
    frame: _white,
    hardware: HardwareColour.silver,
  );

  /// A sliding set: four panels, the middle two parting over the outer.
  static final Design sliding = _made(
    DesignKind.sliding,
    3600,
    2200,
    lines: const [
      [Vec2(900, 0), Vec2(900, 2200)],
      [Vec2(1800, 0), Vec2(1800, 2200)],
      [Vec2(2700, 0), Vec2(2700, 2200)],
    ],
    marks: const [(1350, 1100, false), (2250, 1100, true)],
    hardware: HardwareColour.black,
    frame: _cream,
  );

  /// A door and a window in one frame, a panel under the window.
  static final Design both = _made(
    DesignKind.both,
    2500,
    2200,
    lines: const [
      [Vec2(1050, 0), Vec2(1050, 2200)],
      [Vec2(1050, 1250), Vec2(2500, 1250)],
    ],
    marks: const [(525, 1100, true), (1775, 625, false)],
    kinds: const [DesignKind.door, DesignKind.window],
    glass: GlassLook.clear,
    panel: 0xFFEFE2B4,
    inside: 1500,
    frame: _white,
  );

  /// The glazed end of a room under a pitched roof: two slopes meeting at a
  /// peak, a pair of doors in the middle standing open, and glass cut to the
  /// slopes above them.
  static final Design angled = _made(
    DesignKind.angled,
    3800,
    3300,
    outline: const [
      Vec2(0, 1150),
      Vec2(1900, 0),
      Vec2(3800, 1150),
      Vec2(3800, 3300),
      Vec2(0, 3300),
      Vec2(0, 1150),
    ],
    lines: const [
      [Vec2(0, 1330), Vec2(3800, 1330)],
      [Vec2(950, 575), Vec2(950, 3300)],
      [Vec2(2850, 575), Vec2(2850, 3300)],
      [Vec2(1900, 1330), Vec2(1900, 3300)],
    ],
    marks: const [(1425, 2300, true), (2375, 2300, false)],
    kinds: const [DesignKind.door],
    outward: true,
    frame: _white,
    hardware: HardwareColour.black,
  );

  // Finishes that stand out on the welcome page's green.
  static const _cream = Finish(colour: 0xFFF7EDCB, material: MaterialKind.upvc);
  static const _white = Finish(colour: 0xFFF1F2F2, material: MaterialKind.upvc);

  static Stroke _pen(String id, List<Vec2> through) => Stroke(
    id: id,
    samples: [
      for (var leg = 0; leg + 1 < through.length; leg++)
        for (var i = 0; i < 24; i++)
          StrokeSample(through[leg].lerp(through[leg + 1], i / 24)),
      StrokeSample(through.last),
    ],
  );

  /// A design [width] by [height], drawn, read and finished.
  ///
  /// [marks] are where the `<` and `>` are drawn, the last figure true for a
  /// `>`. [inside] is how far down the first opening a line is drawn, glass
  /// above it and [panel] below — and, in a design of both kinds, what is
  /// under its window is that panel too.
  static Design _made(
    DesignKind kind,
    double width,
    double height, {
    List<Vec2>? outline,
    List<List<Vec2>> lines = const [],
    required List<(double, double, bool)> marks,
    List<DesignKind> kinds = const [],
    double? inside,
    GlassLook glass = GlassLook.clear,
    int? panel,
    required Finish frame,
    HardwareColour hardware = HardwareColour.silver,
    bool outward = false,
  }) {
    final drawn = [
      _pen(
        'outline',
        outline ??
            [
              const Vec2(0, 0),
              Vec2(width, 0),
              Vec2(width, height),
              Vec2(0, height),
              const Vec2(0, 0),
            ],
      ),
      for (final (i, line) in lines.indexed) _pen('line-$i', line),
      for (final (i, (x, y, right)) in marks.indexed)
        _pen('mark-$i', [
          Vec2(x + (right ? -60 : 60), y - 110),
          Vec2(x + (right ? 60 : -60), y),
          Vec2(x + (right ? -60 : 60), y + 110),
        ]),
    ];
    var design = SketchInterpreter.interpret(
      Design.empty(
        id: 'welcome-${kind.name}',
        kind: kind,
        name: '',
        now: DateTime(2026),
      ).copyWith(sketch: Sketch(strokes: drawn)),
    ).design;

    if (kinds.isNotEmpty) {
      final order = design.openingsInOrder;
      design = SectionBuilder.rebuild(
        design.copyWith(
          openings: [
            for (final (i, o) in order.indexed)
              o.copyWith(
                kind: kinds[i.clamp(0, kinds.length - 1)],
                direction: outward ? OpeningDirection.outward : null,
              ),
          ],
        ),
      );
    }
    if (inside != null) {
      final first = design.openingsInOrder.first;
      final middle = design.outlineOf(first)!.centroid.x;
      design = DesignEdits.addLineInside(
        design,
        first.sectionId,
        id: 'inside',
        at: Vec2(middle, inside),
        horizontal: true,
      );
    }
    final parts = Infill.partsOf(design);
    design = Infill.fill(design, {
      for (final part in parts)
        part.id: panel != null && part.outline.centroid.y > height * 0.62
            ? Finish(colour: panel, material: MaterialKind.panel)
            : glass.finish,
    });
    return design.copyWith(
      frame: design.frame!.copyWith(finish: frame),
      dividers: [for (final d in design.dividers) d.copyWith(finish: frame)],
      hardware: [
        for (final h in design.hardware)
          h.copyWith(
            finish: Finish(
              colour: hardware.colour,
              material: MaterialKind.steel,
            ),
          ),
      ],
      // The sizes it is drawn at are its sizes.
      measured: {Measurements.widthKey, Measurements.heightKey},
    );
  }
}
