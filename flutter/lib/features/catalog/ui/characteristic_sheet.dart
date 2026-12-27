import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../core/l10n.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/widgets/ui.dart';
import '../data/catalog_models.dart';
import '../data/catalog_repository.dart';
import '../data/facets.dart';

/// Values shown before "show more", as on the site.
const _shown = 6;

/// Filters by the characteristics of the chosen category, the same as the
/// site's «Характеристики» block: the main ones at once, the others under
/// "more"; the counts follow every choice. null: the sheet was dismissed.
Future<Attrs?> showCharacteristicSheet(BuildContext context, ProductQuery query) {
  return showModalBottomSheet<Attrs>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _CharacteristicSheet(query: query),
  );
}

String facetName(BuildContext context, Facet f) {
  final unit = pick(context.locale, f.unitKk, f.unitRu);
  final name = pick(context.locale, f.nameKk, f.nameRu);
  return unit.isEmpty ? name : '$name, $unit';
}

class _CharacteristicSheet extends ConsumerStatefulWidget {
  const _CharacteristicSheet({required this.query});

  final ProductQuery query;

  @override
  ConsumerState<_CharacteristicSheet> createState() => _CharacteristicSheetState();
}

class _CharacteristicSheetState extends ConsumerState<_CharacteristicSheet> {
  late Attrs _draft = widget.query.attrs;
  bool _more = false;

  /// The last counts, kept while the next ones load so the list does not jump.
  Facets? _last;

  void _change(Attrs next) => setState(() => _draft = next);

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final t = Theme.of(context).textTheme;
    final state = ref.watch(facetsProvider(widget.query.copyWith(attrs: _draft)));
    final facets = state.value ?? _last;
    if (state.value != null) _last = state.value;

    Widget body(ScrollController scroll) {
      if (facets == null) {
        return state.hasError
            ? ErrorView(error: state.error!, compact: true, onRetry: () => ref.invalidate(facetsProvider))
            : ListView(children: [for (var i = 0; i < 6; i++) const RowSkeleton()]);
      }
      final offered = facets.facets.where((f) => f.count > 0 || f.selected).toList();
      if (offered.isEmpty) {
        return ListView(
          controller: scroll,
          children: [Padding(padding: const EdgeInsets.all(Space.page), child: Text(l.facetsNone))],
        );
      }
      final primary = offered.where((f) => f.primary).toList();
      final secondary = offered.where((f) => !f.primary).toList();
      final pinned = secondary.any((f) => f.selected);
      return ListView(
        controller: scroll,
        padding: const EdgeInsets.only(bottom: Space.md),
        children: [
          for (final f in primary) _FacetSection(facet: f, attrs: _draft, onChange: _change),
          if (_more || pinned)
            for (final f in secondary) _FacetSection(facet: f, attrs: _draft, onChange: _change),
          if (secondary.isNotEmpty && !pinned)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.sm),
                child: TextButton(
                  onPressed: () => setState(() => _more = !_more),
                  child: Text(_more ? l.characteristicsLess : l.characteristicsMore(secondary.length)),
                ),
              ),
            ),
        ],
      );
    }

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (context, scroll) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.sm),
            child: Row(
              children: [
                Expanded(child: Text(l.characteristics, style: t.titleLarge)),
                TextButton(onPressed: () => _change(const {}), child: Text(l.resetFilters)),
              ],
            ),
          ),
          const Divider(),
          Expanded(child: body(scroll)),
          BottomActionBar(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (facets != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Space.sm),
                    child: Text(
                      l.foundCount(facets.total),
                      textAlign: TextAlign.center,
                      style: t.bodySmall?.copyWith(color: Neutral.c600),
                    ),
                  ),
                FilledButton(
                  key: const ValueKey('characteristics-apply'),
                  onPressed: () => Navigator.of(context).pop(_draft),
                  child: Text(l.showResults),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FacetSection extends StatelessWidget {
  const _FacetSection({required this.facet, required this.attrs, required this.onChange});

  final Facet facet;
  final Attrs attrs;
  final void Function(Attrs) onChange;

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: ValueKey('facet-${facet.code}'),
      padding: const EdgeInsets.fromLTRB(Space.page, Space.md, Space.page, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(facetName(context, facet), style: Theme.of(context).textTheme.titleSmall),
          switch (facet.kind) {
            'number' => _RangeFacet(facet: facet, attrs: attrs, onChange: onChange),
            'boolean' => _YesNoFacet(facet: facet, attrs: attrs, onChange: onChange),
            _ => _ListFacet(facet: facet, attrs: attrs, onChange: onChange),
          },
        ],
      ),
    );
  }
}

Widget _check(
  BuildContext context, {
  required Key key,
  required String label,
  required int count,
  required bool value,
  required ValueChanged<bool> onChanged,
}) => CheckboxListTile(
  key: key,
  contentPadding: EdgeInsets.zero,
  controlAffinity: ListTileControlAffinity.leading,
  visualDensity: VisualDensity.compact,
  value: value,
  onChanged: (v) => onChanged(v ?? false),
  title: Text(label),
  secondary: Text('$count', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Neutral.c500)),
);

/// Check boxes with counts; values no card has are left out unless chosen.
class _ListFacet extends StatefulWidget {
  const _ListFacet({required this.facet, required this.attrs, required this.onChange});

  final Facet facet;
  final Attrs attrs;
  final void Function(Attrs) onChange;

  @override
  State<_ListFacet> createState() => _ListFacetState();
}

class _ListFacetState extends State<_ListFacet> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final f = widget.facet;
    final chosen = chosenValues(widget.attrs, f.code).toSet();
    final shown = f.options.where((o) => o.count > 0 || chosen.contains(o.code)).toList();
    final visible = _all ? shown : shown.take(_shown);
    String label(FacetOption o) =>
        f.kind == 'values' ? o.code.replaceAll('.', ',') : pick(context.locale, o.nameKk, o.nameRu);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final o in visible)
          _check(
            context,
            key: ValueKey('facet-${f.code}-${o.code}'),
            label: label(o),
            count: o.count,
            value: chosen.contains(o.code),
            onChanged: (on) => widget.onChange(toggleValue(widget.attrs, f, o.code, on)),
          ),
        if (shown.length > _shown)
          TextButton(
            onPressed: () => setState(() => _all = !_all),
            child: Text(_all ? l.valuesLess : l.valuesMore(shown.length - _shown)),
          ),
      ],
    );
  }
}

class _YesNoFacet extends StatelessWidget {
  const _YesNoFacet({required this.facet, required this.attrs, required this.onChange});

  final Facet facet;
  final Attrs attrs;
  final void Function(Attrs) onChange;

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final current = attrs['b.${facet.code}'] ?? '';
    return Column(
      children: [
        for (final (value, label, count) in [('true', l.pfYes, facet.trueCount), ('false', l.pfNo, facet.falseCount)])
          _check(
            context,
            key: ValueKey('facet-${facet.code}-$value'),
            label: label,
            count: count,
            value: current == value,
            onChanged: (on) => onChange(setBool(attrs, facet.code, on ? value : '')),
          ),
      ],
    );
  }
}

/// From – to in the unit of the characteristic; applied a moment after typing
/// stops, so the counts are not asked on every key.
class _RangeFacet extends StatefulWidget {
  const _RangeFacet({required this.facet, required this.attrs, required this.onChange});

  final Facet facet;
  final Attrs attrs;
  final void Function(Attrs) onChange;

  @override
  State<_RangeFacet> createState() => _RangeFacetState();
}

class _RangeFacetState extends State<_RangeFacet> {
  late final _min = TextEditingController(text: (widget.attrs['min.${widget.facet.code}'] ?? '').replaceAll('.', ','));
  late final _max = TextEditingController(text: (widget.attrs['max.${widget.facet.code}'] ?? '').replaceAll('.', ','));
  Timer? _wait;
  bool _invalid = false;

  @override
  void dispose() {
    _wait?.cancel();
    _min.dispose();
    _max.dispose();
    super.dispose();
  }

  void _typed(String _) {
    _wait?.cancel();
    _wait = Timer(const Duration(milliseconds: 500), () {
      final lo = decimal(_min.text);
      final hi = decimal(_max.text);
      final bad = lo == null || hi == null || (lo.isNotEmpty && hi.isNotEmpty && double.parse(lo) > double.parse(hi));
      if (!mounted) return;
      setState(() => _invalid = bad);
      if (!bad) widget.onChange(setRange(widget.attrs, widget.facet.code, lo, hi));
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final f = widget.facet;
    final unit = pick(context.locale, f.unitKk, f.unitRu);
    InputDecoration deco(String label, String? hint) => InputDecoration(
      labelText: label,
      hintText: hint,
      suffixText: unit.isEmpty ? null : unit,
      errorText: _invalid ? '' : null,
      errorStyle: const TextStyle(height: 0, fontSize: 0),
    );
    const keyboard = TextInputType.numberWithOptions(decimal: true, signed: true);
    return Padding(
      padding: const EdgeInsets.only(top: Space.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: ValueKey('facet-${f.code}-min'),
                  controller: _min,
                  keyboardType: keyboard,
                  decoration: deco(l.rangeMin, f.min == null ? null : l.rangeFrom(f.min!.replaceAll('.', ','))),
                  onChanged: _typed,
                ),
              ),
              const SizedBox(width: Space.sm),
              Expanded(
                child: TextField(
                  key: ValueKey('facet-${f.code}-max'),
                  controller: _max,
                  keyboardType: keyboard,
                  decoration: deco(l.rangeMax, f.max == null ? null : l.rangeTo(f.max!.replaceAll('.', ','))),
                  onChanged: _typed,
                ),
              ),
            ],
          ),
          if (_invalid)
            Padding(
              padding: const EdgeInsets.only(top: Space.xs),
              child: Text(l.rangeInvalid, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Danger.ink)),
            ),
        ],
      ),
    );
  }
}
