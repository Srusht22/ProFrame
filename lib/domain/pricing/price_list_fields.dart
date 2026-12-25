import '../model/elements.dart';
import '../model/materials.dart';
import '../text/names.dart';
import '../text/words.dart';
import 'counted_by.dart';
import 'price_list.dart';
import 'profile_category.dart';

/// One figure of the price list, as the owner edits it: what it is, in
/// what unit, how it is read from a list and how a list is written with a
/// new figure in it.
///
/// The price editor shows these and nothing else, so every figure the
/// engine reads can be set — a profile's metre by material (and, for
/// aluminium, by its profile category, System and Bend Shoulder), what a colour
/// the catalog does not name adds on it, glass, sealed units, panels, ironmongery, the
/// sliding track and its rollers, labour and installation — and nothing is
/// dropped from the list by being edited: each figure is written into the
/// list it came from, with every other figure as it was. The catalog's
/// named colours are the one part of the list edited as a whole colour at
/// a time (`ColourCatalog`), so they are not here.
class RateField {
  /// Stable across lists: `profile.upvc.normal`, `glass.sealed.clear`.
  final String id;

  /// The heading it is listed under: *Normal profile*, *Any other colour — uPVC*.
  final String section;

  /// What it is, under its heading: *uPVC*, *A metre*.
  final String label;

  /// What one of it is: `/ m`, `/ m²`, `each`, `%`.
  final String unit;

  /// Whether it may be left empty — that thing then has no price, and a
  /// design using it says so rather than being priced at nothing.
  final bool optional;

  /// Whether it is a count, not an amount.
  final bool whole;

  /// What the figures under its heading apply to, in words — shown once,
  /// under the heading. Null where nothing more needs saying.
  final String? about;

  /// Whether it is money: an amount in the list's currency, rather than a
  /// count or a percentage.
  bool get isMoney => !whole && unit != '%';

  final double? Function(PriceList list) read;
  final PriceList Function(PriceList list, double? value) write;

  const RateField({
    required this.id,
    required this.section,
    required this.label,
    required this.unit,
    required this.read,
    required this.write,
    this.optional = false,
    this.whole = false,
    this.about,
  });

  /// Why [value] cannot be this figure, or null where it can.
  String? problemWith(double? value, [Words w = const EnglishWords()]) {
    if (value == null) return optional ? null : w.rfNeeded;
    if (!value.isFinite || value < 0) return w.rfZeroOrMore;
    if (whole && value != value.roundToDouble()) return w.rfWhole;
    return null;
  }

  /// Every figure of [list], in the order the editor lists them.
  ///
  /// Its sections and labels are in [w]: they are how a figure is shown,
  /// never how it is kept, which is [id].
  /// A part the factory counts another way than usual has that way's own
  /// figures here ([RateIds.by]) in place of the usual ones, and a part
  /// inside another price has none; the figures not shown are kept as they
  /// are.
  static List<RateField> of(
    PriceList list, [
    Words w = const EnglishWords(),
  ]) => [
    ..._whole(list, w),
    // Every material's normal profile together, then every opening profile:
    // the two are read as a pair of columns, not one material at a time.
    for (final m in list.profiles.keys)
      ..._counted(list, w, PricedPart.borderLines, _normal(m, w), item: m.name),
    for (final m in list.profiles.keys)
      ..._counted(list, w, PricedPart.openingProfile, [
        _profile(m, w).last,
      ], item: m.name),
    for (final m in list.profiles.keys) ..._colours(list, m, w),
    ..._counted(list, w, PricedPart.glass, all: RateIds.allGlass, [
      ..._looks(
        w,
        w.rfGlassSingle,
        w.rfAboutGlassSingle,
        'glass.single',
        (l) => l.glassPerM2,
        (l, map) => l.copyWith(glassPerM2: map),
        read: (l) => l.customGlassPerM2,
        write: (l, v) => v == null
            ? l.copyWith(clearCustomGlass: true)
            : l.copyWith(customGlassPerM2: v),
      ),
      ..._looks(
        w,
        w.rfSealed,
        w.rfAboutSealed,
        'glass.sealed',
        (l) => l.sealedGlassPerM2,
        (l, map) => l.copyWith(sealedGlassPerM2: map),
        read: (l) => l.customSealedGlassPerM2,
        write: (l, v) => v == null
            ? l.copyWith(clearCustomSealedGlass: true)
            : l.copyWith(customSealedGlassPerM2: v),
      ),
    ]),
    ..._counted(list, w, PricedPart.panel, _panels(w), all: RateIds.allPanel),
    ..._hardware(list, w),
    if (list.wayOf(PricedPart.sliding).charges) ..._sliding(w),
    ..._installation(w),
    if (list.wayOf(PricedPart.labour).charges)
      for (final MapEntry(key: name, value: rate) in list.categories.entries)
        ..._labour(name, rate.label, w, _productIn(name, rate, w)),
  ];

  static List<RateField> _panels(Words w) => [
    for (final c in PanelColour.values)
      RateField(
        id: 'panel.${c.name}',
        section: w.rfPanel,
        about: w.rfAboutPanel,
        label: c.labelIn(w),
        unit: '/ m²',
        optional: true,
        read: (l) => l.panelPerM2[c],
        write: (l, v) => l.copyWith(panelPerM2: _put(l.panelPerM2, c, v)),
      ),
    RateField(
      id: 'panel.custom',
      section: w.rfPanel,
      about: w.rfAboutPanel,
      label: w.rfAnyOtherColour,
      unit: '/ m²',
      optional: true,
      read: (l) => l.customPanelPerM2,
      write: (l, v) => v == null
          ? l.copyWith(clearCustomPanel: true)
          : l.copyWith(customPanelPerM2: v),
    ),
  ];

  /// The hardware: each piece at its own price, one price for a kind where
  /// the factory counts that kind so, and the one price for all of it where
  /// some are in that.
  static List<RateField> _hardware(PriceList list, Words w) {
    const part = PricedPart.hardware;
    bool isTogether(HardwareGroup g) =>
        list.hardwareTogether && list.ownWayOf(part, g.name) == null;
    return [
      if (HardwareGroup.values.any(isTogether))
        _by(
          RateIds.allHardware,
          list.wayOf(part),
          section: part.labelIn(w),
          about: part.aboutIn(w, list.wayOf(part)),
          label: w.cbAll,
          w: w,
        ),
      for (final g in HardwareGroup.values)
        if (!isTogether(g))
          if (list.wayOf(part, g.name) case final way
              when way == CountedBy.opening || way == CountedBy.design)
            _by(
              RateIds.hardware(g),
              way,
              section: w.rfHardware,
              about: w.rfAboutHardware,
              label: g.labelIn(w),
              w: w,
            ),
      for (final k in HardwareKind.values)
        if (HardwareGroup.of(k) case final g
            when !isTogether(g) && list.wayOf(part, g.name) == CountedBy.piece)
          RateField(
            id: 'hardware.${k.name}',
            section: w.rfHardware,
            about: w.rfAboutHardware,
            label: k.labelIn(w),
            unit: w.rfUnitEach,
            optional: true,
            read: (l) => l.hardwareEach[k],
            write: (l, v) =>
                l.copyWith(hardwareEach: _put(l.hardwareEach, k, v)),
          ),
    ];
  }

  static List<RateField> _sliding(Words w) => [
    RateField(
      id: 'sliding.track',
      section: w.rfSliding,
      about: w.rfAboutSliding,
      label: w.rfTrack,
      unit: '/ m',
      read: (l) => l.trackPerMetre,
      write: (l, v) => l.copyWith(trackPerMetre: v),
    ),
    RateField(
      id: 'sliding.roller',
      section: w.rfSliding,
      about: w.rfAboutSliding,
      label: w.rfRoller,
      unit: w.rfUnitEach,
      read: (l) => l.rollerEach,
      write: (l, v) => l.copyWith(rollerEach: v),
    ),
    RateField(
      id: 'sliding.rollersPerPanel',
      section: w.rfSliding,
      about: w.rfAboutSliding,
      label: w.rfRollersPerPanel,
      unit: w.rfUnitRollers,
      whole: true,
      read: (l) => l.rollersPerSlidingPanel.toDouble(),
      write: (l, v) => l.copyWith(rollersPerSlidingPanel: v?.round()),
    ),
  ];

  static List<RateField> _installation(Words w) => [
    RateField(
      id: 'installation.fixed',
      section: w.rfInstallation,
      about: w.rfAboutInstallation,
      label: w.rfEachDesign,
      unit: w.rfUnitFixed,
      read: (l) => l.installation.fixed,
      write: (l, v) => l.copyWith(
        installation: InstallationRate(
          fixed: v ?? 0,
          perSquareMetre: l.installation.perSquareMetre,
        ),
      ),
    ),
    RateField(
      id: 'installation.area',
      section: w.rfInstallation,
      about: w.rfAboutInstallation,
      label: w.rfByArea,
      unit: '/ m²',
      read: (l) => l.installation.perSquareMetre,
      write: (l, v) => l.copyWith(
        installation: InstallationRate(
          fixed: l.installation.fixed,
          perSquareMetre: v ?? 0,
        ),
      ),
    ),
  ];

  static String _productIn(String name, CategoryRate rate, Words w) =>
      DesignKind.values.where((k) => k.name == name).firstOrNull?.labelIn(w) ??
      rate.label;

  /// One price for the whole product, where the factory has one: a figure
  /// for each category in each profile it is framed in.
  static List<RateField> _whole(PriceList list, Words w) {
    final way = list.wayOf(PricedPart.whole);
    if (!way.charges) return const [];
    return [
      for (final MapEntry(key: name, value: rate) in list.categories.entries)
        for (final m in list.profiles.keys)
          for (final c
              in ProfileCategory.divides(m)
                  ? ProfileCategory.of(m)
                  : const [null])
            _by(
              RateIds.whole(name, m, c),
              way,
              section: PricedPart.whole.labelIn(w),
              about: PricedPart.whole.aboutIn(w, way),
              label: w.cbInWhole(
                _productIn(name, rate, w),
                c == null ? m.labelIn(w) : c.labelIn(w),
              ),
              w: w,
            ),
    ];
  }

  /// [usual], the figures of [part] counted the usual way, or the figures
  /// of the way [list] counts it: the same things, each with a rate of its
  /// own for that way — or one figure, [all], for a part charged once.
  static List<RateField> _counted(
    PriceList list,
    Words w,
    PricedPart part,
    List<RateField> usual, {
    String? all,
    String? item,
  }) {
    final way = list.wayOf(part, item);
    if (way == part.usual) return usual;
    if (!way.charges || usual.isEmpty) return const [];
    final about = part.aboutIn(w, way);
    final once = way == CountedBy.design || way == CountedBy.opening;
    if (all != null && once) {
      return [
        _by(
          all,
          way,
          section: part.labelIn(w),
          about: about,
          label: w.cbAll,
          w: w,
        ),
      ];
    }
    return [
      for (final f in usual)
        _by(f.id, way, section: f.section, about: about, label: f.label, w: w),
    ];
  }

  /// The figure kept under [id] for [way]. Always optional: a way of
  /// counting just chosen has no figures yet, and a design that needs one
  /// says so rather than being priced at another way's.
  static RateField _by(
    String id,
    CountedBy way, {
    required String section,
    required String? about,
    required String label,
    required Words w,
  }) {
    final key = RateIds.by(id, way);
    return RateField(
      id: key,
      section: section,
      about: about,
      label: label,
      unit: switch (way) {
        CountedBy.metre => '/ m',
        CountedBy.squareMetre => '/ m²',
        _ => w.rfUnitEach,
      },
      optional: true,
      read: (l) => l.ratesBy[key],
      write: (l, v) => l.copyWith(ratesBy: _put(l.ratesBy, key, v)),
    );
  }

  /// A metre of [m]'s border and lines: one figure, or — for a material
  /// sold by profile category — one figure a category, each its own and
  /// optional, a category left empty being one that is not priced.
  static List<RateField> _normal(MaterialKind m, Words w) => [
    if (!ProfileCategory.divides(m))
      _profile(m, w).first
    else
      for (final c in ProfileCategory.of(m))
        RateField(
          id: 'profile.${m.name}.${c.name}',
          section: w.rfBorderLines,
          about: w.rfAboutBorderLines,
          label: c.labelIn(w),
          unit: '/ m',
          optional: true,
          read: (l) => l.profiles[m]?.categories[c],
          write: (l, v) {
            final was = l.profiles[m];
            if (was == null) return l;
            final rates = Map<ProfileCategory, double>.of(was.categories);
            if (v == null) {
              rates.remove(c);
            } else {
              rates[c] = v;
            }
            return l.copyWith(
              profiles: {
                ...l.profiles,
                m: was.copyWith(categories: rates),
              },
            );
          },
        ),
  ];

  static List<RateField> _profile(MaterialKind m, Words w) => [
    RateField(
      id: 'profile.${m.name}.normal',
      section: w.rfBorderLines,
      about: w.rfAboutBorderLines,
      label: m.labelIn(w),
      unit: '/ m',
      read: (l) => l.profiles[m]?.normalPerMetre,
      write: (l, v) => _withProfile(l, m, normal: v),
    ),
    RateField(
      id: 'profile.${m.name}.opening',
      section: w.rfOpeningProfile,
      about: w.rfAboutOpening,
      label: m.labelIn(w),
      unit: '/ m',
      read: (l) => l.profiles[m]?.openingPerMetre,
      write: (l, v) => _withProfile(l, m, opening: v),
    ),
  ];

  /// What a colour the catalog does not name adds on [m]'s profile — a
  /// metre, and a share of the profile's price. The catalog's own colours
  /// are edited as colours (`ColourCatalog`), each change a version of the
  /// list, so their rates are not fields here.
  static List<RateField> _colours(PriceList list, MaterialKind m, Words w) {
    final section = w.rfAnyOtherColourOf(m.labelIn(w));
    return [
      RateField(
        id: 'colour.${m.name}.special.metre',
        section: section,
        about: w.rfAboutColour,
        label: w.rfAMetre,
        unit: '/ m',
        read: (l) => l.profiles[m]?.special.perMetre,
        write: (l, v) => _withSpecial(l, m, perMetre: v ?? 0),
      ),
      RateField(
        id: 'colour.${m.name}.special.percent',
        section: section,
        about: w.rfAboutColour,
        label: w.rfOnProfile,
        unit: '%',
        read: (l) => l.profiles[m]?.special.percent,
        write: (l, v) => _withSpecial(l, m, percent: v ?? 0),
      ),
    ];
  }

  static List<RateField> _looks(
    Words w,
    String section,
    String about,
    String id,
    Map<GlassLook, double> Function(PriceList) map,
    PriceList Function(PriceList, Map<GlassLook, double>) put, {
    required double? Function(PriceList) read,
    required PriceList Function(PriceList, double?) write,
  }) => [
    for (final look in GlassLook.values)
      RateField(
        id: '$id.${look.name}',
        section: section,
        about: about,
        label: look.labelIn(w),
        unit: '/ m²',
        optional: true,
        read: (l) => map(l)[look],
        write: (l, v) => put(l, _put(map(l), look, v)),
      ),
    RateField(
      id: '$id.custom',
      section: section,
      about: about,
      label: w.rfAnyOtherColour,
      unit: '/ m²',
      optional: true,
      read: read,
      write: write,
    ),
  ];

  static List<RateField> _labour(
    String category,
    String label,
    Words w,
    String shown,
  ) {
    LabourRate of(PriceList l) =>
        l.categories[category]?.labour ?? const LabourRate();
    PriceList put(PriceList l, LabourRate labour) => l.copyWith(
      categories: {
        ...l.categories,
        category: CategoryRate(l.categories[category]?.label ?? label, labour),
      },
    );
    final section = w.rfLabourOf(shown);
    return [
      RateField(
        id: 'labour.$category.fixed',
        section: section,
        about: w.rfAboutLabour,
        label: w.rfEachDesign,
        unit: w.rfUnitFixed,
        read: (l) => of(l).fixed,
        write: (l, v) => put(
          l,
          LabourRate(
            fixed: v ?? 0,
            perSquareMetre: of(l).perSquareMetre,
            percent: of(l).percent,
          ),
        ),
      ),
      RateField(
        id: 'labour.$category.area',
        section: section,
        about: w.rfAboutLabour,
        label: w.rfByArea,
        unit: '/ m²',
        read: (l) => of(l).perSquareMetre,
        write: (l, v) => put(
          l,
          LabourRate(
            fixed: of(l).fixed,
            perSquareMetre: v ?? 0,
            percent: of(l).percent,
          ),
        ),
      ),
      RateField(
        id: 'labour.$category.percent',
        section: section,
        about: w.rfAboutLabour,
        label: w.rfOnMaterials,
        unit: '%',
        read: (l) => of(l).percent,
        write: (l, v) => put(
          l,
          LabourRate(
            fixed: of(l).fixed,
            perSquareMetre: of(l).perSquareMetre,
            percent: v ?? 0,
          ),
        ),
      ),
    ];
  }

  /// [map] with [key] at [value], or without it where [value] is null.
  static Map<K, double> _put<K>(Map<K, double> map, K key, double? value) {
    final out = Map<K, double>.of(map);
    if (value == null) {
      out.remove(key);
    } else {
      out[key] = value;
    }
    return out;
  }

  static PriceList _withProfile(
    PriceList l,
    MaterialKind m, {
    double? normal,
    double? opening,
  }) {
    final was = l.profiles[m];
    if (was == null) return l;
    return l.copyWith(
      profiles: {
        ...l.profiles,
        m: was.copyWith(normalPerMetre: normal, openingPerMetre: opening),
      },
    );
  }

  static PriceList _withSpecial(
    PriceList l,
    MaterialKind m, {
    double? perMetre,
    double? percent,
  }) {
    final was = l.profiles[m];
    if (was == null) return l;
    return l.copyWith(
      profiles: {
        ...l.profiles,
        m: was.copyWith(
          special: ColourSurcharge(
            perMetre: perMetre ?? was.special.perMetre,
            percent: percent ?? was.special.percent,
          ),
        ),
      },
    );
  }
}
