import '../../../core/format/money.dart';
import '../../../core/json.dart';
import '../../product_form/data/product_details.dart';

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
      imageId = intOrNull(j, 'image_id'),
      offerCount = integer(j, 'offer_count'),
      demoMinPrice = j['demo_min_price'] == null ? null : Money.fromJson(asJson(j['demo_min_price'])),
      demoOfferCount = intOrNull(j, 'demo_offer_count') ?? 0;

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

  /// The main photo.
  final int? imageId;

  /// Lowest retail price (РРЦ, per base unit) among real public offers whose
  /// retail level is in stock. Demo offers never count (R7).
  final Money? minPrice;
  final int offerCount;

  /// The same over demo offers: shown apart with a "demo price" label.
  final Money? demoMinPrice;
  final int demoOfferCount;
}

class ProductAttribute {
  ProductAttribute.fromJson(Json j)
    : key = str(j, 'key'),
      nameKk = str(j, 'name_kk'),
      nameRu = str(j, 'name_ru'),
      // Older cards have one text for both languages.
      valueKk = str(j, 'value_kk').isEmpty ? str(j, 'value') : str(j, 'value_kk'),
      valueRu = str(j, 'value_ru').isEmpty ? str(j, 'value') : str(j, 'value_ru');

  final String key;
  final String nameKk;
  final String nameRu;
  final String valueKk;
  final String valueRu;
}

class ProductDetail extends ProductListItem {
  ProductDetail.fromJson(super.j)
    : descriptionKk = str(j, 'description_kk'),
      descriptionRu = str(j, 'description_ru'),
      details = j['details'] == null ? const ProductDetails() : ProductDetails.fromJson(asJson(j['details'])),
      country = j['country'] == null ? null : Country.fromJson(asJson(j['country'])),
      imageIds = (j['image_ids'] as List? ?? const []).cast<int>(),
      attributes = asJsonList(j['attributes']).map(ProductAttribute.fromJson).toList(),
      categoryPath = asJsonList(j['category_path']).map(CategoryRef.fromJson).toList(),
      super.fromJson();

  final String descriptionKk;
  final String descriptionRu;
  final ProductDetails details;
  final Country? country;
  final List<int> imageIds;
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

/// One price level: the price per base unit, how it is sold and the minimum.
/// Amounts are calculated by the server (half up, once); the pack price is
/// shown apart from the unit price and never used for comparison.
class PriceLevel {
  PriceLevel.fromJson(Json j)
    : price = Money.fromJson(asJson(j['price'])),
      saleMode = str(j, 'sale_mode'),
      minQuantity = str(j, 'min_quantity'),
      stepQuantity = str(j, 'step_quantity'),
      packPrice = j['pack_price'] == null ? null : Money.fromJson(asJson(j['pack_price'])),
      minTotal = j['min_total'] == null ? null : Money.fromJson(asJson(j['min_total'])),
      inStock = flag(j, 'in_stock');

  final Money price;

  /// `piece` or `pack`.
  final String saleMode;
  final String minQuantity;
  final String stepQuantity;
  final Money? packPrice;
  final Money? minTotal;

  /// The shared stock covers this level's minimum.
  final bool inStock;
}

/// A public offer from `GET /products/:id/offers`: real offers of verified
/// suppliers first, then demo offers (labelled, never compared).
class PublicOffer {
  PublicOffer.fromJson(Json j)
    : id = integer(j, 'id'),
      supplierId = integer(asJson(j['supplier']), 'id'),
      supplierName = str(asJson(j['supplier']), 'name'),
      supplierCity = strOrNull(asJson(j['supplier']), 'city'),
      supplierVerified = flag(asJson(j['supplier']), 'verified'),
      supplierIsDemo = flag(asJson(j['supplier']), 'is_demo'),
      retail = PriceLevel.fromJson(asJson(j['retail'])),
      packSize = str(j, 'pack_size'),
      vatStatus = strOrNull(j, 'vat_status'),
      stockQuantity = str(j, 'stock_quantity'),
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

  /// Real suppliers shown here are verified; demo companies never are.
  final bool supplierVerified;
  final bool supplierIsDemo;

  /// Recommended retail price (РРЦ): public for everyone (N1).
  final PriceLevel retail;

  /// Base units per pack; empty without a pack.
  final String packSize;

  /// `with_vat`, `without_vat`; null for demo offers.
  final String? vatStatus;
  final String stockQuantity;
  final bool deliveryAvailable;
  final int? deliveryDaysMin;
  final int? deliveryDaysMax;
  final String deliveryTermsKk;
  final String deliveryTermsRu;
  final String? city;
  final bool isDemo;

  bool get demo => isDemo || supplierIsDemo;
}

/// Wholesale levels of the product's public offers for the selected verified
/// buyer company (`GET /companies/:id/prices`, N1).
class ClosedPrices {
  ClosedPrices.fromJson(Json j)
    : companyId = integer(j, 'company_id'),
      offers = {
        for (final o in asJsonList(j['offers']))
          integer(o, 'offer_id'): (
            wholesale: o['wholesale'] == null ? null : PriceLevel.fromJson(asJson(o['wholesale'])),
            largeWholesale: o['large_wholesale'] == null ? null : PriceLevel.fromJson(asJson(o['large_wholesale'])),
          ),
      };

  final int companyId;
  final Map<int, ({PriceLevel? wholesale, PriceLevel? largeWholesale})> offers;
}

enum PriceTier { retail, wholesale, largeWholesale }

PriceLevel? levelOf(PublicOffer o, PriceTier level, ClosedPrices? closed) => switch (level) {
  PriceTier.retail => o.retail,
  PriceTier.wholesale => closed?.offers[o.id]?.wholesale,
  PriceTier.largeWholesale => closed?.offers[o.id]?.largeWholesale,
};

/// Real offers compared on one level (S5.3): prices are per base unit of the
/// same card. In stock by price, then out of stock, then without the level.
List<({PublicOffer offer, PriceLevel? level})> compareOffers(
  List<PublicOffer> offers,
  PriceTier level,
  ClosedPrices? closed,
) {
  final rows = [for (final o in offers) (offer: o, level: levelOf(o, level, closed))];
  int rank(PriceLevel? l) => l == null ? 2 : (l.inStock ? 0 : 1);
  rows.sort((a, b) {
    final r = rank(a.level).compareTo(rank(b.level));
    if (r != 0) return r;
    final p = (a.level?.price.amountTiyn ?? 0).compareTo(b.level?.price.amountTiyn ?? 0);
    return p != 0 ? p : a.offer.id.compareTo(b.offer.id);
  });
  return rows;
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
  const ProductQuery({
    this.q = '',
    this.category,
    this.brandId,
    this.supplierId,
    this.sort = ProductSort.newest,
    this.attrs = const {},
  });

  final String q;
  final String? category;
  final int? brandId;

  /// Cards with a public offer of this supplier, at its own retail prices.
  final int? supplierId;
  final ProductSort sort;

  /// Characteristic filters as the API takes them: `f.<code>`, `b.<code>`,
  /// `min.<code>`, `max.<code>` (data/facets.dart); only with a category.
  final Map<String, String> attrs;

  /// Another category has another template, so its filters are dropped.
  ProductQuery copyWith({
    String? q,
    String? Function()? category,
    int? Function()? brandId,
    ProductSort? sort,
    Map<String, String>? attrs,
  }) {
    final nextCategory = category != null ? category() : this.category;
    return ProductQuery(
      q: q ?? this.q,
      category: nextCategory,
      brandId: brandId != null ? brandId() : this.brandId,
      supplierId: supplierId,
      sort: sort ?? this.sort,
      attrs: nextCategory != this.category ? const {} : (attrs ?? this.attrs),
    );
  }

  /// The filters without sort and paging, as `GET /categories/:slug/facets` takes them.
  Map<String, Object?> filterQuery() => {
    if (q.trim().isNotEmpty) 'q': q.trim(),
    'brand': ?brandId,
    'supplier': ?supplierId,
    if (category != null) ...attrs,
  };

  Map<String, Object?> toQuery(int page, int pageSize) => {
    ...filterQuery(),
    'category': ?category,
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
      other.supplierId == supplierId &&
      other.sort == sort &&
      other.attrs.length == attrs.length &&
      attrs.entries.every((e) => other.attrs[e.key] == e.value);

  @override
  int get hashCode => Object.hash(
    q,
    category,
    brandId,
    supplierId,
    sort,
    Object.hashAllUnordered(attrs.entries.map((e) => '${e.key}=${e.value}')),
  );
}

/// A value of a list filter with the number of cards that have it.
typedef FacetOption = ({String code, String nameKk, String nameRu, int count});

/// The filter of one characteristic with counts (`GET /categories/:slug/facets`).
/// The counts of a characteristic ignore its own filter.
class Facet {
  Facet.fromJson(Json j)
    : code = str(j, 'code'),
      nameKk = str(j, 'name_kk'),
      nameRu = str(j, 'name_ru'),
      kind = str(j, 'kind'),
      primary = str(j, 'filter') == 'primary',
      unitKk = str(j, 'unit_kk'),
      unitRu = str(j, 'unit_ru'),
      options = [
        for (final o in asJsonList(j['options']))
          (code: str(o, 'code'), nameKk: str(o, 'name_kk'), nameRu: str(o, 'name_ru'), count: integer(o, 'count')),
        // groups: the values met, shown as they are
        for (final v in asJsonList(j['values']))
          (code: str(v, 'value'), nameKk: str(v, 'value'), nameRu: str(v, 'value'), count: integer(v, 'count')),
      ],
      trueCount = intOrNull(j, 'true_count') ?? 0,
      falseCount = intOrNull(j, 'false_count') ?? 0,
      min = strOrNull(j, 'min'),
      max = strOrNull(j, 'max'),
      count = integer(j, 'count'),
      selected = flag(j, 'selected');

  final String code;
  final String nameKk;
  final String nameRu;

  /// `options`, `values`, `boolean` or `number`.
  final String kind;

  /// Shown at once; the others are under "more".
  final bool primary;
  final String unitKk;
  final String unitRu;
  final List<FacetOption> options;
  final int trueCount;
  final int falseCount;

  /// Exact decimal text in the unit of the characteristic; null without values.
  final String? min;
  final String? max;
  final int count;
  final bool selected;

  bool get isList => kind == 'options' || kind == 'values';
}

class Facets {
  Facets.fromJson(Object? d)
    : total = integer(asJson(d), 'total'),
      facets = asJsonList(asJson(d)['facets']).map(Facet.fromJson).toList();

  final int total;
  final List<Facet> facets;
}
