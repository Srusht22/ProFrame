import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:proframe/domain/model/design.dart';
import 'package:proframe/domain/model/materials.dart';
import 'package:proframe/domain/pricing/counted_by.dart';
import 'package:proframe/domain/pricing/price_list.dart';
import 'package:proframe/domain/pricing/price_list_fields.dart';
import 'package:proframe/domain/pricing/price_result.dart';
import 'package:proframe/domain/pricing/price_topic.dart';
import 'package:proframe/domain/pricing/pricing_access.dart';
import 'package:proframe/domain/pricing/profile_category.dart';
import 'package:proframe/domain/pricing/takeoff.dart';
import 'package:proframe/domain/text/words.dart';
import 'package:proframe/infrastructure/price_list_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'counted_by_test.dart' show at;
import 'pricing_engine_test.dart'
    show
        door,
        engine,
        example,
        framedIn,
        given,
        glassOverPanel,
        linesOf,
        screen,
        totalOf,
        zero;

// Since 1.9.0: *I want the person who uses the app to configure the way of
// calculating the price for each of them — panel, PVC, hinges, handles,
// aluminium.* PVC may be counted one way and aluminium another, hinges one
// way and handles another, each at a price of its own for that way.

const pvc = MaterialKind.upvc;
const alu = MaterialKind.aluminium;
const system = ProfileCategory.systemAluminium;
const metre = CountedBy.metre;
const area = CountedBy.squareMetre;
const piece = CountedBy.piece;
const set = CountedBy.opening;
const once = CountedBy.design;
const included = CountedBy.included;
const hardware = PricedPart.hardware;
const border = PricedPart.borderLines;

String of(HardwareGroup g) => g.name;

/// A door whose frame is aluminium and whose lines are PVC.
Design twoMaterials() {
  final d = framedIn(
    given(glassOverPanel(door())),
    const Finish(colour: 0xFFFFFFFF, material: alu),
  );
  var out = d.copyWith(pricing: d.pricing.copyWith(profileCategory: system));
  for (final bar in d.dividers) {
    out = out.withElement(
      bar.copyWith(finish: const Finish(colour: 0xFFFFFFFF, material: pvc)),
    );
  }
  return out;
}

Iterable<PriceLine> linesIn(Design d, PriceList list, PriceGroup g) =>
    linesOf(d, list).where((l) => l.group == g);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('PVC by the metre and aluminium by the square metre, in one design, '
      'and neither is in the other', () {
    final d = twoMaterials();
    final t = PricingTakeoff.of(d);
    var list = zero
        .copyWith(
          profiles: {
            pvc: const ProfileRate(normalPerMetre: 10, openingPerMetre: 0),
            alu: const ProfileRate(openingPerMetre: 0),
          },
        )
        .countingItem(border, alu.name, area);
    list = at(list, RateIds.profile(alu, system), area, 50);
    final lines = linesIn(d, list, PriceGroup.normalProfile).toList();
    expect(lines, hasLength(2));
    final bars = lines.singleWhere((l) => l.unit == PriceUnit.metre);
    final frame = lines.singleWhere((l) => l.unit == PriceUnit.squareMetre);
    expect(bars.quantity, closeTo(t.dividers.value, 1e-9));
    expect(bars.rate, 10);
    // The aluminium's own share of the area, by its length: what the PVC
    // lines would take is not charged as aluminium.
    expect(
      frame.quantity,
      closeTo(t.area.value * t.border.mm / t.normalProfile.mm, 1e-5),
    );
    expect(frame.quantity, lessThan(t.area.value));
    expect(frame.rate, 50);
    // PVC changed again leaves aluminium as it was.
    final pieces = at(
      list.countingItem(border, pvc.name, piece),
      RateIds.profile(pvc),
      piece,
      25,
    );
    final after = linesIn(d, pieces, PriceGroup.normalProfile).toList();
    expect(after.singleWhere((l) => l.unit == PriceUnit.each).rate, 25);
    expect(
      jsonEncode(
        after.singleWhere((l) => l.unit == PriceUnit.squareMetre).toJson(),
      ),
      jsonEncode(frame.toJson()),
    );
  });

  test('hinges a set for each opening, handles by the piece, locks inside '
      'another price: each its own', () {
    final d = screen();
    final t = PricingTakeoff.of(d);
    final counts = t.hardwareCounts;
    final list = at(
      zero
          .copyWith(
            hardwareEach: {
              for (final k in HardwareGroup.handles.kinds) k: 7,
              // Never read: a hinge is not counted by the piece here, and a
              // lock is in another price.
              for (final k in HardwareGroup.hinges.kinds) k: 1000,
              for (final k in HardwareGroup.locks.kinds) k: 1000,
            },
          )
          .countingItem(hardware, of(HardwareGroup.hinges), set)
          .countingItem(hardware, of(HardwareGroup.locks), included),
      RateIds.hardware(HardwareGroup.hinges),
      set,
      9,
    );
    final lines = linesIn(d, list, PriceGroup.hardware).toList();
    final hinges = lines.singleWhere((l) => l.rate == 9);
    expect(hinges.label, 'Hinges, a set for each opening');
    expect(hinges.quantity, d.openings.length);
    final handles = [
      for (final k in HardwareGroup.handles.kinds) counts[k] ?? 0,
    ].reduce((a, b) => a + b);
    expect(handles, greaterThan(0));
    expect(
      lines.where((l) => l.rate == 7).fold(0.0, (s, l) => s + l.quantity),
      handles,
    );
    expect(totalOf(d, list), 9 * d.openings.length + 7 * handles);

    // What is inside another price is said to be, where the rest is not.
    final price = engine.price(d, list);
    expect(price.included, isNot(contains(hardware)));
    expect(price.includedItemsIn(hardware, const EnglishWords()), ['Locks']);
    expect(
      PriceResult.fromJson(price.toJson()).includedItems,
      price.includedItems,
    );
  });

  test('one price for all the hardware, with one kind taken out of it', () {
    final d = screen();
    final n = d.openings.length;
    var list = at(zero.counting(hardware, set), RateIds.allHardware, set, 60);
    expect(totalOf(d, list), 60 * n);
    // Hinges for themselves: the rest is still in the one price.
    list = list
        .countingItem(hardware, of(HardwareGroup.hinges), piece)
        .copyWith(
          hardwareEach: {for (final k in HardwareGroup.hinges.kinds) k: 2},
        );
    final hinges = PricingTakeoff.of(d).pieces
        .where((p) => HardwareGroup.of(p.kind) == HardwareGroup.hinges);
    expect(totalOf(d, list), 60 * n + 2 * hinges.length);
    // The same words for one kind mean that kind alone, at its own price.
    final own = at(
      list.countingItem(hardware, of(HardwareGroup.hinges), set),
      RateIds.hardware(HardwareGroup.hinges),
      set,
      5,
    );
    expect(totalOf(d, own), 65 * n);
    // And back into the one price.
    final back = own.countingItem(hardware, of(HardwareGroup.hinges), null);
    expect(back.itemWays, isEmpty);
    expect(totalOf(d, back), 60 * n);
  });

  test('a way with no price yet is no price, and names what is missing', () {
    final d = given(glassOverPanel(door()));
    final list = zero.countingItem(border, pvc.name, piece);
    final price = engine.price(d, list);
    expect(price.isPriced, isFalse);
    expect(price.issues.single.message, contains('uPVC'));
    final hinges = engine.price(
      d,
      zero.countingItem(hardware, of(HardwareGroup.hinges), once),
    );
    expect(hinges.isPriced, isFalse);
    expect(hinges.issues.single.message.toLowerCase(), contains('hinges'));
  });

  test('a list nothing is changed in is kept to the letter; one that is '
      'comes back as it was', () async {
    expect(example.toJson().keys, isNot(contains('countedBy')));
    // Chosen, and then the usual way again: the same list.
    final back = example
        .countingItem(border, alu.name, area)
        .countingItem(border, alu.name, metre);
    expect(jsonEncode(back.toJson()), jsonEncode(example.toJson()));

    final list = example
        .countingItem(border, alu.name, area)
        .countingItem(hardware, of(HardwareGroup.hinges), set)
        .copyWith(ratesBy: {'hardware.hinges@opening': 9});
    final store = PriceListStore();
    await store.save(list, by: WorkshopRole.owner);
    final kept = await PriceListStore().load();
    expect(kept.itemWays, list.itemWays);
    expect(kept.ratesBy, list.ratesBy);
    expect(kept.wayOf(border, pvc.name), metre);
    expect(kept.wayOf(border, alu.name), area);
    expect(CountingStyle.of(kept), isNull, reason: 'its own mix');
    // A ready way is for everything: what was its own is put with the rest.
    expect(kept.countingAs(CountingStyle.metre).itemWays, isEmpty);
    // A way that part cannot be counted is not read.
    final json = kept.toJson();
    json['countedBy'] = {'hardware.hinges': 'metre', 'nonsense.x': 'piece'};
    expect(PriceList.fromJson(json)!.itemWays, isEmpty);
  });

  test('a list where every single thing is in another price is refused', () {
    var list = example;
    for (final part in PricedPart.values) {
      for (final item in list.itemsOf(part)) {
        list = list.countingItem(
          part,
          item,
          part == PricedPart.whole ? CountedBy.notUsed : included,
        );
      }
    }
    expect(list.chargesNothing, isTrue);
    expect(
      list
          .countingItem(hardware, of(HardwareGroup.locks), piece)
          .chargesNothing,
      isFalse,
    );
  });

  group('the parts of a price, as the page lists them', () {
    test('every figure of the list belongs to one of them, whichever way '
        'each is counted', () {
      final lists = [
        example,
        for (final style in CountingStyle.values) example.countingAs(style),
        example
            .countingItem(border, alu.name, area)
            .countingItem(hardware, of(HardwareGroup.hinges), set)
            .countingItem(hardware, of(HardwareGroup.locks), once),
        example
            .counting(hardware, once)
            .countingItem(hardware, of(HardwareGroup.handles), piece),
      ];
      for (final list in lists) {
        final topics = PriceTopic.of(list);
        for (final f in RateField.of(list)) {
          final owners = [
            for (final t in topics)
              if (!t.isTogether(list) &&
                  t.everyField(list).any((g) => g.id == f.id))
                t.id,
          ];
          expect(owners, hasLength(1), reason: '${f.id}: $owners');
        }
      }
    });

    test('they are the ones a workshop names', () {
      expect(
        [
          for (final t in PriceTopic.of(PriceList.starter))
            t.labelIn(const EnglishWords()),
        ],
        [
          'uPVC',
          'Aluminium',
          'Panel',
          'Glass',
          'Hinges',
          'Handles',
          'Locks',
          'Other hardware',
          'One price for all hardware',
          'Sliding track and rollers',
          'Labour',
          'Installation',
          'The whole door or window',
        ],
      );
    });
  });
}
