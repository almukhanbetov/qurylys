import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../core/json.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../../account/data/session_controller.dart';
import 'catalog_models.dart';

/// Public catalogue: categories, products, public offers, brands, suppliers.
class CatalogRepository {
  CatalogRepository(this._api);

  final ApiClient _api;

  Future<List<CategoryNode>> categoryTree() =>
      _api.get('/categories/tree', parse: (d) => asJsonList(d).map(CategoryNode.fromJson).toList());

  Future<ProductPage> products(ProductQuery q, {int page = 1, int pageSize = 24}) =>
      _api.get('/products', query: q.toQuery(page, pageSize), parse: ProductPage.fromJson);

  /// The characteristic filters of the query's category; none without a template.
  Future<Facets> facets(ProductQuery q) => _api.get(
    '/categories/${Uri.encodeComponent(q.category!)}/facets',
    query: q.filterQuery(),
    parse: Facets.fromJson,
  );

  Future<ProductDetail> product(int id) => _api.get('/products/$id', parse: (d) => ProductDetail.fromJson(asJson(d)));

  Future<List<PublicOffer>> offers(int productId) =>
      _api.get('/products/$productId/offers', parse: (d) => asJsonList(d).map(PublicOffer.fromJson).toList());

  Future<Paged<PublicBrand>> brands({String q = '', int page = 1}) => _api.get(
    '/brands',
    query: {if (q.trim().isNotEmpty) 'q': q.trim(), 'page': page},
    parse: (d) => Paged.fromJson(d, PublicBrand.fromJson),
  );

  Future<PublicBrand> brand(int id) => _api.get('/brands/$id', parse: (d) => PublicBrand.fromJson(asJson(d)));

  Future<SupplierPage> suppliers({String q = '', String city = '', int page = 1}) => _api.get(
    '/suppliers',
    query: {if (q.trim().isNotEmpty) 'q': q.trim(), if (city.isNotEmpty) 'city': city, 'page': page},
    parse: SupplierPage.fromJson,
  );

  Future<PublicSupplier> supplier(int id) =>
      _api.get('/suppliers/$id', parse: (d) => PublicSupplier.fromJson(asJson(d)));

  /// Wholesale levels for the selected verified buyer company (N1). The server
  /// checks membership, the selected company and its verification each time.
  Future<ClosedPrices> closedPrices(int companyId, int productId) => _api.get(
    '/companies/$companyId/prices',
    query: {'product_id': productId},
    parse: (d) => ClosedPrices.fromJson(asJson(d)),
  );
}

final catalogRepositoryProvider = Provider((ref) => CatalogRepository(ref.watch(apiClientProvider)));

final categoryTreeProvider = FutureProvider<List<CategoryNode>>(
  (ref) => ref.watch(catalogRepositoryProvider).categoryTree(),
);

/// The filters of a category for a query, recounted as the query changes.
final facetsProvider = FutureProvider.autoDispose.family<Facets, ProductQuery>(
  (ref, q) => ref.watch(catalogRepositoryProvider).facets(q),
);

final productProvider = FutureProvider.autoDispose.family<ProductDetail, int>(
  (ref, id) => ref.watch(catalogRepositoryProvider).product(id),
);

final productOffersProvider = FutureProvider.autoDispose.family<List<PublicOffer>, int>(
  (ref, id) => ref.watch(catalogRepositoryProvider).offers(id),
);

/// What the visitor may see beyond the retail price on a product (N1).
sealed class WholesaleAccess {
  const WholesaleAccess();
}

class WholesaleGuest extends WholesaleAccess {
  const WholesaleGuest();
}

class WholesaleNotAllowed extends WholesaleAccess {
  const WholesaleNotAllowed();
}

class WholesaleOpen extends WholesaleAccess {
  const WholesaleOpen(this.companyName, this.prices);
  final String companyName;
  final ClosedPrices prices;
}

/// Closed prices are asked only for a member of the selected active, verified
/// buyer company; the server decides anyway. A company switch or sign-out
/// changes the watched membership, which drops the previous prices at once.
final wholesaleProvider = FutureProvider.autoDispose.family<WholesaleAccess, int>((ref, productId) async {
  final session = ref.watch(sessionProvider);
  if (session.value == null) return const WholesaleGuest();
  final c = ref.watch(activeMembershipProvider);
  if (c == null || !c.isBuyer || c.suspended || c.verification != 'approved') return const WholesaleNotAllowed();
  try {
    return WholesaleOpen(c.name, await ref.watch(catalogRepositoryProvider).closedPrices(c.id, productId));
  } on ApiException catch (e) {
    if (const {401, 403, 404, 409}.contains(e.status)) return const WholesaleNotAllowed();
    rethrow;
  }
});

final newestProductsProvider = FutureProvider.autoDispose<ProductPage>(
  (ref) => ref.watch(catalogRepositoryProvider).products(const ProductQuery(), pageSize: 8),
);

final brandProvider = FutureProvider.autoDispose.family<PublicBrand, int>(
  (ref, id) => ref.watch(catalogRepositoryProvider).brand(id),
);

final supplierProvider = FutureProvider.autoDispose.family<PublicSupplier, int>(
  (ref, id) => ref.watch(catalogRepositoryProvider).supplier(id),
);

/// The first cards of a supplier's assortment, at its own retail prices.
final supplierProductsPreviewProvider = FutureProvider.autoDispose.family<ProductPage, int>(
  (ref, id) => ref.watch(catalogRepositoryProvider).products(ProductQuery(supplierId: id), pageSize: 4),
);

/// First page of public brands for the home screen (empty until brands are linked).
final homeBrandsProvider = FutureProvider.autoDispose<Paged<PublicBrand>>(
  (ref) => ref.watch(catalogRepositoryProvider).brands(),
);

/// First page of verified suppliers for the home screen.
final homeSuppliersProvider = FutureProvider.autoDispose<SupplierPage>(
  (ref) => ref.watch(catalogRepositoryProvider).suppliers(),
);
