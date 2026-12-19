import 'dart:async';
import 'dart:convert';

import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/state/state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../api/fixtures.dart';
import 'harness.dart';

/// A secret store whose reads or writes can be made to fail.
class _FailingSecretStore extends InMemorySecretStore {
  bool failReads = false;
  bool failWrites = false;

  @override
  Future<String?> read(String key) async {
    if (failReads) throw StateError('locked');
    return super.read(key);
  }

  @override
  Future<void> write(String key, String value) async {
    if (failWrites) throw StateError('locked');
    return super.write(key, value);
  }
}

void main() {
  group('start-up', () {
    test('no token: signed out, leftovers cleared, config read', () {
      withHarness((h) {
        h.portal.standard();
        h.cache.write(StorageKeys.machines, 'leftover');
        h.cache.write(StorageKeys.account, 'leftover');
        h.secrets.write(StorageKeys.machineAccess, 'leftover');
        h.run(h.session.start);
        expect(h.session.status, SessionStatus.signedOut);
        expect(h.session.signedOutReason, SignedOutReason.none);
        expect(h.run(() => h.cache.read(StorageKeys.machines)), isNull);
        expect(h.run(() => h.cache.read(StorageKeys.account)), isNull);
        expect(h.run(() => h.secrets.read(StorageKeys.machineAccess)), isNull);
        expect(h.portal.count('GET /api/me'), 0);
        expect(h.portal.count('GET /api/client/config'), 1);
        expect(h.session.config, isNotNull);
      });
    });

    test('token accepted: signed in, account read and cached', () {
      withHarness((h) {
        h.portal.standard();
        h.run(h.storeToken);
        final states = <(SessionStatus, bool)>[];
        h.session.addListener(
            () => states.add((h.session.status, h.session.verifying)));
        h.run(h.session.start);
        expect(states, contains((SessionStatus.signedIn, true)));
        expect(h.session.status, SessionStatus.signedIn);
        expect(h.session.verifying, isFalse);
        expect(h.session.offline, isFalse);
        expect(h.session.account!.email, 'c@example.com');
        expect(h.api.token, 'fake-token');
        expect(h.portal.of('GET /api/me').single.headers['Authorization'],
            'Bearer fake-token');
        expect(h.run(() => h.cache.read(StorageKeys.account)),
            contains('c@example.com'));
      });
    });

    test('401 not_signed_in: token and every cache cleared, config kept', () {
      withHarness((h) {
        h.portal.standard();
        h.portal.on('GET /api/me', (_) => errorResponse(401, 'not_signed_in'));
        h.run(h.storeToken);
        h.cache.write(StorageKeys.machines, 'old');
        h.cache.write(StorageKeys.account, 'old');
        h.secrets.write(StorageKeys.machineAccess, 'old');
        h.run(h.session.start);
        expect(h.session.status, SessionStatus.signedOut);
        expect(h.session.signedOutReason, SignedOutReason.tokenRejected);
        expect(h.api.token, isNull);
        for (final k in StorageKeys.accountSecrets) {
          expect(h.run(() => h.secrets.read(k)), isNull, reason: k);
        }
        for (final k in StorageKeys.accountCache) {
          expect(h.run(() => h.cache.read(k)), isNull, reason: k);
        }
        expect(h.run(() => h.cache.read(StorageKeys.clientConfig)), isNotNull);
      });
    });

    for (final (name, responder) in <(String, Responder)>[
      ('network failure', networkDown),
      ('503 without a code', gatewayDown),
      ('500', (_) => http.Response('oops', 500)),
      ('401 without a code', (_) => http.Response('', 401)),
      ('429', (_) => errorResponse(429, 'too_many_requests', retryAfter: 5)),
    ]) {
      test('$name: stays signed in, offline, cached account kept', () {
        withHarness((h) {
          h.portal.standard();
          h.run(h.storeToken);
          // A previous run cached the account.
          h.run(() => h.storage
              .writeAccount(h.storage.generation, Account.fromJson(meJson(
                  displayName: 'Cached'))));
          h.portal.on('GET /api/me', responder);
          h.run(h.session.start);
          expect(h.session.status, SessionStatus.signedIn);
          expect(h.session.offline, isTrue);
          expect(h.session.lastAccountError, isNotNull);
          expect(h.session.account!.shownName, 'Cached');
          expect(h.run(() => h.secrets.read(StorageKeys.token)), 'fake-token');
          expect(h.run(() => h.cache.read(StorageKeys.account)), isNotNull);
        });
      });
    }

    test('secret store cannot be read: signed out, nothing deleted', () {
      final secrets = _FailingSecretStore();
      withHarness((h) {
        h.portal.standard();
        h.run(h.storeToken);
        secrets.failReads = true;
        h.run(h.session.start);
        expect(h.session.status, SessionStatus.signedOut);
        secrets.failReads = false;
        expect(h.run(() => secrets.read(StorageKeys.token)), 'fake-token');
      }, secrets: secrets);
    });

    test('a later account refresh clears offline', () {
      withHarness((h) {
        h.portal.standard();
        h.run(h.storeToken);
        h.portal.on('GET /api/me', networkDown);
        h.run(h.session.start);
        expect(h.session.offline, isTrue);
        h.session.accountRefreshed(Account.fromJson(meJson(unread: 3)),
            generation: h.session.generation);
        expect(h.session.offline, isFalse);
        expect(h.session.account!.unread, 3);
      });
    });
  });

  group('sign-in', () {
    void startSignedOut(Harness h) {
      h.portal.standard();
      h.run(h.session.start);
      expect(h.session.status, SessionStatus.signedOut);
    }

    test('pending then approved: token stored, account loaded', () {
      withHarness((h) {
        startSignedOut(h);
        h.run(h.session.startSignIn);
        final login = h.portal.of('POST /api/client/login').single;
        expect(jsonDecode(login.body), {
          'challenge': h.pkce.challenge,
          'device_name': 'Test-PC',
          'platform': 'macOS',
          'version': '2.0.0',
        });
        final s = h.session.signIn!;
        expect(s.phase, SignInPhase.waiting);
        expect(s.code, '123456');
        expect(s.url, '$kBase/client-login?request=$kLoginId');
        expect(s.expiresAt, Harness.t0.add(const Duration(seconds: 600)));
        expect(h.opened, [Uri.parse(s.url!)]);
        expect(h.portal.count(kTokenPath), 0);

        h.elapse(const Duration(seconds: 2));
        expect(h.portal.count(kTokenPath), 1);
        expect(jsonDecode(h.portal.of(kTokenPath).single.body),
            {'verifier': h.pkce.verifier});
        expect(h.session.signIn!.phase, SignInPhase.waiting);

        h.portal.json(kTokenPath, approvedJson());
        h.elapse(const Duration(seconds: 2));
        expect(h.portal.count(kTokenPath), 2);
        expect(h.session.status, SessionStatus.signedIn);
        expect(h.session.signIn, isNull);
        expect(h.session.verifying, isFalse);
        expect(h.session.account!.email, 'c@example.com');
        expect(h.run(() => h.secrets.read(StorageKeys.token)), 'fake-token');
        expect(h.api.token, 'fake-token');
        // Polling has stopped.
        h.elapse(const Duration(seconds: 30));
        expect(h.portal.count(kTokenPath), 2);
      });
    });

    test('register opens register_url; the page can be reopened', () {
      withHarness((h) {
        startSignedOut(h);
        h.run(() => h.session.startSignIn(register: true));
        expect(h.opened.single.toString(), '$kBase/register?next=%2Fclient-login');
        expect(h.session.signIn!.pageUrl, h.session.signIn!.registerUrl);
        h.run(() => h.session.openSignInPage(register: false));
        expect(h.opened.last.toString(), h.session.signIn!.url);
      });
    });

    test('browser cannot be opened: openFailed, waiting goes on', () {
      withHarness((h) {
        startSignedOut(h);
        h.openResult = false;
        h.run(h.session.startSignIn);
        expect(h.session.signIn!.phase, SignInPhase.waiting);
        expect(h.session.signIn!.openFailed, isTrue);
        h.openResult = true;
        expect(h.run(h.session.openSignInPage), isTrue);
        expect(h.session.signIn!.openFailed, isFalse);
      });
    });

    test('denied stops polling', () {
      withHarness((h) {
        startSignedOut(h);
        h.portal.json(kTokenPath, {'state': 'denied'});
        h.run(h.session.startSignIn);
        h.elapse(const Duration(seconds: 2));
        expect(h.session.signIn!.phase, SignInPhase.denied);
        expect(h.session.status, SessionStatus.signedOut);
        h.elapse(const Duration(seconds: 20));
        expect(h.portal.count(kTokenPath), 1);
      });
    });

    test('expired from the portal stops polling', () {
      withHarness((h) {
        startSignedOut(h);
        h.portal.json(kTokenPath, {'state': 'expired'});
        h.run(h.session.startSignIn);
        h.elapse(const Duration(seconds: 2));
        expect(h.session.signIn!.phase, SignInPhase.expired);
        h.elapse(const Duration(seconds: 20));
        expect(h.portal.count(kTokenPath), 1);
      });
    });

    test('unknown state: failed, stops', () {
      withHarness((h) {
        startSignedOut(h);
        h.portal.json(kTokenPath, {'state': 'something_new'});
        h.run(h.session.startSignIn);
        h.elapse(const Duration(seconds: 2));
        expect(h.session.signIn!.phase, SignInPhase.failed);
        expect(h.session.signIn!.failure, SignInFailure.unknownState);
        h.elapse(const Duration(seconds: 20));
        expect(h.portal.count(kTokenPath), 1);
      });
    });

    test('403 wrong_verifier: failed, stops', () {
      withHarness((h) {
        startSignedOut(h);
        h.portal.on(kTokenPath, (_) => errorResponse(403, 'wrong_verifier'));
        h.run(h.session.startSignIn);
        h.elapse(const Duration(seconds: 2));
        expect(h.session.signIn!.phase, SignInPhase.failed);
        expect(h.session.signIn!.failure, SignInFailure.refused);
        expect(h.session.signIn!.error!.code, ApiErrorCode.wrongVerifier);
        h.elapse(const Duration(seconds: 20));
        expect(h.portal.count(kTokenPath), 1);
      });
    });

    test('times out after expires_in, then polls no more', () {
      withHarness((h) {
        startSignedOut(h);
        h.portal.json('POST /api/client/login', loginJson(expiresIn: 20), 201);
        h.run(h.session.startSignIn);
        h.elapse(const Duration(seconds: 19));
        expect(h.session.signIn!.phase, SignInPhase.waiting);
        expect(h.portal.count(kTokenPath), 9);
        h.elapse(const Duration(seconds: 1));
        expect(h.session.signIn!.phase, SignInPhase.expired);
        final polls = h.portal.count(kTokenPath);
        h.elapse(const Duration(minutes: 5));
        expect(h.portal.count(kTokenPath), polls);
        h.run(h.session.checkNow);
        expect(h.portal.count(kTokenPath), polls);
      });
    });

    test('network failures do not end the sign-in', () {
      withHarness((h) {
        startSignedOut(h);
        h.run(h.session.startSignIn);
        h.portal.on(kTokenPath, networkDown);
        h.elapse(const Duration(seconds: 2));
        var s = h.session.signIn!;
        expect(s.phase, SignInPhase.waiting);
        expect(s.lastCheckError!.kind, ApiFailureKind.network);
        h.portal.on(kTokenPath, gatewayDown);
        h.elapse(const Duration(seconds: 2));
        s = h.session.signIn!;
        expect(s.lastCheckError!.kind, ApiFailureKind.serviceUnavailable);
        h.portal.json(kTokenPath, {'state': 'pending'});
        h.elapse(const Duration(seconds: 2));
        expect(h.session.signIn!.lastCheckError, isNull);
        h.portal.json(kTokenPath, approvedJson());
        h.elapse(const Duration(seconds: 2));
        expect(h.session.status, SessionStatus.signedIn);
        expect(h.portal.count(kTokenPath), 4);
      });
    });

    test('network failures until expiry end as expired', () {
      withHarness((h) {
        startSignedOut(h);
        h.portal.json('POST /api/client/login', loginJson(expiresIn: 10), 201);
        h.portal.on(kTokenPath, networkDown);
        h.run(h.session.startSignIn);
        h.elapse(const Duration(seconds: 11));
        expect(h.session.signIn!.phase, SignInPhase.expired);
        expect(h.session.status, SessionStatus.signedOut);
      });
    });

    test('429 on a poll: waits retry_after before the next one', () {
      withHarness((h) {
        startSignedOut(h);
        h.run(h.session.startSignIn);
        h.portal.on(kTokenPath,
            (_) => errorResponse(429, 'too_many_requests', retryAfter: 10));
        h.elapse(const Duration(seconds: 2));
        expect(h.portal.count(kTokenPath), 1);
        h.portal.json(kTokenPath, {'state': 'pending'});
        h.elapse(const Duration(seconds: 9));
        expect(h.portal.count(kTokenPath), 1);
        h.elapse(const Duration(seconds: 1));
        expect(h.portal.count(kTokenPath), 2);
      });
    });

    test('checkNow polls at once and restarts the interval', () {
      withHarness((h) {
        startSignedOut(h);
        h.run(h.session.startSignIn);
        h.elapse(const Duration(milliseconds: 500));
        h.run(h.session.checkNow);
        expect(h.portal.count(kTokenPath), 1);
        // The next scheduled poll is one interval after the manual one.
        h.elapse(const Duration(milliseconds: 1900));
        expect(h.portal.count(kTokenPath), 1);
        h.elapse(const Duration(milliseconds: 100));
        expect(h.portal.count(kTokenPath), 2);
        h.portal.json(kTokenPath, approvedJson());
        h.run(h.session.checkNow);
        expect(h.session.status, SessionStatus.signedIn);
      });
    });

    test('checkNow joins a poll in flight', () {
      withHarness((h) {
        startSignedOut(h);
        final answer = Completer<http.Response>();
        h.portal.on(kTokenPath, (_) => answer.future);
        h.run(h.session.startSignIn);
        h.elapse(const Duration(seconds: 2));
        expect(h.session.signIn!.checking, isTrue);
        var done = false;
        h.session.checkNow().then((_) => done = true);
        h.flush();
        expect(h.portal.count(kTokenPath), 1);
        answer.complete(jsonResponse(approvedJson()));
        h.flush();
        expect(done, isTrue);
        expect(h.portal.count(kTokenPath), 1);
        expect(h.session.status, SessionStatus.signedIn);
      });
    });

    test('cancel stops polling and drops a late approval', () {
      withHarness((h) {
        startSignedOut(h);
        final answer = Completer<http.Response>();
        h.portal.on(kTokenPath, (_) => answer.future);
        h.run(h.session.startSignIn);
        h.elapse(const Duration(seconds: 2));
        h.session.cancelSignIn();
        expect(h.session.signIn, isNull);
        answer.complete(jsonResponse(approvedJson()));
        h.flush();
        expect(h.session.status, SessionStatus.signedOut);
        expect(h.run(() => h.secrets.read(StorageKeys.token)), isNull);
        h.elapse(const Duration(minutes: 1));
        expect(h.portal.count(kTokenPath), 1);
      });
    });

    test('an approval in flight at the local expiry is still accepted', () {
      withHarness((h) {
        startSignedOut(h);
        h.portal.json('POST /api/client/login', loginJson(expiresIn: 3), 201);
        final answer = Completer<http.Response>();
        h.portal.on(kTokenPath, (_) => answer.future);
        h.run(h.session.startSignIn);
        h.elapse(const Duration(seconds: 2));
        h.elapse(const Duration(seconds: 1));
        expect(h.session.signIn!.phase, SignInPhase.expired);
        answer.complete(jsonResponse(approvedJson()));
        h.flush();
        expect(h.session.status, SessionStatus.signedIn);
      });
    });

    test('start fails: failed with the error', () {
      withHarness((h) {
        startSignedOut(h);
        h.portal.on('POST /api/client/login',
            (_) => errorResponse(429, 'too_many_requests', retryAfter: 60));
        h.run(h.session.startSignIn);
        final s = h.session.signIn!;
        expect(s.phase, SignInPhase.failed);
        expect(s.failure, SignInFailure.startFailed);
        expect(s.error!.code, ApiErrorCode.tooManyRequests);
        expect(h.opened, isEmpty);
        h.portal.on('POST /api/client/login', networkDown);
        h.run(h.session.startSignIn);
        expect(h.session.signIn!.error!.kind, ApiFailureKind.network);
      });
    });

    test('only while signed out', () {
      withHarness((h) {
        h.portal.standard();
        h.run(h.storeToken);
        h.run(h.session.start);
        expect(() => h.session.startSignIn(), throwsStateError);
      });
    });

    test('approved after network failure of /api/me: signed in, offline', () {
      withHarness((h) {
        startSignedOut(h);
        h.portal.json(kTokenPath, approvedJson());
        h.portal.on('GET /api/me', networkDown);
        h.run(h.session.startSignIn);
        h.elapse(const Duration(seconds: 2));
        expect(h.session.status, SessionStatus.signedIn);
        expect(h.session.offline, isTrue);
        expect(h.session.account, isNull);
        expect(h.session.email, 'c@example.com');
      });
    });

    test('token cannot be stored: signed in for this run', () {
      final secrets = _FailingSecretStore();
      withHarness((h) {
        startSignedOut(h);
        secrets.failWrites = true;
        h.portal.json(kTokenPath, approvedJson());
        h.run(h.session.startSignIn);
        h.elapse(const Duration(seconds: 2));
        expect(h.session.status, SessionStatus.signedIn);
        expect(h.session.tokenNotSaved, isTrue);
        expect(h.api.token, 'fake-token');
      }, secrets: secrets);
    });

    test('a new sign-in clears leftovers of an earlier session', () {
      withHarness((h) {
        startSignedOut(h);
        h.cache.write(StorageKeys.machines, 'leftover');
        h.portal.json(kTokenPath, approvedJson());
        h.run(h.session.startSignIn);
        h.elapse(const Duration(seconds: 2));
        expect(h.run(() => h.cache.read(StorageKeys.machines)), isNull);
      });
    });
  });

  group('sign-out', () {
    void signedIn(Harness h) {
      h.portal.standard();
      h.run(h.storeToken);
      h.run(h.session.start);
      h.run(() => h.storage.writeMachines(h.storage.generation,
          [Order.fromJson(orderJson())], h.now()));
      expect(h.run(() => h.secrets.read(StorageKeys.machineAccess)), isNotNull);
    }

    void expectCleared(Harness h) {
      expect(h.session.status, SessionStatus.signedOut);
      expect(h.session.account, isNull);
      expect(h.api.token, isNull);
      for (final k in StorageKeys.accountSecrets) {
        expect(h.run(() => h.secrets.read(k)), isNull, reason: k);
      }
      for (final k in StorageKeys.accountCache) {
        expect(h.run(() => h.cache.read(k)), isNull, reason: k);
      }
    }

    test('calls logout with the token, then clears everything', () {
      withHarness((h) {
        signedIn(h);
        h.run(h.session.signOut);
        expect(h.portal.of('POST /api/logout').single.headers['Authorization'],
            'Bearer fake-token');
        expectCleared(h);
        expect(h.session.signedOutReason, SignedOutReason.userSignedOut);
      });
    });

    for (final (name, responder) in <(String, Responder)>[
      ('network failure', networkDown),
      ('503', gatewayDown),
      ('401', (_) => errorResponse(401, 'not_signed_in')),
      ('500', (_) => http.Response('', 500)),
    ]) {
      test('clears everything when logout fails: $name', () {
        withHarness((h) {
          signedIn(h);
          h.portal.on('POST /api/logout', responder);
          h.run(h.session.signOut);
          expectCleared(h);
        });
      });
    }

    test('clears even when logout times out', () {
      withHarness((h) {
        signedIn(h);
        h.portal.on('POST /api/logout', (_) => Completer<http.Response>().future);
        h.session.signOut();
        h.flush();
        expect(h.session.signingOut, isTrue);
        h.elapse(const Duration(seconds: 31));
        expect(h.session.signingOut, isFalse);
        expectCleared(h);
      });
    });

    test('handleSignedOut from an older generation is ignored', () {
      withHarness((h) {
        signedIn(h);
        final old = h.session.generation - 1;
        h.run(() => h.session.handleSignedOut(generation: old));
        expect(h.session.status, SessionStatus.signedIn);
        h.run(() => h.session.handleSignedOut(generation: h.session.generation));
        expectCleared(h);
        expect(h.session.signedOutReason, SignedOutReason.tokenRejected);
      });
    });

    test('accountRefreshFailed with 401 signs out; with network does not', () {
      withHarness((h) {
        signedIn(h);
        h.run(() => h.session.accountRefreshFailed(
            const MacPoolApiException(kind: ApiFailureKind.network),
            generation: h.session.generation));
        expect(h.session.status, SessionStatus.signedIn);
        expect(h.session.offline, isTrue);
        h.run(() => h.session.accountRefreshFailed(
            const MacPoolApiException(
                kind: ApiFailureKind.signedOut, statusCode: 401),
            generation: h.session.generation));
        expectCleared(h);
      });
    });
  });

  group('client config', () {
    for (final (min, latest, expected) in [
      (null, null, UpdateRequirement.none),
      ('2.0.0', '2.0.0', UpdateRequirement.none),
      ('1.9.9', '2.1.0', UpdateRequirement.updateAvailable),
      ('2.0.1', '2.1.0', UpdateRequirement.updateRequired),
      ('2.10.0', null, UpdateRequirement.updateRequired),
      ('bogus', '2.0.0', UpdateRequirement.none),
    ]) {
      test('min $min, latest $latest -> ${expected.name}', () {
        withHarness((h) {
          h.portal.standard();
          h.portal.json('GET /api/client/config',
              configJson(minimum: min, latest: latest));
          h.run(h.session.start);
          expect(h.session.updateRequirement, expected);
          expect(h.session.updateRequired,
              expected == UpdateRequirement.updateRequired);
          expect(h.session.updateAvailable,
              expected == UpdateRequirement.updateAvailable);
          expect(h.session.downloadUrl, '$kBase/remote');
          expect(h.session.toolDownloads['uu'], 'https://uu.example.com/');
          expect(h.session.toolDownloads['rustdesk'],
              'https://rustdesk.example.com/');
        });
      });
    }

    test('never read: no requirement, no links', () {
      withHarness((h) {
        h.portal.standard();
        h.portal.on('GET /api/client/config', networkDown);
        h.run(h.session.start);
        expect(h.session.config, isNull);
        expect(h.session.configError!.kind, ApiFailureKind.network);
        expect(h.session.updateRequirement, UpdateRequirement.none);
        expect(h.session.downloadUrl, isNull);
        expect(h.session.toolDownloads, isEmpty);
      });
    });

    test('read again every 6 hours', () {
      withHarness((h) {
        h.portal.standard();
        h.run(h.session.start);
        expect(h.portal.count('GET /api/client/config'), 1);
        h.elapse(const Duration(hours: 5, minutes: 59));
        expect(h.portal.count('GET /api/client/config'), 1);
        h.elapse(const Duration(minutes: 1));
        expect(h.portal.count('GET /api/client/config'), 2);
        h.portal.json('GET /api/client/config', configJson(minimum: '3.0.0'));
        h.elapse(const Duration(hours: 6));
        expect(h.portal.count('GET /api/client/config'), 3);
        expect(h.session.updateRequired, isTrue);
      });
    });

    test('a failed read keeps the last config and retries with backoff', () {
      withHarness((h) {
        h.portal.standard();
        h.portal.json('GET /api/client/config', configJson(latest: '2.1.0'));
        h.run(h.session.start);
        expect(h.session.updateAvailable, isTrue);
        h.portal.on('GET /api/client/config', networkDown);
        h.elapse(const Duration(hours: 6));
        expect(h.portal.count('GET /api/client/config'), 2);
        expect(h.session.updateAvailable, isTrue);
        expect(h.session.configError, isNotNull);
        h.elapse(const Duration(minutes: 1));
        expect(h.portal.count('GET /api/client/config'), 3);
        h.elapse(const Duration(minutes: 2));
        expect(h.portal.count('GET /api/client/config'), 4);
        h.portal.json('GET /api/client/config', configJson());
        h.elapse(const Duration(minutes: 4));
        expect(h.portal.count('GET /api/client/config'), 5);
        expect(h.session.configError, isNull);
        expect(h.session.updateAvailable, isFalse);
      });
    });

    test('the cached config is used when the portal is unreachable', () {
      final cache = InMemoryCacheStore();
      withHarness((h) {
        h.portal.standard();
        h.portal.json('GET /api/client/config', configJson(minimum: '2.1.0'));
        h.run(h.session.start);
        expect(h.session.updateRequired, isTrue);
      }, cache: cache);
      withHarness((h) {
        h.portal.standard();
        h.portal.on('GET /api/client/config', networkDown);
        h.run(h.session.start);
        expect(h.session.updateRequired, isTrue);
      }, cache: cache);
    });

    test('kept on sign-out', () {
      withHarness((h) {
        h.portal.standard();
        h.run(h.storeToken);
        h.run(h.session.start);
        h.run(h.session.signOut);
        expect(h.session.config, isNotNull);
        expect(h.run(() => h.cache.read(StorageKeys.clientConfig)), isNotNull);
      });
    });
  });

  test('no secret in toString of the controller or its states', () {
    withHarness((h) {
      h.portal.standard();
      h.run(h.session.start);
      h.run(h.session.startSignIn);
      final texts = [
        h.session.toString(),
        h.session.signIn.toString(),
        h.storage.toString(),
        h.secrets.toString(),
      ];
      h.portal.json(kTokenPath, approvedJson());
      h.elapse(const Duration(seconds: 2));
      texts.addAll([h.session.toString(), h.secrets.toString()]);
      for (final t in texts) {
        expect(t.contains('fake-token'), isFalse, reason: t);
        expect(t.contains(h.pkce.verifier), isFalse, reason: t);
      }
    });
  });
}
