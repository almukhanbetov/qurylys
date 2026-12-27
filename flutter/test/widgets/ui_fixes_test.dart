import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qurylys_mobile/core/app_providers.dart';
import 'package:qurylys_mobile/core/network/api_client.dart';
import 'package:qurylys_mobile/features/product_form/data/characteristics.dart';
import 'package:qurylys_mobile/features/product_form/ui/characteristic_fields.dart';

import '../support/fakes.dart';
import '../support/harness.dart';

// The small layout notes of the phone acceptance (stage 9, UI-1…UI-4).

const _long = 'Беріктік класы немесе маркасы (паспорт бойынша)';

FakeReply _answer(RequestOptions r) {
  Object? data;
  if (r.path == '/categories/tree') {
    data = [
      for (final (i, kk, ru) in [(1, 'Тақта материалдары', 'Плиточные материалы'), (2, 'Құралдар', 'Инструменты')])
        {
          'id': i,
          'slug': 's$i',
          'name_kk': kk,
          'name_ru': ru,
          'parent_id': null,
          'depth': 0,
          'product_count': 1,
          'children': [],
        },
    ];
  } else if (r.path == '/products') {
    data = {'items': [], 'page': 1, 'page_size': 24, 'total': 0, 'total_pages': 0};
  } else {
    data = [];
  }
  return FakeReply(200, {'data': data});
}

Future<void> _app(WidgetTester tester, String at, {String locale = 'kk', double textScale = 1}) async {
  final api = ApiClient(
    baseUrl: 'http://test/api/v1',
    session: memorySession(),
    locale: () => locale,
    adapter: FakeAdapter(_answer),
  );
  await pumpApp(
    tester,
    appRouter: true,
    initial: at,
    locale: locale,
    textScale: textScale,
    overrides: [apiClientProvider.overrideWithValue(api)],
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('UI-1: the sort button shows the short name, the sheet the full one', (tester) async {
    await _app(tester, '/catalog/products?q=x');
    expect(find.text(kk.sortShortNewest), findsOneWidget);
    expect(find.text(kk.sortNewest), findsNothing);
    await tester.tap(find.text(kk.sortShortNewest));
    await tester.pumpAndSettle();
    expect(find.text(kk.sortNewest), findsOneWidget);
  });

  testWidgets('UI-2: a long word of a home tile is not broken in the middle with large system text', (tester) async {
    await _app(tester, '/home', locale: 'ru', textScale: 1.25);
    const label = 'Плиточные материалы';
    final p = tester.renderObject<RenderParagraph>(find.text(label));
    final word = p.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: 'Плиточные'.length));
    expect({for (final b in word) b.top}, hasLength(1), reason: 'the first word is drawn on one line, not broken');
    expect(p.didExceedMaxLines, isFalse);
  });

  testWidgets('UI-3: a long name is shown in full under the field, the required mark stays', (tester) async {
    final template = CategoryTemplate.fromJson({
      'code': 'test',
      'version': 1,
      'units': ['bag'],
      'packages': [],
      'gtin_optional': false,
      'attributes': [
        {'code': 'strength', 'type': 'text', 'name_kk': _long, 'name_ru': _long, 'required': true},
        {'code': 'kind', 'type': 'text', 'name_kk': 'Түрі', 'name_ru': 'Вид', 'required': true},
      ],
    });
    await pumpApp(
      tester,
      locale: 'kk',
      child: Scaffold(
        body: SingleChildScrollView(
          child: CharacteristicFields(template: template, values: const {}, showRequired: false, onChanged: (_, _) {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(' *'), findsNWidgets(2));
    expect(find.text(_long), findsNWidgets(2), reason: 'the label and the full name under the field');
    expect(find.text('Түрі'), findsOneWidget, reason: 'a short name is not repeated');
  });

  test('UI-4: the sources of a GTIN are named as on the site', () {
    expect([ru.srcManufacturer, ru.srcPackaging], ['Изготовитель', 'Официальная упаковка']);
    expect([kk.srcManufacturer, kk.srcPackaging], ['Өндіруші', 'Ресми қаптама']);
  });
}
