import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/format/money.dart';
import '../../../core/format/quantity.dart';
import '../../../core/l10n.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/common.dart';
import '../../../core/widgets/ui.dart';
import '../data/seller_offer_models.dart';

String levelLabel(AppLocalizations l, PriceLevel p) => switch (p) {
  PriceLevel.retail => l.levelRetail,
  PriceLevel.wholesale => l.levelWholesale,
  PriceLevel.largeWholesale => l.levelLargeWholesale,
};

String packKindLabel(AppLocalizations l, String kind) => switch (kind) {
  'coil' => l.packCoil,
  'reel' => l.packReel,
  'box' => l.packBox,
  'balloon' => l.packBalloon,
  'bucket' => l.packBucket,
  'canister' => l.packCanister,
  'pallet' => l.packPallet,
  'bag' => l.packBag,
  _ => kind,
};

/// A titled block of the form.
class OfferSection extends StatelessWidget {
  const OfferSection({super.key, required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      BlockTitle(title: title, padding: const EdgeInsets.fromLTRB(Space.xs, Space.lg, Space.xs, Space.sm)),
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      ),
    ],
  );
}

class LevelEditor {
  LevelEditor({this.enabled = true});

  bool enabled;
  final price = TextEditingController();
  final min = TextEditingController(text: '1');
  final step = TextEditingController(text: '1');
  String mode = 'piece';

  void fill(OfferLevel v) {
    price.text = v.priceTiyn == null ? '' : tiynToInput(v.priceTiyn!);
    min.text = v.minQuantity;
    step.text = v.stepQuantity;
    mode = v.saleMode.isEmpty ? 'piece' : v.saleMode;
  }

  OfferLevel toLevel() => OfferLevel(
    priceTiyn: parseTengeToTiyn(price.text),
    saleMode: mode,
    minQuantity: normalizeQuantity(min.text) ?? min.text.trim(),
    stepQuantity: normalizeQuantity(step.text) ?? step.text.trim(),
  );

  void dispose() {
    price.dispose();
    min.dispose();
    step.dispose();
  }
}

/// What is typed in an offer; the same for an offer and for the draft kept with
/// a catalogue request.
class OfferEditor {
  final sku = TextEditingController();
  final pack = TextEditingController();
  final packGtin = TextEditingController();
  final stock = TextEditingController(text: '0');
  final city = TextEditingController();
  String vat = '';
  String packKind = '';
  final levels = {
    PriceLevel.retail: LevelEditor(),
    PriceLevel.wholesale: LevelEditor(enabled: false),
    PriceLevel.largeWholesale: LevelEditor(enabled: false),
  };

  Iterable<TextEditingController> get controllers => [
    sku,
    pack,
    packGtin,
    stock,
    city,
    for (final c in levels.values) ...[c.price, c.min, c.step],
  ];

  void fill(SellerOfferInput o) {
    sku.text = o.sellerSku;
    pack.text = o.packSize;
    packKind = o.packKind;
    packGtin.text = o.packGtin;
    stock.text = o.stockQuantity;
    city.text = o.city;
    vat = o.vatStatus;
    for (final (level, v) in [
      (PriceLevel.retail, o.retail as OfferLevel?),
      (PriceLevel.wholesale, o.wholesale),
      (PriceLevel.largeWholesale, o.largeWholesale),
    ]) {
      if (v != null) {
        levels[level]!
          ..enabled = true
          ..fill(v);
      }
    }
  }

  /// Exact values; the server applies the rules. [packages]: kinds the category
  /// uses, when the category may have changed since the kind was chosen.
  SellerOfferInput input({List<String>? packages}) {
    OfferLevel? level(PriceLevel v) => levels[v]!.enabled ? levels[v]!.toLevel() : null;
    final hasPack = pack.text.trim().isNotEmpty;
    return SellerOfferInput(
      sellerSku: sku.text.trim(),
      vatStatus: vat,
      packSize: hasPack ? (normalizeQuantity(pack.text) ?? pack.text.trim()) : '',
      packKind: hasPack && (packages == null || packages.contains(packKind)) ? packKind : '',
      packGtin: hasPack ? packGtin.text.trim() : '',
      stockQuantity: normalizeQuantity(stock.text) ?? stock.text.trim(),
      city: city.text.trim(),
      retail: levels[PriceLevel.retail]!.toLevel(),
      wholesale: level(PriceLevel.wholesale),
      largeWholesale: level(PriceLevel.largeWholesale),
    );
  }

  void dispose() {
    for (final c in controllers) {
      c.dispose();
    }
  }
}

/// Article, VAT, city, stock, pack and price levels.
class OfferFields extends StatelessWidget {
  const OfferFields({
    super.key,
    required this.editor,
    required this.unit,
    required this.packages,
    required this.onChanged,
  });

  final OfferEditor editor;

  /// The name of the base unit; empty until a card is chosen.
  final String unit;

  /// Kinds of packs of the category.
  final List<String> packages;

  /// A choice in [editor] changed: rebuild.
  final VoidCallback onChanged;

  void _change(VoidCallback fn) {
    fn();
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final t = Theme.of(context).textTheme;
    // A kind saved before stays selectable.
    final kinds = [if (editor.packKind.isNotEmpty && !packages.contains(editor.packKind)) editor.packKind, ...packages];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OfferSection(
          title: l.offerBlockMain,
          children: [
            TextFormField(
              controller: editor.sku,
              maxLength: 64,
              decoration: InputDecoration(labelText: l.sellerSku, helperText: l.sellerSkuHelp),
            ),
            const SizedBox(height: Space.sm),
            Text(l.vat, style: t.labelLarge),
            const SizedBox(height: Space.xs),
            SegmentedButton<String>(
              emptySelectionAllowed: true,
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: 'with_vat', label: Text(l.withVat)),
                ButtonSegment(value: 'without_vat', label: Text(l.withoutVat)),
              ],
              selected: editor.vat.isEmpty ? {} : {editor.vat},
              onSelectionChanged: (v) => _change(() => editor.vat = v.isEmpty ? '' : v.first),
            ),
            const SizedBox(height: Space.md),
            TextFormField(
              controller: editor.city,
              maxLength: 100,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(labelText: l.city, counterText: ''),
            ),
          ],
        ),
        OfferSection(
          title: l.offerBlockStock,
          children: [
            _quantityField(
              context,
              editor.stock,
              l.stockLabel,
              required: true,
              helper: unit.isEmpty ? null : l.stockUnitHelp(unit),
            ),
            _quantityField(
              context,
              editor.pack,
              l.packSize,
              helper: unit.isEmpty ? l.packSizeHelp : l.packSizeUnitHelp(unit),
            ),
            if (kinds.isNotEmpty) ...[
              DropdownButtonFormField<String>(
                key: ValueKey('pack-kind-${kinds.join('-')}'),
                initialValue: kinds.contains(editor.packKind) ? editor.packKind : '',
                isExpanded: true,
                decoration: InputDecoration(labelText: l.packKind),
                items: [
                  DropdownMenuItem(value: '', child: Text(l.pfNotSet)),
                  for (final k in kinds) DropdownMenuItem(value: k, child: Text(packKindLabel(l, k))),
                ],
                onChanged: (v) => _change(() => editor.packKind = v ?? ''),
              ),
              const SizedBox(height: Space.md),
            ],
            TextFormField(
              controller: editor.packGtin,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(14)],
              decoration: InputDecoration(labelText: l.packGtin, helperText: l.packGtinHint, helperMaxLines: 3),
              validator: (v) {
                final s = (v ?? '').trim();
                return s.isEmpty || const {8, 12, 13, 14}.contains(s.length) ? null : l.gtinRule;
              },
            ),
          ],
        ),
        BlockTitle(
          title: l.offerBlockPrices,
          padding: const EdgeInsets.fromLTRB(Space.xs, Space.lg, Space.xs, Space.sm),
        ),
        for (final level in PriceLevel.values) _levelEditor(context, level),
      ],
    );
  }

  Widget _quantityField(
    BuildContext context,
    TextEditingController c,
    String label, {
    bool required = false,
    String? helper,
  }) {
    final l = context.l;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.md),
      child: TextFormField(
        controller: c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textInputAction: TextInputAction.next,
        decoration: InputDecoration(labelText: label, suffixText: unit, helperText: helper),
        validator: (v) {
          final s = (v ?? '').trim();
          if (s.isEmpty) return required ? l.required : null;
          return normalizeQuantity(s) == null ? l.quantityRule : null;
        },
      ),
    );
  }

  Widget _levelEditor(BuildContext context, PriceLevel level) {
    final l = context.l;
    final t = Theme.of(context).textTheme;
    final c = editor.levels[level]!;
    final retail = level == PriceLevel.retail;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.gap),
      child: Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (retail)
              Text(levelLabel(l, level), style: t.titleSmall)
            else
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(levelLabel(l, level), style: t.titleSmall),
                subtitle: Text(l.wholesalePrivate, style: t.bodySmall?.copyWith(color: Neutral.c600)),
                value: c.enabled,
                onChanged: (v) => _change(() => c.enabled = v),
              ),
            if (c.enabled) ...[
              const SizedBox(height: Space.sm),
              TextFormField(
                controller: c.price,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(labelText: l.pricePerUnit(unit.isEmpty ? '—' : unit), suffixText: '₸'),
                validator: (v) {
                  final s = (v ?? '').trim();
                  if (s.isEmpty) return retail ? null : l.required;
                  return parseTengeToTiyn(s) == null ? l.priceRule : null;
                },
              ),
              const SizedBox(height: Space.md),
              Text(l.saleMode, style: t.labelLarge),
              const SizedBox(height: Space.xs),
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: 'piece', label: Text(l.byPiece)),
                  ButtonSegment(value: 'pack', label: Text(l.byPack)),
                ],
                selected: {c.mode},
                onSelectionChanged: (v) => _change(() => c.mode = v.first),
              ),
              const SizedBox(height: Space.md),
              _quantityField(context, c.min, l.minQuantityLabel, required: true),
              _quantityField(context, c.step, l.stepQuantityLabel, required: true),
            ],
          ],
        ),
      ),
    );
  }
}
