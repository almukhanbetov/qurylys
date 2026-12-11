/// БИН/ИИН control digit, the same rule as backend/internal/validate
/// (BINChecksum) and the web form (frontend/src/lib/registration.ts):
/// weights 1..11, sum mod 11; if 10, weights 3..11,1,2; 10 again is invalid.
bool binChecksum(String v) {
  if (!RegExp(r'^\d{12}$').hasMatch(v)) return false;
  final d = v.codeUnits.map((c) => c - 48).toList();
  int control(List<int> w) {
    var s = 0;
    for (var i = 0; i < 11; i++) {
      s += d[i] * w[i];
    }
    return s % 11;
  }

  var c = control(const [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]);
  if (c == 10) c = control(const [3, 4, 5, 6, 7, 8, 9, 10, 11, 1, 2]);
  return c != 10 && c == d[11];
}

/// The server checks the control digit for a new number and for a changed
/// one; an existing company keeps an older number while it is not changed.
bool binAccepted(String v, {String? current}) => RegExp(r'^\d{12}$').hasMatch(v) && (v == current || binChecksum(v));
