import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qurylys_mobile/core/network/api_exception.dart';
import 'package:qurylys_mobile/core/widgets/state_views.dart';
import 'package:qurylys_mobile/features/cart/cart_screen.dart';
import 'package:qurylys_mobile/features/catalog/data/catalog_models.dart';
import 'package:qurylys_mobile/features/catalog/ui/product_card.dart';

import '../support/harness.dart';

ProductListItem product({String name = 'Портландцемент', bool demo = true, int? price = 275000, int? demoPrice}) =>
    ProductListItem.fromJson({
      'id': 1,
      'slug': 'p',
      'catalog_no': 'QB0000001',
      'gtin': null,
      'name_kk': '$name (kk)',
      'name_ru': name,
      'brand': 'Бренд',
      'brand_id': null,
      'unit': 'bag',
      'is_demo': demo,
      'category': {'id': 1, 'slug': 'c', 'name_kk': 'Цемент', 'name_ru': 'Цемент и сухие смеси'},
      'min_price': price == null ? null : {'amount_tiyn': price, 'currency': 'KZT'},
      'offer_count': 3,
      'demo_min_price': demoPrice == null ? null : {'amount_tiyn': demoPrice, 'currency': 'KZT'},
      'demo_offer_count': demoPrice == null ? 0 : 2,
    });

void main() {
  testWidgets('cart says it is not available and offers no checkout', (tester) async {
    await pumpApp(tester, child: const CartScreen());
    expect(find.text(ru.cartSoonTitle), findsOneWidget);
    expect(find.textContaining('50 000'), findsOneWidget);
    expect(find.textContaining(RegExp('Оформить|Заказать')), findsNothing);
  });

  testWidgets('product card shows price per unit and the demo label', (tester) async {
    await pumpApp(
      tester,
      child: Scaffold(
        body: Builder(
          builder: (context) => SizedBox(
            width: 172,
            height: productTileExtent(context),
            child: ProductCard(product: product()),
          ),
        ),
      ),
    );
    expect(find.text('Портландцемент'), findsOneWidget);
    expect(find.text('2 750 ₸ / мешок'), findsOneWidget);
    expect(find.text(ru.demo), findsOneWidget);
  });

  testWidgets('a demo price is never shown as the real price "from" (R7)', (tester) async {
    await pumpApp(
      tester,
      child: Scaffold(
        body: Builder(
          builder: (context) => SizedBox(
            width: 172,
            height: productTileExtent(context),
            child: ProductCard(product: product(price: null, demoPrice: 275000)),
          ),
        ),
      ),
    );
    expect(find.text(ru.noPublicPrice), findsOneWidget);
    expect(find.text('2 750 ₸ / мешок'), findsNothing);
    expect(find.textContaining(ru.demoPriceShort('')), findsOneWidget);
  });

  for (final scale in [1.0, 1.25, 1.5, 2.0]) {
    testWidgets('product grid has no overflow at text scale $scale with a long name', (tester) async {
      final long = product(
        name: 'Сухая смесь штукатурная гипсовая для внутренних работ машинного нанесения, мешок 30 кг',
      );
      await pumpApp(
        tester,
        textScale: scale,
        child: Scaffold(
          body: Builder(
            builder: (context) {
              // The same sizing as the catalogue grid: extent for the real tile width.
              final columns = productColumns(context, 358);
              final tile = (358 - 10 * (columns - 1)) / columns;
              return GridView.builder(
                padding: const EdgeInsets.all(16),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisExtent: productTileExtent(context, tile),
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                ),
                itemCount: 4,
                itemBuilder: (_, _) => ProductCard(product: long),
              );
            },
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(ProductCard), findsWidgets);
      // Two columns on a phone, also with enlarged system text; one only when very large.
      final context = tester.element(find.byType(GridView));
      expect(productColumns(context, 358), scale > 1.6 ? 1 : 2);
    });
  }

  testWidgets('error states: offline offers retry, expired session offers sign in, 403 explains', (tester) async {
    var retried = 0;
    await pumpApp(
      tester,
      child: ErrorView(error: ApiException(ApiFailure.offline), onRetry: () => retried++),
    );
    expect(find.text(ru.offlineTitle), findsOneWidget);
    await tester.tap(find.text(ru.retry));
    expect(retried, 1);

    await pumpApp(tester, child: ErrorView(error: ApiException(ApiFailure.unauthorized)));
    expect(find.text(ru.sessionExpiredTitle), findsOneWidget);
    expect(find.text(ru.signIn), findsOneWidget);

    await pumpApp(tester, child: ErrorView(error: ApiException(ApiFailure.forbidden, status: 403)));
    expect(find.text(ru.forbiddenTitle), findsOneWidget);
    expect(find.text(ru.retry), findsNothing);
  });
}
