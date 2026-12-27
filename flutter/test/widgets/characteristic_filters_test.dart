import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qurylys_mobile/core/app_providers.dart';
import 'package:qurylys_mobile/core/network/api_client.dart';
import 'package:qurylys_mobile/features/catalog/ui/product_list_screen.dart';
import 'package:qurylys_mobile/features/catalog/data/catalog_models.dart';

import '../support/fakes.dart';
import '../support/harness.dart';

/// The facets as the server counts them: those of drill_purpose ignore its own filter.
Map<String, Object?> _facets(bool metal) => {
  'category': 'drill-bits',
  'total': metal ? 3 : 8,
  'facets': [
    {
      'code': 'drill_purpose',
      'name_kk': 'Мақсаты',
      'name_ru': 'Назначение',
      'type': 'multi_enum',
      'kind': 'options', //
      'filter': 'primary', 'count': 8, 'selected': metal,
      'options': [
        {'code': 'concrete', 'name_kk': 'бетон', 'name_ru': 'бетон', 'count': 5, 'selected': false},
        {'code': 'metal', 'name_kk': 'металл', 'name_ru': 'металл', 'count': 3, 'selected': metal},
        {'code': 'stone', 'name_kk': 'тас', 'name_ru': 'камень', 'count': 0, 'selected': false},
      ],
    },
    {
      'code': 'drill_diameter_mm', 'name_kk': 'Диаметрі', 'name_ru': 'Диаметр', 'type': 'number', 'kind': 'number', //
      'filter': 'primary', 'unit_kk': 'мм', 'unit_ru': 'мм', 'min': '5', 'max': '16', 'count': 8, 'selected': false,
    },
    {
      'code': 'drill_material', 'name_kk': 'Материалы', 'name_ru': 'Материал', 'type': 'enum', 'kind': 'options', //
      'filter': 'secondary', 'count': 8, 'selected': false,
      'options': [
        {'code': 'carbide', 'name_kk': 'қатты қорытпа', 'name_ru': 'твёрдый сплав', 'count': 5, 'selected': false},
      ],
    },
  ],
};

FakeReply _answer(RequestOptions r) {
  Object? data;
  if (r.path == '/categories/tree') {
    data = [
      {
        'id': 2,
        'parent_id': null,
        'slug': 'drill-bits',
        'name_kk': 'Бұрғылар',
        'name_ru': 'Свёрла и буры',
        'depth': 0, //
        'product_count': 8, 'children': [],
      },
    ];
  }
  if (r.path == '/categories/drill-bits/facets') data = _facets(r.queryParameters['f.drill_purpose'] == 'metal');
  if (r.path == '/products') data = {'items': [], 'page': 1, 'page_size': 24, 'total': 0, 'total_pages': 0};
  return FakeReply(200, {'data': data});
}

void main() {
  testWidgets('characteristic filters: chosen in the sheet, sent as the API takes them, removed by the chip', (
    tester,
  ) async {
    final adapter = FakeAdapter(_answer);
    final api = ApiClient(
      baseUrl: 'http://test/api/v1',
      session: memorySession(),
      locale: () => 'ru',
      adapter: adapter,
    );
    await pumpApp(
      tester,
      child: const ProductListScreen(initial: ProductQuery(category: 'drill-bits')),
      overrides: [apiClientProvider.overrideWithValue(api)],
    );
    await tester.pumpAndSettle();
    Map<String, dynamic> lastProducts() => adapter.requests.lastWhere((r) => r.path == '/products').queryParameters;

    // The toolbar scrolls on a narrow phone.
    await tester.ensureVisible(find.byKey(const ValueKey('characteristics')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('characteristics')));
    await tester.pumpAndSettle();
    // The main ones at once, a value no card has is not offered, the others under "more".
    expect(find.byKey(const ValueKey('facet-drill_purpose-concrete')), findsOneWidget);
    expect(find.byKey(const ValueKey('facet-drill_purpose-stone')), findsNothing);
    expect(find.byKey(const ValueKey('facet-drill_material')), findsNothing);
    await tester.tap(find.text(ru.characteristicsMore(1)));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('facet-drill_material')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('facet-drill_purpose-metal')));
    await tester.pumpAndSettle();
    expect(find.text(ru.foundCount(3)), findsOneWidget); // recounted with the draft
    await tester.enterText(find.byKey(const ValueKey('facet-drill_diameter_mm-min')), '6,5');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('characteristics-apply')));
    await tester.pumpAndSettle();

    expect(lastProducts()['f.drill_purpose'], 'metal');
    expect(lastProducts()['min.drill_diameter_mm'], '6.5');
    expect(lastProducts()['category'], 'drill-bits');
    expect(find.text('Назначение: металл'), findsOneWidget);
    expect(find.text('Диаметр: от 6,5 мм', skipOffstage: false), findsOneWidget);

    final remove = find.descendant(
      of: find.widgetWithText(InputChip, 'Назначение: металл'),
      matching: find.byIcon(Icons.close_rounded),
    );
    await tester.ensureVisible(remove);
    await tester.pumpAndSettle();
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(lastProducts().containsKey('f.drill_purpose'), isFalse);
    expect(lastProducts()['min.drill_diameter_mm'], '6.5');
  });

  test('another category drops the characteristic filters; they go only with a category', () {
    const q = ProductQuery(category: 'drill-bits', attrs: {'f.drill_purpose': 'metal'});
    expect(q.toQuery(1, 24)['f.drill_purpose'], 'metal');
    expect(q.copyWith(category: () => 'cement').attrs, isEmpty);
    expect(q.copyWith(sort: ProductSort.offers).attrs, q.attrs);
    expect(const ProductQuery(attrs: {'f.x': 'a'}).toQuery(1, 24).containsKey('f.x'), isFalse);
    expect(q, const ProductQuery(category: 'drill-bits', attrs: {'f.drill_purpose': 'metal'}));
    expect(q.hashCode, const ProductQuery(category: 'drill-bits', attrs: {'f.drill_purpose': 'metal'}).hashCode);
  });
}
