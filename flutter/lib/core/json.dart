/// Small readers for API JSON; they fail loudly on a wrong type instead of
/// silently showing wrong data.
typedef Json = Map<String, Object?>;

Json asJson(Object? v) => v as Json;
List<Json> asJsonList(Object? v) => (v as List? ?? const []).cast<Json>();

String str(Json j, String k) => j[k] as String? ?? '';
String? strOrNull(Json j, String k) => j[k] as String?;
int integer(Json j, String k) => (j[k] as num).toInt();
int? intOrNull(Json j, String k) => (j[k] as num?)?.toInt();
bool flag(Json j, String k) => j[k] as bool? ?? false;
DateTime? date(Json j, String k) => j[k] is String ? DateTime.tryParse(j[k] as String) : null;
List<String> strings(Json j, String k) => (j[k] as List? ?? const []).cast<String>();

/// A page of results: `{items, page, total, total_pages}`.
class Paged<T> {
  const Paged({required this.items, required this.page, required this.total, required this.totalPages});

  factory Paged.fromJson(Object? data, T Function(Json) item) {
    final j = asJson(data);
    return Paged(
      items: asJsonList(j['items']).map(item).toList(),
      page: integer(j, 'page'),
      total: integer(j, 'total'),
      totalPages: integer(j, 'total_pages'),
    );
  }

  final List<T> items;
  final int page;
  final int total;
  final int totalPages;

  bool get hasMore => page < totalPages;
}
