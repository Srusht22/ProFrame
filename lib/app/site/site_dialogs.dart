import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/dimensions/units.dart';
import '../l10n/l10n.dart';
import '../l10n/latin_digits.dart';
import '../theme/app_theme.dart';

/// Asks for one size or two, in centimetres. What comes back is each in
/// millimetres, null for one left empty — or null altogether for *Later*.
class SiteSizeDialog extends StatefulWidget {
  final String title;
  final List<(String label, double? mm)> fields;

  const SiteSizeDialog({super.key, required this.title, required this.fields});

  static ValueKey<String> fieldKey(int i) => ValueKey('site-size-$i');
  static const keepKey = ValueKey('site-size-keep');

  static Future<List<double?>?> ask(
    BuildContext context, {
    required String title,
    required List<(String, double?)> fields,
  }) => showDialog<List<double?>>(
    context: context,
    builder: (_) => SiteSizeDialog(title: title, fields: fields),
  );

  @override
  State<SiteSizeDialog> createState() => _SiteSizeDialogState();
}

class _SiteSizeDialogState extends State<SiteSizeDialog> {
  late final _typed = [
    for (final (_, mm) in widget.fields)
      TextEditingController(text: mm == null ? '' : Units.format(mm)),
  ];

  @override
  void dispose() {
    for (final t in _typed) {
      t.dispose();
    }
    super.dispose();
  }

  void _keep() => Navigator.of(context).pop([
    for (final t in _typed)
      switch (Units.parse(t.text)) {
        final mm? when mm > 0 => mm,
        _ => null,
      },
  ]);

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(widget.title),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, (label, _)) in widget.fields.indexed)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 6 : 14),
            child: TextField(
              key: SiteSizeDialog.fieldKey(i),
              controller: _typed[i],
              autofocus: i == 0,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                const LatinDigits(),
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
              ],
              textInputAction: i == widget.fields.length - 1
                  ? TextInputAction.done
                  : TextInputAction.next,
              onSubmitted: i == widget.fields.length - 1
                  ? (_) => _keep()
                  : null,
              decoration: InputDecoration(
                labelText: label,
                hintText: '?',
                suffixText: Units.symbol,
              ),
            ),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(context.l10n.phLater),
      ),
      FilledButton(
        key: SiteSizeDialog.keepKey,
        onPressed: _keep,
        child: Text(context.l10n.phKeep),
      ),
    ],
  );
}

/// Asks what to write on the photograph.
class SiteNoteDialog extends StatefulWidget {
  final String text;
  const SiteNoteDialog({super.key, this.text = ''});

  static const fieldKey = ValueKey('site-note');
  static const keepKey = ValueKey('site-note-keep');

  static Future<String?> ask(BuildContext context, {String text = ''}) =>
      showDialog<String>(
        context: context,
        builder: (_) => SiteNoteDialog(text: text),
      );

  @override
  State<SiteNoteDialog> createState() => _SiteNoteDialogState();
}

class _SiteNoteDialogState extends State<SiteNoteDialog> {
  late final _typed = TextEditingController(text: widget.text);

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  void _keep() => Navigator.of(context).pop(_typed.text.trim());

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(context.l10n.phNote),
    content: Padding(
      padding: const EdgeInsets.only(top: 6),
      child: TextField(
        key: SiteNoteDialog.fieldKey,
        controller: _typed,
        autofocus: true,
        maxLength: 80,
        onSubmitted: (_) => _keep(),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(context.l10n.phLater),
      ),
      FilledButton(
        key: SiteNoteDialog.keepKey,
        onPressed: _keep,
        child: Text(context.l10n.phKeep),
      ),
    ],
  );
}

/// The sizes chosen to go into the design.
typedef SiteSizes = ({double? widthMm, double? heightMm, bool redraw});

/// What goes from the photograph into the design, said before it does.
///
/// Where the user wrote more than one width or height — a hole in a wall is
/// seldom square — which of them the design is made to is theirs to choose,
/// so none is chosen for them.
class SiteUseDialog extends StatefulWidget {
  final List<double> widths;
  final List<double> heights;

  /// Whether the place will be drawn on an empty sheet, rather than its
  /// sizes given to a design already drawn.
  final bool draws;

  /// Whether something is marked inside the place, to be drawn with it.
  final bool planned;

  /// Whether there is a drawing the sizes can be put into.
  final bool sizable;

  const SiteUseDialog({
    super.key,
    required this.widths,
    required this.heights,
    required this.draws,
    this.planned = false,
    this.sizable = true,
  });

  static const goKey = ValueKey('site-use-go');
  static const sizesKey = ValueKey('site-use-sizes');
  static const redrawKey = ValueKey('site-use-redraw');
  static ValueKey<String> choiceKey(String what, double mm) =>
      ValueKey('site-use-$what-${mm.round()}');

  static Future<SiteSizes?> ask(
    BuildContext context, {
    required List<double> widths,
    required List<double> heights,
    required bool draws,
    bool planned = false,
    bool sizable = true,
  }) => showDialog<SiteSizes>(
    context: context,
    builder: (_) => SiteUseDialog(
      widths: widths,
      heights: heights,
      draws: draws,
      planned: planned,
      sizable: sizable,
    ),
  );

  @override
  State<SiteUseDialog> createState() => _SiteUseDialogState();
}

class _SiteUseDialogState extends State<SiteUseDialog> {
  late double? _width = widget.widths.length == 1 ? widget.widths.single : null;
  late double? _height = widget.heights.length == 1
      ? widget.heights.single
      : null;

  /// Whether there is a drawing on the sheet and one on the photograph, so
  /// which of the two stands is the user's to say.
  bool get _asks => widget.planned && !widget.draws;

  /// Whether the photograph's is drawn over the sheet's: null until said.
  late bool? _redraw = _asks ? null : false;

  bool get _said =>
      _redraw != null &&
      (widget.widths.isEmpty || _width != null) &&
      (widget.heights.isEmpty || _height != null);

  Widget _row(
    String what,
    String label,
    List<double> given,
    double? chosen,
    ValueChanged<double> choose,
  ) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              if (given.length < 2)
                Text(
                  given.isEmpty
                      ? context.l10n.phNotGiven
                      : Units.label(given.single),
                  textDirection: given.isEmpty ? null : TextDirection.ltr,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: given.isEmpty ? p.muted : p.primary,
                  ),
                ),
            ],
          ),
          if (given.length > 1) ...[
            Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 8),
              child: Text(
                context.l10n.phDiffer,
                style: TextStyle(fontSize: 13, color: p.muted),
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final mm in given)
                  ChoiceChip(
                    key: SiteUseDialog.choiceKey(what, mm),
                    label: Text(
                      Units.label(mm),
                      textDirection: TextDirection.ltr,
                    ),
                    selected: chosen == mm,
                    onSelected: (_) => setState(() => choose(mm)),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AlertDialog(
      scrollable: true,
      title: Text(l.phUse),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _asks
                ? l.phUseWhich
                : widget.planned
                ? l.phUsePlan
                : widget.draws
                ? l.phUseDraw
                : l.phUsePut,
          ),
          if (_asks) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (widget.sizable &&
                    (widget.widths.isNotEmpty || widget.heights.isNotEmpty))
                  ChoiceChip(
                    key: SiteUseDialog.sizesKey,
                    label: Text(l.phOnlySizes),
                    selected: _redraw == false,
                    onSelected: (_) => setState(() => _redraw = false),
                  ),
                ChoiceChip(
                  key: SiteUseDialog.redrawKey,
                  label: Text(l.phRedraw),
                  selected: _redraw ?? false,
                  onSelected: (_) => setState(() => _redraw = true),
                ),
              ],
            ),
            if (_redraw case final redraw?)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(redraw ? l.phRedrawNote : l.phUsePut),
              ),
          ],
          _row('w', l.phWidth, widget.widths, _width, (v) => _width = v),
          _row('h', l.phHeight, widget.heights, _height, (v) => _height = v),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.actCancel),
        ),
        FilledButton(
          key: SiteUseDialog.goKey,
          onPressed: _said
              ? () => Navigator.of(context)
                    .pop((widthMm: _width, heightMm: _height, redraw: _redraw!))
              : null,
          child: Text(widget.draws || (_redraw ?? false) ? l.phDraw : l.phPut),
        ),
      ],
    );
  }
}
