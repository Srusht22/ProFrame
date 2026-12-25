import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proframe/app/inspector/extra_charges.dart';
import 'package:proframe/app/inspector/price_actions.dart';
import 'package:proframe/app/inspector/price_panel.dart';
import 'package:proframe/app/inspector/price_summary.dart';
import 'package:proframe/app/screens/app_menu.dart';
import 'package:proframe/app/screens/factory_counting.dart';
import 'package:proframe/app/screens/factory_prices_screen.dart';
import 'package:proframe/app/screens/price_rules_screen.dart';
import 'package:proframe/app/state/language.dart';
import 'package:proframe/domain/model/materials.dart';
import 'package:proframe/domain/pricing/counted_by.dart';
import 'package:proframe/domain/pricing/price_list.dart';
import 'package:proframe/domain/pricing/price_topic.dart';
import 'package:proframe/domain/text/words.dart';
import 'package:proframe/infrastructure/price_list_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/flexible_factory_pricing_test.dart' show factoryList;
import 'financial_records_on_screen_test.dart' show overflowing, owner, settle;
import 'flexible_pricing_on_screen_test.dart'
    show frontEntranceDoor, openPrice, seedWith, toAdam, valueOf;
import 'pricing_integrity_on_screen_test.dart' show loadTheAppsTypeface;
import 'simplified_mobile_pricing_test.dart'
    show phone, priceOf, toFactoryPrices;
import 'the_designs_screen_test.dart' as screen;

// How the factory counts, on the real app. Since 1.7.0 it was chosen in a
// folded card inside Factory prices; since 1.9.0 each part — PVC,
// aluminium, panel, glass, hinges, handles, locks — has a page of its own,
// from How prices are calculated, in the menu on every page.

/// [target], scrolled to on whichever page is in front.
Future<void> scrollTo(WidgetTester tester, Finder target) async {
  final list = find.byWidgetPredicate(
    (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
  );
  final page = find
      .descendant(of: find.byType(Scaffold).last, matching: list)
      .first;
  await tester.scrollUntilVisible(target, 250, scrollable: page);
  await tester.pumpAndSettle();
}

/// The page in front, back at its top.
Future<void> toTop(WidgetTester tester) async {
  final page = tester.state<ScrollableState>(
    find
        .descendant(
          of: find.byType(Scaffold).last,
          matching: find.byType(Scrollable),
        )
        .first,
  );
  page.position.jumpTo(0);
  await tester.pumpAndSettle();
}

Future<PriceList> onDevice(WidgetTester tester) async =>
    (await tester.runAsync(PriceListStore().load))!;

Future<void> toPriceRules(WidgetTester tester) async {
  await tester.tap(find.byKey(AppMenu.buttonKey).last);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(AppMenu.placeKey(AppPlace.priceRules)));
  await tester.pumpAndSettle();
  expect(find.byType(PriceRulesScreen), findsOneWidget);
}

Future<void> tapOn(WidgetTester tester, Key key) async {
  await tester.ensureVisible(find.byKey(key));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(key));
  await tester.pumpAndSettle();
}

Future<void> openTopic(WidgetTester tester, PriceTopic topic) async {
  await toTop(tester);
  await scrollTo(tester, find.byKey(PriceRulesScreen.topicKey(topic)));
  await tapOn(tester, PriceRulesScreen.topicKey(topic));
  expect(find.byType(PriceTopicScreen), findsOneWidget);
}

Future<void> write(WidgetTester tester, String id, String figure) async {
  final field = find.byKey(FactoryPricesScreen.fieldKey(id));
  await scrollTo(tester, field);
  await tester.enterText(field, figure);
  await tester.pumpAndSettle();
}

Future<void> toNow(WidgetTester tester) async {
  await toTop(tester);
  await scrollTo(tester, find.byKey(PriceRulesScreen.nowKey));
}

Future<void> save(WidgetTester tester) async {
  await tester.tap(find.byKey(PriceTopicScreen.saveKey));
  await settle(tester);
}

/// A ready way chosen for everything, and agreed to.
Future<void> ready(WidgetTester tester, CountingStyle style) async {
  await toTop(tester);
  final row = find.byKey(PriceRulesScreen.styleKey(style));
  if (row.evaluate().isEmpty) {
    await scrollTo(tester, find.byKey(PriceRulesScreen.readyKey));
    await tapOn(tester, PriceRulesScreen.readyKey);
  }
  await tapOn(tester, PriceRulesScreen.styleKey(style));
  await tester.tap(find.byKey(PriceRulesScreen.applyKey));
  await settle(tester);
}

String now(WidgetTester tester) => tester
    .widget<Text>(find.byKey(PriceRulesScreen.nowKey, skipOffstage: false))
    .data!;

String? priceShown(WidgetTester tester, PriceTopic topic) => tester
    .widgetList<Text>(
      find.byKey(PriceRulesScreen.priceKey(topic), skipOffstage: false),
    )
    .firstOrNull
    ?.data;

const pvc = PriceTopic(PriceTopicKind.material, 'upvc');
const aluminium = PriceTopic(PriceTopicKind.material, 'aluminium');
const hinges = PriceTopic(PriceTopicKind.hardware, 'hinges');
const handles = PriceTopic(PriceTopicKind.hardware, 'handles');
const panel = PriceTopic(PriceTopicKind.panel);
const glass = PriceTopic(PriceTopicKind.glass);
const whole = PriceTopic(PriceTopicKind.whole);

void main() {
  setUpAll(loadTheAppsTypeface);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('from the menu: hinges counted one set an opening, with their '
      'price, and nothing else changed', (tester) async {
    final c = await screen.openTheApp(tester, size: phone);
    owner(c);
    await tester.pumpAndSettle();
    await toPriceRules(tester);
    // Each part says what it costs before it is opened.
    expect(priceShown(tester, hinges), '3.00 USD each');
    final before = await onDevice(tester);

    await openTopic(tester, hinges);
    await tapOn(
      tester,
      PriceTopicScreen.wayKey(PricedPart.hardware, CountedBy.opening),
    );
    // Its price is that way's own, empty until it is written, and the
    // example says what it comes to.
    await write(tester, 'hardware.hinges@opening', '٩');
    expect(
      tester.widget<Text>(find.byKey(PriceTopicScreen.exampleKey)).data,
      'Example: 2 × 9.00 USD = 18.00 USD',
    );
    await save(tester);

    // Back on the page, which says the new way and the new price.
    expect(find.byType(PriceTopicScreen), findsNothing);
    expect(priceShown(tester, hinges), '9.00 USD each');
    final list = await onDevice(tester);
    expect(list.itemWays, {'hardware.hinges': CountedBy.opening});
    expect(list.ratesBy, {'hardware.hinges@opening': 9});
    expect(list.hardwareEach, before.hardwareEach);
    expect(priceShown(tester, handles), isNotNull);
    await toNow(tester);
    expect(now(tester), 'Your own way');
  });

  testWidgets('PVC and aluminium each their own way, frame and opening '
      'apart', (tester) async {
    final c = await screen.openTheApp(tester, size: phone);
    owner(c);
    await tester.pumpAndSettle();
    await toPriceRules(tester);
    await openTopic(tester, aluminium);
    await tapOn(
      tester,
      PriceTopicScreen.wayKey(PricedPart.borderLines, CountedBy.squareMetre),
    );
    await write(tester, 'profile.aluminium.systemAluminium@squareMetre', '80');
    await tapOn(
      tester,
      PriceTopicScreen.wayKey(PricedPart.openingProfile, CountedBy.piece),
    );
    await write(tester, 'profile.aluminium.opening@piece', '35');
    await save(tester);
    final list = await onDevice(tester);
    expect(
      list.wayOf(PricedPart.borderLines, 'aluminium'),
      CountedBy.squareMetre,
    );
    expect(list.wayOf(PricedPart.openingProfile, 'aluminium'), CountedBy.piece);
    expect(list.wayOf(PricedPart.borderLines, 'upvc'), CountedBy.metre);
    expect(list.wayOf(PricedPart.openingProfile, 'upvc'), CountedBy.metre);
    expect(
      list.profiles[MaterialKind.upvc]!.toJson(),
      PriceList.starter.profiles[MaterialKind.upvc]!.toJson(),
    );
  });

  testWidgets('one ready way chosen for everything, its prices written and '
      'kept, and a part changed on its own afterwards', (tester) async {
    final c = await screen.openTheApp(tester, size: phone);
    owner(c);
    await tester.pumpAndSettle();
    await toPriceRules(tester);
    await toNow(tester);
    expect(now(tester), 'Each part by its own measure');
    await ready(tester, CountingStyle.wholeArea);
    await toNow(tester);
    expect(now(tester), 'One price for a square metre, all included');
    expect(priceShown(tester, whole), 'No price yet');

    final door = RateIds.by(
      RateIds.whole('door', MaterialKind.upvc),
      CountedBy.squareMetre,
    );
    await openTopic(tester, whole);
    await write(tester, door, '120');
    await save(tester);
    var list = await onDevice(tester);
    expect(CountingStyle.of(list), CountingStyle.wholeArea);
    expect(list.ratesBy, {door: 120});
    expect(
      list.profiles[MaterialKind.upvc]!.normalPerMetre,
      PriceList.starter.profiles[MaterialKind.upvc]!.normalPerMetre,
      reason: 'the metre price is kept for whoever changes back',
    );

    // Back to each part's own, then the panel alone by the piece.
    await ready(tester, CountingStyle.parts);
    await openTopic(tester, panel);
    await tapOn(
      tester,
      PriceTopicScreen.wayKey(PricedPart.panel, CountedBy.piece),
    );
    await write(tester, 'panel.white@piece', '45');
    await save(tester);
    await toNow(tester);
    expect(now(tester), 'Your own way');
    list = await onDevice(tester);
    expect(list.countedBy[PricedPart.panel], CountedBy.piece);
    expect(list.ratesBy, {door: 120, 'panel.white@piece': 45});

    // Factory prices shows the figures of the same ways, and says them.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await toFactoryPrices(tester);
    expect(
      tester.widget<Text>(find.byKey(FactoryCountingCard.nowKey)).data,
      'Your own way',
    );
    await scrollTo(
      tester,
      find.byKey(FactoryPricesScreen.fieldKey('panel.white@piece')),
    );
  });

  testWidgets('a change not saved is asked about before it is left, by the '
      'way back and by the menu', (tester) async {
    final c = await screen.openTheApp(tester, size: phone);
    owner(c);
    await tester.pumpAndSettle();
    await toPriceRules(tester);
    await openTopic(tester, panel);
    // Nothing changed: nothing to save, and nothing asked.
    expect(
      tester
          .widget<FilledButton>(find.byKey(PriceTopicScreen.saveKey))
          .onPressed,
      isNull,
    );
    await write(tester, 'panel.white', '99');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(FactoryPricesScreen.discardConfirmKey), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.byType(PriceTopicScreen), findsOneWidget);

    await tester.tap(find.byKey(AppMenu.buttonKey).last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(AppMenu.placeKey(AppPlace.customers)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(FactoryPricesScreen.discardConfirmKey));
    await tester.pumpAndSettle();
    expect(find.byType(PriceRulesScreen), findsNothing);
    expect((await onDevice(tester)).isStarter, isTrue);
  });

  testWidgets('a list that would charge for nothing is not kept', (
    tester,
  ) async {
    final c = await screen.openTheApp(tester, size: phone);
    owner(c);
    await tester.pumpAndSettle();
    await toPriceRules(tester);
    await ready(tester, CountingStyle.wholeArea);
    final version = (await onDevice(tester)).version;
    await openTopic(tester, whole);
    await tapOn(
      tester,
      PriceTopicScreen.wayKey(PricedPart.whole, CountedBy.notUsed),
    );
    await save(tester);
    expect(find.textContaining('do not charge for anything'), findsOneWidget);
    expect(find.byType(PriceTopicScreen), findsOneWidget);
    expect((await onDevice(tester)).version, version);
  });

  testWidgets('glass is charged for only where the factory says so', (
    tester,
  ) async {
    final c = await screen.openTheApp(tester, size: phone);
    owner(c);
    await tester.pumpAndSettle();
    await toPriceRules(tester);
    expect(priceShown(tester, glass), isNull);
    await openTopic(tester, glass);
    expect(
      find.byKey(PriceTopicScreen.wayKey(PricedPart.glass, CountedBy.metre)),
      findsNothing,
    );
    await tapOn(tester, PriceTopicScreen.chargesGlassKey);
    await write(tester, 'glass.single.clear', '28');
    await save(tester);
    final list = await onDevice(tester);
    expect(list.chargesGlass, isTrue);
    expect(list.glassPerM2[GlassLook.clear], 28);
    expect(priceShown(tester, glass), startsWith('28.00'));
  });

  testWidgets('anybody can read how the factory counts; only the owner '
      'changes it', (tester) async {
    await screen.openTheApp(tester, size: phone);
    await toPriceRules(tester);
    expect(find.byKey(FactoryPricesScreen.readOnlyKey), findsOneWidget);
    await openTopic(tester, hinges);
    final way = PriceTopicScreen.wayKey(PricedPart.hardware, CountedBy.design);
    await tester.ensureVisible(find.byKey(way));
    await tester.tap(find.byKey(way), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceRow>(find.byKey(way)).chosen, isFalse);
    expect(find.byKey(PriceTopicScreen.saveKey), findsNothing);
  });

  testWidgets('a design priced by the whole says what is in the price, and '
      'its glass is not asked about', (tester) async {
    final list = factoryList()
        .countingAs(CountingStyle.wholeArea)
        .copyWith(
          ratesBy: {
            for (final m in MaterialKind.values)
              RateIds.by(RateIds.whole('door', m), CountedBy.squareMetre): 120,
          },
        );
    await seedWith(tester, [frontEntranceDoor()], list);
    await toAdam(tester, size: phone);
    final id = frontEntranceDoor().id;
    await openPrice(tester, id);
    final price = await priceOf(tester, id, list);
    expect(price.lines, hasLength(1));
    expect(
      valueOf(tester, DesignPriceSheet.totalKey),
      PricePanel.money(price.total!, 'USD'),
    );
    expect(
      find.byKey(PriceBreakdown.wholeKey, skipOffstage: false),
      findsOneWidget,
    );
    // What is in it is said once, and nothing of it is a line of its own
    // or said not to be there.
    final said = tester
        .widget<Text>(
          find.byKey(PriceBreakdown.includedListKey, skipOffstage: false),
        )
        .data!;
    for (final part in price.included) {
      expect(said, contains(part.labelIn(const EnglishWords())));
    }
    expect(price.included, contains(PricedPart.panel));
    expect(find.byKey(ExtraKeys.panel, skipOffstage: false), findsNothing);
    expect(
      find.byKey(PriceBreakdown.profilesKey, skipOffstage: false),
      findsNothing,
    );
    expect(overflowing(tester), isEmpty);
  });

  for (final size in const [Size(320, 640), Size(820, 1180), Size(1440, 900)]) {
    testWidgets('in Kurdish nothing overflows at ${size.width.round()}, on the '
        'page or on any part', (tester) async {
      final c = await screen.openTheApp(tester, size: size);
      owner(c);
      await c
          .read(languageProvider.notifier)
          .choose(AppLanguage.centralKurdish);
      await tester.pumpAndSettle();
      await toPriceRules(tester);
      expect(overflowing(tester), isEmpty);
      await ready(tester, CountingStyle.wholeEach);
      expect(overflowing(tester), isEmpty);
      for (final topic in PriceTopic.of(PriceList.starter)) {
        await toTop(tester);
        await openTopic(tester, topic);
        expect(overflowing(tester), isEmpty, reason: topic.id);
        Navigator.of(tester.element(find.byType(PriceTopicScreen))).pop();
        await tester.pumpAndSettle();
      }
    });
  }
}
