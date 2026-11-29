import 'package:flutter/foundation.dart';

/// Step-by-step trace of signing in, for diagnosing a device. Off unless the
/// app is built with `--dart-define=AUTH_TRACE=true`. It never prints a
/// password, a cookie value, a code or a request body: only steps, statuses,
/// cookie names and error types.
const bool authTraceEnabled = bool.fromEnvironment('AUTH_TRACE');

void authTrace(String message) {
  if (authTraceEnabled) debugPrint('QURYLYS-AUTH $message');
}
