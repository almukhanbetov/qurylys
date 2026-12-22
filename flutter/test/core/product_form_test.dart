import 'package:flutter_test/flutter_test.dart';
import 'package:qurylys_mobile/features/product_form/data/characteristics.dart';
import 'package:qurylys_mobile/features/product_form/data/product_details.dart';

final template = CategoryTemplate.fromJson({
  'code': 'test',
  'version': 1,
  'units': ['meter'],
  'packages': ['coil'],
  'gtin_optional': false,
  'attributes': [
    {
      'code': 'kind',
      'type': 'enum',
      'name_kk': 'Түрі',
      'name_ru': 'Вид',
      'required': true,
      'options': [
        {'code': 'power', 'name_kk': 'Күштік', 'name_ru': 'Силовой'},
        {'code': 'data', 'name_kk': 'Деректер', 'name_ru': 'Данные'},
      ],
    },
    {
      'code': 'cores',
      'type': 'groups',
      'name_kk': 'Талсымдар',
      'name_ru': 'Жилы',
      'required': true,
      'max': '1000',
      'show_if': {
        'attribute': 'kind',
        'in': ['power'],
      },
    },
    {'code': 'voltage', 'type': 'integer', 'name_kk': 'Кернеу', 'name_ru': 'Напряжение', 'required': false, 'min': '1'},
  ],
});

void main() {
  test('weights and sides are exact integers', () {
    expect(kilograms(750), '0,75');
    expect(kilograms(25000), '25');
    expect(kilograms(1), '0,001');
    expect(grams('0,75'), 750);
    expect(grams('1 250.5'), 1250500);
    for (final bad in ['0', '-1', '1,2345', 'abc', '']) {
      expect(grams(bad), isNull, reason: bad);
    }
    expect(millimetres('600'), 600);
    expect(millimetres('6,5'), isNull);
    expect(millimetres('0'), isNull);
  });

  test('only the visible, filled-in characteristics are sent', () {
    final values = {'kind': 'data', 'cores': '3×25', 'voltage': ' 220 ', 'other': 'x'};
    expect(visibleFields(template, values).map((f) => f.code), ['kind', 'voltage']);
    expect(applicable(template, values), {'kind': 'data', 'voltage': '220'});
    expect(applicable(template, {...values, 'kind': 'power'})['cores'], '3×25');
    expect(applicable(null, values), isEmpty);
    expect(allowedUnit(template, 'piece'), 'meter');
    expect(allowedUnit(null, 'piece'), 'piece');
  });

  test('hints follow the rules of the server', () {
    final [kind, cores, voltage] = template.attributes;
    expect(fieldProblem(kind, ''), FieldProblem.required);
    expect(fieldProblem(voltage, ''), isNull);
    expect(fieldProblem(voltage, 'x'), FieldProblem.notANumber);
    expect(fieldProblem(voltage, '1,5'), FieldProblem.notAnInteger);
    expect(fieldProblem(voltage, '0'), FieldProblem.outOfRange);
    expect(fieldProblem(cores, '3×25+1×16'), isNull);
    expect(fieldProblem(cores, '3×25+1×25'), FieldProblem.invalidGroups);
    expect(fieldProblem(cores, '3×'), FieldProblem.invalidGroups);
    expect(fieldProblem(cores, '×'), FieldProblem.required);
    expect(groupRows('3×25+×').length, 2);
    expect(joinRows([(count: '3', size: '25'), (count: '1', size: '16,5')]), '3×25+1×16,5');
  });
}
