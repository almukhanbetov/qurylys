import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:qurylys_mobile/core/app_providers.dart';
import 'package:qurylys_mobile/core/network/api_client.dart';
import 'package:qurylys_mobile/features/catalog_requests/ui/request_screens.dart';
import 'package:qurylys_mobile/features/product_form/data/product_form_repository.dart';

import '../support/fakes.dart';
import '../support/harness.dart';

final _request = <String, Object?>{
  'id': 5,
  'status': 'draft',
  'submission_no': 0,
  'category_id': 2,
  'category_kk': 'Кабель',
  'category_ru': 'Кабель',
  'name_kk': 'Кабель kk',
  'name_ru': 'Кабель ru',
  'brand': '',
  'brand_id': null,
  'unit': 'meter',
  'description_kk': 'Сипаттама',
  'description_ru': 'Описание',
  'gtin': null,
  'gtin_source_kind': null,
  'gtin_source': '',
  'no_gtin_reason': 'Навалом',
  'characteristics': {'length_m': '100', 'laying': 'ground'},
  'details': {
    'manufacturer': 'Завод',
    'country_code': 'KZ',
    'mpn': 'A-1',
    'net_weight_g': 750,
    'gross_weight_g': null,
    'package_length_mm': 300,
    'package_width_mm': null,
    'package_height_mm': null,
  },
  'image_ids': [7],
  'offer': {
    'seller_sku': 'S-1',
    'vat_status': 'with_vat',
    'pack_size': '100',
    'pack_kind': 'coil',
    'pack_gtin': '4870000000012',
    'stock_quantity': '500',
    'city': '',
    'retail': {'price_tiyn': 125050, 'sale_mode': 'piece', 'min_quantity': '1', 'step_quantity': '1'},
    'wholesale': null,
    'large_wholesale': null,
  },
  'offer_id': null,
  'attributes': [],
  'gtin_confirmed': false,
  'comment': '',
  'product_id': null,
  'catalog_no': null,
  'updated_at': '2026-12-20T10:00:00Z',
  'events': [],
};

FakeReply _answer(RequestOptions r) {
  Object? data;
  if (r.path.endsWith('/catalog-requests/5')) data = _request;
  if (r.path == '/product-images') data = {'id': 8};
  if (r.path.endsWith('/brands')) data = [];
  if (r.path.endsWith('/gtin-check')) data = {'gtin': r.queryParameters['gtin'], 'card': null, 'request': null};
  if (r.path == '/countries') {
    data = [
      {'code': 'KZ', 'name_kk': 'Қазақстан', 'name_ru': 'Казахстан'},
    ];
  }
  if (r.path.startsWith('/categories/tree')) {
    data = [
      {
        'id': 2, 'parent_id': null, 'slug': 'cable', 'name_kk': 'Кабель', 'name_ru': 'Кабель', 'depth': 0, //
        'product_count': 0, 'children': [],
      },
    ];
  }
  if (r.path == '/categories/2/template') {
    data = {
      'code': 'cable',
      'version': 1,
      'units': ['meter'],
      'packages': ['coil'],
      'gtin_optional': true,
      'attributes': [
        {'code': 'length_m', 'type': 'number', 'name_kk': 'Ұзындығы', 'name_ru': 'Длина бухты', 'required': true},
        {
          'code': 'laying',
          'type': 'multi_enum',
          'name_kk': 'Төсеу',
          'name_ru': 'Прокладка',
          'required': true,
          'options': [
            {'code': 'indoor', 'name_kk': 'Ішкі', 'name_ru': 'внутри'},
            {'code': 'outdoor', 'name_kk': 'Сыртқы', 'name_ru': 'снаружи'},
            {'code': 'ground', 'name_kk': 'Жерде', 'name_ru': 'в земле'},
          ],
        },
      ],
    };
  }
  return FakeReply(200, {'data': data});
}

Future<FakeAdapter> _open(WidgetTester tester, [Map<String, Object?> change = const {}]) async {
  final adapter = FakeAdapter((r) {
    final reply = _answer(r);
    return r.path.endsWith('/catalog-requests/5')
        ? FakeReply(200, {
            'data': {..._request, ...change},
          })
        : reply;
  });
  final api = ApiClient(baseUrl: 'http://test/api/v1', session: memorySession(), locale: () => 'ru', adapter: adapter);
  await pumpApp(
    tester,
    initial: '/edit',
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const Scaffold(),
        routes: [GoRoute(path: 'edit', builder: (_, _) => const RequestFormScreen(id: 5))],
      ),
    ],
    me: meWith(companies: [membership()], active: 10),
    overrides: [
      apiClientProvider.overrideWithValue(api),
      lostPhotosProvider.overrideWithValue(() async => const []),
      photoPickerProvider.overrideWithValue(
        (source, left) async => [
          Uint8List.fromList(const [1, 2, 3]),
        ],
      ),
    ],
  );
  return adapter;
}

/// Scrolls [list] by [step] until [f] is built. Small steps without a drag:
/// the form builds only what is on the screen, and a drag from its middle may
/// start on a multiline field, whose own scrolling takes the gesture.
Future<void> _reveal(WidgetTester tester, Finder list, Finder f, double step) async {
  final position = tester.state<ScrollableState>(list).position;
  for (var i = 0; i < 200 && f.evaluate().isEmpty; i++) {
    position.jumpTo((position.pixels + step).clamp(position.minScrollExtent, position.maxScrollExtent));
    await tester.pump();
  }
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
}

void main() {
  // «GTIN нет» is kept only by its reason: the draft is saved with it and opens
  // with the same choice; the server asks for the reason again on submission.
  testWidgets('a draft without a GTIN opens as «GTIN нет» and is not saved without the reason', (tester) async {
    final adapter = await _open(tester);
    final list = find.byType(Scrollable).first;
    final none = find.widgetWithText(SwitchListTile, ru.pfWithoutGtin);
    await tester.scrollUntilVisible(none, 200, scrollable: list);
    expect(tester.widget<SwitchListTile>(none).value, isTrue);
    final reason = find.widgetWithText(TextFormField, ru.pfNoGtinReason);
    await _reveal(tester, list, reason, 50);
    expect(find.descendant(of: reason, matching: find.text('Навалом')), findsOneWidget);

    await tester.enterText(reason, '  ');
    await tester.scrollUntilVisible(find.text(ru.saveDraft), 300, scrollable: list);
    await tester.ensureVisible(find.text(ru.saveDraft));
    await tester.pumpAndSettle();
    await tester.tap(find.text(ru.saveDraft));
    await tester.pumpAndSettle();
    expect(adapter.requests.where((r) => r.method == 'PUT'), isEmpty);
    await _reveal(tester, list, reason, -50);
    expect(find.descendant(of: reason, matching: find.text(ru.required)), findsOneWidget);

    await tester.enterText(reason, 'Навалом, без упаковки');
    await tester.scrollUntilVisible(find.text(ru.saveDraft), 300, scrollable: list);
    await tester.ensureVisible(find.text(ru.saveDraft));
    await tester.pumpAndSettle();
    await tester.tap(find.text(ru.saveDraft));
    await tester.pumpAndSettle();
    final sent = adapter.requests.singleWhere((r) => r.method == 'PUT').data as Map<String, Object?>;
    expect(
      (sent['gtin'], sent['gtin_source_kind'], sent['gtin_source'], sent['no_gtin_reason']),
      (null, null, '', 'Навалом, без упаковки'),
    );
  });

  testWidgets('a draft without a GTIN and without a reason opens as «GTIN есть»', (tester) async {
    final adapter = await _open(tester, {'no_gtin_reason': ''});
    final list = find.byType(Scrollable).first;
    final none = find.widgetWithText(SwitchListTile, ru.pfWithoutGtin);
    await tester.scrollUntilVisible(none, 200, scrollable: list);
    expect(tester.widget<SwitchListTile>(none).value, isFalse);
    expect(find.widgetWithText(TextFormField, ru.pfNoGtinReason), findsNothing);
    expect(adapter.requests.where((r) => r.method == 'PUT'), isEmpty);
  });

  testWidgets('a saved request opens with everything and is sent back whole', (tester) async {
    final adapter = FakeAdapter(_answer);
    final api = ApiClient(
      baseUrl: 'http://test/api/v1',
      session: memorySession(),
      locale: () => 'ru',
      adapter: adapter,
    );
    await pumpApp(
      tester,
      initial: '/edit',
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(),
          routes: [GoRoute(path: 'edit', builder: (_, _) => const RequestFormScreen(id: 5))],
        ),
      ],
      me: meWith(companies: [membership()], active: 10),
      overrides: [
        apiClientProvider.overrideWithValue(api),
        lostPhotosProvider.overrideWithValue(() async => const []),
        photoPickerProvider.overrideWithValue(
          (source, left) async => [
            Uint8List.fromList(const [1, 2, 3]),
          ],
        ),
      ],
    );
    expect(find.text('Кабель ru'), findsOneWidget);

    final list = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text(ru.pfPhotoAdd), 200, scrollable: list);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(ru.pfPhotoAdd));
    await tester.tap(find.text(ru.pfPhotoAdd));
    await tester.pumpAndSettle();
    await tester.tap(find.text(ru.pfPhotoGallery));
    await tester.pumpAndSettle();
    expect(find.text(ru.pfPhotoMakeMain), findsOneWidget);
    await tester.tap(find.text(ru.pfPhotoMakeMain));
    await tester.pumpAndSettle();

    // A list of several values: one check box per option, the saved one checked.
    final laying = find.byKey(const ValueKey('laying-outdoor'));
    await tester.scrollUntilVisible(laying, -200, scrollable: list);
    // The counter: both required fields are filled in, nothing is missing.
    await _reveal(tester, list, find.byKey(const ValueKey('characteristics-counter')), -50);
    expect(find.text(ru.pfCounter(2, 2, 2)), findsOneWidget);
    expect(find.text(ru.pfCounterMissing(1)), findsNothing);
    await tester.scrollUntilVisible(laying, 200, scrollable: list);
    expect(find.text(ru.pfSeveral), findsOneWidget);
    expect(tester.widget<CheckboxListTile>(find.byKey(const ValueKey('laying-ground'))).value, isTrue);
    await tester.tap(laying);
    await tester.pumpAndSettle();

    // A wrong weight is named and nothing is sent.
    await tester.scrollUntilVisible(find.text(ru.pfNetWeight), 200, scrollable: list);
    final net = find.widgetWithText(TextFormField, ru.pfNetWeight);
    await tester.enterText(net, 'abc');
    await tester.scrollUntilVisible(find.text(ru.saveDraft), 300, scrollable: list);
    await tester.tap(find.text(ru.saveDraft));
    await tester.pumpAndSettle();
    expect(adapter.requests.where((r) => r.method == 'PUT'), isEmpty);
    await tester.scrollUntilVisible(find.text(ru.errNetWeight), -200, scrollable: list);
    await tester.enterText(net, '0,8');

    await tester.scrollUntilVisible(find.text(ru.saveDraft), 300, scrollable: list);
    await tester.tap(find.text(ru.saveDraft));
    await tester.pumpAndSettle();
    final sent = adapter.requests.singleWhere((r) => r.method == 'PUT').data as Map<String, Object?>;
    expect(sent['image_ids'], [8, 7]);
    expect(sent['characteristics'], {'length_m': '100', 'laying': 'outdoor,ground'}); // in the order of the options
    expect(sent['no_gtin_reason'], 'Навалом');
    expect((sent['details'] as Map)['net_weight_g'], 800);
    expect((sent['details'] as Map)['country_code'], 'KZ');
    final offer = sent['offer'] as Map;
    expect(
      (offer['pack_kind'], offer['pack_gtin'], (offer['retail'] as Map)['price_tiyn']),
      ('coil', '4870000000012', 125050),
    );
  });

  // K2A: a change request of a card with offers keeps its GTIN, category,
  // unit and filled-in fields; it has no offer.
  testWidgets('a change request of a card with offers sends no GTIN and no offer', (tester) async {
    final adapter = await _open(tester, {
      'kind': 'change',
      'target_product_id': 40,
      'gtin': null,
      'no_gtin_reason': '',
      'offer': null,
      'target': {
        'id': 40,
        'catalog_no': 'Q-000040',
        'gtin': '4870000000012',
        'brand_id': null,
        'offer_count': 2,
        'characteristics': {'length_m': '100'},
        'details': {'manufacturer': 'Завод', 'mpn': ''},
      },
    });
    expect(find.text(ru.changeTitle('Q-000040')), findsOneWidget);
    expect(find.text(ru.changeLinked), findsOneWidget);
    final category = find.byType(DropdownButtonFormField<int>);
    expect(
      tester
          .widget<DropdownButton<int>>(find.descendant(of: category, matching: find.byType(DropdownButton<int>)))
          .onChanged,
      isNull,
    );
    final manufacturer = find.widgetWithText(TextFormField, ru.pfManufacturer);
    await _reveal(tester, find.byType(Scrollable).first, find.widgetWithText(TextFormField, ru.pfMpn), 50);
    expect(
      tester.widget<TextField>(find.descendant(of: manufacturer, matching: find.byType(TextField))).enabled,
      isFalse,
    );
    final mpn = find.widgetWithText(TextFormField, ru.pfMpn);
    expect(
      tester.widget<TextField>(find.descendant(of: mpn, matching: find.byType(TextField))).enabled,
      isNot(isFalse),
    );

    final list = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text(ru.changeGtin('4870000000012')), 200, scrollable: list);
    expect(find.widgetWithText(TextFormField, ru.gtin), findsNothing);
    await tester.scrollUntilVisible(find.text(ru.saveDraft), 300, scrollable: list);
    expect(find.text(ru.pfOfferNow), findsNothing);
    await tester.tap(find.text(ru.saveDraft));
    await tester.pumpAndSettle();
    final sent = adapter.requests.singleWhere((r) => r.method == 'PUT').data as Map<String, Object?>;
    expect((sent['gtin'], sent['gtin_source_kind'], sent['offer']), (null, null, null));
    expect(sent['characteristics'], {'length_m': '100', 'laying': 'ground'});
  });

  testWidgets('a whole GTIN typed in a new request is checked at once', (tester) async {
    final adapter = await _open(tester, {'no_gtin_reason': ''});
    adapter.requests.clear();
    final list = find.byType(Scrollable).first;
    final field = find.widgetWithText(TextFormField, ru.gtin);
    await tester.scrollUntilVisible(field, 200, scrollable: list);
    await tester.enterText(field, '4870000000012');
    await tester.pumpAndSettle();
    expect(adapter.requests.where((r) => r.path.endsWith('/gtin-check')), hasLength(1));
    expect(find.text(ru.gtinFree), findsOneWidget);
  });
}
