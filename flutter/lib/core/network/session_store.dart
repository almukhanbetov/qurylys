import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'auth_trace.dart';

/// Keeps the session cookie (`name=value`) in the platform's secure storage
/// (Android Keystore, iOS Keychain) and in memory for the running app.
///
/// The value is a bearer secret: it is never logged, shown or sent anywhere
/// except as the `Cookie` header to the configured API.
class SessionStore {
  SessionStore([FlutterSecureStorage? storage]) : _storage = storage ?? const FlutterSecureStorage();

  static const _key = 'qurylys_session_cookie';

  final FlutterSecureStorage _storage;
  String? _cookie;
  bool _loaded = false;

  String? get cookie => _cookie;
  bool get hasSession => _cookie != null;

  Future<void> load() async {
    if (_loaded) return;
    try {
      _cookie = await _storage.read(key: _key);
      authTrace('storage read: ${_cookie == null ? 'empty' : 'present'}');
    } catch (e) {
      authTrace('storage read failed: ${e.runtimeType}');
      rethrow;
    }
    _loaded = true;
  }

  Future<void> save(String cookie) async {
    _cookie = cookie;
    _loaded = true;
    try {
      await _storage.write(key: _key, value: cookie);
      authTrace('storage write: ok');
    } catch (e) {
      authTrace('storage write failed: ${e.runtimeType}');
      rethrow;
    }
  }

  Future<void> clear() async {
    _cookie = null;
    _loaded = true;
    await _storage.delete(key: _key);
    authTrace('storage delete: ok');
  }
}

/// The name of a `name=value; ...` cookie, for traces (never the value).
String cookieName(String cookie) {
  final eq = cookie.indexOf('=');
  return eq <= 0 ? '?' : cookie.substring(0, eq).trim();
}

/// Reads the session cookie out of `Set-Cookie` headers.
///
/// Returns `name=value` for a new session, an empty string when the server
/// clears it (empty value or `Max-Age<=0`), or null when the header does not
/// touch the session.
String? sessionCookieFrom(List<String> setCookies) {
  for (final header in setCookies) {
    final parts = header.split(';');
    final pair = parts.first.trim();
    final eq = pair.indexOf('=');
    if (eq <= 0) continue;
    final name = pair.substring(0, eq);
    if (name != 'qurylys_session' && name != '__Host-qurylys_session') continue;
    final value = pair.substring(eq + 1);
    final cleared =
        value.isEmpty ||
        parts.skip(1).any((a) {
          final attr = a.trim().toLowerCase();
          if (attr.startsWith('max-age=')) {
            final n = int.tryParse(attr.substring(8));
            return n != null && n <= 0;
          }
          return false;
        });
    return cleared ? '' : '$name=$value';
  }
  return null;
}
