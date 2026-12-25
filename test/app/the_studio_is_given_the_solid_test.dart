import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proframe/app/viewer/model_painter.dart';
import 'package:proframe/app/viewer/studio/studio_mesh.dart';
import 'package:proframe/app/viewer/studio/studio_stage.dart';
import 'package:proframe/app/viewer/studio/studio_view.dart';
import 'package:proframe/app/viewer/view_mode.dart';
import 'package:proframe/domain/solid/camera.dart';
import 'package:proframe/domain/solid/mesh.dart';
import 'package:proframe/domain/solid/mesh_builder.dart';

import '../final_cad_and_3d_quality_test.dart' as qa;

// The 3D view is drawn by the device's graphics chip where it has one. What
// the chip is handed is the solid the design is built as — the same facets
// the painter paints, corner for corner — so the picture is better and the
// design is the same one.

typedef _P = (int, int, int);

_P _at(Vec3 p) =>
    ((p.x * 100).round(), (p.y * 100).round(), (p.z * 100).round());

void main() {
  final mesh = MeshBuilder.build(qa.qaDesign());
  final given = StudioMesh.of(mesh);
  final v = given.vertices;
  final count = v.length ~/ StudioMesh.stride;
  Vec3 place(int i) => Vec3(
    v[i * StudioMesh.stride],
    -v[i * StudioMesh.stride + 1],
    v[i * StudioMesh.stride + 2],
  );
  double areaOf(List<int> tris) {
    var a = 0.0;
    for (var i = 0; i < tris.length; i += 3) {
      final p = place(tris[i]);
      a += (place(tris[i + 1]) - p).cross(place(tris[i + 2]) - p).length / 2;
    }
    return a;
  }

  double areaOfFacet(Facet f) {
    var n = Vec3.zero;
    for (var i = 1; i + 1 < f.corners.length; i++) {
      n =
          n +
          (f.corners[i] - f.corners[0]).cross(f.corners[i + 1] - f.corners[0]);
    }
    return n.length / 2;
  }

  test('every corner of the solid is a corner of what the chip draws, and '
      'nothing flat has a corner the solid does not', () {
    final had = {for (var i = 0; i < count; i++) _at(place(i))};
    final flat = <_P>{}, all = <_P>{};
    for (final f in mesh.facets) {
      for (final c in f.corners) {
        all.add(_at(c));
        if (f.normals.isEmpty) flat.add(_at(c));
      }
    }
    // To the hundredth of a millimetre, give or take the rounding of a
    // figure half way between two.
    bool near(Set<_P> set, _P p) {
      for (var x = -1; x <= 1; x++) {
        for (var y = -1; y <= 1; y++) {
          for (var z = -1; z <= 1; z++) {
            if (set.contains((p.$1 + x, p.$2 + y, p.$3 + z))) return true;
          }
        }
      }
      return false;
    }

    expect(all.where((p) => !near(had, p)), isEmpty);
    // What is not at a corner of the solid is between the corners of
    // something turned, and within the box the solid fills.
    final l = mesh.least, g = mesh.greatest;
    for (var i = 0; i < count; i++) {
      final p = place(i);
      expect(p.x, inInclusiveRange(l.x - 0.5, g.x + 0.5));
      expect(p.y, inInclusiveRange(l.y - 0.5, g.y + 0.5));
      expect(p.z, inInclusiveRange(l.z - 0.5, g.z + 0.5));
    }
    expect(flat, isNotEmpty);
  });

  test('the triangles cover every face, once', () {
    var solid = 0.0, glass = 0.0, round = 0.0;
    for (final f in mesh.facets) {
      final a = areaOfFacet(f);
      if (f.surface.isTransparent && !f.isSide) {
        glass += a;
      } else {
        solid += a;
        if (f.normals.isNotEmpty) round += a;
      }
    }
    expect(areaOf(given.glass), closeTo(glass, glass * 1e-4));
    // A turned part is drawn curved, so it is a hair larger than its flats.
    expect(areaOf(given.solid), greaterThan(solid - solid * 1e-4));
    expect(areaOf(given.solid), lessThan(solid + round * 0.25));
  });

  test('a face that is not convex is cut only inside itself', () {
    // An L: two of its six corners make a line outside it.
    const l = [
      Vec3(0, 0, 0),
      Vec3(100, 0, 0),
      Vec3(100, 20, 0),
      Vec3(20, 20, 0),
      Vec3(20, 100, 0),
      Vec3(0, 100, 0),
    ];
    for (final shape in [l, l.reversed.toList()]) {
      final t = StudioMesh.trianglesOf(shape, const Vec3(0, 0, 1));
      var a = 0.0;
      for (var i = 0; i < t.length; i += 3) {
        a +=
            (shape[t[i + 1]] - shape[t[i]])
                .cross(shape[t[i + 2]] - shape[t[i]])
                .length /
            2;
      }
      expect(a, closeTo(100 * 20 + 20 * 80, 1e-6));
    }
  });

  test('every colour the chip is given is the colour the part was given', () {
    final wanted = {
      for (final f in mesh.facets)
        for (final c in [f.colour, ?f.surface.edge.sideTint]) c & 0xFFFFFF,
    };
    int byte(double x) => (x * 255).round();
    for (var i = 0; i < count; i++) {
      final o = i * StudioMesh.stride + 6;
      expect(
        wanted,
        contains(byte(v[o]) << 16 | byte(v[o + 1]) << 8 | byte(v[o + 2])),
      );
    }
  });

  test('two shots are one only when everything in the picture is', () {
    StudioShot shot({
      double yaw = 10,
      int width = 400,
      bool night = false,
      double lines = 0,
    }) => StudioShot(
      eye: const Camera(yawDegrees: 10, pitchDegrees: 5).eyeSpaceFor(mesh),
      yawDegrees: yaw,
      pitchDegrees: 5,
      pixelsPerMm: 0.2,
      width: width,
      height: 300,
      night: night,
      lines: lines,
    );
    expect(shot().sameAs(shot()), isTrue);
    expect(shot().sameAs(null), isFalse);
    expect(shot().sameAs(shot(yaw: 11)), isFalse);
    expect(shot().sameAs(shot(width: 401)), isFalse);
    expect(shot().sameAs(shot(night: true)), isFalse);
    expect(shot().sameAs(shot(lines: 1)), isFalse);
  });

  test('a line drawing stays a drawing: the chip draws the shaded ways of '
      'looking and no other', () {
    expect(
      [
        for (final m in ViewMode.values)
          if (StudioView.draws(m)) m,
      ],
      unorderedEquals([ViewMode.shaded, ViewMode.material, ViewMode.realistic]),
    );
  });

  test('a browser that only pretends to have a chip is not asked, and a '
      'device too slow for it is painted for', () {
    expect(
      File('web/studio/studio.js').readAsStringSync(),
      contains('failIfMajorPerformanceCaveat: true'),
    );
    expect(
      File('lib/app/viewer/studio/studio_view.dart').readAsStringSync(),
      contains('if (_late >= _lateRuns) _tooSlow = true;'),
    );
  });

  testWidgets('where a device has no chip to draw with, the model is '
      'painted', (tester) async {
    expect(await StudioStage.open(), isNull);
    var painted = 0;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: StudioView(
          mesh: mesh,
          camera: Camera.presentation,
          mode: ViewMode.realistic,
          size: const Size(400, 300),
          night: false,
          floor: true,
          moving: false,
          painted: () {
            painted++;
            return ModelPainter(
              faces: Camera.presentation.project(mesh),
              size: const Size(400, 300),
              viewSpan: Camera.viewSpan(mesh),
              mode: ViewMode.realistic,
            );
          },
          over: (_, _) => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    // And kept to its own view, however close it is looked at.
    expect(
      find.descendant(
        of: find.byType(StudioView),
        matching: find.byType(ClipRect),
      ),
      findsOneWidget,
    );
    expect(painted, greaterThan(0));
    expect(find.byType(CustomPaint), findsWidgets);
  });
}
