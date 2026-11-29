import 'package:flutter/foundation.dart';

/// Build-time settings, passed with `--dart-define` or `--dart-define-from-file`.
///
/// `API_BASE_URL` must end with `/api/v1`. Without it a debug build picks the
/// computer's address as seen from the device: the Android emulator reaches the
/// host at 10.0.2.2, the iOS simulator shares the host network. A physical
/// phone needs the computer's LAN address or the public HTTPS domain.
class Env {
  const Env._();

  static const String _apiBaseUrl = String.fromEnvironment('API_BASE_URL');

  static String get apiBaseUrl {
    if (_apiBaseUrl.isNotEmpty) return _apiBaseUrl.replaceAll(RegExp(r'/+$'), '');
    if (kReleaseMode) {
      throw StateError('API_BASE_URL is required for release builds');
    }
    final host = defaultTargetPlatform == TargetPlatform.android ? '10.0.2.2' : '127.0.0.1';
    return 'http://$host:8088/api/v1';
  }
}
