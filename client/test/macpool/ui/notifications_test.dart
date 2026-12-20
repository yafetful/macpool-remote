import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../api/fixtures.dart';
import '../state/harness.dart';
import 'ui_harness.dart';

// The notifications page (design C1). All values are fake.

const _zh = MacPoolStrings(MacPoolLanguage.zh);
const _list = 'GET /api/notifications';
const _readAll = 'POST /api/notifications/read';
String _readOne(int id) => 'POST /api/notifications/$id/read';

Finder _key(String k) => find.byKey(ValueKey(k));

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.tap(f);
  await UiHarness.settle(t);
}

Future<UiHarness> _start(WidgetTester tester,
    {List<Map<String, dynamic>>? list,
    int unread = 3,
    void Function(FakePortal p)? configure}) async {
  await useWindow(tester, const Size(1100, 1600));
  return signedIn(tester,
      orders: [uiOrder(id: '74de2e37-b1cd-4698-a171-5f478452096f', hub: rdHubJson(traffic: traffic(82, 100)))],
      configure: (p) {
    p.json('GET /api/me', meJson(unread: unread, displayName: 'Demo'));
    p.json(_list, list ?? sampleNotifications());
    p.json(_readAll, {'ok': true});
    for (var i = 1; i <= 9; i++) {
      p.json(_readOne(i), {'ok': true});
    }
    configure?.call(p);
  });
}

Future<void> _openPage(WidgetTester t) async {
  await _tap(t, _key('macpool-nav-notifications'));
  expect(_key('macpool-notifications'), findsOneWidget);
}

void main() {
  testWidgets('the sidebar shows the unread count and opens the page',
      (tester) async {
    final h = await _start(tester);
    expect(
        find.descendant(
            of: _key('macpool-nav-notifications'), matching: find.text('3')),
        findsOneWidget);
    expect(h.portal.count(_list), 0, reason: 'read when the page opens');
    await _openPage(tester);
    expect(h.portal.count(_list), 1);
    await h.tearDown(tester);
  });

  testWidgets('loading, then the list grouped by local day', (tester) async {
    final pending = Completer<http.Response>();
    final h = await _start(tester,
        configure: (p) => p.on(_list, (_) => pending.future));
    await _openPage(tester);
    expect(_key('macpool-notifications-loading'), findsOneWidget);
    pending.complete(jsonResponse(sampleNotifications()));
    await UiHarness.settle(tester);
    expect(_key('macpool-notifications-loading'), findsNothing);
    for (final t in [_zh[S.today], _zh[S.yesterday], _zh[S.earlier]]) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    // Local times.
    expect(find.text('5 分钟前'), findsOneWidget);
    expect(find.text('昨天 18:30'), findsOneWidget);
    expect(find.text('12 月 14 日'), findsOneWidget);
    // Native texts with the machine's name from the list.
    expect(find.text(_zh[S.nDeliveredTitle]), findsOneWidget);
    expect(find.text('标准版已准备好，可以连接了。'), findsOneWidget);
    expect(find.text('标准版已用 82.0 GB / 共 100.0 GB。'), findsOneWidget);
    // Unread ones are marked; read ones are not.
    for (final id in [5, 4, 3]) {
      expect(_key('macpool-unread-$id'), findsOneWidget, reason: '$id');
    }
    expect(_key('macpool-unread-2'), findsNothing);
    await h.tearDown(tester);
  });

  testWidgets('a click marks one read; the badge follows', (tester) async {
    final h = await _start(tester);
    await _openPage(tester);
    await _tap(tester, _key('macpool-notification-5'));
    expect(h.portal.count(_readOne(5)), 1);
    // It follows its link: the machine.
    expect(_key('macpool-machine-detail'), findsOneWidget);
    expect(
        find.descendant(
            of: _key('macpool-nav-notifications'), matching: find.text('2')),
        findsOneWidget);
    // The portal has it read now; the page reads the list again.
    h.portal.json(_list, sampleNotifications()..first['read'] = true);
    await _tap(tester, _key('macpool-detail-back'));
    expect(_key('macpool-unread-5'), findsNothing);
    // Already read: no call.
    await _tap(tester, _key('macpool-notification-2'));
    expect(h.portal.count(_readOne(2)), 0);
    await h.tearDown(tester);
  });

  testWidgets('mark all read', (tester) async {
    final h = await _start(tester);
    await _openPage(tester);
    await _tap(tester, _key('macpool-mark-all-read'));
    expect(h.portal.count(_readAll), 1);
    for (final id in [5, 4, 3]) {
      expect(_key('macpool-unread-$id'), findsNothing);
    }
    expect(_key('macpool-mark-all-read'), findsNothing);
    expect(
        find.descendant(
            of: _key('macpool-nav-notifications'), matching: find.text('3')),
        findsNothing);
    await h.tearDown(tester);
  });

  testWidgets('a failed mark is undone and said', (tester) async {
    final h = await _start(tester,
        configure: (p) => p.on(_readAll, networkDown));
    await _openPage(tester);
    await _tap(tester, _key('macpool-mark-all-read'));
    expect(_key('macpool-mark-failed'), findsOneWidget);
    expect(find.text(_zh[S.notifMarkFailed]), findsOneWidget);
    expect(_key('macpool-unread-5'), findsOneWidget);
    await _tap(
        tester,
        find.descendant(
            of: _key('macpool-mark-failed'),
            matching: find.bySemanticsLabel(_zh[S.dismiss])));
    expect(_key('macpool-mark-failed'), findsNothing);
    await h.tearDown(tester);
  });

  testWidgets('a native kind links to the machine; back returns here',
      (tester) async {
    final h = await _start(tester);
    await _openPage(tester);
    await _tap(tester, _key('macpool-notification-machine-5'));
    expect(_key('macpool-machine-detail'), findsOneWidget);
    expect(h.portal.count(_readOne(5)), 1);
    // The back button names where it goes.
    expect(
        find.descendant(
            of: _key('macpool-detail-back'),
            matching: find.text(_zh[S.navNotifications])),
        findsOneWidget);
    await _tap(tester, _key('macpool-detail-back'));
    expect(_key('macpool-notifications'), findsOneWidget);
    await h.tearDown(tester);
  });

  testWidgets('an unknown kind opens the portal notifications page',
      (tester) async {
    final h = await _start(tester, configure: (p) {
      p.json('POST /api/client/web-link',
          {'url': '$kBase/api/client/web?code=x&next=y', 'expires_in': 60}, 201);
    });
    await _openPage(tester);
    expect(find.text(_zh[S.nOtherTitle]), findsOneWidget);
    expect(find.text(_zh[S.nOtherBody]), findsOneWidget);
    await _tap(tester, _key('macpool-notification-web-3'));
    expect(
        jsonDecode(h.portal.of('POST /api/client/web-link').single.body)['path'],
        WebPaths.notifications);
    expect(h.opened, hasLength(1));
    expect(h.portal.count(_readOne(3)), 1);
    await h.tearDown(tester);
  });

  testWidgets('a portal page that cannot be opened offers the fallback',
      (tester) async {
    final h = await _start(tester,
        configure: (p) => p.on('POST /api/client/web-link', networkDown));
    await _openPage(tester);
    await _tap(tester, _key('macpool-notification-devices-1'));
    expect(_key('macpool-portal-failure'), findsOneWidget);
    await _tap(tester, _key('macpool-open-without-sign-in'));
    expect(h.opened.single.toString(), '$kBase/account#devices');
    await h.tearDown(tester);
  });

  testWidgets('the unread filter', (tester) async {
    final h = await _start(tester);
    await _openPage(tester);
    expect(find.text('未读 3'), findsOneWidget);
    await _tap(tester, _key('macpool-filter-unread'));
    expect(_key('macpool-notification-2'), findsNothing);
    expect(_key('macpool-notification-5'), findsOneWidget);
    await _tap(tester, _key('macpool-mark-all-read'));
    expect(_key('macpool-notifications-none-unread'), findsOneWidget);
    await _tap(tester, find.text(_zh[S.showAll]));
    expect(_key('macpool-notification-2'), findsOneWidget);
    await h.tearDown(tester);
  });

  testWidgets('empty', (tester) async {
    final h = await _start(tester, list: [], unread: 0);
    await _openPage(tester);
    expect(_key('macpool-notifications-empty'), findsOneWidget);
    expect(find.text(_zh[S.notifEmptyTitle]), findsOneWidget);
    expect(_key('macpool-mark-all-read'), findsNothing);
    await h.tearDown(tester);
  });

  testWidgets('first load failed: retry', (tester) async {
    final h = await _start(tester, configure: (p) => p.on(_list, networkDown));
    await _openPage(tester);
    expect(_key('macpool-notifications-failed'), findsOneWidget);
    expect(find.text(_zh[S.notifErrorNetwork]), findsOneWidget);
    h.portal.json(_list, sampleNotifications());
    await _tap(tester, find.text(_zh[S.retryNow]));
    expect(_key('macpool-notification-5'), findsOneWidget);
    await h.tearDown(tester);
  });

  testWidgets('portal unreachable: the previous list stays, marked stale',
      (tester) async {
    final h = await _start(tester);
    await _openPage(tester);
    h.portal.on(_list, gatewayDown);
    h.clock = h.clock.add(const Duration(minutes: 12));
    await h.notifications.load();
    await UiHarness.settle(tester);
    expect(_key('macpool-notifications-stale'), findsOneWidget);
    expect(find.text('暂时无法更新，显示的是 14:30 的通知。'), findsOneWidget);
    expect(_key('macpool-notification-5'), findsOneWidget);
    h.portal.json(_list, sampleNotifications());
    await _tap(tester, _key('macpool-notifications-retry'));
    expect(_key('macpool-notifications-stale'), findsNothing);
    await h.tearDown(tester);
  });

  test('every native kind has its own text; others are generic', () {
    final now = UiHarness.t0;
    for (final k in NotificationKind.values) {
      final n = PortalNotification.fromJson(notificationJson(1, k.wire, data: {
        'order_id': '74de2e37-b1cd-4698-a171-5f478452096f',
        'by': 'operator',
        'gift_gb': 100,
        'used_bytes': kGb,
        'total_bytes': 2 * kGb,
        'bytes': 50 * kGb,
        'expires_at': iso(now.add(const Duration(days: 2))),
        'device_name': 'Test-PC',
        'platform': 'Windows',
        'version': '2.0.0',
      }));
      for (final s in [_zh, const MacPoolStrings(MacPoolLanguage.en)]) {
        final text = notificationText(s, n, now: now);
        expect(text.title, isNotEmpty);
        expect(text.body, isNot(contains('{')), reason: k.name);
        if (k == NotificationKind.other) {
          expect(text.title, s[S.nOtherTitle]);
        } else {
          expect(text.title, isNot(s[S.nOtherTitle]), reason: k.name);
        }
      }
    }
    final added = PortalNotification.fromJson(notificationJson(
        1, 'rd_traffic_added',
        data: {'order_id': '74de2e37-b1cd-4698-a171-5f478452096f', 'bytes': 50 * kGb, 'by': 'purchase'}));
    expect(notificationText(_zh, added, now: now).body,
        '74DE2E37增加了 50 GB 加速流量。');
  });
}
