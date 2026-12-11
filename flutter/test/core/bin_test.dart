import 'package:flutter_test/flutter_test.dart';
import 'package:qurylys_mobile/core/format/bin.dart';

// Same cases as backend/internal/validate (TestBINChecksum) and the web form.
void main() {
  test('control digit', () {
    expect(binChecksum('940740000357'), isTrue);
    for (final bad in ['940740000358', '94074000035', '9407400003577', '94074000035a', '']) {
      expect(binChecksum(bad), isFalse, reason: bad);
    }
  });

  test('an unchanged older number stays accepted while editing', () {
    expect(binAccepted('100000000000', current: '100000000000'), isTrue);
    expect(binAccepted('100000000000'), isFalse);
    expect(binAccepted('940740000357', current: '100000000000'), isTrue);
    expect(binAccepted('12345', current: '12345'), isFalse);
  });
}
