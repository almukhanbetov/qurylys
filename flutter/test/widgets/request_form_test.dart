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
  'characteristics': {'length_m': '100'},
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
      ],
    };
  }
  return FakeReply(200, {'data': data});
}

void main() {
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
    expect(sent['characteristics'], {'length_m': '100'});
    expect(sent['no_gtin_reason'], 'Навалом');
    expect((sent['details'] as Map)['net_weight_g'], 800);
    expect((sent['details'] as Map)['country_code'], 'KZ');
    final offer = sent['offer'] as Map;
    expect(
      (offer['pack_kind'], offer['pack_gtin'], (offer['retail'] as Map)['price_tiyn']),
      ('coil', '4870000000012', 125050),
    );
  });
}
