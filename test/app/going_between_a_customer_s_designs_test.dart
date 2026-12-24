import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proframe/app/canvas/design_preview.dart';
import 'package:proframe/app/inspector/measure_form.dart';
import 'package:proframe/app/screens/customer_designs_menu.dart';
import 'package:proframe/app/screens/customer_screen.dart';
import 'package:proframe/app/screens/customers_screen.dart';
import 'package:proframe/app/screens/design_name_screen.dart';
import 'package:proframe/app/screens/workspace_screen.dart';
import 'package:proframe/app/state/language.dart';
import 'package:proframe/app/state/workspace.dart';
import 'package:proframe/app/theme/app_theme.dart';
import 'package:proframe/domain/model/design.dart';
import 'package:proframe/domain/pricing/pricing_access.dart';
import 'package:proframe/infrastructure/design_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'opening_an_existing_design_test.dart';

// The user's words, over a screenshot of a menu that lies over the work:
// *when I open a customer and go to a specific design, but what if I want to
// go to another design of that customer — create a burger button that shows
// their other designs like that, with showing the design.*

/// In the design [id], opened from Adam's page.
Future<ProviderContainer> toAdamIn(
  WidgetTester tester,
  String id, {
  Size size = const Size(390, 844),
}) async {
  await toAdam(tester, size: size);
  await pressOpen(tester, id);
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(
    tester.element(find.byType(WorkspaceScreen)),
  );
}

Future<void> openMenu(WidgetTester tester) async {
  await tester.tap(find.byKey(CustomerDesignsMenu.buttonKey));
  await tester.pumpAndSettle();
  expect(find.byType(CustomerDesignsMenu), findsOneWidget);
}

/// What overflows in the menu itself. The page it was opened from is another
/// screen's to hold, and the test font is far wider than the real one.
List<String> overflowingIn(WidgetTester tester, String where) => [
  for (final element
      in find
          .descendant(
            of: find.byType(CustomerDesignsMenu),
            matching: find.byWidgetPredicate((w) => w is Flex),
          )
          .evaluate())
    if (element.renderObject!.toStringShort().contains('OVERFLOWING'))
      '[$where] $element',
];

/// Everything on the device, as it is kept.
Future<Map<String, Object?>> onTheDevice(WidgetTester tester) async {
  final prefs = await SharedPreferences.getInstance();
  return {for (final k in prefs.getKeys()) k: prefs.get(k)};
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('from one of Adam’s designs to another, each with its picture, '
      'and back to Adam', (tester) async {
    final kept = await keepAdam();
    final c = await toAdamIn(tester, kept.door.id);
    final before = await onTheDevice(tester);

    await openMenu(tester);
    // Adam's two, and nothing of Sara's.
    final door = find.byKey(CustomerDesignsMenu.rowKey(kept.door.id));
    final window = find.byKey(CustomerDesignsMenu.rowKey(kept.window.id));
    expect(door, findsOneWidget);
    expect(window, findsOneWidget);
    expect(find.text('Garden Door'), findsNothing);
    expect(find.text('2 designs'), findsOneWidget);
    // The picture of the door is the door, drawn from what is kept.
    final picture = tester.widget<DesignPreview>(
      find.descendant(of: door, matching: find.byType(DesignPreview)),
    );
    expect(
      jsonEncode(picture.design.toJson()),
      await storedJson(tester, kept.door.id),
    );
    // The one being worked on says so, and only that one.
    expect(
      find.descendant(of: door, matching: find.text('Open now')),
      findsOneWidget,
    );
    expect(find.text('Open now'), findsOneWidget);

    await tester.tap(window);
    await tester.pumpAndSettle();
    expect(find.byType(CustomerDesignsMenu), findsNothing);
    expect(c.read(workspaceProvider).design.id, kept.window.id);
    // In its place, not on top of it: one workspace, and nothing asked.
    expect(find.byType(WorkspaceScreen, skipOffstage: false), findsOneWidget);
    noNewDesignFlow();
    // Only looked at, so nothing on the device is written.
    await tester.pump(WorkspaceScreen.keepAfter * 2);
    expect(await onTheDevice(tester), before);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(CustomerScreen), findsOneWidget);
    expect(find.byType(WorkspaceScreen, skipOffstage: false), findsNothing);
    expect(await onTheDevice(tester), before);
  });

  testWidgets('an edit just made is kept before the design is left, and the '
      'one gone to is untouched', (tester) async {
    final kept = await keepAdam();
    final c = await toAdamIn(tester, kept.door.id);
    final windowBefore = await storedJson(tester, kept.window.id);

    final depth = kept.door.depthMm + 15;
    c.read(workspaceProvider.notifier).setDepth(depth);
    await tester.pump();
    await openMenu(tester);
    await tester.tap(find.byKey(CustomerDesignsMenu.rowKey(kept.window.id)));
    await tester.pumpAndSettle();
    expect(c.read(workspaceProvider).design.id, kept.window.id);

    final door = (await tester.runAsync(
      () => DesignStore().load(kept.door.id),
    ))!;
    expect(door.depthMm, depth);
    await tester.pump(WorkspaceScreen.keepAfter * 2);
    expect(await storedJson(tester, kept.window.id), windowBefore);

    // And back again, to the door as it was left.
    await openMenu(tester);
    await tester.tap(find.byKey(CustomerDesignsMenu.rowKey(kept.door.id)));
    await tester.pumpAndSettle();
    expect(c.read(workspaceProvider).design.depthMm, depth);
  });

  // The user looked for the button and did not find it: it was three thin
  // lines with no word. It says what it is now, in colour, at every width
  // and in either language, with More open as much as not.
  for (final size in const [Size(360, 740), Size(390, 844), Size(1280, 820)]) {
    testWidgets('the button is filled and says Designs at '
        '${size.width.round()}', (tester) async {
      final kept = await keepAdam();
      final c = await toAdamIn(tester, kept.door.id, size: size);
      for (final (language, word) in [
        (AppLanguage.english, 'Designs'),
        (AppLanguage.centralKurdish, 'دیزاینەکان'),
      ]) {
        await c.read(languageProvider.notifier).choose(language);
        await tester.pumpAndSettle();
        final button = find.byType(CustomerDesignsButton);
        expect(
          find.descendant(of: button, matching: find.text(word)),
          findsOneWidget,
        );
        final fill = tester.widget<Material>(
          find.descendant(of: button, matching: find.byType(Material)).first,
        );
        expect(fill.color, Palette.light.band);
        final box = tester.getRect(button);
        expect(box.height, greaterThanOrEqualTo(40));
        expect(box.width, greaterThanOrEqualTo(60));
        expect(
          (Offset.zero & size).intersect(box),
          box,
          reason: 'the whole of it is on the screen',
        );
      }
      await openMenu(tester);
    });
  }

  testWidgets('a design with sizes to give asks for them once', (tester) async {
    final kept = await keepAdam();
    await DesignStore().save(
      Design.fromJson({
        ...basementDoor(kept.adam).copyWith(measured: const {}).toJson(),
        'id': 'unsized',
      }),
      by: WorkshopRole.owner,
    );
    await toAdamIn(tester, kept.door.id);
    await openMenu(tester);
    await tester.tap(find.byKey(CustomerDesignsMenu.rowKey('unsized')));
    await tester.pumpAndSettle();
    expect(find.byType(MeasureForm, skipOffstage: false), findsOneWidget);
  });

  testWidgets('choosing the design already open changes nothing', (
    tester,
  ) async {
    final kept = await keepAdam();
    final c = await toAdamIn(tester, kept.door.id);
    final open = c.read(workspaceProvider).design;
    await openMenu(tester);
    await tester.tap(find.byKey(CustomerDesignsMenu.rowKey(kept.door.id)));
    await tester.pumpAndSettle();
    expect(find.byType(CustomerDesignsMenu), findsNothing);
    expect(c.read(workspaceProvider).design, same(open));
  });

  testWidgets('a design is found by its name', (tester) async {
    final kept = await keepAdam();
    await toAdamIn(tester, kept.door.id);
    await openMenu(tester);
    await tester.tap(find.byKey(CustomerDesignsMenu.searchKey));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(CustomerDesignsMenu.searchField),
      'kitch',
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(CustomerDesignsMenu.rowKey(kept.window.id)),
      findsOneWidget,
    );
    expect(find.byKey(CustomerDesignsMenu.rowKey(kept.door.id)), findsNothing);
    // What they have in all is still what they have.
    expect(find.text('2 designs'), findsOneWidget);
    await tester.enterText(
      find.byKey(CustomerDesignsMenu.searchField),
      'garden',
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('No designs match'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(CustomerDesignsMenu.rowKey(kept.door.id)),
      findsOneWidget,
    );
  });

  testWidgets('the customer’s page, all customers and a new design are there '
      'too', (tester) async {
    final kept = await keepAdam();
    await toAdamIn(tester, kept.door.id);
    await openMenu(tester);
    await tester.tap(find.byKey(CustomerDesignsMenu.customerKey));
    await tester.pumpAndSettle();
    expect(find.byType(CustomerScreen), findsOneWidget);

    await pressOpen(tester, kept.door.id);
    await tester.pumpAndSettle();
    await openMenu(tester);
    await tester.tap(find.byKey(CustomerDesignsMenu.newDesignKey));
    await tester.pumpAndSettle();
    final setup = tester
        .widget<DesignNameScreen>(find.byType(DesignNameScreen))
        .setup;
    expect(setup.customerId, kept.adam.id);
    expect(setup.name, isNull);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(CustomerScreen), findsOneWidget);

    await pressOpen(tester, kept.door.id);
    await tester.pumpAndSettle();
    await openMenu(tester);
    await tester.tap(find.byKey(CustomerDesignsMenu.everyoneKey));
    await tester.pumpAndSettle();
    expect(find.byType(CustomersScreen), findsOneWidget);
    expect(find.byType(CustomerScreen, skipOffstage: false), findsNothing);
  });

  for (final size in const [
    Size(360, 740),
    Size(390, 844),
    Size(820, 1180),
    Size(1280, 820),
  ]) {
    for (final language in AppLanguage.values) {
      testWidgets('it fits ${size.width.round()} × ${size.height.round()} in '
          '${language.name}', (tester) async {
        final kept = await keepAdam();
        final c = await toAdamIn(tester, kept.door.id, size: size);
        await c.read(languageProvider.notifier).choose(language);
        await tester.pumpAndSettle();
        final button = tester.getRect(
          find.byKey(CustomerDesignsMenu.buttonKey),
        );
        // At the corner the screen is read from.
        final rtl = language != AppLanguage.english;
        expect(rtl ? size.width - button.right : button.left, lessThan(20));
        expect(rtl ? size.width - button.right : button.left, greaterThan(-1));
        await openMenu(tester);
        expect(
          find.byKey(CustomerDesignsMenu.rowKey(kept.door.id)),
          findsOneWidget,
        );
        expect(overflowingIn(tester, 'the menu'), isEmpty);
        // The words on New Design are whole.
        final words = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.descendant(
              of: find.byKey(CustomerDesignsMenu.newDesignKey),
              matching: find.byType(Text),
            ),
            matching: find.byType(RichText),
          ),
        );
        expect(words.didExceedMaxLines, isFalse);
        await tester.tap(find.byKey(CustomerDesignsMenu.searchKey));
        await tester.pumpAndSettle();
        expect(overflowingIn(tester, 'searching'), isEmpty);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
