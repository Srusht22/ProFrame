import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proframe/app/app.dart';
import 'package:proframe/app/canvas/cad_style.dart';
import 'package:proframe/app/screens/accounts/account_ui.dart';
import 'package:proframe/app/screens/accounts/auth_screens.dart';
import 'package:proframe/app/screens/customers_screen.dart';
import 'package:proframe/app/screens/staff_screen.dart';
import 'package:proframe/app/screens/welcome_screen.dart';
import 'package:proframe/app/state/language.dart';
import 'package:proframe/app/state/welcome.dart';
import 'package:proframe/app/theme/app_theme.dart';
import 'package:proframe/app/welcome/assembly.dart';
import 'package:proframe/app/welcome/welcome_designs.dart';
import 'package:proframe/app/welcome/welcome_look.dart';
import 'package:proframe/domain/model/elements.dart';
import 'package:proframe/domain/solid/camera.dart';
import 'package:proframe/domain/solid/mesh.dart';
import 'package:proframe/domain/solid/mesh_builder.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The first-open welcome: designs drawn, put together and opened, and the
/// three ways on from it.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final designs = {
    DesignKind.door: WelcomeDesigns.door,
    DesignKind.window: WelcomeDesigns.window,
    DesignKind.sliding: WelcomeDesigns.sliding,
    DesignKind.both: WelcomeDesigns.both,
    DesignKind.angled: WelcomeDesigns.angled,
  };

  group('what is shown is a design', () {
    test('one of every category, each read from its strokes', () {
      expect(designs.keys.toSet(), DesignKind.categories.toSet());
      for (final MapEntry(key: kind, value: design) in designs.entries) {
        expect(design.kind, kind);
        expect(design.sketch.strokes, isNotEmpty);
        expect(design.openings, isNotEmpty, reason: '$kind opens');
      }
      expect(designs[DesignKind.window]!.openings, hasLength(2));
      expect(designs[DesignKind.sliding]!.topLevelSections, hasLength(4));
      expect(
        [for (final o in designs[DesignKind.both]!.openingsInOrder) o.kind],
        [DesignKind.door, DesignKind.window],
      );
      final angled = designs[DesignKind.angled]!;
      expect(angled.frame!.outline.corners, hasLength(5));
      expect(angled.topLevelSections, hasLength(7));
      expect(
        [for (final o in angled.openingsInOrder) o.mechanism],
        [OpeningMechanism.hingedLeft, OpeningMechanism.hingedRight],
      );
    });

    test('no glazing seal is painted down the side of the bar before it', () {
      // The uprights run on below the raked lights they divide, so by average
      // distance alone each light's seal came out nearer than the upright.
      final solid = MeshBuilder.build(designs[DesignKind.angled]!);
      final faces = Camera.presentation.project(solid);
      final seals = [
        for (final f in faces)
          if (f.source.role == FacetRole.glazing &&
              !f.source.surface.isTransparent)
            f,
      ];
      expect(seals, isNotEmpty);
      expect(seals.where((f) => f.hiders.isNotEmpty), isNotEmpty);
    });

    test('it is put together from its own parts and nothing else', () {
      for (final MapEntry(key: kind, value: design) in designs.entries) {
        final made = Assembly.of(design);
        final solid = MeshBuilder.build(design);
        final names = {for (final f in solid.facets) f.elementId};
        expect(made.at(0).facets, isEmpty, reason: '$kind starts with none');
        var last = 0;
        for (var t = 0.0; t < 0.76; t += 0.04) {
          final now = made.at(t).facets;
          expect(names.containsAll({for (final f in now) f.elementId}), isTrue);
          expect(now.length, greaterThanOrEqualTo(last), reason: '$kind at $t');
          last = now.length;
        }
        // Whole and shut, it is exactly the solid.
        String told(Mesh m) => [
          for (final f in m.facets)
            '${f.elementId} ${f.role} ${[for (final c in f.corners) '${c.x},${c.y},${c.z}']}',
        ].join('\n');
        expect(told(made.at(0.75)), told(solid));
        expect(
          told(made.at(1)),
          told(MeshBuilder.build(design, openFraction: made.openTo)),
        );
      }
    });

    test('its parts arrive one after another', () {
      final made = Assembly.of(WelcomeDesigns.door);
      final counts = <int>{
        for (var t = 0.14; t < 0.75; t += 0.01) made.at(t).facets.length,
      };
      expect(counts.length, greaterThan(made.pieces ~/ 2));
    });
  });

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    AppLanguage language = AppLanguage.english,
    bool still = false,
    bool welcomed = false,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    if (still) {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
    }
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          savedWelcomedProvider.overrideWithValue(welcomed),
          savedLanguageProvider.overrideWithValue(language),
          launchLengthProvider.overrideWithValue(
            const Duration(milliseconds: 200),
          ),
        ],
        child: const ProFrameApp(),
      ),
    );
    // Past the launch and the way in from it, and no further.
    for (var i = 0; i < 16; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('a new device is welcomed, and Test goes into the app', (
    tester,
  ) async {
    await open(tester, still: true);
    expect(find.byType(WelcomeScreen), findsOneWidget);
    for (final key in [
      WelcomeScreen.signInKey,
      WelcomeScreen.signUpKey,
      WelcomeScreen.testKey,
    ]) {
      expect(find.byKey(key).hitTestable(), findsOneWidget);
    }
    await tester.tap(find.byKey(WelcomeScreen.testKey));
    await tester.pumpAndSettle();
    expect(find.byType(CustomersScreen), findsOneWidget);
    expect(
      (await SharedPreferences.getInstance()).getBool(Welcomed.key),
      isTrue,
    );

    // It can be seen again from the account menu, and left again.
    await tester.tap(find.byType(AccountButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(AccountButton.welcomeKey));
    await tester.pumpAndSettle();
    expect(find.byType(WelcomeScreen), findsOneWidget);
    await tester.tap(find.byKey(WelcomeScreen.testKey));
    await tester.pumpAndSettle();
    expect(find.byType(WelcomeScreen), findsNothing);
  });

  test('it is the application\'s own green and cream, and no orange', () {
    expect(WelcomeLook.ground, AppTheme.primary);
    expect(WelcomeLook.cream, AppTheme.accent);
    for (final colour in [
      WelcomeLook.ground,
      WelcomeLook.cream,
      WelcomeLook.raised,
      WelcomeLook.words,
      WelcomeLook.quiet,
      WelcomeLook.dot,
      Color(WelcomeLook.studio.backdropTop),
      Color(WelcomeLook.studio.backdropBottom),
      Color(WelcomeLook.studio.glow),
      Color(WelcomeLook.studio.corner),
      Cad.paper.unknown,
      Cad.night.unknown,
    ]) {
      final hue = HSVColor.fromColor(colour).hue;
      expect(hue < 45 || hue > 200, isFalse, reason: '$colour is hue $hue');
    }
  });

  testWidgets('a device already welcomed is not welcomed again', (
    tester,
  ) async {
    await open(tester, still: true, welcomed: true);
    await tester.pumpAndSettle();
    expect(find.byType(WelcomeScreen), findsNothing);
    expect(find.byType(CustomersScreen), findsOneWidget);
  });

  testWidgets('with no accounts, signing in says so and lets nobody in', (
    tester,
  ) async {
    await open(tester, still: true);
    await tester.tap(find.byKey(WelcomeScreen.signInKey));
    await tester.pumpAndSettle();
    expect(find.byType(SignInScreen), findsOneWidget);
    expect(find.byKey(AccountScaffold.accountsOffKey), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'a@b.co');
    await tester.enterText(find.byType(TextField).last, 'a password');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.byType(SignInScreen), findsOneWidget);
    expect(find.byType(CustomersScreen), findsNothing);
    final kept = await SharedPreferences.getInstance();
    for (final key in kept.getKeys()) {
      expect('${kept.get(key)}', isNot(contains('a password')));
      expect('${kept.get(key)}', isNot(contains('a@b.co')));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('the pages turn once by themselves, and stop', (tester) async {
    await open(tester);
    expect(find.text('Draw your door'), findsOneWidget);
    await tester.pump(WelcomeScreen.showing + WelcomeScreen.resting);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Mark what opens'), findsOneWidget);
    for (var i = 0; i < 4; i++) {
      await tester.pump(WelcomeScreen.showing + WelcomeScreen.resting);
      await tester.pump(const Duration(milliseconds: 600));
    }
    expect(find.text('Any shape, any slope'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('Any shape, any slope'), findsOneWidget);
  });

  testWidgets('a dot or a swipe turns them by hand, and they then wait', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byKey(WelcomeScreen.dotKey(2)));
    await tester.pumpAndSettle();
    expect(find.text('Slide it open'), findsOneWidget);
    await tester.fling(
      find.byKey(WelcomeScreen.stageKey),
      const Offset(-220, 0),
      900,
    );
    await tester.pumpAndSettle();
    expect(find.text('Doors and windows together'), findsOneWidget);
    await tester.fling(
      find.byKey(WelcomeScreen.stageKey),
      const Offset(220, 0),
      900,
    );
    await tester.pumpAndSettle();
    expect(find.text('Slide it open'), findsOneWidget);
  });

  for (final language in AppLanguage.values) {
    for (final size in const [
      Size(320, 568),
      Size(390, 844),
      Size(768, 1024),
      Size(844, 390),
      Size(1366, 768),
    ]) {
      testWidgets('it fits ${size.width}x${size.height} in ${language.name}', (
        tester,
      ) async {
        await open(tester, size: size, language: language, still: true);
        for (var page = 0; page < WelcomeScreen.pages; page++) {
          final dot = find.byKey(WelcomeScreen.dotKey(page));
          await tester.ensureVisible(dot);
          await tester.tap(dot);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'page $page');
        }
        final test = find.byKey(WelcomeScreen.testKey);
        await tester.ensureVisible(test);
        await tester.pumpAndSettle();
        expect(test.hitTestable(), findsOneWidget);
      });
    }
  }
}
