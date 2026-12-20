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
const _create = 'POST /api/orders/$_id/rd-traffic';
const _pay1 = 'GET /api/payments/pay-test-1';
const _pay2 = 'GET /api/payments/pay-test-2';

String _checkout(String id) => 'https://checkout.example.com/$id';

Map<String, dynamic> _created({
  String id = 'pay-test-1',
  String method = 'card',
  int cents = 590,
  int? charge,
}) =>
    {
      'order_id': _id,
      'payment': {
        'id': id,
        'state': 'pending',
        'amount_cents': cents,
        'currency': 'USD',
        'method': method,
        'charge_amount_cents': charge,
        'charge_currency': charge == null ? null : 'CNY',
        'url': _checkout(id),
      },
    };

Map<String, dynamic> _payment({
  String id = 'pay-test-1',
  String state = 'pending',
  String method = 'card',
  int? charge,
}) =>
    paymentJson(state: state)
      ..['id'] = id
      ..['method'] = method
      ..['charge_amount_cents'] = charge
      ..['charge_currency'] = charge == null ? null : 'CNY'
      ..['url'] = state == 'pending' ? _checkout(id) : null
      ..['confirmed_at'] = state == 'confirmed' ? '2026-12-19T08:31:00Z' : null;

/// Without [extra], as an older portal sent it (the first six fields).
Map<String, dynamic> _pending(
        {String purpose = 'rd_traffic',
        Map<String, dynamic> extra = const {}}) =>
    {
      'id': 'pay-test-1',
      'url': _checkout('pay-test-1'),
      'purpose': purpose,
      'amount_cents': 590,
      'currency': 'USD',
      'rd_bytes': 50000000000,
      ...extra,
    };

Map<String, dynamic> _exhausted({Object? pendingPayment}) => orderJson(
      rdHub: rdHubJson(
          traffic: trafficJson(used: 100000000000, exhausted: true)),
      pendingPayment: pendingPayment,
    );

TrafficPurchaseController _signedIn(Harness h,
    {List<Map<String, dynamic>>? orders, bool alipay = false}) {
  h.portal.standard(orders: orders);
  h.portal.json('GET /api/plans', plansJson(alipay: alipay));
  h.run(h.storeToken);
  final p = h.purchases();
  h.run(h.session.start);
  h.flush();
  return p;
}

void main() {
  group('offer', () {
    test('packs and card for an accelerated machine', () {
      withHarness((h) {
        final c = _signedIn(h);
        final o = c.offerFor(_id);
        expect(o.canBuy, isTrue);
        expect(o.block, isNull);
        expect(o.currency, 'USD');
        expect(o.methods, [PaymentMethod.card]);
        expect(o.packs.map((p) => (p.gb, p.cents, p.currency)),
            [(50, 590, 'USD'), (100, 1190, 'USD')]);
        expect(o.packs.every((p) => p.alipayEstimateCents == null), isTrue);
        // Traffic not used up: not pushed to the top of the card.
        expect(o.recommended, isFalse);
        expect(o.pack(50)!.cents, 590);
        expect(o.pack(75), isNull);
      });
    });

    test('Alipay with estimated amounts in integer minor units', () {
      withHarness((h) {
        final c = _signedIn(h, orders: [_exhausted()], alipay: true);
        final o = c.offerFor(_id);
        expect(o.methods, [PaymentMethod.card, PaymentMethod.alipay]);
        expect(o.recommended, isTrue);
        // 590 * 7200 / 1000 and 1190 * 7200 / 1000.
        expect(o.packs.map((p) => (p.alipayEstimateCents, p.alipayCurrency)),
            [(4248, 'CNY'), (8568, 'CNY')]);
      });
    });

    for (final (name, order, block) in <(String, Map<String, dynamic>,
        PackOfferBlock)>[
      (
        'queued',
        orderJson(state: 'queued', access: null, rdHub: null),
        PackOfferBlock.notAMachine
      ),
      ('moving', orderJson(moving: true), PackOfferBlock.orderMoving),
      ('on hold', orderJson(onHold: true), PackOfferBlock.orderOnHold),
      ('no rd_hub', orderJson(rdHub: null), PackOfferBlock.noAcceleration),
      (
        'rd_hub not available',
        orderJson(rdHub: rdHubJson(available: false, on: false)),
        PackOfferBlock.noAcceleration
      ),
      (
        'acceleration off',
        orderJson(rdHub: rdHubJson(on: false, packs: [])),
        PackOfferBlock.accelerationOff
      ),
      (
        'no packs',
        orderJson(rdHub: rdHubJson(packs: [])),
        PackOfferBlock.noPacks
      ),
      (
        'grace without packs',
        orderJson(state: 'grace', rdHub: rdHubJson(packs: [])),
        PackOfferBlock.inGrace
      ),
    ]) {
      test('blocked: $name -> ${block.name}', () {
        withHarness((h) {
          final c = _signedIn(h, orders: [order]);
          final o = c.offerFor(_id);
          expect(o.canBuy, isFalse);
          expect(o.block, block);
          expect(o.packs, isEmpty);
          expect(o.methods, isEmpty);
        });
      });
    }

    test('blocked: unknown order, payments closed, options never read', () {
      withHarness((h) {
        final c = _signedIn(h);
        expect(c.offerFor('1f6658c6-c7db-468b-ac9e-c5bf3d06ea34').block, PackOfferBlock.noSuchOrder);
        h.portal.json('GET /api/plans', plansJson(open: false));
        h.run(h.machines().refresh);
        expect(c.offerFor(_id).block, PackOfferBlock.paymentsClosed);
      });
      withHarness((h) {
        h.portal.standard();
        h.portal.on('GET /api/plans', networkDown);
        h.run(h.storeToken);
        final c = h.purchases();
        h.run(h.session.start);
        h.flush();
        expect(c.offerFor(_id).block, PackOfferBlock.paymentOptionsUnknown);
      });
    });
  });

  group('buy', () {
    test('card: create, open, poll every 5 s, confirm, list read again', () {
      withHarness((h) {
        final c = _signedIn(h, orders: [_exhausted()]);
        h.portal.json(_create, _created(), 201);
        h.portal.json(_pay1, _payment());
        PurchaseStart? start;
        c.buy(_id, gb: 50, method: PaymentMethod.card).then((r) => start = r);
        expect(c.purchase(_id)!.phase, PurchasePhase.creating);
        expect(c.purchase(_id)!.amountCents, 590);
        h.flush();
        expect(start!.outcome, PurchaseStartOutcome.waiting);
        expect(jsonDecode(h.portal.of(_create).single.body),
            {'gb': 50, 'method': 'card'});
        final p = c.purchase(_id)!;
        expect(p.phase, PurchasePhase.waiting);
        expect(p.paymentId, 'pay-test-1');
        expect((p.amountCents, p.currency), (590, 'USD'));
        expect(p.chargeAmountCents, isNull);
        expect(p.method, PaymentMethod.card);
        expect(p.gb, 50);
        expect(p.url, _checkout('pay-test-1'));
        expect(p.openFailed, isFalse);
        expect(p.machineWasCutOff, isTrue);
        expect(p.deadline, h.now().add(kPaymentPollTimeout));
        expect(h.opened, [Uri.parse(_checkout('pay-test-1'))]);
        expect(h.portal.count(_pay1), 0);

        h.elapse(const Duration(seconds: 5));
        expect(h.portal.count(_pay1), 1);
        expect(c.purchase(_id)!.lastCheckedAt, h.now());
        h.elapse(const Duration(seconds: 5));
        expect(h.portal.count(_pay1), 2);

        // Paid: the next order read has the new traffic.
        h.portal.json(_pay1, _payment(state: 'confirmed'));
        h.portal.json(_orders, [
          orderJson(
              rdHub: rdHubJson(
                  traffic: trafficJson(
                      total: 100000000000 + 50000000000,
                      used: 100000000000)))
        ]);
        final listReads = h.portal.count(_orders);
        h.elapse(const Duration(seconds: 5));
        final done = c.purchase(_id)!;
        expect(done.phase, PurchasePhase.confirmed);
        expect(done.inProgress, isFalse);
        expect(done.confirmedAt, DateTime.utc(2026, 12, 19, 8, 31));
        expect(done.url, isNull);
        expect(done.machineWasCutOff, isTrue);
        expect(h.portal.count(_orders), listReads + 1);
        final traffic = h.machines().entry(_id)!.order.rdHub!.traffic!;
        expect(traffic.totalBytes, 100000000000 + 50000000000);
        expect(h.machines().entry(_id)!.view.status, MachineStatus.canConnect);

        h.elapse(const Duration(seconds: 30));
        expect(h.portal.count(_pay1), 3);
        c.dismiss(_id);
        expect(c.purchase(_id), isNull);
      });
    });

    test('Alipay: the exact charge from the created payment', () {
      withHarness((h) {
        final c = _signedIn(h, alipay: true);
        h.portal.json(
            _create, _created(method: 'alipay', charge: 4250), 201);
        h.portal.json(_pay1, _payment(method: 'alipay', charge: 4250));
        h.run(() => c.buy(_id, gb: 50, method: PaymentMethod.alipay));
        expect(jsonDecode(h.portal.of(_create).single.body),
            {'gb': 50, 'method': 'alipay'});
        final p = c.purchase(_id)!;
        expect(p.method, PaymentMethod.alipay);
        expect((p.chargeAmountCents, p.chargeCurrency), (4250, 'CNY'));
        // The estimate stays what it was; the exact amount is separate.
        expect(c.offerFor(_id).pack(50)!.alipayEstimateCents, 4248);
        expect(p.machineWasCutOff, isFalse);
        h.portal.json(
            _pay1, _payment(state: 'confirmed', method: 'alipay', charge: 4250));
        h.elapse(const Duration(seconds: 5));
        expect(c.purchase(_id)!.phase, PurchasePhase.confirmed);
        expect(c.purchase(_id)!.chargeAmountCents, 4250);
      });
    });

    test('browser could not be opened: URL shown, can be opened again', () {
      withHarness((h) {
        final c = _signedIn(h);
        h.portal.json(_create, _created(), 201);
        h.portal.json(_pay1, _payment());
        h.openResult = false;
        h.run(() => c.buy(_id, gb: 50, method: PaymentMethod.card));
        expect(c.purchase(_id)!.openFailed, isTrue);
        expect(c.purchase(_id)!.url, _checkout('pay-test-1'));
        expect(c.purchase(_id)!.phase, PurchasePhase.waiting);
        h.openResult = true;
        expect(h.run(() => c.openPaymentPage(_id)), isTrue);
        expect(c.purchase(_id)!.openFailed, isFalse);
        expect(h.opened, hasLength(2));
      });
    });

    test('pack or method not offered: nothing sent', () {
      withHarness((h) {
        final c = _signedIn(h);
        expect(h.run(() => c.buy(_id, gb: 75, method: PaymentMethod.card))
            .outcome, PurchaseStartOutcome.notOffered);
        final r =
            h.run(() => c.buy(_id, gb: 50, method: PaymentMethod.alipay));
        expect(r.outcome, PurchaseStartOutcome.notOffered);
        expect(r.error, PurchaseError.notOffered);
        expect(h.portal.count(_create), 0);
        expect(c.purchase(_id), isNull);
      });
      withHarness((h) {
        final c = _signedIn(h, orders: [orderJson(rdHub: rdHubJson(on: false))]);
        expect(h.run(() => c.buy(_id, gb: 50, method: PaymentMethod.card))
            .outcome, PurchaseStartOutcome.notOffered);
        expect(h.portal.count(_create), 0);
      });
    });

    for (final (status, code, error) in <(int, String, PurchaseError)>[
      (409, 'rd_pack_not_for_sale', PurchaseError.packNotForSale),
      (409, 'rd_hub_not_on', PurchaseError.rdHubNotOn),
      (409, 'order_in_grace', PurchaseError.orderInGrace),
      (409, 'payment_method_unavailable',
          PurchaseError.paymentMethodUnavailable),
      (409, 'rd_hub_unavailable', PurchaseError.rdHubUnavailable),
      (409, 'machine_not_in_service', PurchaseError.machineNotInService),
      (409, 'order_on_hold', PurchaseError.orderOnHold),
      (409, 'order_ending', PurchaseError.orderEnding),
      (409, 'order_moving', PurchaseError.orderMoving),
      (403, 'account_suspended', PurchaseError.accountSuspended),
      (502, 'payment_provider_error', PurchaseError.paymentProviderError),
      (503, 'payments_unavailable', PurchaseError.paymentsUnavailable),
      (404, 'no_such_order', PurchaseError.noSuchOrder),
      (409, 'brand_new_code', PurchaseError.otherCode),
    ]) {
      test('$status $code -> ${error.name}; list read again', () {
        withHarness((h) {
          final c = _signedIn(h);
          h.portal.on(_create, (_) => errorResponse(status, code));
          final before = h.portal.count(_orders);
          final r =
              h.run(() => c.buy(_id, gb: 50, method: PaymentMethod.card));
          expect(r.outcome, PurchaseStartOutcome.rejected);
          expect(r.error, error);
          expect(r.exception!.statusCode, status);
          final p = c.purchase(_id)!;
          expect(p.phase, PurchasePhase.rejected);
          expect(p.error, error);
          expect(p.inProgress, isFalse);
          h.flush();
          expect(h.portal.count(_orders), before + 1);
          expect(h.opened, isEmpty);
          h.elapse(const Duration(seconds: 30));
          expect(h.portal.count(_pay1), 0);
          expect(h.session.status, SessionStatus.signedIn);
        });
      });
    }

    for (final (name, responder, error) in <(String, Responder, PurchaseError)>[
      ('network', networkDown, PurchaseError.network),
      ('503 without code', gatewayDown, PurchaseError.serviceUnavailable),
      ('500', (_) => http.Response('', 500), PurchaseError.unexpected),
    ]) {
      test('$name on create -> ${error.name}; can be retried', () {
        withHarness((h) {
          final c = _signedIn(h);
          h.portal.on(_create, responder);
          final r =
              h.run(() => c.buy(_id, gb: 50, method: PaymentMethod.card));
          expect(r.outcome, PurchaseStartOutcome.rejected);
          expect(r.error, error);
          expect(c.purchase(_id)!.phase, PurchasePhase.rejected);
          expect(h.session.status, SessionStatus.signedIn);
          h.portal.json(_create, _created(), 201);
          h.portal.json(_pay1, _payment());
          expect(h.run(() => c.buy(_id, gb: 50, method: PaymentMethod.card))
              .outcome, PurchaseStartOutcome.waiting);
        });
      });
    }

    test('a second buy while one is being created is refused', () {
      withHarness((h) {
        final c = _signedIn(h);
        final hold = Completer<http.Response>();
        h.portal.on(_create, (_) => hold.future);
        c.buy(_id, gb: 50, method: PaymentMethod.card);
        h.flush();
        expect(c.purchase(_id)!.phase, PurchasePhase.creating);
        expect(h.run(() => c.buy(_id, gb: 100, method: PaymentMethod.card))
            .outcome, PurchaseStartOutcome.busy);
        expect(h.portal.count(_create), 1);
        hold.complete(jsonResponse(_created(), 201));
        h.flush();
        expect(c.purchase(_id)!.phase, PurchasePhase.waiting);
      });
    });
  });

  group('waiting', () {
    test('times out after 10 minutes, then re-checked with the list', () {
      withHarness((h) {
        final c = _signedIn(h);
        h.portal.json(_create, _created(), 201);
        h.portal.json(_pay1, _payment());
        h.run(() => c.buy(_id, gb: 50, method: PaymentMethod.card));
        h.elapse(const Duration(minutes: 9, seconds: 59));
        expect(c.purchase(_id)!.phase, PurchasePhase.waiting);
        h.elapse(const Duration(seconds: 1));
        expect(c.purchase(_id)!.phase, PurchasePhase.timedOut);
        expect(c.purchase(_id)!.inProgress, isTrue);
        expect(c.purchase(_id)!.paymentId, 'pay-test-1');
        expect(h.portal.count(_pay1), inInclusiveRange(119, 121));
        h.elapse(const Duration(seconds: 1));
        final n = h.portal.count(_pay1);
        // No fast polling any more; the next list read (every 60 s, the
        // next one at 11:00) reads the payment once.
        h.elapse(const Duration(seconds: 50));
        expect(h.portal.count(_pay1), n);
        h.elapse(const Duration(seconds: 10));
        expect(h.portal.count(_pay1), n + 1);
        expect(c.purchase(_id)!.phase, PurchasePhase.timedOut);

        h.portal.json(_pay1, _payment(state: 'confirmed'));
        final listReads = h.portal.count(_orders);
        h.elapse(const Duration(seconds: 60));
        expect(c.purchase(_id)!.phase, PurchasePhase.confirmed);
        // The periodic read plus the one after confirmation.
        expect(h.portal.count(_orders), listReads + 2);
      });
    });

    test('no re-check after the timeout while the list read fails', () {
      withHarness((h) {
        final c = _signedIn(h);
        h.portal.json(_create, _created(), 201);
        h.portal.json(_pay1, _payment());
        h.run(() => c.buy(_id, gb: 50, method: PaymentMethod.card));
        h.elapse(const Duration(minutes: 10, seconds: 1));
        h.portal.on(_orders, networkDown);
        final n = h.portal.count(_pay1);
        h.elapse(const Duration(minutes: 3));
        expect(h.portal.count(_pay1), n);
        expect(c.purchase(_id)!.phase, PurchasePhase.timedOut);
      });
    });

    test('"continue paying" after the timeout waits again', () {
      withHarness((h) {
        final c = _signedIn(h);
        h.portal.json(_create, _created(), 201);
        h.portal.json(_pay1, _payment());
        h.run(() => c.buy(_id, gb: 50, method: PaymentMethod.card));
        h.elapse(const Duration(minutes: 10, seconds: 1));
        expect(c.purchase(_id)!.phase, PurchasePhase.timedOut);
        expect(h.run(() => c.openPaymentPage(_id)), isTrue);
        expect(c.purchase(_id)!.phase, PurchasePhase.waiting);
        expect(c.purchase(_id)!.deadline, h.now().add(kPaymentPollTimeout));
        final n = h.portal.count(_pay1);
        h.elapse(const Duration(seconds: 10));
        expect(h.portal.count(_pay1), n + 2);
      });
    });

    test('network failures in between do not end the wait', () {
      withHarness((h) {
        final c = _signedIn(h);
        h.portal.json(_create, _created(), 201);
        h.portal.on(_pay1, networkDown);
        h.run(() => c.buy(_id, gb: 50, method: PaymentMethod.card));
        h.elapse(const Duration(seconds: 5));
        var p = c.purchase(_id)!;
        expect(p.phase, PurchasePhase.waiting);
        expect(p.lastCheckError!.kind, ApiFailureKind.network);
        expect(p.checking, isFalse);
        // Minutes of an unreachable portal.
        h.elapse(const Duration(minutes: 4));
        expect(c.purchase(_id)!.phase, PurchasePhase.waiting);
        h.portal.on(_pay1, gatewayDown);
        h.elapse(const Duration(seconds: 5));
        expect(c.purchase(_id)!.lastCheckError!.kind,
            ApiFailureKind.serviceUnavailable);
        // 429 waits at least retry_after.
        h.portal.on(_pay1,
            (_) => errorResponse(429, 'too_many_requests', retryAfter: 20));
        h.elapse(const Duration(seconds: 5));
        final n = h.portal.count(_pay1);
        h.portal.json(_pay1, _payment());
        h.elapse(const Duration(seconds: 19));
        expect(h.portal.count(_pay1), n);
        h.elapse(const Duration(seconds: 1));
        expect(h.portal.count(_pay1), n + 1);
        p = c.purchase(_id)!;
        expect(p.lastCheckError, isNull);
        expect(p.phase, PurchasePhase.waiting);
        h.portal.json(_pay1, _payment(state: 'confirmed'));
        h.elapse(const Duration(seconds: 5));
        expect(c.purchase(_id)!.phase, PurchasePhase.confirmed);
        expect(h.session.status, SessionStatus.signedIn);
      });
    });

    test('payment failed: ends with "buy again"', () {
      withHarness((h) {
        final c = _signedIn(h);
        h.portal.json(_create, _created(), 201);
        h.portal.json(_pay1, _payment(state: 'failed'));
        h.run(() => c.buy(_id, gb: 50, method: PaymentMethod.card));
        h.elapse(const Duration(seconds: 5));
        final p = c.purchase(_id)!;
        expect(p.phase, PurchasePhase.failed);
        expect(p.error, isNull);
        expect(p.paymentState, PaymentState.failed);
        expect(p.url, isNull);
        h.elapse(const Duration(minutes: 1));
        expect(h.portal.count(_pay1), 1);
        // Buying again is possible.
        h.portal.json(_create, _created(id: 'pay-test-2'), 201);
        h.portal.json(_pay2, _payment(id: 'pay-test-2'));
        expect(h.run(() => c.buy(_id, gb: 50, method: PaymentMethod.card))
            .outcome, PurchaseStartOutcome.waiting);
        expect(c.purchase(_id)!.paymentId, 'pay-test-2');
      });
    });

    test('an unknown payment state keeps waiting', () {
      withHarness((h) {
        final c = _signedIn(h);
        h.portal.json(_create, _created(), 201);
        h.portal.json(_pay1, _payment(state: 'processing'));
        h.run(() => c.buy(_id, gb: 50, method: PaymentMethod.card));
        h.elapse(const Duration(seconds: 10));
        expect(c.purchase(_id)!.phase, PurchasePhase.waiting);
        expect(c.purchase(_id)!.paymentState, PaymentState.other);
        expect(h.portal.count(_pay1), 2);
      });
    });

    test('404 no_such_payment while waiting ends it', () {
      withHarness((h) {
        final c = _signedIn(h);
        h.portal.json(_create, _created(), 201);
        h.portal.on(_pay1, (_) => errorResponse(404, 'no_such_payment'));
        h.run(() => c.buy(_id, gb: 50, method: PaymentMethod.card));
        h.elapse(const Duration(seconds: 5));
        expect(c.purchase(_id)!.phase, PurchasePhase.failed);
        expect(c.purchase(_id)!.error, PurchaseError.noSuchPayment);
      });
    });

    test('check now reads at once, also after the timeout', () {
      withHarness((h) {
        final c = _signedIn(h);
        h.portal.json(_create, _created(), 201);
        h.portal.json(_pay1, _payment());
        h.run(() => c.buy(_id, gb: 50, method: PaymentMethod.card));
        h.run(() => c.checkNow(_id));
        expect(h.portal.count(_pay1), 1);
        h.elapse(const Duration(minutes: 10, seconds: 1));
        h.portal.json(_pay1, _payment(state: 'confirmed'));
        h.run(() => c.checkNow(_id));
        expect(c.purchase(_id)!.phase, PurchasePhase.confirmed);
      });
    });

    test('cancel only stops waiting here', () {
      withHarness((h) {
        final c = _signedIn(h, orders: [_exhausted(pendingPayment: _pending())]);
        h.portal.json(_create, _created(), 201);
        h.portal.json(_pay1, _payment());
        h.run(() => c.buy(_id, gb: 50, method: PaymentMethod.card));
        h.elapse(const Duration(seconds: 5));
        expect(c.pendingPurchase(_id), isNull);
        final before = h.portal.requests.length;
        c.cancel(_id);
        expect(c.purchase(_id), isNull);
        h.flush();
        // Nothing is sent to cancel the payment: the portal has no call.
        expect(h.portal.requests.length, before);
        h.elapse(const Duration(seconds: 30));
        expect(h.portal.count(_pay1), 1);
        expect(
            h.portal.requests.where((r) => r.method != 'GET').length, 1);
        // Still unpaid on the portal: it can be resumed.
        expect(c.pendingPurchase(_id)!.id, 'pay-test-1');
      });
    });

    test('sign-out while waiting clears everything', () {
      withHarness((h) {
        final c = _signedIn(h);
        h.portal.json(_create, _created(), 201);
        h.portal.json(_pay1, _payment());
        h.run(() => c.buy(_id, gb: 50, method: PaymentMethod.card));
        h.elapse(const Duration(seconds: 5));
        h.run(h.session.signOut);
        expect(c.purchase(_id), isNull);
        final n = h.portal.count(_pay1);
        h.elapse(const Duration(minutes: 1));
        expect(h.portal.count(_pay1), n);
      });
    });
  });

  group('pay another way', () {
    test('the new payment replaces the earlier one, which is not reported',
        () {
      withHarness((h) {
        final c = _signedIn(h, alipay: true);
        h.portal.json(_create, _created(), 201);
        // The first read of the earlier payment is held until after it has
        // been replaced; later reads say "pending".
        final held = Completer<http.Response>();
        var reads = 0;
        h.portal.on(_pay1, (_) {
          reads++;
          if (reads == 1) return held.future;
          return jsonResponse(_payment());
        });
        h.run(() => c.buy(_id, gb: 50, method: PaymentMethod.card));
        h.elapse(const Duration(seconds: 5));
        expect(c.purchase(_id)!.checking, isTrue);

        h.portal.json(
            _create, _created(id: 'pay-test-2', method: 'alipay', charge: 4250),
            201);
        h.portal.json(_pay2, _payment(id: 'pay-test-2', method: 'alipay'));
        final r = h.run(() => c.buy(_id, gb: 50, method: PaymentMethod.alipay));
        expect(r.outcome, PurchaseStartOutcome.waiting);
        // The earlier one was read once more before replacing it.
        expect(h.portal.count(_pay1), 2);
        expect(h.portal.count(_create), 2);
        expect(jsonDecode(h.portal.of(_create).last.body),
            {'gb': 50, 'method': 'alipay'});
        var p = c.purchase(_id)!;
        expect(p.phase, PurchasePhase.waiting);
        expect(p.paymentId, 'pay-test-2');
        expect(p.method, PaymentMethod.alipay);
        expect(p.chargeAmountCents, 4250);
        expect(h.opened.last, Uri.parse(_checkout('pay-test-2')));

        // The portal has marked the earlier one failed; its late answer
        // is dropped.
        held.complete(jsonResponse(_payment(state: 'failed')));
        h.portal.json(_pay1, _payment(state: 'failed'));
        h.flush();
        expect(c.purchase(_id)!.phase, PurchasePhase.waiting);
        expect(c.purchase(_id)!.paymentId, 'pay-test-2');
        h.elapse(const Duration(seconds: 15));
        expect(h.portal.count(_pay1), 2);
        expect(h.portal.count(_pay2), 3);
        expect(c.purchase(_id)!.phase, PurchasePhase.waiting);

        h.portal.json(_pay2,
            _payment(id: 'pay-test-2', state: 'confirmed', method: 'alipay'));
        h.elapse(const Duration(seconds: 5));
        p = c.purchase(_id)!;
        expect(p.phase, PurchasePhase.confirmed);
        expect(p.paymentId, 'pay-test-2');
      });
    });

    test('the earlier payment turns out paid: nothing new is created', () {
      withHarness((h) {
        final c = _signedIn(h, alipay: true);
        h.portal.json(_create, _created(), 201);
        h.portal.json(_pay1, _payment());
        h.run(() => c.buy(_id, gb: 50, method: PaymentMethod.card));
        h.portal.json(_pay1, _payment(state: 'confirmed'));
        final listReads = h.portal.count(_orders);
        final r = h.run(() => c.buy(_id, gb: 50, method: PaymentMethod.alipay));
        expect(r.outcome, PurchaseStartOutcome.confirmed);
        expect(h.portal.count(_create), 1);
        final p = c.purchase(_id)!;
        expect(p.phase, PurchasePhase.confirmed);
        expect(p.paymentId, 'pay-test-1');
        expect(p.method, PaymentMethod.card);
        h.flush();
        expect(h.portal.count(_orders), listReads + 1);
      });
    });

    test('the replacement is refused: reported, list read again', () {
      withHarness((h) {
        final c = _signedIn(h, alipay: true);
        h.portal.json(_create, _created(), 201);
        h.portal.json(_pay1, _payment());
        h.run(() => c.buy(_id, gb: 50, method: PaymentMethod.card));
        h.portal.on(
            _create, (_) => errorResponse(409, 'payment_method_unavailable'));
        final listReads = h.portal.count(_orders);
        final r = h.run(() => c.buy(_id, gb: 50, method: PaymentMethod.alipay));
        expect(r.error, PurchaseError.paymentMethodUnavailable);
        expect(c.purchase(_id)!.phase, PurchasePhase.rejected);
        h.flush();
        expect(h.portal.count(_orders), listReads + 1);
        final n = h.portal.count(_pay1);
        h.elapse(const Duration(seconds: 30));
        expect(h.portal.count(_pay1), n);
      });
    });
  });

  group('resume', () {
    test('from pending_payment: read, open, wait; nothing created', () {
      withHarness((h) {
        final c =
            _signedIn(h, orders: [_exhausted(pendingPayment: _pending())]);
        final pending = c.pendingPurchase(_id)!;
        expect(pending.id, 'pay-test-1');
        expect((pending.amountCents, pending.currency), (590, 'USD'));
        h.portal.json(_pay1, _payment(method: 'alipay', charge: 4250));
        final r = h.run(() => c.resume(_id));
        expect(r.outcome, PurchaseStartOutcome.waiting);
        expect(h.portal.count(_create), 0);
        expect(h.portal.count(_pay1), 1);
        final p = c.purchase(_id)!;
        expect(p.resumed, isTrue);
        expect(p.phase, PurchasePhase.waiting);
        expect(p.method, PaymentMethod.alipay);
        expect(p.chargeAmountCents, 4250);
        expect(p.rdBytes, 50000000000);
        expect(p.gb, isNull);
        expect(p.machineWasCutOff, isTrue);
        expect(h.opened, [Uri.parse(_checkout('pay-test-1'))]);
        expect(c.pendingPurchase(_id), isNull);
        h.elapse(const Duration(seconds: 5));
        expect(h.portal.count(_pay1), 2);
        h.portal.json(_pay1, _payment(state: 'confirmed', method: 'alipay'));
        h.elapse(const Duration(seconds: 5));
        expect(c.purchase(_id)!.phase, PurchasePhase.confirmed);
      });
    });

    test('portal unreachable: opens the stored page and keeps trying', () {
      withHarness((h) {
        final c =
            _signedIn(h, orders: [_exhausted(pendingPayment: _pending())]);
        h.portal.on(_pay1, networkDown);
        final r = h.run(() => c.resume(_id));
        expect(r.outcome, PurchaseStartOutcome.waiting);
        final p = c.purchase(_id)!;
        expect(p.lastCheckError!.kind, ApiFailureKind.network);
        // An older portal: the method is not known until the payment is read.
        expect(p.method, isNull);
        expect(p.chargeAmountCents, isNull);
        expect(h.opened, [Uri.parse(_checkout('pay-test-1'))]);
        h.portal.json(_pay1, _payment(state: 'confirmed'));
        h.elapse(const Duration(seconds: 5));
        expect(c.purchase(_id)!.phase, PurchasePhase.confirmed);
      });
    });

    test('method and charged amount come with pending_payment', () {
      withHarness((h) {
        final c = _signedIn(h, orders: [
          _exhausted(
              pendingPayment: _pending(extra: {
            'method': 'alipay',
            'charge_amount_cents': 4250,
            'charge_currency': 'CNY',
          }))
        ]);
        // Known before the payment could be read (portal unreachable).
        h.portal.on(_pay1, networkDown);
        expect(h.run(() => c.resume(_id)).outcome,
            PurchaseStartOutcome.waiting);
        final p = c.purchase(_id)!;
        expect(p.lastCheckError!.kind, ApiFailureKind.network);
        expect(p.method, PaymentMethod.alipay);
        expect((p.amountCents, p.currency), (590, 'USD'));
        expect((p.chargeAmountCents, p.chargeCurrency), (4250, 'CNY'));
        expect(h.opened, [Uri.parse(_checkout('pay-test-1'))]);
      });
      withHarness((h) {
        final c = _signedIn(h, orders: [
          _exhausted(
              pendingPayment: _pending(extra: {
            'method': 'card',
            'charge_amount_cents': null,
            'charge_currency': null,
          }))
        ]);
        // While the read is still in flight.
        h.portal.on(_pay1, (_) => Completer<http.Response>().future);
        c.resume(_id).ignore();
        h.flush();
        final p = c.purchase(_id)!;
        expect(p.checking, isTrue);
        expect(p.method, PaymentMethod.card);
        expect(p.chargeAmountCents, isNull);
      });
    });

    test('already paid, failed, gone, or nothing to resume', () {
      withHarness((h) {
        final c =
            _signedIn(h, orders: [_exhausted(pendingPayment: _pending())]);
        h.portal.json(_pay1, _payment(state: 'confirmed'));
        expect(h.run(() => c.resume(_id)).outcome,
            PurchaseStartOutcome.confirmed);
        expect(h.opened, isEmpty);
        expect(c.pendingPurchase(_id), isNull);
      });
      withHarness((h) {
        final c =
            _signedIn(h, orders: [_exhausted(pendingPayment: _pending())]);
        h.portal.json(_pay1, _payment(state: 'failed'));
        expect(
            h.run(() => c.resume(_id)).outcome, PurchaseStartOutcome.failed);
        expect(c.purchase(_id)!.phase, PurchasePhase.failed);
        expect(h.opened, isEmpty);
      });
      withHarness((h) {
        final c =
            _signedIn(h, orders: [_exhausted(pendingPayment: _pending())]);
        h.portal.on(_pay1, (_) => errorResponse(404, 'no_such_payment'));
        final r = h.run(() => c.resume(_id));
        expect(r.outcome, PurchaseStartOutcome.failed);
        expect(r.error, PurchaseError.noSuchPayment);
      });
      withHarness((h) {
        final c = _signedIn(h);
        expect(h.run(() => c.resume(_id)).outcome,
            PurchaseStartOutcome.nothingToResume);
        expect(h.portal.count(_pay1), 0);
      });
    });

    test('an unpaid payment of another purpose is not offered', () {
      withHarness((h) {
        final c = _signedIn(h,
            orders: [orderJson(pendingPayment: _pending(purpose: 'renewal'))]);
        expect(c.pendingPurchase(_id), isNull);
        expect(h.run(() => c.resume(_id)).outcome,
            PurchaseStartOutcome.nothingToResume);
      });
    });

    test('found again after a restart', () {
      final secrets = InMemorySecretStore();
      final cache = InMemoryCacheStore();
      withHarness((h) {
        _signedIn(h, orders: [_exhausted(pendingPayment: _pending())]);
      }, secrets: secrets, cache: cache);
      withHarness((h) {
        // The portal cannot be reached at the next start: the cached list
        // still carries pending_payment.
        h.portal.allDown();
        h.portal.on(_pay1, networkDown);
        final c = h.purchases();
        h.run(h.session.start);
        h.flush();
        expect(h.machines().isStale, isTrue);
        expect(c.pendingPurchase(_id)!.id, 'pay-test-1');
        expect(h.run(() => c.resume(_id)).outcome,
            PurchaseStartOutcome.waiting);
        expect(h.opened, [Uri.parse(_checkout('pay-test-1'))]);
      }, secrets: secrets, cache: cache);
    });
  });

  group('401 not_signed_in', () {
    void expectSignedOut(Harness h, TrafficPurchaseController c) {
      expect(h.session.status, SessionStatus.signedOut);
      expect(h.session.signedOutReason, SignedOutReason.tokenRejected);
      expect(c.purchase(_id), isNull);
      expect(h.machines().entries, isEmpty);
    }

    test('on create', () {
      withHarness((h) {
        final c = _signedIn(h);
        h.portal.on(_create, (_) => errorResponse(401, 'not_signed_in'));
        final r = h.run(() => c.buy(_id, gb: 50, method: PaymentMethod.card));
        expect(r.error, PurchaseError.signedOut);
        expectSignedOut(h, c);
      });
    });

    test('while polling', () {
      withHarness((h) {
        final c = _signedIn(h);
        h.portal.json(_create, _created(), 201);
        h.portal.on(_pay1, (_) => errorResponse(401, 'not_signed_in'));
        h.run(() => c.buy(_id, gb: 50, method: PaymentMethod.card));
        h.elapse(const Duration(seconds: 5));
        expectSignedOut(h, c);
        h.elapse(const Duration(minutes: 1));
        expect(h.portal.count(_pay1), 1);
      });
    });

    test('when reading the payment being replaced', () {
      withHarness((h) {
        final c = _signedIn(h, alipay: true);
        h.portal.json(_create, _created(), 201);
        h.portal.json(_pay1, _payment());
        h.run(() => c.buy(_id, gb: 50, method: PaymentMethod.card));
        h.portal.on(_pay1, (_) => errorResponse(401, 'not_signed_in'));
        final r = h.run(() => c.buy(_id, gb: 50, method: PaymentMethod.alipay));
        expect(r.outcome, PurchaseStartOutcome.cancelled);
        expect(r.error, PurchaseError.signedOut);
        expect(h.portal.count(_create), 1);
        expectSignedOut(h, c);
      });
    });

    test('on resume', () {
      withHarness((h) {
        final c =
            _signedIn(h, orders: [_exhausted(pendingPayment: _pending())]);
        h.portal.on(_pay1, (_) => errorResponse(401, 'not_signed_in'));
        final r = h.run(() => c.resume(_id));
        expect(r.error, PurchaseError.signedOut);
        expectSignedOut(h, c);
        expect(h.opened, isEmpty);
      });
    });
  });

  test('purchaseErrorOf maps kinds without a code', () {
    expect(
        purchaseErrorOf(
            const MacPoolApiException(kind: ApiFailureKind.signedOut)),
        PurchaseError.signedOut);
    expect(
        purchaseErrorOf(const MacPoolApiException(kind: ApiFailureKind.network)),
        PurchaseError.network);
    expect(
        purchaseErrorOf(const MacPoolApiException(
            kind: ApiFailureKind.rejected, code: ApiErrorCode.tooManyRequests)),
        PurchaseError.otherCode);
  });

  test('toString holds no URL and no secret', () {
    withHarness((h) {
      final c = _signedIn(h, alipay: true);
      h.portal.json(_create, _created(), 201);
      h.portal.json(_pay1, _payment());
      h.run(() => c.buy(_id, gb: 50, method: PaymentMethod.card));
      final texts = [
        c.toString(),
        c.purchase(_id).toString(),
        c.offerFor(_id).toString(),
        c.offerFor(_id).packs.toString(),
        const PurchaseStart(PurchaseStartOutcome.waiting).toString(),
      ];
      for (final t in texts) {
        expect(t.contains('checkout.example.com'), isFalse, reason: t);
        expect(t.contains('http'), isFalse, reason: t);
        for (final s in kSecretValues) {
          expect(t.contains(s), isFalse, reason: '$s in $t');
        }
      }
    });
  });
}
