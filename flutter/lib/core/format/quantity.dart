// Quantities come from the API as exact decimal strings (PostgreSQL NUMERIC)
// and go back the same way. They are formatted and validated as text only.

/// "12.750" → "12,75", "1200" → "1 200".
String formatQuantity(String value) {
  final parts = value.split('.');
  final intPart = parts.first.isEmpty ? '0' : parts.first;
  final frac = parts.length > 1 ? parts[1].replaceAll(RegExp(r'0+$'), '') : '';
  final grouped = intPart.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ' ');
  return frac.isEmpty ? grouped : '$grouped,$frac';
}

/// Normalises a typed quantity ("12,5" → "12.5"); null unless it is a
/// non-negative number with at most three decimals (NUMERIC(14,3)).
String? normalizeQuantity(String input) {
  final s = input.trim().replaceAll(RegExp(r'[\s ]'), '').replaceAll(',', '.');
  if (!RegExp(r'^\d{1,11}(\.\d{1,3})?$').hasMatch(s)) return null;
  return s;
}

/// Units the API knows (`products.unit`); counted units take whole numbers.
const units = ['piece', 'kg', 'tonne', 'bag', 'm', 'm2', 'm3', 'litre', 'pack', 'roll', 'sheet', 'pallet'];
const countedUnits = {'piece', 'bag', 'pack', 'roll', 'sheet', 'pallet'};
