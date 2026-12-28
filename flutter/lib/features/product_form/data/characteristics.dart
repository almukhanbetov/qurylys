import '../../../core/json.dart';

/// One characteristic of a category template. The rules here only give hints
/// before sending (the same as `frontend/src/lib/characteristics.ts`); the
/// server decides (`backend/internal/templates`).
class TemplateField {
  TemplateField.fromJson(Json j)
    : code = str(j, 'code'),
      type = str(j, 'type'),
      nameKk = str(j, 'name_kk'),
      nameRu = str(j, 'name_ru'),
      unitKk = str(j, 'unit_kk'),
      unitRu = str(j, 'unit_ru'),
      unitCode = str(j, 'unit_code'),
      quantity = str(j, 'quantity'),
      maxLength = intOrNull(j, 'max_length'),
      min = strOrNull(j, 'min'),
      max = strOrNull(j, 'max'),
      options = [
        for (final o in asJsonList(j['options']))
          (code: str(o, 'code'), nameKk: str(o, 'name_kk'), nameRu: str(o, 'name_ru')),
      ],
      required = flag(j, 'required'),
      showIf = j['show_if'] == null
          ? null
          : (attribute: str(asJson(j['show_if']), 'attribute'), values: strings(asJson(j['show_if']), 'in'));

  final String code;

  /// `text`, `integer`, `number`, `boolean`, `enum`, `multi_enum`, `groups`.
  final String type;
  final String nameKk;
  final String nameRu;
  final String unitKk;
  final String unitRu;

  /// Code of the unit in the units list (`measure_units`) and its quantity; empty without a unit.
  final String unitCode;
  final String quantity;

  /// Most characters of a text field; null: the common limit.
  final int? maxLength;

  /// Most characters of a text field, as `templates.Attribute.TextLimit`.
  int get textLimit => maxLength ?? 200;
  final String? min;
  final String? max;
  final List<({String code, String nameKk, String nameRu})> options;
  final bool required;
  final ({String attribute, List<String> values})? showIf;
}

/// The published characteristics template of a leaf category.
class CategoryTemplate {
  CategoryTemplate.fromJson(Json j)
    : units = strings(j, 'units'),
      packages = strings(j, 'packages'),
      gtinOptional = flag(j, 'gtin_optional'),
      attributes = asJsonList(j['attributes']).map(TemplateField.fromJson).toList();

  final List<String> units;
  final List<String> packages;
  final bool gtinOptional;
  final List<TemplateField> attributes;
}

enum FieldProblem {
  required('required'),
  notANumber('not_a_number'),
  notAnInteger('not_an_integer'),
  outOfRange('out_of_range'),
  tooLong('invalid_text'),
  invalidGroups('invalid_groups');

  const FieldProblem(this.reason);

  /// The reason the server gives for the same value (`templates.Problem`).
  final String reason;
}

final _number = RegExp(r'^-?\d{1,12}(?:[.,]\d{1,6})?$');
final _group = RegExp(r'^(\d{1,5})\s*[×xXхХ*]\s*(\d{1,12}(?:[.,]\d{1,6})?)$');
double _num(String s) => double.parse(s.replaceAll(',', '.'));

/// Fields whose condition is met, in the order of the template.
List<TemplateField> visibleFields(CategoryTemplate t, Map<String, String> values) {
  final shown = <String>{};
  return [
    for (final f in t.attributes)
      // The controlling field always stands earlier in the template.
      if (f.showIf == null ||
          (shown.contains(f.showIf!.attribute) && f.showIf!.values.contains(values[f.showIf!.attribute] ?? '')))
        if (shown.add(f.code)) f,
  ];
}

/// What is sent: filled-in visible fields. The form keeps everything typed, so
/// returning to a category brings the values back.
/// The counter of the form (as in KASPIGOODS): visible fields, the required
/// ones among them and those of them filled in as they would be sent. Fields
/// hidden by their condition are not counted, so they are never missing.
({int total, int required, int filled}) fieldCounts(CategoryTemplate? t, Map<String, String> values) {
  if (t == null) return (total: 0, required: 0, filled: 0);
  final shown = visibleFields(t, values);
  final sent = applicable(t, values);
  final required = shown.where((f) => f.required).toList();
  return (
    total: shown.length,
    required: required.length,
    filled: required.where((f) => sent.containsKey(f.code)).length,
  );
}

Map<String, String> applicable(CategoryTemplate? t, Map<String, String> values) {
  if (t == null) return {};
  final out = <String, String>{};
  for (final f in visibleFields(t, values)) {
    var v = (values[f.code] ?? '').trim();
    if (f.type == 'groups') v = v.split('+').where((p) => p != '×').join('+');
    if (f.type == 'enum' && !f.options.any((o) => o.code == v)) v = '';
    if (f.type == 'multi_enum') v = chosen(f, v).join(',');
    if (v.isNotEmpty) out[f.code] = v;
  }
  return out;
}

/// The hints for the values sent, by field code (as `problems` in
/// `frontend/src/lib/characteristics.ts`).
Map<String, FieldProblem> problems(CategoryTemplate? t, Map<String, String> values) {
  if (t == null) return {};
  final sent = applicable(t, values);
  return {for (final f in visibleFields(t, values)) f.code: ?fieldProblem(f, sent[f.code] ?? '')};
}

FieldProblem? fieldProblem(TemplateField f, String raw) {
  final v = raw.trim();
  if (v.isEmpty) return f.required ? FieldProblem.required : null;
  bool outside(double n) => (f.min != null && n < double.parse(f.min!)) || (f.max != null && n > double.parse(f.max!));
  switch (f.type) {
    case 'integer' || 'number':
      if (!_number.hasMatch(v)) return FieldProblem.notANumber;
      final n = _num(v);
      if (f.type == 'integer' && n != n.roundToDouble()) return FieldProblem.notAnInteger;
      return outside(n) ? FieldProblem.outOfRange : null;
    case 'groups':
      final sizes = <double>{};
      final parts = v.split('+').where((p) => p != '×').toList();
      if (parts.isEmpty) return f.required ? FieldProblem.required : null;
      for (final p in parts) {
        final m = _group.firstMatch(p.trim());
        final count = int.tryParse(m?.group(1) ?? '') ?? 0;
        if (m == null || count < 1 || count > 10000 || _num(m.group(2)!) == 0 || !sizes.add(_num(m.group(2)!))) {
          return FieldProblem.invalidGroups;
        }
      }
      if (parts.length > 10) return FieldProblem.invalidGroups;
      return sizes.any(outside) ? FieldProblem.outOfRange : null;
    case 'multi_enum':
      return chosen(f, v).isEmpty && f.required ? FieldProblem.required : null;
    case 'text':
      // Characters, not UTF-16 units: the server counts runes.
      return v.runes.length > f.textLimit ? FieldProblem.tooLong : null;
    default:
      return null;
  }
}

/// The known options of a list of several values, in the order of the options
/// (`templates.Check` joins them the same way).
List<String> chosen(TemplateField f, String v) {
  final codes = v.split(',').map((c) => c.trim()).toSet();
  return [
    for (final o in f.options)
      if (codes.contains(o.code)) o.code,
  ];
}

/// The value with one option checked or unchecked.
String toggle(TemplateField f, String v, String code, bool on) {
  final codes = chosen(f, v).toSet();
  on ? codes.add(code) : codes.remove(code);
  return [
    for (final o in f.options)
      if (codes.contains(o.code)) o.code,
  ].join(',');
}

/// Rows of a "count × number" field (cable cores 3×25+1×16); always one to fill in.
List<({String count, String size})> groupRows(String v) => [
  for (final part in v.split('+'))
    () {
      final p = part.split(RegExp('[×xXхХ*]'));
      return (count: p.first.trim(), size: p.length > 1 ? p[1].trim() : '');
    }(),
];

String joinRows(List<({String count, String size})> rows) {
  String clean(String s) => s.replaceAll(RegExp(r'[^\d.,]'), '');
  final text = rows.map((r) => '${clean(r.count)}×${clean(r.size)}').join('+');
  return text == '×' ? '' : text;
}

/// Filled-in values another category does not use: they will not be saved (K2A.6).
List<String> leftOverCodes(CategoryTemplate? t, Map<String, String> values) {
  final known = {for (final f in t?.attributes ?? const <TemplateField>[]) f.code};
  return [
    for (final e in values.entries)
      if (e.value.trim().isNotEmpty && !known.contains(e.key)) e.key,
  ];
}

/// The chosen unit when the category uses it; the only possible one at once.
String allowedUnit(CategoryTemplate? t, String unit) {
  if (t == null || (unit.isNotEmpty && t.units.contains(unit))) return unit;
  return t.units.length == 1 ? t.units.first : '';
}
