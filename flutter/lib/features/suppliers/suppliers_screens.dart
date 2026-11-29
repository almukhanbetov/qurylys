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
            SoonNote(text: l.assortmentSoon),
          ],
        ),
      ),
    );
  }
}
