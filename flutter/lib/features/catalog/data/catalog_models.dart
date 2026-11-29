import '../../../core/format/money.dart';
import '../../../core/json.dart';

class CategoryNode {
  CategoryNode({
    required this.id,
    required this.parentId,
    required this.slug,
    required this.nameKk,
    required this.nameRu,
    required this.depth,
    required this.productCount,
    required this.children,
  });

  factory CategoryNode.fromJson(Json j) => CategoryNode(
    id: integer(j, 'id'),
    parentId: intOrNull(j, 'parent_id'),
    slug: str(j, 'slug'),
    nameKk: str(j, 'name_kk'),
    nameRu: str(j, 'name_ru'),
    depth: integer(j, 'depth'),
    productCount: integer(j, 'product_count'),
    children: asJsonList(j['children']).map(CategoryNode.fromJson).toList(),
  );

  final int id;
  final int? parentId;
  final String slug;
  final String nameKk;
  final String nameRu;
  final int depth;

  /// Includes products of every subcategory.
  final int productCount;
  final List<CategoryNode> children;

  /// This node and all below it, depth first.
  Iterable<CategoryNode> walk() sync* {
    yield this;
    for (final c in children) {
      yield* c.walk();
    }
  }
}

CategoryNode? findCategory(List<CategoryNode> roots, String slug) {
  for (final r in roots) {
    for (final n in r.walk()) {
      if (n.slug == slug) return n;
    }
  }
  return null;
}

class CategoryRef {
  const CategoryRef({required this.id, required this.slug, required this.nameKk, required this.nameRu});

  factory CategoryRef.fromJson(Json j) =>
      CategoryRef(id: integer(j, 'id'), slug: str(j, 'slug'), nameKk: str(j, 'name_kk'), nameRu: str(j, 'name_ru'));

  final int id;
  final String slug;
  final String nameKk;
  final String nameRu;
}

class ProductListItem {
  ProductListItem.fromJson(Json j)
    : id = integer(j, 'id'),
      slug = str(j, 'slug'),
      catalogNo = str(j, 'catalog_no'),
      gtin = strOrNull(j, 'gtin'),
      nameKk = str(j, 'name_kk'),
      nameRu = str(j, 'name_ru'),
      brand = strOrNull(j, 'brand'),
      brandId = intOrNull(j, 'brand_id'),
      unit = str(j, 'unit'),
      isDemo = flag(j, 'is_demo'),
      category = CategoryRef.fromJson(asJson(j['category'])),
      minPrice = j['min_price'] == null ? null : Money.fromJson(asJson(j['min_price'])),
      offerCount = integer(j, 'offer_count');

  final int id;
  final String slug;

  /// Platform article of the shared card (QB…), not a seller's SKU.
  final String catalogNo;

  /// Confirmed GTIN only.
  final String? gtin;
  final String nameKk;
  final String nameRu;
  final String? brand;

  /// Set only when the card is linked to the brand directory.
  final int? brandId;
  final String unit;
  final bool isDemo;
  final CategoryRef category;

  /// Lowest price among publicly available offers (today: demo offers only).
  final Money? minPrice;
  final int offerCount;
}

class ProductAttribute {
  ProductAttribute.fromJson(Json j)
    : key = str(j, 'key'),
      nameKk = str(j, 'name_kk'),
      nameRu = str(j, 'name_ru'),
      value = str(j, 'value');

  final String key;
  final String nameKk;
  final String nameRu;
  final String value;
}

class ProductDetail extends ProductListItem {
  ProductDetail.fromJson(super.j)
    : descriptionKk = str(j, 'description_kk'),
      descriptionRu = str(j, 'description_ru'),
      attributes = asJsonList(j['attributes']).map(ProductAttribute.fromJson).toList(),
      categoryPath = asJsonList(j['category_path']).map(CategoryRef.fromJson).toList(),
      super.fromJson();

  final String descriptionKk;
  final String descriptionRu;
  final List<ProductAttribute> attributes;
  final List<CategoryRef> categoryPath;
}

class ProductPage {
  ProductPage.fromJson(Object? data)
    : items = asJsonList(asJson(data)['items']).map(ProductListItem.fromJson).toList(),
      page = integer(asJson(data), 'page'),
      total = integer(asJson(data), 'total'),
      totalPages = integer(asJson(data), 'total_pages');

  final List<ProductListItem> items;
  final int page;
  final int total;
  final int totalPages;
}

/// A public offer from `GET /products/:id/offers`. Today only demo offers are
/// public (real ones wait for step 3.4), so the app shows them labelled.
class PublicOffer {
  PublicOffer.fromJson(Json j)
    : id = integer(j, 'id'),
      supplierId = integer(asJson(j['supplier']), 'id'),
      supplierName = str(asJson(j['supplier']), 'name'),
      supplierCity = strOrNull(asJson(j['supplier']), 'city'),
      supplierIsDemo = flag(asJson(j['supplier']), 'is_demo'),
      price = Money.fromJson(asJson(j['price'])),
      stockQuantity = str(j, 'stock_quantity'),
      minOrderQuantity = str(j, 'min_order_quantity'),
      isAvailable = flag(j, 'is_available'),
      deliveryAvailable = flag(j, 'delivery_available'),
      deliveryDaysMin = intOrNull(j, 'delivery_days_min'),
      deliveryDaysMax = intOrNull(j, 'delivery_days_max'),
      deliveryTermsKk = str(j, 'delivery_terms_kk'),
      deliveryTermsRu = str(j, 'delivery_terms_ru'),
      city = strOrNull(j, 'city'),
      isDemo = flag(j, 'is_demo');

  final int id;
  final int supplierId;
  final String supplierName;
  final String? supplierCity;
  final bool supplierIsDemo;

  /// Recommended retail price per one unit of the card.
  final Money price;
  final String stockQuantity;
  final String minOrderQuantity;
  final bool isAvailable;
  final bool deliveryAvailable;
  final int? deliveryDaysMin;
  final int? deliveryDaysMax;
  final String deliveryTermsKk;
  final String deliveryTermsRu;
  final String? city;
  final bool isDemo;

  bool get demo => isDemo || supplierIsDemo;
}

class PublicBrand {
  PublicBrand.fromJson(Json j)
    : id = integer(j, 'id'),
      name = str(j, 'name'),
      productCount = integer(j, 'product_count');

  final int id;
  final String name;
  final int productCount;
}

/// The whole public record of a supplier (decision A8): nothing else is shown.
class PublicSupplier {
  PublicSupplier.fromJson(Json j)
    : id = integer(j, 'id'),
      name = str(j, 'name'),
      city = strOrNull(j, 'city'),
      verified = flag(j, 'verified');

  final int id;
  final String name;
  final String? city;
  final bool verified;
}

class SupplierPage extends Paged<PublicSupplier> {
  SupplierPage._(Paged<PublicSupplier> p, this.cities)
    : super(items: p.items, page: p.page, total: p.total, totalPages: p.totalPages);

  factory SupplierPage.fromJson(Object? data) =>
      SupplierPage._(Paged.fromJson(data, PublicSupplier.fromJson), strings(asJson(data), 'cities'));

  final List<String> cities;
}

enum ProductSort { newest, priceAsc, priceDesc, offers }

extension ProductSortApi on ProductSort {
  String get api => switch (this) {
    ProductSort.newest => 'newest',
    ProductSort.priceAsc => 'price_asc',
    ProductSort.priceDesc => 'price_desc',
    ProductSort.offers => 'offers',
  };
}

/// Filters the API supports for `GET /products`. City, price range and
/// availability filters do not exist on the server yet, so there are none here.
class ProductQuery {
  const ProductQuery({this.q = '', this.category, this.brandId, this.sort = ProductSort.newest});

  final String q;
  final String? category;
  final int? brandId;
  final ProductSort sort;

  ProductQuery copyWith({String? q, String? Function()? category, int? Function()? brandId, ProductSort? sort}) =>
      ProductQuery(
        q: q ?? this.q,
        category: category != null ? category() : this.category,
        brandId: brandId != null ? brandId() : this.brandId,
        sort: sort ?? this.sort,
      );

  Map<String, Object?> toQuery(int page, int pageSize) => {
    if (q.trim().isNotEmpty) 'q': q.trim(),
    'category': ?category,
    'brand': ?brandId,
    'sort': sort.api,
    'page': page,
    'page_size': pageSize,
  };

  @override
  bool operator ==(Object other) =>
      other is ProductQuery &&
      other.q == q &&
      other.category == category &&
      other.brandId == brandId &&
      other.sort == sort;

  @override
  int get hashCode => Object.hash(q, category, brandId, sort);
}
