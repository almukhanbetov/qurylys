import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'api_exception.dart';
import 'auth_trace.dart';
import 'session_store.dart';

/// The only way the app talks to QURYLYS: the existing Go API under `/api/v1`.
///
/// - every response is `{"data": ...}` or `{"error": {"code", "message"}}`;
/// - state-changing requests carry `X-Qurylys-Csrf: 1` (the API's CSRF rule);
/// - the session cookie is attached by hand from [SessionStore] and replaced
///   from `Set-Cookie`; nothing about it, nor request bodies, is logged.
/// What the app can fill in beyond the first version (`templates.FeaturesHeader`).
const clientFeaturesHeader = 'X-Qurylys-Features';
const clientFeatures = ['multi_enum'];

class ApiClient {
  ApiClient({
    required String baseUrl,
    required SessionStore session,
    required String Function() locale,
    HttpClientAdapter? adapter,
  }) : _session = session, // ignore: prefer_initializing_formals
       _dio = Dio(
         BaseOptions(
           baseUrl: baseUrl,
           connectTimeout: const Duration(seconds: 10),
           receiveTimeout: const Duration(seconds: 20),
           sendTimeout: const Duration(seconds: 20),
           responseType: ResponseType.json,
           // Statuses are turned into ApiException below, with the error body.
           validateStatus: (_) => true,
           headers: {
             'Accept': 'application/json',
             'User-Agent': 'QURYLYS-Mobile/1.1',
             // The template types this app can fill in (`templates.Template.Missing`);
             // without one the server answers 409 client_update_required.
             clientFeaturesHeader: clientFeatures.join(','),
           },
         ),
       ) {
    if (adapter != null) _dio.httpClientAdapter = adapter;
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          options.headers['Accept-Language'] = locale();
          if (options.method != 'GET' && options.method != 'HEAD') {
            options.headers['X-Qurylys-Csrf'] = '1';
          }
          final cookie = _session.cookie;
          if (cookie != null) options.headers['Cookie'] = cookie;
          handler.next(options);
        },
      ),
    );
  }

  final Dio _dio;
  final SessionStore _session;
  final _expired = StreamController<void>.broadcast();

  /// Fires when a request that carried a session got 401: the session is gone.
  Stream<void> get sessionExpired => _expired.stream;

  Future<T> get<T>(String path, {Map<String, Object?>? query, required T Function(Object? data) parse}) =>
      _send('GET', path, query: query, parse: parse);

  Future<T> post<T>(String path, {Object? body, T Function(Object? data)? parse}) =>
      _send('POST', path, body: body, parse: parse);

  Future<T> put<T>(String path, {Object? body, T Function(Object? data)? parse}) =>
      _send('PUT', path, body: body, parse: parse);

  Future<T> patch<T>(String path, {Object? body, T Function(Object? data)? parse}) =>
      _send('PATCH', path, body: body, parse: parse);

  Future<T> delete<T>(String path, {Object? body, T Function(Object? data)? parse}) =>
      _send('DELETE', path, body: body, parse: parse);

  /// One file as `multipart/form-data`; a photo may take longer than a usual request.
  Future<T> upload<T>(String path, Uint8List bytes, {required T Function(Object? data) parse}) => _send(
    'POST',
    path,
    body: FormData.fromMap({'file': MultipartFile.fromBytes(bytes, filename: 'photo.jpg')}),
    parse: parse,
    timeout: const Duration(minutes: 2),
  );

  Future<T> _send<T>(
    String method,
    String path, {
    Map<String, Object?>? query,
    Object? body,
    Duration? timeout,
    T Function(Object? data)? parse,
  }) async {
    final hadSession = _session.hasSession;
    final traced = path.startsWith('/auth') || path.startsWith('/me');
    if (traced) authTrace('$method ${_dio.options.baseUrl}$path start; sendCookie=$hadSession');
    final Response<Object?> res;
    try {
      res = await _dio.request<Object?>(
        path,
        data: body,
        queryParameters: query == null
            ? null
            : {
                for (final e in query.entries)
                  if (e.value != null) e.key: e.value,
              },
        options: Options(method: method, sendTimeout: timeout, receiveTimeout: timeout),
      );
    } on DioException catch (e) {
      if (traced) authTrace('$method $path network error: ${e.type.name} ${e.error?.runtimeType ?? ''}');
      throw switch (e.type) {
        DioExceptionType.connectionError ||
        DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout => ApiException(ApiFailure.offline),
        _ => ApiException(ApiFailure.server, message: e.type.name),
      };
    }

    final setCookie = res.headers['set-cookie'];
    if (traced) {
      authTrace(
        '$method $path -> ${res.statusCode}; sentCookie=$hadSession; '
        'setCookie=${setCookie == null ? 'none' : setCookie.map(cookieName).join(',')}',
      );
    }
    if (setCookie != null) {
      final cookie = sessionCookieFrom(setCookie);
      if (cookie == '') {
        await _session.clear();
        if (traced) authTrace('session cleared by server');
      } else if (cookie != null) {
        await _session.save(cookie);
        if (traced) authTrace('session stored: ${cookieName(cookie)}');
      } else if (traced) {
        authTrace('set-cookie did not carry the session');
      }
    }

    final status = res.statusCode ?? 0;
    final payload = res.data;
    if (status >= 200 && status < 300) {
      final data = payload is Map<String, Object?> ? payload['data'] : null;
      return parse == null ? null as T : parse(data);
    }

    var code = '';
    var message = '';
    if (payload is Map<String, Object?> && payload['error'] is Map<String, Object?>) {
      final err = payload['error'] as Map<String, Object?>;
      code = err['code'] as String? ?? '';
      message = err['message'] as String? ?? '';
    }
    // Only "no valid session" ends it; a wrong password is a 401 of its own kind.
    if (status == 401 && hadSession && (code == 'unauthorized' || code.isEmpty)) {
      authTrace('$method $path 401 with session: session cleared, expired');
      await _session.clear();
      _expired.add(null);
    }
    throw ApiException(ApiException.failureFor(status, code), status: status, code: code, message: message);
  }

  void dispose() {
    _expired.close();
    _dio.close();
  }
}
