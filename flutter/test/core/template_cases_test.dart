import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qurylys_mobile/core/json.dart';
import 'package:qurylys_mobile/features/product_form/data/characteristics.dart';

/// The hints of the app agree with the server for every template, the same
/// check as `frontend/src/lib/characteristics-templates.test.ts`. The cases come
/// from the backend test TestEveryTemplateFlow (TEMPLATE_CASES, written by
/// `make templates-functional`, which runs this file afterwards): the template
/// as the API gives it, the values sent and the reasons the server answered.
/// Wrong list values are not among them, and "not_applicable" is left out: the
/// form cannot send a wrong option and drops the values of hidden fields.
void main() {
  final file = Platform.environment['TEMPLATE_CASES'] ?? '';

  test('every template: the hints say what the server says', () {
    final all = asJsonList(jsonDecode(File(file).readAsStringSync()));
    expect(all, isNotEmpty, reason: 'no templates in the cases');
    var checked = 0;
    for (final one in all) {
      final code = str(one, 'code');
      final template = CategoryTemplate.fromJson(asJson(one['template']));
      for (final c in asJsonList(one['cases'])) {
        final values = asJson(c['values']).cast<String, String>();
        final server = {
          for (final MapEntry(:key, :value) in asJson(c['errors']).entries)
            if (value != 'not_applicable') key: value as String,
        };
        final hints = problems(template, values).map((k, p) => MapEntry(k, p.reason));
        expect(hints, server, reason: '$code: ${jsonEncode(values)}');
        checked++;
      }
    }
    // ignore: avoid_print
    print('characteristics hints (Flutter): ${all.length} templates, $checked cases');
  }, skip: file.isEmpty ? 'run by make templates-functional' : false);
}
