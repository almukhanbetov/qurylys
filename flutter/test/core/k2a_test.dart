import 'package:flutter_test/flutter_test.dart';
import 'package:qurylys_mobile/features/catalog_requests/data/catalog_request_models.dart';
import 'package:qurylys_mobile/features/product_form/data/characteristics.dart';

void main() {
  test('gtinOf keeps only a GTIN with a correct check digit', () {
    expect(gtinOf('4870000000012'), '4870000000012');
    expect(gtinOf(' 4870-0000-00012 '), '4870000000012');
    expect(gtinOf('4870000000013'), isNull);
    expect(gtinOf('48700'), isNull);
    expect(gtinOf('96385074'), '96385074');
    expect(gtinOf(''), isNull);
  });

  test('leftOverCodes names filled values the category does not use', () {
    final t = CategoryTemplate.fromJson({
      'code': 'x',
      'version': 1,
      'units': ['piece'],
      'packages': <String>[],
      'gtin_optional': false,
      'attributes': [
        {'code': 'a', 'type': 'string', 'name_kk': 'A', 'name_ru': 'A', 'required': false},
      ],
    });
    expect(leftOverCodes(t, {'a': '1', 'b': '2', 'c': ' '}), ['b']);
    expect(leftOverCodes(null, {'a': '1'}), ['a']);
  });

  test('fieldCounts counts only visible fields; a hidden one is never missing', () {
    final t = CategoryTemplate.fromJson({
      'code': 'drills',
      'version': 1,
      'units': ['piece'],
      'packages': <String>[],
      'gtin_optional': false,
      'attributes': [
        {
          'code': 'form',
          'type': 'enum',
          'name_kk': 'f',
          'name_ru': 'f',
          'required': true,
          'options': [
            {'code': 'single', 'name_kk': 's', 'name_ru': 's'},
            {'code': 'set', 'name_kk': 's', 'name_ru': 's'},
          ],
        },
        {
          'code': 'diameter',
          'type': 'number',
          'name_kk': 'd',
          'name_ru': 'd',
          'required': true,
          'show_if': {
            'attribute': 'form',
            'in': ['single'],
          },
        },
        {
          'code': 'pieces',
          'type': 'integer',
          'name_kk': 'p',
          'name_ru': 'p',
          'required': false,
          'show_if': {
            'attribute': 'form',
            'in': ['set'],
          },
        },
      ],
    });
    expect(fieldCounts(null, {}), (total: 0, required: 0, filled: 0));
    expect(fieldCounts(t, {}), (total: 1, required: 1, filled: 0));
    expect(fieldCounts(t, {'form': 'single'}), (total: 2, required: 2, filled: 1));
    expect(fieldCounts(t, {'form': 'single', 'diameter': '8'}), (total: 2, required: 2, filled: 2));
    expect(fieldCounts(t, {'form': 'set', 'diameter': '8'}), (total: 2, required: 1, filled: 1));
    expect(fieldCounts(t, {'form': 'other'}), (total: 1, required: 1, filled: 0));
  });
}
