import 'package:flutter/material.dart';

import '../../domain/pricing/counted_by.dart';
import '../../domain/pricing/price_list.dart';
import '../l10n/l10n.dart';
import '../theme/app_theme.dart';

/// How the factory counts now, at the head of its prices, and the way to
/// the page where it is changed (`PriceRulesScreen`).
class FactoryCountingCard extends StatelessWidget {
  final PriceList list;
  final VoidCallback onOpen;

  const FactoryCountingCard({
    super.key,
    required this.list,
    required this.onOpen,
  });

  static const openKey = ValueKey('counting-open');
  static const nowKey = ValueKey('counting-now');

  /// What the factory's way of counting is called: a ready style, or its
  /// own mix.
  static String nowIn(BuildContext context, PriceList list) =>
      CountingStyle.of(list)?.labelIn(context.words) ?? context.l10n.fpCountOwn;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          key: openKey,
          leading: Icon(Icons.calculate_outlined, color: p.primary),
          title: Text(
            context.l10n.pcTitle,
            style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                nowIn(context, list),
                key: nowKey,
                style: text.bodySmall?.copyWith(color: p.primary),
              ),
              Text(
                context.l10n.pcChange,
                style: text.bodySmall?.copyWith(color: p.muted),
              ),
            ],
          ),
          trailing: Icon(Icons.chevron_right, color: p.muted),
          onTap: onOpen,
        ),
      ),
    );
  }
}

/// One of several, only one of which is chosen: what it is called, and a
/// line saying what it means.
class ChoiceRow extends StatelessWidget {
  final String title;
  final String? about;
  final bool chosen;
  final VoidCallback? onTap;

  const ChoiceRow({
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
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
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
