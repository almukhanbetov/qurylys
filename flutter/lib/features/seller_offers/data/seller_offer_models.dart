import '../../../core/json.dart';

enum OfferState { draft, published, hidden }

OfferState offerStateFrom(String v) => switch (v) {
  'published' => OfferState.published,
  'hidden' => OfferState.hidden,
  _ => OfferState.draft,
};

/// `retail`, `wholesale`, `large_wholesale`.
enum PriceLevel { retail, wholesale, largeWholesale }

/// One price level. Price in integer tiyn per base unit; quantities are exact
/// decimal strings in base units.
class OfferLevel {
  const OfferLevel({
    required this.priceTiyn,
    required this.saleMode,
    required this.minQuantity,
    required this.stepQuantity,
  });

  OfferLevel.fromJson(Json j)
    : priceTiyn = intOrNull(j, 'price_tiyn'),
      saleMode = str(j, 'sale_mode'),
      minQuantity = str(j, 'min_quantity'),
      stepQuantity = str(j, 'step_quantity');

  final int? priceTiyn;

  /// `piece` or `pack`.
  final String saleMode;
  final String minQuantity;
  final String stepQuantity;

  Json toJson() => {
    'price_tiyn': priceTiyn,
    'sale_mode': saleMode,
    'min_quantity': minQuantity,
    'step_quantity': stepQuantity,
  };
}

/// What the server worked out for a level: pack price, minimum order total.
class OfferLevelView extends OfferLevel {
  OfferLevelView.fromJson(super.j)
    : packPriceTiyn = intOrNull(j, 'pack_price_tiyn'),
      minTotalTiyn = intOrNull(j, 'min_total_tiyn'),
      inStock = flag(j, 'in_stock'),
      super.fromJson();

  final int? packPriceTiyn;
  final int? minTotalTiyn;
  final bool inStock;
}

/// A shared catalogue card the company may make an offer for.
class OfferCard {
  OfferCard.fromJson(Json j)
    : id = integer(j, 'id'),
      catalogNo = str(j, 'catalog_no'),
      nameKk = str(j, 'name_kk'),
      nameRu = str(j, 'name_ru'),
      unit = str(j, 'unit'),
      gtin = str(j, 'gtin'),
      hasOffer = flag(j, 'has_offer');

  final int id;
  final String catalogNo;
  final String nameKk;
  final String nameRu;
  final String unit;
  final String gtin;
  final bool hasOffer;
}

class SellerOfferInput {
  const SellerOfferInput({
    required this.sellerSku,
    required this.vatStatus,
    required this.packSize,
    required this.stockQuantity,
    required this.city,
    required this.retail,
    this.wholesale,
    this.largeWholesale,
  });

  final String sellerSku;

  /// `with_vat` or `without_vat`.
  final String vatStatus;
  final String packSize;
  final String stockQuantity;
  final String city;
  final OfferLevel retail;
  final OfferLevel? wholesale;
  final OfferLevel? largeWholesale;

  Json toJson() => {
    'seller_sku': sellerSku,
    'vat_status': vatStatus,
    'pack_size': packSize,
    'stock_quantity': stockQuantity,
    'city': city,
    'retail': retail.toJson(),
    'wholesale': wholesale?.toJson(),
    'large_wholesale': largeWholesale?.toJson(),
  };
}

/// The company's own offer (`/companies/:id/offers`). Wholesale levels are
/// private: they come only through this authorised endpoint.
class SellerOffer {
  SellerOffer.fromJson(Json j)
    : id = integer(j, 'id'),
      card = OfferCard.fromJson(asJson(j['card'])),
      state = offerStateFrom(str(j, 'owner_state')),
      sellerSku = str(j, 'seller_sku'),
      vatStatus = str(j, 'vat_status'),
      packSize = str(j, 'pack_size'),
      stockQuantity = str(j, 'stock_quantity'),
      city = str(j, 'city'),
      retail = OfferLevelView.fromJson(asJson(j['retail'])),
      wholesale = j['wholesale'] == null ? null : OfferLevelView.fromJson(asJson(j['wholesale'])),
      largeWholesale = j['large_wholesale'] == null ? null : OfferLevelView.fromJson(asJson(j['large_wholesale'])),
      version = integer(j, 'version'),
      updatedAt = date(j, 'updated_at')!,
      reasons = strings(j, 'reasons'),
      public = flag(j, 'public'),
      canManage = flag(j, 'can_manage');

  final int id;
  final OfferCard card;

  /// The owner's choice. `published` is not yet a public listing: public
  /// display of real offers is step 3.4 of the backend.
  final OfferState state;
  final String sellerSku;
  final String vatStatus;
  final String packSize;
  final String stockQuantity;
  final String city;
  final OfferLevelView retail;
  final OfferLevelView? wholesale;
  final OfferLevelView? largeWholesale;

  /// Optimistic lock: sent back with every change.
  final int version;
  final DateTime updatedAt;

  /// Why it cannot be published now (server rule `selleroffers.reasonsSQL`).
  final List<String> reasons;

  /// Shown in the public catalogue now (server rule `offers.PublicView`):
  /// the owner's choice alone does not show it.
  final bool public;

  /// Present on the single-offer response.
  final bool canManage;
}

class SellerOfferList {
  SellerOfferList.fromJson(Object? data)
    : items = asJsonList(asJson(data)['items']).map(SellerOffer.fromJson).toList(),
      canManage = flag(asJson(data), 'can_manage'),
      canCreate = flag(asJson(data), 'can_create');

  final List<SellerOffer> items;
  final bool canManage;
  final bool canCreate;
}
