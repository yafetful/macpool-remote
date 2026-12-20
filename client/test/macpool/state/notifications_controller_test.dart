import 'dart:async';

import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/state/state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'harness.dart';

const _list = 'GET /api/notifications';
const _readAll = 'POST /api/notifications/read';
String _readOne(int id) => 'POST /api/notifications/$id/read';

Map<String, dynamic> _n(int id, String kind,
        {bool read = false, Map<String, dynamic>? data}) =>
    {
      'id': id,
      'kind': kind,
      'data': data ?? {'order_id': 'efd93e24-3850-47be-aeb0-baf5ea68002c'},
      'created_at': '2026-12-19T08:30:00Z',
      'read': read,
    };

List<Map<String, dynamic>> _three({bool allRead = false}) => [
      _n(3, 'rd_traffic_out',
          read: allRead,
          data: {
            'order_id': 'efd93e24-3850-47be-aeb0-baf5ea68002c',
            'used_bytes': 1,
            'total_bytes': 1,
          }),
      _n(2, 'invoice_paid', read: allRead, data: {'amount': 1}),
      _n(1, 'order_delivered', read: true),
    ];

/// Signs in with [unread] unread notifications; the machine list (and with
/// it the account summary) is read every 60 seconds.
NotificationsController _signedIn(Harness h, {int unread = 2}) {
  h.portal.standard();
  h.portal.json('GET /api/me', meJson(unread: unread));
  h.portal.json(_list, _three());
  h.portal.json(_readAll, {'ok': true});
  for (final id in [1, 2, 3]) {
    h.portal.json(_readOne(id), {'ok': true});
  }
  h.run(h.storeToken);
  h.machines();
  final n = h.notifications();
  h.run(h.session.start);
  h.flush();
  return n;
}

void main() {
  test('nothing is read until the panel opens', () {
    withHarness((h) {
      final n = _signedIn(h);
      expect(n.status, NotificationListStatus.idle);
      expect(n.unreadCount, 2);
      expect(h.portal.count(_list), 0);
      // The periodic account read with the same count loads nothing.
      h.elapse(const Duration(minutes: 5));
      expect(h.portal.count(_list), 0);
    });
  });

  test('load: typed kinds, unknown kinds open the web page', () {
    withHarness((h) {
      final n = _signedIn(h);
      final f = n.load();
      expect(n.status, NotificationListStatus.loading);
      expect(n.loading, isTrue);
      h.run(() => f);
      expect(n.status, NotificationListStatus.ready);
      expect(n.loading, isFalse);
      expect(n.lastSuccessAt, h.now());
      final e = n.entries;
      expect(e.map((x) => x.id), [3, 2, 1]);
      expect(e[0].kind, NotificationKind.rdTrafficOut);
      expect(e[0].shownNatively, isTrue);
      expect(e[0].webPath, isNull);
      expect(e[0].notification.usedBytes, 1);
      expect(e[0].read, isFalse);
      expect(e[1].kind, NotificationKind.other);
      expect(e[1].shownNatively, isFalse);
      expect(e[1].webPath, WebPaths.notifications);
      expect(e[2].kind, NotificationKind.orderDelivered);
      expect(e[2].read, isTrue);
    });
  });

  test('a change of the unread count loads the list; no poll of its own', () {
    withHarness((h) {
      final n = _signedIn(h);
      final meReads = h.portal.count('GET /api/me');
      h.portal.json('GET /api/me', meJson(unread: 3));
      h.elapse(const Duration(seconds: 60));
      expect(h.portal.count('GET /api/me'), meReads + 1);
      expect(n.unreadCount, 3);
      expect(h.portal.count(_list), 1);
      expect(n.status, NotificationListStatus.ready);
      // Unchanged afterwards: no more reads.
      h.elapse(const Duration(minutes: 3));
      expect(h.portal.count(_list), 1);
      expect(h.portal.count('GET /api/me'), meReads + 4);
    });
  });

  test('a load asked for while one is in flight follows it', () {
    withHarness((h) {
      final n = _signedIn(h);
      final held = Completer<http.Response>();
      var calls = 0;
      h.portal.on(_list, (_) {
        calls++;
        if (calls == 1) return held.future;
        return jsonResponse(_three(allRead: true));
      });
      n.load();
      h.flush();
      n.load();
      h.flush();
      expect(h.portal.count(_list), 1);
      held.complete(jsonResponse(_three()));
      h.flush();
      expect(h.portal.count(_list), 2);
      expect(n.entries.every((e) => e.read), isTrue);
    });
  });

  test('a failed load keeps the list, marked stale', () {
    withHarness((h) {
      final n = _signedIn(h);
      h.run(n.load);
      h.portal.on(_list, networkDown);
      h.run(n.load);
      expect(n.status, NotificationListStatus.ready);
      expect(n.isStale, isTrue);
      expect(n.lastFailure!.kind, ApiFailureKind.network);
      expect(n.entries, hasLength(3));
      expect(h.session.status, SessionStatus.signedIn);
      h.portal.json(_list, _three());
      h.run(n.load);
      expect(n.isStale, isFalse);
      expect(n.lastFailure, isNull);
    });
    withHarness((h) {
      final n = _signedIn(h);
      h.portal.on(_list, gatewayDown);
      h.run(n.load);
      expect(n.status, NotificationListStatus.failed);
      expect(n.lastFailure!.kind, ApiFailureKind.serviceUnavailable);
      expect(n.entries, isEmpty);
    });
  });

  group('mark read', () {
    test('one: shown read at once, kept on success', () {
      withHarness((h) {
        final n = _signedIn(h);
        h.run(n.load);
        final held = Completer<http.Response>();
        h.portal.on(_readOne(3), (_) => held.future);
        bool? ok;
        n.markRead(3).then((v) => ok = v);
        h.flush();
        expect(n.entries.first.read, isTrue);
        expect(n.unreadCount, 1);
        held.complete(jsonResponse({'ok': true}));
        h.flush();
        expect(ok, isTrue);
        expect(n.entries.first.read, isTrue);
        expect(n.unreadCount, 1);
        expect(h.portal.count(_readOne(3)), 1);
        // Already read: nothing sent.
        expect(h.run(() => n.markRead(3)), isTrue);
        expect(h.run(() => n.markRead(1)), isTrue);
        expect(h.portal.count(_readOne(3)), 1);
        expect(h.portal.count(_readOne(1)), 0);
      });
    });

    test('one: undone when the call fails', () {
      withHarness((h) {
        final n = _signedIn(h);
        h.run(n.load);
        h.portal.on(_readOne(3), networkDown);
        expect(h.run(() => n.markRead(3)), isFalse);
        expect(n.entries.first.read, isFalse);
        expect(n.unreadCount, 2);
        expect(n.lastMarkFailure!.kind, ApiFailureKind.network);
        expect(h.session.status, SessionStatus.signedIn);
      });
    });

    test('one: 404 undoes and reads the list again', () {
      withHarness((h) {
        final n = _signedIn(h);
        h.run(n.load);
        h.portal.on(_readOne(3), (_) => errorResponse(404, 'no_such_notification'));
        expect(h.run(() => n.markRead(3)), isFalse);
        h.flush();
        expect(n.lastMarkFailure!.code, ApiErrorCode.noSuchNotification);
        expect(h.portal.count(_list), 2);
      });
    });

    test('all: everything read and count 0 at once; undone on failure', () {
      withHarness((h) {
        final n = _signedIn(h);
        h.run(n.load);
        final held = Completer<http.Response>();
        h.portal.on(_readAll, (_) => held.future);
        bool? ok;
        n.markAllRead().then((v) => ok = v);
        h.flush();
        expect(n.entries.every((e) => e.read), isTrue);
        expect(n.unreadCount, 0);
        held.complete(errorResponse(503, 'payments_unavailable'));
        h.flush();
        expect(ok, isFalse);
        expect(n.entries.map((e) => e.read), [false, false, true]);
        expect(n.unreadCount, 2);
        expect(n.lastMarkFailure, isNotNull);

        h.portal.json(_readAll, {'ok': true});
        expect(h.run(n.markAllRead), isTrue);
        expect(n.unreadCount, 0);
        expect(n.lastMarkFailure, isNull);
        // Nothing unread any more: nothing sent.
        expect(h.run(n.markAllRead), isTrue);
        expect(h.portal.count(_readAll), 2);
      });
    });

    test('all, before the list was ever loaded', () {
      withHarness((h) {
        final n = _signedIn(h);
        expect(h.run(n.markAllRead), isTrue);
        expect(h.portal.count(_readAll), 1);
        expect(n.unreadCount, 0);
      });
    });

    test('a list read while a mark is in flight keeps the mark', () {
      withHarness((h) {
        final n = _signedIn(h);
        h.run(n.load);
        final heldMark = Completer<http.Response>();
        h.portal.on(_readOne(3), (_) => heldMark.future);
        n.markRead(3);
        h.flush();
        // The portal has not applied it yet: its list still says unread.
        h.run(n.load);
        expect(n.entries.first.read, isTrue);
        // A list read that started before the confirmation and answers
        // after it.
        final heldList = Completer<http.Response>();
        h.portal.on(_list, (_) => heldList.future);
        n.load();
        h.flush();
        heldMark.complete(jsonResponse({'ok': true}));
        h.flush();
        heldList.complete(jsonResponse(_three()));
        h.flush();
        expect(n.entries.first.read, isTrue);
        // A list read started after the confirmation is taken as it is.
        h.portal.json(_list, _three());
        h.run(n.load);
        expect(n.entries.first.read, isFalse);
      });
    });

    test('the next account summary replaces the local count', () {
      withHarness((h) {
        final n = _signedIn(h);
        h.run(n.load);
        h.run(() => n.markRead(3));
        expect(n.unreadCount, 1);
        h.portal.json('GET /api/me', meJson(unread: 1));
        h.portal.json(_list, [
          _n(3, 'rd_traffic_out', read: true),
          _n(2, 'invoice_paid'),
          _n(1, 'order_delivered', read: true),
        ]);
        h.elapse(const Duration(seconds: 60));
        expect(n.unreadCount, 1);
        expect(n.entries.map((e) => e.read), [true, false, true]);
      });
    });
  });

  group('401 not_signed_in', () {
    for (final (name, setUp, call) in <(String, void Function(Harness),
        Future<Object?> Function(NotificationsController))>[
      (
        'on load',
        (h) => h.portal.on(_list, (_) => errorResponse(401, 'not_signed_in')),
        (n) => n.load()
      ),
      (
        'on mark one',
        (h) => h.portal
            .on(_readOne(3), (_) => errorResponse(401, 'not_signed_in')),
        (n) => n.markRead(3)
      ),
      (
        'on mark all',
        (h) => h.portal.on(_readAll, (_) => errorResponse(401, 'not_signed_in')),
        (n) => n.markAllRead()
      ),
    ]) {
      test('$name signs out and clears the list', () {
        withHarness((h) {
          final n = _signedIn(h);
          h.run(n.load);
          setUp(h);
          h.run(() => call(n));
          h.flush();
          expect(h.session.status, SessionStatus.signedOut);
          expect(h.session.signedOutReason, SignedOutReason.tokenRejected);
          expect(n.status, NotificationListStatus.idle);
          expect(n.entries, isEmpty);
          expect(n.unreadCount, isNull);
        });
      });
    }
  });

  test('sign-out clears the list; a late answer is dropped', () {
    withHarness((h) {
      final n = _signedIn(h);
      h.run(n.load);
      final held = Completer<http.Response>();
      h.portal.on(_list, (_) => held.future);
      n.load();
      h.flush();
      h.run(h.session.signOut);
      expect(n.entries, isEmpty);
      expect(n.status, NotificationListStatus.idle);
      expect(n.unreadCount, isNull);
      held.complete(jsonResponse(_three()));
      h.flush();
      expect(n.entries, isEmpty);
      h.run(n.load);
      expect(h.portal.count(_list), 2);
    });
  });

  test('toString holds no secret', () {
    withHarness((h) {
      final n = _signedIn(h);
      h.run(n.load);
      for (final t in [n.toString(), n.entries.toString()]) {
        for (final s in kSecretValues) {
          expect(t.contains(s), isFalse, reason: '$s in $t');
        }
      }
    });
  });
}
