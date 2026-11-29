import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../core/json.dart';
import '../../../core/network/api_client.dart';
import 'catalog_models.dart';

/// Public catalogue: categories, products, public offers, brands, suppliers.
class CatalogRepository {
  CatalogRepository(this._api);

  final ApiClient _api;

  Future<List<CategoryNode>> categoryTree() =>
      _api.get('/categories/tree', parse: (d) => asJsonList(d).map(CategoryNode.fromJson).toList());

  Future<ProductPage> products(ProductQuery q, {int page = 1, int pageSize = 24}) =>
      _api.get('/products', query: q.toQuery(page, pageSize), parse: ProductPage.fromJson);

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
}

final catalogRepositoryProvider = Provider((ref) => CatalogRepository(ref.watch(apiClientProvider)));

final categoryTreeProvider = FutureProvider<List<CategoryNode>>(
  (ref) => ref.watch(catalogRepositoryProvider).categoryTree(),
);

final productProvider = FutureProvider.autoDispose.family<ProductDetail, int>(
  (ref, id) => ref.watch(catalogRepositoryProvider).product(id),
);

final productOffersProvider = FutureProvider.autoDispose.family<List<PublicOffer>, int>(
  (ref, id) => ref.watch(catalogRepositoryProvider).offers(id),
);

final newestProductsProvider = FutureProvider.autoDispose<ProductPage>(
  (ref) => ref.watch(catalogRepositoryProvider).products(const ProductQuery(), pageSize: 8),
);

final brandProvider = FutureProvider.autoDispose.family<PublicBrand, int>(
  (ref, id) => ref.watch(catalogRepositoryProvider).brand(id),
);

final supplierProvider = FutureProvider.autoDispose.family<PublicSupplier, int>(
  (ref, id) => ref.watch(catalogRepositoryProvider).supplier(id),
);

/// First page of public brands for the home screen (empty until brands are linked).
final homeBrandsProvider = FutureProvider.autoDispose<Paged<PublicBrand>>(
  (ref) => ref.watch(catalogRepositoryProvider).brands(),
);

/// First page of verified suppliers for the home screen.
final homeSuppliersProvider = FutureProvider.autoDispose<SupplierPage>(
  (ref) => ref.watch(catalogRepositoryProvider).suppliers(),
);
