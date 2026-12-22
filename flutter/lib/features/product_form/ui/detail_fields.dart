import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../core/l10n.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/state_views.dart';
import '../data/product_details.dart';
import '../data/product_form_repository.dart';

/// The typed text of [ProductDetails].
class DetailsEditor {
  final manufacturer = TextEditingController();
  final mpn = TextEditingController();
  final net = TextEditingController();
  final gross = TextEditingController();
  final length = TextEditingController();
  final width = TextEditingController();
  final height = TextEditingController();
  String? countryCode;

  void fill(ProductDetails d) {
    String weight(int? g) => g == null ? '' : kilograms(g);
    manufacturer.text = d.manufacturer;
    mpn.text = d.mpn;
    countryCode = d.countryCode;
    net.text = weight(d.netWeightG);
    gross.text = weight(d.grossWeightG);
    length.text = '${d.lengthMm ?? ''}';
    width.text = '${d.widthMm ?? ''}';
    height.text = '${d.heightMm ?? ''}';
  }

  /// The form is validated first, so a wrong number never gets here.
  ProductDetails value() => ProductDetails(
    manufacturer: manufacturer.text.trim(),
    countryCode: countryCode,
    mpn: mpn.text.trim(),
    netWeightG: grams(net.text),
    grossWeightG: grams(gross.text),
    lengthMm: millimetres(length.text),
    widthMm: millimetres(width.text),
    heightMm: millimetres(height.text),
  );

  void dispose() {
    for (final c in [manufacturer, mpn, net, gross, length, width, height]) {
      c.dispose();
    }
  }
}

/// Manufacturer, country and the manufacturer's article.
class OriginFields extends ConsumerWidget {
  const OriginFields({super.key, required this.editor, required this.onCountry});

  final DetailsEditor editor;
  final ValueChanged<String?> onCountry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l;
    final countries = ref.watch(countriesProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          controller: editor.manufacturer,
          maxLength: 200,
          decoration: InputDecoration(
            labelText: l.pfManufacturer,
            helperText: l.pfManufacturerHint,
            helperMaxLines: 3,
            counterText: '',
          ),
        ),
        const SizedBox(height: Space.md),
        switch (countries) {
          AsyncData(:final value) => DropdownButtonFormField<String>(
            key: const ValueKey('country'),
            initialValue: value.any((c) => c.code == editor.countryCode) ? editor.countryCode : '',
            isExpanded: true,
            decoration: InputDecoration(labelText: l.pfCountry),
            items: [
              DropdownMenuItem(value: '', child: Text(l.pfNotSet)),
              for (final c in value)
                DropdownMenuItem(
                  value: c.code,
                  child: Text(pick(context.locale, c.nameKk, c.nameRu), overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => onCountry(v == null || v.isEmpty ? null : v),
          ),
          AsyncError(:final error) => ErrorView(
            error: error,
            compact: true,
            onRetry: () => ref.invalidate(countriesProvider),
          ),
          _ => const LinearProgressIndicator(),
        },
        const SizedBox(height: Space.md),
        TextFormField(
          controller: editor.mpn,
          maxLength: 64,
          decoration: InputDecoration(labelText: l.pfMpn, helperText: l.pfMpnHint, helperMaxLines: 3, counterText: ''),
        ),
      ],
    );
  }
}

/// Weights in kilograms and sides of the package in millimetres.
class SizeFields extends StatelessWidget {
  const SizeFields({super.key, required this.editor});

  final DetailsEditor editor;

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    Widget number(TextEditingController c, String label, String unit, int? Function(String) parse, String error) =>
        Padding(
          padding: const EdgeInsets.only(top: Space.md),
          child: TextFormField(
            controller: c,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: label, suffixText: unit, errorMaxLines: 3),
            validator: (v) => (v ?? '').trim().isEmpty || parse(v!) != null ? null : error,
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l.pfSizeHint, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Neutral.c600)),
        number(editor.net, l.pfNetWeight, l.pfKg, grams, l.errNetWeight),
        number(editor.gross, l.pfGrossWeight, l.pfKg, grams, l.errGrossWeight),
        number(editor.length, l.pfLength, l.pfMm, millimetres, l.errPackageSide),
        number(editor.width, l.pfWidth, l.pfMm, millimetres, l.errPackageSide),
        number(editor.height, l.pfHeight, l.pfMm, millimetres, l.errPackageSide),
      ],
    );
  }
}

/// Filled-in details as label and value, in the order of the form.
List<(String, String)> detailRows(AppLocalizations l, ProductDetails d, String country) {
  String weight(int? g) => g == null ? '' : '${kilograms(g)} ${l.pfKg}';
  final sides = [d.lengthMm, d.widthMm, d.heightMm];
  return [
    (l.pfManufacturer, d.manufacturer),
    (l.pfCountry, country),
    (l.pfMpn, d.mpn),
    (l.pfNetWeight, weight(d.netWeightG)),
    (l.pfGrossWeight, weight(d.grossWeightG)),
    (l.pfSize, sides.any((s) => s != null) ? '${sides.map((s) => s ?? '—').join(' × ')} ${l.pfMm}' : ''),
  ].where((r) => r.$2.isNotEmpty).toList();
}
