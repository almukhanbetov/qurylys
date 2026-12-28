import '../../../core/json.dart';
import '../../catalog/data/catalog_models.dart';
import '../../product_form/data/product_details.dart';
import '../../seller_offers/data/seller_offer_models.dart' show SellerOfferInput;

/// draft → in_review → needs_changes / approved / rejected.
const editableRequestStatuses = {'draft', 'needs_changes'};

class CatalogRequestFields {
  const CatalogRequestFields({
    required this.categoryId,
    required this.nameKk,
    required this.nameRu,
    required this.brand,
    this.brandId,
    required this.unit,
    required this.descriptionKk,
    required this.descriptionRu,
    required this.gtin,
    required this.gtinSourceKind,
    required this.gtinSource,
    required this.noGtinReason,
    required this.characteristics,
    required this.details,
    required this.imageIds,
    required this.offer,
  });

  final int? categoryId;
  final String nameKk;
  final String nameRu;
  final String brand;

  /// A brand the company may choose (allowed by a reviewer); the server writes
  /// [brand] from it. null: no brand, or a brand saved before as text only.
  final int? brandId;
  final String unit;
  final String descriptionKk;
  final String descriptionRu;

  /// Declared by the supplier; a moderator confirms it from a source.
  final String? gtin;

  /// `manufacturer`, `packaging`, `official_catalog`.
  final String? gtinSourceKind;
  final String gtinSource;

  /// Why the product has no GTIN, in categories that allow it.
  final String noGtinReason;

  /// Values of the category template by code.
  final Map<String, String> characteristics;
  final ProductDetails details;
  final List<int> imageIds;

  /// The offer drafted with the request; the moderator does not see it.
  final SellerOfferInput? offer;

  Json toJson() => {
    'category_id': categoryId,
    'name_kk': nameKk,
    'name_ru': nameRu,
    'brand': brand,
    'brand_id': brandId,
    'unit': unit,
    'description_kk': descriptionKk,
    'description_ru': descriptionRu,
    'gtin': gtin,
    'gtin_source_kind': gtinSourceKind,
    'gtin_source': gtinSource,
    'no_gtin_reason': noGtinReason,
    'characteristics': characteristics,
    'details': details.toJson(),
    'image_ids': imageIds,
    'offer': offer?.toJson(),
  };
}

class CatalogEvent {
  CatalogEvent.fromJson(Json j)
    : id = integer(j, 'id'),
      submissionNo = integer(j, 'submission_no'),
      action = str(j, 'action'),
      comment = str(j, 'comment'),
      createdAt = date(j, 'created_at')!;

  final int id;
  final int submissionNo;
  final String action;
  final String comment;
  final DateTime createdAt;
}

/// The card of a change request as it is now (K2A).
class ChangeTarget {
  ChangeTarget.fromJson(Json j)
    : id = integer(j, 'id'),
      catalogNo = str(j, 'catalog_no'),
      gtin = strOrNull(j, 'gtin'),
      brandId = intOrNull(j, 'brand_id'),
      offerCount = intOrNull(j, 'offer_count') ?? 0,
      characteristics = (j['characteristics'] as Map? ?? const {}).cast<String, String>(),
      details = j['details'] == null ? const ProductDetails() : ProductDetails.fromJson(asJson(j['details']));

  final int id;
  final String catalogNo;
  final String? gtin;
  final int? brandId;
  final Map<String, String> characteristics;
  final ProductDetails details;

  /// Real offers of all suppliers: with any, only cosmetic changes (N3).
  final int offerCount;

  bool get linked => offerCount > 0;
}

class CatalogRequest extends CatalogRequestFields {
  CatalogRequest.fromJson(Json j)
    : id = integer(j, 'id'),
      status = str(j, 'status'),
      kind = str(j, 'kind').isEmpty ? 'new' : str(j, 'kind'),
      targetProductId = intOrNull(j, 'target_product_id'),
      target = j['target'] == null ? null : ChangeTarget.fromJson(asJson(j['target'])),
      cardChanged = flag(j, 'card_changed'),
      submissionNo = integer(j, 'submission_no'),
      categoryKk = str(j, 'category_kk'),
      categoryRu = str(j, 'category_ru'),
      gtinConfirmed = flag(j, 'gtin_confirmed'),
      comment = str(j, 'comment'),
      productId = intOrNull(j, 'product_id'),
      offerId = intOrNull(j, 'offer_id'),
      attributes = asJsonList(j['attributes']).map(ProductAttribute.fromJson).toList(),
      catalogNo = strOrNull(j, 'catalog_no'),
      updatedAt = date(j, 'updated_at')!,
      events = asJsonList(j['events']).map(CatalogEvent.fromJson).toList(),
      super(
        categoryId: intOrNull(j, 'category_id'),
        nameKk: str(j, 'name_kk'),
        nameRu: str(j, 'name_ru'),
        brand: str(j, 'brand'),
        brandId: intOrNull(j, 'brand_id'),
        unit: str(j, 'unit'),
        descriptionKk: str(j, 'description_kk'),
        descriptionRu: str(j, 'description_ru'),
        gtin: strOrNull(j, 'gtin'),
        gtinSourceKind: strOrNull(j, 'gtin_source_kind'),
        gtinSource: str(j, 'gtin_source'),
        noGtinReason: str(j, 'no_gtin_reason'),
        characteristics: (j['characteristics'] as Map? ?? const {}).cast<String, String>(),
        details: j['details'] == null ? const ProductDetails() : ProductDetails.fromJson(asJson(j['details'])),
        imageIds: (j['image_ids'] as List? ?? const []).cast<int>(),
        offer: j['offer'] == null ? null : SellerOfferInput.fromJson(asJson(j['offer'])),
      );

  final int id;
  final String status;

  /// `new`: a request for a new card; `change`: a change of an existing one.
  final String kind;
  final int? targetProductId;
  final ChangeTarget? target;

  /// The card changed after the change request was written.
  final bool cardChanged;
  final int submissionNo;
  final String categoryKk;
  final String categoryRu;
  final bool gtinConfirmed;

  /// Moderator's comment for needs_changes / rejected.
  final String comment;

  /// Set once approved: the card created from the request.
  final int? productId;
  final String? catalogNo;

  /// The company's offer for the approved card.
  final int? offerId;

  /// The characteristics as people read them; only in the single-request response.
  final List<ProductAttribute> attributes;
  final DateTime updatedAt;

  /// Only in the single-request response.
  final List<CatalogEvent> events;

  bool get editable => editableRequestStatuses.contains(status);
  bool get isChange => kind == 'change';
}

/// Where a GTIN already is, before a request is submitted (K2A.2).
class GtinCheck {
  GtinCheck.fromJson(Json j)
    : gtin = str(j, 'gtin'),
      cardId = j['card'] == null ? null : integer(asJson(j['card']), 'id'),
      cardNo = j['card'] == null ? '' : str(asJson(j['card']), 'catalog_no'),
      cardNameKk = j['card'] == null ? '' : str(asJson(j['card']), 'name_kk'),
      cardNameRu = j['card'] == null ? '' : str(asJson(j['card']), 'name_ru'),
      cardUsable = j['card'] != null && flag(asJson(j['card']), 'usable'),
      cardHasOffer = j['card'] != null && flag(asJson(j['card']), 'has_offer'),
      requestId = j['request'] == null ? null : integer(asJson(j['request']), 'id'),
      requestStatus = j['request'] == null ? '' : str(asJson(j['request']), 'status');

  final String gtin;
  final int? cardId;
  final String cardNo;

  /// Named only when a supplier can offer the card.
  final String cardNameKk;
  final String cardNameRu;
  final bool cardUsable;
  final bool cardHasOffer;

  /// An unfinished request of the company itself.
  final int? requestId;
  final String requestStatus;
}

/// The GTIN of 8, 12, 13 or 14 digits with a correct GS1 check digit, or null.
String? gtinOf(String raw) {
  final d = raw.replaceAll(RegExp(r'[\s-]'), '');
  if (!RegExp(r'^(\d{8}|\d{12}|\d{13}|\d{14})$').hasMatch(d)) return null;
  var sum = 0;
  for (var i = 0; i < d.length - 1; i++) {
    sum += int.parse(d[d.length - 2 - i]) * (i.isEven ? 3 : 1);
  }
  return (10 - sum % 10) % 10 == int.parse(d[d.length - 1]) ? d : null;
}

/// A brand the supplier may choose in a request (GET /companies/:id/brands).
class AllowedBrand {
  AllowedBrand.fromJson(Json j) : id = integer(j, 'id'), name = str(j, 'name');

  final int id;
  final String name;
}
