import '../model/materials.dart';
import '../text/names.dart';
import '../text/words.dart';
import 'counted_by.dart';
import 'price_list.dart';
import 'price_list_fields.dart';

/// What kind of thing a [PriceTopic] is.
enum PriceTopicKind {
  /// A material's profile: PVC, aluminium.
  material,
  panel,
  glass,

  /// One kind of hardware: hinges, handles, locks, the rest.
  hardware,

  /// One price for all of the hardware together.
  allHardware,
  sliding,
  labour,
  installation,

  /// One price for the whole door or window.
  whole,
}

/// One thing the factory prices, as somebody at a workshop names it — PVC,
/// aluminium, panel, glass, hinges, handles — with everything about its
/// price in one place: how it is counted, and what one of it costs.
///
/// It holds nothing of its own. How it is counted is the price list's
/// ([PriceList.wayOf]) and its prices are the list's own figures
/// ([RateField]), the very ones the factory's whole price list shows, so
/// the two can never say different things.
class PriceTopic {
  final PriceTopicKind kind;

  /// Which material, or which kind of hardware, by its name.
  final String? item;

  const PriceTopic(this.kind, [this.item]);

  /// Everything [list] prices, in the order it is read.
  static List<PriceTopic> of(PriceList list) => [
    for (final m in list.profiles.keys)
      PriceTopic(PriceTopicKind.material, m.name),
    const PriceTopic(PriceTopicKind.panel),
    const PriceTopic(PriceTopicKind.glass),
    for (final g in HardwareGroup.values)
      PriceTopic(PriceTopicKind.hardware, g.name),
    const PriceTopic(PriceTopicKind.allHardware),
    const PriceTopic(PriceTopicKind.sliding),
    const PriceTopic(PriceTopicKind.labour),
    const PriceTopic(PriceTopicKind.installation),
    const PriceTopic(PriceTopicKind.whole),
  ];

  String get id => item == null ? kind.name : '${kind.name}.$item';

  String labelIn(Words w) => switch (kind) {
    PriceTopicKind.material =>
      MaterialKind.values
              .where((m) => m.name == item)
              .firstOrNull
              ?.labelIn(w) ??
          item!,
    PriceTopicKind.hardware => HardwareGroup.byName(item)!.labelIn(w),
    PriceTopicKind.panel => w.cpPanel,
    PriceTopicKind.glass => w.cpGlass,
    PriceTopicKind.allHardware => w.cpAllHardware,
    PriceTopicKind.sliding => w.cpSliding,
    PriceTopicKind.labour => w.cpLabour,
    PriceTopicKind.installation => w.rfInstallation,
    PriceTopicKind.whole => w.cpWhole,
  };

  /// What of it is counted, each its own way. A material is two: its frame
  /// and lines, and its opening profile. Installation is not counted: it is
  /// its figures, charged where a design asks for it.
  List<PricedPart> get parts => switch (kind) {
    PriceTopicKind.material => const [
      PricedPart.borderLines,
      PricedPart.openingProfile,
    ],
    PriceTopicKind.hardware ||
    PriceTopicKind.allHardware => const [PricedPart.hardware],
    PriceTopicKind.panel => const [PricedPart.panel],
    PriceTopicKind.glass => const [PricedPart.glass],
    PriceTopicKind.sliding => const [PricedPart.sliding],
    PriceTopicKind.labour => const [PricedPart.labour],
    PriceTopicKind.whole => const [PricedPart.whole],
    PriceTopicKind.installation => const [],
  };

  /// Whether this kind of hardware is in the one price for all of it.
  bool isTogether(PriceList list) =>
      kind == PriceTopicKind.hardware &&
      list.hardwareTogether &&
      list.ownWayOf(PricedPart.hardware, item) == null;

  CountedBy wayOf(PriceList list, PricedPart part) => list.wayOf(part, item);

  /// [list] with [part] of this counted [way]; null, for a kind of
  /// hardware, puts it back in the one price for all of it.
  PriceList counting(PriceList list, PricedPart part, CountedBy? way) =>
      list.countingItem(part, item, way);

  /// What [way] is called for this: hardware has each kind by itself where
  /// one kind has each piece.
  String wayLabelIn(Words w, CountedBy way) =>
      kind == PriceTopicKind.allHardware && way == CountedBy.piece
      ? w.cbEachKind
      : way.labelIn(w);

  /// What counting [part] of this [way] measures, in words.
  String explainIn(Words w, PricedPart part, CountedBy way) =>
      switch ((kind, way)) {
        (PriceTopicKind.allHardware, CountedBy.piece) => w.cbAboutEachKind,
        (PriceTopicKind.hardware, CountedBy.opening) => w.cbAboutGroupSet,
        _ => part.explainIn(w, way),
      };

  /// The figures of [part] of this, in the way it is counted now — or,
  /// where [part] is null, the figures that go with no way of counting: a
  /// colour's, installation's.
  List<RateField> fieldsOf(
    PriceList list,
    PricedPart? part, [
    Words w = const EnglishWords(),
  ]) => [
    for (final f in RateField.of(list, w))
      if (_isOf(list, part, f.id.split('@').first)) f,
  ];

  /// Every figure of this, in the way it is counted now.
  List<RateField> everyField(
    PriceList list, [
    Words w = const EnglishWords(),
  ]) => [
    for (final part in parts) ...fieldsOf(list, part, w),
    ...fieldsOf(list, null, w),
  ];

  bool _isOf(PriceList list, PricedPart? part, String id) => switch (kind) {
    PriceTopicKind.material => switch (part) {
      PricedPart.openingProfile => id == 'profile.$item.opening',
      PricedPart.borderLines =>
        id.startsWith('profile.$item.') && !id.endsWith('.opening'),
      _ => id.startsWith('colour.$item.'),
    },
    PriceTopicKind.hardware when part != null =>
      isTogether(list)
          ? id == RateIds.allHardware
          : id == 'hardware.$item' ||
                HardwareGroup.byName(item)!.kinds
                    .any((k) => id == 'hardware.${k.name}'),
    PriceTopicKind.allHardware when part != null => id == RateIds.allHardware,
    PriceTopicKind.panel when part != null => id.startsWith('panel.'),
    PriceTopicKind.glass when part != null => id.startsWith('glass.'),
    PriceTopicKind.sliding when part != null => id.startsWith('sliding.'),
    PriceTopicKind.labour when part != null => id.startsWith('labour.'),
    PriceTopicKind.whole when part != null => id.startsWith('whole.'),
    PriceTopicKind.installation => id.startsWith('installation.'),
    _ => false,
  };

  /// Whether [part] is charged for and has no price at all yet, so a design
  /// with it cannot be priced.
  bool lacksPrice(PriceList list, PricedPart part) {
    if (kind == PriceTopicKind.glass && !list.chargesGlass) return false;
    if (!wayOf(list, part).charges) return false;
    final fields = fieldsOf(list, part);
    return fields.isNotEmpty && fields.every((f) => f.read(list) == null);
  }

  /// How many [way] counts in the example shown while a price is written:
  /// a frame of 1 × 2 m is 6 m round and 2 m², with four sides, a leaf hangs
  /// on three hinges, and two parts open. Only ever an example, and said to
  /// be one.
  int exampleOf(PricedPart part, CountedBy way) => switch (way) {
    CountedBy.metre => 6,
    CountedBy.squareMetre => 2,
    CountedBy.opening => 2,
    CountedBy.piece when part == PricedPart.borderLines => 4,
    CountedBy.piece when item == HardwareGroup.hinges.name => 3,
    _ => 1,
  };

  @override
  bool operator ==(Object other) => other is PriceTopic && other.id == id;

  @override
  int get hashCode => id.hashCode;
}
