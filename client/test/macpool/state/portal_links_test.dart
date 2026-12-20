import 'dart:async';
import 'dart:convert';

import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/state/state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'harness.dart';

const _route = 'POST /api/client/web-link';
const _id = 'efd93e24-3850-47be-aeb0-baf5ea68002c';

/// Signs in; every web-link request answers with a new one-time code.
PortalLinks _signedIn(Harness h) {
  h.portal.standard();
  var n = 0;
  h.portal.on(_route, (_) {
    n++;
    return jsonResponse({
      'url': '$kBase/api/client/web?code=one-time-$n&next=x',
      'expires_in': 60,
    }, 201);
  });
  h.run(h.storeToken);
  final links = h.links();
  h.run(h.session.start);
  h.flush();
  return links;
}

void main() {
  test('a new link on every click, opened at once, none ahead of time', () {
    withHarness((h) {
      final links = _signedIn(h);
      expect(h.portal.count(_route), 0);
      h.elapse(const Duration(minutes: 5));
      expect(h.portal.count(_route), 0);

      final path = WebPaths.sshKey(_id);
      final f = links.open(path);
      expect(links.pendingPath, path);
      final r = h.run(() => f);
      expect(links.pendingPath, isNull);
      expect(r.outcome, PortalOpenOutcome.opened);
      expect(r.path, path);
      expect(jsonDecode(h.portal.of(_route).single.body), {'path': path});
      expect(h.opened.single.queryParameters['code'], 'one-time-1');

      // Within the minute, a second click asks again: never reused.
      h.elapse(const Duration(seconds: 10));
      expect(h.run(() => links.open(path)).outcome, PortalOpenOutcome.opened);
      expect(h.portal.count(_route), 2);
      expect(h.opened.last.queryParameters['code'], 'one-time-2');
    });
  });

  test('pages that need no sign-in are opened directly', () {
    withHarness((h) {
      final links = _signedIn(h);
      final r = h.run(() => links.open(WebPaths.terms));
      expect(r.outcome, PortalOpenOutcome.opened);
      expect(h.portal.count(_route), 0);
      expect(h.opened.single, Uri.parse('$kBase/terms'));
    });
  });

  test('a click while a link is being requested is ignored', () {
    withHarness((h) {
      final links = _signedIn(h);
      final held = Completer<http.Response>();
      h.portal.on(_route, (_) => held.future);
      links.open(WebPaths.billing);
      h.flush();
      expect(h.run(() => links.open(WebPaths.account)).outcome,
          PortalOpenOutcome.busy);
      expect(h.portal.count(_route), 1);
      held.complete(jsonResponse(
          {'url': '$kBase/api/client/web?code=one-time-x', 'expires_in': 60},
          201));
      h.flush();
      expect(links.pendingPath, isNull);
      expect(h.opened, hasLength(1));
    });
  });

  test('browser could not be opened: the plain page address, not the link',
      () {
    withHarness((h) {
      final links = _signedIn(h);
      h.openResult = false;
      final r = h.run(() => links.open(WebPaths.notifications));
      expect(r.outcome, PortalOpenOutcome.browserFailed);
      expect(r.pageUrl, '$kBase/notifications');
      expect(r.fallbackAvailable, isTrue);
    });
  });

  for (final (name, responder, outcome) in <(String, Responder,
      PortalOpenOutcome)>[
    ('network', networkDown, PortalOpenOutcome.offline),
    ('503 without code', gatewayDown, PortalOpenOutcome.offline),
    (
      '429',
      (_) => errorResponse(429, 'too_many_requests', retryAfter: 30),
      PortalOpenOutcome.rejected
    ),
    (
      '403 client_required',
      (_) => errorResponse(403, 'client_required'),
      PortalOpenOutcome.rejected
    ),
    ('500', (_) => http.Response('', 500), PortalOpenOutcome.rejected),
  ]) {
    test('$name -> ${outcome.name}, with the sign-in-less fallback', () {
      withHarness((h) {
        final links = _signedIn(h);
        h.portal.on(_route, responder);
        final path = WebPaths.order(_id);
        final r = h.run(() => links.open(path));
        expect(r.outcome, outcome);
        expect(r.error, isNotNull);
        expect(r.fallbackAvailable, isTrue);
        expect(r.pageUrl, '$kBase/orders/$_id');
        expect(h.opened, isEmpty);
        expect(h.session.status, SessionStatus.signedIn);

        final again = h.run(() => links.openWithoutSignIn(path));
        expect(again.outcome, PortalOpenOutcome.opened);
        expect(h.opened.single, Uri.parse('$kBase/orders/$_id'));
        expect(h.portal.count(_route), 1);
      });
    });
  }

  test('422 invalid_path: rejected without a fallback', () {
    withHarness((h) {
      final links = _signedIn(h);
      h.portal.on(_route, (_) => errorResponse(422, 'invalid_path'));
      final r = h.run(() => links.open('/no-such-page'));
      expect(r.outcome, PortalOpenOutcome.rejected);
      expect(r.error!.code, ApiErrorCode.invalidPath);
      expect(r.fallbackAvailable, isFalse);
      expect(r.pageUrl, isNull);
    });
  });

  test('a path the portal would refuse throws before sending', () {
    withHarness((h) {
      final links = _signedIn(h);
      expect(() => links.open('/api/orders'), throwsArgumentError);
      expect(() => links.openWithoutSignIn('//elsewhere.example.com'),
          throwsArgumentError);
      expect(h.portal.count(_route), 0);
    });
  });

  test('401 signs the session out', () {
    withHarness((h) {
      final links = _signedIn(h);
      h.portal.on(_route, (_) => errorResponse(401, 'not_signed_in'));
      final r = h.run(() => links.open(WebPaths.account));
      expect(r.outcome, PortalOpenOutcome.signedOut);
      expect(h.session.status, SessionStatus.signedOut);
      expect(h.session.signedOutReason, SignedOutReason.tokenRejected);
      // Signed out: nothing is requested.
      expect(h.run(() => links.open(WebPaths.account)).outcome,
          PortalOpenOutcome.signedOut);
      expect(h.portal.count(_route), 1);
      expect(h.opened, isEmpty);
    });
  });

  test('the one-time link appears in no toString', () {
    withHarness((h) {
      final links = _signedIn(h);
      final held = Completer<http.Response>();
      h.portal.on(_route, (_) => held.future);
      final f = links.open(WebPaths.devices);
      h.flush();
      final during = links.toString();
      held.complete(jsonResponse(
          {'url': '$kBase/api/client/web?code=one-time-9', 'expires_in': 60},
          201));
      final r = h.run(() => f);
      final texts = [
        during,
        links.toString(),
        r.toString(),
        const PortalOpenResult(PortalOpenOutcome.offline, path: '/x')
            .toString(),
      ];
      for (final t in texts) {
        expect(t.contains('one-time'), isFalse, reason: t);
        expect(t.contains('code='), isFalse, reason: t);
        expect(t.contains('http'), isFalse, reason: t);
        for (final s in kSecretValues) {
          expect(t.contains(s), isFalse, reason: '$s in $t');
        }
      }
    });
  });
}
