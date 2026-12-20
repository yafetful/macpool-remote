// The phone layout (MacPoolRemoteMobileHome) and the adaptive root: what is
// particular to the phone. The rules of what a machine allows, buying,
// notifications and the session outcome are the desktop's and are covered
// by the other UI tests; here only how the phone presents and reaches them.

import 'package:flutter/material.dart';
import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/state/state.dart';
import 'package:flutter_hbb/macpool/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../api/fixtures.dart';
import '../state/harness.dart';
import 'ui_harness.dart';

const _zh = MacPoolStrings(MacPoolLanguage.zh);

/// A phone of [size] (logical pixels) with [padding] for the status bar,
/// cut-outs and the gesture bar, and the system's text scaled by [scale].
Future<void> _phone(WidgetTester tester,
    {Size size = const Size(390, 844),
    double scale = 1,
    FakeViewPadding padding = const FakeViewPadding(top: 24, bottom: 16)}) async {
  await useWindow(tester, size);
  tester.view.padding = padding;
  tester.view.viewPadding = padding;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.resetPadding);
  addTearDown(tester.view.resetViewPadding);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

Future<UiHarness> _signedIn(WidgetTester tester,
        {List<Map<String, dynamic>>? orders,
        void Function(FakePortal p)? configure,
        bool backAtRoot = false,
        bool networkSettings = false,
        MacPoolLanguage language = MacPoolLanguage.zh}) =>
    signedIn(tester,
        orders: orders,
        configure: configure,
        mobile: true,
        backAtRoot: backAtRoot,
        networkSettings: networkSettings,
        language: language);

Finder _key(String k) => find.byKey(ValueKey(k));

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(_key(key));
  await tester.pump();
  await tester.tap(_key(key));
  await UiHarness.settle(tester);
}

/// The system back button.
Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await UiHarness.settle(tester);
  await tester.pump(const Duration(milliseconds: 400));
}

/// Pulls the page down far enough to refresh, and lets the indicator run.
Future<void> _pull(WidgetTester tester) async {
  await tester.fling(
      find.byType(SingleChildScrollView).first, const Offset(0, 400), 1200);
  await tester.pump();
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

const _id = '167532d5-5f78-41bb-a418-7a3a2223ec5a';

Map<String, dynamic> _machine(
        {String id = _id, Map<String, dynamic>? hub, bool withHub = true}) =>
    uiOrder(
      id: id,
      zh: '大存储版',
      en: 'High storage',
      expires: DateTime(2027, 1, 18, 18),
      access: accessJson(),
      hub: hub ?? rdHubJson(traffic: traffic(62.8, 100)),
      withHub: withHub,
    );

void main() {
  group('phone navigation', () {
    testWidgets('three tabs; pages are pushed and the bar gives way',
        (tester) async {
      await _phone(tester);
      final h = await _signedIn(tester);
      expect(_key('macpool-bottom-nav'), findsOneWidget);
      for (final t in MobileTab.values) {
        expect(_key('macpool-tab-${t.name}'), findsOneWidget);
      }
      expect(find.text(_zh[S.navMe]), findsOneWidget);
      expect(_key('macpool-machine-list'), findsOneWidget);

      await _tap(tester, 'macpool-details-$_id');
      expect(_key('macpool-machine-detail'), findsOneWidget);
      // A pushed page: no bottom navigation, the action bar instead.
      expect(_key('macpool-bottom-nav'), findsNothing);
      expect(_key('macpool-action-bar'), findsOneWidget);

      await _tap(tester, 'macpool-detail-back');
      expect(_key('macpool-machine-list'), findsOneWidget);
      expect(_key('macpool-bottom-nav'), findsOneWidget);

      await _tap(tester, 'macpool-tab-notifications');
      expect(_key('macpool-notifications'), findsOneWidget);
      await _tap(tester, 'macpool-tab-me');
      expect(_key('macpool-me'), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('a tap on the card opens the details', (tester) async {
      await _phone(tester);
      final h = await _signedIn(tester, orders: [_machine()]);
      // The card's art, outside its controls.
      await tester.tap(find.byType(MacMiniArt).first);
      await UiHarness.settle(tester);
      expect(_key('macpool-machine-detail'), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('each tab keeps its pages; its own tab goes to its first page',
        (tester) async {
      await _phone(tester);
      final h = await _signedIn(tester);
      await _tap(tester, 'macpool-tab-me');
      await _tap(tester, 'macpool-me-about');
      expect(_key('macpool-settings-about'), findsOneWidget);
      // The parts of "me" keep the bottom navigation.
      expect(_key('macpool-bottom-nav'), findsOneWidget);
      await _tap(tester, 'macpool-tab-machines');
      expect(_key('macpool-machine-list'), findsOneWidget);
      await _tap(tester, 'macpool-tab-me');
      expect(_key('macpool-settings-about'), findsOneWidget);
      // The tab shown, tapped again: its first page.
      await _tap(tester, 'macpool-tab-me');
      expect(_key('macpool-me'), findsOneWidget);
      await _tap(tester, 'macpool-me-preferences');
      expect(_key('macpool-settings-preferences'), findsOneWidget);
      await _tap(tester, 'macpool-page-back');
      expect(_key('macpool-me'), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('system back: page, then the machines tab, then the host',
        (tester) async {
      await _phone(tester);
      final h = await _signedIn(tester, backAtRoot: true);
      await _tap(tester, 'macpool-tab-notifications');
      await _tap(tester, 'macpool-tab-me');
      await _tap(tester, 'macpool-me-about');
      await _back(tester);
      expect(_key('macpool-me'), findsOneWidget);
      await _back(tester);
      expect(_key('macpool-machine-list'), findsOneWidget);
      expect(h.backAtRoot, 0);
      await _back(tester);
      expect(h.backAtRoot, 1);
      expect(_key('macpool-machine-list'), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('without a callback the root lets the host route pop',
        (tester) async {
      await _phone(tester);
      final h = await _signedIn(tester);
      PopScope<Object?> scope() => tester.widget<PopScope<Object?>>(
          find.descendant(
              of: find.byType(MacPoolRemoteMobileHome),
              matching: find.byWidgetPredicate((w) => w is PopScope)));
      expect(scope().canPop, isTrue);
      await _tap(tester, 'macpool-details-$_id');
      expect(scope().canPop, isFalse);
      expect(h.mobileKey.currentState!.canHandleBack, isTrue);
      await h.tearDown(tester);
    });

    testWidgets('back closes a dialog first, then goes back', (tester) async {
      await _phone(tester);
      final h = await _signedIn(tester, orders: [_machine()]);
      await _tap(tester, 'macpool-details-$_id');
      await tester.tap(_key('macpool-detail-accel-$_id'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(_key('macpool-accel-dialog'), findsOneWidget);
      await _back(tester);
      expect(_key('macpool-accel-dialog'), findsNothing);
      expect(_key('macpool-machine-detail'), findsOneWidget);
      await _back(tester);
      expect(_key('macpool-machine-list'), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('back on the sign-in code view cancels the sign-in',
        (tester) async {
      await _phone(tester);
      final h = await signedOut(tester, mobile: true);
      h.session.startSignIn().ignore();
      await UiHarness.settle(tester);
      expect(_key('macpool-sign-in-code'), findsOneWidget);
      await _back(tester);
      expect(_key('macpool-sign-in-code'), findsNothing);
      expect(h.session.signIn, isNull);
      await h.tearDown(tester);
    });

    testWidgets('a sign-out starts again on the machines tab', (tester) async {
      await _phone(tester);
      final h = await _signedIn(tester);
      await _tap(tester, 'macpool-tab-me');
      await _tap(tester, 'macpool-me-sign-out');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(_key('macpool-sign-out-confirm'));
      await UiHarness.settle(tester);
      expect(_key('macpool-sign-in'), findsOneWidget);
      // Signed in again: the list, not the "me" tab.
      h.portal.json(kTokenPath, approvedJson());
      h.session.startSignIn().ignore();
      await UiHarness.settle(tester);
      await h.elapse(tester, const Duration(seconds: 2));
      expect(_key('macpool-machine-list'), findsOneWidget);
      await h.tearDown(tester);
    });
  });

  group('phone bottom bar', () {
    testWidgets('the unread count on the notifications tab', (tester) async {
      await _phone(tester);
      final h = await _signedIn(tester,
          configure: (p) => p.json('GET /api/me', meJson(unread: 3)));
      expect(find.descendant(
              of: _key('macpool-tab-badge'), matching: find.text('3')),
          findsOneWidget);
      final semantics = tester.ensureSemantics();
      expect(find.bySemanticsLabel('${_zh[S.navNotifications]} (3)'),
          findsOneWidget);
      semantics.dispose();
      await h.tearDown(tester);
    });

    testWidgets('more than 99 unread: 99+; none: no badge', (tester) async {
      await _phone(tester);
      final h = await _signedIn(tester,
          configure: (p) => p.json('GET /api/me', meJson(unread: 120)));
      expect(find.descendant(
              of: _key('macpool-tab-badge'), matching: find.text('99+')),
          findsOneWidget);
      await h.tearDown(tester);

      final h2 = await _signedIn(tester);
      expect(_key('macpool-tab-badge'), findsNothing);
      await h2.tearDown(tester);
    });
  });

  group('phone pull-to-refresh', () {
    testWidgets('on the list reads the list again', (tester) async {
      await _phone(tester);
      final h = await _signedIn(tester);
      final before = h.portal.count('GET /api/orders');
      await _pull(tester);
      expect(h.portal.count('GET /api/orders'), before + 1);
      await h.tearDown(tester);
    });

    testWidgets('on the detail page reads the list again', (tester) async {
      await _phone(tester);
      final h = await _signedIn(tester, orders: [_machine()]);
      await _tap(tester, 'macpool-details-$_id');
      final before = h.portal.count('GET /api/orders');
      await _pull(tester);
      expect(h.portal.count('GET /api/orders'), before + 1);
      await h.tearDown(tester);
    });

    testWidgets('on the notifications reads them again', (tester) async {
      await _phone(tester);
      final h = await _signedIn(tester,
          configure: (p) => p.json('GET /api/notifications', sampleNotifications()));
      await _tap(tester, 'macpool-tab-notifications');
      final before = h.portal.count('GET /api/notifications');
      expect(before, greaterThan(0));
      await _pull(tester);
      expect(h.portal.count('GET /api/notifications'), before + 1);
      await h.tearDown(tester);
    });
  });

  group('phone safe areas', () {
    testWidgets('status bar, cut-outs and gesture bar stay clear',
        (tester) async {
      await _phone(tester,
          size: const Size(844, 390),
          padding: const FakeViewPadding(left: 32, right: 0, top: 24, bottom: 20));
      final h = await _signedIn(tester, orders: [_machine()]);
      expect(tester.getSize(_key('macpool-status-bar')).height, 24);
      // The page starts right of the cut-out and its margin.
      final list = tester.getTopLeft(_key('macpool-machine-list'));
      expect(list.dx, greaterThanOrEqualTo(32 + 16));
      expect(list.dy, greaterThanOrEqualTo(24));
      // The bottom bar's items end above the gesture bar.
      final nav = tester.getBottomLeft(_key('macpool-tab-machines'));
      expect(nav.dy, lessThanOrEqualTo(390 - 20));
      expect(tester.getBottomLeft(_key('macpool-bottom-nav')).dy, 390);

      await _tap(tester, 'macpool-details-$_id');
      expect(tester.getBottomLeft(_key('macpool-detail-connect')).dy,
          lessThanOrEqualTo(390 - 20));
      await h.tearDown(tester);
    });

    testWidgets('a dialog is a bottom sheet clear of the gesture bar',
        (tester) async {
      await _phone(tester,
          padding: const FakeViewPadding(top: 24, bottom: 30));
      final h = await _signedIn(tester, orders: [_machine()]);
      await _tap(tester, 'macpool-details-$_id');
      await tester.tap(_key('macpool-detail-accel-$_id'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final sheet = tester.getRect(_key('macpool-accel-dialog'));
      expect(sheet.bottom, 844);
      expect(sheet.width, 390);
      expect(tester.getBottomLeft(_key('macpool-accel-confirm')).dy,
          lessThanOrEqualTo(844 - 30));
      await h.tearDown(tester);
    });
  });

  group('phone actions', () {
    testWidgets('each machine status gets its action on the detail page',
        (tester) async {
      await _phone(tester);
      final h = await _signedIn(tester);
      // The main action at the foot of the page, by status, and whether it
      // can be used.
      const expected = <MachineStatus, (String?, bool)>{
        MachineStatus.canConnect: ('macpool-detail-connect', true),
        MachineStatus.moving: ('macpool-detail-connect', false),
        MachineStatus.onHold: ('macpool-detail-connect', false),
        MachineStatus.reconfiguring: ('macpool-detail-connect', false),
        MachineStatus.noAccess: ('macpool-detail-connect', false),
        MachineStatus.trafficExhausted: ('macpool-detail-bar-buy', true),
        MachineStatus.accelerationOff: ('macpool-detail-bar-other', true),
        MachineStatus.noAcceleration: ('macpool-detail-bar-other', true),
        MachineStatus.switchingOn: ('macpool-detail-bar-other', true),
        MachineStatus.switchingOff: ('macpool-detail-bar-other', true),
        MachineStatus.queued: (null, false),
        MachineStatus.provisioning: (null, false),
        MachineStatus.history: (null, false),
        MachineStatus.unknownState: (null, false),
      };
      final seen = <MachineStatus>{};
      for (final e in mixedStatuses.entries) {
        // Listed machines only (an order awaiting payment is not one).
        if (_key('macpool-details-${e.key}').evaluate().isEmpty) continue;
        seen.add(e.value);
        await tester.ensureVisible(_key('macpool-details-${e.key}'));
        await tester.pump();
        await tester.tap(_key('macpool-details-${e.key}'));
        await UiHarness.settle(tester);
        final (key, enabled) = expected[e.value]!;
        final bar = _key('macpool-action-bar');
        if (key == null) {
          expect(bar, findsNothing, reason: '${e.key} ${e.value}');
        } else {
          final b = tester.widget<MpButton>(
              find.descendant(of: bar, matching: _key(key)));
          expect(b.onPressed != null, enabled, reason: '${e.key} ${e.value}');
        }
        // Connect is only in the bar on a phone, never in the head.
        expect(_key('macpool-detail-connect'),
            key == 'macpool-detail-connect' ? findsOneWidget : findsNothing);
        await _back(tester);
      }
      expect(seen, expected.keys.toSet());
      await h.tearDown(tester);
    });

    testWidgets('connect from the bar; "use another tool" scrolls to it',
        (tester) async {
      await _phone(tester, size: const Size(360, 640));
      final h = await _signedIn(tester, orders: [
        _machine(),
        _machine(
            id: '584e89d8-81a2-4439-abac-709ef47c1d79',
            hub: rdHubJson(on: false, traffic: null)),
      ]);
      await _tap(tester, 'macpool-details-$_id');
      await tester.tap(_key('macpool-detail-connect'));
      await UiHarness.settle(tester);
      expect(h.connected, [_id]);
      await _back(tester);

      await _tap(tester,
          'macpool-details-584e89d8-81a2-4439-abac-709ef47c1d79');
      final tools = _key('macpool-other-tools');
      expect(tester.getTopLeft(tools).dy, greaterThan(400));
      await tester.tap(_key('macpool-detail-bar-other'));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(tools).dy, lessThan(100));
      await h.tearDown(tester);
    });

    testWidgets('passwords stay masked until revealed', (tester) async {
      await _phone(tester);
      final h = await _signedIn(tester, orders: [
        _machine(hub: rdHubJson(on: false, traffic: null)),
      ]);
      await _tap(tester, 'macpool-details-$_id');
      expect(find.text('fake-remote-password'), findsNothing);
      expect(find.text('fake-mac-password'), findsNothing);
      expect(find.text(MpCredentialRow.mask), findsWidgets);
      final semantics = tester.ensureSemantics();
      expect(find.bySemanticsLabel(RegExp('fake-.*-password')), findsNothing);
      semantics.dispose();
      // The Mac's login password: revealed by its own eye only.
      final login = _key('macpool-mac-login');
      await tester.ensureVisible(login);
      await tester.pump();
      await tester.tap(find.descendant(
          of: login,
          matching: find.byWidgetPredicate((w) =>
              w is MpIconButton && w.label == _zh[S.showPassword])));
      await UiHarness.settle(tester);
      expect(find.text('fake-mac-password'), findsOneWidget);
      expect(find.text('fake-remote-password'), findsNothing);
      await h.tearDown(tester);
    });

    testWidgets('touch targets are at least 44 x 44', (tester) async {
      await _phone(tester);
      final h = await _signedIn(tester, orders: [_machine()]);
      void check() {
        for (final type in [MpButton, MpIconButton, MpSwitch]) {
          for (final e in find.byType(type).evaluate()) {
            final size = (e.renderObject! as RenderBox).size;
            expect(size.height, greaterThanOrEqualTo(44), reason: '$e');
            expect(size.width, greaterThanOrEqualTo(44), reason: '$e');
          }
        }
      }

      check();
      await _tap(tester, 'macpool-details-$_id');
      check();
      await _tap(tester, 'macpool-detail-buy-$_id');
      check();
      await h.tearDown(tester);
    });

    testWidgets('connect with a device code is a page', (tester) async {
      await _phone(tester);
      final h = await _signedIn(tester, orders: [_machine()]);
      await _tap(tester, 'macpool-connect-by-code');
      expect(_key('macpool-code-page'), findsOneWidget);
      expect(_key('macpool-code-dialog'), findsNothing);
      await tester.enterText(_key('macpool-code-field'), '12');
      await tester.tap(_key('macpool-code-connect'));
      await UiHarness.settle(tester);
      expect(_key('macpool-code-problem'), findsOneWidget);
      await tester.enterText(_key('macpool-code-field'), '862419305');
      await tester.tap(_key('macpool-code-connect'));
      await UiHarness.settle(tester);
      expect(h.codeConnects, ['862419305']);
      expect(_key('macpool-machine-list'), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('a session outcome is a sheet over the detail page; back '
        'closes it', (tester) async {
      await _phone(tester);
      final h = await _signedIn(tester, orders: [_machine()], configure: (p) {
        p.json('GET /api/orders/$_id', _machine());
      });
      await _tap(tester, 'macpool-tab-me');
      h.outcomes.sessionStarted('128507336', orderId: _id);
      h.outcomes.handle(const SessionEvent.error('128507336',
          type: 'error', title: 'Connection Error', text: 'Reset by the peer'));
      await UiHarness.settle(tester);
      h.outcomes.handle(const SessionEvent.closed('128507336'));
      await UiHarness.settle(tester);
      expect(_key('macpool-outcome'), findsOneWidget);
      expect(_key('macpool-outcome-veil'), findsOneWidget);
      // The machines tab with the detail page under the sheet.
      expect(_key('macpool-machine-detail'), findsOneWidget);
      await _back(tester);
      expect(_key('macpool-outcome'), findsNothing);
      expect(_key('macpool-machine-detail'), findsOneWidget);
      await h.tearDown(tester);
    });
  });

  group('phone text at 1.3x', () {
    // Every page at the smallest supported phone with the system's text
    // 30 % larger: an overflow fails the test.
    Future<UiHarness> big(WidgetTester tester,
        {List<Map<String, dynamic>>? orders,
        void Function(FakePortal p)? configure,
        MacPoolLanguage language = MacPoolLanguage.zh}) async {
      await _phone(tester, size: const Size(360, 640), scale: 1.3);
      return _signedIn(tester,
          orders: orders, configure: configure, language: language);
    }

    for (final language in MacPoolLanguage.values) {
      testWidgets('list and every detail page (${language.name})',
          (tester) async {
        final h = await big(tester, language: language);
        for (final id in mixedStatuses.keys) {
          if (_key('macpool-details-$id').evaluate().isEmpty) continue;
          await tester.ensureVisible(_key('macpool-details-$id'));
          await tester.pump();
          await tester.tap(_key('macpool-details-$id'));
          await UiHarness.settle(tester);
          expect(_key('macpool-machine-detail'), findsOneWidget);
          await _back(tester);
        }
        await tester.drag(find.byType(SingleChildScrollView).first,
            const Offset(0, -20000));
        await UiHarness.settle(tester);
        await h.tearDown(tester);
      });

      testWidgets('buy, payment and the sheets (${language.name})',
          (tester) async {
        final h = await big(tester, orders: [_machine()], language: language,
            configure: (p) {
          p.json('GET /api/plans', plansJson(alipay: true));
          p.json('POST /api/orders/$_id/rd-traffic', {
            'order_id': _id,
            'payment': {
              'id': 'pay-1',
              'state': 'pending',
              'amount_cents': 590,
              'currency': 'USD',
              'method': 'alipay',
              'charge_amount_cents': null,
              'charge_currency': null,
              'url': 'https://checkout.example.com/pay/pay-1',
            },
          }, 201);
          p.json('GET /api/payments/pay-1', paymentJson()..['id'] = 'pay-1');
        });
        await _tap(tester, 'macpool-details-$_id');
        await tester.tap(_key('macpool-detail-accel-$_id'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(_key('macpool-accel-dialog'), findsOneWidget);
        await _back(tester);
        await _tap(tester, 'macpool-detail-buy-$_id');
        expect(_key('macpool-buy-page'), findsOneWidget);
        await _tap(tester, 'macpool-pay-alipay');
        expect(_key('macpool-payment'), findsOneWidget);
        await _back(tester);
        await _back(tester);
        await _tap(tester, 'macpool-tab-me');
        await _tap(tester, 'macpool-me-sign-out');
        await tester.pump(const Duration(milliseconds: 400));
        expect(_key('macpool-sign-out-dialog'), findsOneWidget);
        await _back(tester);
        await h.tearDown(tester);
      });

      testWidgets('notifications, me and its parts (${language.name})',
          (tester) async {
        final h = await big(tester, language: language, configure: (p) {
          p.json('GET /api/me', meJson(unread: 3, displayName: 'Demo'));
          p.json('GET /api/notifications', sampleNotifications());
          p.json('GET /api/client/config', configJson(latest: '2.1.0'));
        });
        await _tap(tester, 'macpool-tab-notifications');
        expect(_key('macpool-notifications'), findsOneWidget);
        await _tap(tester, 'macpool-tab-me');
        for (final part in ['profile', 'preferences', 'about']) {
          await _tap(tester, 'macpool-me-$part');
          expect(_key('macpool-settings'), findsOneWidget);
          await tester.drag(find.byType(SingleChildScrollView).first,
              const Offset(0, -20000));
          await UiHarness.settle(tester);
          await _back(tester);
        }
        await _tap(tester, 'macpool-tab-machines');
        await _tap(tester, 'macpool-connect-by-code');
        expect(_key('macpool-code-page'), findsOneWidget);
        await h.tearDown(tester);
      });

      testWidgets('start-up and sign-in (${language.name})', (tester) async {
        await _phone(tester, size: const Size(360, 640), scale: 1.3);
        final h = await signedOut(tester, mobile: true, language: language);
        expect(_key('macpool-sign-in'), findsOneWidget);
        h.session.startSignIn().ignore();
        await UiHarness.settle(tester);
        expect(_key('macpool-sign-in-code'), findsOneWidget);
        await h.tearDown(tester);

        final u = await signedIn(tester,
            mobile: true,
            language: language,
            configure: (p) => p.json('GET /api/client/config',
                configJson(minimum: '9.0.0', latest: '9.1.0')));
        expect(_key('macpool-update-required'), findsOneWidget);
        await u.tearDown(tester);
      });
    }
  });

  group('adaptive root', () {
    for (final (size, mobile) in [
      (const Size(390, 844), true),
      (const Size(844, 390), true),
      (const Size(800, 1280), true),
      (const Size(1280, 800), false),
    ]) {
      testWidgets('${size.width.toInt()} x ${size.height.toInt()}: '
          '${mobile ? 'phone' : 'desktop'}', (tester) async {
        await _phone(tester, size: size);
        final h = await signedIn(tester, adaptive: true);
        expect(find.byType(MacPoolRemoteMobileHome),
            mobile ? findsOneWidget : findsNothing);
        expect(find.byType(MacPoolRemoteHome),
            mobile ? findsNothing : findsOneWidget);
        if (!mobile) {
          // The desktop screens with touch-sized controls.
          final refresh = tester.getSize(_key('macpool-refresh'));
          expect(refresh.height, greaterThanOrEqualTo(44));
        }
        await h.tearDown(tester);
      });
    }
  });

  testWidgets('the desktop root is unchanged by the phone layout',
      (tester) async {
    // Without a layout scope the components keep their desktop sizes.
    await useWindow(tester, MacPoolMetrics.designWindow);
    final h = await signedIn(tester, orders: [_machine()]);
    expect(tester.getSize(_key('macpool-refresh')), const Size(32, 32));
    expect(_key('macpool-bottom-nav'), findsNothing);
    await h.tearDown(tester);
  });
}
