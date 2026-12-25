import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proframe/app/inspector/measure_form.dart';
import 'package:proframe/app/screens/accounts/workers_screen.dart';
import 'package:proframe/app/screens/app_menu.dart';
import 'package:proframe/app/screens/customer_designs_menu.dart';
import 'package:proframe/app/screens/customer_screen.dart';
import 'package:proframe/app/screens/customers_screen.dart';
import 'package:proframe/app/screens/design_name_screen.dart';
import 'package:proframe/app/screens/factory_defaults_screen.dart';
import 'package:proframe/app/screens/factory_prices_screen.dart';
import 'package:proframe/app/screens/new_customer_screen.dart';
import 'package:proframe/app/screens/new_design_screen.dart';
import 'package:proframe/app/screens/price_rules_screen.dart';
import 'package:proframe/app/screens/staff_screen.dart';
import 'package:proframe/app/screens/workspace_screen.dart';
import 'package:proframe/app/state/language.dart';
import 'package:proframe/app/state/workspace.dart';
import 'package:proframe/domain/model/new_design_setup.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'accounts_and_approvals_on_screen_test.dart' as cloud;
import 'financial_records_on_screen_test.dart' show overflowing, owner;
import 'going_between_a_customer_s_designs_test.dart' show toAdamIn;
import 'opening_an_existing_design_test.dart' show keepAdam;
import 'pricing_integrity_on_screen_test.dart' show loadTheAppsTypeface;
import 'the_designs_screen_test.dart' as screen;

// The user's words: *create a navbar for the whole app and create a burger
// menu on it; when it opens there would be an icon to this* — how prices
// are calculated — *and get him to their page.*

Future<void> openMenu(WidgetTester tester) async {
  await tester.tap(find.byKey(AppMenu.buttonKey).last);
  await tester.pumpAndSettle();
  expect(find.byType(AppMenu), findsOneWidget);
}

Future<void> go(WidgetTester tester, AppPlace place) async {
  await openMenu(tester);
  await tester.tap(find.byKey(AppMenu.placeKey(place)));
  await tester.pumpAndSettle();
  expect(find.byType(AppMenu), findsNothing);
}

const pages = {
  AppPlace.newDesign: NewDesignScreen,
  AppPlace.newCustomer: NewCustomerScreen,
  AppPlace.priceRules: PriceRulesScreen,
  AppPlace.factoryPrices: FactoryPricesScreen,
  AppPlace.measurements: MeasurementDefaultsScreen,
  AppPlace.staff: StaffScreen,
};

void main() {
  setUpAll(loadTheAppsTypeface);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('from page to page by the menu, and one step back is the '
      'customers', (tester) async {
    final c = await screen.openTheApp(tester);
    owner(c);
    await tester.pumpAndSettle();
    for (final MapEntry(key: place, value: page) in pages.entries) {
      await go(tester, place);
      expect(find.byType(page), findsOneWidget, reason: '$place');
      // Where the user is, is marked; chosen again it stays.
      await openMenu(tester);
      await tester.tap(find.byKey(AppMenu.placeKey(place)));
      await tester.pumpAndSettle();
      expect(find.byType(page), findsOneWidget, reason: '$place');
    }
    // Six pages gone round, and nothing piled up to go back through.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(CustomersScreen), findsOneWidget);
    expect(find.byType(StaffScreen), findsNothing);
    await go(tester, AppPlace.priceRules);
    await go(tester, AppPlace.customers);
    expect(find.byType(PriceRulesScreen), findsNothing);
  });

  testWidgets('it is on the customer’s page and through the steps of a new '
      'design, first on the bar with the way back beside it', (tester) async {
    await keepAdam();
    final c = await screen.openTheApp(tester);
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    final adam = (await tester.runAsync(
      () => c.read(customerStoreProvider).page(query: 'Adam'),
    ))!.items.single;
    for (final page in <Widget>[
      CustomerScreen(customerId: adam.id),
      DesignNameScreen(
        setup: NewDesignSetup(customerId: adam.id, customer: 'Adam'),
      ),
    ]) {
      nav.push(MaterialPageRoute<void>(builder: (_) => page));
      await tester.pumpAndSettle();
      final menu = tester.getRect(find.byKey(AppMenu.buttonKey).last);
      final back = tester.getRect(find.byType(BackButton).last);
      expect(menu.left, lessThan(20));
      expect(menu.right, lessThanOrEqualTo(back.left));
      expect(menu.center.dy, closeTo(back.center.dy, 1));
      await openMenu(tester);
      Navigator.of(tester.element(find.byType(AppMenu))).pop();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('inside a design the one menu has the customer’s designs and '
      'the way to the prices, and back is the same design', (tester) async {
    final kept = await keepAdam();
    final c = await toAdamIn(tester, kept.door.id);
    if (find.byType(MeasureForm).evaluate().isNotEmpty) {
      Navigator.of(tester.element(find.byType(MeasureForm))).pop();
      await tester.pumpAndSettle();
    }
    expect(find.byKey(AppMenu.buttonKey), findsNothing, reason: 'one burger');
    await tester.tap(find.byKey(CustomerDesignsMenu.buttonKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(AppMenu.placeKey(AppPlace.priceRules)));
    await tester.pumpAndSettle();
    expect(find.byType(PriceRulesScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(WorkspaceScreen), findsOneWidget);
    expect(c.read(workspaceProvider).design.id, kept.door.id);
  });

  testWidgets('with accounts the owner has the menu, and a worker does not', (
    tester,
  ) async {
    final f = cloud.factory();
    await cloud.openApp(tester, f.backend);
    // Nobody signed in: nowhere for it to go.
    expect(find.byKey(AppMenu.buttonKey), findsNothing);
    await cloud.signIn(tester, 'soran@x.test', 'owner-pass');
    await go(tester, AppPlace.workers);
    expect(find.byType(WorkersScreen), findsOneWidget);
    await go(tester, AppPlace.customers);
    await cloud.signOut(tester);
    await cloud.signIn(tester, 'ali@x.test', 'worker-pass');
    expect(find.byKey(AppMenu.buttonKey), findsNothing);
  });

  testWidgets('a worker who reaches the page is refused it', (tester) async {
    final f = cloud.factory();
    final c = await cloud.openApp(tester, f.backend);
    await cloud.signIn(tester, 'ali@x.test', 'worker-pass');
    await cloud.push(tester, c, const PriceRulesScreen());
    expect(find.byKey(PriceRulesScreen.readyKey), findsNothing);
    expect(
      find.text('Only the owner can open this page.').evaluate().isNotEmpty ||
          find
              .byKey(const ValueKey('owner-only-refused'))
              .evaluate()
              .isNotEmpty,
      isTrue,
    );
  });

  for (final size in const [Size(320, 640), Size(390, 844), Size(1440, 900)]) {
    testWidgets('every page and the menu fit at ${size.width.round()}, in '
        'both languages', (tester) async {
      await keepAdam();
      final c = await screen.openTheApp(tester, size: size);
      owner(c);
      for (final language in AppLanguage.values) {
        await c.read(languageProvider.notifier).choose(language);
        await tester.pumpAndSettle();
        expect(overflowing(tester), isEmpty, reason: 'customers, $language');
        await openMenu(tester);
        expect(overflowing(tester), isEmpty, reason: 'the menu, $language');
        // On the side the page is read from.
        final menu = tester.getRect(find.byKey(AppMenu.listKey));
        language == AppLanguage.english
            ? expect(menu.left, 0)
            : expect(menu.right, size.width);
        Navigator.of(tester.element(find.byType(AppMenu))).pop();
        await tester.pumpAndSettle();
        for (final place in pages.keys) {
          await go(tester, place);
          expect(overflowing(tester), isEmpty, reason: '$place, $language');
        }
        await go(tester, AppPlace.customers);
      }
    });
  }
}
