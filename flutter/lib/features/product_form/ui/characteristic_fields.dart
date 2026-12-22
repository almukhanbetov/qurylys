import 'package:flutter/material.dart';

import '../../../core/app_providers.dart';
import '../../../core/l10n.dart';
import '../../../core/theme/tokens.dart';
import '../data/characteristics.dart';

String problemText(AppLocalizations l, FieldProblem p) => switch (p) {
  FieldProblem.required => l.required,
  FieldProblem.notANumber => l.pfNotANumber,
  FieldProblem.notAnInteger => l.pfNotAnInteger,
  FieldProblem.outOfRange => l.pfOutOfRange,
  FieldProblem.tooLong => l.pfTooLong,
  FieldProblem.invalidGroups => l.pfInvalidGroups,
};

/// Fields built from the category template: one form for every category.
class CharacteristicFields extends StatelessWidget {
  const CharacteristicFields({
    super.key,
    required this.template,
    required this.values,
    required this.showRequired,
    required this.onChanged,
  });

  final CategoryTemplate template;
  final Map<String, String> values;

  /// Marks empty mandatory fields; a draft may be saved without them.
  final bool showRequired;
  final void Function(String code, String value) onChanged;

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l.pfRequiredNote, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Neutral.c600)),
        for (final f in visibleFields(template, values))
          Padding(
            key: ValueKey('attribute-${f.code}'),
            padding: const EdgeInsets.only(top: Space.md),
            child: _field(context, f),
          ),
      ],
    );
  }

  Widget _field(BuildContext context, TemplateField f) {
    final l = context.l;
    final loc = context.locale;
    final value = values[f.code] ?? '';
    final problem = fieldProblem(f, value);
    final error = problem == null || (problem == FieldProblem.required && !showRequired)
        ? null
        : problemText(l, problem);
    final unit = pick(loc, f.unitKk, f.unitRu);
    final label = '${pick(loc, f.nameKk, f.nameRu)}${f.required ? ' *' : ''}';
    final range = [
      if (f.min != null) l.pfFrom(f.min!.replaceAll('.', ',')),
      if (f.max != null) l.pfTo(f.max!.replaceAll('.', ',')),
    ].join(' ');
    final decoration = InputDecoration(
      labelText: label,
      suffixText: unit.isEmpty ? null : unit,
      helperText: range.isEmpty ? null : range,
      errorText: error,
      errorMaxLines: 3,
    );
    final choices = switch (f.type) {
      'enum' => [for (final o in f.options) (o.code, pick(loc, o.nameKk, o.nameRu))],
      'boolean' => [('true', l.pfYes), ('false', l.pfNo)],
      _ => null,
    };
    if (choices != null) {
      return DropdownButtonFormField<String>(
        initialValue: choices.any((c) => c.$1 == value) ? value : '',
        isExpanded: true,
        decoration: decoration,
        items: [
          DropdownMenuItem(value: '', child: Text(l.pfNotSet)),
          for (final (code, text) in choices)
            DropdownMenuItem(
              value: code,
              child: Text(text, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) => onChanged(f.code, v ?? ''),
      );
    }
    if (f.type == 'groups') return _groups(context, f, label, unit, value, error);
    return TextFormField(
      initialValue: value,
      maxLength: 200,
      keyboardType: f.type == 'text'
          ? TextInputType.text
          : const TextInputType.numberWithOptions(decimal: true, signed: true),
      decoration: decoration.copyWith(counterText: ''),
      onChanged: (v) => onChanged(f.code, v),
    );
  }

  Widget _groups(BuildContext context, TemplateField f, String label, String unit, String value, String? error) {
    final l = context.l;
    final t = Theme.of(context).textTheme;
    final rows = groupRows(value);
    Widget input(int i, String initial, String name, ({String count, String size}) Function(String) next) => Expanded(
      child: TextFormField(
        // A removed row must not leave its text in the next one.
        key: ValueKey('${f.code}-$i-${rows.length}-$name'),
        initialValue: initial,
        maxLength: 12,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: name, counterText: ''),
        onChanged: (v) => onChanged(f.code, joinRows([...rows]..[i] = next(v))),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: t.labelLarge),
        for (final (i, r) in rows.indexed)
          Padding(
            padding: const EdgeInsets.only(top: Space.sm),
            child: Row(
              children: [
                input(i, r.count, l.pfGroupCount, (v) => (count: v, size: r.size)),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: Space.sm),
                  child: Text('×'),
                ),
                input(
                  i,
                  r.size,
                  unit.isEmpty ? l.pfGroupSize : '${l.pfGroupSize}, $unit',
                  (v) => (count: r.count, size: v),
                ),
                IconButton(
                  tooltip: l.pfGroupRemove,
                  icon: const Icon(Icons.close_rounded),
                  onPressed: rows.length == 1 ? null : () => onChanged(f.code, joinRows([...rows]..removeAt(i))),
                ),
              ],
            ),
          ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: Space.xs),
            child: Text(error, style: t.bodySmall?.copyWith(color: Danger.ink)),
          ),
        if (rows.length < 10)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => onChanged(f.code, '${value.isEmpty ? '×' : joinRows(rows)}+×'),
              icon: const Icon(Icons.add_rounded),
              label: Text(l.pfGroupAdd),
            ),
          ),
      ],
    );
  }
}
