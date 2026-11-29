import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n.dart';
import '../../core/paging.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/paged_view.dart';
import '../../core/widgets/state_views.dart';
import '../../core/widgets/ui.dart';
import '../catalog/data/catalog_models.dart';
import '../catalog/data/catalog_repository.dart';
import '../catalog/ui/product_card.dart';
import '../catalog/ui/product_list_screen.dart';

typedef SupplierFilter = ({String q, String city});

class SupplierListController extends PagedNotifier<PublicSupplier> {
  SupplierListController(this.filter);

  final SupplierFilter filter;

  @override
  Future<PageResult<PublicSupplier>> fetch(int page) async {
    final r = await ref.read(catalogRepositoryProvider).suppliers(q: filter.q, city: filter.city, page: page);
    ref.read(supplierCitiesProvider.notifier).set(r.cities);
    return (items: r.items, page: r.page, totalPages: r.totalPages, total: r.total);
  }
}

final supplierListProvider = NotifierProvider.autoDispose
    .family<SupplierListController, AsyncValue<PagedData<PublicSupplier>>, SupplierFilter>(SupplierListController.new);

class _Cities extends Notifier<List<String>> {
  @override
  List<String> build() => const [];
  void set(List<String> v) => state = v;
}

final supplierCitiesProvider = NotifierProvider<_Cities, List<String>>(_Cities.new);

/// Verified suppliers. Only name, city and the verification mark are public
/// (decision A8); nothing else about a company is shown.
class SuppliersScreen extends ConsumerStatefulWidget {
  const SuppliersScreen({super.key});

  @override
  ConsumerState<SuppliersScreen> createState() => _SuppliersScreenState();
}

class _SuppliersScreenState extends ConsumerState<SuppliersScreen> {
  SupplierFilter _filter = (q: '', city: '');
  Timer? _debounce;
  final _search = TextEditingController();

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final provider = supplierListProvider(_filter);
    final cities = ref.watch(supplierCitiesProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(l.suppliers),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(60),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.md),
            child: AppSearchField(
              controller: _search,
              hint: l.searchSuppliers,
              onChanged: (v) {
                _debounce?.cancel();
                _debounce = Timer(
                  const Duration(milliseconds: 400),
                  () => setState(() => _filter = (q: v.trim(), city: _filter.city)),
                );
              },
              onClear: () {
                _debounce?.cancel();
                setState(() => _filter = (q: '', city: _filter.city));
              },
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          if (cities.isNotEmpty)
            SizedBox(
              height: 56,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: Space.page),
                children: [
                  for (final city in ['', ...cities])
                    Padding(
                      padding: const EdgeInsets.only(right: Space.sm),
                      child: ChoiceChip(
                        label: Text(city.isEmpty ? l.allCities : city),
                        selected: _filter.city == city,
                        onSelected: (_) => setState(() => _filter = (q: _filter.q, city: city)),
                      ),
                    ),
                ],
              ),
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => ref.read(provider.notifier).refresh(),
              child: PagedView<PublicSupplier>(
                state: ref.watch(provider),
                onRetry: () => ref.read(provider.notifier).refresh(),
                onLoadMore: () => ref.read(provider.notifier).loadMore(),
                empty: EmptyView(
                  icon: Icons.storefront_outlined,
                  title: _filter.q.isEmpty && _filter.city.isEmpty ? l.noSuppliers : l.nothingFound,
                  body: _filter.q.isEmpty && _filter.city.isEmpty ? l.noSuppliersBody : null,
                ),
                itemBuilder: (context, s) => Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(Radii.lg),
                  clipBehavior: Clip.antiAlias,
                  child: NavRow(
                    icon: Icons.storefront_outlined,
                    title: s.name,
                    subtitle: s.city,
                    trailing: s.verified
                        ? Icon(Icons.verified_rounded, color: Brand.c600, semanticLabel: l.verified)
                        : null,
                    onTap: () => context.push('/suppliers/${s.id}'),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class SupplierScreen extends ConsumerWidget {
  const SupplierScreen({super.key, required this.id});

  final int id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l;
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(l.supplier)),
      body: AsyncView(
        value: ref.watch(supplierProvider(id)),
        onRetry: () => ref.invalidate(supplierProvider(id)),
        data: (s) => ListView(
          padding: const EdgeInsets.fromLTRB(Space.page, Space.md, Space.page, Space.xl),
          children: [
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.name, style: t.headlineSmall),
                  if (s.city != null) ...[
                    const SizedBox(height: Space.xs),
                    Row(
                      children: [
                        const Icon(Icons.place_outlined, size: 18, color: Neutral.c500),
                        const SizedBox(width: Space.xs),
                        Flexible(child: Text(s.city!, style: t.bodyLarge)),
                      ],
                    ),
                  ],
                  if (s.verified) ...[const SizedBox(height: Space.md), const VerifiedBadge()],
                  const SizedBox(height: Space.md),
                  Text(l.verifiedMeaning, style: t.bodySmall?.copyWith(color: Neutral.c500)),
                ],
              ),
            ),
            BlockTitle(title: l.assortment, padding: const EdgeInsets.fromLTRB(0, Space.lg, 0, Space.xs)),
            Text(l.assortmentNote, style: t.bodySmall?.copyWith(color: Neutral.c600)),
            const SizedBox(height: Space.sm),
            _AssortmentPreview(supplierId: s.id),
          ],
        ),
      ),
    );
  }
}

/// Up to four cards of the supplier's public offers and a link to all of them.
class _AssortmentPreview extends ConsumerWidget {
  const _AssortmentPreview({required this.supplierId});

  final int supplierId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l;
    final page = ref.watch(supplierProductsPreviewProvider(supplierId));
    return switch (page) {
      AsyncData(:final value) when value.items.isEmpty => EmptyView(
        icon: Icons.storefront_outlined,
        title: l.assortmentEmpty,
        body: l.assortmentSoon,
      ),
      AsyncData(:final value) => LayoutBuilder(
        builder: (context, box) {
          final columns = productColumns(context, box.maxWidth);
          final width = (box.maxWidth - Space.gap * (columns - 1)) / columns;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // One column (very large text): natural height, as in the catalogue.
              if (columns == 1)
                for (final p in value.items) ...[ProductCard(product: p), const SizedBox(height: Space.gap)]
              else
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisSpacing: Space.gap,
                    crossAxisSpacing: Space.gap,
                    mainAxisExtent: productTileExtent(context, width),
                  ),
                  itemCount: value.items.length,
                  itemBuilder: (_, i) => ProductCard(product: value.items[i]),
                ),
              if (value.total > value.items.length) ...[
                const SizedBox(height: Space.md),
                OutlinedButton(
                  onPressed: () => context.push('/suppliers/$supplierId/products'),
                  child: Text('${l.allProducts} (${value.total})'),
                ),
              ],
            ],
          );
        },
      ),
      AsyncError(:final error) => ErrorView(
        error: error,
        compact: true,
        onRetry: () => ref.invalidate(supplierProductsPreviewProvider(supplierId)),
      ),
      _ => const SkeletonBox(width: double.infinity, height: 160, radius: Radii.lg),
    };
  }
}

/// The whole assortment: the catalogue list with the supplier fixed.
class SupplierProductsScreen extends ConsumerWidget {
  const SupplierProductsScreen({super.key, required this.id});

  final int id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final supplier = ref.watch(supplierProvider(id));
    return switch (supplier) {
      AsyncData(:final value) => ProductListScreen(
        initial: ProductQuery(supplierId: value.id),
        title: value.name,
      ),
      AsyncError(:final error) => Scaffold(
        appBar: AppBar(),
        body: ErrorView(error: error, onRetry: () => ref.invalidate(supplierProvider(id))),
      ),
      _ => Scaffold(appBar: AppBar(), body: const LoadingView()),
    };
  }
}
