import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../core/l10n.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/widgets/ui.dart';
import '../data/catalog_models.dart';
import '../data/catalog_repository.dart';

String sortLabel(AppLocalizations l, ProductSort s) => switch (s) {
  ProductSort.newest => l.sortNewest,
  ProductSort.priceAsc => l.sortPriceAsc,
  ProductSort.priceDesc => l.sortPriceDesc,
  ProductSort.offers => l.sortOffers,
};

/// The short name of the order on the toolbar button (one line of at most
/// 150 px even with large text); the sheet lists the full names (UI-1).
String sortButtonLabel(AppLocalizations l, ProductSort s) => switch (s) {
  ProductSort.newest => l.sortShortNewest,
  ProductSort.priceAsc => l.sortShortPriceAsc,
  ProductSort.priceDesc => l.sortShortPriceDesc,
  ProductSort.offers => l.sortShortOffers,
};

/// Sort order, the four orders `GET /products` accepts.
Future<ProductSort?> showSortSheet(BuildContext context, ProductSort current) {
  final l = context.l;
  return showModalBottomSheet<ProductSort>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    builder: (context) => SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.sm),
            child: Text(l.sort, style: Theme.of(context).textTheme.titleLarge),
          ),
          for (final s in ProductSort.values)
            ListTile(
              title: Text(sortLabel(l, s)),
              selected: s == current,
              selectedColor: Brand.c800,
              trailing: s == current ? const Icon(Icons.check_rounded, color: Brand.c800) : null,
              onTap: () => Navigator.of(context).pop(s),
            ),
          const SizedBox(height: Space.sm),
        ],
      ),
    ),
  );
}

/// Result of the category sheet: null when it was dismissed, otherwise the
/// chosen slug (null slug = all categories).
class CategoryChoice {
  const CategoryChoice(this.slug);
  final String? slug;
}

/// Category filter: the whole tree, a category includes its subcategories.
Future<CategoryChoice?> showCategorySheet(BuildContext context, String? current) {
  return showModalBottomSheet<CategoryChoice>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _CategorySheet(initial: current),
  );
}

class _CategorySheet extends ConsumerStatefulWidget {
  const _CategorySheet({required this.initial});

  final String? initial;

  @override
  ConsumerState<_CategorySheet> createState() => _CategorySheetState();
}

class _CategorySheetState extends ConsumerState<_CategorySheet> {
  late String? _category = widget.initial;

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final t = Theme.of(context).textTheme;
    final tree = ref.watch(categoryTreeProvider);

    Widget option(String? slug, String title, int? count, int depth, IconData? icon) {
      final selected = _category == slug;
      return InkWell(
        onTap: () => setState(() => _category = slug),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: EdgeInsetsDirectional.fromSTEB(Space.page + depth * 20.0, Space.sm, Space.page, Space.sm),
            child: Row(
              children: [
                if (icon != null) ...[Icon(icon, size: 20, color: Brand.c700), const SizedBox(width: Space.md)],
                Expanded(
                  child: Text(
                    title,
                    style: (depth == 0 ? t.titleSmall : t.bodyMedium)?.copyWith(
                      color: selected ? Brand.c800 : Neutral.c900,
                    ),
                  ),
                ),
                if (count != null) Text('$count', style: t.bodySmall?.copyWith(color: Neutral.c500)),
                const SizedBox(width: Space.sm),
                Icon(
                  selected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                  color: selected ? Brand.c800 : Neutral.c300,
                  semanticLabel: selected ? title : null,
                ),
              ],
            ),
          ),
        ),
      );
    }

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (context, scroll) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.sm),
            child: Row(
              children: [
                Expanded(child: Text(l.category, style: t.titleLarge)),
                TextButton(onPressed: () => setState(() => _category = null), child: Text(l.resetFilters)),
              ],
            ),
          ),
          const Divider(),
          Expanded(
            child: switch (tree) {
              AsyncData(:final value) => ListView(
                controller: scroll,
                children: [
                  option(null, l.allCategories, null, 0, Icons.apps_rounded),
                  for (final root in value)
                    for (final node in root.walk())
                      option(
                        node.slug,
                        pick(context.locale, node.nameKk, node.nameRu),
                        node.productCount,
                        node.depth,
                        node.depth == 0 ? categoryIcon(node.slug) : null,
                      ),
                ],
              ),
              AsyncError(:final error) => ErrorView(
                error: error,
                compact: true,
                onRetry: () => ref.invalidate(categoryTreeProvider),
              ),
              _ => ListView(children: [for (var i = 0; i < 6; i++) const RowSkeleton()]),
            },
          ),
          BottomActionBar(
            child: FilledButton(
              onPressed: () => Navigator.of(context).pop(CategoryChoice(_category)),
              child: Text(l.showResults),
            ),
          ),
        ],
      ),
    );
  }
}
