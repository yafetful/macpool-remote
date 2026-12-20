import 'dart:async';
import 'dart:convert';

import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/state/state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../api/fixtures.dart';
import 'harness.dart';

const _orders = 'GET /api/orders';
const _id = 'efd93e24-3850-47be-aeb0-baf5ea68002c';
const _orderRoute = 'GET /api/orders/$_id';
const _switchRoute = 'POST /api/orders/$_id/rd-hub';

/// Signs in from a stored token and creates the machines controller.
MachinesController _signedIn(Harness h,
    {List<Map<String, dynamic>>? orders, bool active = true}) {
  h.portal.standard(orders: orders);
  h.run(h.storeToken);
  final m = h.machines(active: active);
  h.run(h.session.start);
  h.flush();
  return m;
}

void main() {
  group('refresh', () {
    test('reads orders, account and payment options together', () {
      withHarness((h) {
        final m = _signedIn(h, orders: [
          orderJson(),
          orderJson(id: 'a7e0b0a0-c016-499d-a84c-54d256cf4548', state: 'ended', access: null,
              rdHub: null),
          orderJson(id: 'd20493f3-15c8-48d1-a3ad-7cad58781992', state: 'pending_payment',
              access: null, rdHub: null),
          orderJson(id: 'd81115fd-d5a9-4715-a7d5-95489be5d742', state: 'queued', access: null,
              rdHub: null),
        ]);
        expect(h.portal.count(_orders), 1);
        expect(h.portal.count('GET /api/plans'), 1);
        // One /api/me for the token check, one with the list.
        expect(h.portal.count('GET /api/me'), 2);
        expect(m.status, MachineListStatus.ready);
        expect(m.isStale, isFalse);
        expect(m.lastFailure, isNull);
        expect(m.lastSuccessAt, Harness.t0);
        expect(m.entries, hasLength(4));
        expect(m.current.map((e) => e.id), [_id, 'd81115fd-d5a9-4715-a7d5-95489be5d742']);
        expect(m.history.map((e) => e.id), ['a7e0b0a0-c016-499d-a84c-54d256cf4548']);
        final e = m.entry(_id)!;
        expect(e.view, machineViewOf(e.order));
        expect(e.view.canConnect, isTrue);
        expect(m.paymentOptions!.orderingOpen, isTrue);
        expect(m.paymentMethodsForEntry(e), [PaymentMethod.card]);
      });
    });

    test('payment methods follow the payment options', () {
      withHarness((h) {
        final m = _signedIn(h);
        h.portal.json('GET /api/plans', plansJson(alipay: true));
        h.run(m.refresh);
        expect(m.paymentMethodsForEntry(m.entry(_id)!),
            [PaymentMethod.card, PaymentMethod.alipay]);
        h.portal.json('GET /api/plans', plansJson(open: false));
        h.run(m.refresh);
        expect(m.paymentMethodsForEntry(m.entry(_id)!), isEmpty);
      });
    });

    test('the account summary goes to the session', () {
      withHarness((h) {
        final m = _signedIn(h);
        h.portal.json('GET /api/me', meJson(unread: 7));
        h.run(m.refresh);
        expect(h.session.account!.unread, 7);
      });
    });

    test('every 60 seconds while active, at once on refresh and on return',
        () {
      withHarness((h) {
        final m = _signedIn(h);
        expect(h.portal.count(_orders), 1);
        h.elapse(const Duration(seconds: 59));
        expect(h.portal.count(_orders), 1);
        h.elapse(const Duration(seconds: 1));
        expect(h.portal.count(_orders), 2);
        h.elapse(const Duration(seconds: 60));
        expect(h.portal.count(_orders), 3);

        h.run(m.refresh);
        expect(h.portal.count(_orders), 4);
        // The interval restarts after a manual refresh.
        h.elapse(const Duration(seconds: 59));
        expect(h.portal.count(_orders), 4);
        h.elapse(const Duration(seconds: 1));
        expect(h.portal.count(_orders), 5);

        m.setActive(false);
        h.elapse(const Duration(minutes: 10));
        expect(h.portal.count(_orders), 5);

        m.setActive(true);
        h.flush();
        expect(h.portal.count(_orders), 6);
        h.elapse(const Duration(seconds: 60));
        expect(h.portal.count(_orders), 7);
      });
    });

    test('not active at start: no reads until active', () {
      withHarness((h) {
        final m = _signedIn(h, active: false);
        expect(h.portal.count(_orders), 0);
        h.elapse(const Duration(minutes: 5));
        expect(h.portal.count(_orders), 0);
        m.setActive(true);
        h.flush();
        expect(h.portal.count(_orders), 1);
      });
    });

    test('refresh joins one in flight', () {
      withHarness((h) {
        final m = _signedIn(h);
        final answer = Completer<http.Response>();
        h.portal.on(_orders, (_) => answer.future);
        m.refresh();
        m.refresh();
        h.flush();
        expect(m.refreshing, isTrue);
        expect(h.portal.count(_orders), 2);
        answer.complete(jsonResponse([orderJson()]));
        h.flush();
        expect(m.refreshing, isFalse);
      });
    });

    test('loads after a sign-in in the browser; idle while signed out', () {
      withHarness((h) {
        h.portal.standard();
        final m = h.machines();
        h.run(h.session.start);
        expect(m.status, MachineListStatus.idle);
        expect(h.portal.count(_orders), 0);
        h.portal.json(kTokenPath, approvedJson());
        h.run(h.session.startSignIn);
        h.elapse(const Duration(seconds: 2));
        expect(h.session.status, SessionStatus.signedIn);
        expect(h.portal.count(_orders), 1);
        expect(m.status, MachineListStatus.ready);
        expect(m.entry(_id)!.view.canConnect, isTrue);
        h.run(h.session.signOut);
        expect(m.status, MachineListStatus.idle);
        expect(m.entries, isEmpty);
      });
    });

    test('waits for the token check before the first read', () {
      withHarness((h) {
        h.portal.standard();
        final me = Completer<http.Response>();
        h.portal.on('GET /api/me', (_) => me.future);
        h.run(h.storeToken);
        final m = h.machines();
        h.session.start();
        h.flush();
        expect(h.session.verifying, isTrue);
        expect(m.status, MachineListStatus.loading);
        expect(h.portal.count(_orders), 0);
        me.complete(jsonResponse(meJson()));
        h.flush();
        expect(h.portal.count(_orders), 1);
      });
    });
  });

  group('failures', () {
    test('first load fails with nothing cached: failed, retries with backoff',
        () {
      withHarness((h) {
        h.portal.standard();
        h.portal.on(_orders, networkDown);
        h.run(h.storeToken);
        final m = h.machines();
        h.run(h.session.start);
        h.flush();
        expect(m.status, MachineListStatus.failed);
        expect(m.entries, isEmpty);
        expect(m.lastFailure!.kind, ApiFailureKind.network);
        expect(h.session.status, SessionStatus.signedIn);

        // Retries after 5, 10, 20, 40, then every 60 seconds.
        final times = <int>[];
        for (var s = 1; s <= 300; s++) {
          final before = h.portal.count(_orders);
          h.elapse(const Duration(seconds: 1));
          if (h.portal.count(_orders) > before) times.add(s);
        }
        expect(times, [5, 15, 35, 75, 135, 195, 255]);
        expect(m.consecutiveFailures, 8);

        h.portal.json(_orders, [orderJson()]);
        h.elapse(const Duration(seconds: 60));
        expect(m.status, MachineListStatus.ready);
        expect(m.isStale, isFalse);
        expect(m.consecutiveFailures, 0);
      });
    });

    test('retryDelay', () {
      expect(MachinesController.retryDelay(1), const Duration(seconds: 5));
      expect(MachinesController.retryDelay(2), const Duration(seconds: 10));
      expect(MachinesController.retryDelay(4), const Duration(seconds: 40));
      expect(MachinesController.retryDelay(5), kOrdersPollInterval);
      expect(MachinesController.retryDelay(500), kOrdersPollInterval);
      expect(MachinesController.retryDelay(1, const Duration(seconds: 30)),
          const Duration(seconds: 30));
      expect(MachinesController.retryDelay(1, const Duration(seconds: 1)),
          const Duration(seconds: 5));
    });

    for (final (name, responder, kind) in <(String, Responder, ApiFailureKind)>[
      ('network', networkDown, ApiFailureKind.network),
      ('503 without a code', gatewayDown, ApiFailureKind.serviceUnavailable),
      ('500', (_) => http.Response('', 500), ApiFailureKind.unexpected),
    ]) {
      test('$name after a good list: list kept, stale, not signed out', () {
        withHarness((h) {
          final m = _signedIn(h);
          final before = m.entries;
          h.elapse(const Duration(seconds: 10));
          h.portal.allDown();
          h.portal.on(_orders, responder);
          h.portal.on('GET /api/me', responder);
          h.portal.on('GET /api/plans', responder);
          h.elapse(const Duration(seconds: 50));
          expect(m.status, MachineListStatus.ready);
          expect(m.entries.map((e) => e.id), before.map((e) => e.id));
          expect(m.entry(_id)!.order.usableAccess!.remotePassword,
              'fake-remote-password');
          expect(m.isStale, isTrue);
          expect(m.lastSuccessAt, Harness.t0);
          expect(m.lastFailure!.kind, kind);
          expect(m.paymentOptions, isNotNull);
          expect(h.session.status, SessionStatus.signedIn);
          expect(h.session.offline, isTrue);
          expect(h.session.account, isNotNull);
          expect(h.run(() => h.secrets.read(StorageKeys.token)), 'fake-token');
          expect(h.run(() => h.cache.read(StorageKeys.machines)), isNotNull);

          // Keeps failing for minutes: still the same list.
          h.elapse(const Duration(minutes: 10));
          expect(m.entries, hasLength(1));
          expect(m.isStale, isTrue);

          h.portal.standard();
          h.elapse(const Duration(seconds: 60));
          expect(m.isStale, isFalse);
          expect(m.lastFailure, isNull);
          expect(h.session.offline, isFalse);
        });
      });
    }

    test('429 waits at least retry_after', () {
      withHarness((h) {
        final m = _signedIn(h);
        h.portal.on(
            _orders, (_) => errorResponse(429, 'too_many_requests', retryAfter: 45));
        h.run(m.refresh);
        final n = h.portal.count(_orders);
        h.elapse(const Duration(seconds: 44));
        expect(h.portal.count(_orders), n);
        h.elapse(const Duration(seconds: 1));
        expect(h.portal.count(_orders), n + 1);
      });
    });

    for (final route in [_orders, 'GET /api/me']) {
      test('401 from $route signs the session out and clears the list', () {
        withHarness((h) {
          final m = _signedIn(h);
          h.portal.on(route, (_) => errorResponse(401, 'not_signed_in'));
          h.run(m.refresh);
          expect(h.session.status, SessionStatus.signedOut);
          expect(h.session.signedOutReason, SignedOutReason.tokenRejected);
          expect(m.status, MachineListStatus.idle);
          expect(m.entries, isEmpty);
          expect(m.paymentOptions, isNull);
          expect(h.run(() => h.cache.read(StorageKeys.machines)), isNull);
          expect(h.run(() => h.secrets.read(StorageKeys.machineAccess)), isNull);
          expect(h.run(() => h.secrets.read(StorageKeys.token)), isNull);
          final n = h.portal.count(_orders);
          h.elapse(const Duration(minutes: 5));
          expect(h.portal.count(_orders), n);
        });
      });
    }

    test('a list arriving after sign-out is dropped', () {
      withHarness((h) {
        final m = _signedIn(h);
        final answer = Completer<http.Response>();
        h.portal.on(_orders, (_) => answer.future);
        m.refresh();
        h.flush();
        h.run(h.session.signOut);
        answer.complete(jsonResponse([orderJson()]));
        h.flush();
        expect(m.entries, isEmpty);
        expect(m.status, MachineListStatus.idle);
        expect(h.run(() => h.cache.read(StorageKeys.machines)), isNull);
        expect(h.run(() => h.secrets.read(StorageKeys.machineAccess)), isNull);
      });
    });
  });

  group('cache', () {
    test('the cache store holds no secret; the secret store holds access', () {
      withHarness((h) {
        _signedIn(h);
        final cached = h.cache as InMemoryCacheStore;
        final all = cached.values.values.join('\n');
        expect(all, contains(_id));
        for (final s in kSecretValues) {
          expect(all.contains(s), isFalse, reason: s);
        }
        final access = h.run(() => h.secrets.read(StorageKeys.machineAccess))!;
        expect(access, contains('fake-remote-password'));
        expect(access, contains('RD-TEST-0001'));
      });
    });

    test('next start with the portal unreachable shows the cached list, stale',
        () {
      final secrets = InMemorySecretStore();
      final cache = InMemoryCacheStore();
      withHarness((h) {
        _signedIn(h, orders: [
          orderJson(),
          orderJson(id: 'a7e0b0a0-c016-499d-a84c-54d256cf4548', state: 'queued', access: null,
              rdHub: null),
        ]);
      }, secrets: secrets, cache: cache);

      withHarness((h) {
        h.elapse(const Duration(hours: 1));
        h.portal.allDown();
        final m = h.machines();
        h.run(h.session.start);
        h.flush();
        expect(h.session.status, SessionStatus.signedIn);
        expect(h.session.offline, isTrue);
        expect(h.session.account!.email, 'c@example.com');
        expect(m.status, MachineListStatus.ready);
        expect(m.isStale, isTrue);
        expect(m.lastSuccessAt, Harness.t0);
        expect(m.lastFailure!.kind, ApiFailureKind.network);
        expect(m.entries.map((e) => e.id), [_id, 'a7e0b0a0-c016-499d-a84c-54d256cf4548']);
        final e = m.entry(_id)!;
        final fresh = Order.fromJson(orderJson());
        expect(e.view, machineViewOf(fresh));
        expect(e.order.usableAccess!.remotePassword, 'fake-remote-password');
        expect(e.order.usableAccess!.rustdeskId, 'RD-TEST-0001');
        expect(e.order.usableAccess!.password, 'fake-mac-password');
        expect(e.order.rdHub!.traffic!.usedBytes,
            fresh.rdHub!.traffic!.usedBytes);
        expect(e.order.planName.en, 'Test plan');
        expect(e.order.expiresAt, fresh.expiresAt);
        expect(e.order.presence!.state, PresenceState.online);
        expect(e.order.rdHub!.packs.map((p) => p.gb), [50, 100]);
      }, secrets: secrets, cache: cache);
    });

    test('cached list shown at start even before the token check answers', () {
      final secrets = InMemorySecretStore();
      final cache = InMemoryCacheStore();
      withHarness((h) {
        _signedIn(h);
      }, secrets: secrets, cache: cache);
      withHarness((h) {
        h.portal.standard();
        h.portal.on('GET /api/me', (_) => Completer<http.Response>().future);
        final m = h.machines();
        h.session.start();
        h.flush();
        expect(h.session.verifying, isTrue);
        expect(m.status, MachineListStatus.ready);
        expect(m.isStale, isTrue);
        expect(m.entry(_id)!.view.canConnect, isTrue);
      }, secrets: secrets, cache: cache);
    });

    test('on hold: access never stored, never exposed from cache', () {
      final secrets = InMemorySecretStore();
      final cache = InMemoryCacheStore();
      withHarness((h) {
        final m = _signedIn(h, orders: [
          orderJson(onHold: true, holdReason: 'machine_unenrolled'),
        ]);
        expect(m.entry(_id)!.order.usableAccess, isNull);
        expect(m.entry(_id)!.view.status, MachineStatus.onHold);
        expect(h.run(() => h.secrets.read(StorageKeys.machineAccess)), isNull);
        // Even if the secret store held details for it (from before the
        // hold), the cached order does not expose them.
        h.run(() => h.secrets.write(
            StorageKeys.machineAccess,
            jsonEncode({
              'version': 1,
              'access': {_id: accessJson()},
            })));
      }, secrets: secrets, cache: cache);

      withHarness((h) {
        h.portal.allDown();
        final m = h.machines();
        h.run(h.session.start);
        h.flush();
        final e = m.entry(_id)!;
        expect(e.order.onHold, isTrue);
        expect(e.order.holdReason, HoldReason.machineUnenrolled);
        expect(e.order.usableAccess, isNull);
        expect(e.view.status, MachineStatus.onHold);
        expect(e.view.otherTools, OtherTools.none);
      }, secrets: secrets, cache: cache);
    });

    test('access removed when the order loses it (reconfiguring)', () {
      withHarness((h) {
        final m = _signedIn(h);
        expect(h.run(() => h.secrets.read(StorageKeys.machineAccess)), isNotNull);
        h.portal.json(_orders, [orderJson(reconfiguring: true, access: null)]);
        h.run(m.refresh);
        expect(m.entry(_id)!.view.status, MachineStatus.reconfiguring);
        expect(h.run(() => h.secrets.read(StorageKeys.machineAccess)), isNull);
      });
    });

    test('moving: access not stored', () {
      withHarness((h) {
        _signedIn(h, orders: [orderJson(moving: true)]);
        expect(h.run(() => h.secrets.read(StorageKeys.machineAccess)), isNull);
      });
    });

    test('a corrupt cache is ignored', () {
      final cache = InMemoryCacheStore();
      withHarness((h) {
        h.portal.allDown();
        h.run(h.storeToken);
        cache.values[StorageKeys.machines] = '{not json';
        cache.values[StorageKeys.account] = '[]';
        final m = h.machines();
        h.run(h.session.start);
        h.flush();
        expect(h.session.status, SessionStatus.signedIn);
        expect(h.session.account, isNull);
        expect(m.status, MachineListStatus.failed);
      }, cache: cache);
    });

    test('unknown enum values survive the cache as "other"', () {
      final secrets = InMemorySecretStore();
      final cache = InMemoryCacheStore();
      withHarness((h) {
        _signedIn(h, orders: [
          orderJson(state: 'some_new_state', access: null, rdHub: null),
          orderJson(
              id: 'a7e0b0a0-c016-499d-a84c-54d256cf4548',
              rdHub: rdHubJson(refusal: 'some_new_refusal')),
        ]);
      }, secrets: secrets, cache: cache);
      withHarness((h) {
        h.portal.allDown();
        final m = h.machines();
        h.run(h.session.start);
        h.flush();
        expect(m.entry(_id)!.order.state, OrderState.other);
        expect(m.entry(_id)!.view.status, MachineStatus.unknownState);
        expect(m.entry('a7e0b0a0-c016-499d-a84c-54d256cf4548')!.order.rdHub!.refusal,
            RdHubRefusal.other);
        expect(m.entry('a7e0b0a0-c016-499d-a84c-54d256cf4548')!.view.toggleEnabled, isFalse);
      }, secrets: secrets, cache: cache);
    });

    test('packs_on_sale and the pending payment fields survive the cache', () {
      Order roundTrip(Map<String, dynamic> json) =>
          Order.fromJson(jsonDecode(jsonEncode(
              orderToCacheJson(Order.fromJson(json)))));
      final o = roundTrip(orderJson(
        rdHub: rdHubJson(
            on: false, packs: [], packsOnSale: [{'gb': 50, 'cents': 590}]),
        pendingPayment: {
          'id': 'pay-test-1',
          'url': null,
          'purpose': 'rd_traffic',
          'amount_cents': 590,
          'currency': 'USD',
          'rd_bytes': 50000000000,
          'method': 'alipay',
          'charge_amount_cents': 4248,
          'charge_currency': 'CNY',
        },
      ));
      expect(o.rdHub!.packsOnSale!.map((p) => (p.gb, p.cents)), [(50, 590)]);
      expect(o.pendingPayment!.method, PaymentMethod.alipay);
      expect(o.pendingPayment!.chargeAmountCents, 4248);
      expect(o.pendingPayment!.chargeCurrency, 'CNY');

      // Absent fields stay absent.
      final old = roundTrip(orderJson(pendingPayment: {
        'id': 'pay-test-1',
        'url': null,
        'purpose': 'rd_traffic',
        'amount_cents': 590,
        'currency': 'USD',
        'rd_bytes': 50000000000,
      }));
      expect(old.rdHub!.packsOnSale, isNull);
      expect(old.pendingPayment!.method, isNull);
    });
  });

  group('acceleration', () {
    List<Map<String, dynamic>> offOrder() =>
        [orderJson(rdHub: rdHubJson(on: false))];

    test('switch on, poll every 5 s until settled', () {
      withHarness((h) {
        final m = _signedIn(h, orders: offOrder());
        expect(m.entry(_id)!.view.status, MachineStatus.accelerationOff);
        h.portal.json(_switchRoute, {'order_id': _id, 'on': true}, 202);
        h.portal.json(
            _orderRoute, orderJson(rdHub: rdHubJson(on: true, settled: false)));
        AccelerationResult? result;
        m.setAcceleration(_id, true).then((r) => result = r);
        expect(m.acceleration(_id)!.phase, AccelerationPhase.requesting);
        h.flush();
        expect(jsonDecode(h.portal.of(_switchRoute).single.body), {'on': true});
        final p = m.acceleration(_id)!;
        expect(p.phase, AccelerationPhase.waiting);
        expect(p.targetOn, isTrue);
        expect(p.deadline, h.now().add(kRdHubSettleTimeout));
        expect(h.portal.count(_orderRoute), 0);

        h.elapse(const Duration(seconds: 5));
        expect(h.portal.count(_orderRoute), 1);
        expect(m.entry(_id)!.view.status, MachineStatus.switchingOn);
        h.elapse(const Duration(seconds: 5));
        expect(h.portal.count(_orderRoute), 2);
        expect(result, isNull);

        h.portal.json(_orderRoute, orderJson());
        h.elapse(const Duration(seconds: 5));
        expect(result!.outcome, AccelerationOutcome.settled);
        expect(m.acceleration(_id)!.phase, AccelerationPhase.settled);
        expect(m.entry(_id)!.view.status, MachineStatus.canConnect);
        h.elapse(const Duration(seconds: 30));
        expect(h.portal.count(_orderRoute), 3);

        m.dismissAcceleration(_id);
        expect(m.acceleration(_id), isNull);
      });
    });

    test('switch off', () {
      withHarness((h) {
        final m = _signedIn(h);
        h.portal.json(_switchRoute, {'order_id': _id, 'on': false}, 202);
        h.portal.json(_orderRoute, orderJson(rdHub: rdHubJson(on: false)));
        AccelerationResult? result;
        m.setAcceleration(_id, false).then((r) => result = r);
        h.elapse(const Duration(seconds: 5));
        expect(jsonDecode(h.portal.of(_switchRoute).single.body), {'on': false});
        expect(result!.outcome, AccelerationOutcome.settled);
        expect(m.entry(_id)!.view.status, MachineStatus.accelerationOff);
      });
    });

    test('switch off: not finished until settled for the new position', () {
      withHarness((h) {
        final m = _signedIn(h);
        h.portal.json(_switchRoute, {'order_id': _id, 'on': false}, 202);
        // Right after the 202 the order has the new `on`, not yet settled.
        h.portal.json(_orderRoute,
            orderJson(rdHub: rdHubJson(on: false, settled: false)));
        AccelerationResult? result;
        m.setAcceleration(_id, false).then((r) => result = r);
        h.elapse(const Duration(seconds: 5));
        expect(result, isNull);
        expect(m.acceleration(_id)!.phase, AccelerationPhase.waiting);
        expect(m.entry(_id)!.view.status, MachineStatus.switchingOff);
        h.elapse(const Duration(seconds: 5));
        expect(result, isNull);

        h.portal.json(_orderRoute, orderJson(rdHub: rdHubJson(on: false)));
        h.elapse(const Duration(seconds: 5));
        expect(result!.outcome, AccelerationOutcome.settled);
        expect(m.acceleration(_id)!.phase, AccelerationPhase.settled);
        expect(h.portal.count(_orderRoute), 3);
      });
    });

    test('settled at the first read: finished at once', () {
      withHarness((h) {
        // The Mac was still on the relay (switched off and on again before
        // it moved away): the first read is already settled.
        final m = _signedIn(h, orders: offOrder());
        h.portal.json(_switchRoute, {'order_id': _id, 'on': true}, 202);
        h.portal.json(_orderRoute, orderJson());
        AccelerationResult? result;
        m.setAcceleration(_id, true).then((r) => result = r);
        h.elapse(const Duration(seconds: 5));
        expect(result!.outcome, AccelerationOutcome.settled);
        expect(h.portal.count(_orderRoute), 1);
        expect(m.entry(_id)!.view.status, MachineStatus.canConnect);
      });
    });

    test('on flipped back elsewhere while waiting: not a success', () {
      withHarness((h) {
        final m = _signedIn(h, orders: offOrder());
        h.portal.json(_switchRoute, {'order_id': _id, 'on': true}, 202);
        h.portal.json(
            _orderRoute, orderJson(rdHub: rdHubJson(on: true, settled: false)));
        AccelerationResult? result;
        m.setAcceleration(_id, true).then((r) => result = r);
        h.elapse(const Duration(seconds: 5));
        expect(m.acceleration(_id)!.phase, AccelerationPhase.waiting);

        // Support switched it off again; settled for that position.
        h.portal.json(_orderRoute, orderJson(rdHub: rdHubJson(on: false)));
        h.elapse(const Duration(seconds: 5));
        expect(result!.outcome, AccelerationOutcome.changedElsewhere);
        final p = m.acceleration(_id)!;
        expect(p.phase, AccelerationPhase.changedElsewhere);
        expect(p.inProgress, isFalse);
        expect(p.targetOn, isTrue);
        // The order as read is shown.
        expect(m.entry(_id)!.order.rdHub!.on, isFalse);
        expect(m.entry(_id)!.view.status, MachineStatus.accelerationOff);
        // Waiting has stopped.
        h.elapse(const Duration(minutes: 1));
        expect(h.portal.count(_orderRoute), 2);

        m.dismissAcceleration(_id);
        expect(m.acceleration(_id), isNull);
      });
    });

    test('on different at the first read, even if not settled', () {
      withHarness((h) {
        final m = _signedIn(h);
        h.portal.json(_switchRoute, {'order_id': _id, 'on': false}, 202);
        h.portal.json(
            _orderRoute, orderJson(rdHub: rdHubJson(on: true, settled: false)));
        AccelerationResult? result;
        m.setAcceleration(_id, false).then((r) => result = r);
        h.elapse(const Duration(seconds: 5));
        expect(result!.outcome, AccelerationOutcome.changedElsewhere);
        expect(m.entry(_id)!.view.status, MachineStatus.switchingOn);
        // A new switch may be started afterwards.
        h.portal.json(_orderRoute, orderJson(rdHub: rdHubJson(on: false)));
        AccelerationResult? again;
        m.setAcceleration(_id, false).then((r) => again = r);
        h.elapse(const Duration(seconds: 5));
        expect(again!.outcome, AccelerationOutcome.settled);
      });
    });

    test('times out after 10 minutes', () {
      withHarness((h) {
        final m = _signedIn(h, orders: offOrder());
        h.portal.json(_switchRoute, {'order_id': _id, 'on': true}, 202);
        h.portal.json(
            _orderRoute, orderJson(rdHub: rdHubJson(on: true, settled: false)));
        AccelerationResult? result;
        m.setAcceleration(_id, true).then((r) => result = r);
        h.elapse(const Duration(minutes: 9, seconds: 59));
        expect(result, isNull);
        expect(m.acceleration(_id)!.phase, AccelerationPhase.waiting);
        h.elapse(const Duration(seconds: 1));
        expect(result!.outcome, AccelerationOutcome.timedOut);
        expect(m.acceleration(_id)!.phase, AccelerationPhase.timedOut);
        final n = h.portal.count(_orderRoute);
        expect(n, inInclusiveRange(119, 120));
        h.elapse(const Duration(minutes: 1));
        expect(h.portal.count(_orderRoute), n);
      });
    });

    test('poll failures do not end the wait', () {
      withHarness((h) {
        final m = _signedIn(h, orders: offOrder());
        h.portal.json(_switchRoute, {'order_id': _id, 'on': true}, 202);
        h.portal.on(_orderRoute, networkDown);
        AccelerationResult? result;
        m.setAcceleration(_id, true).then((r) => result = r);
        h.elapse(const Duration(seconds: 5));
        expect(m.acceleration(_id)!.phase, AccelerationPhase.waiting);
        expect(m.acceleration(_id)!.lastPollError!.kind, ApiFailureKind.network);
        h.portal.on(_orderRoute, gatewayDown);
        h.elapse(const Duration(seconds: 5));
        expect(m.acceleration(_id)!.lastPollError!.kind,
            ApiFailureKind.serviceUnavailable);
        h.portal.json(_orderRoute, orderJson());
        h.elapse(const Duration(seconds: 5));
        expect(result!.outcome, AccelerationOutcome.settled);
        expect(m.acceleration(_id)!.lastPollError, isNull);
        expect(h.session.status, SessionStatus.signedIn);
      });
    });

    test('a second switch while one is in progress is refused', () {
      withHarness((h) {
        final m = _signedIn(h, orders: offOrder());
        h.portal.json(_switchRoute, {'order_id': _id, 'on': true}, 202);
        h.portal.json(
            _orderRoute, orderJson(rdHub: rdHubJson(on: true, settled: false)));
        m.setAcceleration(_id, true);
        h.flush();
        expect(h.run(() => m.setAcceleration(_id, false)).outcome,
            AccelerationOutcome.busy);
        expect(h.portal.count(_switchRoute), 1);
      });
    });

    for (final (status, code, error) in <(int, String, AccelerationError)>[
      (409, 'rd_hub_already_on', AccelerationError.alreadyOn),
      (409, 'rd_hub_not_on', AccelerationError.notOn),
      (409, 'rd_hub_unavailable', AccelerationError.unavailable),
      (409, 'machine_not_in_service', AccelerationError.machineNotInService),
      (409, 'order_on_hold', AccelerationError.orderOnHold),
      (409, 'order_ending', AccelerationError.orderEnding),
      (409, 'order_moving', AccelerationError.orderMoving),
      (403, 'account_suspended', AccelerationError.accountSuspended),
      (404, 'no_such_order', AccelerationError.noSuchOrder),
      (409, 'brand_new_code', AccelerationError.otherCode),
    ]) {
      test('$status $code -> ${error.name}; list read again', () {
        withHarness((h) {
          final m = _signedIn(h, orders: offOrder());
          h.portal.on(_switchRoute, (_) => errorResponse(status, code));
          final before = h.portal.count(_orders);
          final r = h.run(() => m.setAcceleration(_id, true));
          expect(r.outcome, AccelerationOutcome.failed);
          expect(r.error, error);
          expect(r.exception!.statusCode, status);
          final p = m.acceleration(_id)!;
          expect(p.phase, AccelerationPhase.failed);
          expect(p.error, error);
          h.flush();
          expect(h.portal.count(_orders), before + 1);
          expect(h.portal.count(_orderRoute), 0);
          expect(h.session.status, SessionStatus.signedIn);
        });
      });
    }

    for (final (name, responder, error) in <(String, Responder, AccelerationError)>[
      ('network', networkDown, AccelerationError.network),
      ('503', gatewayDown, AccelerationError.serviceUnavailable),
      ('500', (_) => http.Response('', 500), AccelerationError.unexpected),
    ]) {
      test('$name on the switch -> ${error.name}', () {
        withHarness((h) {
          final m = _signedIn(h, orders: offOrder());
          h.portal.on(_switchRoute, responder);
          final r = h.run(() => m.setAcceleration(_id, true));
          expect(r.outcome, AccelerationOutcome.failed);
          expect(r.error, error);
          expect(m.acceleration(_id)!.error, error);
          expect(h.session.status, SessionStatus.signedIn);
          // A new attempt is possible after a failure.
          h.portal.json(_switchRoute, {'order_id': _id, 'on': true}, 202);
          h.portal.json(_orderRoute, orderJson());
          AccelerationResult? again;
          m.setAcceleration(_id, true).then((r) => again = r);
          h.elapse(const Duration(seconds: 5));
          expect(again!.outcome, AccelerationOutcome.settled);
        });
      });
    }

    test('401 on the switch signs out', () {
      withHarness((h) {
        final m = _signedIn(h, orders: offOrder());
        h.portal.on(_switchRoute, (_) => errorResponse(401, 'not_signed_in'));
        final r = h.run(() => m.setAcceleration(_id, true));
        expect(r.error, AccelerationError.signedOut);
        expect(h.session.status, SessionStatus.signedOut);
        expect(m.acceleration(_id), isNull);
      });
    });

    test('401 while polling signs out and stops', () {
      withHarness((h) {
        final m = _signedIn(h, orders: offOrder());
        h.portal.json(_switchRoute, {'order_id': _id, 'on': true}, 202);
        h.portal.on(_orderRoute, (_) => errorResponse(401, 'not_signed_in'));
        AccelerationResult? result;
        m.setAcceleration(_id, true).then((r) => result = r);
        h.elapse(const Duration(seconds: 5));
        expect(result!.error, AccelerationError.signedOut);
        expect(h.session.status, SessionStatus.signedOut);
        h.elapse(const Duration(minutes: 1));
        expect(h.portal.count(_orderRoute), 1);
      });
    });

    test('404 while polling ends the wait', () {
      withHarness((h) {
        final m = _signedIn(h, orders: offOrder());
        h.portal.json(_switchRoute, {'order_id': _id, 'on': true}, 202);
        h.portal.on(_orderRoute, (_) => errorResponse(404, 'no_such_order'));
        AccelerationResult? result;
        m.setAcceleration(_id, true).then((r) => result = r);
        h.elapse(const Duration(seconds: 5));
        expect(result!.outcome, AccelerationOutcome.failed);
        expect(result!.error, AccelerationError.noSuchOrder);
      });
    });

    test('sign-out while waiting cancels', () {
      withHarness((h) {
        final m = _signedIn(h, orders: offOrder());
        h.portal.json(_switchRoute, {'order_id': _id, 'on': true}, 202);
        h.portal.json(
            _orderRoute, orderJson(rdHub: rdHubJson(on: true, settled: false)));
        AccelerationResult? result;
        m.setAcceleration(_id, true).then((r) => result = r);
        h.elapse(const Duration(seconds: 5));
        h.run(h.session.signOut);
        expect(result!.outcome, AccelerationOutcome.cancelled);
        expect(m.acceleration(_id), isNull);
        final n = h.portal.count(_orderRoute);
        h.elapse(const Duration(minutes: 1));
        expect(h.portal.count(_orderRoute), n);
      });
    });

    test('keeps waiting while the window is in the background', () {
      withHarness((h) {
        final m = _signedIn(h, orders: offOrder());
        h.portal.json(_switchRoute, {'order_id': _id, 'on': true}, 202);
        h.portal.json(
            _orderRoute, orderJson(rdHub: rdHubJson(on: true, settled: false)));
        m.setAcceleration(_id, true);
        h.flush();
        m.setActive(false);
        h.elapse(const Duration(seconds: 15));
        expect(h.portal.count(_orderRoute), 3);
      });
    });
  });

  test('accelerationErrorOf maps kinds without a code', () {
    expect(
        accelerationErrorOf(
            const MacPoolApiException(kind: ApiFailureKind.signedOut)),
        AccelerationError.signedOut);
    expect(
        accelerationErrorOf(
            const MacPoolApiException(kind: ApiFailureKind.network)),
        AccelerationError.network);
    expect(
        accelerationErrorOf(const MacPoolApiException(
            kind: ApiFailureKind.rejected,
            code: ApiErrorCode.tooManyRequests)),
        AccelerationError.otherCode);
  });

  test('toString of the controller and entries holds no secret', () {
    withHarness((h) {
      final m = _signedIn(h);
      final texts = [
        m.toString(),
        m.entries.toString(),
        h.storage.toString(),
        h.cache.toString(),
        h.secrets.toString(),
      ];
      for (final t in texts) {
        for (final s in kSecretValues) {
          expect(t.contains(s), isFalse, reason: '$s in $t');
        }
      }
    });
  });
}
