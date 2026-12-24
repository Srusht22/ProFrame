import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:proframe/domain/geometry/polygon.dart';
import 'package:proframe/domain/model/design.dart';
import 'package:proframe/domain/model/design_geometry.dart';
import 'package:proframe/domain/model/infill.dart';
import 'package:proframe/domain/model/materials.dart';
import 'package:proframe/domain/pricing/counted_by.dart';
import 'package:proframe/domain/pricing/design_price_state.dart';
import 'package:proframe/domain/pricing/extra_charge.dart';
import 'package:proframe/domain/pricing/price_list.dart';
import 'package:proframe/domain/pricing/price_list_fields.dart';
import 'package:proframe/domain/pricing/price_result.dart';
import 'package:proframe/domain/pricing/pricing_access.dart';
import 'package:proframe/domain/pricing/profile_category.dart';
import 'package:proframe/domain/pricing/takeoff.dart';
import 'package:proframe/infrastructure/price_list_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'a_sliding_design_test.dart' as sliding;
import 'an_under_stair_design_test.dart' as stair;
import 'an_unknown_category_test.dart' show sloped;
import 'pricing_engine_test.dart'
    show
        door,
        engine,
        example,
        framedIn,
        given,
        glassCharged,
        glassOverPanel,
        lineOf,
        linesOf,
        screen,
        sold,
        totalOf,
        withProfile,
        zero;

// Since 1.7.0 a factory says how each part of the price is counted — PVC by
// the metre in one factory, by the square metre in another, panel the same
// way or not — and the application measures it that way from the design's
// own geometry, at a rate that belongs to that way of counting.

/// [list] with the figure kept under [id] for [way].
PriceList at(PriceList list, String id, CountedBy way, double rate) =>
    list.copyWith(ratesBy: {...list.ratesBy, RateIds.by(id, way): rate});

/// [d] with every pane of it clear or frosted glass left out of the way:
/// one pane, a white panel.
Design panelled(Design d) {
  var out = d;
  for (final part in Infill.partsOf(d)) {
    out = out.withElement(part.copyWith(finish: PanelColour.white.finish));
  }
  return given(out);
}

double round(Polygon p) => p.edges.fold(0, (s, e) => s + e.length);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('a list that says nothing counts as it always did', () {
    test('and is kept as it always was, to the letter', () {
      for (final list in [example, glassCharged, PriceList.starter]) {
        final json = list.toJson();
        expect(json.keys, isNot(contains('countedBy')));
        expect(json.keys, isNot(contains('ratesBy')));
        expect(CountingStyle.of(list), CountingStyle.parts);
        // Chosen away and back again is the same list, so no price already
        // calculated goes stale for having looked.
        final back = list
            .countingAs(CountingStyle.area)
            .countingAs(CountingStyle.parts);
        expect(jsonEncode(back.toJson()), jsonEncode(json));
      }
    });
  });

  group('each part by its own way', () {
    test('PVC and panel both by the metre, or both by the square metre, or '
        'each its own: the factory decides', () {
      final d = panelled(door());
      final fill = DesignGeometry.of(d).fillOf(Infill.partsOf(d).single);

      // Both by the metre.
      var list = at(
        example.counting(PricedPart.panel, CountedBy.metre),
        RateIds.panel(PanelColour.white),
        CountedBy.metre,
        5,
      );
      var panel = lineOf(d, list, PriceGroup.panel);
      expect(panel.unit, PriceUnit.metre);
      expect(panel.quantity, closeTo(round(fill) / 1000, 0.001));
      expect(panel.rate, 5);
      expect(lineOf(d, list, PriceGroup.normalProfile).unit, PriceUnit.metre);

      // Both by the square metre: the frame's by the whole design, 1 × 2 m.
      list = at(
        example
            .counting(PricedPart.borderLines, CountedBy.squareMetre)
            .copyWith(panelPerM2: {PanelColour.white: 30}),
        RateIds.profile(MaterialKind.upvc),
        CountedBy.squareMetre,
        40,
      );
      final frame = lineOf(d, list, PriceGroup.normalProfile);
      expect(frame.unit, PriceUnit.squareMetre);
      expect(frame.quantity, closeTo(2, 1e-6));
      expect(frame.amount, 80);
      expect(frame.label, 'uPVC — Frame and lines');
      panel = lineOf(d, list, PriceGroup.panel);
      expect(panel.quantity, closeTo(fill.area / 1e6, 1e-6));
    });

    test('by the piece, and one price for the design', () {
      final d = given(glassOverPanel(door()));
      var list = zero
          .counting(PricedPart.borderLines, CountedBy.piece)
          .counting(PricedPart.openingProfile, CountedBy.piece)
          .counting(PricedPart.panel, CountedBy.piece)
          .counting(PricedPart.glass, CountedBy.design)
          .counting(PricedPart.hardware, CountedBy.opening);
      list = at(
        list,
        RateIds.profile(MaterialKind.upvc),
        CountedBy.piece,
        10,
      );
      list = at(
        list,
        RateIds.opening(MaterialKind.upvc),
        CountedBy.piece,
        25,
      );
      list = at(
        list,
        RateIds.panel(PanelColour.white),
        CountedBy.piece,
        12,
      );
      list = at(list, RateIds.allGlass, CountedBy.design, 50);
      list = at(list, RateIds.allHardware, CountedBy.opening, 60);

      final lines = linesOf(d, list);
      Iterable<PriceLine> of(PriceGroup g) => lines.where((l) => l.group == g);
      // Four sides of the frame and the one line inside, said apart.
      expect(
        {
          for (final l in of(PriceGroup.normalProfile))
            l.part!.name: l.quantity,
        },
        {'border': 4, 'lines': 1},
      );
      expect(of(PriceGroup.openingProfile).single.amount, 25);
      expect(of(PriceGroup.panel).single.amount, 12);
      expect(of(PriceGroup.glass).single.amount, 50);
      expect(of(PriceGroup.hardware).single.amount, 60);
      expect(totalOf(d, list), 50 + 25 + 12 + 50 + 60);
    });

    test('hardware by the opening is one set an opening, and by the design '
        'one set', () {
      final d = screen();
      final list = zero.copyWith(
        ratesBy: {
          RateIds.by(RateIds.allHardware, CountedBy.opening): 60,
          RateIds.by(RateIds.allHardware, CountedBy.design): 100,
        },
      );
      expect(
        totalOf(d, list.counting(PricedPart.hardware, CountedBy.opening)),
        60 * d.openings.length,
      );
      expect(
        totalOf(d, list.counting(PricedPart.hardware, CountedBy.design)),
        100,
      );
    });

    test('an opening by its area is its own region, a raked one as the '
        'shape it is', () {
      final d = given(stair.built());
      final list = at(
        zero.counting(PricedPart.openingProfile, CountedBy.squareMetre),
        RateIds.opening(d.frame!.finish.material),
        CountedBy.squareMetre,
        100,
      );
      final region = d.outlineOf(d.openings.single)!;
      expect(
        lineOf(d, list, PriceGroup.openingProfile).quantity,
        closeTo(region.area / 1e6, 1e-6),
      );
      expect(region.area, lessThan(region.width * region.height));
    });
  });

  group('two kinds of profile in one design', () {
    // Aluminium, its frame System but for one side, which is Bend Shoulder.
    Design mixed() {
      final d = framedIn(
        panelled(door()),
        const Finish(colour: 0xFFFFFFFF, material: MaterialKind.aluminium),
      );
      final side = d.frameMembers.first;
      return d.copyWith(
        pricing: d.pricing.copyWith(
          profileCategory: ProfileCategory.systemAluminium,
          profileCategoryOf: {
            side.id: ProfileCategory.bendShoulderAluminium,
          },
        ),
      );
    }

    test('share the area by their lengths, and the shares are the whole', () {
      final d = mixed();
      var list = zero.counting(PricedPart.borderLines, CountedBy.squareMetre);
      for (final (c, rate) in [
        (ProfileCategory.systemAluminium, 50.0),
        (ProfileCategory.bendShoulderAluminium, 80.0),
      ]) {
        list = at(
          list,
          RateIds.profile(MaterialKind.aluminium, c),
          CountedBy.squareMetre,
          rate,
        );
      }
      final lines = linesOf(d, list)
          .where((l) => l.group == PriceGroup.normalProfile)
          .toList();
      expect(lines, hasLength(2));
      final t = PricingTakeoff.of(d);
      expect(
        lines.fold(0, (s, l) => s + (l.quantity * 1e6).round()),
        t.area.mm2,
      );
      final bend = d.frameMembers.first.run.length / t.normalProfile.mm;
      expect(lines.last.quantity, closeTo(t.area.value * bend, 1e-5));
      expect(lines.last.rate, 80);
    });

    test('one price for the design is by the profile most of the frame is '
        'in, charged once', () {
      final d = mixed();
      final list = at(
        zero.counting(PricedPart.borderLines, CountedBy.design),
        RateIds.profile(
          MaterialKind.aluminium,
          ProfileCategory.systemAluminium,
        ),
        CountedBy.design,
        300,
      );
      expect(totalOf(d, list), 300);
      expect(lineOf(d, list, PriceGroup.normalProfile).category, isNull);
    });
  });

  group('one price for the whole door or window', () {
    PriceList whole(CountingStyle style, double rate) => at(
      glassCharged.countingAs(style),
      RateIds.whole('door', MaterialKind.upvc),
      style.counts[PricedPart.whole]!,
      rate,
    );

    test('by the square metre: the outside of the frame, and everything '
        'else is said to be in it', () {
      final d = given(glassOverPanel(door()));
      final r = engine.price(d, whole(CountingStyle.wholeArea, 120));
      expect(r.isPriced, isTrue, reason: '${r.issues}');
      final line = r.lines.single;
      expect(line.group, PriceGroup.whole);
      expect(line.label, 'Door — uPVC');
      expect(line.quantity, closeTo(2, 1e-6));
      expect(r.total, 240);
      expect(r.included, {
        PricedPart.borderLines,
        PricedPart.openingProfile,
        PricedPart.panel,
        PricedPart.glass,
        PricedPart.hardware,
        PricedPart.labour,
      });
      expect(r.glassState, GlassState.included);
      // It is still measured, so the materials can still be read off it.
      expect(r.measurements.glassArea.value, greaterThan(0));
      expect(r.measurements.normalProfile.value, greaterThan(6));
    });

    test('for each, whatever its size', () {
      final list = whole(CountingStyle.wholeEach, 500);
      expect(totalOf(door(), list), 500);
      expect(totalOf(given(glassOverPanel(door())), list), 500);
    });

    test('a special colour is still added, its share off the whole price', () {
      const slate = 0xFF445566;
      final list = withProfile(
        whole(CountingStyle.wholeArea, 100),
        MaterialKind.upvc,
        colours: [sold('Slate', slate, ColourGrade.nonStandard, percent: 10)],
      );
      final d = framedIn(
        door(),
        const Finish(colour: slate, material: MaterialKind.upvc),
      );
      // Frame and opening are all in it: 10% of 200.
      expect(lineOf(d, list, PriceGroup.colour).amount, 20);
    });

    test('a sliding design’s track and rollers are in it too', () {
      final d = given(sliding.fourPanels());
      final list = at(
        glassCharged.countingAs(CountingStyle.wholeEach),
        RateIds.whole('sliding', d.frame!.finish.material),
        CountedBy.design,
        900,
      );
      expect(totalOf(d, list), 900);
      expect(
        engine.price(d, list).included,
        contains(PricedPart.sliding),
      );
    });

    test('an extra for what is in the whole price is said to be charged '
        'already', () {
      final lines = linesOf(door(), whole(CountingStyle.wholeEach, 500));
      expect(
        ExtraCharge.alreadyCalculated('Glass', ExtraCategory.material, lines),
        hasLength(1),
      );
      expect(
        ExtraCharge.alreadyCalculated('Crane', ExtraCategory.service, lines),
        isEmpty,
      );
    });
  });

  group('nothing is guessed', () {
    test('a rate never crosses to another way of counting', () {
      final d = panelled(door());
      final list = example.counting(
        PricedPart.borderLines,
        CountedBy.squareMetre,
      );
      final r = engine.price(d, list);
      expect(r.status, PriceStatus.notConfigured);
      expect(r.total, isNull);
      expect(
        '${r.issues}',
        contains('uPVC — Frame and lines (by square metre)'),
      );
      // The metre rate is still there for whoever changes back.
      expect(list.profiles[MaterialKind.upvc]!.normalPerMetre, 7);
    });

    test('a list that charges for nothing prices nothing, rather than '
        'giving it away', () {
      var list = glassCharged;
      for (final part in PricedPart.values.skip(1)) {
        list = list.counting(part, CountedBy.included);
      }
      expect(list.chargesNothing, isTrue);
      final r = engine.price(door(), list);
      expect(r.isPriced, isFalse);
      expect(
        list.counting(PricedPart.whole, CountedBy.design).chargesNothing,
        isFalse,
      );
    });

    test('only a way the part can be counted is read back', () {
      final json = example
          .counting(PricedPart.panel, CountedBy.metre)
          .toJson();
      (json['countedBy']! as Map<String, Object?>)
        ..['hardware'] = 'squareMetre'
        ..['chimney'] = 'metre';
      json['ratesBy'] = {'panel.white@metre': 5, 'panel.grey@metre': -1};
      final read = PriceList.fromJson(
        jsonDecode(jsonEncode(json)) as Map<String, Object?>,
      )!;
      expect(read.countedBy, {PricedPart.panel: CountedBy.metre});
      expect(read.ratesBy, {'panel.white@metre': 5});
    });
  });

  group('the figures the factory writes', () {
    test('every way of counting every part has figures of its own, and '
        'writing them back changes nothing', () {
      for (final style in CountingStyle.values) {
        final list = glassCharged.countingAs(style);
        var again = list;
        final fields = RateField.of(list);
        expect({for (final f in fields) f.id}, hasLength(fields.length));
        for (final f in fields) {
          again = f.write(again, f.read(again));
        }
        expect(jsonEncode(again.toJson()), jsonEncode(list.toJson()));
      }
      for (final part in PricedPart.values) {
        for (final way in part.ways) {
          final fields = RateField.of(glassCharged.counting(part, way));
          final own = fields.where((f) => f.id.endsWith('@${way.name}'));
          expect(
            own.isNotEmpty,
            way.charges && way != part.usual,
            reason: '$part $way',
          );
          for (final f in own) {
            expect(f.about, isNotNull, reason: f.id);
            expect(f.optional, isTrue);
          }
        }
      }
    });

    test('filled in, every style prices every kind of design', () {
      final designs = [
        door(),
        given(glassOverPanel(door())),
        screen(),
        given(sliding.fourPanels()),
        given(sloped()),
      ];
      for (final style in CountingStyle.values) {
        var list = glassCharged.countingAs(style);
        for (final f in RateField.of(list)) {
          if (f.read(list) == null) list = f.write(list, 10);
        }
        for (final d in designs) {
          final before = jsonEncode(d.toJson());
          expect(totalOf(d, list), greaterThan(0), reason: '$style ${d.kind}');
          expect(jsonEncode(d.toJson()), before);
        }
      }
    });
  });

  test('kept, read back, and a price kept against it: a price from another '
      'way of counting is out of date, and a kept one stays as it was', () async {
    final d = panelled(door());
    final list = at(
      example.counting(PricedPart.panel, CountedBy.piece),
      RateIds.panel(PanelColour.white),
      CountedBy.piece,
      45,
    );
    final store = PriceListStore();
    final kept = await store.save(list, by: WorkshopRole.owner);
    final read = await PriceListStore().load();
    expect(read.wayOf(PricedPart.panel), CountedBy.piece);
    expect(jsonEncode(read.toJson()), jsonEncode(kept.toJson()));

    final record = PriceRecord.calculate(d, example)!;
    expect(PriceInputs.of(d, example), record.inputs);
    expect(PriceInputs.of(d, read), isNot(record.inputs));
    final again = PriceResult.fromJson(
      jsonDecode(
            jsonEncode(
              engine
                  .price(d, glassCharged.countingAs(CountingStyle.wholeArea))
                  .toJson(),
            ),
          )
          as Map<String, Object?>,
    );
    expect(again.included, contains(PricedPart.panel));
    // Looking at the price list is anybody's; changing it is the owner's.
    expect(
      () => store.save(list, by: WorkshopRole.staff),
      throwsA(isA<Object>()),
    );
  });
}
