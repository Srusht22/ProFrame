import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proframe/app/app.dart';
import 'package:proframe/app/canvas/view_transform.dart';
import 'package:proframe/app/inspector/measure_form.dart';
import 'package:proframe/app/l10n/app_localizations.dart';
import 'package:proframe/app/screens/workspace_screen.dart';
import 'package:proframe/app/site/design_in_place.dart';
import 'package:proframe/app/site/site_dialogs.dart';
import 'package:proframe/app/site/site_photo_painter.dart';
import 'package:proframe/app/site/site_photo_screen.dart';
import 'package:proframe/app/site/site_picture.dart';
import 'package:proframe/app/state/language.dart';
import 'package:proframe/app/state/workspace.dart';
import 'package:proframe/domain/geometry/vec2.dart';
import 'package:proframe/domain/model/elements.dart';
import 'package:proframe/domain/pricing/pricing_access.dart';
import 'package:proframe/domain/site/site_photo.dart';
import 'package:proframe/infrastructure/design_store.dart';
import 'package:proframe/infrastructure/site_photo_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'new_design.dart';

// Since 1.6.0: the place a design is for, photographed, marked and measured
// on the picture, and the design seen standing in it.

/// A wall with a hole in it, as bytes a camera could have given.
Future<Uint8List> wall({int width = 400, int height = 300}) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder)
    ..drawColor(const Color(0xFFC8C2BA), BlendMode.src)
    ..drawRect(
      const Rect.fromLTRB(120, 60, 220, 260),
      Paint()..color = const Color(0xFF584B40),
    );
  final image = await recorder.endRecording().toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

/// Lets the picture be opened, which no test clock does.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 60));
  }
  await tester.pumpAndSettle();
}

Future<ProviderContainer> toPhoto(
  WidgetTester tester, {
  DesignKind kind = DesignKind.window,
  Size size = const Size(440, 900),
  AppLanguage? language,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final bytes = (await tester.runAsync(wall))!;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        takeSitePictureProvider.overrideWithValue(
          ({required camera}) async => bytes,
        ),
      ],
      child: const ProFrameApp(),
    ),
  );
  await tester.pumpAndSettle();
  await toTheCategories(tester);
  await chooseDesign(tester, kind.label.toUpperCase());
  await tester.tap(find.byKey(SitePhotoScreen.buttonKey));
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(
    tester.element(find.byType(SitePhotoScreen)),
  );
}

SiteMarksPainter marks(WidgetTester tester) => tester
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .map((w) => w.painter)
    .whereType<SiteMarksPainter>()
    .single;

SitePicturePainter pictured(WidgetTester tester) => tester
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .map((w) => w.painter)
    .whereType<SitePicturePainter>()
    .single;

Offset on(WidgetTester tester, Vec2 at) =>
    tester.getTopLeft(find.byKey(SitePhotoScreen.pictureKey)) +
    marks(tester).layout.view.toScreen(at);

Future<void> drag(WidgetTester tester, Vec2 from, Vec2 to) async {
  final a = on(tester, from), b = on(tester, to);
  final finger = await tester.startGesture(a);
  for (var i = 1; i <= 6; i++) {
    await finger.moveTo(Offset.lerp(a, b, i / 6)!);
    await tester.pump(const Duration(milliseconds: 16));
  }
  await finger.up();
  await tester.pumpAndSettle();
}

Future<void> typeSizes(WidgetTester tester, List<String> cm) async {
  for (final (i, text) in cm.indexed) {
    await tester.enterText(find.byKey(SiteSizeDialog.fieldKey(i)), text);
  }
  await tester.tap(find.byKey(SiteSizeDialog.keepKey));
  await tester.pumpAndSettle();
}

Future<void> tapLabel(WidgetTester tester, SiteTarget target) async {
  final label = marks(tester).layout.labels
      .singleWhere((l) => l.target == target);
  await tester.tapAt(
    tester.getTopLeft(find.byKey(SitePhotoScreen.pictureKey)) +
        label.box.center,
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('photographed, marked, measured, drawn on the sheet and seen '
      'in its place', (tester) async {
    final c = await toPhoto(tester);
    await tester.tap(find.byKey(SitePhotoScreen.takeKey));
    await settle(tester);

    // One drag marks the place, and its labels are there at once.
    await drag(tester, const Vec2(120, 60), const Vec2(220, 260));
    expect(find.byType(SiteSizeDialog), findsOneWidget);
    expect(
      [
        for (final l in marks(tester).layout.labels)
          if (l.text != '+') l.text,
      ],
      ['? cm', '? cm'],
      reason: 'a size nobody wrote is not made up',
    );
    // In Kurdish digits as well, as everywhere a size is typed.
    await typeSizes(tester, ['٩٠', '210']);
    SitePhoto photo() => marks(tester).layout.photo;
    expect(photo().widths, [900]);
    expect(photo().heights, [2100]);

    // Each corner is put where it belongs, and one drag is one step back.
    await drag(tester, const Vec2(220, 60), const Vec2(230, 66));
    expect(
      photo().place!.corners[1].distanceTo(const Vec2(230, 66)),
      lessThan(1),
    );
    await tester.tap(find.byKey(SitePhotoScreen.undoKey));
    await tester.pumpAndSettle();
    expect(
      photo().place!.corners[1].distanceTo(const Vec2(220, 60)),
      lessThan(1),
    );
    await drag(tester, const Vec2(220, 60), const Vec2(230, 66));

    final right = find.byKey(SitePhotoScreen.opensKey(SiteOpening.right));
    await tester.ensureVisible(right);
    await tester.pumpAndSettle();
    await tester.tap(right);
    await tester.pumpAndSettle();

    // Nothing has reached the design until it is asked to.
    expect(c.read(workspaceProvider).design.sketch.strokes, isEmpty);
    expect(find.byKey(SitePhotoScreen.seeKey), findsNothing);
    await tester.tap(find.byKey(SitePhotoScreen.useKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(SiteUseDialog.goKey));
    await tester.pumpAndSettle();

    // Back at the drawing, which is what was marked.
    expect(find.byType(SitePhotoScreen), findsNothing);
    final design = c.read(workspaceProvider).design;
    expect(design.widthMm, closeTo(900, 1e-6));
    expect(design.heightMm, closeTo(2100, 1e-6));
    expect(design.openings.single.mechanism, OpeningMechanism.hingedLeft);
    if (find.byType(MeasureForm).evaluate().isNotEmpty) {
      Navigator.of(tester.element(find.byType(MeasureForm))).pop();
      await tester.pumpAndSettle();
    }

    // Kept, as any change to a design is.
    await tester.pump(WorkspaceScreen.keepAfter * 2);
    await tester.pumpAndSettle();
    final kept = await SharedPreferences.getInstance();
    expect(
      kept.getString('${DesignStore.designKeyPrefix}${design.id}'),
      jsonEncode(c.read(workspaceProvider).design.toJson()),
    );

    // The photograph is still there tomorrow, as it was marked, and the
    // design stands in it — in exactly the four corners.
    await tester.tap(find.byKey(SitePhotoScreen.buttonKey));
    await settle(tester);
    expect(photo().widths, [900]);
    expect(photo().place!.opens, SiteOpening.right);
    expect(pictured(tester).design, isNull);
    await tester.tap(find.byKey(SitePhotoScreen.seeKey));
    await tester.pumpAndSettle();
    expect(identical(pictured(tester).design!.design, design), isTrue);
    expect(pictured(tester).corners, marks(tester).layout.corners);
    // Nothing is written over it, so all of it is seen.
    expect(marks(tester).layout.labels, isEmpty);
    // Looking at it changed nothing.
    expect(
      jsonEncode(c.read(workspaceProvider).design.toJson()),
      jsonEncode(design.toJson()),
    );
  });

  testWidgets('a measuring line and a note, and two widths that differ are '
      'the user\'s to choose between', (tester) async {
    await toPhoto(tester);
    await tester.tap(find.byKey(SitePhotoScreen.chooseKey));
    await settle(tester);
    await drag(tester, const Vec2(120, 60), const Vec2(220, 260));
    await typeSizes(tester, ['90', '']);

    await tester.tap(find.byKey(SitePhotoScreen.toolKey(SiteTool.measure)));
    await tester.pumpAndSettle();
    await drag(tester, const Vec2(20, 280), const Vec2(380, 285));
    await typeSizes(tester, ['340.5']);
    SitePhoto photo() => marks(tester).layout.photo;
    expect(photo().lines.single.valueMm, 3405);
    expect(photo().widths, [900, 3405]);
    expect(photo().heights, isEmpty);

    await tester.tap(find.byKey(SitePhotoScreen.toolKey(SiteTool.note)));
    await tester.pumpAndSettle();
    await tester.tapAt(on(tester, const Vec2(300, 150)));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(SiteNoteDialog.fieldKey), 'Socket');
    await tester.tap(find.byKey(SiteNoteDialog.keepKey));
    await tester.pumpAndSettle();
    expect(photo().notes.single.text, 'Socket');

    // The other side of a hole that is not square, by its own label.
    await tapLabel(tester, (id: SitePlace.id, side: SiteSide.bottom));
    await typeSizes(tester, ['91']);
    expect(photo().widths, [900, 910, 3405]);

    await tester.tap(find.byKey(SitePhotoScreen.useKey));
    await tester.pumpAndSettle();
    FilledButton go() =>
        tester.widget(find.byKey(SiteUseDialog.goKey)) as FilledButton;
    expect(go().onPressed, isNull, reason: 'none is chosen for the user');
    await tester.tap(find.byKey(SiteUseDialog.choiceKey('w', 910)));
    await tester.pumpAndSettle();
    expect(go().onPressed, isNotNull);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    // What is picked can be taken off, and brought back.
    await tapLabel(tester, (id: photo().notes.single.id, side: null));
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(SitePhotoScreen.removeKey));
    await tester.pumpAndSettle();
    expect(photo().notes, isEmpty);
    await tester.tap(find.byKey(SitePhotoScreen.undoKey));
    await tester.pumpAndSettle();
    expect(photo().notes, hasLength(1));
  });

  testWidgets('several photographs, and one deleted leaves the others and '
      'the design', (tester) async {
    final c = await toPhoto(tester);
    await tester.tap(find.byKey(SitePhotoScreen.takeKey));
    await settle(tester);
    await tester.tap(find.byKey(SitePhotoScreen.addKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(SitePhotoScreen.chooseKey));
    await settle(tester);
    expect(find.byKey(SitePhotoScreen.photoKey(1)), findsOneWidget);
    final design = c.read(workspaceProvider).design;

    await tester.tap(find.byKey(SitePhotoScreen.deleteKey));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await settle(tester);
    expect(find.byKey(SitePhotoScreen.photoKey(1)), findsNothing);
    final kept = await tester.runAsync(
      () => SitePhotoStore().of(design.id, by: WorkshopRole.owner),
    );
    expect(kept, hasLength(1));
    expect(identical(c.read(workspaceProvider).design, design), isTrue);
  });

  testWidgets('a picture that is not one is said, and nothing is kept', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          takeSitePictureProvider.overrideWithValue(
            ({required camera}) async =>
                camera ? null : Uint8List.fromList([1, 2, 3]),
          ),
        ],
        child: const ProFrameApp(),
      ),
    );
    await tester.pumpAndSettle();
    await toTheCategories(tester);
    await chooseDesign(tester, 'WINDOW');
    await tester.tap(find.byKey(SitePhotoScreen.buttonKey));
    await tester.pumpAndSettle();
    // Coming back from the camera without one is nothing at all.
    await tester.tap(find.byKey(SitePhotoScreen.takeKey));
    await settle(tester);
    expect(find.byType(SnackBar), findsNothing);
    await tester.tap(find.byKey(SitePhotoScreen.chooseKey));
    await settle(tester);
    expect(find.text('This picture could not be opened.'), findsOneWidget);
    expect(find.byKey(SitePhotoScreen.takeKey), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getKeys().where((k) => k.startsWith('proframe-site')),
      isEmpty,
    );
  });

  test(
    'the glass lets the photograph through and the frame does not',
    () async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      c.read(workspaceProvider.notifier)
        ..startDesign(DesignKind.window)
        ..usePlace(
          SitePlace.between(Vec2.zero, const Vec2(100, 200)),
          widthMm: 900,
          heightMm: 1800,
        );
      final placed = DesignInPlace.of(c.read(workspaceProvider).design)!;
      const corners = [
        Offset(40, 30),
        Offset(150, 45),
        Offset(150, 225),
        Offset(40, 250),
      ];
      Future<ByteData> seen(Color behind) async {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder)..drawColor(behind, BlendMode.src);
        placed.paint(canvas, corners);
        final image = await recorder.endRecording().toImage(200, 280);
        final data = await image.toByteData();
        image.dispose();
        return data!;
      }

      final light = await seen(const Color(0xFFE0C0A0));
      final dark = await seen(const Color(0xFF203040));
      int at(ByteData d, int x, int y, int k) =>
          d.getUint8((y * 200 + x) * 4 + k);
      int apart(int x, int y) => [
        for (var k = 0; k < 3; k++)
          (at(light, x, y, k) - at(dark, x, y, k)).abs(),
      ].reduce((a, b) => a > b ? a : b);
      expect(apart(95, 140), greaterThan(60), reason: 'through the glass');
      expect(apart(42, 140), lessThan(8), reason: 'the frame is solid');
      // And nothing outside the four corners is touched.
      for (final (x, y) in [(20, 140), (170, 140), (95, 20), (95, 262)]) {
        expect(at(dark, x, y, 0), 0x20);
      }
      expect(const ViewTransform(scale: 1, origin: Offset.zero).scale, 1);
    },
  );

  for (final size in const [Size(360, 740), Size(820, 1180), Size(1440, 900)]) {
    testWidgets('nothing overflows at ${size.width.round()} in Kurdish', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      await toPhoto(tester, size: size);
      final c = ProviderScope.containerOf(
        tester.element(find.byType(SitePhotoScreen)),
      );
      await c
          .read(languageProvider.notifier)
          .choose(AppLanguage.centralKurdish);
      await tester.pumpAndSettle();
      expect(
        AppLocalizations.of(tester.element(find.byType(SitePhotoScreen)))
            .phTitle,
        'وێنەی شوێنەکە',
      );
      await tester.tap(find.byKey(SitePhotoScreen.takeKey));
      await settle(tester);
      await drag(tester, const Vec2(4, 60), const Vec2(120, 260));
      await typeSizes(tester, ['90', '210']);
      // Every label whole and on the picture, the one at its edge too.
      final room =
          Offset.zero & tester.getSize(find.byKey(SitePhotoScreen.pictureKey));
      for (final label in marks(tester).layout.labels) {
        expect(room.contains(label.box.topLeft), isTrue, reason: label.text);
        expect(room.contains(label.box.bottomRight), isTrue);
      }
      expect(find.byType(WorkspaceScreen, skipOffstage: false), findsOneWidget);
      for (final flex in find.byWidgetPredicate((w) => w is Flex).evaluate()) {
        expect(
          flex.renderObject!.toStringShort(),
          isNot(contains('OVERFLOWING')),
        );
      }
    });
  }
}
