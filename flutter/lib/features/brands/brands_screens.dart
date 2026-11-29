import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n.dart';
import '../../core/paging.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/paged_view.dart';
import '../../core/widgets/state_views.dart';
import '../../core/widgets/ui.dart';
import '../catalog/data/catalog_models.dart';
import '../catalog/data/catalog_repository.dart';
import '../catalog/ui/product_list_screen.dart';

class BrandListController extends PagedNotifier<PublicBrand> {
  BrandListController(this.q);

  final String q;

  @override
  Future<PageResult<PublicBrand>> fetch(int page) async {
    final r = await ref.read(catalogRepositoryProvider).brands(q: q, page: page);
    return (items: r.items, page: r.page, totalPages: r.totalPages, total: r.total);
  }
}

final brandListProvider = NotifierProvider.autoDispose
    .family<BrandListController, AsyncValue<PagedData<PublicBrand>>, String>(BrandListController.new);

/// Brands that have publicly shown cards (only cards linked to the directory).
class BrandsScreen extends ConsumerStatefulWidget {
  const BrandsScreen({super.key});

  @override
  ConsumerState<BrandsScreen> createState() => _BrandsScreenState();
}

class _BrandsScreenState extends ConsumerState<BrandsScreen> {
  String _q = '';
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
    final provider = brandListProvider(_q);
    return Scaffold(
      appBar: AppBar(
        title: Text(l.brands),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(60),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.md),
            child: AppSearchField(
              controller: _search,
              hint: l.searchBrands,
              onChanged: (v) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 400), () => setState(() => _q = v.trim()));
              },
              onClear: () {
                _debounce?.cancel();
                setState(() => _q = '');
              },
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          const SizedBox(height: Space.gap),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => ref.read(provider.notifier).refresh(),
              child: PagedView<PublicBrand>(
                state: ref.watch(provider),
                onRetry: () => ref.read(provider.notifier).refresh(),
                onLoadMore: () => ref.read(provider.notifier).loadMore(),
                empty: EmptyView(
                  icon: Icons.sell_outlined,
                  title: _q.isEmpty ? l.noBrands : l.nothingFound,
                  body: _q.isEmpty ? l.noBrandsBody : null,
                ),
                itemBuilder: (context, b) => Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(Radii.lg),
                  clipBehavior: Clip.antiAlias,
                  child: NavRow(
                    icon: Icons.sell_outlined,
                    title: b.name,
                    subtitle: l.productCount(b.productCount),
                    onTap: () => context.push('/brands/${b.id}'),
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

/// A brand and its products (the catalogue filtered by brand).
class BrandScreen extends ConsumerWidget {
  const BrandScreen({super.key, required this.id});

  final int id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brand = ref.watch(brandProvider(id));
    return switch (brand) {
      AsyncData(:final value) => ProductListScreen(
        initial: ProductQuery(brandId: value.id),
        title: value.name,
      ),
      AsyncError(:final error) => Scaffold(
        appBar: AppBar(),
        body: ErrorView(error: error, onRetry: () => ref.invalidate(brandProvider(id))),
      ),
      _ => Scaffold(appBar: AppBar(), body: const LoadingView()),
    };
  }
}
