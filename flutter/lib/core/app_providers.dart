import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'config/env.dart';
import 'network/api_client.dart';
import 'network/session_store.dart';

/// Overridden in `main` with instances prepared before the first frame.
final sharedPreferencesProvider = Provider<SharedPreferences>((ref) => throw UnimplementedError());
final sessionStoreProvider = Provider<SessionStore>((ref) => throw UnimplementedError());

/// Kazakh is the main interface language, Russian the second (ТЗ, CLAUDE.md).
const supportedLocales = [Locale('kk'), Locale('ru')];

class LocaleController extends Notifier<Locale> {
  static const _key = 'locale';

  @override
  Locale build() {
    final saved = ref.watch(sharedPreferencesProvider).getString(_key);
    return saved == 'ru' ? const Locale('ru') : const Locale('kk');
  }

  Future<void> set(Locale locale) async {
    state = locale;
    await ref.read(sharedPreferencesProvider).setString(_key, locale.languageCode);
  }
}

final localeProvider = NotifierProvider<LocaleController, Locale>(LocaleController.new);

final apiClientProvider = Provider<ApiClient>((ref) {
  final client = ApiClient(
    baseUrl: Env.apiBaseUrl,
    session: ref.watch(sessionStoreProvider),
    locale: () => ref.read(localeProvider).languageCode,
  );
  ref.onDispose(client.dispose);
  return client;
});

/// Picks the field for the interface language: `pick(locale, name_kk, name_ru)`.
/// Falls back to the other language when one is empty.
String pick(Locale locale, String kk, String ru) {
  if (locale.languageCode == 'ru') return ru.isNotEmpty ? ru : kk;
  return kk.isNotEmpty ? kk : ru;
}
