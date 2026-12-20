import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/state/state.dart';
import 'package:flutter_hbb/macpool/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../api/fixtures.dart';
import '../state/harness.dart';
import 'ui_harness.dart';

// Buying traffic (design B5) and waiting for the payment (B6), driven
// through the real controllers on a fake portal. All values are fake.

const _zh = MacPoolStrings(MacPoolLanguage.zh);
const _en = MacPoolStrings(MacPoolLanguage.en);
const _id = '74de2e37-b1cd-4698-a171-5f478452096f';
const _create = 'POST /api/orders/$_id/rd-traffic';
const _pay1 = 'GET /api/payments/pay-1';
const _pay2 = 'GET /api/payments/pay-2';

Finder _key(String k) => find.byKey(ValueKey(k));
MpButton _btn(WidgetTester t, String key) => t.widget<MpButton>(_key(key));

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.tap(f);
  await UiHarness.settle(t);
}

String _checkout(String id) => 'https://checkout.example.com/$id';

Map<String, dynamic> _created(
        {String id = 'pay-1', String method = 'card', int? charge}) =>
    {
      'order_id': _id,
      'payment': {
        'id': id,
        'state': 'pending',
        'amount_cents': 590,
        'currency': 'USD',
        'method': method,
        'charge_amount_cents': charge,
        'charge_currency': charge == null ? null : 'CNY',
        'url': _checkout(id),
      },
    };

Map<String, dynamic> _payment(
        {String id = 'pay-1',
        String state = 'pending',
        String method = 'card',
        int? charge}) =>
    paymentJson(state: state)
      ..['id'] = id
      ..['order_id'] = _id
      ..['method'] = method
      ..['charge_amount_cents'] = charge
      ..['charge_currency'] = charge == null ? null : 'CNY'
      ..['url'] = state == 'pending' ? _checkout(id) : null
      ..['confirmed_at'] =
          state == 'confirmed' ? iso(UiHarness.t0) : null;

Map<String, dynamic> _order(
        {Map<String, dynamic>? hub,
        String id = _id,
        String state = 'active',
        Map<String, dynamic>? pending}) =>
    {
      ...uiOrder(
          id: id,
          state: state,
          expires: UiHarness.t0.add(const Duration(days: 20)),
          graceEnds: state == 'grace'
              ? UiHarness.t0.add(const Duration(days: 2))
              : null,
          hub: hub ?? rdHubJson(traffic: traffic(62.8, 100))),
      'pending_payment': pending,
    };

Map<String, dynamic> _usedUp() =>
    _order(hub: rdHubJson(traffic: traffic(100, 100, exhausted: true)));

/// Signed in with [orders]; Alipay offered when [alipay].
Future<UiHarness> _start(WidgetTester tester,
    {List<Map<String, dynamic>>? orders,
    bool alipay = false,
    bool open = true,
    MacPoolLanguage language = MacPoolLanguage.zh,
    void Function(FakePortal p)? configure}) async {
  await useWindow(tester, const Size(1100, 1600));
  return signedIn(tester,
      orders: orders ?? [_order()],
      language: language, configure: (p) {
    p.json('GET /api/plans', plansJson(alipay: alipay, open: open));
    configure?.call(p);
  });
}

/// Opens the buy page of [id] from its detail page.
Future<void> _openBuy(WidgetTester t, [String id = _id]) async {
  await _tap(t, _key('macpool-details-$id'));
  await _tap(t, _key('macpool-detail-buy-$id'));
  expect(_key('macpool-buy-page'), findsOneWidget);
}

/// Pays the chosen pack with [method] (the page is open).
Future<void> _pay(WidgetTester t, String method) =>
    _tap(t, _key('macpool-pay-$method'));

void main() {
  group('the buy entry follows offerFor', () {
    testWidgets('card: link with traffic left, main action when used up, '
        'hidden when acceleration is off', (tester) async {
      final h = await _start(tester, orders: [
        _usedUp(),
        _order(id: '56c88d21-4bc9-4977-a91c-a29210ac3b92'),
        _order(id: '289f1509-e11d-4aa7-a5f1-33a144963ec4', hub: rdHubJson(on: false, traffic: null)),
      ]);
      final out = _btn(tester, 'macpool-buy-$_id');
      expect(out.kind, ButtonKind.primary);
      expect(out.onPressed, isNotNull);
      // Used up: "use another tool" moves next to it as a link.
      expect(_btn(tester, 'macpool-other-$_id').kind, ButtonKind.text);
      final left = _btn(tester, 'macpool-buy-56c88d21-4bc9-4977-a91c-a29210ac3b92');
      expect(left.kind, ButtonKind.text);
      expect(left.onPressed, isNotNull);
      expect(_key('macpool-buy-289f1509-e11d-4aa7-a5f1-33a144963ec4'), findsNothing);
      await _tap(tester, _key('macpool-buy-56c88d21-4bc9-4977-a91c-a29210ac3b92'));
      expect(_key('macpool-buy-page'), findsOneWidget);
      // From the list, back goes to the list.
      expect(find.text(_zh[S.myMachines]), findsWidgets);
      await _tap(tester, _key('macpool-buy-back'));
      expect(_key('macpool-machine-list'), findsOneWidget);
      await h.tearDown(tester);
    });

    for (final (name, order, plansOpen, reason) in [
      ('payments closed', _order(), false, S.paymentsClosed),
      ('no packs on sale', _order(hub: rdHubJson(packs: [])), true,
          S.noPacksNow),
      (
        'grace period',
        _order(state: 'grace', hub: rdHubJson(packs: [])),
        true,
        S.graceNoBuy
      ),
    ]) {
      testWidgets('detail: disabled with the reason when $name',
          (tester) async {
        final h =
            await _start(tester, orders: [order], open: plansOpen);
        expect(_key('macpool-buy-$_id'), findsNothing,
            reason: 'no room on the card: hidden there');
        await _tap(tester, _key('macpool-details-$_id'));
        expect(_btn(tester, 'macpool-detail-buy-$_id').onPressed, isNull);
        expect(
            find.descendant(
                of: _key('macpool-detail-buy-row'),
                matching: find.text(_zh[reason])),
            findsOneWidget);
        await h.tearDown(tester);
      });
    }

    testWidgets('detail: no entry while acceleration is off', (tester) async {
      final h = await _start(tester, orders: [
        _order(hub: rdHubJson(on: false, traffic: traffic(30, 100)))
      ]);
      await _tap(tester, _key('macpool-details-$_id'));
      expect(_key('macpool-detail-buy-$_id'), findsNothing);
      expect(_key('macpool-detail-buy-row'), findsNothing);
      await h.tearDown(tester);
    });

    test('buyEntryOf', () {
      MachineEntry entry(Map<String, dynamic> o) =>
          MachineEntry(Order.fromJson(o));
      PackOffer offer(PackOfferBlock? b) => PackOffer(
          orderId: _id,
          packs: const [],
          methods: const [],
          block: b,
          recommended: false);
      final used = buyEntryOf(offer(null), entry(_usedUp()));
      expect((used.visible, used.enabled, used.emphasised), (true, true, true));
      final left = buyEntryOf(offer(null), entry(_order()));
      expect((left.visible, left.enabled, left.emphasised),
          (true, true, false));
      for (final b in PackOfferBlock.values) {
        final e = buyEntryOf(offer(b), entry(_order()));
        expect(e.enabled, isFalse, reason: b.name);
        expect(
            e.visible,
            [
              PackOfferBlock.noPacks,
              PackOfferBlock.paymentsClosed,
              PackOfferBlock.inGrace,
              PackOfferBlock.paymentOptionsUnknown,
            ].contains(b),
            reason: b.name);
      }
    });
  });

  group('choosing a pack (B5)', () {
    testWidgets('packs and prices come from the order', (tester) async {
      final h = await _start(tester, orders: [
        _order(
            hub: rdHubJson(traffic: traffic(62.8, 100), packs: [
          {'gb': 30, 'cents': 333},
          {'gb': 70, 'cents': 1234},
        ]))
      ]);
      await _openBuy(tester);
      expect(find.text('30 GB'), findsOneWidget);
      expect(find.text('70 GB'), findsOneWidget);
      expect(find.text('US\$3.33'), findsWidgets);
      expect(find.text('US\$12.34'), findsOneWidget);
      expect(find.text('50 GB'), findsNothing);
      expect(tester.widget<Text>(_key('macpool-buy-total')).data, 'US\$3.33');
      await _tap(tester, _key('macpool-pack-70'));
      expect(tester.widget<Text>(_key('macpool-buy-total')).data, 'US\$12.34');
      // Card only: one button with the amount.
      expect(find.text('付款 US\$12.34'), findsOneWidget);
      expect(_key('macpool-pay-alipay'), findsNothing);
      expect(_key('macpool-alipay-estimate'), findsNothing);
      // Current usage.
      expect(find.text('已用 62.8 GB / 共 100.0 GB'), findsOneWidget);
      h.portal.json(_create, _created());
      h.portal.json(_pay1, _payment());
      await _pay(tester, 'card');
      expect(
          jsonDecode(h.portal.of(_create).single.body), {'gb': 70, 'method': 'card'});
      await h.tearDown(tester);
    });

    testWidgets('only claims the document supports', (tester) async {
      final h = await _start(tester);
      await _openBuy(tester);
      for (final k in [S.ruleThisMachine, S.ruleNoExpiry, S.ruleCutOff]) {
        expect(find.text(_zh[k]), findsOneWidget, reason: k.name);
      }
      // No claim about refunds, the order of use or the end of the order.
      for (final w in ['退款', '赠送', '作废', '续费后']) {
        expect(
            find.descendant(
                of: _key('macpool-buy-bill'),
                matching: find.textContaining(w)),
            findsNothing,
            reason: w);
      }
      await h.tearDown(tester);
    });

    testWidgets('Alipay: an estimate before, the exact amount after',
        (tester) async {
      final h = await _start(tester, orders: [_usedUp()], alipay: true);
      await _openBuy(tester);
      expect(find.text(_zh[S.payAlipay]), findsOneWidget);
      expect(find.text(_zh[S.payCard]), findsOneWidget);
      // 590 * 7200 / 1000 = 4248.
      expect(
          tester.widget<Text>(_key('macpool-alipay-estimate')).data,
          '支付宝按 1 美元 = 7.20 元折算，约 ¥42.48。这是估算，准确金额以支付页面为准。');
      final pending = Completer<http.Response>();
      h.portal.on(_create, (_) => pending.future);
      await _pay(tester, 'alipay');
      expect(_key('macpool-pay-phase-creating'), findsOneWidget);
      // While creating: the estimate, marked as such.
      expect(tester.widget<Text>(_key('macpool-pay-total')).data,
          '约 ¥42.48');
      expect(_key('macpool-pay-estimate'), findsOneWidget);
      h.portal.json(_pay1, _payment(method: 'alipay', charge: 4250));
      pending.complete(jsonResponse(_created(method: 'alipay', charge: 4250), 201));
      await UiHarness.settle(tester);
      expect(_key('macpool-pay-waiting'), findsOneWidget);
      expect(tester.widget<Text>(_key('macpool-pay-total')).data, '¥42.50');
      expect(_key('macpool-pay-estimate'), findsNothing);
      expect(find.text('US\$5.90'), findsOneWidget, reason: 'the price');
      expect(find.text(_zh[S.methodAlipay]), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('English texts and amounts', (tester) async {
      final h = await _start(tester,
          orders: [_usedUp()], alipay: true, language: MacPoolLanguage.en);
      await _openBuy(tester);
      expect(find.text(_en[S.buyTitle]), findsOneWidget);
      expect(
          tester.widget<Text>(_key('macpool-alipay-estimate')).data,
          'Alipay charges about ¥42.48, at 7.20 CNY per USD. This is an '
          'estimate; the payment page shows the exact amount.');
      await h.tearDown(tester);
    });

    for (final (block, order, text) in [
      (
        'acceleration off',
        _order(hub: rdHubJson(on: false, traffic: null, packs: [])),
        S.blockAccelOff
      ),
      (
        'grace',
        _order(state: 'grace', hub: rdHubJson(packs: [])),
        S.blockGrace
      ),
      ('no packs', _order(hub: rdHubJson(packs: [])), S.blockNoPacks),
    ]) {
      testWidgets('blocked: $block says why', (tester) async {
        // The page itself, mounted directly (e.g. the order changed while
        // it was open).
        final h2 = await _start(tester, orders: [order]);
        await tester.pumpWidget(_buyPageOnly(h2));
        await UiHarness.settle(tester);
        expect(_key('macpool-buy-blocked'), findsOneWidget);
        expect(find.text(_zh[S.blockedTitle]), findsOneWidget);
        expect(find.text(_zh[text]), findsOneWidget);
        expect(_key('macpool-pay-card'), findsNothing);
        if (text == S.blockGrace) {
          expect(_key('macpool-buy-renew'), findsOneWidget);
        }
        await h2.tearDown(tester);
      });
    }

    testWidgets('stale list: buying waits for the connection, no failed click',
        (tester) async {
      final h = await _start(tester);
      await _openBuy(tester);
      expect(_btn(tester, 'macpool-pay-card').onPressed, isNotNull);
      h.portal.on('GET /api/orders', networkDown);
      h.portal.on('GET /api/me', networkDown);
      h.portal.on('GET /api/plans', networkDown);
      await h.machines.refresh();
      await UiHarness.settle(tester);
      expect(_key('macpool-buy-stale'), findsOneWidget);
      expect(find.text(_zh[S.buyStale]), findsOneWidget);
      expect(_btn(tester, 'macpool-pay-card').onPressed, isNull);
      await tester.tap(_key('macpool-pay-card'), warnIfMissed: false);
      await UiHarness.settle(tester);
      expect(h.portal.count(_create), 0);
      // Back: buttons work again.
      h.portal.standard(orders: [_order()]);
      await h.elapse(tester, const Duration(seconds: 5));
      expect(_key('macpool-buy-stale'), findsNothing);
      expect(_btn(tester, 'macpool-pay-card').onPressed, isNotNull);
      await h.tearDown(tester);
    });

    testWidgets('an unpaid payment in the order: continue or start a new one',
        (tester) async {
      final pending = {
        'id': 'pay-1',
        'url': _checkout('pay-1'),
        'purpose': 'rd_traffic',
        'amount_cents': 1190,
        'currency': 'USD',
        'rd_bytes': 100 * kGb,
      };
      final h = await _start(tester, orders: [_order(pending: pending)]);
      await _tap(tester, _key('macpool-details-$_id'));
      // Offered on the detail page.
      expect(_key('macpool-detail-unpaid'), findsOneWidget);
      expect(find.text('这台机器有一笔没有完成的付款：100 GB，US\$11.90。'),
          findsOneWidget);
      await _tap(tester, _key('macpool-detail-start-new'));
      // "Start a new one": the pack choice without the offer.
      expect(_key('macpool-buy-page'), findsOneWidget);
      expect(_key('macpool-buy-unpaid'), findsNothing);
      expect(_key('macpool-buy-packs'), findsOneWidget);
      await _tap(tester, _key('macpool-buy-back'));
      // From the buy entry: offered there too.
      await _tap(tester, _key('macpool-detail-buy-$_id'));
      expect(_key('macpool-buy-unpaid'), findsOneWidget);
      h.portal.json(
          _pay1,
          _payment()
            ..['rd_bytes'] = 100 * kGb
            ..['amount_cents'] = 1190);
      await _tap(tester, _key('macpool-buy-resume'));
      expect(h.portal.count(_pay1), 1);
      expect(h.portal.count(_create), 0, reason: 'nothing new is created');
      expect(h.opened.last.toString(), _checkout('pay-1'));
      expect(_key('macpool-pay-waiting'), findsOneWidget);
      expect(find.text('100 GB 远程桌面加速流量'), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('an unpaid Alipay payment shows the amount actually charged',
        (tester) async {
      final pending = {
        'id': 'pay-1',
        'url': _checkout('pay-1'),
        'purpose': 'rd_traffic',
        'amount_cents': 1190,
        'currency': 'USD',
        'rd_bytes': 100 * kGb,
        'method': 'alipay',
        'charge_amount_cents': 8568,
        'charge_currency': 'CNY',
      };
      final h = await _start(tester, orders: [_order(pending: pending)]);
      await _tap(tester, _key('macpool-details-$_id'));
      expect(
          find.text(_zh.f(S.unpaidNoteShort,
              {'item': '100 GB', 'amount': formatMoney(8568, 'CNY')})),
          findsOneWidget);
      await h.tearDown(tester);
    });
  });

  group('waiting for the payment (B6)', () {
    testWidgets('waiting, check now, then confirmed: totals refresh',
        (tester) async {
      final h = await _start(tester, orders: [_usedUp()]);
      await _openBuy(tester);
      h.portal.json(_create, _created());
      h.portal.json(_pay1, _payment());
      await _pay(tester, 'card');
      expect(h.opened.last.toString(), _checkout('pay-1'));
      expect(_key('macpool-pay-waiting'), findsOneWidget);
      expect(find.text(_zh[S.payWaitingTitle]), findsOneWidget);
      expect(find.text('50 GB 远程桌面加速流量'), findsOneWidget);
      expect(find.text(_zh[S.methodCard]), findsOneWidget);
      expect(tester.widget<Text>(_key('macpool-pay-total')).data, 'US\$5.90');
      // Open the page again.
      await _tap(tester, _key('macpool-pay-reopen'));
      expect(h.opened.where((u) => u.toString() == _checkout('pay-1')),
          hasLength(2));
      // "I have paid": reads at once.
      final reads = h.portal.count(_pay1);
      await _tap(tester, _key('macpool-pay-check-now'));
      expect(h.portal.count(_pay1), reads + 1);

      // Paid; the list read afterwards has the new total.
      h.portal.json(_pay1, _payment(state: 'confirmed'));
      h.portal.json('GET /api/orders',
          [_order(hub: rdHubJson(traffic: traffic(100, 150)))]);
      await h.elapse(tester, kPaymentPollInterval);
      expect(_key('macpool-pay-phase-confirmed'), findsOneWidget);
      expect(find.text(_zh[S.payConfirmedTitle]), findsOneWidget);
      // It had been cut off: it is let through again shortly.
      expect(_key('macpool-pay-cut-off'), findsOneWidget);
      expect(tester.widget<Text>(_key('macpool-pay-remaining')).data,
          '50.0 GB');
      expect(tester.widget<Text>(_key('macpool-pay-new-total')).data,
          '已用 100.0 GB / 共 150.0 GB');
      // It can connect again: offered.
      await _tap(tester, _key('macpool-pay-connect'));
      expect(h.connected, [_id]);
      await _tap(tester, _key('macpool-pay-done'));
      expect(_key('macpool-machine-detail'), findsOneWidget);
      expect(h.purchases.purchase(_id), isNull);
      await h.tearDown(tester);
    });

    testWidgets('the detail page shows a purchase under way', (tester) async {
      final h = await _start(tester, orders: [_usedUp()]);
      await _openBuy(tester);
      h.portal.json(_create, _created());
      h.portal.json(_pay1, _payment());
      await _pay(tester, 'card');
      await _tap(tester, _key('macpool-pay-later'));
      expect(_key('macpool-machine-detail'), findsOneWidget);
      expect(find.text('正在等待 50 GB 的付款结果。'), findsOneWidget);
      // Still waiting in the background.
      final reads = h.portal.count(_pay1);
      await h.elapse(tester, kPaymentPollInterval);
      expect(h.portal.count(_pay1), reads + 1);
      await _tap(tester, _key('macpool-detail-purchase-view'));
      expect(_key('macpool-pay-waiting'), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('pay another way buys again with the other method',
        (tester) async {
      final h = await _start(tester, orders: [_usedUp()], alipay: true);
      await _openBuy(tester);
      h.portal.json(_create, _created());
      h.portal.json(_pay1, _payment());
      await _pay(tester, 'card');
      expect(_key('macpool-pay-instead-card'), findsNothing);
      h.portal.json(_create, _created(id: 'pay-2', method: 'alipay', charge: 4250));
      h.portal.json(_pay2, _payment(id: 'pay-2', method: 'alipay', charge: 4250));
      await _tap(tester, _key('macpool-pay-instead-alipay'));
      expect(h.portal.of(_create).map((r) => jsonDecode(r.body)), [
        {'gb': 50, 'method': 'card'},
        {'gb': 50, 'method': 'alipay'},
      ]);
      expect(h.purchases.purchase(_id)!.paymentId, 'pay-2');
      expect(h.opened.last.toString(), _checkout('pay-2'));
      expect(find.text(_zh[S.methodAlipay]), findsOneWidget);
      expect(_key('macpool-pay-instead-card'), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('stop waiting goes back to the choice and stops reading',
        (tester) async {
      final h = await _start(tester);
      await _openBuy(tester);
      h.portal.json(_create, _created());
      h.portal.json(_pay1, _payment());
      await _pay(tester, 'card');
      expect(find.text(_zh[S.stopWaitingHint]), findsOneWidget);
      await _tap(tester, _key('macpool-pay-stop'));
      expect(_key('macpool-payment'), findsNothing);
      expect(_key('macpool-buy-packs'), findsOneWidget);
      final reads = h.portal.count(_pay1);
      await h.elapse(tester, kPaymentPollInterval * 3);
      expect(h.portal.count(_pay1), reads);
      await h.tearDown(tester);
    });

    testWidgets('a failed check keeps waiting and says so', (tester) async {
      final h = await _start(tester);
      await _openBuy(tester);
      h.portal.json(_create, _created());
      h.portal.on(_pay1, networkDown);
      await _pay(tester, 'card');
      await h.elapse(tester, kPaymentPollInterval);
      expect(_key('macpool-pay-check-failed'), findsOneWidget);
      expect(find.text(_zh[S.checkFailedNetwork]), findsOneWidget);
      expect(h.purchases.purchase(_id)!.phase, PurchasePhase.waiting);
      // The portal answers again.
      h.portal.json(_pay1, _payment());
      await h.elapse(tester, kPaymentPollInterval);
      expect(_key('macpool-pay-check-failed'), findsNothing);
      expect(_key('macpool-pay-waiting'), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('timed out: still pending, picked up later', (tester) async {
      final h = await _start(tester);
      await _openBuy(tester);
      h.portal.json(_create, _created());
      h.portal.json(_pay1, _payment());
      await _pay(tester, 'card');
      await h.elapse(tester, kPaymentPollTimeout);
      expect(_key('macpool-pay-phase-timedOut'), findsOneWidget);
      expect(find.text(_zh[S.payTimedOutBody]), findsOneWidget);
      // "Continue paying" opens the page and waits again.
      await _tap(tester, _key('macpool-pay-continue'));
      expect(_key('macpool-pay-waiting'), findsOneWidget);
      await h.elapse(tester, kPaymentPollTimeout);
      expect(_key('macpool-pay-phase-timedOut'), findsOneWidget);
      // Paid later: picked up with a list read.
      h.portal.json(_pay1, _payment(state: 'confirmed'));
      await h.elapse(tester, kOrdersPollInterval);
      expect(_key('macpool-pay-phase-confirmed'), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('failed: buy again', (tester) async {
      final h = await _start(tester);
      await _openBuy(tester);
      h.portal.json(_create, _created());
      h.portal.json(_pay1, _payment(state: 'failed'));
      await _pay(tester, 'card');
      await h.elapse(tester, kPaymentPollInterval);
      expect(_key('macpool-pay-phase-failed'), findsOneWidget);
      expect(find.text(_zh[S.payFailedBody]), findsOneWidget);
      await _tap(tester, _key('macpool-pay-again'));
      expect(_key('macpool-buy-packs'), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('the payment is gone', (tester) async {
      final h = await _start(tester);
      await _openBuy(tester);
      h.portal.json(_create, _created());
      h.portal.on(_pay1, (_) => errorResponse(404, 'no_such_payment'));
      await _pay(tester, 'card');
      await h.elapse(tester, kPaymentPollInterval);
      expect(_key('macpool-pay-phase-failed'), findsOneWidget);
      expect(find.text(_zh[S.payGoneBody]), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('the browser could not be opened: the link to copy',
        (tester) async {
      final copied = <String>[];
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      final h = await _start(tester);
      await _openBuy(tester);
      h.portal.json(_create, _created());
      h.portal.json(_pay1, _payment());
      h.openResult = false;
      await _pay(tester, 'card');
      expect(find.text(_zh[S.payBrowserTitle]), findsOneWidget);
      expect(find.text(_checkout('pay-1')), findsOneWidget);
      await _tap(tester, _key('macpool-pay-copy-link'));
      expect(copied, [_checkout('pay-1')]);
      expect(find.text(_zh[S.copied]), findsOneWidget);
      await tester.pump(MpCopyButton.confirmFor);
      await h.tearDown(tester);
    });

    for (final (status, code, error) in [
      (409, 'rd_pack_not_for_sale', S.rejectPackNotForSale),
      (409, 'rd_hub_not_on', S.rejectRdHubNotOn),
      (409, 'order_in_grace', S.rejectInGrace),
      (409, 'payment_method_unavailable', S.rejectMethodUnavailable),
      (409, 'rd_hub_unavailable', S.rejectRdHubUnavailable),
      (409, 'machine_not_in_service', S.rejectNotInService),
      (409, 'order_on_hold', S.rejectOnHold),
      (409, 'order_ending', S.rejectEnding),
      (409, 'order_moving', S.rejectMoving),
      (403, 'account_suspended', S.rejectSuspended),
      (502, 'payment_provider_error', S.rejectProviderError),
      (503, 'payments_unavailable', S.rejectPaymentsUnavailable),
      (404, 'no_such_order', S.rejectNoSuchOrder),
      (409, 'something_new', S.rejectOther),
    ]) {
      testWidgets('rejected: $code', (tester) async {
        final h = await _start(tester);
        await _openBuy(tester);
        h.portal.on(_create, (_) => errorResponse(status, code));
        await _pay(tester, 'card');
        expect(_key('macpool-pay-phase-rejected'), findsOneWidget);
        expect(find.text(_zh[S.payRejectedTitle]), findsOneWidget);
        expect(find.text(_zh[error]), findsOneWidget);
        await h.tearDown(tester);
      });
    }

    testWidgets('rejected without an answer: network, portal unavailable',
        (tester) async {
      final h = await _start(tester);
      await _openBuy(tester);
      h.portal.on(_create, networkDown);
      await _pay(tester, 'card');
      expect(find.text(_zh[S.rejectNetwork]), findsOneWidget);
      await _tap(tester, _key('macpool-pay-again'));
      h.portal.on(_create, gatewayDown);
      await _pay(tester, 'card');
      expect(find.text(_zh[S.rejectService]), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('a pack no longer offered is not sent', (tester) async {
      final h = await _start(tester);
      await _openBuy(tester);
      await _tap(tester, _key('macpool-pack-100'));
      // The list changes under the open page: only 50 GB on sale now; the
      // page falls back to it rather than sending a stale choice.
      h.portal.json('GET /api/orders', [
        _order(hub: rdHubJson(traffic: traffic(62.8, 100), packs: [
          {'gb': 50, 'cents': 590}
        ]))
      ]);
      await h.machines.refresh();
      await UiHarness.settle(tester);
      expect(tester.widget<Text>(_key('macpool-buy-total')).data, 'US\$5.90');
      h.portal.json(_create, _created());
      h.portal.json(_pay1, _payment());
      await _pay(tester, 'card');
      expect(jsonDecode(h.portal.of(_create).single.body)['gb'], 50);
      await h.tearDown(tester);
    });
  });
}

/// The buy page alone, for states the entries do not lead to.
Widget _buyPageOnly(UiHarness h) => MaterialApp(
      home: Theme(
        data: macPoolThemeData(Brightness.light),
        child: MacPoolStringsScope(
          strings: const MacPoolStrings(MacPoolLanguage.zh),
          child: SingleChildScrollView(
            child: TrafficPurchasePage(
              orderId: _id,
              machines: h.machines,
              purchases: h.purchases,
              links: h.links,
              now: h.now,
              onBack: () {},
              onConnect: (_) {},
            ),
          ),
        ),
      ),
    );
