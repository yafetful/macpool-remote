import 'dart:convert';

import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fixtures.dart';

void main() {
  const secrets = [
    'fake-token',
    'fake-mac-password',
    'fake-remote-password',
    'test-user',
  ];

  void expectNoSecrets(Object o) {
    final s = o.toString();
    for (final secret in secrets) {
      expect(s.contains(secret), isFalse, reason: '"$secret" in $s');
    }
  }

  test('toString of models holding secrets redacts them', () {
    final token = TokenPollResult.fromJson({
      'state': 'approved',
      'token': 'fake-token',
      'email': 'c@example.com',
      'idle_lifetime': 1,
    });
    expectNoSecrets(token);
    expect(token.toString(), contains('<redacted>'));

    final order = Order.fromJson(orderJson());
    expectNoSecrets(order);
    expectNoSecrets(order.usableAccess!);
    expect(order.usableAccess.toString(), contains('<redacted>'));
  });

  test('Pkce.toString hides the verifier', () {
    final p = Pkce.generate();
    expect(p.toString().contains(p.verifier), isFalse);
    expect(p.toString(), contains(p.challenge));
  });

  test('WebLink.toString hides the one-time URL', () {
    final link = WebLink.fromJson({
      'url': 'https://portal.example.com/api/client/web?code=secret-code',
      'expires_in': 60
    });
    expect(link.toString().contains('secret-code'), isFalse);
  });

  test('exceptions contain neither the token nor the request body', () async {
    final pkce = Pkce.generate();
    for (final response in [
      () => http.Response(
          jsonEncode({
            'detail': {'code': 'wrong_verifier', 'message': 'wrong verifier'}
          }),
          403),
      () => http.Response('not json', 200),
      () => throw http.ClientException('failed: Bearer fake-token'),
    ]) {
      final api = MacPoolApi(
        userAgent: 'MacPoolRemote/2.0.0 (macOS; arm64)',
        token: 'fake-token',
        httpClient: MockClient((_) async => response()),
      );
      for (final call in [
        () => api.pollLoginToken('login-test-1', pkce),
        () => api.getOrders(),
      ]) {
        try {
          await call();
          fail('expected an exception');
        } on MacPoolApiException catch (e) {
          expectNoSecrets(e);
          expect(e.toString().contains(pkce.verifier), isFalse);
        }
      }
    }
  });
}
