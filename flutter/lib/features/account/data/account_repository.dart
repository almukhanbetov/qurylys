import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../core/json.dart';
import '../../../core/network/api_client.dart';
import 'account_models.dart';

/// Accounts, sessions and companies (`/auth`, `/me`, `/companies`).
class AccountRepository {
  AccountRepository(this._api);

  final ApiClient _api;

  Future<DeliveryOptions> options() => _api.get('/auth/options', parse: (d) => DeliveryOptions.fromJson(asJson(d)));

  /// Starts registration; returns the challenge for the code step.
  Future<String> register({required String fullName, required String contact, required String password}) => _api.post(
    '/auth/register',
    body: {'full_name': fullName, 'contact': contact, 'password': password},
    parse: (d) => str(asJson(d), 'challenge'),
  );

  /// Confirms the code; the API answers with a session cookie.
  Future<void> confirmRegistration(String challenge, String code) =>
      _api.post('/auth/register/confirm', body: {'challenge': challenge, 'code': code});

  Future<void> login(String contact, String password) =>
      _api.post('/auth/login', body: {'contact': contact, 'password': password});

  Future<void> logout() => _api.post('/auth/logout');

  /// Never tells whether the contact exists; returns a challenge either way.
  Future<String> forgot(String contact) =>
      _api.post('/auth/password/forgot', body: {'contact': contact}, parse: (d) => str(asJson(d), 'challenge'));

  /// Ends every session of the account, including this one.
  Future<void> reset(String challenge, String code, String password) =>
      _api.post('/auth/password/reset', body: {'challenge': challenge, 'code': code, 'password': password});

  Future<Me> me() => _api.get('/me', parse: (d) => Me.fromJson(asJson(d)));

  Future<void> updateName(String fullName) => _api.patch('/me', body: {'full_name': fullName});

  /// Ends the account's other sessions.
  Future<void> changePassword(String current, String password) =>
      _api.post('/me/password', body: {'current_password': current, 'password': password});

  Future<List<SessionInfo>> sessions() =>
      _api.get('/me/sessions', parse: (d) => asJsonList(d).map(SessionInfo.fromJson).toList());

  Future<void> endSession(int id) => _api.delete('/me/sessions/$id');

  Future<void> endOtherSessions() => _api.post('/me/sessions/revoke-others');

  Future<void> setActiveCompany(int companyId) => _api.put('/me/active-company', body: {'company_id': companyId});

  Future<List<MyInvitation>> invitations() =>
      _api.get('/me/invitations', parse: (d) => asJsonList(d).map(MyInvitation.fromJson).toList());

  Future<void> answerInvitation(int id, {required bool accept}) =>
      _api.post('/me/invitations/$id/${accept ? 'accept' : 'decline'}');

  Future<int> createCompany(CompanyDetails d) =>
      _api.post('/companies', body: d.toJson(), parse: (data) => integer(asJson(data), 'id'));

  Future<Company> company(int id) => _api.get('/companies/$id', parse: (d) => Company.fromJson(asJson(d)));

  Future<void> updateCompany(int id, CompanyDetails d) => _api.put('/companies/$id', body: d.toJson());

  Future<List<CompanyMember>> members(int id) =>
      _api.get('/companies/$id/members', parse: (d) => asJsonList(d).map(CompanyMember.fromJson).toList());

  Future<CompanyVerification> verification(int companyId) =>
      _api.get('/companies/$companyId/verification', parse: (d) => CompanyVerification.fromJson(asJson(d)));

  Future<void> createVerification(int companyId) => _api.post('/companies/$companyId/verification');

  Future<void> submitVerification(int companyId) => _api.post('/companies/$companyId/verification/submit');
}

final accountRepositoryProvider = Provider((ref) => AccountRepository(ref.watch(apiClientProvider)));
