import 'dart:async';
import 'dart:convert';

import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fixtures.dart';

const _ua = 'MacPoolRemote/2.0.0 (macOS; arm64)';
const _base = 'https://portal.example.com';

http.Response _json(Object? body,
        [int status = 200, Map<String, String> headers = const {}]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status,
        headers: {'content-type': 'application/json', ...headers});

/// Records requests and answers each with [handler].
class _Recorder {
  _Recorder(this.handler);
  final FutureOr<http.Response> Function(http.Request r) handler;
  final requests = <http.Request>[];

  MacPoolApi api({String? token = 'fake-token'}) => MacPoolApi(
        userAgent: _ua,
        baseUrl: '$_base/',
        token: token,
        httpClient: MockClient((r) async {
          requests.add(r);
          return handler(r);
        }),
      );

  http.Request get last => requests.single;
  Object? get lastBody => jsonDecode(last.body);
}

Future<MacPoolApiException> _fails(Future<Object?> f) async {
  try {
    await f;
  } on MacPoolApiException catch (e) {
    return e;
  }
  fail('expected MacPoolApiException');
}

void main() {
  test('buildUserAgent', () {
    expect(
        buildUserAgent(version: '2.0.0', system: 'macOS', arch: 'arm64'), _ua);
    expect(
        buildUserAgent(version: '2.0.0', system: 'Win (10); x', arch: 'x86 64'),
        'MacPoolRemote/2.0.0 (Win__10___x; x86_64)');
  });

  test('default base URL', () {
    final api = MacPoolApi(
        userAgent: _ua, httpClient: MockClient((_) async => _json({})));
    expect(api.baseUrl, 'https://macpool.io');
  });

  group('headers', () {
    test('authenticated request: bearer token, user agent, no cookie',
        () async {
      final rec = _Recorder((_) => _json([]));
      await rec.api().getOrders();
      final r = rec.last;
      expect(r.method, 'GET');
      expect(r.url.toString(), '$_base/api/orders');
      expect(r.headers['Authorization'], 'Bearer fake-token');
      expect(r.headers['User-Agent'], _ua);
      expect(r.headers.containsKey('Cookie'), isFalse);
      expect(r.followRedirects, isFalse);
    });

    test('endpoints without sign-in send no Authorization', () async {
      final rec = _Recorder((r) => switch (r.url.path) {
            '/api/client/config' => _json({
                'minimum_version': null,
                'latest_version': null,
                'download_url': 'https://example.com/remote',
                'tool_downloads': {},
              }),
            '/api/status' => _json({'notice': null}),
            '/api/client/login' => _json({
                'id': 'login-test-1',
                'code': '000000',
                'url': 'https://example.com/a',
                'register_url': 'https://example.com/b',
                'expires_in': 600,
                'interval': 2,
              }, 201),
            _ => _json({'state': 'pending'}),
          });
      final api = rec.api();
      final pkce = Pkce.generate();
      await api.getConfig();
      await api.getNotice();
      await api.startLogin(
          pkce: pkce,
          deviceName: 'Test-PC',
          platform: ClientPlatform.macOS,
          version: '2.0.0');
      await api.pollLoginToken('login-test-1', pkce);
      expect(rec.requests, hasLength(4));
      for (final r in rec.requests) {
        expect(r.headers.containsKey('Authorization'), isFalse,
            reason: r.url.path);
        expect(r.headers['User-Agent'], _ua);
      }
    });

    test('JSON body has Content-Type application/json', () async {
      final rec = _Recorder(
          (_) => _json({'order_id': 'efd93e24-3850-47be-aeb0-baf5ea68002c', 'on': true}, 202));
      await rec.api().setRdHub('efd93e24-3850-47be-aeb0-baf5ea68002c', on: true);
      expect(rec.last.headers['Content-Type'], 'application/json');
      expect(rec.lastBody, {'on': true});
    });

    test('no token: StateError, nothing sent', () async {
      final rec = _Recorder((_) => _json([]));
      expect(() => rec.api(token: null).getOrders(), throwsStateError);
      expect(rec.requests, isEmpty);
    });
  });

  group('endpoints', () {
    test('sign-in flow', () async {
      final rec = _Recorder((r) => r.url.path == '/api/client/login'
          ? _json({
              'id': 'login-test-1',
              'code': '000000',
              'url': 'https://example.com/a',
              'register_url': 'https://example.com/b',
              'expires_in': 600,
              'interval': 2,
            }, 201)
          : _json({
              'state': 'approved',
              'token': 'fake-token',
              'email': 'c@example.com',
              'idle_lifetime': 7776000,
            }));
      final api = rec.api(token: null);
      final pkce = Pkce.generate();
      final start = await api.startLogin(
          pkce: pkce,
          deviceName: ' Test-PC ',
          platform: ClientPlatform.windows,
          version: '2.0.0');
      expect(jsonDecode(rec.requests[0].body), {
        'challenge': pkce.challenge,
        'device_name': 'Test-PC',
        'platform': 'Windows',
        'version': '2.0.0',
      });
      final result = await api.pollLoginToken(start.id, pkce);
      expect(rec.requests[1].method, 'POST');
      expect(rec.requests[1].url.path, '/api/client/login/login-test-1/token');
      expect(jsonDecode(rec.requests[1].body), {'verifier': pkce.verifier});
      expect(result.state, TokenPollState.approved);
      expect(result.token, 'fake-token');
    });

    test('empty device name is rejected locally', () async {
      final rec = _Recorder((_) => _json({}));
      expect(
          () => rec.api().startLogin(
              pkce: Pkce.generate(),
              deviceName: '  ',
              platform: ClientPlatform.macOS,
              version: '2.0.0'),
          throwsArgumentError);
      expect(rec.requests, isEmpty);
    });

    test('logout, sessions, me', () async {
      final rec = _Recorder((r) => switch (r.url.path) {
            '/api/logout' => _json({'ok': true}),
            '/api/sessions' => _json([
                {
                  'id': 's1',
                  'device_name': 'Test-PC',
                  'platform': 'macOS',
                  'version': '2.0.0',
                  'signed_in_at': '2026-12-19T08:30:00Z',
                  'last_used_at': '2026-12-19T08:00:00Z',
                  'current': true,
                }
              ]),
            _ => _json({
                'email': 'c@example.com',
                'display_name': 'Test',
                'locale': 'en',
                'unread': 0,
                'email_verified': true,
                'suspended': null,
              }),
          });
      final api = rec.api();
      await api.logout();
      expect(rec.requests.last.method, 'POST');
      expect(rec.requests.last.body, isEmpty);
      final sessions = await api.getSessions();
      expect(sessions.single.current, isTrue);
      final me = await api.getMe();
      expect(me.shownName, 'Test');
      expect(rec.requests.map((r) => r.url.path),
          ['/api/logout', '/api/sessions', '/api/me']);
    });

    test('orders, order, payment', () async {
      final rec = _Recorder((r) => switch (r.url.path) {
            '/api/orders' => _json([orderJson()]),
            '/api/orders/efd93e24-3850-47be-aeb0-baf5ea68002c' => _json(orderJson()),
            _ => _json(paymentJson()),
          });
      final api = rec.api();
      expect((await api.getOrders()).single.id, 'efd93e24-3850-47be-aeb0-baf5ea68002c');
      expect((await api.getOrder('efd93e24-3850-47be-aeb0-baf5ea68002c')).state, OrderState.active);
      expect((await api.getPayment('pay-test-1')).state, PaymentState.pending);
      expect(rec.requests.last.url.path, '/api/payments/pay-test-1');
    });

    test('path parameters are encoded', () async {
      final rec = _Recorder((_) => _json(orderJson()));
      await rec.api().getOrder('a/b c');
      expect(rec.last.url.toString(), '$_base/api/orders/a%2Fb%20c');
    });

    test('rd-traffic', () async {
      final rec = _Recorder((_) => _json({
            'order_id': 'efd93e24-3850-47be-aeb0-baf5ea68002c',
            'payment': {
              'id': 'pay-test-1',
              'state': 'pending',
              'amount_cents': 590,
              'currency': 'USD',
              'method': 'alipay',
              'url': 'https://checkout.example.com/test',
            },
          }, 201));
      final res = await rec
          .api()
          .buyRdTraffic('efd93e24-3850-47be-aeb0-baf5ea68002c', gb: 50, method: PaymentMethod.alipay);
      expect(rec.last.url.path, '/api/orders/efd93e24-3850-47be-aeb0-baf5ea68002c/rd-traffic');
      expect(rec.lastBody, {'gb': 50, 'method': 'alipay'});
      expect(res.payment.method, PaymentMethod.alipay);
      expect(res.payment.url, isNotNull);
    });

    test('rd-traffic defaults to card and rejects other', () async {
      final rec = _Recorder((_) => _json({
            'order_id': 'efd93e24-3850-47be-aeb0-baf5ea68002c',
            'payment': {
              'id': 'pay-test-1',
              'state': 'pending',
              'amount_cents': 590,
              'currency': 'USD',
              'method': 'card',
              'url': null,
            },
          }, 201));
      await rec.api().buyRdTraffic('efd93e24-3850-47be-aeb0-baf5ea68002c', gb: 50);
      expect(rec.lastBody, {'gb': 50, 'method': 'card'});
      expect(
          () => rec.api().buyRdTraffic('efd93e24-3850-47be-aeb0-baf5ea68002c',
              gb: 50, method: PaymentMethod.other),
          throwsArgumentError);
    });

    test('web-link', () async {
      final rec = _Recorder((_) => _json({
            'url': 'https://portal.example.com/api/client/web?code=x',
            'expires_in': 60,
          }, 201));
      final link =
          await rec.api().createWebLink(WebPaths.sshKey('efd93e24-3850-47be-aeb0-baf5ea68002c'));
      expect(rec.last.url.path, '/api/client/web-link');
      expect(rec.lastBody, {'path': '/orders/efd93e24-3850-47be-aeb0-baf5ea68002c#ssh-key'});
      expect(link.expiresIn, const Duration(seconds: 60));
      expect(() => rec.api().createWebLink('/api/me'), throwsArgumentError);
    });

    test('payment options: no sign-in, unknown fields ignored', () async {
      final rec = _Recorder((_) => _json({
            'ordering_open': true,
            'alipay': {
              'rate_milli': 7200,
              'currency': 'CNY',
              'price_currency': 'USD',
              'new_alipay_field': 1,
            },
            'plans': [
              {'code': 'm4-test'}
            ],
            'something_else': {'x': true},
          }));
      final options = await rec.api().getPaymentOptions();
      expect(rec.last.method, 'GET');
      expect(rec.last.url.path, '/api/plans');
      expect(rec.last.headers.containsKey('Authorization'), isFalse);
      expect(options.orderingOpen, isTrue);
      expect(options.alipay!.rateMilli, 7200);
    });

    test('notifications', () async {
      final rec = _Recorder((r) => r.method == 'GET'
          ? _json([
              {
                'id': 123,
                'kind': 'rd_traffic_low',
                'data': {
                  'order_id': 'efd93e24-3850-47be-aeb0-baf5ea68002c',
                  'used_bytes': 8,
                  'total_bytes': 10
                },
                'created_at': '2026-12-19T08:30:00Z',
                'read': false,
              }
            ])
          : _json({'ok': true}));
      final api = rec.api();
      final list = await api.getNotifications();
      await api.markAllNotificationsRead();
      await api.markNotificationRead(list.single.id);
      expect(rec.requests.map((r) => '${r.method} ${r.url.path}'), [
        'GET /api/notifications',
        'POST /api/notifications/read',
        'POST /api/notifications/123/read',
      ]);
    });
  });

  group('errors', () {
    test('401 not_signed_in means the token is dead', () async {
      final rec = _Recorder((_) => _json({
            'detail': {'code': 'not_signed_in', 'message': 'not signed in'}
          }, 401));
      final e = await _fails(rec.api().getOrders());
      expect(e.kind, ApiFailureKind.signedOut);
      expect(e.code, ApiErrorCode.notSignedIn);
      expect(e.statusCode, 401);
      expect(e.debugMessage, 'not signed in');
    });

    test('documented code is rejected with that code', () async {
      final rec = _Recorder((_) => _json({
            'detail': {'code': 'rd_hub_already_on', 'message': 'already on'}
          }, 409));
      final e = await _fails(rec.api().setRdHub('efd93e24-3850-47be-aeb0-baf5ea68002c', on: true));
      expect(e.kind, ApiFailureKind.rejected);
      expect(e.code, ApiErrorCode.rdHubAlreadyOn);
    });

    test('unknown code maps to other and keeps the raw code', () async {
      final rec = _Recorder((_) => _json({
            'detail': {'code': 'brand_new_error', 'message': 'x'}
          }, 409));
      final e = await _fails(rec.api().getOrders());
      expect(e.kind, ApiFailureKind.rejected);
      expect(e.code, ApiErrorCode.other);
      expect(e.rawCode, 'brand_new_error');
    });

    test('429 with retry_after in the body', () async {
      final rec = _Recorder((_) => _json(
          {
            'detail': {
              'code': 'too_many_requests',
              'message': 'slow down',
              'retry_after': 30
            }
          },
          429,
          {'retry-after': '31'}));
      final e = await _fails(rec.api(token: null).startLogin(
          pkce: Pkce.generate(),
          deviceName: 'Test-PC',
          platform: ClientPlatform.android,
          version: '2.0.0'));
      expect(e.code, ApiErrorCode.tooManyRequests);
      expect(e.isRateLimited, isTrue);
      expect(e.retryAfter, const Duration(seconds: 30));
    });

    test('429 falls back to the Retry-After header', () async {
      final rec = _Recorder((_) => _json(
          {
            'detail': {'code': 'too_many_requests', 'message': 'slow down'}
          },
          429,
          {'retry-after': '12'}));
      final e = await _fails(rec.api().createWebLink('/orders'));
      expect(e.retryAfter, const Duration(seconds: 12));
    });

    test('422 with a list detail is unexpected', () async {
      final rec = _Recorder((_) => _json({
            'detail': [
              {
                'loc': ['body', 'on'],
                'msg': 'field required',
                'type': 'missing'
              }
            ]
          }, 422));
      final e = await _fails(rec.api().setRdHub('efd93e24-3850-47be-aeb0-baf5ea68002c', on: true));
      expect(e.kind, ApiFailureKind.unexpected);
      expect(e.code, ApiErrorCode.other);
      expect(e.statusCode, 422);
    });

    test('422 invalid_path with an object detail is rejected', () async {
      final rec = _Recorder((_) => _json({
            'detail': {'code': 'invalid_path', 'message': 'bad path'}
          }, 422));
      final e = await _fails(rec.api().createWebLink('/nope'));
      expect(e.kind, ApiFailureKind.rejected);
      expect(e.code, ApiErrorCode.invalidPath);
    });

    for (final status in [502, 503, 504]) {
      test('$status with a non-JSON body is serviceUnavailable', () async {
        final rec =
            _Recorder((_) => http.Response('<html>Bad Gateway</html>', status));
        final e = await _fails(rec.api().getOrders());
        expect(e.kind, ApiFailureKind.serviceUnavailable);
        expect(e.statusCode, status);
      });
    }

    test('503 with an unknown code is handled by its code (other)', () async {
      final rec = _Recorder((_) => _json({
            'detail': {'code': 'maintenance'}
          }, 503));
      final e = await _fails(rec.api().getOrders());
      expect(e.kind, ApiFailureKind.rejected);
      expect(e.code, ApiErrorCode.other);
      expect(e.rawCode, 'maintenance');
    });

    test('503 with the error shape but no code is serviceUnavailable',
        () async {
      final rec = _Recorder((_) => _json({
            'detail': {'message': 'down'}
          }, 503));
      final e = await _fails(rec.api().getOrders());
      expect(e.kind, ApiFailureKind.serviceUnavailable);
      expect(e.rawCode, isNull);
    });

    test('500 without a code is unexpected', () async {
      final rec = _Recorder((_) => http.Response('Internal Server Error', 500));
      final e = await _fails(rec.api().getOrders());
      expect(e.kind, ApiFailureKind.unexpected);
    });

    test(
        '502 payment_provider_error and 503 payments_unavailable keep their code',
        () async {
      for (final (status, code, expected) in [
        (502, 'payment_provider_error', ApiErrorCode.paymentProviderError),
        (503, 'payments_unavailable', ApiErrorCode.paymentsUnavailable),
      ]) {
        final rec = _Recorder((_) => _json({
              'detail': {'code': code, 'message': 'x'}
            }, status));
        final e = await _fails(rec.api().buyRdTraffic('efd93e24-3850-47be-aeb0-baf5ea68002c', gb: 50));
        expect(e.kind, ApiFailureKind.rejected);
        expect(e.code, expected);
      }
    });

    test('connection failure is network', () async {
      final api = MacPoolApi(
          userAgent: _ua,
          token: 'fake-token',
          httpClient: MockClient(
              (_) async => throw http.ClientException('Connection refused')));
      final e = await _fails(api.getOrders());
      expect(e.kind, ApiFailureKind.network);
      expect(e.statusCode, isNull);
    });

    test('timeout is network', () async {
      final api = MacPoolApi(
          userAgent: _ua,
          token: 'fake-token',
          timeout: const Duration(milliseconds: 10),
          httpClient: MockClient((_) async {
            await Future<void>.delayed(const Duration(seconds: 1));
            return _json([]);
          }));
      final e = await _fails(api.getOrders());
      expect(e.kind, ApiFailureKind.network);
    });

    test('non-JSON 2xx and malformed 2xx are unexpected', () async {
      var rec = _Recorder((_) => http.Response('not json', 200));
      expect((await _fails(rec.api().getOrders())).kind,
          ApiFailureKind.unexpected);
      rec = _Recorder((_) => _json({'not': 'a list'}));
      expect((await _fails(rec.api().getOrders())).kind,
          ApiFailureKind.unexpected);
      rec = _Recorder((_) => _json([orderJson()..remove('id')]));
      expect((await _fails(rec.api().getOrders())).kind,
          ApiFailureKind.unexpected);
    });

    test('error body that is JSON but not the documented shape', () async {
      final rec = _Recorder((_) => _json({'error': 'nope'}, 400));
      final e = await _fails(rec.api().getOrders());
      expect(e.kind, ApiFailureKind.unexpected);
      expect(e.rawCode, isNull);
    });

    test('a redirect is not followed and is unexpected', () async {
      final rec = _Recorder((_) => http.Response('', 302,
          headers: {'location': 'https://other.example.com/'}));
      final e = await _fails(rec.api().getOrders());
      expect(e.kind, ApiFailureKind.unexpected);
      expect(e.statusCode, 302);
    });
  });
}
