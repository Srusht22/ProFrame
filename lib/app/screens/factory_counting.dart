import 'package:flutter/material.dart';

import '../../domain/pricing/counted_by.dart';
import '../../domain/pricing/price_list.dart';
import '../l10n/l10n.dart';
import '../theme/app_theme.dart';

/// How the factory counts: a ready style to begin from, then every part's
/// own way of counting.
///
/// It says what is counted and never what it costs: the prices are the
/// figures below it, and each way of counting keeps figures of its own, so
/// trying a style loses nothing.
class FactoryCountingCard extends StatelessWidget {
  final PriceList list;
  final bool editable;
  final ValueChanged<Map<PricedPart, CountedBy>> onChanged;

  const FactoryCountingCard({
    super.key,
    required this.list,
    required this.editable,
    required this.onChanged,
  });

  static ValueKey<String> styleKey(CountingStyle? style) =>
      ValueKey('counting-style-${style?.name ?? 'own'}');
  static ValueKey<String> partKey(PricedPart part) =>
      ValueKey('counting-part-${part.name}');
  static const openKey = ValueKey('counting-open');
  static const nowKey = ValueKey('counting-now');
  static const eachKey = ValueKey('counting-each');

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final w = context.words;
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    final chosen = CountingStyle.of(list);
    final heading = text.titleSmall?.copyWith(fontWeight: FontWeight.w700);
    Widget fold({
      required Key key,
      required String title,
      required List<Widget> children,
      TextStyle? style,
      Widget? leading,
      Widget? subtitle,
      bool open = false,
    }) => ExpansionTile(
      key: key,
      initiallyExpanded: open,
      shape: const Border(),
      collapsedShape: const Border(),
      leading: leading,
      tilePadding: const EdgeInsets.symmetric(horizontal: 16),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      title: Text(title, style: style),
      subtitle: subtitle,
      children: children,
    );
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        // Folded to the way the factory counts now, so the prices are what
        // is met first; opened to change it.
        child: fold(
          key: openKey,
          title: l.fpCountTitle,
          style: heading,
          leading: Icon(Icons.straighten, color: p.primary),
          subtitle: Text(
            chosen?.labelIn(w) ?? l.fpCountOwn,
            key: nowKey,
            style: text.bodySmall?.copyWith(color: p.primary),
          ),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: Text(
                l.fpCountAbout,
                style: text.bodySmall?.copyWith(color: p.muted),
              ),
            ),
            for (final style in CountingStyle.values)
              _StyleRow(
                key: styleKey(style),
                title: style.labelIn(w),
                about: style.aboutIn(w),
                chosen: chosen == style,
                onTap: editable ? () => onChanged(style.counts) : null,
              ),
            if (chosen == null)
              _StyleRow(key: styleKey(null), title: l.fpCountOwn, chosen: true),
            Divider(height: 1, color: p.hairline),
            fold(
              key: eachKey,
              title: l.fpCountEach,
              style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              open: chosen == null,
              children: [
                for (final part in PricedPart.values)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 2,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 4,
                          child: Text(part.labelIn(w), style: text.bodyMedium),
                        ),
                        const SizedBox(width: 10),
                        Expanded(flex: 5, child: _way(context, part)),
                      ],
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                  child: Text(
                    l.fpCountKept,
                    style: text.bodySmall?.copyWith(color: p.muted),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _way(BuildContext context, PricedPart part) {
    final w = context.words;
    final style = Theme.of(context).textTheme.bodyMedium;
    return Semantics(
      label: '${part.labelIn(w)} — ${context.l10n.fpCountedBy}',
      child: DropdownButton<CountedBy>(
        key: partKey(part),
        value: list.wayOf(part),
        isExpanded: true,
        itemHeight: null,
        style: style,
        // One line where it is chosen; whole in the list that opens.
        selectedItemBuilder: (_) => [
          for (final way in part.ways)
            Container(
              // Every row as tall as the others, and as a thumb needs.
              constraints: const BoxConstraints(minHeight: 44),
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                way.labelIn(w),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        items: [
          for (final way in part.ways)
            DropdownMenuItem(
              value: way,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(way.labelIn(w)),
              ),
            ),
        ],
        onChanged: editable
            ? (way) {
                if (way == null) return;
                onChanged({...list.countedBy, part: way});
              }
            : null,
      ),
    );
  }
}

class _StyleRow extends StatelessWidget {
  final String title;
  final String? about;
  final bool chosen;
  final VoidCallback? onTap;

  const _StyleRow({
    super.key,
    required this.title,
    required this.chosen,
    this.about,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: chosen,
      child: InkWell(
        onTap: onTap,
        child: Ink(
          color: chosen ? p.primary.withValues(alpha: 0.08) : null,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                chosen ? Icons.radio_button_checked : Icons.radio_button_off,
                size: 20,
                color: chosen ? p.primary : p.muted,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: text.bodyMedium?.copyWith(
                        fontWeight: chosen ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                    if (about case final about?)
                      Text(
                        about,
                        style: text.bodySmall?.copyWith(color: p.muted),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
