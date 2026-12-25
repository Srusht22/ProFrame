import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/pricing/price_list_fields.dart';
import '../../domain/text/numerals.dart';
import '../l10n/l10n.dart';
import '../l10n/latin_digits.dart';
import '../theme/app_theme.dart';

/// One figure of the price list, to be read or typed over: what it is, and
/// its price with the currency and unit it is in — `7 USD / m`.
class RateFieldRow extends StatelessWidget {
  final RateField field;
  final TextEditingController controller;
  final String currency;
  final bool editable;
  final String? problem;
  final VoidCallback onChanged;

  const RateFieldRow({
    super.key,
    required this.field,
    required this.controller,
    required this.currency,
    required this.editable,
    required this.onChanged,
    this.problem,
  });

  static ValueKey<String> fieldKey(String id) => ValueKey('rate-$id');

  /// [value] as it is written in a field: to the cent, and a whole figure
  /// without its noughts.
  static String write(double? value, {bool whole = false}) {
    if (value == null) return '';
    if (whole) return value.round().toString();
    final s = value.toStringAsFixed(2);
    return s.endsWith('.00') ? s.substring(0, s.length - 3) : s;
  }

  /// The figure typed as [text], in either language's digits, and why it
  /// cannot be [field]'s — or no reason.
  static ({double? value, String? problem}) read(
    BuildContext context,
    RateField field,
    String text,
  ) {
    final typed = Numerals.latin(text).trim();
    final value = typed.isEmpty ? null : double.tryParse(typed);
    return (
      value: value,
      problem: typed.isNotEmpty && (value == null || !value.isFinite)
          ? context.words.ccEnterFigure
          : field.problemWith(value, context.words),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    // The unit with the currency an amount is in: `USD / m`, `USD each`.
    final unit = field.isMoney ? '$currency ${field.unit}' : field.unit;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(field.label, style: text.bodyMedium),
                  // Beside the figure and not in it, where there is no room
                  // for the words and the unit both.
                  if (field.optional && controller.text.trim().isEmpty)
                    Text(
                      context.l10n.fpNotPriced,
                      style: text.bodySmall?.copyWith(
                        color: context.palette.muted,
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 170,
            // A figure and its unit are one run, read left to right in
            // either language: `7 USD / m`.
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: TextField(
                key: fieldKey(field.id),
                controller: controller,
                readOnly: !editable,
                enabled: editable,
                textAlign: TextAlign.end,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  const LatinDigits(),
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                ],
                // Room above the keyboard for the field and its message.
                scrollPadding: const EdgeInsets.only(bottom: 160),
                onChanged: (_) => onChanged(),
                decoration: InputDecoration(
                  isDense: true,
                  // The unit in sight before anything is typed.
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                  suffixText: unit,
                  errorText: problem,
                  errorMaxLines: 3,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
