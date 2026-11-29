import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/app_providers.dart';
import 'core/network/session_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final session = SessionStore();
  await session.load();

  runApp(
    ProviderScope(
      // Failed requests are shown with a "retry" button instead of being retried
      // silently in the background.
      retry: (_, _) => null,
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs), sessionStoreProvider.overrideWithValue(session)],
      child: const QurylysApp(),
    ),
  );
}
