import 'package:flutter_test/flutter_test.dart';
import 'package:qurylys_mobile/core/format/money.dart';
import 'package:qurylys_mobile/core/format/quantity.dart';

void main() {
  const nbsp = ' ';

  group('money in tiyn', () {
    test('formats whole and fractional tenge without floating point', () {
      expect(formatTiyn(275000), '2${nbsp}750$nbsp₸');
      expect(formatTiyn(275050), '2${nbsp}750,50$nbsp₸');
      expect(formatTiyn(5), '0,05$nbsp₸');
      expect(formatTiyn(100000000001), '1${nbsp}000${nbsp}000${nbsp}000,01$nbsp₸');
    });

    test('reads the API shape', () {
      expect(Money.fromJson({'amount_tiyn': 259000, 'currency': 'KZT'}).amountTiyn, 259000);
    });

    test('parses typed tenge exactly', () {
      expect(parseTengeToTiyn('2750'), 275000);
      expect(parseTengeToTiyn('2 750,5'), 275050);
      expect(parseTengeToTiyn('2750.05'), 275005);
      // 0.1 + 0.2 style inputs stay exact.
      expect(parseTengeToTiyn('0,30'), 30);
      expect(parseTengeToTiyn('19.99'), 1999);
    });

    test('rejects what the API would reject', () {
      for (final bad in ['', '0', '0,00', '-5', '1,234', 'abc', '1.2.3', '12e3']) {
        expect(parseTengeToTiyn(bad), isNull, reason: bad);
      }
    });

    test('round-trips for editing', () {
      for (final t in [1, 99, 100, 275050, 1234567800]) {
        expect(parseTengeToTiyn(tiynToInput(t)), t);
      }
    });
  });

  group('quantities as decimal strings', () {
    test('formats', () {
      expect(formatQuantity('12.750'), '12,75');
      expect(formatQuantity('1200'), '1${nbsp}200');
      expect(formatQuantity('0.001'), '0,001');
    });

    test('normalizes input to NUMERIC(14,3) text', () {
      expect(normalizeQuantity('12,5'), '12.5');
      expect(normalizeQuantity(' 60 '), '60');
      expect(normalizeQuantity('1.2345'), isNull);
      expect(normalizeQuantity('-1'), isNull);
      expect(normalizeQuantity('1e3'), isNull);
    });
  });
}
