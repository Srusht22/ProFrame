import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proframe/app/canvas/cad_layers.dart';
import 'package:proframe/app/canvas/cad_painter.dart';
import 'package:proframe/app/canvas/cad_style.dart';
import 'package:proframe/app/canvas/view_transform.dart';
import 'package:proframe/domain/geometry/polygon.dart';
import 'package:proframe/domain/geometry/vec2.dart';
import 'package:proframe/domain/model/design.dart';
import 'package:proframe/domain/model/design_geometry.dart';
import 'package:proframe/domain/model/elements.dart';
import 'package:proframe/domain/model/infill.dart';
import 'package:proframe/domain/model/materials.dart';
import 'package:proframe/domain/model/opening_leaf.dart';

import '../domain/rendering_geometry_baseline_test.dart' as base;

// Phase 13 of the CAD and 3D work: what each part is made of, on the
// drawing, as a drawing shows it.
//
// Three things must be told apart at a glance, and nothing may be noisy:
//
// - **The frame** — and a sash, a mullion, a transom — is structure: one
//   flat light grey band under its heavy outline, whatever it is made of.
// - **Glass** is the sheet's pale glass tint and the two strokes across a
//   corner; frosted glass is stippled and tinted glass a controlled shade
//   darker. Never a heavy fill.
// - **A panel** is in the colour the user gave it, with a line set in from
//   its edge.
//
// A panel used to be one quiet beige whatever its colour was, with the
// colour written on it. The user did not want that — *do not use beige for
// the panel, use the colour we used for the design* — so since 1.6.0 the
// drawing shows a panel in the colour the solid builds it in, and names it
// too. The application chooses no colour for it: the only colour on the
// sheet that is not the drawing's own is the one the user picked.

const _size = Size(900, 720);

const _materials = CadLayers(
  grid: false,
  dimensions: false,
  annotations: false,
  openings: false,
);

ViewTransform _viewOf(Design d) => ViewTransform.fit(
  d.frame!.outline,
  _size,
  padding: const EdgeInsets.all(40),
);

Future<Uint8List> _paint(
  Design d, {
  CadColours ink = Cad.paper,
  CadLayers layers = _materials,
}) async {
  final recorder = ui.PictureRecorder();
  CadPainter(
    design: d,
    view: _viewOf(d),
    layers: layers,
    ink: ink,
  ).paint(Canvas(recorder), _size);
  final image = await recorder.endRecording().toImage(
    _size.width.round(),
    _size.height.round(),
  );
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  image.dispose();
  return data!.buffer.asUint8List();
}

int _argb(Uint8List rgba, int x, int y) {
  final i = (y * _size.width.round() + x) * 4;
  return 0xFF000000 | rgba[i] << 16 | rgba[i + 1] << 8 | rgba[i + 2];
}

/// The colours in a small square round [at], and how often each is seen.
Map<int, int> _patch(Uint8List rgba, Offset at, {int half = 8}) {
  final seen = <int, int>{};
  for (var y = at.dy.round() - half; y <= at.dy.round() + half; y++) {
    for (var x = at.dx.round() - half; x <= at.dx.round() + half; x++) {
      final c = _argb(rgba, x, y);
      seen[c] = (seen[c] ?? 0) + 1;
    }
  }
  return seen;
}

int _modal(Map<int, int> patch) =>
    patch.entries.reduce((a, b) => a.value >= b.value ? a : b).key;

bool _near(int a, Color b, {int by = 2}) {
  for (final (shift, channel) in [(16, b.r), (8, b.g), (0, b.b)]) {
    if (((a >> shift & 0xFF) - (channel * 255).round()).abs() > by) {
      return false;
    }
  }
  return true;
}

int _chroma(Color c) {
  final v = [(c.r * 255).round(), (c.g * 255).round(), (c.b * 255).round()];
  return v.reduce((a, b) => a > b ? a : b) - v.reduce((a, b) => a < b ? a : b);
}

/// Where to look at each kind of part on [d]: a point on the frame's
/// jamb clear of its sightlines, one inside the clear fixed light, and one
/// inside the panel.
({Offset frame, Offset glass, Offset panel, Offset bar}) _where(Design d) {
  final view = _viewOf(d);
  final outline = d.frame!.outline;
  final profile = d.frame!.profileMm;
  final sightlines = DesignGeometry.of(d).frameProfile!.sightlines;
  // Across the right jamb, the widest stretch between the sightlines.
  final marks = [0.0, ...sightlines, profile]..sort();
  var at = 0.0, widest = 0.0;
  for (var i = 1; i < marks.length; i++) {
    if (marks[i] - marks[i - 1] > widest) {
      widest = marks[i] - marks[i - 1];
      at = (marks[i] + marks[i - 1]) / 2;
    }
  }
  final frame = view.toScreen(
    Vec2(outline.right - at, outline.top + outline.height * 0.7),
  );

  Polygon fill(String id) => OpeningLeaf.fillOf(d, d.sectionById(id)!);
  final light = d.topLevelSections.firstWhere((s) => d.openingOf(s.id) == null);
  final glass = fill(light.id);
  final opening = d.openings.single.sectionId;
  final panes = d.childSectionsOf(opening)
    ..sort((a, b) => a.outline.top.compareTo(b.outline.top));
  final panel = fill(panes.last.id);
  final bar = d.dividers.firstWhere((b) => b.parentId == null);
  final body = DesignGeometry.of(d).barBody(bar);
  return (
    frame: frame,
    glass: view.toScreen(
      Vec2(glass.centroid.x, glass.top + glass.height * 0.8),
    ),
    panel: view.toScreen(
      Vec2(panel.centroid.x, panel.top + panel.height * 0.8),
    ),
    bar: view.toScreen(
      Vec2(body.centroid.x, outline.top + outline.height * 0.7),
    ),
  );
}

SectionElement _panelSection(Design d) =>
    (d.childSectionsOf(d.openings.single.sectionId)
          ..sort((a, b) => a.outline.top.compareTo(b.outline.top)))
        .last;

/// What the door's panel fills.
Polygon _panelOf(Design d) => OpeningLeaf.fillOf(d, _panelSection(d));

void main() {
  final door = base.door();

  group('frame, glass and panel are three things on the sheet', () {
    for (final (name, ink) in [('paper', Cad.paper), ('night', Cad.night)]) {
      test('on $name: each by its own convention', () async {
        final rgba = await _paint(door, ink: ink);
        final at = _where(door);

        final frame = _patch(rgba, at.frame, half: 2);
        final glass = _patch(rgba, at.glass);
        final panel = _patch(rgba, at.panel);

        // The frame: flat, in the colour it is made in — since 1.10.0, as the
        // panel has been since 1.6.0.
        expect(
          _near(_modal(frame), Color(door.frame!.finish.colour)),
          isTrue,
          reason: _modal(frame).toRadixString(16),
        );
        // Glass: the sheet's glass tint, going without a step from the sky
        // it takes at its head to the ground at its foot.
        expect(
          _near(_modal(glass), ink.glass, by: 20),
          isTrue,
          reason: _modal(glass).toRadixString(16),
        );
        for (final c in glass.keys) {
          expect(_near(c, Color(_modal(glass)), by: 4), isTrue);
        }
        if (!ink.isDark) {
          final light = door.topLevelSections.firstWhere(
            (s) => door.openingOf(s.id) == null,
          );
          final whole = OpeningLeaf.fillOf(door, light);
          double at(double down) => Color(
            _modal(
              _patch(
                rgba,
                _viewOf(door).toScreen(
                  Vec2(
                    whole.left + whole.width * 0.88,
                    whole.top + whole.height * down,
                  ),
                ),
                half: 3,
              ),
            ),
          ).computeLuminance();
          expect(at(0.95), greaterThan(at(0.08)));
        }
        // A panel: the colour the user gave it, evenly, in the shadow of
        // what it is set back in along its edge.
        final given = Color(_panelSection(door).finish.colour);
        expect(
          _near(_modal(panel), given),
          isTrue,
          reason: _modal(panel).toRadixString(16),
        );
        expect(panel[_modal(panel)]! / 289, greaterThan(0.9));
        final edge = _panelOf(door);
        final line = _viewOf(door).toScreen(
          Vec2(edge.left, edge.top + edge.height * 0.8),
        );
        expect(
          [
            for (var x = 1; x <= 5; x++)
              _argb(rgba, line.dx.round() + x, line.dy.round()),
          ].any(
            (c) =>
                Color(c).computeLuminance() <
                given.computeLuminance() * 0.93,
          ),
          isTrue,
          reason: 'the shadow along the edge',
        );

        // And the three are not one another.
        expect(_modal(frame), isNot(_modal(glass)));
        expect(_modal(frame), isNot(_modal(panel)));
        expect(_modal(glass), isNot(_modal(panel)));
      });
    }

    test('a mullion is a member like the frame, in its own colour, not an '
        'infill', () async {
      final rgba = await _paint(door);
      final at = _where(door);
      expect(
        _near(
          _argb(rgba, at.bar.dx.round(), at.bar.dy.round()),
          Color(
            door.dividers.firstWhere((b) => b.parentId == null).finish.colour,
          ),
        ),
        isTrue,
      );
    });
  });

  group('quiet, and nothing chosen to be bright', () {
    test(
      'glass is never a heavy fill, and tinted only as much as it is',
      () async {
        for (final look in GlassLook.values) {
          final d = Infill.fill(door, {
            door.topLevelSections
                    .firstWhere((s) => door.openingOf(s.id) == null)
                    .id:
                look.finish,
          });
          final rgba = await _paint(d);
          final c = _modal(_patch(rgba, _where(d).glass));
          final luminance = Color(c).computeLuminance();
          expect(luminance, greaterThan(0.45), reason: look.label);
          if (look == GlassLook.clear) {
            expect(luminance, greaterThan(0.8));
          }
        }
      },
    );

    test('every fill is quiet: no part is a saturated colour', () {
      for (final ink in [Cad.paper, Cad.night]) {
        expect(_chroma(ink.structure), lessThanOrEqualTo(24));
        expect(_chroma(ink.sheet), lessThanOrEqualTo(12));
        expect(_chroma(ink.panel), lessThanOrEqualTo(16));
        expect(_chroma(ink.hatch), lessThanOrEqualTo(34));
        // The glass tint is a pale cool wash, not a colour.
        expect(_chroma(ink.glass), lessThanOrEqualTo(42));
      }
      expect(Cad.paper.structure.computeLuminance(), greaterThan(0.7));
      expect(Cad.paper.glass.computeLuminance(), greaterThan(0.8));
    });
  });

  test('a panel is in the colour the user gave it, on either sheet, and '
      'nothing outside it changes with it', () async {
    final panel = _panelSection(door);
    Design inColour(Finish finish) => Infill.fill(door, {panel.id: finish});
    const olive = Finish(colour: 0xFF6B7A3A, material: MaterialKind.panel);
    for (final ink in [Cad.paper, Cad.night]) {
      final white = await _paint(inColour(PanelColour.white.finish), ink: ink);
      final fill = _viewOf(door).pathOf(_panelOf(door)).getBounds().inflate(2);
      for (final finish in [
        for (final c in PanelColour.values) c.finish,
        olive,
      ]) {
        final d = inColour(finish);
        final rgba = await _paint(d, ink: ink);
        expect(
          _near(_modal(_patch(rgba, _where(d).panel)), Color(finish.colour)),
          isTrue,
          reason: finish.colour.toRadixString(16),
        );
        for (var y = 0; y < _size.height; y += 3) {
          for (var x = 0; x < _size.width; x += 3) {
            if (fill.contains(Offset(x.toDouble(), y.toDouble()))) continue;
            expect(_argb(rgba, x, y), _argb(white, x, y));
          }
        }
      }
    }
  });

  test('what is written and marked on a panel reads on any colour of it', () {
    for (final ink in [Cad.paper, Cad.night]) {
      for (final ground in [
        for (final c in PanelColour.values) Color(c.colour),
        const Color(0xFF166534),
        const Color(0xFF8C9094),
      ]) {
        for (final line in [ink.heavy, ink.medium, ink.opening]) {
          final shown = readableOn(ground, line);
          final a = shown.computeLuminance(), b = ground.computeLuminance();
          final contrast = a > b ? (a + .05) / (b + .05) : (b + .05) / (a + .05);
          expect(contrast, greaterThanOrEqualTo(3), reason: '$line on $ground');
        }
      }
    }
  });

  test('its colour is named on it as well', () async {
    const lettered = CadLayers(grid: false, dimensions: false);
    final d = Infill.fill(door, {
      _panelSection(door).id: PanelColour.brown.finish,
    });
    expect(await _paint(d, layers: lettered), isNot(await _paint(d)));
  });

  test('no purple on the sheet: what opens is green', () {
    for (final ink in [Cad.paper, Cad.night]) {
      final hue = HSLColor.fromColor(ink.opening).hue;
      expect(hue, inInclusiveRange(90, 180));
    }
  });

  test('drawing the materials moves nothing', () async {
    final before = door.toJson().toString();
    await _paint(door);
    await _paint(door, ink: Cad.night);
    expect(door.toJson().toString(), before);
  });
}
