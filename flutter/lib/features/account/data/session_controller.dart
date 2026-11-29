import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/network/auth_trace.dart';
import 'account_models.dart';
import 'account_repository.dart';

/// Signed-in state: `null` is a guest. Loaded from `GET /me` when a session
/// cookie is stored; a 401 anywhere ends it ([expiredProvider] tells why).
class SessionController extends AsyncNotifier<Me?> {
  StreamSubscription<void>? _sub;

  @override
  Future<Me?> build() async {
    final api = ref.watch(apiClientProvider);
    _sub?.cancel();
    _sub = api.sessionExpired.listen((_) {
      ref.read(expiredProvider.notifier).mark();
      state = const AsyncData(null);
    });
    ref.onDispose(() => _sub?.cancel());

    final store = ref.watch(sessionStoreProvider);
    await store.load();
    authTrace('session build: stored=${store.hasSession}');
    if (!store.hasSession) return null;
    try {
      return await ref.read(accountRepositoryProvider).me();
    } on ApiException catch (e) {
      // The stored session is no longer valid: the user starts as a guest.
      if (e.failure == ApiFailure.unauthorized) return null;
      rethrow;
    }
  }

  Future<void> refreshMe() async {
    final me = await ref.read(accountRepositoryProvider).me();
    state = AsyncData(me);
    authTrace('state: signed in, companies=${me.companies.length}');
  }

  /// After login or a confirmed registration the API has set the cookie.
  Future<void> signedIn() async {
    ref.read(expiredProvider.notifier).clear();
    await refreshMe();
  }

  Future<void> logout() async {
    try {
      await ref.read(accountRepositoryProvider).logout();
    } on ApiException {
      // Offline or already ended: forget it locally anyway.
    }
    await ref.read(sessionStoreProvider).clear();
    ref.read(expiredProvider.notifier).clear();
    state = const AsyncData(null);
  }

  /// Switches the company context. Everything that belonged to the previous
  /// company is dropped by providers that watch [activeCompanyIdProvider].
  Future<void> setActiveCompany(int companyId) async {
    await ref.read(accountRepositoryProvider).setActiveCompany(companyId);
    await refreshMe();
  }
}

final sessionProvider = AsyncNotifierProvider<SessionController, Me?>(SessionController.new);

/// True after the server ended the session (expired, revoked, password reset).
class ExpiredController extends Notifier<bool> {
  @override
  bool build() => false;
  void mark() => state = true;
  void clear() => state = false;
}

final expiredProvider = NotifierProvider<ExpiredController, bool>(ExpiredController.new);

/// The active company id, or null. Company-scoped data watches this so a
/// switch of company clears it completely.
final activeCompanyIdProvider = Provider<int?>((ref) => ref.watch(sessionProvider).value?.activeCompanyId);

final activeMembershipProvider = Provider<Membership?>((ref) => ref.watch(sessionProvider).value?.activeCompany);
