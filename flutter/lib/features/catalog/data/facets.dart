import 'catalog_models.dart';

/// Characteristic filters of the catalogue, the same rules as
/// `frontend/src/lib/facets.ts`: kept as the API takes them (`f.<code>=a,b`,
/// `b.<code>=true`, `min.<code>`, `max.<code>`); the server checks them
/// against the category template (`products.ParseAttrFilters`).
typedef Attrs = Map<String, String>;

final _decimal = RegExp(r'^-?\d{1,12}(?:[.,]\d{1,6})?$');

/// A typed number as the API takes it: a dot; '' is no limit, null is not a number.
String? decimal(String raw) {
  final v = raw.replaceAll(RegExp(r'\s'), '');
  if (v.isEmpty) return '';
  return _decimal.hasMatch(v) ? v.replaceAll(',', '.') : null;
}

List<String> chosenValues(Attrs attrs, String code) =>
    (attrs['f.$code'] ?? '').split(',').where((v) => v.isNotEmpty).toList();

Attrs _set(Attrs attrs, String key, String value) {
  final next = {...attrs};
  value.isEmpty ? next.remove(key) : next[key] = value;
  return next;
}

/// One value checked or unchecked; the values keep the order of the facet.
Attrs toggleValue(Attrs attrs, Facet f, String value, bool on) {
  final now = chosenValues(attrs, f.code).toSet();
  on ? now.add(value) : now.remove(value);
  final order = [for (final o in f.options) o.code];
  final sorted = [...order.where(now.contains), ...now.where((v) => !order.contains(v))];
  return _set(attrs, 'f.${f.code}', sorted.join(','));
}

Attrs setRange(Attrs attrs, String code, String min, String max) =>
    _set(_set(attrs, 'min.$code', min), 'max.$code', max);

Attrs setBool(Attrs attrs, String code, String value) => _set(attrs, 'b.$code', value);

String _codeOf(String key) => key.substring(key.indexOf('.') + 1);

/// All filters of one characteristic removed.
Attrs clearAttr(Attrs attrs, String code) => {
  for (final e in attrs.entries)
    if (_codeOf(e.key) != code) e.key: e.value,
};

/// How many characteristics are filtered.
int activeCount(Attrs attrs) => attrs.keys.map(_codeOf).toSet().length;

String _shown(String v) => v.replaceAll('.', ',');

/// The chips of the active filters: «Назначение: металл, дерево», «Диаметр: 6–10 мм».
/// [from] and [to] make «от 6» / «6 бастап».
List<({String code, String label})> attrChips(
  List<Facet> facets,
  Attrs attrs, {
  required bool kk,
  required String Function(String) from,
  required String Function(String) to,
  required String yes,
  required String no,
}) {
  final out = <({String code, String label})>[];
  for (final f in facets) {
    final name = kk ? f.nameKk : f.nameRu;
    final unit = kk ? f.unitKk : f.unitRu;
    var text = '';
    if (f.isList) {
      final names = {for (final o in f.options) o.code: kk ? o.nameKk : o.nameRu};
      // groups values (3×2.5) are numbers: a decimal comma, as in the form
      text = chosenValues(attrs, f.code).map((c) => f.kind == 'values' ? _shown(c) : names[c] ?? c).join(', ');
    } else if (f.kind == 'boolean') {
      text = switch (attrs['b.${f.code}']) {
        'true' => yes,
        'false' => no,
        _ => '',
      };
    } else {
      final lo = attrs['min.${f.code}'];
      final hi = attrs['max.${f.code}'];
      final range = lo != null && hi != null
          ? '${_shown(lo)}–${_shown(hi)}'
          : lo != null
          ? from(_shown(lo))
          : hi != null
          ? to(_shown(hi))
          : '';
      text = range.isNotEmpty && unit.isNotEmpty ? '$range $unit' : range;
    }
    if (text.isNotEmpty) out.add((code: f.code, label: '$name: $text'));
  }
  return out;
}
