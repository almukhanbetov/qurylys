import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/app_providers.dart';
import '../../../core/format/quantity.dart';
import '../../../core/l10n.dart';
import '../../../core/labels.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/common.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/widgets/ui.dart';
import '../../product_form/ui/detail_fields.dart';
import '../data/catalog_models.dart';
import '../data/catalog_repository.dart';

/// The shared product card. Offers are the public ones the API returns; they
/// are listed for information only: there is no cart or order yet, so there
/// is no "buy" button.
class ProductDetailScreen extends ConsumerWidget {
  const ProductDetailScreen({super.key, required this.id});

  final int id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final product = ref.watch(productProvider(id));
    return Scaffold(
      appBar: AppBar(title: Text(context.l.product)),
      body: switch (product) {
        AsyncData(:final value) => RefreshIndicator(
          onRefresh: () {
            ref.invalidate(productOffersProvider(id));
            ref.invalidate(wholesaleProvider(id));
            return ref.refresh(productProvider(id).future);
          },
          child: _Body(product: value),
        ),
        AsyncError(:final error) => ErrorView(error: error, onRetry: () => ref.invalidate(productProvider(id))),
        _ => const _Skeleton(),
      },
    );
  }
}

class _Skeleton extends StatelessWidget {
  const _Skeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      children: const [
        ColoredBox(
          color: Colors.white,
          child: Padding(
            padding: EdgeInsets.all(Space.page),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AspectRatio(
                  aspectRatio: 16 / 10,
                  child: SkeletonBox(height: double.infinity, radius: Radii.lg),
                ),
                SizedBox(height: Space.lg),
                SkeletonBox(width: double.infinity, height: 20),
                SizedBox(height: Space.sm),
                SkeletonBox(width: 200, height: 20),
                SizedBox(height: Space.md),
                SkeletonBox(width: 140),
              ],
            ),
          ),
        ),
        SizedBox(height: Space.gap),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: Space.page),
          child: SkeletonBox(width: double.infinity, height: 96, radius: Radii.lg),
        ),
      ],
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.product});

  final ProductDetail product;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l;
    final t = Theme.of(context).textTheme;
    final loc = context.locale;
    final p = product;
    final description = pick(loc, p.descriptionKk, p.descriptionRu);
    final unit = unitLabel(l, p.unit);
    final category = p.categoryPath.isNotEmpty ? p.categoryPath.last : p.category;

    return ListView(
      padding: const EdgeInsets.only(bottom: Space.xl),
      children: [
        // Image, name and identifiers.
        ColoredBox(
          color: Colors.white,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.page, Space.md, Space.page, Space.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Photos(product: p),
                if (p.categoryPath.isNotEmpty) ...[
                  const SizedBox(height: Space.sm),
                  _Breadcrumbs(path: p.categoryPath),
                ],
                const SizedBox(height: Space.xs),
                Text(pick(loc, p.nameKk, p.nameRu), style: t.headlineSmall),
                const SizedBox(height: Space.sm),
                Text(
                  ['${l.catalogNo}: ${p.catalogNo}', if (p.gtin != null) '${l.gtin}: ${p.gtin}'].join('  ·  '),
                  style: t.bodySmall?.copyWith(color: Neutral.c600),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: Space.gap),
        // Price "from": real offers only; demo prices apart, labelled (R7).
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.page),
          child: Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (p.minPrice != null) ...[
                  Text(l.fromPrice, style: t.bodySmall?.copyWith(color: Neutral.c600)),
                  Text(
                    '${p.minPrice!.format()} / $unit',
                    style: t.headlineMedium?.copyWith(color: Neutral.c900, fontWeight: FontWeight.w800),
                  ),
                  if (p.offerCount > 0) ...[
                    const SizedBox(height: 2),
                    Text(l.offerCount(p.offerCount), style: t.bodyMedium?.copyWith(color: Brand.c700)),
                  ],
                  const SizedBox(height: Space.sm),
                  Text(l.retailPriceNote, style: t.bodySmall?.copyWith(color: Neutral.c600)),
                ] else
                  Row(
                    children: [
                      const Icon(Icons.sell_outlined, color: Neutral.c500),
                      const SizedBox(width: Space.md),
                      Expanded(child: Text(l.noPublicPrice, style: t.bodyLarge)),
                    ],
                  ),
                if (p.demoMinPrice != null) ...[
                  const Divider(height: Space.xl),
                  Wrap(
                    spacing: Space.sm,
                    runSpacing: Space.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const DemoBadge(),
                      Text(
                        '${l.demoPriceFrom(p.demoMinPrice!.format())} / $unit',
                        style: t.bodyMedium?.copyWith(color: Neutral.c700),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        // Brand and category as links.
        const SizedBox(height: Space.gap),
        RowGroup(
          children: [
            if (p.brand != null && p.brand!.isNotEmpty)
              NavRow(
                icon: Icons.sell_outlined,
                title: p.brand!,
                subtitle: l.brand,
                onTap: p.brandId == null ? null : () => context.push('/brands/${p.brandId}'),
                showChevron: p.brandId != null,
              ),
            NavRow(
              icon: categoryIcon(category.slug),
              title: pick(loc, category.nameKk, category.nameRu),
              subtitle: l.category,
              onTap: () => openCategory(context, category.slug),
            ),
          ],
        ),
        BlockTitle(title: l.characteristics),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.page),
          child: Panel(
            padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.xs),
            child: Column(
              children: _divided([
                SpecRow(label: l.unit, value: unit),
                SpecRow(label: l.catalogNo, value: p.catalogNo),
                SpecRow(label: l.gtin, value: p.gtin ?? l.gtinNotConfirmed),
                for (final (label, value) in detailRows(
                  l,
                  p.details,
                  p.country == null ? '' : pick(loc, p.country!.nameKk, p.country!.nameRu),
                ))
                  SpecRow(label: label, value: value),
                for (final a in p.attributes)
                  SpecRow(label: pick(loc, a.nameKk, a.nameRu), value: pick(loc, a.valueKk, a.valueRu)),
              ]),
            ),
          ),
        ),
        if (description.isNotEmpty) ...[
          BlockTitle(title: l.description),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.page),
            child: Panel(child: Text(description, style: t.bodyLarge)),
          ),
        ],
        BlockTitle(title: l.offers),
        _Offers(productId: p.id, unit: p.unit),
      ],
    );
  }
}

List<Widget> _divided(List<Widget> rows) => [
  for (var i = 0; i < rows.length; i++) ...[if (i > 0) const Divider(), rows[i]],
];

/// The main photo and the others below it; a neutral area without photos.
class _Photos extends StatefulWidget {
  const _Photos({required this.product});

  final ProductDetail product;

  @override
  State<_Photos> createState() => _PhotosState();
}

class _PhotosState extends State<_Photos> {
  int _chosen = 0;

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    final ids = p.imageIds;
    final i = _chosen < ids.length ? _chosen : 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AspectRatio(
          aspectRatio: ids.isEmpty ? 16 / 10 : 4 / 3,
          child: Stack(
            children: [
              Positioned.fill(
                child: Semantics(
                  label: ids.isEmpty ? null : context.l.pfPhotoAlt(i + 1),
                  image: ids.isNotEmpty,
                  child: ProductImage(
                    categorySlug: p.category.slug,
                    iconSize: 72,
                    radius: Radii.lg,
                    imageId: ids.isEmpty ? null : ids[i],
                    thumb: false,
                  ),
                ),
              ),
              if (p.isDemo) const Positioned(left: Space.sm, top: Space.sm, child: DemoBadge()),
            ],
          ),
        ),
        if (ids.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: Space.sm),
            child: Wrap(
              spacing: Space.sm,
              children: [
                for (final (n, id) in ids.indexed)
                  Semantics(
                    button: true,
                    selected: n == i,
                    label: context.l.pfPhotoAlt(n + 1),
                    child: InkWell(
                      onTap: () => setState(() => _chosen = n),
                      child: Container(
                        width: 56,
                        height: 56,
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          border: Border.all(color: n == i ? Brand.c700 : Surfaces.line, width: n == i ? 2 : 1),
                          borderRadius: BorderRadius.circular(Radii.sm),
                        ),
                        child: ProductImage(imageId: id, iconSize: 22, radius: Radii.xs),
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Opens the products of a category from the card. The card is a page of the
/// root navigator, above the tabs, and go_router shows an empty page when a
/// list of the «Каталог» tab is pushed on top of it. So the card is closed and
/// the list opened in its place: «Назад» returns to the screen the card was
/// opened from, with its search and filters. A card opened with nothing under
/// it (a link) opens the tab with the list instead.
void openCategory(BuildContext context, String slug) {
  final to = '/catalog/products?category=${Uri.encodeComponent(slug)}';
  final router = GoRouter.of(context);
  if (router.canPop()) {
    router.pop();
    router.push(to);
  } else {
    router.go(to);
  }
}

class _Breadcrumbs extends StatelessWidget {
  const _Breadcrumbs({required this.path});

  final List<CategoryRef> path;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (var i = 0; i < path.length; i++) ...[
          if (i > 0) const Icon(Icons.chevron_right_rounded, size: 16, color: Neutral.c400),
          InkWell(
            borderRadius: BorderRadius.circular(Radii.xs),
            onTap: () => openCategory(context, path[i].slug),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: minTap),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Center(
                  widthFactor: 1,
                  child: Text(
                    pick(context.locale, path[i].nameKk, path[i].nameRu),
                    style: t.bodySmall?.copyWith(color: Brand.c700, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _Offers extends ConsumerStatefulWidget {
  const _Offers({required this.productId, required this.unit});

  final int productId;
  final String unit;

  @override
  ConsumerState<_Offers> createState() => _OffersState();
}

class _OffersState extends ConsumerState<_Offers> {
  PriceTier _level = PriceTier.retail;

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final t = Theme.of(context).textTheme;
    final offers = ref.watch(productOffersProvider(widget.productId));
    final access = ref.watch(wholesaleProvider(widget.productId));
    final open = access.value is WholesaleOpen ? access.value! as WholesaleOpen : null;
    final level = open == null ? PriceTier.retail : _level;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.page),
      child: switch (offers) {
        AsyncData(:final value) => () {
          final real = value.where((o) => !o.demo).toList();
          final demo = value.where((o) => o.demo).toList();
          final rows = compareOffers(real, level, open?.prices);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (real.isEmpty)
                Panel(
                  child: Row(
                    children: [
                      const Icon(Icons.storefront_outlined, color: Neutral.c500),
                      const SizedBox(width: Space.md),
                      Expanded(child: Text(l.noOffers)),
                    ],
                  ),
                )
              else ...[
                _LevelPicker(
                  level: level,
                  access: access,
                  onChanged: (v) => setState(() => _level = v),
                  onRetry: () => ref.invalidate(wholesaleProvider(widget.productId)),
                ),
                const SizedBox(height: Space.gap),
                for (final (i, r) in rows.indexed) ...[
                  _OfferTile(
                    offer: r.offer,
                    level: r.level,
                    unit: widget.unit,
                    best: i == 0 && r.level != null && r.level!.inStock,
                  ),
                  const SizedBox(height: Space.gap),
                ],
                Text(l.deliveryNotIncluded, style: t.bodySmall?.copyWith(color: Neutral.c600)),
              ],
              if (demo.isNotEmpty) ...[
                const SizedBox(height: Space.lg),
                Row(
                  children: [
                    Flexible(child: Text(l.demoOffersTitle, style: t.titleMedium)),
                    const SizedBox(width: Space.sm),
                    const DemoBadge(),
                  ],
                ),
                const SizedBox(height: Space.xs),
                SoonNote(text: l.demoOffersNote),
                const SizedBox(height: Space.gap),
                for (final o in demo) ...[
                  _OfferTile(offer: o, level: o.retail, unit: widget.unit, best: false),
                  const SizedBox(height: Space.gap),
                ],
              ],
            ],
          );
        }(),
        AsyncError(:final error) => ErrorView(
          error: error,
          compact: true,
          onRetry: () => ref.invalidate(productOffersProvider(widget.productId)),
        ),
        _ => const SkeletonBox(width: double.infinity, height: 120, radius: Radii.lg),
      },
    );
  }
}

/// РРЦ is public; wholesale levels open only for the selected verified buyer
/// company. The hint says why they are closed.
class _LevelPicker extends StatelessWidget {
  const _LevelPicker({required this.level, required this.access, required this.onChanged, required this.onRetry});

  final PriceTier level;
  final AsyncValue<WholesaleAccess> access;
  final ValueChanged<PriceTier> onChanged;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final t = Theme.of(context).textTheme;
    final a = access.value;
    final open = a is WholesaleOpen;
    final hint = switch (access) {
      AsyncError() => null,
      _ => switch (a) {
        WholesaleOpen(:final companyName) => l.wholesaleFor(companyName),
        WholesaleGuest() => l.wholesaleGuest,
        WholesaleNotAllowed() => l.wholesaleNotAllowed,
        null => null,
      },
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l.priceLevel, style: t.labelMedium?.copyWith(color: Neutral.c600)),
        const SizedBox(height: Space.xs),
        SegmentedButton<PriceTier>(
          showSelectedIcon: false,
          // One line per label, scaled down when narrow: a word is never broken
          // (Kazakh labels are long at large system text).
          segments: [
            for (final (v, text) in [
              (PriceTier.retail, l.levelRetail),
              (PriceTier.wholesale, l.levelWholesale),
              (PriceTier.largeWholesale, l.levelLargeWholesale),
            ])
              ButtonSegment(
                value: v,
                enabled: v == PriceTier.retail || open,
                label: FittedBox(fit: BoxFit.scaleDown, child: Text(text, maxLines: 1)),
              ),
          ],
          selected: {level},
          onSelectionChanged: (v) => onChanged(v.first),
        ),
        if (access.hasError) ...[
          const SizedBox(height: Space.xs),
          Row(
            children: [
              Expanded(
                child: Text(l.errorTitle, style: t.bodySmall?.copyWith(color: Neutral.c600)),
              ),
              TextButton(onPressed: onRetry, child: Text(l.retry)),
            ],
          ),
        ] else if (hint != null) ...[
          const SizedBox(height: Space.xs),
          Text(hint, style: t.bodySmall?.copyWith(color: Neutral.c600)),
          if (a is WholesaleGuest)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(onPressed: () => context.push('/login'), child: Text(l.signIn)),
            ),
        ],
      ],
    );
  }
}

class _OfferTile extends StatelessWidget {
  const _OfferTile({required this.offer, required this.level, required this.unit, required this.best});

  final PublicOffer offer;
  final PriceLevel? level;
  final String unit;
  final bool best;

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final t = Theme.of(context).textTheme;
    final o = offer;
    final lv = level;
    final u = unitLabel(l, unit);
    final terms = pick(context.locale, o.deliveryTermsKk, o.deliveryTermsRu);
    final city = o.city ?? o.supplierCity;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: InkWell(
                  onTap: o.supplierVerified ? () => context.push('/suppliers/${o.supplierId}') : null,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        o.supplierName,
                        style: t.titleSmall?.copyWith(color: o.supplierVerified ? Brand.c800 : null),
                      ),
                      if (o.supplierVerified) Text(l.verifiedSupplier, style: t.bodySmall?.copyWith(color: Brand.c700)),
                      if (city != null) Text(city, style: t.bodySmall?.copyWith(color: Neutral.c600)),
                    ],
                  ),
                ),
              ),
              if (o.demo) const DemoBadge() else if (best) _BestBadge(text: l.bestPrice),
            ],
          ),
          const SizedBox(height: Space.sm),
          if (o.demo) Text(l.demoPriceLabel, style: t.labelSmall?.copyWith(color: Neutral.c600)),
          if (lv == null)
            Text(l.levelUnavailable, style: t.bodyLarge?.copyWith(color: Neutral.c600))
          else ...[
            Text('${lv.price.format()} / $u', style: t.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
            if (lv.packPrice != null && o.packSize.isNotEmpty)
              Text(
                '${l.packPriceLabel} (${formatQuantity(o.packSize)} $u): ${lv.packPrice!.format()}',
                style: t.bodyMedium?.copyWith(color: Neutral.c700),
              ),
            const SizedBox(height: Space.xs),
            _Fact(
              icon: Icons.shopping_bag_outlined,
              text: [
                l.minOrder('${formatQuantity(lv.minQuantity)} $u'),
                l.stepQty('${formatQuantity(lv.stepQuantity)} $u'),
                if (lv.saleMode == 'pack') l.byPack,
              ].join(' · '),
            ),
            if (lv.minTotal != null)
              _Fact(icon: Icons.calculate_outlined, text: '${l.minTotalLabel}: ${lv.minTotal!.format()}'),
            _Fact(
              icon: lv.inStock ? Icons.check_circle_outline_rounded : Icons.error_outline_rounded,
              color: lv.inStock ? Brand.c700 : Danger.ink,
              text: lv.inStock ? l.inStockQty('${formatQuantity(o.stockQuantity)} $u') : l.notEnoughStock,
            ),
          ],
          if (o.vatStatus != null)
            _Fact(
              icon: Icons.receipt_long_outlined,
              text: '${l.vat}: ${o.vatStatus == 'with_vat' ? l.withVat : l.withoutVat}',
            ),
          if (o.deliveryAvailable)
            _Fact(
              icon: Icons.local_shipping_outlined,
              text: o.deliveryDaysMin != null
                  ? l.deliveryDays(o.deliveryDaysMin!, o.deliveryDaysMax ?? o.deliveryDaysMin!)
                  : l.deliveryAvailable,
            ),
          if (terms.isNotEmpty) ...[
            const SizedBox(height: Space.xs),
            Text(terms, style: t.bodySmall?.copyWith(color: Neutral.c600)),
          ],
        ],
      ),
    );
  }
}

class _BestBadge extends StatelessWidget {
  const _BestBadge({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: 2),
    decoration: BoxDecoration(color: Brand.c50, borderRadius: BorderRadius.circular(Radii.sm)),
    child: Text(
      text,
      style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Brand.c800, fontWeight: FontWeight.w700),
    ),
  );
}

class _Fact extends StatelessWidget {
  const _Fact({required this.icon, required this.text, this.color = Neutral.c700});

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: Space.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: Space.sm),
          Expanded(
            child: Text(text, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: color)),
          ),
        ],
      ),
    );
  }
}
