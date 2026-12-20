import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/state/state.dart';
import 'package:flutter_hbb/macpool/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../api/fixtures.dart';
import '../state/harness.dart';
import 'ui_harness.dart';

const _zh = MacPoolStrings(MacPoolLanguage.zh);
const _en = MacPoolStrings(MacPoolLanguage.en);

Finder _text(S key) => find.text(_zh[key]);

MpButton _button(WidgetTester tester, Finder f) => tester.widget<MpButton>(
    find.ancestor(of: f, matching: find.byType(MpButton)).first);

MpButton _buttonByKey(WidgetTester tester, String key) =>
    tester.widget<MpButton>(find.byKey(ValueKey(key)));

Future<void> _tapText(WidgetTester tester, String text) async {
  await tester.tap(find.text(text));
  await UiHarness.settle(tester);
}

/// Taps [target] and waits for the pop-up menu to finish opening.
Future<void> _openMenu(WidgetTester tester, Finder target) async {
  await tester.tap(target);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  setUp(() {});

  group('start-up', () {
    testWidgets('splash while the stored session is read', (tester) async {
      await useWindow(tester, MacPoolMetrics.designWindow);
      final h = UiHarness();
      h.portal.standard();
      await tester.pumpWidget(h.app());
      expect(find.byKey(const ValueKey('macpool-splash')), findsOneWidget);
      expect(_text(S.starting), findsOneWidget);
      unawaited(h.session.start());
      await UiHarness.settle(tester);
      expect(find.byKey(const ValueKey('macpool-sign-in')), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('update required blocks everything, also when signed in',
        (tester) async {
      await useWindow(tester, MacPoolMetrics.designWindow);
      final h = await signedIn(tester, configure: (p) {
        p.json('GET /api/client/config',
            configJson(minimum: '9.0.0', latest: '9.1.0'));
      });
      expect(h.session.isSignedIn, isTrue);
      expect(find.byKey(const ValueKey('macpool-update-required')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('macpool-shell')), findsNothing);
      expect(find.text(_zh[S.myMachines]), findsNothing);
      expect(find.text('当前版本 2.0.0 · 最新版本 9.1.0'), findsOneWidget);
      await _tapText(tester, _zh[S.downloadNewVersion]);
      expect(h.downloads, ['$kBase/remote']);
      await h.tearDown(tester);
    });

    testWidgets('update required also blocks the sign-in screen',
        (tester) async {
      await useWindow(tester, MacPoolMetrics.designWindow);
      final h = await signedOut(tester, configure: (p) {
        p.json('GET /api/client/config', configJson(minimum: '3.0.0'));
      });
      expect(find.byKey(const ValueKey('macpool-update-required')),
          findsOneWidget);
      expect(_text(S.signIn), findsNothing);
      expect(find.text('当前版本 2.0.0'), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('update available is a banner that can be dismissed',
        (tester) async {
      await useWindow(tester, MacPoolMetrics.designWindow);
      final h = await signedIn(tester, configure: (p) {
        p.json('GET /api/client/config', configJson(latest: '2.1.0'));
      });
      final banner = find.byKey(const ValueKey('macpool-update-available'));
      expect(banner, findsOneWidget);
      expect(find.text('有新版本 2.1.0'), findsOneWidget);
      await _tapText(tester, _zh[S.download]);
      expect(h.downloads, ['$kBase/remote']);
      await tester.tap(find.descendant(
          of: banner, matching: find.bySemanticsLabel(_zh[S.dismiss])));
      await UiHarness.settle(tester);
      expect(banner, findsNothing);
      // The list stays usable.
      expect(find.text(_zh[S.myMachines]), findsWidgets);
      await h.tearDown(tester);
    });
  });

  group('sign-in', () {
    testWidgets('idle: two actions, no credential fields', (tester) async {
      await useWindow(tester, MacPoolMetrics.designWindow);
      final h = await signedOut(tester);
      expect(_text(S.signInTitle), findsOneWidget);
      expect(_text(S.signIn), findsOneWidget);
      expect(_text(S.createAccount), findsOneWidget);
      expect(find.byType(EditableText), findsNothing);
      expect(find.textContaining('Google'), findsNothing);
      // Proxy settings: present, not available yet.
      expect(_button(tester, _text(S.networkSettings)).onPressed, isNull);
      await h.tearDown(tester);
    });

    testWidgets('"Sign in" opens the browser and shows the code',
        (tester) async {
      await useWindow(tester, MacPoolMetrics.designWindow);
      final h = await signedOut(tester);
      await _tapText(tester, _zh[S.signIn]);
      expect(h.portal.count('POST /api/client/login'), 1);
      expect(h.opened.single.toString(), loginJson()['url']);
      expect(h.session.signIn!.phase, SignInPhase.waiting);
      expect(_text(S.signInWaitTitle), findsOneWidget);
      expect(find.text('123 456'), findsOneWidget);
      expect(find.text('14:40 前有效'), findsOneWidget);
      expect(_text(S.openPageAgain), findsOneWidget);
      expect(_text(S.alreadyDone), findsOneWidget);
      expect(_text(S.continueAction), findsOneWidget);
      expect(_text(S.cancel), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('"Create account" opens the registration page',
        (tester) async {
      await useWindow(tester, MacPoolMetrics.designWindow);
      final h = await signedOut(tester);
      await _tapText(tester, _zh[S.createAccount]);
      expect(h.session.signIn!.register, isTrue);
      expect(h.opened.single.toString(), loginJson()['register_url']);
      expect(_text(S.registerWaitTitle), findsOneWidget);
      // "Open the page again" opens the registration page again.
      await _tapText(tester, _zh[S.openPageAgain]);
      expect(h.opened.map((u) => u.toString()),
          [loginJson()['register_url'], loginJson()['register_url']]);
      await h.tearDown(tester);
    });

    testWidgets('"Continue" checks at once; "Cancel" goes back',
        (tester) async {
      await useWindow(tester, MacPoolMetrics.designWindow);
      final h = await signedOut(tester);
      await _tapText(tester, _zh[S.signIn]);
      expect(h.portal.count(kTokenPath), 0);
      await _tapText(tester, _zh[S.continueAction]);
      expect(h.portal.count(kTokenPath), 1);
      await _tapText(tester, _zh[S.cancel]);
      expect(h.session.signIn, isNull);
      expect(_text(S.signIn), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('approval in the browser leads to the machine list',
        (tester) async {
      await useWindow(tester, MacPoolMetrics.designWindow);
      final h = await signedOut(tester);
      h.portal.json(kTokenPath, approvedJson());
      await _tapText(tester, _zh[S.signIn]);
      await h.elapse(tester, const Duration(seconds: 2));
      expect(h.session.isSignedIn, isTrue);
      expect(find.byKey(const ValueKey('macpool-shell')), findsOneWidget);
      expect(find.byKey(const ValueKey('macpool-machine-efd93e24-3850-47be-aeb0-baf5ea68002c')),
          findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('a failed check says so and keeps waiting', (tester) async {
      await useWindow(tester, MacPoolMetrics.designWindow);
      final h = await signedOut(tester);
      h.portal.on(kTokenPath, networkDown);
      await _tapText(tester, _zh[S.signIn]);
      await h.elapse(tester, const Duration(seconds: 2));
      expect(h.session.signIn!.phase, SignInPhase.waiting);
      expect(_text(S.checkFailedNetwork), findsOneWidget);
      expect(_text(S.continueAction), findsOneWidget);
      // The portal answers again: the note goes away.
      h.portal.json(kTokenPath, {'state': 'pending'});
      await h.elapse(tester, const Duration(seconds: 2));
      expect(_text(S.checkFailedNetwork), findsNothing);
      await h.tearDown(tester);
    });

    testWidgets('expired: note, and "Sign in" starts again', (tester) async {
      await useWindow(tester, MacPoolMetrics.designWindow);
      final h = await signedOut(tester);
      h.portal.json(kTokenPath, {'state': 'expired'});
      await _tapText(tester, _zh[S.signIn]);
      await h.elapse(tester, const Duration(seconds: 2));
      expect(h.session.signIn!.phase, SignInPhase.expired);
      expect(_text(S.signInExpired), findsOneWidget);
      expect(find.text('123 456'), findsNothing);
      h.portal.json(kTokenPath, {'state': 'pending'});
      await _tapText(tester, _zh[S.signIn]);
      expect(h.portal.count('POST /api/client/login'), 2);
      expect(h.session.signIn!.phase, SignInPhase.waiting);
      await h.tearDown(tester);
    });

    testWidgets('denied in the browser', (tester) async {
      await useWindow(tester, MacPoolMetrics.designWindow);
      final h = await signedOut(tester);
      h.portal.json(kTokenPath, {'state': 'denied'});
      await _tapText(tester, _zh[S.signIn]);
      await h.elapse(tester, const Duration(seconds: 2));
      expect(h.session.signIn!.phase, SignInPhase.denied);
      expect(_text(S.signInDenied), findsOneWidget);
      expect(_text(S.signIn), findsOneWidget);
      expect(_text(S.createAccount), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('failed to start: network, rate limit, unknown answer',
        (tester) async {
      await useWindow(tester, MacPoolMetrics.designWindow);
      final h = await signedOut(tester);
      h.portal.on('POST /api/client/login', networkDown);
      await _tapText(tester, _zh[S.signIn]);
      expect(h.session.signIn!.phase, SignInPhase.failed);
      expect(_text(S.signInFailedNetwork), findsOneWidget);

      h.portal.on('POST /api/client/login',
          (_) => errorResponse(429, 'too_many_requests', retryAfter: 300));
      await _tapText(tester, _zh[S.signIn]);
      expect(_text(S.signInFailedRateLimited), findsOneWidget);

      h.portal.json('POST /api/client/login', loginJson(), 201);
      h.portal.json(kTokenPath, {'state': 'something_new'});
      await _tapText(tester, _zh[S.signIn]);
      await h.elapse(tester, const Duration(seconds: 2));
      expect(h.session.signIn!.failure, SignInFailure.unknownState);
      expect(_text(S.signInFailedOther), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('browser could not be opened: the address is shown',
        (tester) async {
      await useWindow(tester, MacPoolMetrics.designWindow);
      final h = await signedOut(tester);
      h.openResult = false;
      await _tapText(tester, _zh[S.signIn]);
      expect(_text(S.openFailed), findsOneWidget);
      expect(find.text(loginJson()['url'] as String), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('a rejected token says the sign-in expired', (tester) async {
      await useWindow(tester, MacPoolMetrics.designWindow);
      final h = UiHarness();
      h.portal.standard();
      h.portal.on('GET /api/me', (_) => errorResponse(401, 'not_signed_in'));
      await h.storeToken();
      await h.start(tester);
      expect(h.session.signedOutReason, SignedOutReason.tokenRejected);
      expect(_text(S.sessionExpired), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('language switch on the sign-in screen', (tester) async {
      await useWindow(tester, MacPoolMetrics.designWindow);
      final h = await signedOut(tester);
      expect(find.text('登录 MacPool'), findsOneWidget);
      await _openMenu(tester, find.text(_zh[S.languageZh]));
      await tester.tap(find.text('English').last);
      await UiHarness.settle(tester);
      expect(h.language, MacPoolLanguage.en);
      expect(h.preferences.language, LanguageChoice.en);
      expect(find.text('Sign in to MacPool'), findsOneWidget);
      expect(find.text(_en[S.createAccount]), findsOneWidget);
      expect(find.text('登录 MacPool'), findsNothing);
      await h.tearDown(tester);
    });
  });

  group('machine list', () {
    testWidgets('every order maps to the expected status', (tester) async {
      await useWindow(tester, const Size(1100, 4000));
      final h = await signedIn(tester);
      for (final e in h.machines.entries) {
        expect(e.view.status, mixedStatuses[e.id], reason: e.id);
      }
      await h.tearDown(tester);
    });

    testWidgets('the action per status follows the API layer',
        (tester) async {
      await useWindow(tester, const Size(1100, 4000));
      final h = await signedIn(tester);
      final m = h.machines;
      for (final e in m.entries) {
        final card = find.byKey(ValueKey('macpool-machine-${e.id}'));
        final connect = find.byKey(ValueKey('macpool-connect-${e.id}'));
        final other = find.byKey(ValueKey('macpool-other-${e.id}'));
        if (!e.isCurrent && e.view.status != MachineStatus.history) {
          expect(card, findsNothing, reason: '${e.id} is not a machine');
          continue;
        }
        expect(card, findsOneWidget, reason: e.id);
        switch (e.view.status) {
          case MachineStatus.canConnect:
            expect(_buttonByKey(tester, 'macpool-connect-${e.id}').onPressed,
                isNotNull,
                reason: e.id);
            expect(other, findsNothing, reason: e.id);
          case MachineStatus.moving:
          case MachineStatus.onHold:
          case MachineStatus.reconfiguring:
          case MachineStatus.noAccess:
            expect(_buttonByKey(tester, 'macpool-connect-${e.id}').onPressed,
                isNull,
                reason: e.id);
            expect(other, findsNothing, reason: e.id);
          default:
            expect(connect, findsNothing, reason: e.id);
            expect(other,
                e.view.otherTools == OtherTools.none
                    ? findsNothing
                    : findsOneWidget,
                reason: e.id);
        }
        final toggle = find.byKey(ValueKey('macpool-accel-${e.id}'));
        expect(toggle, e.view.showToggle ? findsOneWidget : findsNothing,
            reason: e.id);
        if (e.view.showToggle) {
          final sw = tester.widget<MpSwitch>(toggle);
          expect(sw.onChanged != null, e.view.toggleEnabled, reason: e.id);
          expect(sw.value, e.order.rdHub!.on, reason: e.id);
        }
      }
      // The first machine that can connect gets the filled button.
      expect(_buttonByKey(tester, 'macpool-connect-167532d5-5f78-41bb-a418-7a3a2223ec5a').kind,
          ButtonKind.primary);
      expect(_buttonByKey(tester, 'macpool-connect-c30c88b7-cf10-46ba-a438-01335e314ed9').kind,
          ButtonKind.soft);
      await h.tearDown(tester);
    });

    testWidgets('callbacks receive the order', (tester) async {
      await useWindow(tester, const Size(1100, 4000));
      final h = await signedIn(tester);
      await tester.tap(
          find.byKey(const ValueKey('macpool-connect-167532d5-5f78-41bb-a418-7a3a2223ec5a')));
      await UiHarness.settle(tester);
      expect(h.connected, ['167532d5-5f78-41bb-a418-7a3a2223ec5a']);
      await tester.tap(find.text(_zh[S.rentAMac]));
      expect(h.portalOpened, 1);
      // The switch asks first; nothing is sent without confirming.
      await tester
          .tap(find.byKey(const ValueKey('macpool-accel-584e89d8-81a2-4439-abac-709ef47c1d79')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('macpool-accel-dialog')), findsOneWidget);
      expect(h.portal.count('POST /api/orders/584e89d8-81a2-4439-abac-709ef47c1d79/rd-hub'), 0);
      expect(h.toggles, isEmpty);
      await tester.tap(find.byKey(const ValueKey('macpool-accel-cancel')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('macpool-accel-dialog')), findsNothing);
      await h.tearDown(tester);
    });

    testWidgets('current machines come before ended ones', (tester) async {
      await useWindow(tester, const Size(1100, 4000));
      final h = await signedIn(tester);
      final heading = tester
          .getTopLeft(find.byKey(const ValueKey('macpool-history-heading')))
          .dy;
      for (final e in h.machines.current) {
        expect(
            tester
                .getTopLeft(find.byKey(ValueKey('macpool-machine-${e.id}')))
                .dy,
            lessThan(heading));
      }
      for (final e in h.machines.history) {
        expect(
            tester
                .getTopLeft(find.byKey(ValueKey('macpool-machine-${e.id}')))
                .dy,
            greaterThan(heading));
      }
      expect(find.text('进行中 16 · 排队中 2 · 已结束 3'), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('traffic is shown as the portal counts it', (tester) async {
      await useWindow(tester, const Size(1100, 4000));
      final h = await signedIn(tester);
      expect(find.text('已用 62.8 GB / 共 100.0 GB'), findsWidgets);
      expect(find.text('已用 95.9 GB / 共 100.0 GB'), findsOneWidget);
      expect(_text(S.trafficLow), findsOneWidget);
      expect(_text(S.trafficExhausted), findsOneWidget);
      expect(_text(S.trafficNone), findsOneWidget);
      expect(find.text('2027 年 1 月 18 日到期'), findsWidgets);
      expect(find.text('12 月 20 日 18:00 到期'), findsOneWidget);
      expect(find.text('宽限期截止 12 月 21 日 18:00'), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('stale list: banner, connect still works, toggle disabled',
        (tester) async {
      await useWindow(tester, const Size(1100, 4000));
      final h = await signedIn(tester);
      expect(find.byKey(const ValueKey('macpool-stale-banner')), findsNothing);
      expect(
          tester
              .widget<MpSwitch>(
                  find.byKey(const ValueKey('macpool-accel-584e89d8-81a2-4439-abac-709ef47c1d79')))
              .onChanged,
          isNotNull);

      h.portal.on('GET /api/orders', networkDown);
      h.portal.on('GET /api/me', networkDown);
      h.portal.on('GET /api/plans', networkDown);
      h.clock = h.clock.add(const Duration(minutes: 12));
      await h.machines.refresh();
      await UiHarness.settle(tester);

      expect(h.machines.isStale, isTrue);
      expect(find.byKey(const ValueKey('macpool-stale-banner')), findsOneWidget);
      expect(find.text('未能更新，显示的是 14:30 的数据 · 正在重试'), findsOneWidget);
      expect(_text(S.staleNetwork), findsOneWidget);
      expect(find.text('上次更新于 12 分钟前'), findsOneWidget);
      // Refresh shows that it is retrying on its own.
      expect(
          tester
              .widget<MpIconButton>(
                  find.byKey(const ValueKey('macpool-refresh')))
              .onPressed,
          isNull);
      // Connect works on the cached details.
      final connect = find.byKey(const ValueKey('macpool-connect-167532d5-5f78-41bb-a418-7a3a2223ec5a'));
      expect(_buttonByKey(tester, 'macpool-connect-167532d5-5f78-41bb-a418-7a3a2223ec5a').onPressed,
          isNotNull);
      await tester.tap(connect);
      expect(h.connected, ['167532d5-5f78-41bb-a418-7a3a2223ec5a']);
      // The switch needs the portal.
      for (final id in ['584e89d8-81a2-4439-abac-709ef47c1d79', 'c30c88b7-cf10-46ba-a438-01335e314ed9']) {
        expect(
            tester
                .widget<MpSwitch>(find.byKey(ValueKey('macpool-accel-$id')))
                .onChanged,
            isNull);
      }
      // The account read failed too: the sidebar says so.
      expect(find.byKey(const ValueKey('macpool-offline')), findsOneWidget);

      // The portal is back.
      h.portal.standard(orders: mixedOrders(UiHarness.t0));
      await h.elapse(tester, const Duration(seconds: 5));
      expect(h.machines.isStale, isFalse);
      expect(find.byKey(const ValueKey('macpool-stale-banner')), findsNothing);
      expect(find.byKey(const ValueKey('macpool-offline')), findsNothing);
      await h.tearDown(tester);
    });

    testWidgets('a running switch shows progress and locks the toggle',
        (tester) async {
      await useWindow(tester, const Size(1100, 4000));
      final h = await signedIn(tester);
      const id = '584e89d8-81a2-4439-abac-709ef47c1d79';
      h.portal.json('POST /api/orders/$id/rd-hub', {'order_id': id, 'on': true},
          202);
      h.portal.json('GET /api/orders/$id',
          uiOrder(id: id, hub: rdHubJson(settled: false, traffic: null)));
      unawaited(h.machines.setAcceleration(id, true));
      await UiHarness.settle(tester);
      expect(_text(S.turningOn), findsOneWidget);
      final sw = tester.widget<MpSwitch>(find.byKey(const ValueKey('macpool-accel-$id')));
      expect(sw.onChanged, isNull);
      expect(sw.value, isTrue);
      await h.tearDown(tester);
    });

    testWidgets('a refused switch shows why and can be dismissed',
        (tester) async {
      await useWindow(tester, const Size(1100, 4000));
      final h = await signedIn(tester);
      const id = 'e45657b1-0168-4b1e-a099-aec74ff39a5e';
      h.portal.on('POST /api/orders/$id/rd-hub',
          (_) => errorResponse(409, 'order_ending'));
      await h.machines.setAcceleration(id, false);
      await UiHarness.settle(tester);
      expect(_text(S.accelErrorEnding), findsOneWidget);
      final card = find.byKey(const ValueKey('macpool-machine-$id'));
      await tester.tap(find.descendant(
          of: card, matching: find.bySemanticsLabel(_zh[S.dismiss])));
      await UiHarness.settle(tester);
      expect(_text(S.accelErrorEnding), findsNothing);
      await h.tearDown(tester);
    });

    testWidgets('empty list offers the portal', (tester) async {
      await useWindow(tester, MacPoolMetrics.designWindow);
      final h = await signedIn(tester, orders: []);
      expect(find.byKey(const ValueKey('macpool-empty')), findsOneWidget);
      expect(_text(S.emptyTitle), findsOneWidget);
      await _tapText(tester, _zh[S.choosePlan]);
      expect(h.portalOpened, 1);
      await h.tearDown(tester);
    });

    testWidgets('loading shows placeholders', (tester) async {
      await useWindow(tester, MacPoolMetrics.designWindow);
      final pending = Completer<http.Response>();
      final h = await signedIn(tester, configure: (p) {
        p.on('GET /api/orders', (_) => pending.future);
      });
      expect(h.machines.status, MachineListStatus.loading);
      expect(find.byType(MpSkeletonCard), findsNWidgets(4));
      pending.complete(jsonResponse([orderJson()]));
      await UiHarness.settle(tester);
      expect(find.byType(MpSkeletonCard), findsNothing);
      expect(find.byKey(const ValueKey('macpool-machine-efd93e24-3850-47be-aeb0-baf5ea68002c')),
          findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('first load failed: full-page state with retry',
        (tester) async {
      await useWindow(tester, MacPoolMetrics.designWindow);
      final h = await signedIn(tester, configure: (p) {
        p.on('GET /api/orders', gatewayDown);
      });
      expect(h.machines.status, MachineListStatus.failed);
      expect(find.byKey(const ValueKey('macpool-load-failed')), findsOneWidget);
      expect(_text(S.errorService), findsOneWidget);
      expect(find.byKey(const ValueKey('macpool-stale-banner')), findsNothing);
      final before = h.portal.count('GET /api/orders');
      await _tapText(tester, _zh[S.retryNow]);
      expect(h.portal.count('GET /api/orders'), before + 1);
      await h.tearDown(tester);
    });

    testWidgets('sign out from the account menu', (tester) async {
      await useWindow(tester, MacPoolMetrics.designWindow);
      final h = await signedIn(tester);
      await _openMenu(tester, find.byKey(const ValueKey('macpool-account')));
      await _tapText(tester, _zh[S.signOut]);
      // Asks first; cancelling keeps the session.
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('macpool-sign-out-dialog')),
          findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('macpool-sign-out-cancel')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(h.portal.count('POST /api/logout'), 0);
      expect(h.session.isSignedIn, isTrue);
      await _openMenu(tester, find.byKey(const ValueKey('macpool-account')));
      await _tapText(tester, _zh[S.signOut]);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const ValueKey('macpool-sign-out-confirm')));
      await tester.pump(const Duration(milliseconds: 300));
      await UiHarness.settle(tester);
      expect(h.portal.count('POST /api/logout'), 1);
      expect(h.session.isSignedIn, isFalse);
      expect(find.byKey(const ValueKey('macpool-sign-in')), findsOneWidget);
      await h.tearDown(tester);
    });

    testWidgets('language switch from the account menu', (tester) async {
      await useWindow(tester, MacPoolMetrics.designWindow);
      final h = await signedIn(tester);
      await _openMenu(tester, find.byKey(const ValueKey('macpool-account')));
      await _tapText(tester, _zh[S.language]);
      // The preferences of the settings page.
      expect(find.byKey(const ValueKey('macpool-settings-preferences')),
          findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('macpool-language-en')));
      await UiHarness.settle(tester);
      await tester.tap(find.byKey(const ValueKey('macpool-nav-machines')));
      await UiHarness.settle(tester);
      expect(find.text('My machines'), findsOneWidget);
      expect(find.text(_en[S.connect]), findsWidgets);
      await h.tearDown(tester);
    });

    testWidgets('the sidebar collapses in a narrow window', (tester) async {
      await useWindow(tester, const Size(800, 600));
      final h = await signedIn(tester);
      expect(
          tester.getSize(find.byKey(const ValueKey('macpool-rail'))).width,
          MacPoolMetrics.railCollapsedWidth);
      expect(find.byType(MacPoolLogo), findsNothing);
      await h.tearDown(tester);
      await useWindow(tester, MacPoolMetrics.designWindow);
      final h2 = await signedIn(tester);
      expect(
          tester.getSize(find.byKey(const ValueKey('macpool-rail'))).width,
          MacPoolMetrics.railWidth);
      await h2.tearDown(tester);
    });
  });

  group('strings and formatting', () {
    test('every text exists in both languages, without exclamation marks', () {
      for (final l in MacPoolLanguage.values) {
        final table = MacPoolStrings.tableOf(l);
        for (final k in S.values) {
          expect(table[k], isNotNull, reason: '${l.name} ${k.name}');
          expect(table[k], isNot(contains('!')), reason: k.name);
          expect(table[k], isNot(contains('！')), reason: k.name);
        }
      }
    });

    test('placeholders match between the languages', () {
      final re = RegExp(r'\{(\w+)\}');
      for (final k in S.values) {
        Set<String> names(MacPoolLanguage l) => re
            .allMatches(MacPoolStrings.tableOf(l)[k]!)
            .map((m) => m.group(1)!)
            .toSet();
        expect(names(MacPoolLanguage.zh), names(MacPoolLanguage.en),
            reason: k.name);
      }
    });

    test('traffic: decimal units, rounded down', () {
      expect(formatBytes(0), '0.0 GB');
      expect(formatBytes(-5), '0.0 GB');
      expect(formatBytes(860000000), '860 MB');
      expect(formatBytes(100000000000), '100.0 GB');
      // 100 GB with 62.8 GB used, as the portal sends and shows it.
      expect(formatBytes(62800000000), '62.8 GB');
      expect(formatBytes(100000000000 - 62800000000), '37.2 GB');
      expect(formatBytes((37.2 * kGb).round()), '37.2 GB');
      // The binary GiB and MiB are not whole decimal units.
      expect(formatBytes(1024 * 1024 * 1024), '1.0 GB'); // 1.07 GB
      expect(formatBytes(100 * 1024 * 1024 * 1024), '107.3 GB');
      expect(formatBytes(860 * 1024 * 1024), '901 MB'); // 901.77 MB
      // Never rounded up: what is left is not shown as more.
      expect(formatBytes(37299999999), '37.2 GB');
      expect(formatBytes(999999999), '999 MB');
      expect(formatBytes(1999999), '1 MB');
      // A little left is not shown as none.
      expect(formatBytes(1), '<1 MB');
      expect(formatBytes(999999), '<1 MB');
      expect(formatBytes(1000000), '1 MB');
    });

    test('pack sizes: whole decimal GB', () {
      expect(formatPackBytes(50000000000), '50 GB');
      expect(wholeGb(50000000000), 50);
      expect(formatPackBytes(100000000000), '100 GB');
      expect(wholeGb(100000000000), 100);
      // 50 GiB is whole in binary but not in decimal.
      expect(wholeGb(50 * 1024 * 1024 * 1024), isNull);
      expect(formatPackBytes(50 * 1024 * 1024 * 1024), '53.6 GB');
      // 125 GB is whole in decimal but not in binary.
      expect((125 * kGb) % (1024 * 1024 * 1024), isNot(0));
      expect(wholeGb(125 * kGb), 125);
      expect(formatPackBytes(125 * kGb), '125 GB');
      expect(wholeGb(0), isNull);
      expect(wholeGb(null), isNull);
      expect(wholeGb(50000000001), isNull);
      expect(formatPackBytes(50500000000), '50.5 GB');
    });

    test('dates and relative times', () {
      final now = DateTime(2026, 12, 19, 14, 30);
      expect(formatDate(_zh, DateTime(2027, 1, 18), now), '2027 年 1 月 18 日');
      expect(formatDate(_zh, DateTime(2026, 12, 30), now), '12 月 30 日');
      expect(formatDate(_en, DateTime(2027, 1, 18), now), 'Jan 18, 2027');
      expect(formatDate(_en, DateTime(2026, 12, 30), now), 'Dec 30');
      expect(formatAgo(_zh, now.subtract(const Duration(seconds: 20)), now),
          '刚刚');
      expect(formatAgo(_zh, now.subtract(const Duration(minutes: 2)), now),
          '2 分钟前');
      expect(formatAgo(_en, now.subtract(const Duration(hours: 3)), now),
          '3 hours ago');
      expect(formatMoment(_zh, DateTime(2026, 12, 19, 9, 5), now), '09:05');
      expect(formatMoment(_en, DateTime(2026, 12, 18, 9, 5), now),
          'Dec 18 09:05');
    });

    test('every icon and illustration path parses', () {
      const icons = MacPoolIcons.all;
      for (final icon in icons) {
        for (final d in icon.paths) {
          final b = parseSvgPath(d).getBounds();
          // Arcs may bulge a little past the grid.
          expect(b.left, greaterThanOrEqualTo(-1), reason: d);
          expect(b.right, lessThanOrEqualTo(25), reason: d);
          expect(b.top, greaterThanOrEqualTo(-1), reason: d);
          expect(b.bottom, lessThanOrEqualTo(25), reason: d);
        }
      }
    });
  });
}
