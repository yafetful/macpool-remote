import 'package:flutter/material.dart';
import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/state/state.dart';
import 'package:flutter_hbb/macpool/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../api/fixtures.dart';
import '../state/harness.dart';
import 'ui_harness.dart';

// "Could not connect" / "the session ended" over the detail page (designs
// B4, B11) and "connect with a device code" (B9). All values are fake.

const _zh = MacPoolStrings(MacPoolLanguage.zh);
const _id = '167532d5-5f78-41bb-a418-7a3a2223ec5a';
const _peer = '862419305';

Finder _key(String k) => find.byKey(ValueKey(k));

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.tap(f);
  await UiHarness.settle(t);
}

Future<void> _dialogAnimation(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 300));
}

Map<String, dynamic> _machine({Map<String, dynamic>? hub}) => uiOrder(
    id: _id,
    expires: DateTime(2027, 1, 18, 18),
    hub: hub ?? rdHubJson(traffic: traffic(62.8, 100)));

Map<String, dynamic> _exhausted() =>
    _machine(hub: rdHubJson(traffic: traffic(100, 100, exhausted: true)));

Future<UiHarness> _signedIn(WidgetTester t,
    {void Function(FakePortal p)? configure,
    Size size = const Size(1100, 900)}) async {
  await useWindow(t, size);
  return signedIn(t, orders: [_machine()], configure: configure);
}

/// A session to [_id] that failed with [text], the order reading as [read]
/// (null: as in the list); then its window is closed. [recheck]: the
/// minute until the second read passes before the window is closed.
Future<void> _fail(WidgetTester t, UiHarness h,
    {Map<String, dynamic>? read,
    String type = 'error',
    String text = 'Reset by the peer',
    bool connected = false,
    bool recheck = false}) async {
  h.portal.json('GET /api/orders/$_id', read ?? _machine());
  h.outcomes.sessionStarted(_peer, orderId: _id);
  if (connected) h.outcomes.handle(const SessionEvent.connected(_peer));
  h.outcomes.handle(SessionEvent.error(_peer,
      type: type, title: 'Connection Error', text: text, connected: connected));
  await UiHarness.settle(t);
  if (recheck) await h.elapse(t, kExhaustedRecheckDelay);
  expect(h.outcomes.handle(SessionEvent.closed(_peer, connected: connected)),
      isTrue);
  await UiHarness.settle(t);
}

/// Every text in the panel.
List<String> _panelTexts(WidgetTester t) => t
    .widgetList<Text>(find.descendant(
        of: _key('macpool-outcome'), matching: find.byType(Text)))
    .map((w) => w.data ?? w.textSpan?.toPlainText() ?? '')
    .toList();

void main() {
  group('traffic used up', () {
    testWidgets('over the detail page: buy, UU Remote, turn off',
        (tester) async {
      final h = await _signedIn(tester);
      await _fail(tester, h, read: _exhausted());
      expect(_key('macpool-machine-detail'), findsOneWidget);
      expect(_key('macpool-outcome-reason-trafficExhausted'), findsOneWidget);
      expect(find.text(_zh[S.outcomeFailedTitle]), findsOneWidget);
      expect(find.text(_zh[S.outcomeExhausted]), findsOneWidget);
      expect(find.text(_zh[S.outcomeExhaustedBuy]), findsOneWidget);
      expect(_key('macpool-outcome-buy'), findsOneWidget);
      expect(_key('macpool-outcome-uu'), findsOneWidget);
      expect(_key('macpool-outcome-turn-off'), findsOneWidget);

      await _tap(tester, _key('macpool-outcome-buy'));
      expect(h.outcomes.current, isNull);
      expect(_key('macpool-outcome'), findsNothing);
      expect(_key('macpool-buy-$_id'), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('nothing to buy: UU Remote first, contact support',
        (tester) async {
      final h = await _signedIn(tester,
          configure: (p) => p.json('GET /api/plans', plansJson(open: false)));
      await _fail(tester, h, read: _exhausted());
      expect(_key('macpool-outcome-buy'), findsNothing);
      expect(find.text(_zh[S.outcomeExhaustedNoBuy]), findsOneWidget);
      expect(tester.widget<MpButton>(_key('macpool-outcome-uu')).kind,
          ButtonKind.primary);
      expect(_key('macpool-outcome-support'), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('"use UU Remote" closes it at the detail page\'s other tools',
        (tester) async {
      final h = await _signedIn(tester, size: const Size(1100, 450));
      await _fail(tester, h, read: _exhausted());
      await _tap(tester, _key('macpool-outcome-uu'));
      await UiHarness.settle(tester);
      expect(h.outcomes.current, isNull);
      expect(_key('macpool-other-tools'), findsOneWidget);
      // Scrolled into view: in this short window it starts below it.
      final block = tester.getRect(_key('macpool-tool-uu'));
      expect(block.top, greaterThanOrEqualTo(0));
      expect(block.bottom, lessThanOrEqualTo(450));
      await h.tearDown(tester);
    });

    testWidgets('"turn off" asks first; confirmed, it switches and closes',
        (tester) async {
      final h = await _signedIn(tester);
      h.portal.json(
          'POST /api/orders/$_id/rd-hub', {'order_id': _id, 'on': false}, 202);
      await _fail(tester, h, read: _exhausted());
      await tester.tap(_key('macpool-outcome-turn-off'));
      await _dialogAnimation(tester);
      expect(_key('macpool-accel-variant-offExhausted'), findsOneWidget);
      await tester.tap(_key('macpool-accel-confirm'));
      await _dialogAnimation(tester);
      await UiHarness.settle(tester);
      expect(h.portal.count('POST /api/orders/$_id/rd-hub'), 1);
      expect(h.outcomes.current, isNull);
      await h.tearDown(tester);
    });

    testWidgets('cancelling "turn off" keeps it', (tester) async {
      final h = await _signedIn(tester);
      await _fail(tester, h, read: _exhausted());
      await tester.tap(_key('macpool-outcome-turn-off'));
      await _dialogAnimation(tester);
      await tester.tap(_key('macpool-accel-cancel'));
      await _dialogAnimation(tester);
      expect(h.outcomes.current, isNotNull);
      expect(_key('macpool-outcome'), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('a session that had been connected: "the session ended"',
        (tester) async {
      final h = await _signedIn(tester);
      await _fail(tester, h, read: _exhausted(), connected: true);
      expect(find.text(_zh[S.outcomeEndedTitle]), findsOneWidget);
      expect(find.text(_zh[S.outcomeFailedTitle]), findsNothing);
      await h.tearDown(tester);
    });

    testWidgets('fits a narrow window', (tester) async {
      final h = await _signedIn(tester, size: const Size(800, 600));
      await _fail(tester, h, read: _exhausted());
      expect(_key('macpool-outcome-reason-trafficExhausted'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await h.tearDown(tester);
    });
  });

  group('other reasons', () {
    testWidgets('acceleration switched on moments ago: wait and retry',
        (tester) async {
      final h = await _signedIn(tester);
      h.portal.json(
          'POST /api/orders/$_id/rd-hub', {'order_id': _id, 'on': true}, 202);
      h.portal.json('GET /api/orders/$_id', _machine());
      h.machines.setAcceleration(_id, true).ignore();
      await UiHarness.settle(tester);
      await h.elapse(tester, kRdHubSettlePollInterval);
      await _fail(tester, h, text: 'Remote desktop is offline');
      expect(find.text(_zh[S.outcomeRegistering]), findsOneWidget);
      await _tap(tester, _key('macpool-outcome-retry'));
      expect(h.connected, [_id]);
      expect(h.outcomes.current, isNull);
      await h.tearDown(tester);
    });

    testWidgets('the order no longer allows connecting: the detail wording',
        (tester) async {
      final h = await _signedIn(tester);
      await _fail(tester, h,
          read: _machine(hub: rdHubJson(on: false, traffic: null)));
      expect(_key('macpool-outcome-reason-orderBlocked'), findsOneWidget);
      expect(find.text(_zh[S.noteAccelOff]), findsWidgets);
      await _tap(tester, _key('macpool-outcome-details'));
      expect(h.outcomes.current, isNull);
      expect(_key('macpool-machine-detail'), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('the order has left the account: back to the list',
        (tester) async {
      final h = await _signedIn(tester);
      h.portal.on(
          'GET /api/orders/$_id', (_) => errorResponse(404, 'no_such_order'));
      h.outcomes.sessionStarted(_peer, orderId: _id);
      h.outcomes.handle(const SessionEvent.error(_peer,
          type: 'error', title: 'Connection Error', text: 'Timeout'));
      await UiHarness.settle(tester);
      h.outcomes.handle(const SessionEvent.closed(_peer));
      await UiHarness.settle(tester);
      expect(_key('macpool-outcome-reason-orderGone'), findsOneWidget);
      await _tap(tester, _key('macpool-outcome-back'));
      expect(h.outcomes.current, isNull);
      expect(_key('macpool-machine-list'), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('MacPool cannot be reached: try again with saved details',
        (tester) async {
      final h = await _signedIn(tester);
      h.portal.on('GET /api/orders/$_id', networkDown);
      h.outcomes.sessionStarted(_peer, orderId: _id);
      h.outcomes.handle(const SessionEvent.error(_peer,
          type: 'error', title: 'Connection Error', text: 'Timeout'));
      await UiHarness.settle(tester);
      h.outcomes.handle(const SessionEvent.closed(_peer));
      await UiHarness.settle(tester);
      expect(find.text(_zh[S.outcomeUnchecked]), findsOneWidget);
      expect(find.text(_zh[S.upTimeout]), findsOneWidget);
      expect(_key('macpool-outcome-message'), findsOneWidget);
      await _tap(tester, _key('macpool-outcome-retry'));
      expect(h.connected, [_id]);
      await h.tearDown(tester);
    });

    testWidgets(
        'a rejected password: what happened, never "reset it on the web"',
        (tester) async {
      final h = await _signedIn(tester);
      await _fail(tester, h,
          type: 're-input-password', text: 'Do you want to enter again?');
      expect(find.text(_zh[S.outcomeWrongPassword]), findsOneWidget);
      expect(find.text(_zh[S.outcomeWrongPasswordNext]), findsOneWidget);
      final texts = _panelTexts(tester).join('\n');
      for (final word in ['重置', '网页', '门户', '客服']) {
        expect(texts.contains(word), isFalse, reason: word);
      }
      expect(_key('macpool-outcome-support'), findsNothing);
      await _tap(tester, _key('macpool-outcome-retry'));
      expect(h.connected, [_id]);
      await h.tearDown(tester);
    });

    testWidgets('the same in English', (tester) async {
      await useWindow(tester, const Size(1100, 900));
      final h = await signedIn(tester,
          orders: [_machine()], language: MacPoolLanguage.en);
      await _fail(tester, h,
          type: 're-input-password', text: 'Do you want to enter again?');
      const en = MacPoolStrings(MacPoolLanguage.en);
      expect(find.text(en[S.outcomeWrongPassword]), findsOneWidget);
      final texts = _panelTexts(tester).join('\n').toLowerCase();
      for (final word in ['reset', 'portal', 'web', 'support']) {
        expect(texts.contains(word), isFalse, reason: word);
      }
      await h.tearDown(tester);
    });

    testWidgets('RustDesk\'s reason: try again, contact support, details',
        (tester) async {
      final h = await _signedIn(tester);
      await _fail(tester, h, text: 'Remote desktop is offline', recheck: true);
      expect(_key('macpool-outcome-upstream'), findsOneWidget);
      expect(find.text(_zh[S.upOffline]), findsOneWidget);
      expect(find.text('Remote desktop is offline'), findsOneWidget);
      await _tap(tester, _key('macpool-outcome-support'));
      expect(h.opened.last.path, '/help');
      expect(h.outcomes.current, isNotNull);
      await _tap(tester, _key('macpool-outcome-retry'));
      expect(h.connected, [_id]);
      await h.tearDown(tester);
    });

    testWidgets('while the order is read again: checking, then the reason',
        (tester) async {
      final h = await _signedIn(tester);
      await _fail(tester, h, text: 'Timeout');
      expect(_key('macpool-outcome-checking'), findsOneWidget);
      expect(_key('macpool-outcome-retry'), findsNothing);
      await h.elapse(tester, kExhaustedRecheckDelay);
      expect(_key('macpool-outcome-checking'), findsNothing);
      expect(find.text(_zh[S.upTimeout]), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('closing shows the detail page from any section',
        (tester) async {
      final h = await _signedIn(tester);
      await _tap(tester, _key('macpool-nav-settings'));
      expect(_key('macpool-machine-detail'), findsNothing);
      await _fail(tester, h, read: _exhausted());
      expect(_key('macpool-machine-detail'), findsOneWidget);
      expect(_key('macpool-outcome'), findsOneWidget);
      // Back goes to the list.
      await _tap(tester, _key('macpool-outcome-x'));
      await _tap(tester, _key('macpool-detail-back'));
      expect(_key('macpool-machine-list'), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('a session the customer closes shows nothing (rule 4)',
        (tester) async {
      final h = await _signedIn(tester);
      h.outcomes.sessionStarted(_peer, orderId: _id);
      h.outcomes.handle(const SessionEvent.connected(_peer));
      h.outcomes.handle(const SessionEvent.closed(_peer, connected: true));
      await UiHarness.settle(tester);
      expect(_key('macpool-outcome'), findsNothing);
      expect(_key('macpool-machine-list'), findsOneWidget);
      await h.tearDown(tester);
    });
  });

  group('device code', () {
    testWidgets('the entry under the list opens the dialog', (tester) async {
      final h = await _signedIn(tester);
      await tester.tap(_key('macpool-connect-by-code'));
      await _dialogAnimation(tester);
      expect(_key('macpool-code-dialog'), findsOneWidget);
      expect(find.text(_zh[S.codeTitle]), findsWidgets);

      // Empty, not digits, too short: said under the field.
      await tester.tap(_key('macpool-code-connect'));
      await tester.pump();
      expect(find.text(_zh[S.codeEmpty]), findsOneWidget);
      await tester.enterText(_key('macpool-code-field'), '862419305@x.example');
      await tester.tap(_key('macpool-code-connect'));
      await tester.pump();
      expect(find.text(_zh[S.codeNotDigits]), findsOneWidget);
      await tester.enterText(_key('macpool-code-field'), '86241');
      await tester.tap(_key('macpool-code-connect'));
      await tester.pump();
      expect(find.text(_zh[S.codeTooShort]), findsOneWidget);
      expect(h.codeConnects, isEmpty);

      // Grouped while typing; connected without the spaces.
      await tester.enterText(_key('macpool-code-field'), '862419305');
      await tester.pump();
      expect(find.text('862 419 305'), findsOneWidget);
      expect(_key('macpool-code-problem'), findsNothing);
      await tester.tap(_key('macpool-code-connect'));
      await _dialogAnimation(tester);
      expect(h.codeConnects, ['862419305']);
      expect(_key('macpool-code-dialog'), findsNothing);
      await h.tearDown(tester);
    });

    testWidgets('cancel connects nothing', (tester) async {
      final h = await _signedIn(tester);
      await tester.tap(_key('macpool-connect-by-code'));
      await _dialogAnimation(tester);
      await tester.enterText(_key('macpool-code-field'), '862419305');
      await tester.tap(_key('macpool-code-cancel'));
      await _dialogAnimation(tester);
      expect(h.codeConnects, isEmpty);
      await h.tearDown(tester);
    });

    testWidgets('its failures use RustDesk\'s reason, over the list',
        (tester) async {
      final h = await _signedIn(tester);
      h.outcomes.sessionStarted(_peer);
      h.outcomes.handle(const SessionEvent.error(_peer,
          type: 'error', title: 'Connection Error', text: 'ID does not exist'));
      h.outcomes.handle(const SessionEvent.closed(_peer));
      await UiHarness.settle(tester);
      expect(_key('macpool-machine-list'), findsOneWidget);
      expect(_key('macpool-outcome-upstream'), findsOneWidget);
      expect(find.text(_zh.f(S.outcomeDeviceSubtitle, {'code': '862 419 305'})),
          findsOneWidget);
      expect(find.text(_zh[S.upIdNotFound]), findsOneWidget);
      expect(find.text(_zh[S.outcomeCodeCheck]), findsOneWidget);
      expect(h.portal.count('GET /api/orders/$_peer'), 0);
      await _tap(tester, _key('macpool-outcome-retry'));
      expect(h.codeConnects, [_peer]);
      expect(h.outcomes.current, isNull);
      await h.tearDown(tester);
    });
  });
}
