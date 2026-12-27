import 'package:flutter_test/flutter_test.dart';
import 'package:qurylys_mobile/core/network/api_client.dart';
import 'package:qurylys_mobile/core/network/api_exception.dart';
import 'package:qurylys_mobile/core/network/session_store.dart';

import '../support/fakes.dart';

void main() {
  group('sessionCookieFrom', () {
    test('takes the session cookie in dev and production form', () {
      expect(sessionCookieFrom(['qurylys_session=abc; Path=/; HttpOnly; SameSite=Lax']), 'qurylys_session=abc');
      expect(
        sessionCookieFrom(['other=1', '__Host-qurylys_session=xyz; Path=/; Secure; HttpOnly']),
        '__Host-qurylys_session=xyz',
      );
    });

    test('recognises clearing', () {
      expect(sessionCookieFrom(['qurylys_session=; Path=/; Max-Age=0']), '');
      expect(sessionCookieFrom(['qurylys_session=old; Max-Age=-1']), '');
    });

    test('ignores unrelated cookies', () {
      expect(sessionCookieFrom(['qurylys_locale=ru; Path=/']), isNull);
    });
  });

  group('ApiClient', () {
    late SessionStore session;
    late FakeAdapter adapter;
    late ApiClient api;

    ApiClient build(FakeReply Function(dynamic r) h) {
      adapter = FakeAdapter((r) => h(r));
      return ApiClient(baseUrl: 'http://api.test/api/v1', session: session, locale: () => 'kk', adapter: adapter);
    }

    setUp(() => session = memorySession());

    test('sends the CSRF header only on state-changing requests', () async {
      api = build((_) => FakeReply(200, {'data': null}));
      await api.get('/products', parse: (_) => null);
      await api.post('/auth/logout');
      expect(adapter.requests[0].headers['X-Qurylys-Csrf'], isNull);
      expect(adapter.requests[1].headers['X-Qurylys-Csrf'], '1');
      expect(adapter.requests[0].headers['Accept-Language'], 'kk');
      // An app without a template type gets 409 client_update_required instead of a form it cannot fill in.
      expect(adapter.requests[0].headers['X-Qurylys-Features'], 'multi_enum');
      expect(adapter.requests[0].headers['User-Agent'], startsWith('QURYLYS-Mobile/'));
    });

    test('stores the session from Set-Cookie and sends it back', () async {
      api = build((r) {
        if (r.path == '/auth/login') {
          return FakeReply(204, null, {
            'set-cookie': ['qurylys_session=secret-token; Path=/; HttpOnly; SameSite=Lax'],
          });
        }
        return FakeReply(200, {'data': {}});
      });
      await api.post('/auth/login', body: {'contact': 'a@b.kz', 'password': 'x'});
      expect(session.cookie, 'qurylys_session=secret-token');
      await api.get('/me', parse: (_) => null);
      expect(adapter.requests.last.headers['Cookie'], 'qurylys_session=secret-token');
    });

    test('clears the session when the server clears the cookie (logout)', () async {
      await session.save('qurylys_session=t');
      api = build(
        (_) => FakeReply(204, null, {
          'set-cookie': ['qurylys_session=; Path=/; Max-Age=0'],
        }),
      );
      await api.post('/auth/logout');
      expect(session.hasSession, isFalse);
    });

    test('a 401 on a request with a session ends it and reports expiry', () async {
      await session.save('qurylys_session=revoked');
      api = build(
        (_) => FakeReply(401, {
          'error': {'code': 'unauthorized', 'message': 'Authentication required'},
        }),
      );
      final expired = expectLater(api.sessionExpired, emits(null));
      await expectLater(
        api.get('/me', parse: (_) => null),
        throwsA(isA<ApiException>().having((e) => e.failure, 'failure', ApiFailure.unauthorized)),
      );
      await expired;
      expect(session.hasSession, isFalse);
    });

    test('a wrong password does not end the session', () async {
      await session.save('qurylys_session=valid');
      api = build(
        (_) => FakeReply(401, {
          'error': {'code': 'invalid_credentials', 'message': 'x'},
        }),
      );
      await expectLater(api.post('/auth/login'), throwsA(isA<ApiException>()));
      expect(session.hasSession, isTrue);
    });

    test('maps statuses and keeps the API error code', () async {
      final cases = {
        403: ApiFailure.forbidden,
        404: ApiFailure.notFound,
        409: ApiFailure.conflict,
        400: ApiFailure.invalid,
        429: ApiFailure.rateLimited,
        500: ApiFailure.server,
      };
      for (final MapEntry(key: status, value: failure) in cases.entries) {
        api = build(
          (_) => FakeReply(status, {
            'error': {'code': 'code_$status', 'message': 'x'},
          }),
        );
        await expectLater(
          api.get('/x', parse: (_) => null),
          throwsA(
            isA<ApiException>()
                .having((e) => e.failure, 'failure', failure)
                .having((e) => e.code, 'code', 'code_$status'),
          ),
        );
      }
    });

    test('no network is reported as offline', () async {
      api = build((_) => FakeReply(200, {'data': null}));
      adapter.offline = true;
      await expectLater(
        api.get('/products', parse: (_) => null),
        throwsA(isA<ApiException>().having((e) => e.failure, 'failure', ApiFailure.offline)),
      );
    });
  });
}
