import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proframe/app/inspector/measure_form.dart';
import 'package:proframe/app/site/site_dialogs.dart';
import 'package:proframe/app/site/site_part_sheet.dart';
import 'package:proframe/app/site/site_photo_screen.dart';
import 'package:proframe/app/state/language.dart';
import 'package:proframe/app/state/workspace.dart';
import 'package:proframe/domain/geometry/vec2.dart';
import 'package:proframe/domain/model/design.dart';
import 'package:proframe/domain/model/elements.dart';
import 'package:proframe/domain/model/infill.dart';
import 'package:proframe/domain/model/materials.dart';
import 'package:proframe/domain/site/site_photo.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'a_photo_of_the_place_on_screen_test.dart';

// Since 1.8.0: on the photograph the user says which part opens and what is
// in it — lines, glass or panel, the handle — with a finger.

Future<void> press(WidgetTester tester, Key key) async {
  await tester.ensureVisible(find.byKey(key));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(key));
  await tester.pumpAndSettle();
}

Future<void> tapOn(WidgetTester tester, Vec2 at) async {
  await tester.tapAt(on(tester, at));
  await tester.pumpAndSettle();
}

SitePhoto photo(WidgetTester tester) => marks(tester).layout.photo;
Design plan(WidgetTester tester) => photo(tester).place!.plan!;

/// A hole marked on the wall, with its sizes.
Future<ProviderContainer> marked(
  WidgetTester tester, {
  DesignKind kind = DesignKind.window,
  Size size = const Size(440, 900),
  AppLanguage? language,
}) async {
  final c = await toPhoto(tester, kind: kind, size: size);
  if (language != null) {
    await c.read(languageProvider.notifier).choose(language);
    await tester.pumpAndSettle();
  }
  await tester.tap(find.byKey(SitePhotoScreen.takeKey));
  await settle(tester);
  await drag(tester, const Vec2(80, 40), const Vec2(320, 280));
  await typeSizes(tester, ['200', '200']);
  return c;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a line, the part that opens, a line inside it, a panel and a '
      'handle, all on the photograph, then on the sheet', (tester) async {
    final c = await marked(tester);

    // A post, down the middle.
    await press(tester, SitePhotoScreen.toolKey(SiteTool.line));
    // Seen close enough to draw in with a finger, and whole again.
    final near = marks(tester).layout.view.scale;
    await press(tester, SitePhotoScreen.wholeKey);
    expect(marks(tester).layout.view.scale, lessThan(near));
    expect(find.byKey(SitePhotoScreen.wholeKey), findsNothing);
    await press(tester, SitePhotoScreen.toolKey(SiteTool.line));
    expect(marks(tester).layout.view.scale, near);
    await drag(tester, const Vec2(200, 45), const Vec2(202, 275));
    expect(
      marks(tester).layout.view.scale,
      near,
      reason: 'still as close, though the room changed under it',
    );
    expect(plan(tester).topLevelSections, hasLength(2));
    expect(plan(tester).openings, isEmpty);

    // The right part opens, and only it.
    await press(tester, SitePhotoScreen.toolKey(SiteTool.opening));
    await tapOn(tester, const Vec2(260, 120));
    await press(tester, SiteWayDialog.wayKey(SiteOpening.left));
    final opening = plan(tester).openings.single;
    expect(opening.mechanism, OpeningMechanism.hingedRight);
    expect(
      plan(tester).sectionById(opening.sectionId)!.outline.centroid.x,
      greaterThan(1000),
    );

    // A line begun inside it is its own.
    await press(tester, SitePhotoScreen.toolKey(SiteTool.line));
    await drag(tester, const Vec2(215, 200), const Vec2(305, 200));
    expect(plan(tester).dividers.map((d) => d.parentId), [null, opening.id]);
    expect(plan(tester).topLevelSections, hasLength(2));

    // The part below it is a panel, and the handle a knob.
    await press(tester, SitePhotoScreen.toolKey(SiteTool.move));
    await tapOn(tester, const Vec2(260, 250));
    expect(find.byType(SitePartSheet), findsOneWidget);
    await tester.ensureVisible(find.text('Panel').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Panel').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Brown'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Brown'));
    await tester.pumpAndSettle();
    final knob = find.descendant(
      of: find.byKey(SitePartSheet.handleKey),
      matching: find.text('Knob'),
    );
    await tester.ensureVisible(knob);
    await tester.pumpAndSettle();
    await tester.tap(knob);
    await tester.pumpAndSettle();
    await press(tester, SitePartSheet.doneKey);
    expect([
      for (final p in Infill.partsOf(plan(tester))) PanelColour.of(p.finish),
    ], unorderedEquals([null, null, PanelColour.brown]));
    expect(
      plan(tester).hardware.where((h) => h.kind == HardwareKind.knob),
      hasLength(1),
    );

    // Not in the design until it is asked to be; seen standing there first.
    expect(c.read(workspaceProvider).design.frame, isNull);
    await press(tester, SitePhotoScreen.seeKey);
    expect(identical(pictured(tester).design!.design, plan(tester)), isTrue);
    await press(tester, SitePhotoScreen.seeKey);
    final asMarked = plan(tester);
    await press(tester, SitePhotoScreen.useKey);
    await press(tester, SiteUseDialog.goKey);
    expect(find.byType(SitePhotoScreen), findsNothing);
    final design = c.read(workspaceProvider).design;
    expect(design.openings.single.id, opening.id);
    if (find.byType(MeasureForm).evaluate().isNotEmpty) {
      Navigator.of(tester.element(find.byType(MeasureForm))).pop();
      await tester.pumpAndSettle();
    }
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    // From now on the design is what stands in the photograph, until
    // something else is marked on it.
    await tester.tap(find.byKey(SitePhotoScreen.buttonKey));
    await settle(tester);
    await press(tester, SitePhotoScreen.seeKey);
    expect(
      identical(
        pictured(tester).design!.design,
        c.read(workspaceProvider).design,
      ),
      isTrue,
    );
    await press(tester, SitePhotoScreen.toolKey(SiteTool.line));
    await drag(tester, const Vec2(85, 100), const Vec2(195, 100));
    await press(tester, SitePhotoScreen.seeKey);
    expect(identical(pictured(tester).design!.design, plan(tester)), isTrue);
    expect(design.openings.single.handleKind, HardwareKind.knob);
    expect(design.dividers.map((d) => d.parentId), [null, opening.id]);
    expect(design.widthMm, closeTo(2000, 1e-6));
    expect(Infill.partsOf(design), hasLength(Infill.partsOf(asMarked).length));
  });

  testWidgets('a line is moved with a finger, taken away, and each is one '
      'step back', (tester) async {
    await marked(tester);
    await press(tester, SitePhotoScreen.toolKey(SiteTool.line));
    await drag(tester, const Vec2(200, 45), const Vec2(200, 275));
    await press(tester, SitePhotoScreen.toolKey(SiteTool.move));
    double x() => plan(tester).dividers.single.segment.midpoint.x;
    expect(x(), closeTo(1000, 15));
    await drag(tester, const Vec2(200, 200), const Vec2(140, 200));
    expect(x(), closeTo(500, 40));
    // Never off the place: it stops before a part is squeezed out.
    await drag(tester, const Vec2(140, 200), const Vec2(20, 200));
    expect(Infill.partsOf(plan(tester)), hasLength(2));
    await tester.tap(find.byKey(SitePhotoScreen.undoKey));
    await tester.pumpAndSettle();
    expect(x(), closeTo(500, 40));

    await tapOn(tester, const Vec2(140, 120));
    expect(find.byType(SitePartSheet), findsNothing);
    await tester.tap(find.byKey(SitePhotoScreen.removeKey));
    await tester.pumpAndSettle();
    expect(plan(tester).dividers, isEmpty);
    await tester.tap(find.byKey(SitePhotoScreen.undoKey));
    await tester.pumpAndSettle();
    expect(plan(tester).dividers, hasLength(1));
  });

  testWidgets('a finger over two parts opens them as one, and what cannot be '
      'one is said', (tester) async {
    await marked(tester);
    await press(tester, SitePhotoScreen.toolKey(SiteTool.line));
    await drag(tester, const Vec2(85, 160), const Vec2(315, 160));
    await drag(tester, const Vec2(200, 170), const Vec2(200, 275));
    expect(plan(tester).topLevelSections, hasLength(3));
    await press(tester, SitePhotoScreen.toolKey(SiteTool.opening));
    await drag(tester, const Vec2(120, 60), const Vec2(140, 240));
    await press(tester, SiteWayDialog.wayKey(SiteOpening.right));
    expect(plan(tester).openings, isEmpty);
    expect(find.textContaining('not one opening'), findsOneWidget);
    await drag(tester, const Vec2(120, 220), const Vec2(280, 220));
    await press(tester, SiteWayDialog.wayKey(SiteOpening.right));
    expect(plan(tester).openings, hasLength(1));
    expect(plan(tester).topLevelSections, hasLength(2));
    expect(
      plan(tester).dividers.where((d) => d.parentId != null),
      hasLength(1),
    );
    // Said not to open after all, by its own sheet.
    await tapOn(tester, const Vec2(120, 250));
    await press(tester, SitePartSheet.wayKey(null));
    expect(plan(tester).openings, isEmpty);
  });

  testWidgets('a line wants a place first, and a drawing on the sheet is only '
      'drawn over when the user says so', (tester) async {
    final c = await toPhoto(tester);
    await tester.tap(find.byKey(SitePhotoScreen.takeKey));
    await settle(tester);
    await press(tester, SitePhotoScreen.toolKey(SiteTool.line));
    expect(find.textContaining('Mark the place first'), findsOneWidget);
    await drag(tester, const Vec2(80, 40), const Vec2(320, 280));
    await typeSizes(tester, ['200', '200']);
    c
        .read(workspaceProvider.notifier)
        .usePlace(photo(tester).place, widthMm: 900, heightMm: 900);
    await tester.pumpAndSettle();
    if (find.byType(MeasureForm).evaluate().isNotEmpty) {
      Navigator.of(tester.element(find.byType(MeasureForm))).pop();
      await tester.pumpAndSettle();
    }
    final before = c.read(workspaceProvider).design;
    await press(tester, SitePhotoScreen.toolKey(SiteTool.line));
    await drag(tester, const Vec2(200, 45), const Vec2(200, 275));

    await press(tester, SitePhotoScreen.useKey);
    FilledButton go() =>
        tester.widget(find.byKey(SiteUseDialog.goKey)) as FilledButton;
    expect(go().onPressed, isNull, reason: 'neither is chosen for the user');
    await press(tester, SiteUseDialog.redrawKey);
    await press(tester, SiteUseDialog.goKey);
    expect(c.read(workspaceProvider).design.dividers, hasLength(1));
    c.read(workspaceProvider.notifier).undo();
    expect(identical(c.read(workspaceProvider).design, before), isTrue);
  });

  for (final kind in [DesignKind.both, DesignKind.sliding]) {
    testWidgets('a part of a ${kind.name} design says what it is', (
      tester,
    ) async {
      await marked(tester, kind: kind);
      await tapOn(tester, const Vec2(200, 160));
      expect(find.byKey(SitePartSheet.handleKey), findsNothing);
      expect(
        find.byKey(SitePartSheet.wayKey(SiteOpening.up)),
        kind == DesignKind.sliding ? findsNothing : findsOneWidget,
      );
      await press(tester, SitePartSheet.wayKey(SiteOpening.right));
      expect(plan(tester).openings, hasLength(1));
      if (kind == DesignKind.both) {
        // Which handle waits on whether it is a door or a window.
        expect(find.byKey(SitePartSheet.handleKey), findsNothing);
        final door = find.descendant(
          of: find.byKey(SitePartSheet.leafKey),
          matching: find.text('Door'),
        );
        await tester.ensureVisible(door);
        await tester.pumpAndSettle();
        await tester.tap(door);
        await tester.pumpAndSettle();
        expect(plan(tester).openings.single.kind, DesignKind.door);
      }
      expect(find.byKey(SitePartSheet.handleKey), findsOneWidget);
    });
  }

  for (final size in const [Size(360, 740), Size(820, 1180), Size(1440, 900)]) {
    testWidgets('nothing overflows at ${size.width.round()} in Kurdish', (
      tester,
    ) async {
      await marked(tester, size: size, language: AppLanguage.centralKurdish);
      void whole() {
        for (final flex
            in find.byWidgetPredicate((w) => w is Flex).evaluate()) {
          expect(
            flex.renderObject!.toStringShort(),
            isNot(contains('OVERFLOWING')),
          );
        }
      }

      await press(tester, SitePhotoScreen.toolKey(SiteTool.line));
      await drag(tester, const Vec2(200, 45), const Vec2(200, 275));
      whole();
      await press(tester, SitePhotoScreen.toolKey(SiteTool.opening));
      await tapOn(tester, const Vec2(260, 200));
      whole();
      await press(tester, SiteWayDialog.wayKey(SiteOpening.right));
      await tapOn(tester, const Vec2(260, 200));
      expect(find.byType(SitePartSheet), findsOneWidget);
      whole();
      await press(tester, SitePartSheet.doneKey);
      await press(tester, SitePhotoScreen.useKey);
      whole();
    });
  }
}
