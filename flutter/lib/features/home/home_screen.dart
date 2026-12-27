import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/app_providers.dart';
import '../../core/l10n.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/state_views.dart';
import '../../core/widgets/ui.dart';
import '../catalog/data/catalog_models.dart';
import '../catalog/data/catalog_repository.dart';
import '../catalog/ui/product_card.dart';

/// Home: logo and search, category tiles, new products, brands and suppliers.
/// Every block comes from the public API; empty blocks are hidden, nothing is
/// invented (no promotions, ratings or counters).
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l;
    final tree = ref.watch(categoryTreeProvider);
    final newest = ref.watch(newestProductsProvider);
    final brands = ref.watch(homeBrandsProvider).value?.items ?? const <PublicBrand>[];
    final suppliers = ref.watch(homeSuppliersProvider).value?.items ?? const <PublicSupplier>[];

    return Scaffold(
      body: RefreshIndicator(
        edgeOffset: 120,
        onRefresh: () {
          ref.invalidate(newestProductsProvider);
          ref.invalidate(homeBrandsProvider);
          ref.invalidate(homeSuppliersProvider);
          return ref.refresh(categoryTreeProvider.future);
        },
        child: CustomScrollView(
          key: const PageStorageKey('home'),
          slivers: [
            SliverAppBar(
              pinned: true,
              toolbarHeight: 52,
              title: const BrandMark(),
              bottom: PreferredSize(
                preferredSize: const Size.fromHeight(60),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.md),
                  child: SearchEntry(onTap: () => context.push('/catalog/products?focus=1')),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: _CategoryGrid(tree: tree, onRetry: () => ref.invalidate(categoryTreeProvider)),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Space.page, Space.gap, Space.page, 0),
                child: _Shortcuts(),
              ),
            ),
            SliverToBoxAdapter(
              child: BlockTitle(title: l.newProducts, action: l.all, onAction: () => context.push('/catalog/products')),
            ),
            _newest(context, ref, newest),
            if (brands.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: BlockTitle(title: l.brands, action: l.all, onAction: () => context.push('/brands')),
              ),
              SliverToBoxAdapter(child: _BrandStrip(brands: brands)),
            ],
            if (suppliers.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: BlockTitle(title: l.suppliers, action: l.all, onAction: () => context.push('/suppliers')),
              ),
              SliverToBoxAdapter(child: _SupplierStrip(suppliers: suppliers)),
            ],
            const SliverToBoxAdapter(child: SizedBox(height: Space.xl)),
          ],
        ),
      ),
    );
  }

  Widget _newest(BuildContext context, WidgetRef ref, AsyncValue<ProductPage> newest) {
    final l = context.l;
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: Space.page),
      sliver: SliverLayoutBuilder(
        builder: (context, c) {
          final width = c.crossAxisExtent;
          final columns = productColumns(context, width);
          final tile = (width - Space.gap * (columns - 1)) / columns;
          SliverGridDelegate delegate() => SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: Space.gap,
            crossAxisSpacing: Space.gap,
            mainAxisExtent: productTileExtent(context, tile),
          );
          return switch (newest) {
            AsyncData(:final value) when value.items.isEmpty => SliverToBoxAdapter(
              child: EmptyView(title: l.nothingFound, icon: Icons.inventory_2_outlined),
            ),
            AsyncData(:final value) =>
              columns == 1
                  ? SliverList.separated(
                      itemCount: value.items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: Space.gap),
                      itemBuilder: (context, i) => ProductCard(product: value.items[i]),
                    )
                  : SliverGrid(
                      gridDelegate: delegate(),
                      delegate: SliverChildBuilderDelegate(
                        (context, i) => ProductCard(product: value.items[i]),
                        childCount: value.items.length,
                      ),
                    ),
            AsyncError(:final error) => SliverToBoxAdapter(
              child: ErrorView(error: error, compact: true, onRetry: () => ref.invalidate(newestProductsProvider)),
            ),
            _ =>
              columns == 1
                  ? const SliverToBoxAdapter(child: SizedBox(height: 160, child: ProductTileSkeleton()))
                  : SliverGrid(
                      gridDelegate: delegate(),
                      delegate: SliverChildBuilderDelegate((_, _) => const ProductTileSkeleton(), childCount: 4),
                    ),
          };
        },
      ),
    );
  }
}

/// Wordmark: a small gold bar, QURYLYS in deep green, B2B in gold ink.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Semantics(
      label: context.l.appTitle,
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 20,
            decoration: BoxDecoration(color: Gold.c400, borderRadius: BorderRadius.circular(2)),
          ),
          const SizedBox(width: Space.sm),
          Text(
            'QURYLYS',
            style: t.titleLarge?.copyWith(color: Brand.c900, letterSpacing: 1.6, fontWeight: FontWeight.w900),
          ),
          const SizedBox(width: 6),
          Text(
            'B2B',
            style: t.titleSmall?.copyWith(color: Gold.goldInk, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

/// Root categories as compact tiles, the last one opens the whole catalogue.
class _CategoryGrid extends StatelessWidget {
  const _CategoryGrid({required this.tree, required this.onRetry});

  final AsyncValue<List<CategoryNode>> tree;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final columns = scale > 1.3 ? 3 : 4;
    Widget grid(List<Widget> tiles) => GridView.count(
      crossAxisCount: columns,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(Space.sm, Space.sm, Space.sm, Space.md),
      mainAxisSpacing: Space.xs,
      crossAxisSpacing: Space.xs,
      childAspectRatio: 0.92 / scale.clamp(1.0, 1.6),
      children: tiles,
    );

    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Surfaces.line)),
      ),
      child: switch (tree) {
        AsyncData(:final value) when value.isEmpty => Padding(
          padding: const EdgeInsets.all(Space.page),
          child: Text(l.noCategories),
        ),
        AsyncData(:final value) => grid([
          for (final c in value.take(columns * 2 - 1))
            _CategoryTile(
              icon: categoryIcon(c.slug),
              label: pick(context.locale, c.nameKk, c.nameRu),
              onTap: () => c.children.isNotEmpty
                  ? context.push('/catalog/category/${Uri.encodeComponent(c.slug)}')
                  : context.push('/catalog/products?category=${Uri.encodeComponent(c.slug)}'),
            ),
          _CategoryTile(icon: Icons.apps_rounded, label: l.allCategories, onTap: () => context.go('/catalog')),
        ]),
        AsyncError(:final error) => ErrorView(error: error, compact: true, onRetry: onRetry),
        _ => grid([
          for (var i = 0; i < columns * 2; i++)
            const Column(
              children: [
                SkeletonBox(width: 52, height: 52, radius: Radii.md),
                SizedBox(height: 6),
                SkeletonBox(width: 56, height: 10),
              ],
            ),
        ]),
      },
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.md),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: Space.xs),
          child: Column(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(color: Brand.c50, borderRadius: BorderRadius.circular(Radii.md)),
                child: Icon(icon, color: Brand.c700, size: 26),
              ),
              const SizedBox(height: 6),
              Flexible(
                child: _TileLabel(
                  label: label,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Neutral.c800, height: 1.25),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Brands and suppliers: two compact entries side by side, stacked with very
/// large text.
class _Shortcuts extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final first = _Shortcut(icon: Icons.sell_outlined, label: l.brands, onTap: () => context.push('/brands'));
    final second = _Shortcut(
      icon: Icons.storefront_outlined,
      label: l.suppliers,
      onTap: () => context.push('/suppliers'),
    );
    if (MediaQuery.textScalerOf(context).scale(1) > 1.3) {
      return Column(
        children: [
          first,
          const SizedBox(height: Space.gap),
          second,
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: first),
        const SizedBox(width: Space.gap),
        Expanded(child: second),
      ],
    );
  }
}

class _Shortcut extends StatelessWidget {
  const _Shortcut({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(Radii.lg),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.sm),
            child: Row(
              children: [
                Icon(icon, color: Brand.c700),
                const SizedBox(width: Space.sm),
                // One line: a long word ("Жеткізушілер") shrinks a little
                // instead of being broken in the middle.
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(label, maxLines: 1, style: Theme.of(context).textTheme.titleSmall),
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, color: Neutral.c400),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BrandStrip extends StatelessWidget {
  const _BrandStrip({required this.brands});

  final List<PublicBrand> brands;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return SizedBox(
      height: 64 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        itemCount: brands.length,
        separatorBuilder: (_, _) => const SizedBox(width: Space.sm),
        itemBuilder: (context, i) {
          final b = brands[i];
          return Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(Radii.lg),
            child: InkWell(
              borderRadius: BorderRadius.circular(Radii.lg),
              onTap: () => context.push('/brands/${b.id}'),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.sm),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(b.name, style: t.titleSmall),
                    Text(context.l.productCount(b.productCount), style: t.bodySmall?.copyWith(color: Neutral.c600)),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SupplierStrip extends StatelessWidget {
  const _SupplierStrip({required this.suppliers});

  final List<PublicSupplier> suppliers;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return SizedBox(
      height: 96 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        itemCount: suppliers.length,
        separatorBuilder: (_, _) => const SizedBox(width: Space.sm),
        itemBuilder: (context, i) {
          final s = suppliers[i];
          return SizedBox(
            width: 220,
            child: Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(Radii.lg),
              child: InkWell(
                borderRadius: BorderRadius.circular(Radii.lg),
                onTap: () => context.push('/suppliers/${s.id}'),
                child: Padding(
                  padding: const EdgeInsets.all(Space.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleSmall),
                      if (s.city != null) Text(s.city!, maxLines: 1, style: t.bodySmall?.copyWith(color: Neutral.c600)),
                      const Spacer(),
                      if (s.verified) const VerifiedBadge(),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Two centred lines; a single word wider than the tile ("Металлопрокат",
/// "Лакокрасочные") is scaled down instead of being broken in the middle. It is
/// measured as it is drawn (the style of the screen, the language of the text)
/// with 5 % to spare, and never drawn smaller than the smallest size of normal
/// text, 0.7 of the tile font (UI-2: with large system text the factor may go
/// lower, the size does not).
class _TileLabel extends StatelessWidget {
  const _TileLabel({required this.label, required this.style});

  final String label;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final scaler = MediaQuery.textScalerOf(context);
        final drawn = DefaultTextStyle.of(context).style.merge(style);
        var longest = 0.0;
        for (final word in label.split(RegExp(r'\s+'))) {
          final p = TextPainter(
            text: TextSpan(text: word, style: drawn, locale: Localizations.maybeLocaleOf(context)),
            textScaler: scaler,
            maxLines: 1,
            textDirection: Directionality.of(context),
          )..layout();
          if (p.width > longest) longest = p.width;
          p.dispose();
        }
        final room = c.maxWidth * 0.95;
        final smallest = math.min(0.7, 0.7 / scaler.scale(1));
        final fit = longest > room ? (room / longest).clamp(smallest, 1.0) : 1.0;
        return Text(
          label,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          textScaler: fit < 1 ? TextScaler.linear(scaler.scale(1) * fit) : scaler,
          style: style,
        );
      },
    );
  }
}
