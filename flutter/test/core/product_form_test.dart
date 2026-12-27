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
    {'code': 'mark', 'type': 'text', 'name_kk': 'Маркасы', 'name_ru': 'Марка', 'required': false, 'max_length': 4},
    {
      'code': 'cross_section',
      'type': 'number',
      'name_kk': 'Қимасы',
      'name_ru': 'Сечение',
      'unit_kk': 'мм²',
      'unit_ru': 'мм²',
      'unit_code': 'mm2',
      'quantity': 'area',
      'required': false,
    },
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
    expect(visibleFields(template, values).map((f) => f.code), ['kind', 'voltage', 'laying', 'mark', 'cross_section']);
    expect(applicable(template, values), {'kind': 'data', 'voltage': '220'});
    expect(applicable(template, {...values, 'kind': 'power'})['cores'], '3×25');
    expect(applicable(null, values), isEmpty);
    expect(allowedUnit(template, 'piece'), 'meter');
    expect(allowedUnit(null, 'piece'), 'piece');
  });

  test('hints follow the rules of the server', () {
    final [kind, cores, voltage, ..._] = template.attributes;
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

  test('a list of several values: known codes in the order of the options', () {
    final laying = template.attributes.firstWhere((f) => f.code == 'laying');
    expect(chosen(laying, 'ground, indoor,ground,other'), ['indoor', 'ground']);
    expect(toggle(laying, 'ground', 'indoor', true), 'indoor,ground');
    expect(toggle(laying, 'indoor,ground', 'ground', false), 'indoor');
    expect(toggle(laying, 'indoor', 'indoor', false), '');
    expect(applicable(template, {'kind': 'data', 'laying': 'ground,indoor,x'})['laying'], 'indoor,ground');
    expect(applicable(template, {'kind': 'data', 'laying': 'x'}).containsKey('laying'), isFalse);
    expect(fieldProblem(laying, ''), FieldProblem.required);
    expect(fieldProblem(laying, 'x'), FieldProblem.required);
    expect(fieldProblem(laying, 'outdoor'), isNull);
  });

  test('text limit, unit code and the reasons of the server', () {
    final mark = template.attributes.firstWhere((f) => f.code == 'mark');
    final section = template.attributes.firstWhere((f) => f.code == 'cross_section');
    expect((mark.textLimit, template.attributes.first.textLimit), (4, 200));
    expect(fieldProblem(mark, 'ВВГн'), isNull);
    expect(fieldProblem(mark, 'ВВГнг'), FieldProblem.tooLong);
    expect(fieldProblem(mark, '🔌🔌🔌🔌'), isNull, reason: 'characters, not UTF-16 units');
    expect((section.unitCode, section.quantity), ('mm2', 'area'));
    expect(
      problems(template, {
        'kind': 'power',
        'cores': '3×',
        'voltage': '0',
        'mark': 'ВВГнг',
      }).map((k, p) => MapEntry(k, p.reason)),
      {'cores': 'invalid_groups', 'voltage': 'out_of_range', 'laying': 'required', 'mark': 'invalid_text'},
    );
  });
}
