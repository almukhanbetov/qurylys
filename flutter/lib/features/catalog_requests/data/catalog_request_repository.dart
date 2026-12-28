import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../core/json.dart';
import '../../../core/network/api_client.dart';
import '../../account/data/session_controller.dart';
import 'catalog_request_models.dart';

/// Requests for new catalogue cards, filed by the owner of a supplier company.
class CatalogRequestRepository {
  CatalogRequestRepository(this._api);

  final ApiClient _api;

  Future<List<CatalogRequest>> list(int companyId) => _api.get(
    '/companies/$companyId/catalog-requests',
    parse: (d) => asJsonList(d).map(CatalogRequest.fromJson).toList(),
  );

  Future<CatalogRequest> get(int companyId, int id) =>
      _api.get('/companies/$companyId/catalog-requests/$id', parse: (d) => CatalogRequest.fromJson(asJson(d)));

  Future<int> create(int companyId, CatalogRequestFields f) =>
      _api.post('/companies/$companyId/catalog-requests', body: f.toJson(), parse: (d) => integer(asJson(d), 'id'));

  Future<void> update(int companyId, int id, CatalogRequestFields f) =>
      _api.put('/companies/$companyId/catalog-requests/$id', body: f.toJson());

  Future<void> submit(int companyId, int id) => _api.post('/companies/$companyId/catalog-requests/$id/submit');

  /// Starts a change request of an existing card (K2A): the server fills it in.
  Future<int> change(int companyId, int productId) => _api.post(
    '/companies/$companyId/catalog-requests',
    body: {'target_product_id': productId},
    parse: (d) => integer(asJson(d), 'id'),
  );

  /// Where the GTIN already is: a card, or the company's own unfinished request.
  Future<GtinCheck> gtinCheck(int companyId, String gtin) =>
      _api.get('/companies/$companyId/gtin-check', query: {'gtin': gtin}, parse: (d) => GtinCheck.fromJson(asJson(d)));

  /// Brands the company may choose in a request.
  Future<List<AllowedBrand>> allowedBrands(int companyId) =>
      _api.get('/companies/$companyId/brands', parse: (d) => asJsonList(d).map(AllowedBrand.fromJson).toList());
}

final catalogRequestRepositoryProvider = Provider((ref) => CatalogRequestRepository(ref.watch(apiClientProvider)));

final catalogRequestsProvider = FutureProvider.autoDispose<List<CatalogRequest>>((ref) {
  final companyId = ref.watch(activeCompanyIdProvider);
  if (companyId == null) throw StateError('no active company');
  return ref.watch(catalogRequestRepositoryProvider).list(companyId);
});

final catalogRequestProvider = FutureProvider.autoDispose.family<CatalogRequest, int>((ref, id) {
  final companyId = ref.watch(activeCompanyIdProvider);
  if (companyId == null) throw StateError('no active company');
  return ref.watch(catalogRequestRepositoryProvider).get(companyId, id);
});

/// The check of a whole GTIN typed in the form or on «Добавить товар».
final gtinCheckProvider = FutureProvider.autoDispose.family<GtinCheck, String>((ref, gtin) {
  final companyId = ref.watch(activeCompanyIdProvider);
  if (companyId == null) throw StateError('no active company');
  return ref.watch(catalogRequestRepositoryProvider).gtinCheck(companyId, gtin);
});

final allowedBrandsProvider = FutureProvider.autoDispose<List<AllowedBrand>>((ref) {
  final companyId = ref.watch(activeCompanyIdProvider);
  if (companyId == null) throw StateError('no active company');
  return ref.watch(catalogRequestRepositoryProvider).allowedBrands(companyId);
});
