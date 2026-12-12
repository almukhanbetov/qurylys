import '../../../core/json.dart';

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

class CatalogRequest extends CatalogRequestFields {
  CatalogRequest.fromJson(Json j)
    : id = integer(j, 'id'),
      status = str(j, 'status'),
      submissionNo = integer(j, 'submission_no'),
      categoryKk = str(j, 'category_kk'),
      categoryRu = str(j, 'category_ru'),
      gtinConfirmed = flag(j, 'gtin_confirmed'),
      comment = str(j, 'comment'),
      productId = intOrNull(j, 'product_id'),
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
      );

  final int id;
  final String status;
  final int submissionNo;
  final String categoryKk;
  final String categoryRu;
  final bool gtinConfirmed;

  /// Moderator's comment for needs_changes / rejected.
  final String comment;

  /// Set once approved: the card created from the request.
  final int? productId;
  final String? catalogNo;
  final DateTime updatedAt;

  /// Only in the single-request response.
  final List<CatalogEvent> events;

  bool get editable => editableRequestStatuses.contains(status);
}

/// A brand the supplier may choose in a request (GET /companies/:id/brands).
class AllowedBrand {
  AllowedBrand.fromJson(Json j) : id = integer(j, 'id'), name = str(j, 'name');

  final int id;
  final String name;
}
