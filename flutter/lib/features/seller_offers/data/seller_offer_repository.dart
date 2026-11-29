import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../core/json.dart';
import '../../../core/network/api_client.dart';
import '../../account/data/session_controller.dart';
import 'seller_offer_models.dart';

/// "My offers" of the active supplier company. The server checks membership,
/// the active company and the role on every call.
class SellerOfferRepository {
  SellerOfferRepository(this._api);

  final ApiClient _api;

  Future<SellerOfferList> list(int companyId) =>
      _api.get('/companies/$companyId/offers', parse: SellerOfferList.fromJson);

  Future<SellerOffer> get(int companyId, int offerId) =>
      _api.get('/companies/$companyId/offers/$offerId', parse: (d) => SellerOffer.fromJson(asJson(d)));

  Future<List<OfferCard>> cards(int companyId, String q) => _api.get(
    '/companies/$companyId/offer-cards',
    query: {'q': q.trim()},
    parse: (d) => asJsonList(d).map(OfferCard.fromJson).toList(),
  );

  Future<int> create(int companyId, int productId, SellerOfferInput input) => _api.post(
    '/companies/$companyId/offers',
    body: {'product_id': productId, ...input.toJson()},
    parse: (d) => integer(asJson(d), 'id'),
  );

  Future<void> update(int companyId, int offerId, int version, SellerOfferInput input) =>
      _api.put('/companies/$companyId/offers/$offerId', body: {'version': version, ...input.toJson()});

  Future<void> publish(int companyId, int offerId, int version) =>
      _api.post('/companies/$companyId/offers/$offerId/publish', body: {'version': version});

  Future<void> hide(int companyId, int offerId, int version) =>
      _api.post('/companies/$companyId/offers/$offerId/hide', body: {'version': version});
}

final sellerOfferRepositoryProvider = Provider((ref) => SellerOfferRepository(ref.watch(apiClientProvider)));

/// Offers of the active company; rebuilt from scratch when the company changes.
final sellerOffersProvider = FutureProvider.autoDispose<SellerOfferList>((ref) {
  final companyId = ref.watch(activeCompanyIdProvider);
  if (companyId == null) throw StateError('no active company');
  return ref.watch(sellerOfferRepositoryProvider).list(companyId);
});

final sellerOfferProvider = FutureProvider.autoDispose.family<SellerOffer, int>((ref, offerId) {
  final companyId = ref.watch(activeCompanyIdProvider);
  if (companyId == null) throw StateError('no active company');
  return ref.watch(sellerOfferRepositoryProvider).get(companyId, offerId);
});
