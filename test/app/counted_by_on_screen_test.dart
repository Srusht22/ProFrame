import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proframe/app/inspector/extra_charges.dart';
import 'package:proframe/app/inspector/price_actions.dart';
import 'package:proframe/app/inspector/price_panel.dart';
import 'package:proframe/app/inspector/price_summary.dart';
import 'package:proframe/app/screens/factory_counting.dart';
import 'package:proframe/app/screens/factory_prices_screen.dart';
import 'package:proframe/app/state/language.dart';
import 'package:proframe/domain/model/materials.dart';
import 'package:proframe/domain/pricing/counted_by.dart';
import 'package:proframe/domain/pricing/price_list.dart';
import 'package:proframe/domain/text/words.dart';
import 'package:proframe/infrastructure/price_list_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/flexible_factory_pricing_test.dart' show factoryList;
import 'financial_records_on_screen_test.dart' show overflowing, owner, settle;
import 'flexible_pricing_on_screen_test.dart'
    show frontEntranceDoor, openPrice, seedWith, toAdam, valueOf;
import 'pricing_integrity_on_screen_test.dart' show loadTheAppsTypeface;
import 'simplified_mobile_pricing_test.dart'
    show phone, priceOf, scrollTo, toFactoryPrices;
import 'the_designs_screen_test.dart' as screen;

// Since 1.7.0, on the real app: the owner says how the factory counts, from
// a ready style or part by part, writes the prices of that way, and a
// design is priced by it.

Future<PriceList> onDevice(WidgetTester tester) async =>
    (await tester.runAsync(PriceListStore().load))!;

Future<void> open(WidgetTester tester) async {
  await scrollTo(tester, find.byKey(FactoryCountingCard.openKey));
  await tester.tap(find.byKey(FactoryCountingCard.openKey));
  await tester.pumpAndSettle();
}

Future<void> tapOn(WidgetTester tester, Key key) async {
  await tester.ensureVisible(find.byKey(key));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(key));
  await tester.pumpAndSettle();
}

/// Chooses [way] for [part], from its own list.
Future<void> count(
  WidgetTester tester,
  PricedPart part,
  CountedBy way,
) async {
  await tapOn(tester, FactoryCountingCard.partKey(part));
  await tester.tap(find.text(way.label).last);
  await tester.pumpAndSettle();
}

Future<void> write(WidgetTester tester, String id, String figure) async {
  final field = find.byKey(FactoryPricesScreen.fieldKey(id));
  await scrollTo(tester, field);
  await tester.enterText(field, figure);
  await tester.pumpAndSettle();
}

String now(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(FactoryCountingCard.nowKey)).data!;

void main() {
  setUpAll(loadTheAppsTypeface);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('one style chosen, its prices written and kept, and a part '
      'changed on its own afterwards', (tester) async {
    final c = await screen.openTheApp(tester, size: phone);
    owner(c);
    await tester.pumpAndSettle();
    await toFactoryPrices(tester);
    expect(now(tester), 'Each part by its own measure');

    await open(tester);
    await tapOn(tester, FactoryCountingCard.styleKey(CountingStyle.wholeArea));
    expect(now(tester), 'One price for a square metre, all included');
    // The prices asked for are that way's; the others are not shown.
    final door = RateIds.by(
      RateIds.whole('door', MaterialKind.upvc),
      CountedBy.squareMetre,
    );
    await write(tester, door, '120');
    expect(
      find.byKey(
        FactoryPricesScreen.fieldKey('profile.upvc.normal'),
        skipOffstage: false,
      ),
      findsNothing,
    );

    await tester.tap(find.byKey(FactoryPricesScreen.saveKey));
    await tester.pumpAndSettle();
    // Asked about first, with how many prices are still empty.
    expect(find.textContaining('Prices still empty'), findsOneWidget);
    await tester.tap(find.byKey(FactoryPricesScreen.confirmKey));
    await settle(tester);
    var list = await onDevice(tester);
    expect(CountingStyle.of(list), CountingStyle.wholeArea);
    expect(list.ratesBy, {door: 120});
    expect(
      list.profiles[MaterialKind.upvc]!.normalPerMetre,
      PriceList.starter.profiles[MaterialKind.upvc]!.normalPerMetre,
      reason: 'the metre price is kept for whoever changes back',
    );

    // Back to each part's own, then the panel alone by the piece.
    await tester.drag(
      find.byType(Scrollable).last,
      const Offset(0, 6000),
    );
    await tester.pumpAndSettle();
    if (find
        .byKey(FactoryCountingCard.styleKey(CountingStyle.parts))
        .evaluate()
        .isEmpty) {
      await open(tester);
    }
    await tapOn(tester, FactoryCountingCard.styleKey(CountingStyle.parts));
    await tapOn(tester, FactoryCountingCard.eachKey);
    await count(tester, PricedPart.panel, CountedBy.piece);
    expect(now(tester), 'Your own way');
    await write(tester, 'panel.white@piece', '45');
    await tester.tap(find.byKey(FactoryPricesScreen.saveKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(FactoryPricesScreen.confirmKey));
    await settle(tester);
    list = await onDevice(tester);
    expect(list.countedBy, {PricedPart.panel: CountedBy.piece});
    expect(list.ratesBy, {door: 120, 'panel.white@piece': 45});
  });

  testWidgets('a list that would charge for nothing is not kept, and a '
      'change not kept can be put back', (tester) async {
    final c = await screen.openTheApp(tester, size: phone);
    owner(c);
    await tester.pumpAndSettle();
    await toFactoryPrices(tester);
    await open(tester);
    await tapOn(tester, FactoryCountingCard.styleKey(CountingStyle.wholeArea));
    await tapOn(tester, FactoryCountingCard.eachKey);
    await count(tester, PricedPart.whole, CountedBy.notUsed);
    await tester.tap(find.byKey(FactoryPricesScreen.saveKey));
    await tester.pumpAndSettle();
    expect(find.textContaining('do not charge for anything'), findsOneWidget);
    expect((await onDevice(tester)).isStarter, isTrue);

    await tester.tap(find.byKey(FactoryPricesScreen.discardKey));
    await tester.pumpAndSettle();
    expect(now(tester), 'Each part by its own measure');
  });

  testWidgets('anybody can read how the factory counts; only the owner '
      'changes it', (tester) async {
    await screen.openTheApp(tester, size: phone);
    await toFactoryPrices(tester);
    await open(tester);
    await tapOn(tester, FactoryCountingCard.styleKey(CountingStyle.metre));
    expect(now(tester), 'Each part by its own measure');
    expect(find.byKey(FactoryPricesScreen.saveKey), findsNothing);
  });

  testWidgets('a design priced by the whole says what is in the price, and '
      'its glass is not asked about', (tester) async {
    final list = factoryList()
        .countingAs(CountingStyle.wholeArea)
        .copyWith(
          ratesBy: {
            for (final m in MaterialKind.values)
              RateIds.by(
                RateIds.whole('door', m),
                CountedBy.squareMetre,
              ): 120,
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

  for (final size in const [Size(360, 740), Size(820, 1180), Size(1440, 900)]) {
    testWidgets('in Kurdish nothing overflows at ${size.width.round()}', (
      tester,
    ) async {
      final c = await screen.openTheApp(tester, size: size);
      owner(c);
      await c
          .read(languageProvider.notifier)
          .choose(AppLanguage.centralKurdish);
      await tester.pumpAndSettle();
      await toFactoryPrices(tester);
      await open(tester);
      for (final style in CountingStyle.values) {
        await tapOn(tester, FactoryCountingCard.styleKey(style));
        expect(overflowing(tester), isEmpty, reason: '$style');
      }
      await tapOn(tester, FactoryCountingCard.eachKey);
      expect(overflowing(tester), isEmpty);
      await tapOn(tester, FactoryCountingCard.partKey(PricedPart.hardware));
      expect(overflowing(tester), isEmpty);
    });
  }
}
