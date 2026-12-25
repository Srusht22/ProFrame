import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/pricing/counted_by.dart';
import '../../domain/pricing/price_list.dart';
import '../../domain/pricing/price_list_fields.dart';
import '../../domain/pricing/price_topic.dart';
import '../../domain/pricing/pricing_access.dart';
import '../inspector/price_panel.dart' show PricePanel;
import '../l10n/errors.dart';
import '../l10n/l10n.dart';
import '../state/access.dart';
import '../state/pricing.dart';
import '../theme/app_theme.dart';
import 'accounts/account_ui.dart' show OwnerOnly;
import 'app_menu.dart';
import 'factory_counting.dart';
import 'factory_prices_screen.dart';
import 'rate_field_row.dart';

/// How prices are calculated: every part of a price — PVC, aluminium,
/// panel, glass, hinges, handles, locks — with how the factory counts it
/// and what it costs, a tap from being changed ([PriceTopicScreen]).
///
/// Everybody can read it; only whoever holds `pricing.edit` changes it, and
/// the store refuses anybody else. It changes the one price list the engine
/// reads (`PriceList`) and holds nothing of its own.
class PriceRulesScreen extends ConsumerWidget {
  const PriceRulesScreen({super.key});

  static const nowKey = ValueKey('price-rules-now');
  static const readyKey = ValueKey('price-rules-ready');
  static const applyKey = ValueKey('price-rules-apply');
  static ValueKey<String> styleKey(CountingStyle style) =>
      ValueKey('counting-style-${style.name}');
  static ValueKey<String> topicKey(PriceTopic topic) =>
      ValueKey('price-topic-${topic.id}');
  static ValueKey<String> priceKey(PriceTopic topic) =>
      ValueKey('price-topic-price-${topic.id}');

  static IconData iconOf(PriceTopic topic) => switch (topic.kind) {
    PriceTopicKind.material => Icons.border_outer,
    PriceTopicKind.panel => Icons.crop_square,
    PriceTopicKind.glass => Icons.window_outlined,
    PriceTopicKind.hardware => switch (HardwareGroup.byName(topic.item)) {
      HardwareGroup.hinges => Icons.vertical_split_outlined,
      HardwareGroup.handles => Icons.sensor_door_outlined,
      HardwareGroup.locks => Icons.lock_outline,
      _ => Icons.hardware_outlined,
    },
    PriceTopicKind.allHardware => Icons.inventory_2_outlined,
    PriceTopicKind.sliding => Icons.swap_horiz,
    PriceTopicKind.labour => Icons.handyman_outlined,
    PriceTopicKind.installation => Icons.home_repair_service_outlined,
    PriceTopicKind.whole => Icons.door_front_door_outlined,
  };

  /// Every part at once, the ready way [style] says — asked about first.
  Future<void> _count(
    BuildContext context,
    WidgetRef ref,
    PriceList list,
    CountingStyle style,
  ) async {
    final l = context.l10n;
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.pcReadyAsk),
        content: SizedBox(
          width: 420,
          child: Text('${style.labelIn(context.words)}\n\n${l.pcReadyBody}'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l.actCancel),
          ),
          FilledButton(
            key: applyKey,
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l.pcReadyDo),
          ),
        ],
      ),
    );
    if (!(sure ?? false) || !context.mounted) return;
    await _keep(context, ref, list.countingAs(style));
  }

  /// Keeps [list], and says whether it was kept.
  static Future<bool> _keep(
    BuildContext context,
    WidgetRef ref,
    PriceList list,
  ) async {
    void say(String what) => ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(what)));
    if (list.chargesNothing) {
      say(context.words.engineNoCharge);
      return false;
    }
    try {
      await ref.savePriceList(list);
      if (context.mounted) say(context.l10n.pcSaved);
      return true;
    } on Object catch (e) {
      if (context.mounted) say(userMessageOf(context, e));
      return false;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      OwnerOnly(child: _page(context, ref));

  Widget _page(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final w = context.words;
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    final list = ref.watch(priceListProvider).value;
    final may = ref.watch(actorProvider).can(Capability.pricingEdit);
    return Scaffold(
      backgroundColor: p.shell,
      appBar: AppNavBar(
        here: AppPlace.priceRules,
        title: Text(l.pcTitle, maxLines: 2),
      ),
      body: list == null
          ? const Center(child: CircularProgressIndicator())
          : LayoutBuilder(
              builder: (context, room) {
                final width = (room.maxWidth - 32).clamp(0.0, 960.0);
                final across = width < 560 ? 1 : (width < 860 ? 2 : 3);
                final each = (width - 12 * (across - 1)) / across;
                return ListView(
                  padding: EdgeInsets.symmetric(
                    horizontal: (room.maxWidth - width) / 2,
                    vertical: 16,
                  ),
                  children: [
                    if (!may) const PricesLockedCard(),
                    Text(
                      l.pcIntro,
                      style: text.bodyMedium?.copyWith(color: p.muted),
                    ),
                    if (list.isStarter)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          l.ppExamplePrices,
                          style: text.bodySmall?.copyWith(color: p.muted),
                        ),
                      ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (final topic in PriceTopic.of(list))
                          SizedBox(
                            width: each,
                            child: _TopicCard(
                              key: topicKey(topic),
                              topic: topic,
                              list: list,
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => PriceTopicScreen(topic),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Card(
                      margin: EdgeInsets.zero,
                      clipBehavior: Clip.antiAlias,
                      child: ExpansionTile(
                        key: readyKey,
                        shape: const Border(),
                        collapsedShape: const Border(),
                        leading: Icon(Icons.tune, color: p.primary),
                        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                        title: Text(
                          l.pcReady,
                          style: text.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        subtitle: Text(
                          FactoryCountingCard.nowIn(context, list),
                          key: nowKey,
                          style: text.bodySmall?.copyWith(color: p.primary),
                        ),
                        children: [
                          for (final style in CountingStyle.values)
                            ChoiceRow(
                              key: styleKey(style),
                              title: style.labelIn(w),
                              about: style.aboutIn(w),
                              chosen: CountingStyle.of(list) == style,
                              onTap: may && CountingStyle.of(list) != style
                                  ? () => _count(context, ref, list, style)
                                  : null,
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                  ],
                );
              },
            ),
    );
  }
}

/// One part of the price: its name, how it is counted and what it costs.
class _TopicCard extends StatelessWidget {
  final PriceTopic topic;
  final PriceList list;
  final VoidCallback onTap;

  const _TopicCard({
    super.key,
    required this.topic,
    required this.list,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final w = context.words;
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    final off = topic.kind == PriceTopicKind.glass && !list.chargesGlass;
    final ways = <String>{
      if (off)
        w.cbNotUsed
      else if (topic.isTogether(list))
        l.pcTogether
      else
        for (final part in topic.parts)
          topic.wayLabelIn(w, topic.wayOf(list, part)),
    };
    final lacks = topic.parts.any((part) => topic.lacksPrice(list, part));
    final price = off || topic.isTogether(list) ? null : _price(context);
    return Material(
      color: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: p.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: p.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(PriceRulesScreen.iconOf(topic), color: p.primary),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      topic.labelIn(w),
                      style: text.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (ways.isNotEmpty)
                      Text(
                        ways.join(w.listComma),
                        style: text.bodySmall?.copyWith(color: p.muted),
                      ),
                    if (lacks || price != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          lacks ? l.pcNoPrice : price!,
                          key: PriceRulesScreen.priceKey(topic),
                          style: text.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: lacks
                                ? Theme.of(context).colorScheme.error
                                : p.primary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: p.muted),
            ],
          ),
        ),
      ),
    );
  }

  /// What it costs, from the first way it is counted: one figure, or the
  /// least and the most of several.
  String? _price(BuildContext context) {
    for (final part in <PricedPart?>[...topic.parts, null]) {
      final rates = [
        for (final f in topic.fieldsOf(list, part, context.words))
          if (f.isMoney && (f.read(list) ?? 0) > 0) (f.read(list)!, f.unit),
      ];
      if (rates.isEmpty) continue;
      // Only figures of one unit are one range.
      final unit = rates.first.$2;
      final of = [
        for (final (rate, u) in rates)
          if (u == unit) rate,
      ]..sort();
      String figure(double v) => v.toStringAsFixed(2);
      return context.figure(
        '${figure(of.first)}'
        '${of.last > of.first ? '–${figure(of.last)}' : ''} '
        '${list.currency} $unit',
      );
    }
    return null;
  }
}

/// One part of the price: how it is counted, and its prices, together on
/// one page and kept together.
class PriceTopicScreen extends ConsumerStatefulWidget {
  final PriceTopic topic;

  const PriceTopicScreen(this.topic, {super.key});

  static const saveKey = ValueKey('price-topic-save');
  static const chargesGlassKey = ValueKey('price-topic-charges-glass');
  static const exampleKey = ValueKey('price-topic-example');
  static ValueKey<String> wayKey(PricedPart part, CountedBy? way) =>
      ValueKey('way-${part.name}-${way?.name ?? 'together'}');

  @override
  ConsumerState<PriceTopicScreen> createState() => _PriceTopicScreenState();
}

class _PriceTopicScreenState extends ConsumerState<PriceTopicScreen> {
  final _text = <String, TextEditingController>{};
  final _problems = <String, String>{};

  /// The list as kept, and as it is on this page.
  PriceList? _kept;
  PriceList? _draft;
  bool _saving = false;

  PriceTopic get topic => widget.topic;

  @override
  void dispose() {
    for (final c in _text.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// The words of a figure of the page, first those of the list as kept —
  /// each way of counting its own, so going between two ways loses nothing
  /// typed.
  TextEditingController _of(RateField f) =>
      _text[f.id] ??= TextEditingController(
        text: RateFieldRow.write(f.read(_draft!), whole: f.whole),
      );

  void _start(PriceList list) {
    _kept = list;
    _draft = list;
    _problems.clear();
    for (final c in _text.values) {
      c.dispose();
    }
    _text.clear();
  }

  bool get _dirty {
    final draft = _draft;
    final kept = _kept;
    if (draft == null || kept == null) return false;
    return draft.chargesGlass != kept.chargesGlass ||
        topic.isTogether(draft) != topic.isTogether(kept) ||
        topic.parts.any((p) => topic.wayOf(draft, p) != topic.wayOf(kept, p)) ||
        topic
            .everyField(draft)
            .any(
              (f) =>
                  _of(f).text.trim() !=
                  RateFieldRow.write(f.read(kept), whole: f.whole),
            );
  }

  /// Whether the page may be left: it may where nothing is unsaved, and
  /// where something is, when the user says to leave it.
  Future<bool> _mayLeave() async {
    if (!_dirty) return true;
    final l = context.l10n;
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(l.fpDiscardAsk),
            content: Text(l.fpDiscardBody),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(l.fpKeepEditing),
              ),
              FilledButton(
                key: FactoryPricesScreen.discardConfirmKey,
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(l.fpDiscard),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _save() async {
    if (_saving) return;
    var next = _draft!;
    final problems = <String, String>{};
    for (final f in topic.everyField(next, context.words)) {
      // Glass not charged for asks for no price; its figures stay.
      if (_glassOff && f.id.startsWith('glass.')) continue;
      final (:value, :problem) = RateFieldRow.read(context, f, _of(f).text);
      if (problem != null) {
        problems[f.id] = problem;
      } else {
        next = f.write(next, value);
      }
    }
    setState(() {
      _problems
        ..clear()
        ..addAll(problems);
    });
    if (problems.isNotEmpty) return;
    setState(() => _saving = true);
    final kept = await PriceRulesScreen._keep(context, ref, next);
    if (!mounted) return;
    setState(() {
      _saving = false;
      // Nothing on the page is unsaved any more, so it can be left.
      if (kept) _start(next);
    });
    if (kept) Navigator.of(context).pop();
  }

  bool get _glassOff =>
      topic.kind == PriceTopicKind.glass && !_draft!.chargesGlass;

  @override
  Widget build(BuildContext context) => OwnerOnly(child: _page(context));

  Widget _page(BuildContext context) {
    final l = context.l10n;
    final w = context.words;
    final p = context.palette;
    final list = ref.watch(priceListProvider).value;
    final may = ref.watch(actorProvider).can(Capability.pricingEdit);
    // The list as kept, until something here is changed: then what is on
    // the page stays until it is saved or left.
    if (list != null && !identical(list, _kept) && !_saving && !_dirty) {
      _start(list);
    }
    final draft = _draft;
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (popped, _) async {
        if (popped) return;
        final navigator = Navigator.of(context);
        if (await _mayLeave()) {
          setState(() => _start(_kept!));
          navigator.pop();
        }
      },
      child: Scaffold(
        backgroundColor: p.shell,
        appBar: AppNavBar(
          title: Text(topic.labelIn(w), maxLines: 2),
          mayLeave: _mayLeave,
        ),
        body: draft == null
            ? const Center(child: CircularProgressIndicator())
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: ListView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (!may) const PricesLockedCard(),
                      if (topic.kind == PriceTopicKind.glass)
                        _glassSwitch(context, may),
                      if (!_glassOff)
                        for (final part in topic.parts)
                          _part(context, draft, part, may),
                      if (topic.fieldsOf(draft, null, w) case final more
                          when more.isNotEmpty)
                        _card([
                          _heading(context, more.first.section),
                          _about(context, more.first.about),
                          for (final f in more) _field(f, draft, may),
                          const SizedBox(height: 12),
                        ]),
                      Text(
                        l.fpCountKept,
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: p.muted),
                      ),
                    ],
                  ),
                ),
              ),
        bottomNavigationBar: !may || draft == null
            ? null
            : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: Center(
                    heightFactor: 1,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 608),
                      child: SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: FilledButton.icon(
                          key: PriceTopicScreen.saveKey,
                          onPressed: _dirty && !_saving ? _save : null,
                          icon: const Icon(Icons.save_outlined),
                          label: Text(_saving ? l.fpSaving : l.actSave),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _card(List<Widget> children) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );

  Widget _heading(BuildContext context, String words) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
    child: Text(
      words,
      style: Theme.of(context).textTheme.titleSmall
          ?.copyWith(fontWeight: FontWeight.w700),
    ),
  );

  Widget _about(BuildContext context, String? words) => words == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: Text(
            words,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: context.palette.muted),
          ),
        );

  Widget _field(RateField f, PriceList draft, bool may) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: RateFieldRow(
      field: f,
      controller: _of(f),
      currency: draft.currency,
      editable: may,
      problem: _problems[f.id],
      onChanged: () => setState(() => _problems.remove(f.id)),
    ),
  );

  Widget _glassSwitch(BuildContext context, bool may) {
    final l = context.l10n;
    final on = _draft!.chargesGlass;
    return _card([
      SwitchListTile(
        key: PriceTopicScreen.chargesGlassKey,
        value: on,
        onChanged: may
            ? (v) => setState(() => _draft = _draft!.copyWith(chargesGlass: v))
            : null,
        title: Text(
          l.fpChargeGlass,
          style: Theme.of(context).textTheme.titleSmall
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(on ? l.fpChargeGlassOn : l.fpChargeGlassOff),
      ),
    ]);
  }

  /// One thing counted: the ways it can be, the prices of the way it is,
  /// and an example in those prices.
  Widget _part(
    BuildContext context,
    PriceList draft,
    PricedPart part,
    bool may,
  ) {
    final l = context.l10n;
    final w = context.words;
    final together = topic.isTogether(draft);
    final now = topic.wayOf(draft, part);
    final fields = topic.fieldsOf(draft, part, w);
    void count(CountedBy? way) =>
        setState(() => _draft = topic.counting(draft, part, way));
    String? section;
    return _card([
      // A material is two things, each named; anything else is its page's.
      if (topic.parts.length > 1) _heading(context, part.labelIn(w)),
      if (topic.parts.length <= 1) _heading(context, l.pcHow),
      // Where all of the hardware has one price, this can be in it.
      if (topic.kind == PriceTopicKind.hardware && draft.hardwareTogether)
        ChoiceRow(
          key: PriceTopicScreen.wayKey(part, null),
          title: l.pcTogether,
          about: l.pcTogetherAbout,
          chosen: together,
          onTap: may ? () => count(null) : null,
        ),
      for (final way in part.ways)
        ChoiceRow(
          key: PriceTopicScreen.wayKey(part, way),
          title: topic.wayLabelIn(w, way),
          about: topic.explainIn(w, part, way),
          chosen: !together && now == way,
          onTap: may ? () => count(way) : null,
        ),
      if (fields.isNotEmpty && !together) ...[
        Divider(height: 1, color: context.palette.hairline),
        for (final f in fields) ...[
          if (f.section != section)
            _heading(
              context,
              // The page and its card already say what it is.
              fields.any((o) => o.section != f.section)
                  ? section = f.section
                  : _once(l.pcPrice, () => section = f.section),
            ),
          _field(f, draft, may),
        ],
        if (_example(context, draft, part, now, fields) case final sum?)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Text(
              l.pcExample(sum),
              key: part == topic.parts.first
                  ? PriceTopicScreen.exampleKey
                  : null,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: context.palette.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        const SizedBox(height: 14),
      ],
    ]);
  }

  static String _once(String say, void Function() mark) {
    mark();
    return say;
  }

  /// `6 m × 7.00 USD = 42.00 USD`, from the first price written.
  String? _example(
    BuildContext context,
    PriceList draft,
    PricedPart part,
    CountedBy way,
    List<RateField> fields,
  ) {
    // Its own mix of figures — labour, a track and its rollers — is no one
    // sum.
    if (way == CountedBy.own) return null;
    for (final f in fields) {
      final rate = RateFieldRow.read(context, f, _of(f).text).value;
      if (rate == null || !rate.isFinite || rate <= 0) continue;
      final n = topic.exampleOf(part, way);
      final unit = switch (way) {
        CountedBy.metre => ' m',
        CountedBy.squareMetre => ' m²',
        _ => '',
      };
      String money(double v) => PricePanel.money(v, draft.currency);
      return context.figure('$n$unit × ${money(rate)} = ${money(rate * n)}');
    }
    return null;
  }
}
