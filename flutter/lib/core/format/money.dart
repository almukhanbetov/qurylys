/// Money is integer tiyn (1 ₸ = 100 tiyn) end to end, as in docs/money.md.
/// No floating-point value ever holds an amount.
class Money {
  const Money(this.amountTiyn, [this.currency = 'KZT']);

  factory Money.fromJson(Map<String, Object?> json) =>
      Money((json['amount_tiyn'] as num).toInt(), json['currency'] as String? ?? 'KZT');

  final int amountTiyn;
  final String currency;

  /// 275000 → "2 750 ₸", 275050 → "2 750,50 ₸" (same in Kazakh and Russian).
  String format() => formatTiyn(amountTiyn);
}

String formatTiyn(int tiyn) {
  final negative = tiyn < 0;
  final abs = tiyn.abs();
  final whole = groupThousands((abs ~/ 100).toString());
  final rest = abs % 100;
  final frac = rest == 0 ? '' : ',${rest.toString().padLeft(2, '0')}';
  return '${negative ? '−' : ''}$whole$frac ₸';
}

/// "1234567" → "1 234 567" with narrow no-break spaces kept together.
String groupThousands(String digits) {
  final buf = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buf.write(' ');
    buf.write(digits[i]);
  }
  return buf.toString();
}

/// Parses a tenge amount typed by a person ("2750", "2 750,5", "2750.50")
/// into tiyn without floating point. Null if it is not a valid positive amount
/// with at most two decimals.
int? parseTengeToTiyn(String input) {
  final s = input.replaceAll(RegExp(r'[\s ₸]'), '').replaceAll(',', '.');
  final m = RegExp(r'^(\d{1,13})(?:\.(\d{1,2}))?$').firstMatch(s);
  if (m == null) return null;
  final tenge = int.parse(m.group(1)!);
  final frac = (m.group(2) ?? '').padRight(2, '0');
  final tiyn = tenge * 100 + int.parse(frac);
  return tiyn > 0 ? tiyn : null;
}

/// Tiyn back to an editable tenge string: 275050 → "2750,50", 275000 → "2750".
String tiynToInput(int tiyn) {
  final rest = tiyn % 100;
  return rest == 0 ? '${tiyn ~/ 100}' : '${tiyn ~/ 100},${rest.toString().padLeft(2, '0')}';
}
