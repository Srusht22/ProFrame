import '../model/elements.dart';
import '../model/materials.dart';
import '../text/names.dart';
import '../text/words.dart';
import 'price_list.dart';
import 'profile_category.dart';

/// How a part of the price is counted — the factory's own choice.
///
/// No two factories price alike: one sells PVC by the metre and panel by
/// the square metre, another both by the metre, a third one price for a
/// square metre of the whole window. So the price list says, part by part,
/// what is counted ([PriceList.countedBy]), and the engine measures it from
/// the same canonical geometry whichever it is.
enum CountedBy {
  metre,
  squareMetre,
  piece,

  /// Hardware: one set for each opening.
  opening,

  /// One fixed price for a design that has the part.
  design,

  /// By the part's own rates — the sliding track and its rollers, and
  /// labour, which each have a mix of their own.
  own,

  /// Not charged by itself: it is inside another price.
  included,

  /// The whole product has no price of its own.
  notUsed;

  String get label => labelIn(const EnglishWords());

  String labelIn(Words w) => switch (this) {
    metre => w.cbMetre,
    squareMetre => w.cbSquareMetre,
    piece => w.cbPiece,
    opening => w.cbOpening,
    design => w.cbDesign,
    own => w.cbOwn,
    included => w.cbIncluded,
    notUsed => w.cbNotUsed,
  };

  /// Whether anything is charged for a part counted so.
  bool get charges => this != included && this != notUsed;
}

/// A part of the price the factory chooses the counting of.
enum PricedPart {
  /// The whole door or window at one price, everything in it.
  whole(CountedBy.notUsed, [
    CountedBy.notUsed,
    CountedBy.squareMetre,
    CountedBy.design,
  ]),

  /// The frame's border and every line inside the design.
  borderLines(CountedBy.metre, [
    CountedBy.metre,
    CountedBy.squareMetre,
    CountedBy.piece,
    CountedBy.design,
    CountedBy.included,
  ]),
  openingProfile(CountedBy.metre, [
    CountedBy.metre,
    CountedBy.squareMetre,
    CountedBy.piece,
    CountedBy.design,
    CountedBy.included,
  ]),
  panel(CountedBy.squareMetre, [
    CountedBy.squareMetre,
    CountedBy.metre,
    CountedBy.piece,
    CountedBy.design,
    CountedBy.included,
  ]),
  glass(CountedBy.squareMetre, [
    CountedBy.squareMetre,
    CountedBy.metre,
    CountedBy.piece,
    CountedBy.design,
    CountedBy.included,
  ]),
  hardware(CountedBy.piece, [
    CountedBy.piece,
    CountedBy.opening,
    CountedBy.design,
    CountedBy.included,
  ]),
  sliding(CountedBy.own, [CountedBy.own, CountedBy.included]),
  labour(CountedBy.own, [CountedBy.own, CountedBy.included]);

  const PricedPart(this.usual, this.ways);

  /// How it is counted until the factory says otherwise — as every list
  /// kept before the choice existed counts it.
  final CountedBy usual;

  /// The ways it can be counted. The editor offers these and a list can
  /// hold no other.
  final List<CountedBy> ways;

  String labelIn(Words w) => switch (this) {
    whole => w.cpWhole,
    borderLines => w.cpBorder,
    openingProfile => w.cpOpening,
    panel => w.cpPanel,
    glass => w.cpGlass,
    hardware => w.cpHardware,
    sliding => w.cpSliding,
    labour => w.cpLabour,
  };

  /// What one figure of this part counts, said under its heading, where it
  /// is counted [way] rather than as [usual].
  String? aboutIn(Words w, CountedBy way) => switch ((this, way)) {
    (whole, CountedBy.squareMetre) => w.cbAboutWholeArea,
    (whole, CountedBy.design) => w.cbAboutWholeDesign,
    (borderLines, CountedBy.squareMetre) => w.cbAboutBorderArea,
    (borderLines, CountedBy.piece) => w.cbAboutBorderPiece,
    (borderLines, CountedBy.design) => w.cbAboutBorderDesign,
    (openingProfile, CountedBy.squareMetre) => w.cbAboutOpeningArea,
    // Round each part that opens, as usual: nothing more to say.
    (openingProfile, CountedBy.metre) => null,
    (openingProfile, CountedBy.piece) => w.cbAboutOpeningPiece,
    (borderLines, CountedBy.metre) => null,
    (hardware, CountedBy.opening) => w.cbAboutSet,
    (hardware, CountedBy.piece) => null,
    (_, CountedBy.metre) => w.cbAboutRound,
    (_, CountedBy.piece) => w.cbAboutPieces,
    (_, CountedBy.design) => w.cbAboutDesign,
    _ => null,
  };

  /// What [item] of it is called — a material's profile, a kind of hardware
  /// — or null where this version does not know it.
  String? itemLabelIn(Words w, String item) {
    final material = MaterialKind.values
        .where((m) => m.name == item)
        .firstOrNull
        ?.labelIn(w);
    return switch (this) {
      borderLines => material == null ? null : w.lineProfileAll(material),
      openingProfile =>
        material == null ? null : w.lineOpeningProfile(material),
      hardware => HardwareGroup.byName(item)?.labelIn(w),
      _ => null,
    };
  }

  /// What counting it [way] measures, said to somebody choosing — for every
  /// way it can be counted, the usual one too.
  String explainIn(Words w, CountedBy way) =>
      aboutIn(w, way) ??
      switch ((this, way)) {
        (_, CountedBy.included) => w.cbAboutIncluded,
        (_, CountedBy.notUsed) => w.cbAboutNotUsed,
        (borderLines, _) => w.cbAboutBorderMetre,
        (openingProfile, _) => w.cbAboutOpeningMetre,
        (panel || glass, _) => w.cbAboutCutArea,
        (hardware, _) => w.cbAboutEachPiece,
        (sliding, _) => w.rfAboutSliding,
        (labour, _) => w.rfAboutLabour,
        (whole, _) => w.cbAboutNotUsed,
      };

  static PricedPart? byName(Object? name) =>
      values.where((p) => p.name == name).firstOrNull;

  /// The way of counting kept as [name], where this part can be counted so.
  CountedBy? wayNamed(Object? name) =>
      ways.where((c) => c.name == name).firstOrNull;
}

/// The hardware a factory prices apart: hinges one way, handles another.
enum HardwareGroup {
  hinges,
  handles,
  locks,
  other;

  static HardwareGroup of(HardwareKind kind) => kind.isHandle
      ? handles
      : switch (kind) {
          HardwareKind.hinge => hinges,
          HardwareKind.lock => locks,
          _ => other,
        };

  /// The pieces in it.
  List<HardwareKind> get kinds => [
    for (final k in HardwareKind.values)
      if (of(k) == this) k,
  ];

  String labelIn(Words w) => switch (this) {
    hinges => w.hgHinges,
    handles => w.hgHandles,
    locks => w.hgLocks,
    other => w.hgOther,
  };

  static HardwareGroup? byName(Object? name) =>
      values.where((g) => g.name == name).firstOrNull;
}

/// The names the list's rates are kept and edited under.
///
/// **A rate belongs to a way of counting.** 7 a metre is not 7 a square
/// metre, so changing how a part is counted never carries its figure over:
/// each way has a rate of its own, empty until the factory writes one, and
/// changing back finds the old one where it was.
abstract final class RateIds {
  /// Border and lines in [m], in [category] where the material has them.
  static String profile(MaterialKind m, [ProfileCategory? category]) =>
      'profile.${m.name}.${category?.name ?? 'normal'}';

  static String opening(MaterialKind m) => 'profile.${m.name}.opening';

  static String panel(PanelColour? colour) =>
      'panel.${colour?.name ?? 'custom'}';

  static String glass(GlassLook? look, {required bool sealed}) =>
      'glass.${sealed ? 'sealed' : 'single'}.${look?.name ?? 'custom'}';

  /// All of one kind of hardware at one price.
  static String hardware(HardwareGroup group) => 'hardware.${group.name}';

  static const allPanel = 'panel.all';
  static const allGlass = 'glass.all';
  static const allHardware = 'hardware.all';

  /// A whole [product] — a design's category by name — framed in [m].
  static String whole(
    String product,
    MaterialKind m, [
    ProfileCategory? category,
  ]) =>
      'whole.$product.${m.name}${category == null ? '' : '.${category.name}'}';

  /// [id] counted [way]: where a rate that is not the usual one is kept.
  static String by(String id, CountedBy way) => '$id@${way.name}';
}

/// A ready way for a factory to count, chosen first and then changed part
/// by part. It sets how things are counted and never a price.
enum CountingStyle {
  /// Each part by its own measure: how the list has always counted.
  parts({}),
  area({
    PricedPart.borderLines: CountedBy.squareMetre,
    PricedPart.openingProfile: CountedBy.squareMetre,
  }),
  metre({PricedPart.panel: CountedBy.metre, PricedPart.glass: CountedBy.metre}),
  wholeArea({PricedPart.whole: CountedBy.squareMetre, ..._allIncluded}),
  wholeEach({PricedPart.whole: CountedBy.design, ..._allIncluded});

  const CountingStyle(this.counts);

  /// The parts it counts another way than usual.
  final Map<PricedPart, CountedBy> counts;

  static const _allIncluded = {
    PricedPart.borderLines: CountedBy.included,
    PricedPart.openingProfile: CountedBy.included,
    PricedPart.panel: CountedBy.included,
    PricedPart.glass: CountedBy.included,
    PricedPart.hardware: CountedBy.included,
    PricedPart.sliding: CountedBy.included,
    PricedPart.labour: CountedBy.included,
  };

  /// The ready style [list] counts by, or null where it is a mix of the
  /// factory's own.
  static CountingStyle? of(PriceList list) => values
      .where(
        (s) =>
            // Something counted its own way is no ready style.
            list.itemWays.isEmpty &&
            PricedPart.values.every(
              (p) => list.wayOf(p) == (s.counts[p] ?? p.usual),
            ),
      )
      .firstOrNull;

  String labelIn(Words w) => switch (this) {
    parts => w.csParts,
    area => w.csArea,
    metre => w.csMetre,
    wholeArea => w.csWholeArea,
    wholeEach => w.csWholeEach,
  };

  String aboutIn(Words w) => switch (this) {
    parts => w.csPartsAbout,
    area => w.csAreaAbout,
    metre => w.csMetreAbout,
    wholeArea => w.csWholeAreaAbout,
    wholeEach => w.csWholeEachAbout,
  };
}
