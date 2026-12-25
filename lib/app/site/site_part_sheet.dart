import 'package:flutter/material.dart';

import '../../domain/model/design.dart';
import '../../domain/model/elements.dart';
import '../../domain/site/site_photo.dart';
import '../../domain/site/site_plan.dart';
import '../../domain/text/names.dart';
import '../inspector/infill_choices.dart';
import '../l10n/l10n.dart';
import '../theme/app_theme.dart';

/// The four ways a part opens — two for one that slides — each the mark the
/// user would draw and what it means in words, and *none*.
class SiteWays extends StatelessWidget {
  final bool sliding;
  final SiteOpening? chosen;

  /// What no way at all is called.
  final String none;
  final ValueKey<String> Function(SiteOpening?) keyOf;
  final ValueChanged<SiteOpening?> onChosen;

  /// Chips in a row that scrolls, or flowing onto as many lines as they need.
  final bool inRow;

  const SiteWays({
    super.key,
    required this.sliding,
    required this.chosen,
    required this.none,
    required this.keyOf,
    required this.onChosen,
    this.inRow = false,
  });

  static List<SiteOpening> of({required bool sliding}) => [
    SiteOpening.left,
    SiteOpening.right,
    if (!sliding) ...[SiteOpening.up, SiteOpening.down],
  ];

  /// The mark is a drawing and not a word: left to the line it is in, a
  /// right-to-left one turns `<` into `>`.
  static Widget mark(SiteOpening way, {double? size}) => Text(
    way.glyph,
    textDirection: TextDirection.ltr,
    style: TextStyle(fontWeight: FontWeight.w700, fontSize: size),
  );

  @override
  Widget build(BuildContext context) {
    final chips = [
      for (final way in [...of(sliding: sliding), null])
        ChoiceChip(
          key: keyOf(way),
          avatar: way == null ? null : mark(way),
          showCheckmark: false,
          label: Text(
            way == null
                ? none
                : way.mechanism(sliding: sliding).labelIn(context.words),
          ),
          selected: chosen == way,
          onSelected: (_) => onChosen(way),
        ),
    ];
    return inRow
        ? Row(
            children: [
              for (final chip in chips)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: chip,
                ),
            ],
          )
        : Wrap(spacing: 8, runSpacing: 8, children: chips);
  }
}

/// Asks how the part just tapped opens. Null is *Later*: nothing opens until
/// the user has said how.
class SiteWayDialog extends StatelessWidget {
  final bool sliding;
  const SiteWayDialog({super.key, required this.sliding});

  static ValueKey<String> wayKey(SiteOpening way) =>
      ValueKey('site-way-${way.name}');

  static Future<SiteOpening?> ask(
    BuildContext context, {
    required bool sliding,
  }) => showDialog<SiteOpening>(
    context: context,
    builder: (_) => SiteWayDialog(sliding: sliding),
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(context.l10n.phWayTitle),
    contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final way in SiteWays.of(sliding: sliding))
          ListTile(
            key: wayKey(way),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            leading: SizedBox(
              width: 32,
              child: Center(child: SiteWays.mark(way, size: 26)),
            ),
            title: Text(way.mechanism(sliding: sliding).labelIn(context.words)),
            onTap: () => Navigator.of(context).pop(way),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(context.l10n.phLater),
      ),
    ],
  );
}

/// Everything about one part of the place on a photograph: whether it opens
/// and how, what fills it, and — for the part that opens — whether it is a
/// door or a window and its handle. Each choice is on the photograph at
/// once, behind it.
class SitePartSheet extends StatefulWidget {
  final Design plan;
  final String partId;
  final ValueChanged<Design> onChanged;

  /// The mark a part made to open is given, which no other has.
  final String Function() newId;

  const SitePartSheet({
    super.key,
    required this.plan,
    required this.partId,
    required this.onChanged,
    required this.newId,
  });

  static ValueKey<String> wayKey(SiteOpening? way) =>
      ValueKey('site-part-opens-${way?.name}');
  static const doneKey = ValueKey('site-part-done');
  static const handleKey = ValueKey('site-part-handle');
  static const leafKey = ValueKey('site-part-leaf');

  static Future<void> open(
    BuildContext context, {
    required Design plan,
    required String partId,
    required ValueChanged<Design> onChanged,
    required String Function() newId,
  }) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    // The photograph is what is being changed, so it stays in the light.
    barrierColor: const Color(0x22000000),
    constraints: BoxConstraints(
      maxWidth: 560,
      maxHeight: MediaQuery.sizeOf(context).height * 0.6,
    ),
    builder: (_) => SitePartSheet(
      plan: plan,
      partId: partId,
      onChanged: onChanged,
      newId: newId,
    ),
  );

  @override
  State<SitePartSheet> createState() => _SitePartSheetState();
}

class _SitePartSheetState extends State<SitePartSheet> {
  late Design _plan = widget.plan;
  late String _partId = widget.partId;

  void _change(Design? next) {
    if (next == null || identical(next, _plan)) return;
    final was = _plan.sectionById(_partId)!.outline.centroid;
    setState(() {
      _plan = next;
      // The same part, whatever it is called now.
      _partId = SitePlan.partAt(next, was)?.id ?? _partId;
    });
    widget.onChanged(next);
  }

  void _opens(SiteOpening? way) {
    final part = _plan.sectionById(_partId)!;
    if (SitePlan.openingOf(_plan, part) case final opening?) {
      return _change(SitePlan.turned(_plan, opening.id, way));
    }
    if (way == null) return;
    final at = part.outline.centroid;
    _change(SitePlan.opened(_plan, at, at, way, id: widget.newId()));
  }

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 8),
    child: Text(
      text,
      style: TextStyle(
        fontWeight: FontWeight.w600,
        color: context.palette.muted,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final part = _plan.sectionById(_partId);
    if (part == null) return const SizedBox.shrink();
    final opening = SitePlan.openingOf(_plan, part);
    final handle = _plan.hardware
        .where((h) => h.parentId == opening?.id && h.kind.isHandle)
        .firstOrNull;
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    l.phOpens,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: context.palette.muted,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SiteWays(
                    sliding: _plan.kind.slides,
                    chosen: opening == null ? null : SitePlan.wayOf(opening),
                    none: l.phFixed,
                    keyOf: SitePartSheet.wayKey,
                    onChosen: _opens,
                  ),
                  const SizedBox(height: 16),
                  PartChoice(
                    key: ValueKey('site-fill-${part.id}'),
                    design: _plan,
                    part: part,
                    finish: part.finish,
                    onChanged: (finish) =>
                        _change(SitePlan.filled(_plan, part.id, finish)),
                  ),
                  if (opening != null && _plan.kind.leafDefault == null) ...[
                    _heading(l.inOpeningTypes),
                    SegmentedButton<DesignKind>(
                      key: SitePartSheet.leafKey,
                      segments: [
                        for (final kind in DesignKind.leafKinds)
                          ButtonSegment(
                            value: kind,
                            label: Text(kind.labelIn(context.words)),
                          ),
                      ],
                      selected: {?opening.kind},
                      emptySelectionAllowed: true,
                      showSelectedIcon: false,
                      onSelectionChanged: (said) {
                        if (said.isEmpty) return;
                        _change(
                          SitePlan.furnished(
                            _plan,
                            opening.id,
                            kind: said.single,
                          ),
                        );
                      },
                    ),
                  ],
                  if (opening != null && handle != null) ...[
                    _heading(l.inHandleType),
                    SegmentedButton<HardwareKind>(
                      key: SitePartSheet.handleKey,
                      segments: [
                        if (opening.mechanism.slideEdge != null)
                          ButtonSegment(
                            value: HardwareKind.pull,
                            label: Text(l.inHandleBar),
                          ),
                        ButtonSegment(
                          value: HardwareKind.lever,
                          label: Text(l.inHandleLever),
                        ),
                        ButtonSegment(
                          value: HardwareKind.knob,
                          label: Text(l.inHandleKnob),
                        ),
                        ButtonSegment(
                          value: HardwareKind.handle,
                          label: Text(l.inHandlePull),
                        ),
                      ],
                      selected: {handle.kind},
                      showSelectedIcon: false,
                      onSelectionChanged: (said) => _change(
                        SitePlan.furnished(
                          _plan,
                          opening.id,
                          handle: said.single,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
            child: FilledButton(
              key: SitePartSheet.doneKey,
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l.actDone),
            ),
          ),
        ],
      ),
    );
  }
}
