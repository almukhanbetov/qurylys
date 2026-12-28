import 'package:flutter/material.dart';

import '../../../core/app_providers.dart';
import '../../../core/l10n.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/common.dart';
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
    this.locked = const {},
  });

  final CategoryTemplate template;
  final Map<String, String> values;

  /// Marks empty mandatory fields; a draft may be saved without them.
  final bool showRequired;
  final void Function(String code, String value) onChanged;

  /// Codes a card with offers already has filled in: they are not changed (N3).
  final Set<String> locked;

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final counts = fieldCounts(template, values);
    final missing = counts.required - counts.filled;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // How many characteristics, required and filled in; only visible fields count.
        Semantics(
          liveRegion: true,
          child: Wrap(
            key: const ValueKey('characteristics-counter'),
            spacing: Space.sm,
            runSpacing: Space.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                l.pfCounter(counts.total, counts.required, counts.filled),
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Neutral.c700),
              ),
              if (missing > 0)
                Pill(label: l.pfCounterMissing(missing), background: Gold.c100, foreground: Gold.goldInk),
            ],
          ),
        ),
        const SizedBox(height: Space.xs),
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
    final input = LayoutBuilder(builder: (context, c) => _input(context, f, c.maxWidth));
    if (!locked.contains(f.code)) return input;
    // The same field, shown as the theme shows a disabled one.
    return IgnorePointer(
      child: ExcludeFocus(child: Opacity(opacity: 0.6, child: input)),
    );
  }

  Widget _input(BuildContext context, TemplateField f, double width) {
    final l = context.l;
    final loc = context.locale;
    final value = values[f.code] ?? '';
    final problem = fieldProblem(f, value);
    final error = problem == null || (problem == FieldProblem.required && !showRequired)
        ? null
        : problemText(l, problem);
    final unit = pick(loc, f.unitKk, f.unitRu);
    final name = pick(loc, f.nameKk, f.nameRu);
    final label = '$name${f.required ? ' *' : ''}';
    final range = [
      if (f.min != null) l.pfFrom(f.min!.replaceAll('.', ',')),
      if (f.max != null) l.pfTo(f.max!.replaceAll('.', ',')),
    ].join(' ');
    final choices = switch (f.type) {
      'enum' => [for (final o in f.options) (o.code, pick(loc, o.nameKk, o.nameRu))],
      'boolean' => [('true', l.pfYes), ('false', l.pfNo)],
      _ => null,
    };
    // UI-3: the label is one line; a long name is cut there, so it is shown in
    // full under the field, and the mark of a required field stays visible.
    final cut = _cut(
      context,
      name,
      width - 32 - (choices != null ? 24 : 0) - (unit.isEmpty ? 0 : 16 + 9.0 * unit.length) - (f.required ? 16 : 0),
    );
    final helper = [if (cut) name, if (range.isNotEmpty) range].join('\n');
    final decoration = InputDecoration(
      label: _FieldLabel(name: name, required: f.required),
      suffixText: unit.isEmpty ? null : unit,
      helperText: helper.isEmpty ? null : helper,
      helperMaxLines: 4,
      errorText: error,
      errorMaxLines: 3,
    );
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
    if (f.type == 'multi_enum') return _several(context, f, label, value, error);
    return TextFormField(
      initialValue: value,
      maxLength: f.type == 'text' ? f.textLimit : 200,
      keyboardType: f.type == 'text'
          ? TextInputType.text
          : const TextInputType.numberWithOptions(decimal: true, signed: true),
      decoration: decoration.copyWith(counterText: ''),
      onChanged: (v) => onChanged(f.code, v),
    );
  }

  /// Whether [name] needs more than [room] in the label of a field.
  static bool _cut(BuildContext context, String name, double room) {
    final p = TextPainter(
      text: TextSpan(
        text: name,
        style: Theme.of(context).textTheme.bodyLarge,
        locale: Localizations.maybeLocaleOf(context),
      ),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
      textDirection: Directionality.of(context),
    )..layout();
    final cut = p.width > room;
    p.dispose();
    return cut;
  }

  /// A list of several values: a check box per option, the same as on the site.
  Widget _several(BuildContext context, TemplateField f, String label, String value, String? error) {
    final t = Theme.of(context).textTheme;
    final on = chosen(f, value).toSet();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: t.labelLarge),
        Text(context.l.pfSeveral, style: t.bodySmall?.copyWith(color: Neutral.c600)),
        for (final o in f.options)
          CheckboxListTile(
            key: ValueKey('${f.code}-${o.code}'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            visualDensity: VisualDensity.compact,
            value: on.contains(o.code),
            onChanged: (v) => onChanged(f.code, toggle(f, value, o.code, v ?? false)),
            title: Text(pick(context.locale, o.nameKk, o.nameRu)),
          ),
        if (error != null) Text(error, style: t.bodySmall?.copyWith(color: Danger.ink)),
      ],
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

/// The label of a field: the name, cut if it must be, and the required mark,
/// which is never cut (UI-3).
class _FieldLabel extends StatelessWidget {
  const _FieldLabel({required this.name, required this.required});

  final String name;
  final bool required;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis)),
      if (required) const Text(' *'),
    ],
  );
}
