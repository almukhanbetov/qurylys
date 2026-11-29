import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/app_providers.dart';
import '../../../core/l10n.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/widgets/ui.dart';
import '../data/catalog_models.dart';
import '../data/catalog_repository.dart';

/// Catalogue tab: search, root categories, brands and suppliers.
class CatalogScreen extends ConsumerWidget {
  const CatalogScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l;
    final tree = ref.watch(categoryTreeProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(l.catalog),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(60),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.md),
            child: SearchEntry(onTap: () => context.push('/catalog/products?focus=1')),
          ),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(categoryTreeProvider.future),
        child: switch (tree) {
          AsyncData(:final value) when value.isEmpty => EmptyView(title: l.noCategories, icon: Icons.category_outlined),
          AsyncData(:final value) => ListView(
            key: const PageStorageKey('catalog'),
            padding: const EdgeInsets.only(top: Space.md, bottom: Space.xl),
            children: [
              RowGroup(
                children: [
                  NavRow(
                    icon: Icons.apps_rounded,
                    title: l.allProducts,
                    subtitle: l.productCount(value.fold(0, (s, c) => s + c.productCount)),
                    onTap: () => context.push('/catalog/products'),
                  ),
                  for (final c in value) categoryRow(context, c),
                ],
              ),
              const SizedBox(height: Space.gap),
              RowGroup(
                children: [
                  NavRow(icon: Icons.sell_outlined, title: l.brands, onTap: () => context.push('/brands')),
                  NavRow(icon: Icons.storefront_outlined, title: l.suppliers, onTap: () => context.push('/suppliers')),
                ],
              ),
            ],
          ),
          AsyncError(:final error) => ErrorView(error: error, onRetry: () => ref.invalidate(categoryTreeProvider)),
          _ => ListView(
            padding: const EdgeInsets.only(top: Space.md),
            children: [
              RowGroup(children: [for (var i = 0; i < 7; i++) const RowSkeleton()]),
            ],
          ),
        },
      ),
    );
  }
}

/// A category row: icon, name, number of products; opens subcategories when
/// there are any, otherwise the products.
Widget categoryRow(BuildContext context, CategoryNode c) => NavRow(
  icon: categoryIcon(c.slug),
  title: pick(context.locale, c.nameKk, c.nameRu),
  subtitle: context.l.productCount(c.productCount),
  onTap: () => c.children.isNotEmpty
      ? context.push('/catalog/category/${Uri.encodeComponent(c.slug)}')
      : context.push('/catalog/products?category=${Uri.encodeComponent(c.slug)}'),
);

/// Nested categories: children of one node plus "all products of this branch".
class CategoryScreen extends ConsumerWidget {
  const CategoryScreen({super.key, required this.slug});

  final String slug;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l;
    final tree = ref.watch(categoryTreeProvider);
    return AsyncView(
      value: tree,
      onRetry: () => ref.invalidate(categoryTreeProvider),
      data: (roots) {
        final node = findCategory(roots, slug);
        if (node == null) {
          return Scaffold(
            appBar: AppBar(),
            body: MessageView(icon: Icons.search_off_rounded, title: l.notFoundTitle, body: l.notFoundBody),
          );
        }
        final name = pick(context.locale, node.nameKk, node.nameRu);
        return Scaffold(
          appBar: AppBar(title: Text(name)),
          body: ListView(
            padding: const EdgeInsets.only(top: Space.md, bottom: Space.xl),
            children: [
              RowGroup(
                children: [
                  NavRow(
                    icon: Icons.apps_rounded,
                    title: l.allInCategory,
                    subtitle: l.productCount(node.productCount),
                    onTap: () => context.push('/catalog/products?category=${Uri.encodeComponent(node.slug)}'),
                  ),
                  for (final c in node.children) categoryRow(context, c),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
