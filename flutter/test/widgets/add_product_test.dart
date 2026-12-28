import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:qurylys_mobile/core/app_providers.dart';
import 'package:qurylys_mobile/core/network/api_client.dart';
import 'package:qurylys_mobile/features/seller_offers/ui/offer_screens.dart';

import '../support/fakes.dart';
import '../support/harness.dart';

Map<String, Object?> _card(int id, {bool hasOffer = false, bool canChange = false, int? changeRequest}) => {
  'id': id,
  'catalog_no': 'Q-0000$id',
  'name_kk': 'Тауар $id',
  'name_ru': 'Товар $id',
  'unit': 'piece',
  'gtin': '4870000000012',
  'packages': <String>[],
  'has_offer': hasOffer,
  'can_change': canChange,
  'change_request_id': changeRequest,
};

/// «Добавить товар» (K2A): one entry with search, the GTIN check and a new
/// card through a request.
Future<(FakeAdapter, GoRouter)> _open(WidgetTester tester, List<Map<String, Object?>> cards, {Object? check}) async {
  final adapter = FakeAdapter((r) {
    Object? data;
    if (r.path.endsWith('/offer-cards')) data = cards;
    if (r.path.endsWith('/gtin-check')) data = check;
    if (r.method == 'POST' && r.path.endsWith('/catalog-requests')) data = {'id': 12};
    return FakeReply(200, {'data': data});
  });
  final api = ApiClient(baseUrl: 'http://test/api/v1', session: memorySession(), locale: () => 'ru', adapter: adapter);
  final router = await pumpApp(
    tester,
    initial: '/offer',
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const Scaffold(),
        routes: [
          GoRoute(path: 'offer', builder: (_, _) => const OfferFormScreen()),
          GoRoute(path: 'account/requests/new', builder: (_, s) => Text('new ${s.uri.queryParameters['gtin']}')),
          GoRoute(path: 'account/requests/:id', builder: (_, s) => Text('request ${s.pathParameters['id']}')),
        ],
      ),
    ],
    me: meWith(companies: [membership()], active: 10),
    overrides: [apiClientProvider.overrideWithValue(api)],
  );
  // Both ways at once: the form offers a new product before any search.
  expect(find.text(ru.createCard), findsOneWidget);
  await tester.tap(find.text(ru.pickCard));
  await tester.pumpAndSettle();
  return (adapter, router);
}

Future<void> _search(WidgetTester tester, String q) async {
  await tester.enterText(find.byType(TextField).last, q);
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a card already offered is not chosen, but a change can be proposed', (tester) async {
    final (adapter, _) = await _open(tester, [_card(40, hasOffer: true, canChange: true), _card(41, changeRequest: 9)]);
    expect(find.text(ru.proposeChange), findsOneWidget);
    expect(find.text(ru.changeRequestN(9)), findsOneWidget);
    expect(tester.widget<ListTile>(find.widgetWithText(ListTile, 'Товар 40')).onTap, isNull);

    await tester.tap(find.text(ru.proposeChange));
    await tester.pumpAndSettle();
    final post = adapter.requests.singleWhere((r) => r.method == 'POST');
    expect(post.data, {'target_product_id': 40});
    expect(find.text('request 12'), findsOneWidget);
  });

  testWidgets('a GTIN without a card opens a new request with it', (tester) async {
    final (adapter, _) = await _open(tester, const [], check: {'gtin': '4870000000012', 'card': null, 'request': null});
    await _search(tester, '4870000000012');
    expect(adapter.requests.where((r) => r.path.endsWith('/gtin-check')), hasLength(1));
    expect(find.text(ru.gtinFree), findsOneWidget);
    await tester.tap(find.descendant(of: find.byType(DraggableScrollableSheet), matching: find.text(ru.createCard)));
    await tester.pumpAndSettle();
    expect(find.text('new 4870000000012'), findsOneWidget);
  });

  testWidgets('the company\'s own request with the GTIN is named', (tester) async {
    await _open(
      tester,
      const [],
      check: {
        'gtin': '4870000000012',
        'card': {
          'id': 40,
          'catalog_no': 'Q-000040',
          'name_kk': 'Т',
          'name_ru': 'Т',
          'usable': false,
          'has_offer': false,
        },
        'request': {'id': 7, 'status': 'draft'},
      },
    );
    await _search(tester, '4870000000012');
    expect(find.text(ru.gtinCardHidden('Q-000040')), findsOneWidget);
    expect(find.textContaining('№7'), findsOneWidget);
  });
}
