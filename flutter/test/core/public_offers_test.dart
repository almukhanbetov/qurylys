import 'package:flutter_test/flutter_test.dart';
import 'package:qurylys_mobile/features/catalog/data/catalog_models.dart';

Map<String, Object?> level(int price, {bool inStock = true, int? pack}) => {
  'price': {'amount_tiyn': price, 'currency': 'KZT'},
  'sale_mode': pack == null ? 'piece' : 'pack',
  'min_quantity': '1',
  'step_quantity': '1',
  'pack_price': pack == null ? null : {'amount_tiyn': price * pack, 'currency': 'KZT'},
  'min_total': {'amount_tiyn': price, 'currency': 'KZT'},
  'in_stock': inStock,
};

PublicOffer offer(int id, Map<String, Object?> retail, {bool demo = false, String pack = ''}) => PublicOffer.fromJson({
  'id': id,
  'supplier': {'id': id, 'slug': 's$id', 'name': 'S$id', 'city': null, 'verified': !demo, 'is_demo': demo},
  'is_demo': demo,
  'retail': retail,
  'pack_size': pack,
  'stock_quantity': '100',
  'vat_status': demo ? null : 'with_vat',
  'price': retail['price'],
  'min_order_quantity': '1',
  'is_available': true,
  'delivery_available': false,
  'delivery_days_min': null,
  'delivery_days_max': null,
  'delivery_terms_kk': '',
  'delivery_terms_ru': '',
  'city': null,
  'updated_at': '2026-11-29T00:00:00Z',
});

void main() {
  test('a real offer carries the retail level, pack price apart, VAT and verification', () {
    final o = offer(1, level(150000, pack: 12), pack: '12');
    expect(o.retail.price.amountTiyn, 150000);
    expect(o.retail.packPrice!.amountTiyn, 1800000);
    expect(o.packSize, '12');
    expect(o.vatStatus, 'with_vat');
    expect(o.supplierVerified, isTrue);
    expect(o.demo, isFalse);
  });

  test('retail: compared by unit price, not by pack price; out of stock last', () {
    final list = [
      offer(1, level(150000, pack: 2), pack: '2'), // cheaper pack, dearer unit
      offer(2, level(120000, pack: 12), pack: '12'),
      offer(3, level(90000, inStock: false)),
    ];
    expect(compareOffers(list, PriceTier.retail, null).map((r) => r.offer.id), [2, 1, 3]);
  });

  test('wholesale only with closed prices; offers without the level go last', () {
    final list = [offer(1, level(100000)), offer(2, level(200000)), offer(3, level(300000))];
    expect(compareOffers(list, PriceTier.wholesale, null).every((r) => r.level == null), isTrue);
    final closed = ClosedPrices.fromJson({
      'company_id': 9,
      'product_id': 5,
      'offers': [
        {'offer_id': 2, 'wholesale': level(80000), 'large_wholesale': null},
        {'offer_id': 3, 'wholesale': level(70000), 'large_wholesale': level(60000)},
      ],
    });
    expect(compareOffers(list, PriceTier.wholesale, closed).map((r) => r.offer.id), [3, 2, 1]);
    expect(compareOffers(list, PriceTier.largeWholesale, closed).map((r) => r.offer.id), [3, 1, 2]);
  });

  test('the price "from" and the demo price are separate fields', () {
    final p = ProductListItem.fromJson({
      'id': 1,
      'slug': 'p',
      'catalog_no': 'QB1',
      'gtin': null,
      'name_kk': 'a',
      'name_ru': 'a',
      'brand': null,
      'brand_id': null,
      'unit': 'piece',
      'is_demo': true,
      'category': {'id': 1, 'slug': 'c', 'name_kk': 'c', 'name_ru': 'c'},
      'min_price': null,
      'offer_count': 0,
      'demo_min_price': {'amount_tiyn': 275000, 'currency': 'KZT'},
      'demo_offer_count': 2,
    });
    expect(p.minPrice, isNull);
    expect(p.demoMinPrice!.amountTiyn, 275000);
    expect(p.demoOfferCount, 2);
  });
}
