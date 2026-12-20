import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

void main() {
  group('ClientConfig', () {
    test('reads the documented example', () {
      final c = ClientConfig.fromJson({
        'minimum_version': '2.0.0',
        'latest_version': '2.1.0',
        'download_url': 'https://example.com/remote',
        'tool_downloads': {
          'uu': 'https://uu.example.com/',
          'rustdesk': 'https://rustdesk.example.com/',
          'future_tool': 'https://tool.example.com/',
        },
        'some_new_field': 1,
      });
      expect(c.minimumVersion, '2.0.0');
      expect(c.latestVersion, '2.1.0');
      expect(c.uuDownloadUrl, 'https://uu.example.com/');
      expect(c.rustdeskDownloadUrl, 'https://rustdesk.example.com/');
      expect(c.toolDownloads, hasLength(3));
    });

    test('versions are nullable', () {
      final c = ClientConfig.fromJson({
        'minimum_version': null,
        'latest_version': null,
        'download_url': 'https://example.com/remote',
        'tool_downloads': {},
      });
      expect(c.minimumVersion, isNull);
      expect(checkUpdate('1.0.0', c), UpdateRequirement.none);
    });
  });

  group('checkUpdate', () {
    ClientConfig cfg(String? min, String? latest) => ClientConfig(
        minimumVersion: min,
        latestVersion: latest,
        downloadUrl: 'https://example.com/remote',
        toolDownloads: const {});

    test('no config read yet means no requirement', () {
      expect(checkUpdate('1.0.0', null), UpdateRequirement.none);
    });
    test('below minimum', () {
      expect(checkUpdate('2.9.9', cfg('2.10.0', '2.10.0')),
          UpdateRequirement.updateRequired);
    });
    test('below latest only', () {
      expect(checkUpdate('2.10.0', cfg('2.0.0', '2.10.1')),
          UpdateRequirement.updateAvailable);
    });
    test('up to date', () {
      expect(checkUpdate('2.10.1', cfg('2.0.0', '2.10.1')),
          UpdateRequirement.none);
    });
    test('malformed server versions are ignored', () {
      expect(
          checkUpdate('1.0.0', cfg('2.0', 'latest')), UpdateRequirement.none);
    });
  });

  group('Order', () {
    test('reads every documented field', () {
      final o = Order.fromJson(orderJson(
        pendingPayment: {
          'id': 'pay-test-1',
          'url': 'https://checkout.example.com/test',
          'purpose': 'rd_traffic',
          'amount_cents': 590,
          'currency': 'USD',
          'rd_bytes': 50000000000,
          'state': 'pending',
        },
      ));
      expect(o.id, 'efd93e24-3850-47be-aeb0-baf5ea68002c');
      expect(o.plan, 'm4-test');
      expect(o.planName.pick(zhFirst: true, fallback: o.plan), 'Test plan');
      expect(o.state, OrderState.active);
      expect(o.state.hasMachine, isTrue);
      expect(o.termUnit, TermUnit.month);
      expect(o.expiresAt, DateTime.utc(2027, 1, 19, 8, 30));
      expect(o.graceEndsAt, isNull);
      expect(o.endsAt, isNull);
      expect(o.onHold, isFalse);
      expect(o.holdReason, isNull);
      expect(o.usableAccess!.rustdeskId, 'RD-TEST-0001');
      expect(o.usableAccess!.remotePassword, 'fake-remote-password');
      expect(o.usableAccess!.uuDeviceCode, 'UU-TEST-0001');
      expect(o.usableAccess!.username, 'test-user');
      expect(o.presence!.state, PresenceState.online);
      expect(o.rdHub!.available, isTrue);
      expect(o.rdHub!.traffic!.remainingBytes, 98711509812);
      expect(o.rdHub!.traffic!.asOf, DateTime.utc(2026, 12, 19, 8, 30));
      expect(o.rdHub!.packs.map((p) => p.gb), [50, 100]);
      expect(o.rdHub!.currency, 'USD');
      expect(o.pendingPayment!.id, 'pay-test-1');
      expect(o.pendingPayment!.rdBytes, 50000000000);
      expect(o.createdAt, DateTime.utc(2026, 12, 1));
    });

    test('rd_hub.packs_on_sale: read when sent, null when absent', () {
      final hub = Order.fromJson(orderJson(
              rdHub: rdHubJson(on: false, packs: [], packsOnSale: [
        {'gb': 50, 'cents': 590},
        {'gb': 100, 'cents': 1190},
      ])))
          .rdHub!;
      expect(hub.packs, isEmpty);
      expect(hub.packsOnSale!.map((p) => (p.gb, p.cents)),
          [(50, 590), (100, 1190)]);
      expect(
          Order.fromJson(orderJson(rdHub: rdHubJson(packsOnSale: [])))
              .rdHub!
              .packsOnSale,
          isEmpty);
      expect(Order.fromJson(orderJson()).rdHub!.packsOnSale, isNull);
      final explicitNull = orderJson();
      (explicitNull['rd_hub'] as Map)['packs_on_sale'] = null;
      expect(Order.fromJson(explicitNull).rdHub!.packsOnSale, isNull);
    });

    test('pending_payment: method and charged amount, when sent', () {
      Map<String, dynamic> pending([Map<String, dynamic> extra = const {}]) =>
          {
            'id': 'pay-test-1',
            'url': 'https://checkout.example.com/test',
            'purpose': 'rd_traffic',
            'amount_cents': 590,
            'currency': 'USD',
            'rd_bytes': 50000000000,
            ...extra,
          };
      final alipay = Order.fromJson(orderJson(
              pendingPayment: pending({
        'method': 'alipay',
        'charge_amount_cents': 4248,
        'charge_currency': 'CNY',
      })))
          .pendingPayment!;
      expect(alipay.method, PaymentMethod.alipay);
      expect(alipay.chargeAmountCents, 4248);
      expect(alipay.chargeCurrency, 'CNY');

      final card = Order.fromJson(orderJson(
              pendingPayment: pending({
        'method': 'card',
        'charge_amount_cents': null,
        'charge_currency': null,
      })))
          .pendingPayment!;
      expect(card.method, PaymentMethod.card);
      expect(card.chargeAmountCents, isNull);
      expect(card.chargeCurrency, isNull);

      // An older portal: the six fields only.
      final old = Order.fromJson(orderJson(pendingPayment: pending()))
          .pendingPayment!;
      expect(old.method, isNull);
      expect(old.chargeAmountCents, isNull);
      expect(old.chargeCurrency, isNull);
      expect(
          Order.fromJson(orderJson(pendingPayment: pending({'method': 'wire'})))
              .pendingPayment!
              .method,
          PaymentMethod.other);
    });

    test('unknown enum values map to other and never throw', () {
      final json = orderJson(
        state: 'brand_new_state',
        holdReason: 'brand_new_reason',
        rdHub: rdHubJson(refusal: 'brand_new_refusal'),
      );
      json['term_unit'] = 'fortnight';
      json['presence'] = {'state': 'teleported', 'last_seen_at': null};
      final o = Order.fromJson(json);
      expect(o.state, OrderState.other);
      expect(o.holdReason, HoldReason.other);
      expect(o.termUnit, TermUnit.other);
      expect(o.presence!.state, PresenceState.other);
      expect(o.presence!.lastSeenAt, isNull);
      expect(o.rdHub!.refusal, RdHubRefusal.other);
    });

    test('documented presence "unknown" is kept apart from other', () {
      final json = orderJson();
      json['presence'] = {'state': 'unknown', 'last_seen_at': null};
      expect(Order.fromJson(json).presence!.state, PresenceState.unknown);
    });

    test('unknown fields are ignored at every level', () {
      final json = orderJson();
      json['new_top_level'] = {'x': 1};
      (json['rd_hub'] as Map)['new_hub_field'] = [1, 2];
      ((json['rd_hub'] as Map)['traffic'] as Map)['new_traffic_field'] = 'x';
      (json['access'] as Map)['new_access_field'] = true;
      expect(() => Order.fromJson(json), returnsNormally);
    });

    test('nullable parts may be null', () {
      final json = orderJson(access: null, rdHub: null);
      json['presence'] = null;
      json['plan_name'] = {'zh': null, 'en': null};
      json['expires_at'] = null;
      final o = Order.fromJson(json);
      expect(o.usableAccess, isNull);
      expect(o.rdHub, isNull);
      expect(o.presence, isNull);
      expect(o.expiresAt, isNull);
      expect(o.planName.pick(zhFirst: false, fallback: o.plan), 'm4-test');
    });

    test('usableAccess is null whenever access must not be used or shown', () {
      for (final json in [
        orderJson(onHold: true, holdReason: 'machine_unenrolled'),
        orderJson(moving: true),
        orderJson(reconfiguring: true),
        orderJson(reconfiguring: true, reinstalling: true),
        orderJson(state: 'ended'),
        orderJson(state: 'queued'),
        orderJson(state: 'some_future_state'),
        orderJson(access: {...accessJson(), 'rustdesk_id': ''}),
      ]) {
        expect(Order.fromJson(json).usableAccess, isNull, reason: '$json');
      }
      expect(Order.fromJson(orderJson(state: 'grace')).usableAccess, isNotNull);
    });

    test('a missing required field is a FormatException', () {
      final json = orderJson()..remove('on_hold');
      expect(() => Order.fromJson(json), throwsFormatException);
    });

    test('list', () {
      final list =
          Order.listFromJson([orderJson(), orderJson(id: 'a7e0b0a0-c016-499d-a84c-54d256cf4548')]);
      expect(list.map((o) => o.id), ['efd93e24-3850-47be-aeb0-baf5ea68002c', 'a7e0b0a0-c016-499d-a84c-54d256cf4548']);
    });
  });

  group('Payment', () {
    test('reads the documented example', () {
      final p = Payment.fromJson(paymentJson());
      expect(p.state, PaymentState.pending);
      expect(p.method, PaymentMethod.card);
      expect(p.url, isNotNull);
      expect(p.amountCents, 590);
      expect(p.rdBytes, 50000000000);
      expect(p.confirmedAt, isNull);
    });

    test('alipay charge fields and unknown state/method', () {
      final json = paymentJson(state: 'refunded')
        ..['method'] = 'wechat'
        ..['charge_amount_cents'] = 4200
        ..['charge_currency'] = 'CNY';
      final p = Payment.fromJson(json);
      expect(p.state, PaymentState.other);
      expect(p.method, PaymentMethod.other);
      expect(p.chargeAmountCents, 4200);
      expect(p.url, isNull);
    });

    test('created payment carries the exact Alipay charge', () {
      final created = TrafficPurchase.fromJson({
        'order_id': 'efd93e24-3850-47be-aeb0-baf5ea68002c',
        'payment': {
          'id': 'pay-test-1',
          'state': 'pending',
          'amount_cents': 590,
          'currency': 'USD',
          'method': 'alipay',
          'charge_amount_cents': 4248,
          'charge_currency': 'CNY',
          'url': 'https://checkout.example.com/test',
        },
      }).payment;
      expect(created.chargeAmountCents, 4248);
      expect(created.chargeCurrency, 'CNY');
      final card = CreatedPayment.fromJson({
        'id': 'pay-test-2',
        'state': 'pending',
        'amount_cents': 590,
        'currency': 'USD',
        'method': 'card',
        'charge_amount_cents': null,
        'charge_currency': null,
        'url': null,
      });
      expect(card.chargeAmountCents, isNull);
      expect(card.chargeCurrency, isNull);
      // Answers without the two fields are still read.
      final bare = CreatedPayment.fromJson({
        'id': 'pay-test-3',
        'state': 'pending',
        'amount_cents': 590,
        'currency': 'USD',
        'method': 'card',
        'url': null,
      });
      expect(bare.chargeAmountCents, isNull);
    });
  });

  group('Auth models', () {
    test('LoginStart', () {
      final s = LoginStart.fromJson({
        'id': 'login-test-1',
        'code': '000000',
        'url': 'https://example.com/client-login?request=login-test-1',
        'register_url': 'https://example.com/register',
        'expires_in': 600,
        'interval': 2,
      });
      expect(s.interval, const Duration(seconds: 2));
      expect(s.expiresIn, const Duration(minutes: 10));
    });

    test('token poll states', () {
      for (final s in ['pending', 'denied', 'expired']) {
        expect(TokenPollResult.fromJson({'state': s}).state.wire, s);
      }
      expect(TokenPollResult.fromJson({'state': 'paused'}).state,
          TokenPollState.other);
      final ok = TokenPollResult.fromJson({
        'state': 'approved',
        'token': 'fake-token',
        'email': 'c@example.com',
        'idle_lifetime': 7776000,
      });
      expect(ok.token, 'fake-token');
      expect(ok.idleLifetime, const Duration(days: 90));
    });

    test('approved without a token is a FormatException', () {
      expect(() => TokenPollResult.fromJson({'state': 'approved'}),
          throwsFormatException);
    });

    test('session with numeric id and unknown platform', () {
      final s = SignedInSession.fromJson({
        'id': 7,
        'device_name': 'Test-PC',
        'platform': 'Linux',
        'version': '2.0.0',
        'signed_in_at': '2026-12-19T08:30:00Z',
        'last_used_at': null,
        'current': true,
      });
      expect(s.id, '7');
      expect(s.platform, ClientPlatform.other);
      expect(s.lastUsedAt, isNull);
    });

    test('normalizeDeviceName', () {
      expect(normalizeDeviceName('  Test-PC '), 'Test-PC');
      expect(normalizeDeviceName('   '), isNull);
      final long = '\u{1F600}' * 150;
      expect(normalizeDeviceName(long)!.runes.length, kMaxDeviceNameLength);
    });
  });

  group('Account and notice', () {
    test('me', () {
      final a = Account.fromJson({
        'email': 'c@example.com',
        'display_name': null,
        'locale': 'fr',
        'unread': 3,
        'email_verified': true,
        'suspended': {'reason': null, 'since': '2026-12-19T08:30:00Z'},
        'balance': 'ignored',
      });
      expect(a.shownName, 'c@example.com');
      expect(a.locale, PortalLocale.other);
      expect(a.suspended!.reason, isNull);
      expect(a.suspended!.since, DateTime.utc(2026, 12, 19, 8, 30));
    });

    test('notice', () {
      expect(Notice.fromStatusJson({'notice': null}), isNull);
      expect(Notice.fromStatusJson({'other': 1}), isNull);
      final n = Notice.fromStatusJson({
        'notice': {
          'active': true,
          'message_zh': 'zh text',
          'message_en': 'en text'
        },
      });
      expect(n!.messageFor(PortalLocale.zh), 'zh text');
      expect(n.messageFor(PortalLocale.other), 'en text');
      expect(
          Notice.fromStatusJson({
            'notice': {'active': false, 'message_zh': '', 'message_en': ''},
          }),
          isNull);
    });
  });

  group('Notifications', () {
    test('known kinds with typed data', () {
      final list = PortalNotification.listFromJson([
        {
          'id': 123,
          'kind': 'rd_traffic_out',
          'data': {
            'order_id': 'efd93e24-3850-47be-aeb0-baf5ea68002c',
            'used_bytes': 1,
            'total_bytes': 1
          },
          'created_at': '2026-12-19T08:30:00Z',
          'read': false,
        },
        {
          'id': 124,
          'kind': 'rd_hub_on',
          'data': {'order_id': 'efd93e24-3850-47be-aeb0-baf5ea68002c', 'by': 'customer', 'gift_gb': 0},
          'created_at': '2026-12-19T08:30:00Z',
          'read': true,
        },
        {
          'id': 125,
          'kind': 'client_signed_in',
          'data': {
            'device_name': 'Test-PC',
            'platform': 'Windows',
            'version': '2.0.0'
          },
          'created_at': '2026-12-19T08:30:00Z',
          'read': true,
        },
      ]);
      expect(list[0].kind, NotificationKind.rdTrafficOut);
      expect(list[0].orderId, 'efd93e24-3850-47be-aeb0-baf5ea68002c');
      expect(list[0].totalBytes, 1);
      expect(list[1].by, NotificationActor.customer);
      expect(list[1].giftGb, 0);
      expect(list[2].platform, ClientPlatform.windows);
      expect(list[2].deviceName, 'Test-PC');
    });

    test('unknown kind and odd data never throw', () {
      final n = PortalNotification.fromJson({
        'id': 1,
        'kind': 'invoice_ready',
        'data': {
          'order_id': ['x'],
          'used_bytes': 'many',
          'by': 'robot'
        },
        'created_at': '2026-12-19T08:30:00Z',
        'read': false,
      });
      expect(n.kind, NotificationKind.other);
      expect(n.rawKind, 'invoice_ready');
      expect(n.orderId, isNull);
      expect(n.usedBytes, isNull);
      expect(n.by, NotificationActor.other);
      final noData = PortalNotification.fromJson({
        'id': 2,
        'kind': 'order_delivered',
        'created_at': '2026-12-19T08:30:00Z',
        'read': false,
      });
      expect(noData.data, isEmpty);
    });

    test('kinds that invalidate cached access', () {
      expect(NotificationKind.passwordReset.invalidatesAccess, isTrue);
      expect(NotificationKind.rdHubOn.invalidatesAccess, isFalse);
    });
  });

  group('WebPaths', () {
    test('order pages', () {
      expect(WebPaths.sshKey('efd93e24-3850-47be-aeb0-baf5ea68002c'), '/orders/efd93e24-3850-47be-aeb0-baf5ea68002c#ssh-key');
      expect(
          WebPaths.changeEgress('efd93e24-3850-47be-aeb0-baf5ea68002c'), '/orders/efd93e24-3850-47be-aeb0-baf5ea68002c/egress');
      expect(WebPaths.order('a/b'), '/orders/a%2Fb');
    });

    test('path validation', () {
      expect(WebPaths.isValidWebLinkPath('/orders'), isTrue);
      expect(WebPaths.isValidWebLinkPath('/account#devices'), isTrue);
      expect(WebPaths.isValidWebLinkPath('orders'), isFalse);
      expect(WebPaths.isValidWebLinkPath('//evil.example.com'), isFalse);
      expect(WebPaths.isValidWebLinkPath('/api/orders'), isFalse);
      expect(WebPaths.isValidWebLinkPath('/api'), isFalse);
    });

    test('public page URL', () {
      expect(publicPageUrl('https://example.com/', WebPaths.terms),
          'https://example.com/terms');
    });

    test('pages that need no sign-in', () {
      for (final p in [
        WebPaths.terms,
        WebPaths.privacy,
        WebPaths.help,
        WebPaths.faq,
        WebPaths.download,
      ]) {
        expect(WebPaths.isPublicPage(p), isTrue, reason: p);
      }
      expect(WebPaths.isPublicPage(WebPaths.notifications), isFalse);
      expect(WebPaths.isPublicPage(WebPaths.order('efd93e24-3850-47be-aeb0-baf5ea68002c')), isFalse);
      expect(WebPaths.isPublicPage('/terms#x'), isFalse);
    });
  });
}
