import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../domain/dimensions/dimension_chain.dart';

/// The conventions a technical drawing is drawn to.
///
/// Line weight carries meaning on a drawing: the heaviest line is what the
/// section is cut through, the lightest is annotation. Keeping them in one
/// place is what stops a drawing turning into a picture.
abstract final class Cad {
  /// The drawing on a light sheet.
  ///
  /// One family of cool slates for the drawing itself, stepping down with
  /// the weight, on a sheet a shade off white; pale tones for what the
  /// parts are; and the only full colours on it are the ones that say what
  /// a figure measures ([CadColours.measuring]).
  static const CadColours paper = CadColours(
    sheet: Color(0xFFFDFDFC),
    border: Color(0xFFCBD0D6),
    heavy: Color(0xFF12161C),
    medium: Color(0xFF343C47),
    light: Color(0xFF6F7883),
    dimension: Color(0xFFB4232F),
    hidden: Color(0xFF8A96A8),
    glass: Color(0xFFDFEDF4),
    glassLine: Color(0xFF86A9BC),
    shine: Color(0x80FFFFFF),
    hatch: Color(0xFFA89C88),
    panel: Color(0xFFF1ECE3),
    structure: Color(0xFFE6E8EA),
    grid: Color(0xFFECEEF0),
    gridStrong: Color(0xFFDCE0E4),
    selection: Color(0xFFC9861A),
    grip: Color(0xFF2563EB),
    snap: Color(0xFF0D9488),
    overall: Color(0xFF12161C),
    opening: Color(0xFF156B3A),
    division: Color(0xFF5B6672),
    daylight: Color(0xFF404A56),
    unknown: Color(0xFF013E37),
  );

  /// The same drawing on a dark sheet, for the dark appearance.
  ///
  /// Every colour keeps its meaning and its rank: the heaviest line is
  /// still the one that stands out most and annotation still the one that
  /// stands out least, now light on dark rather than dark on light. Each is
  /// chosen to be read against [CadColours.sheet] rather than inverted.
  static const CadColours night = CadColours(
    sheet: Color(0xFF12161D),
    border: Color(0xFF334155),
    heavy: Color(0xFFE8EDF4),
    medium: Color(0xFFBAC5D3),
    light: Color(0xFF8E9BAD),
    dimension: Color(0xFFF472B6),
    hidden: Color(0xFF7A879A),
    glass: Color(0xFF17303F),
    glassLine: Color(0xFF6FA3BF),
    shine: Color(0x1FFFFFFF),
    hatch: Color(0xFF7B7163),
    panel: Color(0xFF2D2822),
    structure: Color(0xFF2C3542),
    grid: Color(0xFF232A35),
    gridStrong: Color(0xFF323C4A),
    selection: Color(0xFFE8B84A),
    grip: Color(0xFF7CB0FF),
    snap: Color(0xFF4FD0B3),
    overall: Color(0xFFF1F4F8),
    opening: Color(0xFF8FDDC0),
    division: Color(0xFF97A3B1),
    daylight: Color(0xFFB6C0CC),
    unknown: Color(0xFFFFEFB3),
  );

  /// Line weights in pixels, at any zoom: a drawing's line weights do not
  /// change when you look closer at it.
  ///
  /// **Each rank a clear step from the next**, as a draughtsman's pens are
  /// (0.7, 0.5, 0.35, 0.25, 0.18 mm — each about √2 finer than the last), so
  /// what a line is can be read from its weight alone:
  ///
  /// | Weight | What |
  /// | --- | --- |
  /// | [outline] | The outside of the frame: the design's own edge |
  /// | [profile], [bar] | The frame's daylight edge, a leaf, a mullion or transom |
  /// | [glazingBar] | A bar drawn inside a section |
  /// | [detail] | Where glass or a panel meets what holds it |
  /// | [annotation] | Dimensions, and the swing of a leaf |
  /// | [hairline] | Hatching, sightlines, the bead, centre lines, the grid |
  static const double outline = 2.4;
  static const double profile = 1.4;
  static const double bar = 1.4;

  /// A bar drawn inside a section — a glazing bar within a sash or a light,
  /// which is a smaller member than the mullion beside it and is drawn as
  /// one. The weight is how a reader tells the two apart.
  static const double glazingBar = 1.0;
  static const double detail = 0.7;
  static const double annotation = 0.6;
  static const double hairline = 0.4;

  /// The hand the drawing is lettered in, and what stands in for a letter it
  /// does not have: the Kurdish of the words beside the figures.
  static const String family = 'IBM Plex Sans Condensed';
  static const List<String> fallback = ['Noto Sans', 'Noto Sans Arabic'];

  static const double textSize = 12.5;
  static const double smallTextSize = 10;

  /// The whole design's own size is written larger than what it is divided
  /// into: the first figure anybody looks for.
  static const double overallTextSize = 15;

  /// The stroke a measurement starts and stops at: a building drawing's
  /// slash, at forty-five degrees, a step heavier than the line it is on.
  static const double tick = 4.6;
  static const double tickWeight = 1.7;

  /// How far the first row of dimensions sits outside the drawing, and the
  /// step out to each row after it, in pixels.
  static const double dimensionGap = 46;
  static const double dimensionStep = 34;

  /// The gap between the geometry and the start of its witness line, so the
  /// dimension never touches what it measures.
  static const double witnessGap = 5;

  /// How far the witness line runs past the dimension line.
  static const double witnessOvershoot = 6;

  static Paint stroke(Color colour, double width, {bool round = false}) =>
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..color = colour
        ..strokeCap = round ? StrokeCap.round : StrokeCap.butt;

  static Paint fill(Color colour) => Paint()
    ..style = PaintingStyle.fill
    ..color = colour;

  /// A dashed version of a path, for the lines a drawing shows as hidden:
  /// an opening's swing, a centre line, anything behind something else.
  static Path dashed(Path source, {double dash = 7, double gap = 4.5}) {
    final out = Path();
    for (final metric in source.computeMetrics()) {
      var at = 0.0;
      while (at < metric.length) {
        final next = at + dash;
        out.addPath(
          metric.extractPath(at, next.clamp(0, metric.length)),
          Offset.zero,
        );
        at = next + gap;
      }
    }
    return out;
  }

  static TextPainter label(
    String text, {
    Color colour = const Color(0xFF1B2433),
    double size = textSize,
    FontWeight weight = FontWeight.w500,
    double spacing = 0.2,
  }) => TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontFamily: family,
        fontFamilyFallback: fallback,
        fontSize: size,
        height: 1.1,
        fontWeight: weight,
        color: colour,
        // Never in a joined hand: spacing its letters pulls words apart.
        letterSpacing: _joined.hasMatch(text) ? 0 : spacing,
        // Figures all one width, so a column of them lines up and a size
        // does not shift as it is typed over.
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    ),
    textDirection: _joined.hasMatch(text)
        ? TextDirection.rtl
        : TextDirection.ltr,
  )..layout();

  /// The way [text] is read.
  static TextDirection directionOf(String text) =>
      _joined.hasMatch(text) ? TextDirection.rtl : TextDirection.ltr;

  static final _joined = RegExp(r'[\u0600-\u06FF]');

  /// The end of a measurement on a dimension line, square to the drawing
  /// whichever way the line runs.
  static void slash(Canvas canvas, Offset at, Color colour) =>
      canvas.drawLine(
        at + const Offset(-tick, tick),
        at + const Offset(tick, -tick),
        stroke(colour, tickWeight),
      );

  /// The room kept clear round a figure, either side and above and below —
  /// and what a finger has to hit.
  static const Size pillPadding = Size(7, 3.5);

  /// A size nobody has given yet, in a pill of [colour] centred on [at], so
  /// it is seen among the figures as the one thing still to do. [turned]
  /// reads it up the page.
  static void pill(
    Canvas canvas,
    String text,
    Offset at, {
    required Color colour,
    required CadColours ink,
    bool turned = false,
  }) {
    final words = label(
      text,
      colour: colour,
      weight: FontWeight.w600,
    );
    final box = Rect.fromCenter(
      center: Offset.zero,
      width: words.width + 2 * pillPadding.width,
      height: words.height + 2 * pillPadding.height,
    );
    canvas
      ..save()
      ..translate(at.dx, at.dy);
    if (turned) canvas.rotate(-math.pi / 2);
    final shape = RRect.fromRectAndRadius(
      box.deflate(1),
      const Radius.circular(5),
    );
    canvas
      ..drawRRect(shape, fill(ink.sheet))
      ..drawRRect(shape, fill(colour.withValues(alpha: 0.07)))
      ..drawRRect(shape, stroke(colour, 1.1));
    words.paint(canvas, Offset(-words.width / 2, -words.height / 2));
    canvas.restore();
  }

  /// [text] written centred on [at], over whatever is under it, with a thin
  /// rim of the [paper] round every letter rather than a box — the text mask
  /// a drawing gives lettering laid over hatching, which keeps the lines
  /// under it running right up to the words. [turned] reads it up the page.
  static void write(
    Canvas canvas,
    String text,
    Offset at, {
    required Color colour,
    required Color paper,
    double size = textSize,
    FontWeight weight = FontWeight.w500,
    double spacing = 0.2,
    bool turned = false,
  }) {
    TextPainter make(Paint? foreground) => TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: family,
          fontFamilyFallback: fallback,
          fontSize: size,
          height: 1.1,
          fontWeight: weight,
          letterSpacing: _joined.hasMatch(text) ? 0 : spacing,
          fontFeatures: const [FontFeature.tabularFigures()],
          color: foreground == null ? colour : null,
          foreground: foreground,
        ),
      ),
      textDirection: _joined.hasMatch(text)
          ? TextDirection.rtl
          : TextDirection.ltr,
    )..layout();

    final rim = make(
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeJoin = StrokeJoin.round
        ..color = paper,
    );
    final ink = make(null);
    canvas.save();
    canvas.translate(at.dx, at.dy);
    if (turned) canvas.rotate(-math.pi / 2);
    final corner = Offset(-ink.width / 2, -ink.height / 2);
    rim.paint(canvas, corner);
    ink.paint(canvas, corner);
    canvas.restore();
  }
}

/// The colours a technical drawing is drawn in, as one set: [Cad.paper] on
/// a light sheet and [Cad.night] on a dark one. A painter is handed one and
/// draws everything in it, so the two appearances are the same drawing with
/// the same weights and nothing else.
@immutable
class CadColours {
  /// Paper.
  final Color sheet;
  final Color border;

  /// The drawing itself.
  final Color heavy;
  final Color medium;
  final Color light;

  /// A measurement the user drew themselves.
  final Color dimension;
  final Color hidden;

  /// Materials, as a drawing shows them rather than as they look.
  final Color glass;
  final Color glassLine;
  final Color hatch;

  /// The light lying across a pane.
  final Color shine;

  /// The flat tone of a solid infill that has no colour of its own to show —
  /// a panel is drawn in the colour the user gave it — and [hatch] the line
  /// set in from its edge.
  final Color panel;

  /// The flat tone of the frame, the sashes and the bars.
  final Color structure;

  final Color grid;
  final Color gridStrong;

  final Color selection;
  final Color grip;
  final Color snap;

  /// What each kind of figure measures, in its own ink: the whole and a
  /// side of it, an opening, what is inside one, a main division — and a
  /// size nobody has given yet.
  final Color overall;
  final Color opening;
  final Color division;
  final Color daylight;
  final Color unknown;

  /// The ink a figure measuring [of] is in.
  Color measuring(ChainRunOf of) => switch (of) {
    ChainRunOf.overall || ChainRunOf.side => overall,
    ChainRunOf.opening => opening,
    ChainRunOf.division => division,
    ChainRunOf.daylight => daylight,
  };

  const CadColours({
    required this.sheet,
    required this.border,
    required this.heavy,
    required this.medium,
    required this.light,
    required this.dimension,
    required this.hidden,
    required this.glass,
    required this.glassLine,
    required this.hatch,
    required this.shine,
    required this.panel,
    required this.structure,
    required this.grid,
    required this.gridStrong,
    required this.selection,
    required this.grip,
    required this.snap,
    required this.overall,
    required this.opening,
    required this.division,
    required this.daylight,
    required this.unknown,
  });

  /// Whether this is a dark sheet.
  bool get isDark => sheet.computeLuminance() < 0.2;

  /// [colour] as it should be drawn on this sheet: exactly itself wherever
  /// it can be read there, and otherwise the same hue at the opposite
  /// lightness. See [legibleOn].
  Color legible(Color colour) => legibleOn(sheet, colour);
}

/// [colour] as it has to be drawn on [ground] to be seen.
///
/// The user's own ink, notes and arrows keep the colour they were made in,
/// and on paper that is always exactly what is drawn — the light appearance
/// is untouched by this. On a dark sheet a pen colour chosen on white — the
/// house green, black — would all but vanish, so where [colour] is too
/// close to [ground] to read it is drawn at the mirrored lightness, keeping
/// its hue: dark green ink shows as pale green, black as near white. Only
/// how it is shown changes; the design keeps the colour it was given.
Color legibleOn(Color ground, Color colour) {
  if (ground.computeLuminance() >= 0.2) return colour;
  if (_contrast(ground, colour) >= 3) return colour;
  final hsl = HSLColor.fromColor(colour);
  // Light enough to read, and softened, so a vivid ink does not glare.
  return hsl
      .withLightness((1 - hsl.lightness).clamp(0.7, 0.84))
      .withSaturation(math.min(hsl.saturation, 0.6))
      .toColor()
      .withValues(alpha: colour.a);
}

/// The line set in from the edge of a panel of [colour]: the same colour a
/// step darker, or a step lighter on a dark one, so it reads as a groove in
/// that panel and never as a colour of its own.
Color grooveIn(Color colour) => colour.computeLuminance() > 0.08
    ? Color.lerp(colour, const Color(0xFF000000), 0.32)!
    : Color.lerp(colour, const Color(0xFFFFFFFF), 0.34)!;

/// [colour] where it can be read on [ground], and otherwise near-black or
/// near-white, whichever can: a line or a word drawn over a panel in the
/// user's own colour, whatever colour that is.
Color readableOn(Color ground, Color colour) {
  if (_contrast(ground, colour) >= 3) return colour;
  const dark = Color(0xFF1B2433), pale = Color(0xFFF9FAFC);
  return _contrast(ground, dark) >= _contrast(ground, pale) ? dark : pale;
}

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final (hi, lo) = la > lb ? (la, lb) : (lb, la);
  return (hi + 0.05) / (lo + 0.05);
}
