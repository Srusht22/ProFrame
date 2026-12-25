import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proframe/app/canvas/cad_view.dart';
import 'package:proframe/app/l10n/l10n.dart';
import 'package:proframe/app/screens/customer_screen.dart';
import 'package:proframe/app/screens/launch_screen.dart';
import 'package:proframe/app/sheet/sheet_painter.dart';
import 'package:proframe/app/sheet/sheet_screen.dart';
import 'package:proframe/app/state/language.dart';
import 'package:proframe/app/state/tools.dart';
import 'package:proframe/app/state/workspace.dart';
import 'package:proframe/domain/geometry/polygon.dart';
import 'package:proframe/domain/geometry/vec2.dart';
import 'package:proframe/domain/model/design.dart';
import 'package:proframe/domain/model/design_geometry.dart';
import 'package:proframe/domain/model/surface.dart';
import 'package:proframe/domain/solid/mesh.dart';
import 'package:proframe/domain/solid/mesh_builder.dart';
import 'package:proframe/domain/solid/section_cut.dart';
import 'package:proframe/domain/text/words.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/rendering_geometry_baseline_test.dart' as base;
import '../final_cad_and_3d_quality_test.dart' as qa;
import 'a_customer_s_page_test.dart' as page;
import 'a_design_in_every_view_test.dart' as every;
import 'customers_screen_test.dart' as customers;
import 'the_designs_screen_test.dart' as screen;

// The drawing sheet: the technical drawing on a sheet of paper with a cut
// from above beneath it, a cut from the side beside it, all at one scale,
// and the box that says whose it is. Everything on it is the design's: the
// cuts are the solid's own faces met by a plane.

const _lettering = SheetLettering(
  elevation: 'Front view',
  plan: 'Cut from above',
  side: 'Cut from the side',
  seenFrom: 'seen from outside',
  scale: 'Scale',
  notToScale: 'Not to scale yet',
  facts: [(label: 'Customer', value: 'Adam')],
  maker: [],
);

SheetPainter _sheetOf(Design d) => SheetPainter(
  design: d,
  mesh: MeshBuilder.build(d),
  words: const EnglishWords(),
  lettering: _lettering,
);

double _reach(List<CutPiece> pieces, double Function(Vec2) of, bool most) => [
  for (final p in pieces)
    for (final c in p.outline) of(c),
].reduce((a, b) => (a > b) == most ? a : b);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final designs = {
    'the screen of doors and windows': qa.qaDesign(),
    'a door': base.door(),
    'a window': base.window(),
    'a sliding pair': base.sliding(),
  };

  group('a cut is the solid, cut', () {
    for (final MapEntry(key: name, value: d) in designs.entries) {
      test('$name: level, it is the frame across and the depth back, and '
          'every bar it goes through is where the drawing has it', () {
        final mesh = MeshBuilder.build(d);
        final box = d.frame!.outline;
        final y = _sheetOf(d).cutLevel;
        final cut = SectionCut.level(mesh, y);

        expect(cut, isNotEmpty);
        expect(_reach(cut, (p) => p.y, true), closeTo(0, 0.5));
        expect(_reach(cut, (p) => p.y, false), closeTo(-d.depthMm, 0.5));
        expect(
          _reach(cut, (p) => p.x, false),
          greaterThanOrEqualTo(box.left - 0.5),
        );
        expect(
          _reach(cut, (p) => p.x, true),
          lessThanOrEqualTo(box.right + 0.5),
        );

        final ids = {for (final e in d.allElements) e.id};
        final geometry = DesignGeometry.of(d);
        for (final piece in cut) {
          expect(piece.role, isNot(FacetRole.hardware));
          expect(ids, contains(piece.elementId));
          expect(piece.outline.length, greaterThanOrEqualTo(3));
        }
        for (final bar in d.dividers) {
          final body = geometry.barBody(bar);
          final mine = [
            for (final p in cut)
              if (p.elementId == bar.id) p,
          ];
          if (body.isEmpty || mine.isEmpty) continue;
          expect(
            _reach(mine, (p) => p.x, false),
            greaterThanOrEqualTo(body.left - 0.5),
          );
          expect(
            _reach(mine, (p) => p.x, true),
            lessThanOrEqualTo(body.right + 0.5),
          );
        }
      });

      test('$name: upright, it is the frame down and the depth back', () {
        final box = d.frame!.outline;
        final x = _sheetOf(d).cutUpright;
        final cut = SectionCut.upright(MeshBuilder.build(d), x);
        expect(cut, isNotEmpty);
        expect(_reach(cut, (p) => p.x, true), closeTo(0, 0.5));
        expect(_reach(cut, (p) => p.x, false), closeTo(-d.depthMm, 0.5));
        expect(
          _reach(cut, (p) => p.y, false),
          greaterThanOrEqualTo(box.top - 0.5),
        );
        expect(_reach(cut, (p) => p.y, true), closeTo(box.bottom, 0.5));
      });
    }

    test('through glass it is two sheets, and through a panel one body in '
        "the panel's own colour", () {
      final d = qa.qaDesign();
      final mesh = MeshBuilder.build(d);
      final panel = d.sections.firstWhere(
        (s) =>
            s.finish.material.surface.cad.inGlassTint == false &&
            d.sections.every((o) => d.sectionHolding(o.parentId) != s.id),
      );
      final at = panel.outline.centroid.y;
      final cut = SectionCut.level(mesh, at);
      final body = cut.where((p) => p.elementId == panel.id).toList();
      expect(body, hasLength(1));
      expect(body.single.colour, panel.finish.colour);

      final light = d.topLevelSections.first;
      final sheets = cut.where(
        (p) => p.elementId == light.id && p.surface.kind == MaterialClass.glass,
      );
      expect(
        Polygon(sheets.first.outline).height,
        lessThan(d.depthMm / 4),
        reason: 'a sheet of glass, not a block as deep as the frame',
      );
      expect({
        for (final s in sheets) (Polygon(s.outline).centroid.y * 2).round(),
      }, hasLength(2));
    });
  });

  test('the sheet fits its paper at a scale a drawing is made at, and '
      'painting it changes nothing', () async {
    for (final MapEntry(key: name, value: d) in designs.entries) {
      final before = jsonEncode(d.toJson());
      final sheet = _sheetOf(d);
      expect(SheetPainter.scales, contains(sheet.scale), reason: name);
      final box = d.frame!.outline;
      expect(
        box.width / sheet.scale * SheetPainter.dot,
        lessThan(SheetPainter.paper.width * 0.8),
        reason: name,
      );
      final recorder = ui.PictureRecorder();
      sheet.paint(Canvas(recorder), const Size(840, 594));
      final image = await recorder.endRecording().toImage(840, 594);
      final data = await image.toByteData();
      final px = data!.buffer.asUint8List();
      // Outside the border the paper is bare: nothing runs off the sheet.
      for (var x = 0; x < 840; x++) {
        for (final y in [4, 589]) {
          expect(px[(y * 840 + x) * 4], greaterThan(245), reason: name);
        }
      }
      expect(jsonEncode(d.toJson()), before, reason: name);
    }
  });

  group('in the app', () {
    for (final (name, size, language) in [
      ('a laptop', every.laptop, AppLanguage.english),
      ('a phone', const Size(390, 844), AppLanguage.english),
      ('a phone in Kurdish', const Size(390, 844), AppLanguage.centralKurdish),
    ]) {
      testWidgets('on $name: opened from the technical drawing, it says '
          'whose the design is, and nothing kept changes', (tester) async {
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
        await every.showView(tester, WorkspaceView.plan);
        await c.read(languageProvider.notifier).choose(language);
        await tester.pumpAndSettle();
        final kept = await every.everythingKept(tester);
        final design = c.read(workspaceProvider).design;

        await tester.tap(find.byKey(CadView.sheetKey));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final paper = find.byKey(SheetScreen.paperKey);
        expect(paper, findsOneWidget);
        final painter =
            tester.widget<CustomPaint>(paper).painter! as SheetPainter;
        expect(identical(painter.design, design), isTrue);
        final facts = painter.lettering.facts.map((f) => f.value);
        expect(facts, contains('Adam'));
        expect(facts, contains('Basement Door'));
        expect(painter.lettering.maker.map((m) => m.$1).join(' '), brandName);
        final l = tester.element(paper).l10n;
        expect(painter.lettering.elevation, l.shElevation);
        // There is nothing to hand a picture to here, so nothing offers to.
        expect(find.byKey(SheetScreen.saveKey), findsNothing);

        // Closer, and back to the whole of it.
        final whole = tester.getRect(paper);
        await tester.tap(find.byKey(const ValueKey('view-zoom-in')).last);
        await tester.pumpAndSettle();
        expect(tester.getRect(paper).width, greaterThan(whole.width * 1.3));
        await tester.tap(find.byKey(const ValueKey('view-fit')).last);
        await tester.pumpAndSettle();
        expect(tester.getRect(paper), whole);

        expect(identical(c.read(workspaceProvider).design, design), isTrue);
        final after = await every.everythingKept(tester);
        expect(after, kept);
      });
    }
  });
}
