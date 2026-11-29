import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:qurylys_mobile/core/app_providers.dart';
import 'package:qurylys_mobile/core/l10n.dart';
import 'package:qurylys_mobile/core/theme/app_theme.dart';
import 'package:qurylys_mobile/features/account/data/account_models.dart';
import 'package:qurylys_mobile/features/account/data/session_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

final ru = lookupAppLocalizations(const Locale('ru'));

/// Session fixed to a given user (or a guest) without any network.
class FixedSession extends SessionController {
  FixedSession(this.me);

  final Me? me;

  @override
  Future<Me?> build() async => me;
}

Me meWith({
  List<Map<String, Object?>> companies = const [],
  int? active,
  List<String> roles = const [],
  List<String> permissions = const [],
}) => Me.fromJson({
  'id': 1,
  'full_name': 'Айгүл Тест',
  'email': 'aigul@example.kz',
  'phone': null,
  'platform_roles': roles,
  'platform_permissions': permissions,
  'companies': companies,
  'active_company_id': active,
  'pending_invitations': 0,
});

Map<String, Object?> membership({
  int id = 10,
  String role = 'owner',
  bool supplier = true,
  bool buyer = false,
  String verification = 'approved',
}) => {
  'id': id,
  'name': 'ТОО Тест $id',
  'role': role,
  'is_buyer': buyer,
  'is_supplier': supplier,
  'status': 'active',
  'verification': verification,
};

/// Pumps [child] (or a router with [routes]) in Russian with the app theme.
Future<void> pumpApp(
  WidgetTester tester, {
  Widget? child,
  List<RouteBase>? routes,
  String initial = '/',
  Me? me,
  double textScale = 1,
  List overrides = const [],
}) async {
  // A typical phone: 390×844 logical pixels.
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({'locale': 'ru'});
  final prefs = await SharedPreferences.getInstance();
  final router = GoRouter(
    initialLocation: initial,
    routes: routes ?? [GoRoute(path: '/', builder: (_, _) => child!)],
  );
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        sessionStoreProvider.overrideWithValue(memorySession()),
        sessionProvider.overrideWith(() => FixedSession(me)),
        ...overrides,
      ],
      child: Builder(
        builder: (_) => MaterialApp.router(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          theme: AppTheme.light(),
          locale: const Locale('ru'),
          supportedLocales: supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          routerConfig: router,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
