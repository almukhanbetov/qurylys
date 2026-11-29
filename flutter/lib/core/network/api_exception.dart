/// Kinds of failure the screens react to differently.
enum ApiFailure {
  /// No connection, DNS failure or timeout: nothing reached the server.
  offline,

  /// 401: no session or it expired / was ended on another device.
  unauthorized,

  /// 403: signed in, but this role or company may not do it.
  forbidden,

  /// 404: missing, or hidden from this user (the API does not tell which).
  notFound,

  /// 409: version or state conflict; the data on screen is out of date.
  conflict,

  /// 400/422: the input was rejected; [ApiException.code] names the field.
  invalid,

  /// 429.
  rateLimited,

  /// 5xx or an unexpected response.
  server,
}

/// A failed API call, built from `{"error": {"code", "message"}}`.
class ApiException implements Exception {
  ApiException(this.failure, {this.status = 0, this.code = '', this.message = ''});

  final ApiFailure failure;
  final int status;

  /// Machine code from the API, e.g. `invalid_credentials`, `invalid_name_kk`.
  final String code;

  /// Server text, English; for logs and fallbacks only, never shown as is.
  final String message;

  static ApiFailure failureFor(int status, String code) {
    if (status == 401) return ApiFailure.unauthorized;
    if (status == 403) return ApiFailure.forbidden;
    if (status == 404) return ApiFailure.notFound;
    if (status == 409) return ApiFailure.conflict;
    if (status == 429) return ApiFailure.rateLimited;
    if (status == 400 || status == 422) return ApiFailure.invalid;
    return ApiFailure.server;
  }

  @override
  String toString() => 'ApiException($status, $code)';
}
