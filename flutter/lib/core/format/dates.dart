import 'package:intl/intl.dart';

/// Date and time in Kazakhstan (UTC+5 since 2024), independent of the phone's
/// time zone, like the web version.
String formatDateTime(DateTime utc, String locale) {
  final almaty = utc.toUtc().add(const Duration(hours: 5));
  return DateFormat.yMMMd(locale).add_Hm().format(almaty);
}

DateTime? parseDate(Object? value) => value is String ? DateTime.tryParse(value) : null;
