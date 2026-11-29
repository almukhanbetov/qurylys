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
                AspectRatio(
                  aspectRatio: 16 / 10,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: ProductImage(categorySlug: p.category.slug, iconSize: 72, radius: Radii.lg),
                      ),
                      if (p.isDemo) const Positioned(left: Space.sm, top: Space.sm, child: DemoBadge()),
                    ],
                  ),
                ),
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
        // Price: only when there is a publicly available offer.
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.page),
          child: Panel(
            child: p.minPrice != null
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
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
                    ],
                  )
                : Row(
                    children: [
                      const Icon(Icons.sell_outlined, color: Neutral.c500),
                      const SizedBox(width: Space.md),
                      Expanded(child: Text(l.noPublicPrice, style: t.bodyLarge)),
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
              onTap: () => context.push('/catalog/products?category=${Uri.encodeComponent(category.slug)}'),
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
                for (final a in p.attributes) SpecRow(label: pick(loc, a.nameKk, a.nameRu), value: a.value),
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
            onTap: () => context.push('/catalog/products?category=${Uri.encodeComponent(path[i].slug)}'),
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

class _Offers extends ConsumerWidget {
  const _Offers({required this.productId, required this.unit});

  final int productId;
  final String unit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l;
    final offers = ref.watch(productOffersProvider(productId));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.page),
      child: switch (offers) {
        AsyncData(:final value) when value.isEmpty => Panel(
          child: Row(
            children: [
              const Icon(Icons.storefront_outlined, color: Neutral.c500),
              const SizedBox(width: Space.md),
              Expanded(child: Text(l.noOffers)),
            ],
          ),
        ),
        AsyncData(:final value) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (value.any((o) => o.demo)) ...[SoonNote(text: l.demoOffersNote), const SizedBox(height: Space.gap)],
            for (final o in value) ...[_OfferTile(offer: o, unit: unit), const SizedBox(height: Space.gap)],
          ],
        ),
        AsyncError(:final error) => ErrorView(
          error: error,
          compact: true,
          onRetry: () => ref.invalidate(productOffersProvider(productId)),
        ),
        _ => const SkeletonBox(width: double.infinity, height: 120, radius: Radii.lg),
      },
    );
  }
}

class _OfferTile extends StatelessWidget {
  const _OfferTile({required this.offer, required this.unit});

  final PublicOffer offer;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final t = Theme.of(context).textTheme;
    final o = offer;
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
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(o.supplierName, style: t.titleSmall),
                    if (city != null) Text(city, style: t.bodySmall?.copyWith(color: Neutral.c600)),
                  ],
                ),
              ),
              if (o.demo) const DemoBadge(),
            ],
          ),
          const SizedBox(height: Space.sm),
          Text('${o.price.format()} / $u', style: t.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: Space.xs),
          _Fact(icon: Icons.shopping_bag_outlined, text: l.minOrder('${formatQuantity(o.minOrderQuantity)} $u')),
          _Fact(
            icon: o.isAvailable ? Icons.check_circle_outline_rounded : Icons.error_outline_rounded,
            color: o.isAvailable ? Brand.c700 : Danger.ink,
            text: o.isAvailable ? l.inStockQty('${formatQuantity(o.stockQuantity)} $u') : l.notEnoughStock,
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
