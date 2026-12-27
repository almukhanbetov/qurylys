import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../core/l10n.dart';
import '../../../core/paging.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/paged_view.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/widgets/ui.dart';
import '../data/catalog_models.dart';
import '../data/catalog_repository.dart';
import '../data/facets.dart';
import 'characteristic_sheet.dart';
import 'filter_sheet.dart';
import 'product_card.dart';

class ProductListController extends PagedNotifier<ProductListItem> {
  ProductListController(this.query);

  final ProductQuery query;

  @override
  Future<PageResult<ProductListItem>> fetch(int page) async {
    final r = await ref.read(catalogRepositoryProvider).products(query, page: page);
    return (items: r.items, page: r.page, totalPages: r.totalPages, total: r.total);
  }
}

final productListProvider = NotifierProvider.autoDispose
    .family<ProductListController, AsyncValue<PagedData<ProductListItem>>, ProductQuery>(ProductListController.new);

/// Search and filtered list. Filters are exactly what `GET /products` accepts:
/// text, category (with subcategories), brand, sort and the characteristics of
/// the category's template. The screen stays in the
/// stack while a product is open, so the list keeps its scroll position.
class ProductListScreen extends ConsumerStatefulWidget {
  const ProductListScreen({super.key, this.initial = const ProductQuery(), this.title, this.autofocus = false});

  final ProductQuery initial;
  final String? title;
  final bool autofocus;

  @override
  ConsumerState<ProductListScreen> createState() => _ProductListScreenState();
}

class _ProductListScreenState extends ConsumerState<ProductListScreen> {
  late ProductQuery _query = widget.initial;
  late final _search = TextEditingController(text: widget.initial.q);
  Timer? _debounce;

  /// A brand screen fixes the brand; it is not a removable filter there.
  bool get _brandFixed => widget.initial.brandId != null;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _set(ProductQuery q) => setState(() => _query = q);

  void _onSearch(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      if (mounted) _set(_query.copyWith(q: text));
    });
  }

  void _resetAll() {
    _debounce?.cancel();
    _search.clear();
    _set(ProductQuery(brandId: widget.initial.brandId, supplierId: widget.initial.supplierId));
  }

  Future<void> _pickSort() async {
    final s = await showSortSheet(context, _query.sort);
    if (s != null && mounted) _set(_query.copyWith(sort: s));
  }

  Future<void> _pickCharacteristics() async {
    final attrs = await showCharacteristicSheet(context, _query);
    if (attrs != null && mounted) _set(_query.copyWith(attrs: attrs));
  }

  Future<void> _pickCategory() async {
    final c = await showCategorySheet(context, _query.category);
    if (c != null && mounted) _set(_query.copyWith(category: () => c.slug));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final t = Theme.of(context).textTheme;
    final provider = productListProvider(_query);
    final state = ref.watch(provider);
    final tree = ref.watch(categoryTreeProvider).value ?? const [];
    final category = _query.category == null ? null : findCategory(tree, _query.category!);
    final brandFilter = !_brandFixed && _query.brandId != null;
    // The characteristic filters of a category with a template (none otherwise).
    final facets = _query.category == null ? null : ref.watch(facetsProvider(_query)).value;
    final withCharacteristics = facets != null && facets.facets.isNotEmpty;
    final attrChipList = facets == null
        ? const <({String code, String label})>[]
        : attrChips(
            facets.facets,
            _query.attrs,
            kk: context.locale.languageCode == 'kk',
            from: l.rangeFrom,
            to: l.rangeTo,
            yes: l.pfYes,
            no: l.pfNo,
          );
    final hasFilters = category != null || brandFilter || _query.q.trim().isNotEmpty || _query.attrs.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.title ?? (category != null ? pick(context.locale, category.nameKk, category.nameRu) : l.catalog),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(60),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.md),
            child: AppSearchField(
              controller: _search,
              hint: l.searchHint,
              autofocus: widget.autofocus,
              onChanged: _onSearch,
              onSubmitted: (v) {
                _debounce?.cancel();
                _set(_query.copyWith(q: v));
              },
              onClear: () {
                _debounce?.cancel();
                _set(_query.copyWith(q: ''));
              },
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          // Toolbar: sort and category open bottom sheets; the count is live.
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(Space.sm, Space.xs, Space.page, Space.xs),
            // Three buttons do not fit a narrow phone with large text: the row scrolls.
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _ToolbarButton(
                    icon: Icons.swap_vert_rounded,
                    label: sortButtonLabel(l, _query.sort),
                    onTap: _pickSort,
                  ),
                  _ToolbarButton(
                    icon: Icons.tune_rounded,
                    label: l.category,
                    active: category != null,
                    onTap: _pickCategory,
                  ),
                  if (withCharacteristics || _query.attrs.isNotEmpty)
                    _ToolbarButton(
                      key: const ValueKey('characteristics'),
                      icon: Icons.filter_list_rounded,
                      label: l.characteristics,
                      active: _query.attrs.isNotEmpty,
                      count: activeCount(_query.attrs),
                      onTap: _pickCharacteristics,
                    ),
                ],
              ),
            ),
          ),
          const Divider(),
          if (hasFilters)
            SizedBox(
              height: 52,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: Space.page, vertical: Space.sm),
                children: [
                  if (_query.q.trim().isNotEmpty)
                    _FilterChip(
                      label: '«${_query.q.trim()}»',
                      onRemove: () {
                        _search.clear();
                        _set(_query.copyWith(q: ''));
                      },
                    ),
                  if (category != null)
                    _FilterChip(
                      label: pick(context.locale, category.nameKk, category.nameRu),
                      onRemove: () => _set(_query.copyWith(category: () => null)),
                    ),
                  for (final chip in attrChipList)
                    _FilterChip(
                      label: chip.label,
                      onRemove: () => _set(_query.copyWith(attrs: clearAttr(_query.attrs, chip.code))),
                    ),
                  if (brandFilter)
                    _FilterChip(
                      label: l.brand,
                      onRemove: () => _set(_query.copyWith(brandId: () => null)),
                    ),
                  TextButton(onPressed: _resetAll, child: Text(l.resetAll)),
                ],
              ),
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => ref.read(provider.notifier).refresh(),
              child: PagedView<ProductListItem>(
                state: state,
                storageKey: PageStorageKey('products-${_query.hashCode}'),
                onRetry: () => ref.read(provider.notifier).refresh(),
                onLoadMore: () => ref.read(provider.notifier).loadMore(),
                grid: true,
                header: Padding(
                  padding: const EdgeInsets.fromLTRB(Space.page, Space.md, Space.page, Space.sm),
                  child: Text(l.foundCount(state.value?.total ?? 0), style: t.bodySmall?.copyWith(color: Neutral.c600)),
                ),
                empty: EmptyView(
                  icon: Icons.search_off_rounded,
                  title: l.nothingFound,
                  body: l.nothingFoundBody,
                  action: hasFilters ? OutlinedButton(onPressed: _resetAll, child: Text(l.resetFilters)) : null,
                ),
                itemBuilder: (context, p) => ProductCard(product: p),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ToolbarButton extends StatelessWidget {
  const _ToolbarButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.count = 0,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  /// The number on the badge; 0: a dot when active.
  final int count;

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      style: TextButton.styleFrom(
        foregroundColor: active ? Brand.c800 : Neutral.c800,
        padding: const EdgeInsets.symmetric(horizontal: Space.sm),
        textStyle: Theme.of(context).textTheme.labelMedium,
      ),
      onPressed: onTap,
      icon: Badge(
        isLabelVisible: active,
        smallSize: 8,
        label: count > 0 ? Text('$count') : null,
        child: Icon(icon, size: 20),
      ),
      label: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 150),
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.onRemove});

  final String label;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: Space.sm),
    child: InputChip(
      label: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 200),
        child: Text(label, overflow: TextOverflow.ellipsis),
      ),
      backgroundColor: Brand.c50,
      side: const BorderSide(color: Brand.c200),
      onDeleted: onRemove,
      deleteIcon: const Icon(Icons.close_rounded, size: 16),
      deleteButtonTooltipMessage: context.l.clear,
    ),
  );
}
