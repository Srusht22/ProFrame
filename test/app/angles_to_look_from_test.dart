import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proframe/app/screens/customer_screen.dart';
import 'package:proframe/app/state/tools.dart';
import 'package:proframe/app/state/workspace.dart';
import 'package:proframe/app/viewer/angles_button.dart';
import 'package:proframe/app/viewer/model_painter.dart';
import 'package:proframe/app/viewer/view_mode.dart';
import 'package:proframe/app/viewer/view_sheet.dart';
import 'package:proframe/domain/solid/camera.dart';
import 'package:proframe/domain/solid/mesh_builder.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/rendering_geometry_baseline_test.dart' as base;
import '../final_cad_and_3d_quality_test.dart' as qa;
import 'a_customer_s_page_test.dart' as page;
import 'a_design_in_every_view_test.dart' as every;
import 'customers_screen_test.dart' as customers;
import 'the_designs_screen_test.dart' as screen;

// The places the model is looked at from are one tap away and named: the
// corners, the front, the back, above, isometric and close up to the handle.
// None of them is anything but a way of looking.

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('each looks from its own place, isometric without perspective, and '
      'the way back out of it with', () {
    final d = qa.qaDesign();
    final mesh = MeshBuilder.build(d);
    Camera framed(Camera c) => c.framing(mesh, width: 800, height: 600);
    final seen = <(double, double)>{};
    for (final a in Angle.of(d)) {
      final at = a.cameraFor(d, mesh, Camera.presentation, framed);
      expect(a.isAt(at), isTrue, reason: '$a');
      expect(
        at.projection,
        a == Angle.isometric ? Projection.parallel : Projection.perspective,
      );
      seen.add((at.yawDegrees, at.pitchDegrees));
    }
    expect(seen, hasLength(Angle.values.length));

    final iso = Angle.isometric.cameraFor(d, mesh, Camera.presentation, framed);
    expect(
      Angle.corner.cameraFor(d, mesh, iso, framed).projection,
      Projection.perspective,
    );
    // Somebody inspecting it orthographically stays so.
    final flat = Camera.presentation.copyWith(projection: Projection.parallel);
    expect(
      Angle.front.cameraFor(d, mesh, flat, framed).projection,
      Projection.parallel,
    );
  });

  test('the handle is brought to the middle of the view, and close', () {
    final d = qa.qaDesign();
    final mesh = MeshBuilder.build(d);
    Camera framed(Camera c) => c.framing(mesh, width: 800, height: 600);
    final whole = framed(Angle.handle.from);
    final close = Angle.handle.cameraFor(d, mesh, whole, framed);
    expect(close.zoom, greaterThan(whole.zoom * 2));
    final id = d.hardware.firstWhere((h) => h.kind.isHandle).id;
    final faces = [
      for (final f in close.project(mesh))
        if (f.source.elementId == id) f,
    ];
    final painter = ModelPainter(
      faces: faces,
      size: const Size(800, 600),
      viewSpan: Camera.viewSpan(mesh),
      mode: ViewMode.realistic,
    );
    final scale = 1 / painter.millimetresPerPixel;
    for (final f in faces) {
      for (final c in f.corners) {
        expect(c.x * scale, inInclusiveRange(-400.0, 400.0));
        expect(c.y * scale, inInclusiveRange(-300.0, 300.0));
      }
    }
  });

  test('a design with no handle is offered no close up of one', () {
    final bare = qa.qaDesign().copyWith(openings: const [], hardware: const []);
    expect(Angle.of(bare), isNot(contains(Angle.handle)));
    expect(Angle.of(base.door()), contains(Angle.handle));
  });

  for (final (name, size) in [
    ('a laptop', every.laptop),
    ('a phone', const Size(390, 844)),
    ('a small phone', const Size(360, 640)),
  ]) {
    testWidgets('on $name: one tap looks from there, and changes nothing', (
      tester,
    ) async {
      await every.keepAdam();
      final c = await screen.openTheApp(tester, size: size);
      await customers.toCustomers(tester);
      await page.openCustomer(tester, 'Adam');
      final open = find
          .byKey(CustomerDesignCard.openKey('basement-door'))
          .hitTestable();
      await tester.scrollUntilVisible(
        open,
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(open);
      await tester.pumpAndSettle();
      await every.showView(tester, WorkspaceView.model);
      final before = c.read(workspaceProvider);
      // Painted far to near, so in another order from another place; the
      // faces themselves are the same ones.
      Set<Object> faces() => {
        for (final f in every.painterOf<ModelPainter>(tester).faces) f.source,
      };
      final solid = faces();

      final phone = size != every.laptop;
      if (!phone) {
        final controls = tester.getRect(
          find.byKey(const ValueKey('view-zoom-in')),
        );
        expect(
          tester.getRect(find.byType(AnglesButton)).right,
          lessThanOrEqualTo(controls.left),
        );
      }
      for (final a in Angle.of(before.design)) {
        // On a phone they are behind **View**, off the model.
        final list = find.byKey(
          phone ? ViewSheet.buttonKey : AnglesButton.buttonKey,
        );
        if (list.evaluate().isNotEmpty) {
          await tester.tap(list);
          await tester.pumpAndSettle();
        }
        await tester.ensureVisible(find.byKey(Angle.keyOf(a)).last);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(Angle.keyOf(a)).last);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final now = c.read(workspaceProvider);
        expect(a.isAt(now.camera), isTrue, reason: '$a');
        expect(identical(now.design, before.design), isTrue);
        expect(identical(now.work, before.work), isTrue);
        expect(faces(), solid);
      }
      expect(c.read(workspaceProvider.notifier).canUndo, isFalse);
    });
  }
}
