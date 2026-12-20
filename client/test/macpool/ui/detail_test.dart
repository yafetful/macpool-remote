import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../api/fixtures.dart';
import '../state/harness.dart';
import 'ui_harness.dart';

// The machine detail page (design B2), the "use another tool" block, the
// acceleration confirmation (B3) and the portal pages. All values are fake.

const _zh = MacPoolStrings(MacPoolLanguage.zh);
const _webLink = 'POST /api/client/web-link';

Finder _key(String k) => find.byKey(ValueKey(k));

MpButton _btn(WidgetTester t, String key) => t.widget<MpButton>(_key(key));

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.tap(f);
  await UiHarness.settle(t);
}

/// Opens [id]'s detail page from the list.
Future<void> _open(WidgetTester t, String id) async {
  await _tap(t, _key('macpool-details-$id'));
  expect(_key('macpool-machine-detail'), findsOneWidget);
}

Future<void> _back(WidgetTester t) async {
  await _tap(t, _key('macpool-detail-back'));
  expect(_key('macpool-machine-list'), findsOneWidget);
}

/// Lets a dialog finish opening or closing.
Future<void> _dialogAnimation(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 300));
}

/// Records what goes to the clipboard.
List<String> _clipboard(WidgetTester tester) {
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
  return copied;
}

void _webLinks(FakePortal p) {
  var n = 0;
  p.on(_webLink, (_) {
    n++;
    return jsonResponse({
      'url': '$kBase/api/client/web?code=one-time-$n&next=x',
      'expires_in': 60,
    }, 201);
  });
}

/// The secrets of the fixtures' `access`.
const _passwords = ['fake-remote-password', 'fake-mac-password'];

Order _order(Map<String, dynamic> json) => Order.fromJson(json);

void main() {
  group('navigation', () {
    testWidgets('the order number is the short one, and so is the copy',
        (tester) async {
      await useWindow(tester, const Size(1100, 2000));
      final copied = _clipboard(tester);
      const id = 'ddcf6533-89d9-4c1e-9f00-1234567890ab';
      final h = await signedIn(tester, orders: [
        uiOrder(id: id)..['plan'] = 'standard'..['plan_name'] = null,
      ]);
      // The card: the short number, and the fixed name of `standard`.
      expect(find.text('DDCF6533'), findsOneWidget);
      expect(find.text('标准版'), findsWidgets);
      expect(find.text('standard'), findsNothing);
      await _open(tester, id);
      expect(find.text('DDCF6533'), findsOneWidget);
      expect(find.textContaining(id), findsNothing);
      await _tap(tester, find.bySemanticsLabel(_zh[S.copyOrderId]));
      expect(copied, ['DDCF6533']);
      await h.tearDown(tester);
    });

    testWidgets('list to detail and back; the name opens it too',
        (tester) async {
      await useWindow(tester, const Size(1100, 4000));
      final h = await signedIn(tester);
      await _open(tester, '167532d5-5f78-41bb-a418-7a3a2223ec5a');
      // The short order number (the first 8 characters, upper-cased).
      expect(find.text('167532D5'), findsOneWidget);
      expect(find.text('167532d5-5f78-41bb-a418-7a3a2223ec5a'), findsNothing);
      expect(find.text('大存储版'), findsWidgets);
      expect(_key('macpool-machine-list'), findsNothing);
      await _back(tester);
      await _tap(tester, _key('macpool-name-c30c88b7-cf10-46ba-a438-01335e314ed9'));
      expect(_key('macpool-machine-detail'), findsOneWidget);
      expect(find.text('C30C88B7'), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('"Use another tool" opens the details at the block',
        (tester) async {
      await useWindow(tester, const Size(1100, 4000));
      final h = await signedIn(tester);
      await _tap(tester, _key('macpool-other-854d2655-4162-409e-a406-471884cb6ea4'));
      expect(_key('macpool-machine-detail'), findsOneWidget);
      expect(_key('macpool-other-tools'), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('the page follows list refreshes', (tester) async {
      await useWindow(tester, const Size(1100, 2400));
      const id = '167532d5-5f78-41bb-a418-7a3a2223ec5a';
      final h = await signedIn(tester,
          orders: [uiOrder(id: id, hub: rdHubJson(traffic: traffic(62.8, 100)))]);
      await _open(tester, id);
      expect(find.text('已用 62.8 GB / 共 100.0 GB'), findsOneWidget);
      h.portal.json('GET /api/orders',
          [uiOrder(id: id, hub: rdHubJson(traffic: traffic(70.1, 100)))]);
      await h.elapse(tester, kOrdersPollInterval);
      expect(_key('macpool-machine-detail'), findsOneWidget);
      expect(find.text('已用 70.1 GB / 共 100.0 GB'), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('an order that leaves the list says so, with a way back',
        (tester) async {
      await useWindow(tester, const Size(1100, 2400));
      const id = '167532d5-5f78-41bb-a418-7a3a2223ec5a';
      final h = await signedIn(tester,
          orders: [uiOrder(id: id), uiOrder(id: 'c30c88b7-cf10-46ba-a438-01335e314ed9')]);
      await _open(tester, id);
      h.portal.json('GET /api/orders', [uiOrder(id: 'c30c88b7-cf10-46ba-a438-01335e314ed9')]);
      await h.machines.refresh();
      await UiHarness.settle(tester);
      expect(_key('macpool-detail-gone'), findsOneWidget);
      expect(find.text(_zh[S.orderGoneTitle]), findsOneWidget);
      expect(find.text('fake-remote-password'), findsNothing);
      await _tap(tester, find.text(_zh[S.backToList]).last);
      expect(_key('macpool-machine-list'), findsOneWidget);
      expect(_key('macpool-machine-c30c88b7-cf10-46ba-a438-01335e314ed9'), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('signing out leaves the detail page', (tester) async {
      await useWindow(tester, const Size(1100, 2400));
      final h = await signedIn(tester, orders: [uiOrder(id: '74de2e37-b1cd-4698-a171-5f478452096f')]);
      await _open(tester, '74de2e37-b1cd-4698-a171-5f478452096f');
      await h.session.signOut();
      await UiHarness.settle(tester);
      expect(_key('macpool-sign-in'), findsOneWidget);
      h.portal.json(kTokenPath, approvedJson());
      await _tap(tester, find.text(_zh[S.signIn]));
      await h.elapse(tester, const Duration(seconds: 2));
      expect(_key('macpool-machine-list'), findsOneWidget);
      expect(_key('macpool-machine-detail'), findsNothing);
      await h.tearDown(tester);
    });
  });

  group('blocks follow MachineView', () {
    testWidgets('every status: blocks, connect, nothing from access when none',
        (tester) async {
      await useWindow(tester, const Size(1100, 4000));
      final h = await signedIn(tester);
      final ids = [
        for (final e in h.machines.entries)
          if (e.isCurrent || e.view.status == MachineStatus.history) e.id
      ];
      expect(ids, hasLength(21));
      for (final id in ids) {
        final e = h.machines.entry(id)!;
        final v = e.view;
        await _open(tester, id);
        final why = '$id ${v.status.name}';
        expect(tester.takeException(), isNull, reason: why);
        expect(_key('macpool-other-tools'),
            v.otherTools == OtherTools.none ? findsNothing : findsOneWidget,
            reason: why);
        expect(_key('macpool-tool-uu'),
            v.otherTools == OtherTools.none ? findsNothing : findsOneWidget,
            reason: why);
        expect(
            _key('macpool-tool-rustdesk'),
            v.otherTools == OtherTools.uuAndRustDesk
                ? findsOneWidget
                : findsNothing,
            reason: why);
        expect(_key('macpool-detail-acceleration'),
            v.showToggle ? findsOneWidget : findsNothing,
            reason: why);
        final access = e.order.usableAccess;
        expect(_key('macpool-mac-login'),
            access == null ? findsNothing : findsOneWidget,
            reason: why);
        if (access == null) {
          for (final value in kSecretValues) {
            expect(find.textContaining(value), findsNothing, reason: why);
          }
        }
        switch (v.status) {
          case MachineStatus.canConnect:
            expect(_btn(tester, 'macpool-detail-connect').onPressed, isNotNull,
                reason: why);
          case MachineStatus.moving:
          case MachineStatus.onHold:
          case MachineStatus.reconfiguring:
          case MachineStatus.noAccess:
            expect(_btn(tester, 'macpool-detail-connect').onPressed, isNull,
                reason: why);
          default:
            expect(_key('macpool-detail-connect'), findsNothing, reason: why);
        }
        if (v.showToggle) {
          final sw = tester
              .widget<MpSwitch>(_key('macpool-detail-accel-$id'));
          expect(sw.onChanged != null, v.toggleEnabled, reason: why);
        }
        // Every page has the rental facts and the portal pages.
        expect(_key('macpool-detail-rental'), findsOneWidget, reason: why);
        expect(_key('macpool-detail-operations'), findsOneWidget, reason: why);
        if (v.status != MachineStatus.canConnect) {
          expect(_key('macpool-detail-notes'), findsOneWidget, reason: why);
        }
        await _back(tester);
      }
      await h.tearDown(tester);
    });

    testWidgets('connect calls back with the order', (tester) async {
      await useWindow(tester, const Size(1100, 2400));
      final h = await signedIn(tester, orders: [uiOrder(id: '74de2e37-b1cd-4698-a171-5f478452096f')]);
      await _open(tester, '74de2e37-b1cd-4698-a171-5f478452096f');
      await _tap(tester, _key('macpool-detail-connect'));
      expect(h.connected, ['74de2e37-b1cd-4698-a171-5f478452096f']);
      await h.tearDown(tester);
    });

    testWidgets('acceleration off: the switch is offered above the tools',
        (tester) async {
      await useWindow(tester, const Size(1100, 2400));
      final h = await signedIn(tester, orders: [
        uiOrder(id: '74de2e37-b1cd-4698-a171-5f478452096f', hub: rdHubJson(on: false, traffic: null, giftGb: 100)),
      ]);
      await _open(tester, '74de2e37-b1cd-4698-a171-5f478452096f');
      expect(find.text(_zh[S.noteAccelOff]), findsOneWidget);
      expect(find.text(_zh.f(S.giftOnFirst, {'gb': 100})), findsOneWidget);
      final panel = tester.getTopLeft(_key('macpool-detail-acceleration'));
      final tools = tester.getTopLeft(_key('macpool-other-tools'));
      expect(panel.dy, lessThan(tools.dy));
      expect(
          _btn(tester, 'macpool-detail-turn-on-74de2e37-b1cd-4698-a171-5f478452096f').onPressed, isNotNull);
      await h.tearDown(tester);
    });

    testWidgets('UU first, RustDesk second, with download links',
        (tester) async {
      await useWindow(tester, const Size(1100, 2400));
      final h = await signedIn(tester, orders: [
        uiOrder(id: '74de2e37-b1cd-4698-a171-5f478452096f', withHub: false),
      ]);
      await _open(tester, '74de2e37-b1cd-4698-a171-5f478452096f');
      final uu = tester.getTopLeft(_key('macpool-tool-uu'));
      final rd = tester.getTopLeft(_key('macpool-tool-rustdesk'));
      expect(uu.dy, lessThan(rd.dy));
      expect(find.text(_zh[S.rustdeskHint]), findsOneWidget);
      await _tap(tester, find.text('下载 UU 远程'));
      await _tap(tester, find.text('下载官方 RustDesk'));
      expect(h.downloads,
          ['https://uu.example.com/', 'https://rustdesk.example.com/']);
      await h.tearDown(tester);
    });

    testWidgets('buying traffic follows the offer, not only an empty quota',
        (tester) async {
      await useWindow(tester, const Size(1100, 2400));
      final orders = [
        uiOrder(
            id: 'de8f77fa-1336-428f-ab54-335600f502f9',
            hub: rdHubJson(traffic: traffic(100, 100, exhausted: true))),
        uiOrder(id: '6037ee94-64ce-4796-af2b-35ca14e8753c', hub: rdHubJson(traffic: traffic(10, 100))),
      ];
      final h = await signedIn(tester, orders: orders);
      await _open(tester, 'de8f77fa-1336-428f-ab54-335600f502f9');
      expect(find.text(_zh[S.noteExhausted]), findsOneWidget);
      // Used up: the main action.
      expect(_btn(tester, 'macpool-detail-buy-de8f77fa-1336-428f-ab54-335600f502f9').kind, ButtonKind.primary);
      await _tap(tester, _key('macpool-detail-buy-de8f77fa-1336-428f-ab54-335600f502f9'));
      expect(_key('macpool-buy-page'), findsOneWidget);
      await _tap(tester, _key('macpool-buy-back'));
      await _back(tester);
      // Traffic left: still possible (the previous slice greyed it out).
      await _open(tester, '6037ee94-64ce-4796-af2b-35ca14e8753c');
      final ok = _btn(tester, 'macpool-detail-buy-6037ee94-64ce-4796-af2b-35ca14e8753c');
      expect(ok.onPressed, isNotNull);
      expect(ok.kind, ButtonKind.soft);
      await h.tearDown(tester);
    });

    testWidgets('on hold: the reason, no access, no tools', (tester) async {
      await useWindow(tester, const Size(1100, 2400));
      final h = await signedIn(tester, orders: [
        uiOrder(id: '74de2e37-b1cd-4698-a171-5f478452096f', onHold: true, holdReason: 'machine_unenrolled'),
      ]);
      await _open(tester, '74de2e37-b1cd-4698-a171-5f478452096f');
      expect(find.text(_zh[S.holdUnenrolled]), findsOneWidget);
      expect(_key('macpool-mac-login'), findsNothing);
      expect(_key('macpool-other-tools'), findsNothing);
      for (final v in kSecretValues) {
        expect(find.textContaining(v), findsNothing);
      }
      await h.tearDown(tester);
    });
  });

  group('secrets', () {
    testWidgets('masked until revealed, also in semantics; copy puts the value',
        (tester) async {
      await useWindow(tester, const Size(1100, 2400));
      final copied = _clipboard(tester);
      final semantics = tester.ensureSemantics();
      final h = await signedIn(tester, orders: [
        uiOrder(id: '74de2e37-b1cd-4698-a171-5f478452096f', hub: rdHubJson(on: false, traffic: null)),
      ]);
      await _open(tester, '74de2e37-b1cd-4698-a171-5f478452096f');
      for (final p in _passwords) {
        expect(find.textContaining(p), findsNothing);
        expect(find.bySemanticsLabel(RegExp(RegExp.escape(p))), findsNothing);
      }
      // Three masked passwords: UU, RustDesk, the Mac.
      expect(find.text(MpCredentialRow.mask), findsNWidgets(3));
      // Identifiers are shown.
      expect(find.text('UU-TEST-0001'), findsOneWidget);
      expect(find.text('RD-TEST-0001'), findsOneWidget);
      expect(find.text('test-user'), findsOneWidget);
      // Copy works without revealing.
      final uu = _key('macpool-tool-uu');
      final rd = _key('macpool-tool-rustdesk');
      final mac = _key('macpool-mac-login');
      Finder within(Finder group, String label) =>
          find.descendant(of: group, matching: find.bySemanticsLabel(label));
      await _tap(tester, within(uu, '复制长期密码'));
      await _tap(tester, within(uu, '复制设备代码'));
      await _tap(tester, within(rd, '复制ID'));
      await _tap(tester, within(mac, '复制登录密码'));
      await _tap(tester, within(mac, '复制用户名'));
      expect(copied, [
        'fake-remote-password',
        'UU-TEST-0001',
        'RD-TEST-0001',
        'fake-mac-password',
        'test-user',
      ]);
      expect(find.text(_zh[S.copied]), findsWidgets);
      expect(find.textContaining('fake-'), findsNothing);
      await tester.pump(MpCopyButton.confirmFor);
      expect(find.text(_zh[S.copied]), findsNothing);
      // Reveal one: only that one shows.
      await _tap(tester, within(mac, _zh[S.showPassword]));
      expect(find.text('fake-mac-password'), findsOneWidget);
      expect(find.text('fake-remote-password'), findsNothing);
      await _tap(tester, within(mac, _zh[S.hidePassword]));
      expect(find.text('fake-mac-password'), findsNothing);
      // No widget describes itself with a secret.
      for (final w in tester.allWidgets) {
        if (w is MpCredentialRow || w is MpCopyButton) {
          final d = w.toString();
          for (final v in kSecretValues) {
            expect(d, isNot(contains(v)));
          }
        }
      }
      semantics.dispose();
      await h.tearDown(tester);
    });
  });

  group('acceleration dialog', () {
    test('the variant comes from rd_hub', () {
      AccelerationConfirmKind kind(Map<String, dynamic> hub,
              {bool on = true, bool canBuy = true}) =>
          accelerationConfirmOf(_order(uiOrder(id: '74de2e37-b1cd-4698-a171-5f478452096f', hub: hub)),
              on: on, canBuy: canBuy);
      expect(kind(rdHubJson(on: false, giftGb: 100, traffic: null)),
          AccelerationConfirmKind.onGift);
      expect(kind(rdHubJson(on: false, traffic: traffic(62.8, 100))),
          AccelerationConfirmKind.onRemaining);
      expect(kind(rdHubJson(on: false, giftGb: 0, traffic: null)),
          AccelerationConfirmKind.onNoTraffic);
      expect(
          kind(rdHubJson(on: false, giftGb: 0, traffic: null), canBuy: false),
          AccelerationConfirmKind.onNoTrafficCannotBuy);
      expect(
          kind(rdHubJson(
              on: false, traffic: traffic(100, 100, exhausted: true))),
          AccelerationConfirmKind.onNoTraffic);
      expect(kind(rdHubJson(on: false, traffic: null)),
          AccelerationConfirmKind.onUnmetered);
      expect(kind(rdHubJson(traffic: traffic(62.8, 100)), on: false),
          AccelerationConfirmKind.off);
      expect(kind(rdHubJson(traffic: null), on: false),
          AccelerationConfirmKind.off);
      expect(
          kind(rdHubJson(traffic: traffic(100, 100, exhausted: true)),
              on: false),
          AccelerationConfirmKind.offExhausted);
      expect(kind(rdHubJson(giftGb: 0, traffic: traffic(0, 0)), on: false),
          AccelerationConfirmKind.offExhausted);
    });

    Future<void> variant(
      WidgetTester tester, {
      required Map<String, dynamic> hub,
      required AccelerationConfirmKind expected,
      required List<String> texts,
      String state = 'active',
      bool plansOpen = true,
      bool fromList = false,
    }) async {
      await useWindow(tester, const Size(1100, 2400));
      final h = await signedIn(tester,
          orders: [
            uiOrder(
                id: '74de2e37-b1cd-4698-a171-5f478452096f',
                state: state,
                graceEnds: state == 'grace'
                    ? UiHarness.t0.add(const Duration(days: 2))
                    : null,
                expires: UiHarness.t0.add(const Duration(days: 20)),
                hub: hub)
          ],
          configure: (p) => p.json('GET /api/plans', plansJson(open: plansOpen)));
      if (fromList) {
        await tester.tap(_key('macpool-accel-74de2e37-b1cd-4698-a171-5f478452096f'));
      } else {
        await _open(tester, '74de2e37-b1cd-4698-a171-5f478452096f');
        await tester.tap(_key('macpool-detail-accel-74de2e37-b1cd-4698-a171-5f478452096f'));
      }
      await _dialogAnimation(tester);
      expect(_key('macpool-accel-dialog'), findsOneWidget);
      expect(_key('macpool-accel-variant-${expected.name}'), findsOneWidget);
      // The restart is always mentioned.
      expect(
          find.descendant(
              of: _key('macpool-accel-dialog'),
              matching: find.text(_zh[S.dlgRestart])),
          findsOneWidget);
      for (final t in texts) {
        expect(
            find.descendant(
                of: _key('macpool-accel-dialog'), matching: find.text(t)),
            findsOneWidget,
            reason: t);
      }
      // Cancel: nothing is sent.
      await tester.tap(_key('macpool-accel-cancel'));
      await _dialogAnimation(tester);
      expect(_key('macpool-accel-dialog'), findsNothing);
      expect(h.portal.count('POST /api/orders/74de2e37-b1cd-4698-a171-5f478452096f/rd-hub'), 0);
      expect(h.toggles, isEmpty);
      await h.tearDown(tester);
    }

    testWidgets('turning on with a gift', (tester) async {
      await variant(tester,
          hub: rdHubJson(on: false, giftGb: 100, traffic: null),
          expected: AccelerationConfirmKind.onGift,
          texts: [
            _zh[S.dlgOnTitle],
            _zh[S.dlgOnUseMpr],
            _zh[S.dlgTiming],
            _zh.f(S.dlgGift, {'gb': 100}),
          ]);
    });

    testWidgets('turning on with traffic left', (tester) async {
      await variant(tester,
          hub: rdHubJson(on: false, traffic: traffic(62.8, 100)),
          expected: AccelerationConfirmKind.onRemaining,
          texts: [_zh.f(S.dlgRemaining, {'remaining': '37.2 GB'})]);
    });

    testWidgets('turning on without gift or traffic (weekly)', (tester) async {
      await variant(tester,
          hub: rdHubJson(on: false, giftGb: 0, traffic: null),
          expected: AccelerationConfirmKind.onNoTraffic,
          texts: [_zh[S.dlgNoTraffic]]);
    });

    testWidgets('turning on without traffic: packs on sale, from the lowest',
        (tester) async {
      await variant(tester,
          hub: rdHubJson(on: false, giftGb: 0, traffic: null, packs: [],
              packsOnSale: [
                {'gb': 100, 'cents': 1190},
                {'gb': 50, 'cents': 590},
              ]),
          expected: AccelerationConfirmKind.onNoTraffic,
          texts: [
            _zh.f(S.dlgNoTrafficFrom, {'price': formatMoney(590, 'USD')})
          ]);
    });

    testWidgets('turning on without traffic: nothing on sale at this site',
        (tester) async {
      // Payments are open and the order is not in grace: packs_on_sale
      // alone decides.
      await variant(tester,
          hub: rdHubJson(
              on: false, giftGb: 0, traffic: null, packs: [], packsOnSale: []),
          expected: AccelerationConfirmKind.onNoTrafficCannotBuy,
          texts: [_zh[S.dlgNoTrafficNoBuy]]);
    });

    testWidgets('turning on without traffic while payments are closed',
        (tester) async {
      await variant(tester,
          hub: rdHubJson(on: false, giftGb: 0, traffic: null),
          plansOpen: false,
          expected: AccelerationConfirmKind.onNoTrafficCannotBuy,
          texts: [_zh[S.dlgNoTrafficNoBuy]]);
    });

    testWidgets('turning on without traffic in the grace period',
        (tester) async {
      await variant(tester,
          hub: rdHubJson(on: false, giftGb: 0, traffic: null),
          state: 'grace',
          expected: AccelerationConfirmKind.onNoTrafficCannotBuy,
          texts: [_zh[S.dlgNoTrafficNoBuy]]);
    });

    testWidgets('turning on where traffic is not metered', (tester) async {
      await variant(tester,
          hub: rdHubJson(on: false, traffic: null),
          expected: AccelerationConfirmKind.onUnmetered,
          texts: [_zh[S.unmetered]]);
    });

    testWidgets('turning off, from the list', (tester) async {
      await variant(tester,
          hub: rdHubJson(traffic: traffic(62.8, 100)),
          fromList: true,
          expected: AccelerationConfirmKind.off,
          texts: [_zh[S.dlgOffTitle], _zh[S.dlgOffNoMpr], _zh[S.dlgOffKept]]);
    });

    testWidgets('turning off with the traffic used up', (tester) async {
      await variant(tester,
          hub: rdHubJson(traffic: traffic(100, 100, exhausted: true)),
          expected: AccelerationConfirmKind.offExhausted,
          texts: [
            _zh[S.dlgOffExhaustedTitle],
            _zh[S.dlgOffExhaustedLead],
            _zh[S.dlgOffKept],
          ]);
    });

    testWidgets('confirm switches, shows progress, then says it settled',
        (tester) async {
      await useWindow(tester, const Size(1100, 2400));
      const id = '74de2e37-b1cd-4698-a171-5f478452096f';
      final h = await signedIn(tester, orders: [
        uiOrder(id: id, hub: rdHubJson(on: false, giftGb: 100, traffic: null)),
      ]);
      h.portal.json('POST /api/orders/$id/rd-hub', {'order_id': id, 'on': true},
          202);
      h.portal.json(
          'GET /api/orders/$id',
          uiOrder(
              id: id,
              hub: rdHubJson(settled: false, traffic: traffic(0, 100))));
      await _open(tester, id);
      await tester.tap(_key('macpool-detail-turn-on-$id'));
      await _dialogAnimation(tester);
      await tester.tap(_key('macpool-accel-confirm'));
      await _dialogAnimation(tester);
      await UiHarness.settle(tester);
      expect(_key('macpool-accel-dialog'), findsNothing);
      expect(h.portal.of('POST /api/orders/$id/rd-hub').map((r) => jsonDecode(r.body)),
          [
            {'on': true}
          ]);
      expect(h.toggles, [(id, true)]);
      expect(find.text(_zh[S.turningOn]), findsOneWidget);
      expect(
          tester.widget<MpSwitch>(_key('macpool-detail-accel-$id')).onChanged,
          isNull);

      h.portal.json('GET /api/orders/$id',
          uiOrder(id: id, hub: rdHubJson(traffic: traffic(0, 100))));
      await h.elapse(tester, kRdHubSettlePollInterval);
      await h.elapse(tester, kRdHubSettlePollInterval);
      expect(find.text(_zh[S.settledOn]), findsOneWidget);
      expect(_btn(tester, 'macpool-detail-connect').onPressed, isNotNull);
      // Dismissed, the message goes.
      await _tap(
          tester,
          find.descendant(
              of: _key('macpool-detail-progress'),
              matching: find.bySemanticsLabel(_zh[S.dismiss])));
      expect(find.text(_zh[S.settledOn]), findsNothing);
      await h.tearDown(tester);
    });

    testWidgets('changed elsewhere while waiting: shown as read, neutrally',
        (tester) async {
      await useWindow(tester, const Size(1100, 2400));
      const id = '74de2e37-b1cd-4698-a171-5f478452096f';
      final h = await signedIn(tester, orders: [
        uiOrder(id: id, hub: rdHubJson(on: false, giftGb: 100, traffic: null)),
      ]);
      h.portal.json('POST /api/orders/$id/rd-hub', {'order_id': id, 'on': true},
          202);
      // Support switched it off again before the first read.
      h.portal.json('GET /api/orders/$id',
          uiOrder(id: id, hub: rdHubJson(on: false, giftGb: 100, traffic: null)));
      await _open(tester, id);
      await tester.tap(_key('macpool-detail-turn-on-$id'));
      await _dialogAnimation(tester);
      await tester.tap(_key('macpool-accel-confirm'));
      await _dialogAnimation(tester);
      await UiHarness.settle(tester);
      await h.elapse(tester, kRdHubSettlePollInterval);
      expect(
          find.descendant(
              of: _key('macpool-detail-progress'),
              matching: find.text(_zh[S.switchChangedElsewhere])),
          findsOneWidget);
      expect(find.text(_zh[S.settledOn]), findsNothing);
      final sw = tester.widget<MpSwitch>(_key('macpool-detail-accel-$id'));
      expect(sw.value, isFalse);
      expect(sw.onChanged, isNotNull);
      await h.tearDown(tester);
    });

    testWidgets('a refused switch shows why on the page', (tester) async {
      await useWindow(tester, const Size(1100, 2400));
      const id = '74de2e37-b1cd-4698-a171-5f478452096f';
      final h = await signedIn(tester, orders: [uiOrder(id: id)]);
      h.portal.on('POST /api/orders/$id/rd-hub',
          (_) => errorResponse(409, 'order_ending'));
      await _open(tester, id);
      await tester.tap(_key('macpool-detail-accel-$id'));
      await _dialogAnimation(tester);
      await tester.tap(_key('macpool-accel-confirm'));
      await _dialogAnimation(tester);
      await UiHarness.settle(tester);
      expect(
          find.descendant(
              of: _key('macpool-detail-progress'),
              matching: find.text(_zh[S.accelErrorEnding])),
          findsOneWidget);
      await h.tearDown(tester);
    });
  });

  group('portal pages', () {
    testWidgets('each entry asks for its documented page', (tester) async {
      await useWindow(tester, const Size(1100, 2400));
      const id = '74de2e37-b1cd-4698-a171-5f478452096f';
      final h = await signedIn(tester,
          orders: [uiOrder(id: id)], configure: _webLinks);
      await _open(tester, id);
      final expected = {
        'order': WebPaths.order(id),
        'software': WebPaths.software(id),
        'ssh-key': WebPaths.sshKey(id),
        'vpn-key': WebPaths.vpnKey(id),
        'egress': WebPaths.egress(id),
        'billing': WebPaths.billing,
        'devices': WebPaths.devices,
        'reinstall': WebPaths.reinstall(id),
        'end': WebPaths.end(id),
        'renew': WebPaths.renew(id),
      };
      for (final e in expected.entries) {
        await _tap(tester, _key('macpool-op-${e.key}'));
      }
      expect(
          h.portal.of(_webLink).map((r) => jsonDecode(r.body)['path']),
          expected.values.toList());
      expect(h.opened, hasLength(expected.length));
      expect(_key('macpool-portal-failure'), findsNothing);
      // Nothing beyond the documented pages, e.g. no restart.
      expect(find.textContaining('重启'), findsNothing);
      await h.tearDown(tester);
    });

    testWidgets('queued: leave the queue; moving: nothing', (tester) async {
      await useWindow(tester, const Size(1100, 2400));
      final h = await signedIn(tester, orders: [
        uiOrder(id: 'aa824841-bf19-430a-a1c6-227239f84438', state: 'queued', withAccess: false, withHub: false),
        uiOrder(id: '529fa684-2b93-41c2-a823-be3c4aa33f92', moving: true),
      ], configure: _webLinks);
      await _open(tester, 'aa824841-bf19-430a-a1c6-227239f84438');
      expect(find.text(_zh[S.opLeaveQueue]), findsOneWidget);
      expect(_key('macpool-op-reinstall'), findsNothing);
      await _tap(tester, _key('macpool-op-end'));
      expect(jsonDecode(h.portal.of(_webLink).single.body)['path'],
          WebPaths.end('aa824841-bf19-430a-a1c6-227239f84438'));
      await _back(tester);
      await _open(tester, '529fa684-2b93-41c2-a823-be3c4aa33f92');
      expect(find.text(_zh[S.opsMoving]), findsOneWidget);
      expect(_key('macpool-op-order'), findsNothing);
      expect(_key('macpool-op-renew'), findsNothing);
      await h.tearDown(tester);
    });

    testWidgets('offline: offers opening without signing in', (tester) async {
      await useWindow(tester, const Size(1100, 2400));
      const id = '74de2e37-b1cd-4698-a171-5f478452096f';
      final h = await signedIn(tester, orders: [uiOrder(id: id)],
          configure: (p) => p.on(_webLink, networkDown));
      await _open(tester, id);
      await _tap(tester, _key('macpool-op-ssh-key'));
      expect(_key('macpool-portal-failure'), findsOneWidget);
      expect(find.text(_zh[S.portalOffline]), findsOneWidget);
      expect(h.opened, isEmpty);
      await _tap(tester, _key('macpool-open-without-sign-in'));
      expect(h.opened.single.toString(), '$kBase/orders/$id#ssh-key');
      expect(_key('macpool-portal-failure'), findsNothing);
      await h.tearDown(tester);
    });

    testWidgets('the browser could not be opened: the plain address',
        (tester) async {
      await useWindow(tester, const Size(1100, 2400));
      final copied = _clipboard(tester);
      const id = '74de2e37-b1cd-4698-a171-5f478452096f';
      final h = await signedIn(tester,
          orders: [uiOrder(id: id)], configure: _webLinks);
      h.openResult = false;
      await _open(tester, id);
      await _tap(tester, _key('macpool-op-renew'));
      expect(_key('macpool-portal-failure'), findsOneWidget);
      expect(find.text(_zh[S.openFailed]), findsOneWidget);
      // The plain page, never the one-time link.
      expect(find.text('$kBase/orders/$id/renew'), findsOneWidget);
      expect(find.textContaining('one-time'), findsNothing);
      await _tap(tester, find.text(_zh[S.copy]));
      expect(copied, ['$kBase/orders/$id/renew']);
      // Shown in the block it was opened from.
      expect(
          find.descendant(
              of: _key('macpool-detail-rental'),
              matching: _key('macpool-portal-failure')),
          findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('a refused page without fallback says it cannot be opened',
        (tester) async {
      await useWindow(tester, const Size(1100, 2400));
      final h = await signedIn(tester,
          orders: [uiOrder(id: '74de2e37-b1cd-4698-a171-5f478452096f')],
          configure: (p) =>
              p.on(_webLink, (_) => errorResponse(422, 'invalid_path')));
      await _open(tester, '74de2e37-b1cd-4698-a171-5f478452096f');
      await _tap(tester, _key('macpool-op-egress'));
      expect(find.text(_zh[S.portalInvalid]), findsOneWidget);
      expect(_key('macpool-open-without-sign-in'), findsNothing);
      await h.tearDown(tester);
    });
  });

  group('portal unreachable', () {
    testWidgets('cached order, banner, connect works, the rest waits',
        (tester) async {
      await useWindow(tester, const Size(1100, 2400));
      final copied = _clipboard(tester);
      const id = '74de2e37-b1cd-4698-a171-5f478452096f';
      final h = await signedIn(tester, orders: [uiOrder(id: id)]);
      await _open(tester, id);
      h.portal.on('GET /api/orders', networkDown);
      h.portal.on('GET /api/me', networkDown);
      h.portal.on('GET /api/plans', networkDown);
      h.clock = h.clock.add(const Duration(minutes: 12));
      await h.machines.refresh();
      await UiHarness.settle(tester);

      expect(h.machines.isStale, isTrue);
      expect(_key('macpool-machine-detail'), findsOneWidget);
      expect(_key('macpool-stale-banner'), findsOneWidget);
      expect(find.text(_zh[S.staleNetwork]), findsOneWidget);
      expect(_btn(tester, 'macpool-detail-connect').onPressed, isNotNull);
      await _tap(tester, _key('macpool-detail-connect'));
      expect(h.connected, [id]);
      expect(tester.widget<MpSwitch>(_key('macpool-detail-accel-$id')).onChanged,
          isNull);
      expect(_key('macpool-detail-accel-stale'), findsOneWidget);
      for (final op in ['order', 'ssh-key', 'end', 'renew']) {
        expect(_btn(tester, 'macpool-op-$op').onPressed, isNull, reason: op);
      }
      expect(_key('macpool-ops-stale'), findsOneWidget);
      // The cached login can still be copied.
      await _tap(
          tester,
          find.descendant(
              of: _key('macpool-mac-login'),
              matching: find.bySemanticsLabel('复制登录密码')));
      expect(copied, ['fake-mac-password']);
      await h.tearDown(tester);
    });
  });
}
