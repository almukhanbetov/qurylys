import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:qurylys_mobile/core/app_providers.dart';
import 'package:qurylys_mobile/core/network/api_client.dart';
import 'package:qurylys_mobile/core/widgets/ui.dart';
import 'package:qurylys_mobile/features/catalog/ui/catalog_screen.dart';
import 'package:qurylys_mobile/features/catalog/ui/product_list_screen.dart';

import '../support/fakes.dart';
import '../support/harness.dart';

// The card is a page above the tabs; its category links open the products of
// the category in the «Каталог» tab (a push there showed an empty page, F-1).

Map<String, Object?> _cat(int id, String slug, String kk, String ru) => {
  'id': id,
  'slug': slug,
  'name_kk': kk,
  'name_ru': ru,
};

final _path = [
  _cat(32, 'building-materials', 'Құрылыс материалдары', 'Строительные материалы'),
  _cat(134, 'cement-sand-aggregates', 'Цемент, құм және қиыршық тас', 'Цемент, песок и щебень'),
  _cat(7, 'cement', 'Цемент', 'Цемент'),
];

Map<String, Object?> _item(int id, String category) => {
  'id': id,
  'slug': 'p$id',
  'catalog_no': 'QB00000$id',
  'gtin': null,
  'name_kk': 'Тауар $category',
  'name_ru': 'Товар $category',
  'brand': null,
  'brand_id': null,
  'unit': 'bag',
  'is_demo': false,
  'category': _path.last,
  'min_price': {'amount_tiyn': 300000, 'currency': 'KZT'},
  'offer_count': 1,
  'demo_min_price': null,
  'demo_offer_count': 0,
};

FakeReply _answer(RequestOptions r) {
  final q = r.queryParameters;
  Object? data;
  if (r.path == '/products/20') {
    data = {
      ..._item(20, 'карточка'),
      'name_kk': 'ТЕСТ цемент (kk)',
      'name_ru': 'ТЕСТ цемент',
      'stock_quantity': '600',
      'image_id': null,
      'image_ids': [],
      'attributes': [],
      'description_kk': '',
      'description_ru': '',
      'details': null,
      'country': null,
      'category_path': _path,
      'created_at': '2026-12-27T10:00:00Z',
      'updated_at': '2026-12-27T10:00:00Z',
    };
  } else if (r.path == '/products/20/offers') {
    data = [];
  } else if (r.path == '/products') {
    // The list says what it was asked for: the category or the search.
    final label = (q['category'] ?? 'поиск ${q['q'] ?? ''}').toString();
    data = {
      'items': [_item(20, label)],
      'page': 1,
      'page_size': 24,
      'total': 1,
      'total_pages': 1,
    };
  } else if (r.path.startsWith('/categories/') && r.path.endsWith('/facets')) {
    data = {'category': r.path.split('/')[2], 'total': 1, 'facets': []};
  } else if (r.path == '/categories/tree') {
    data = [
      {..._path[0], 'parent_id': null, 'depth': 0, 'product_count': 1, 'children': []},
    ];
  } else {
    data = [];
  }
  return FakeReply(200, {'data': data});
}

Future<(GoRouter, FakeAdapter)> _open(
  WidgetTester tester, {
  String locale = 'ru',
  String from = '/catalog/products?q=ТЕСТ',
}) async {
  final adapter = FakeAdapter(_answer);
  final api = ApiClient(
    baseUrl: 'http://test/api/v1',
    session: memorySession(),
    locale: () => locale,
    adapter: adapter,
  );
  final router = await pumpApp(
    tester,
    appRouter: true,
    initial: from,
    locale: locale,
    overrides: [apiClientProvider.overrideWithValue(api)],
  );
  return (router, adapter);
}

/// Opens the card from the list on the screen, as a person does.
Future<void> _card(WidgetTester tester, String name) async {
  await tester.tap(find.text(name).first);
  await tester.pumpAndSettle();
}

String? _listCategory(FakeAdapter a) =>
    a.requests.lastWhere((r) => r.path == '/products').queryParameters['category']?.toString();

/// The Android «Назад» button.
Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the leaf in the breadcrumbs opens its products; «Назад» returns to the search with its text', (
    tester,
  ) async {
    final (router, adapter) = await _open(tester);
    expect(find.text('Товар поиск ТЕСТ'), findsOneWidget);
    await _card(tester, 'Товар поиск ТЕСТ');
    expect(find.text('ТЕСТ цемент'), findsOneWidget);

    await tester.tap(find.text('Цемент').first); // the last link of the breadcrumbs
    await tester.pumpAndSettle();
    expect(find.byType(ProductListScreen), findsOneWidget);
    expect(find.text('Товар cement'), findsOneWidget);
    expect(_listCategory(adapter), 'cement');
    expect(router.state.uri.toString(), '/catalog/products?category=cement');
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex, 1);

    // «Назад»: the search list with its text, not an empty page.
    await _back(tester);
    expect(find.text('Товар поиск ТЕСТ'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'ТЕСТ'), findsOneWidget);
    expect(router.state.uri.toString(), '/catalog/products?q=%D0%A2%D0%95%D0%A1%D0%A2');
  });

  testWidgets('a parent in the breadcrumbs and the category row open the products in kk', (tester) async {
    final (router, adapter) = await _open(tester, locale: 'kk');
    await _card(tester, 'Тауар поиск ТЕСТ');
    expect(find.text('ТЕСТ цемент (kk)'), findsOneWidget);
    await tester.tap(find.text('Құрылыс материалдары'));
    await tester.pumpAndSettle();
    expect(_listCategory(adapter), 'building-materials');
    expect(find.text('Тауар building-materials'), findsOneWidget);

    // The category row below the prices ( «Санат»).
    await _card(tester, 'Тауар building-materials');
    final row = find.widgetWithText(NavRow, kk.category);
    await tester.scrollUntilVisible(row, 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(_listCategory(adapter), 'cement');
    expect(find.text('Тауар cement'), findsOneWidget);
    // «Назад» goes back step by step: the previous category, then the search.
    await _back(tester);
    expect(find.text('Тауар building-materials'), findsOneWidget);
    await _back(tester);
    expect(find.text('Тауар поиск ТЕСТ'), findsOneWidget);
    expect(router.canPop(), isTrue);
  });

  testWidgets('a card opened from another tab: the catalog tab opens, the bottom menu works', (tester) async {
    final (router, adapter) = await _open(tester, from: '/catalog');
    expect(find.byType(CatalogScreen), findsOneWidget);
    router.push('/product/20'); // from the home tab, a link or a request
    await tester.pumpAndSettle();
    await tester.tap(find.text('Цемент').first);
    await tester.pumpAndSettle();
    expect(_listCategory(adapter), 'cement');
    expect(find.text('Товар cement'), findsOneWidget);

    // Another tab and back: the list stays.
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(ru.cart)));
    await tester.pumpAndSettle();
    expect(find.byType(ProductListScreen), findsNothing);
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(ru.catalog)));
    await tester.pumpAndSettle();
    expect(find.text('Товар cement'), findsOneWidget);
    // The catalog tab tapped again opens the catalog itself.
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(ru.catalog)));
    await tester.pumpAndSettle();
    expect(find.byType(CatalogScreen), findsOneWidget);
  });

  testWidgets('a card with nothing under it opens the catalog tab with the list', (tester) async {
    final (router, adapter) = await _open(tester, from: '/product/20');
    expect(router.canPop(), isFalse);
    await tester.tap(find.text('Цемент').first);
    await tester.pumpAndSettle();
    expect(_listCategory(adapter), 'cement');
    expect(find.text('Товар cement'), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
  });
}
