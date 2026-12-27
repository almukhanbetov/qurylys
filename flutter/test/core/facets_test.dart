import 'package:flutter_test/flutter_test.dart';
import 'package:qurylys_mobile/features/catalog/data/catalog_models.dart';
import 'package:qurylys_mobile/features/catalog/data/facets.dart';

/// The same cases as frontend/src/lib/facets.test.ts.
final purpose = Facet.fromJson({
  'code': 'drill_purpose', 'name_kk': 'Мақсаты', 'name_ru': 'Назначение', 'kind': 'options', 'filter': 'primary', //
  'count': 8, 'selected': false,
  'options': [
    {'code': 'concrete', 'name_kk': 'бетон', 'name_ru': 'бетон', 'count': 5},
    {'code': 'metal', 'name_kk': 'металл', 'name_ru': 'металл', 'count': 3},
    {'code': 'wood', 'name_kk': 'ағаш', 'name_ru': 'дерево', 'count': 2},
  ],
});
final diameter = Facet.fromJson({
  'code': 'drill_diameter_mm', 'name_kk': 'Диаметрі', 'name_ru': 'Диаметр', 'kind': 'number', 'filter': 'primary', //
  'unit_kk': 'мм', 'unit_ru': 'мм', 'min': '5', 'max': '16', 'count': 8, 'selected': false,
});
final rectified = Facet.fromJson({
  'code': 'rectified',
  'name_kk': 'Ректификация',
  'name_ru': 'Ректификация',
  'kind': 'boolean',
  'filter': 'secondary', //
  'true_count': 1, 'false_count': 1, 'count': 2, 'selected': false,
});
final cores = Facet.fromJson({
  'code': 'core_groups', 'name_kk': 'Талсымдар', 'name_ru': 'Жилы', 'kind': 'values', 'filter': 'primary', //
  'values': [
    {'value': '3×2.5', 'count': 2},
  ],
  'count': 2,
  'selected': false,
});

List<String> chips(Attrs a, {bool kk = false, List<Facet>? facets}) => [
  for (final c in attrChips(
    facets ?? [purpose, diameter, rectified, cores],
    a,
    kk: kk,
    from: (v) => kk ? '$v бастап' : 'от $v',
    to: (v) => kk ? '$v дейін' : 'до $v',
    yes: kk ? 'Иә' : 'Да',
    no: kk ? 'Жоқ' : 'Нет',
  ))
    c.label,
];

void main() {
  test('values keep the order of the list; ranges and yes/no are set and cleared', () {
    var a = toggleValue({}, purpose, 'wood', true);
    a = toggleValue(a, purpose, 'concrete', true);
    expect(a['f.drill_purpose'], 'concrete,wood');
    expect(toggleValue(toggleValue(a, purpose, 'concrete', false), purpose, 'wood', false), isEmpty);
    a = setRange(a, 'drill_diameter_mm', '6', '');
    a = setBool(a, 'rectified', 'true');
    expect(activeCount(a), 3);
    expect(clearAttr(a, 'drill_diameter_mm'), {'f.drill_purpose': 'concrete,wood', 'b.rectified': 'true'});
    expect(decimal(' 6,5 '), '6.5');
    expect(decimal(''), '');
    expect(decimal('1e3'), isNull);
  });

  test('chips name the characteristic and the values in the language', () {
    expect(
      chips({
        'f.drill_purpose': 'metal,wood',
        'min.drill_diameter_mm': '6',
        'b.rectified': 'false',
        'f.core_groups': '3×2.5',
      }),
      ['Назначение: металл, дерево', 'Диаметр: от 6 мм', 'Ректификация: Нет', 'Жилы: 3×2,5'],
    );
    expect(chips({'min.drill_diameter_mm': '6', 'max.drill_diameter_mm': '10.5'}, kk: true), ['Диаметрі: 6–10,5 мм']);
    expect(chips({'max.drill_diameter_mm': '10'}, kk: true), ['Диаметрі: 10 дейін мм']);
  });
}
