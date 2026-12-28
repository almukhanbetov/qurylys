import '../../../core/json.dart';

/// Manufacturer, country, article, weights in grams and sides of the package
/// in millimetres (`backend/internal/details`). Integers only, no floats.
class ProductDetails {
  const ProductDetails({
    this.manufacturer = '',
    this.countryCode,
    this.mpn = '',
    this.netWeightG,
    this.grossWeightG,
    this.lengthMm,
    this.widthMm,
    this.heightMm,
    this.model = '',
  });

  ProductDetails.fromJson(Json j)
    : manufacturer = str(j, 'manufacturer'),
      countryCode = strOrNull(j, 'country_code'),
      mpn = str(j, 'mpn'),
      netWeightG = intOrNull(j, 'net_weight_g'),
      grossWeightG = intOrNull(j, 'gross_weight_g'),
      lengthMm = intOrNull(j, 'package_length_mm'),
      widthMm = intOrNull(j, 'package_width_mm'),
      heightMm = intOrNull(j, 'package_height_mm'),
      model = str(j, 'model');

  final String manufacturer;
  final String? countryCode;

  /// The manufacturer's article; a seller's one belongs to the offer.
  final String mpn;
  final int? netWeightG;
  final int? grossWeightG;
  final int? lengthMm;
  final int? widthMm;
  final int? heightMm;

  /// The manufacturer's model, as on the package (K2A).
  final String model;

  Json toJson() => {
    'manufacturer': manufacturer,
    'country_code': countryCode,
    'mpn': mpn,
    'net_weight_g': netWeightG,
    'gross_weight_g': grossWeightG,
    'package_length_mm': lengthMm,
    'package_width_mm': widthMm,
    'package_height_mm': heightMm,
    'model': model,
  };
}

class Country {
  Country.fromJson(Json j) : code = str(j, 'code'), nameKk = str(j, 'name_kk'), nameRu = str(j, 'name_ru');

  final String code;
  final String nameKk;
  final String nameRu;
}

final _spaces = RegExp(r'[\s\u00a0\u202f]');

/// 750 g → "0,75" kg.
String kilograms(int g) {
  final s = '$g'.padLeft(4, '0');
  final frac = s.substring(s.length - 3).replaceAll(RegExp(r'0+$'), '');
  return s.substring(0, s.length - 3) + (frac.isEmpty ? '' : ',$frac');
}

/// "0,75" kg → 750 g; null when it is not exact or out of range.
int? grams(String raw) {
  final m = RegExp(r'^(\d{1,6})(?:[.,](\d{1,3}))?$').firstMatch(raw.replaceAll(_spaces, ''));
  if (m == null) return null;
  final g = int.parse(m.group(1)!) * 1000 + int.parse((m.group(2) ?? '').padRight(3, '0'));
  return g > 0 && g <= 100000000 ? g : null;
}

int? millimetres(String raw) {
  final v = raw.replaceAll(_spaces, '');
  final n = RegExp(r'^\d{1,6}$').hasMatch(v) ? int.parse(v) : 0;
  return n > 0 && n <= 100000 ? n : null;
}
