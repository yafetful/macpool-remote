// Renders the phone screens (MacPoolRemoteMobileHome) to PNG files for
// people to look at, at 390 x 844 (some at 360 x 640, some taller to show a
// whole page, one tablet), light and dark, Chinese and English, and with the
// system's text 30 % larger. A drawn status bar and gesture bar sit over the
// safe areas the test gives the screen. Nothing is compared.
//
// Skipped unless MACPOOL_SHOT_DIR is set; the fonts and the capture are in
// shot_harness.dart. Group name: "phone screenshots".

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/state/state.dart';
import 'package:flutter_hbb/macpool/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../api/fixtures.dart';
import '../state/harness.dart';
import 'shot_harness.dart';
import 'ui_harness.dart';

const _phone = Size(390, 844);
const _small = Size(360, 640);

/// The safe areas of the drawn phone: a status bar and a gesture bar.
const _statusBar = 32.0;
const _gestureBar = 20.0;

/// A status bar ("9:41") and a gesture bar drawn over the safe areas.
Widget Function(BuildContext, Widget) _frame(Brightness b,
        {bool gestureBar = true}) =>
    (context, child) {
      final t = b == Brightness.dark ? MacPoolTokens.dark : MacPoolTokens.light;
      final style = TextStyle(
          inherit: false,
          fontFamily: shotFonts.sans,
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: t.text);
      return Stack(
        textDirection: TextDirection.ltr,
        children: [
          Positioned.fill(child: child),
          Positioned(
            left: 24,
            right: 20,
            top: 0,
            height: _statusBar,
            child: IgnorePointer(
              child: Row(
                textDirection: TextDirection.ltr,
                children: [
                  Text('9:41', style: style, textDirection: TextDirection.ltr),
                  const Spacer(),
                  Container(
                    width: 22,
                    height: 11,
                    decoration: BoxDecoration(
                      border: Border.all(color: t.text, width: 1.2),
                      borderRadius: BorderRadius.circular(3),
                    ),
                    padding: const EdgeInsets.all(1.5),
                    alignment: Alignment.centerLeft,
                    child: Container(width: 14, color: t.text),
                  ),
                ],
              ),
            ),
          ),
          if (gestureBar)
          Positioned(
            left: 0,
            right: 0,
            bottom: 7,
            child: IgnorePointer(
              child: Center(
                child: Container(
                  width: 112,
                  height: 4,
                  decoration: BoxDecoration(
                    color: t.text,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    };

typedef _Setup = Future<UiHarness> Function(
    WidgetTester tester, Brightness brightness, MacPoolLanguage language);

/// One screen, rendered for each brightness and language given, as
/// `p-<name>[-<width>x<height>]-<language>-<brightness>[-x1.3].png` (the
/// size when it is not 390 x 844).
void _shot(
  String name,
  _Setup setup, {
  Size size = _phone,
  List<Brightness> brightness = const [Brightness.light],
  List<MacPoolLanguage> languages = const [MacPoolLanguage.zh],
  double scale = 1,
}) {
  for (final b in brightness) {
    for (final l in languages) {
      final dims = size == _phone
          ? ''
          : '-${size.width.toInt()}x${size.height.toInt()}';
      final file =
          'p-$name$dims-${l.name}-${b.name}${scale == 1 ? '' : '-x$scale'}';
      testWidgets(file, (tester) async {
        debugDisableShadows = false;
        try {
          await useWindow(tester, size);
          final tablet = size.shortestSide >= 600;
          final padding = FakeViewPadding(
              top: _statusBar, bottom: tablet ? 0 : _gestureBar);
          tester.view.padding = padding;
          tester.view.viewPadding = padding;
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.view.resetPadding);
          addTearDown(tester.view.resetViewPadding);
          addTearDown(
              tester.platformDispatcher.clearTextScaleFactorTestValue);
          final h = await setup(tester, b, l);
          await captureShot(tester, file);
          await h.tearDown(tester);
        } finally {
          debugDisableShadows = true;
        }
      });
    }
  }
}

Future<UiHarness> _signedIn(WidgetTester t, Brightness b, MacPoolLanguage l,
        {List<Map<String, dynamic>>? orders,
        void Function(FakePortal p)? configure,
        bool networkSettings = false,
        bool adaptive = false}) =>
    signedIn(t,
        brightness: b,
        language: l,
        orders: orders,
        fonts: shotFonts,
        boundaryKey: shotKey,
        configure: configure,
        networkSettings: networkSettings,
        mobile: !adaptive,
        adaptive: adaptive,
        frame: _frame(b, gestureBar: !adaptive));

Future<UiHarness> _signedOut(WidgetTester t, Brightness b, MacPoolLanguage l,
        {void Function(FakePortal p)? configure}) =>
    signedOut(t,
        brightness: b,
        language: l,
        fonts: shotFonts,
        boundaryKey: shotKey,
        configure: configure,
        mobile: true,
        frame: _frame(b));

/// Connection details that look like real ones. All values are made up.
const _access = {
  'username': 'macpool',
  'password': 'Demo-Pass-1234',
  'remote_password': 'Demo-Remote-77',
  'rustdesk_id': '128 507 336',
  'uu_device_code': '601 287 945',
};

Map<String, dynamic> _machine(String id,
        {Map<String, dynamic>? hub,
        bool withHub = true,
        String zh = '大存储版',
        String en = 'High storage',
        String state = 'active',
        DateTime? expires,
        bool onHold = false,
        bool withAccess = true,
        String? presence = 'online'}) =>
    uiOrder(
      id: id,
      zh: zh,
      en: en,
      state: state,
      expires: expires ?? DateTime(2027, 1, 18, 18),
      graceEnds: DateTime(2027, 1, 21, 18),
      onHold: onHold,
      withAccess: withAccess,
      access: _access,
      withHub: withHub,
      hub: _recent(hub),
      presence: presence,
      lastSeen: UiHarness.t0.subtract(const Duration(minutes: 2)),
    );

/// [hub] with its traffic counted two minutes before the clock.
Map<String, dynamic>? _recent(Map<String, dynamic>? hub) {
  final t = hub?['traffic'];
  if (t is! Map<String, dynamic>) return hub;
  return {
    ...hub!,
    'traffic': {
      ...t,
      'as_of': iso(UiHarness.t0.subtract(const Duration(minutes: 2))),
    },
  };
}

const _inUseId = '167532d5-5f78-41bb-a418-7a3a2223ec5a';
const _offId = '584e89d8-81a2-4439-abac-709ef47c1d79';
const _outId = 'f9200f54-d0e3-477d-ae6e-e7dd1fb35743';

final _inUse = _machine(_inUseId, hub: rdHubJson(traffic: traffic(62.8, 100)));

Future<void> _tap(WidgetTester t, String key) async {
  final f = find.byKey(ValueKey(key));
  await t.ensureVisible(f);
  await t.pump();
  await t.tap(f);
  await UiHarness.settle(t);
  await t.pump(const Duration(milliseconds: 400));
}

/// Back to the top of the page (after ensureVisible scrolled it).
Future<void> _top(WidgetTester t) async {
  await t.drag(find.byType(SingleChildScrollView).first, const Offset(0, 4000));
  await UiHarness.settle(t);
  await t.pump(const Duration(seconds: 1));
}

/// Signed in with [orders] (the first is opened), on its detail page.
Future<UiHarness> _detail(WidgetTester t, Brightness b, MacPoolLanguage l,
    List<Map<String, dynamic>> orders,
    {void Function(FakePortal p)? configure}) async {
  final h = await _signedIn(t, b, l, orders: orders, configure: configure);
  await _tap(t, 'macpool-details-${orders.first['id']}');
  await _top(t);
  return h;
}

/// The acceleration confirmation of the detail page.
Future<UiHarness> _sheet(WidgetTester t, Brightness b, MacPoolLanguage l,
    Map<String, dynamic> order) async {
  final h = await _detail(t, b, l, [order]);
  await _tap(t, 'macpool-detail-accel-${order['id']}');
  return h;
}

// Buying ---------------------------------------------------------------------

const _packs = [
  {'gb': 100, 'cents': 1190},
  {'gb': 200, 'cents': 2190},
  {'gb': 500, 'cents': 4990},
];

Map<String, dynamic> _buyMachine({Map<String, dynamic>? trafficJson}) => {
      ..._machine(_inUseId,
          hub: rdHubJson(
              traffic: trafficJson ?? traffic(62.8, 100), packs: _packs)),
      'pending_payment': null,
    };

Map<String, dynamic> _paymentJson(String method,
        {String state = 'pending', int? charge}) =>
    paymentJson(state: state)
      ..['id'] = 'pay-1'
      ..['order_id'] = _inUseId
      ..['amount_cents'] = 1190
      ..['rd_bytes'] = 100 * kGb
      ..['method'] = method
      ..['charge_amount_cents'] = charge
      ..['charge_currency'] = charge == null ? null : 'CNY'
      ..['url'] =
          state == 'pending' ? 'https://checkout.example.com/pay/pay-1' : null;

Future<UiHarness> _buy(WidgetTester t, Brightness b, MacPoolLanguage l,
    {Map<String, dynamic>? order,
    void Function(FakePortal p)? configure}) async {
  final o = order ?? _buyMachine();
  final h = await _detail(t, b, l, [o], configure: (p) {
    p.json('GET /api/plans', plansJson(alipay: true));
    configure?.call(p);
  });
  await _tap(t, 'macpool-detail-buy-$_inUseId');
  await _top(t);
  return h;
}

Future<UiHarness> _paying(WidgetTester t, Brightness b, MacPoolLanguage l,
    {String method = 'card',
    bool openBrowser = true,
    Map<String, dynamic>? order}) async {
  final charge = method == 'alipay' ? 8568 : null;
  final h = await _buy(t, b, l, order: order, configure: (p) {
    p.json('POST /api/orders/$_inUseId/rd-traffic', {
      'order_id': _inUseId,
      'payment': {
        'id': 'pay-1',
        'state': 'pending',
        'amount_cents': 1190,
        'currency': 'USD',
        'method': method,
        'charge_amount_cents': charge,
        'charge_currency': charge == null ? null : 'CNY',
        'url': 'https://checkout.example.com/pay/pay-1',
      },
    }, 201);
    p.json('GET /api/payments/pay-1', _paymentJson(method, charge: charge));
  });
  h.openResult = openBrowser;
  await _tap(t, 'macpool-pay-$method');
  await _top(t);
  return h;
}

// Notifications, me ------------------------------------------------------------

void _notificationsConfig(FakePortal p) {
  p.json('GET /api/me', meJson(unread: 3, displayName: 'Demo'));
  p.json('GET /api/notifications', [
    notificationJson(5, 'order_delivered', data: {'order_id': _inUseId}),
    notificationJson(4, 'rd_traffic_low',
        ago: const Duration(minutes: 36),
        data: {
          'order_id': 'c30c88b7-cf10-46ba-a438-01335e314ed9',
          'used_bytes': (95.9 * kGb).round(),
          'total_bytes': 100 * kGb,
        }),
    notificationJson(3, 'order_expiring',
        ago: const Duration(hours: 2),
        data: {
          'order_id': '41c4d53f-daaa-47b9-a8db-0d0805705267',
          'expires_at': iso(UiHarness.t0.add(const Duration(hours: 27))),
        }),
    notificationJson(2, 'rd_traffic_out',
        read: true,
        ago: const Duration(hours: 20),
        data: {'order_id': _outId, 'used_bytes': 1, 'total_bytes': 1}),
    notificationJson(7, 'invoice_paid',
        read: true, ago: const Duration(days: 3), data: {'amount': 1}),
    notificationJson(1, 'client_signed_in',
        read: true,
        ago: const Duration(days: 5),
        data: {
          'device_name': 'Demo-Phone',
          'platform': 'android',
          'version': '2.0.0'
        }),
  ]);
  p.json('POST /api/notifications/read', {'ok': true});
}

Future<UiHarness> _notifications(
    WidgetTester t, Brightness b, MacPoolLanguage l,
    {void Function(FakePortal p)? configure}) async {
  final h = await _signedIn(t, b, l, configure: (p) {
    _notificationsConfig(p);
    configure?.call(p);
  });
  await _tap(t, 'macpool-tab-notifications');
  return h;
}

Future<UiHarness> _me(WidgetTester t, Brightness b, MacPoolLanguage l,
    {String? part,
    void Function(FakePortal p)? configure,
    bool networkSettings = false}) async {
  final h = await _signedIn(t, b, l,
      configure: (p) {
        p.json('GET /api/me', meJson(unread: 3, displayName: 'Demo'));
        configure?.call(p);
      },
      networkSettings: networkSettings);
  await _tap(t, 'macpool-tab-me');
  if (part != null) {
    await _tap(t, 'macpool-me-$part');
    await _top(t);
  }
  return h;
}

// Session outcome -------------------------------------------------------------

const _peer = '128507336';

Future<UiHarness> _session(WidgetTester t, Brightness b, MacPoolLanguage l,
    {Map<String, dynamic>? read,
    http.Response Function(http.Request r)? readFailure,
    String type = 'error',
    String text = 'Reset by the peer',
    bool connected = false,
    bool recheck = false}) async {
  final h = await _signedIn(t, b, l, orders: [_inUse], configure: (p) {
    if (readFailure != null) {
      p.on('GET /api/orders/$_inUseId', readFailure);
    } else {
      p.json('GET /api/orders/$_inUseId', read ?? _inUse);
    }
  });
  h.outcomes.sessionStarted(_peer, orderId: _inUseId);
  if (connected) h.outcomes.handle(const SessionEvent.connected(_peer));
  h.outcomes.handle(SessionEvent.error(_peer,
      type: type, title: 'Connection Error', text: text, connected: connected));
  await UiHarness.settle(t);
  if (recheck) await h.elapse(t, kExhaustedRecheckDelay);
  h.outcomes.handle(SessionEvent.closed(_peer, connected: connected));
  await UiHarness.settle(t);
  return h;
}

final _usedUp = rdHubJson(traffic: traffic(100, 100, exhausted: true));

Future<UiHarness> _code(WidgetTester t, Brightness b, MacPoolLanguage l,
    {String? typed, bool submit = false}) async {
  final h = await _signedIn(t, b, l, orders: [_inUse]);
  await _tap(t, 'macpool-connect-by-code');
  if (typed != null) {
    await t.enterText(find.byKey(const ValueKey('macpool-code-field')), typed);
    await t.pump();
  }
  if (submit) await _tap(t, 'macpool-code-connect');
  return h;
}

void main() {
  final skip = shotDir == null;
  setUpAll(loadShotFonts);

  const both = MacPoolLanguage.values;
  const lightDark = Brightness.values;

  group('phone screenshots', skip: skip, () {
    // Start-up and sign-in (D1).
    _shot('a1-splash', (t, b, l) async {
      final h = UiHarness();
      h.language = l;
      h.portal.standard();
      await t.pumpWidget(h.app(
          brightness: b,
          fonts: shotFonts,
          boundaryKey: shotKey,
          mobile: true,
          frame: _frame(b)));
      return h;
    });
    _shot(
        'a1-update-required',
        (t, b, l) => _signedIn(t, b, l, configure: (p) {
              p.json('GET /api/client/config',
                  configJson(minimum: '2.1.0', latest: '2.3.0'));
            }),
        brightness: lightDark);
    _shot('d1-sign-in', _signedOut, brightness: lightDark, languages: both);
    Future<UiHarness> waiting(
        WidgetTester t, Brightness b, MacPoolLanguage l) async {
      final h = await _signedOut(t, b, l);
      h.session.startSignIn().ignore();
      await UiHarness.settle(t);
      return h;
    }

    _shot('d1-sign-in-waiting', waiting, brightness: lightDark, languages: both);
    _shot('d1-sign-in-check-failed', (t, b, l) async {
      final h = await waiting(t, b, l);
      h.portal.on(kTokenPath, networkDown);
      await h.elapse(t, const Duration(seconds: 2));
      return h;
    });
    _shot('d1-sign-in-browser-not-opened', (t, b, l) async {
      final h = await _signedOut(t, b, l);
      h.openResult = false;
      h.session.startSignIn().ignore();
      await UiHarness.settle(t);
      return h;
    }, languages: both);
    _shot('d1-sign-in-expired', (t, b, l) async {
      final h = await waiting(t, b, l);
      h.portal.json(kTokenPath, {'state': 'expired'});
      await h.elapse(t, const Duration(seconds: 2));
      return h;
    });
    _shot('d1-sign-in-denied', (t, b, l) async {
      final h = await waiting(t, b, l);
      h.portal.json(kTokenPath, {'state': 'denied'});
      await h.elapse(t, const Duration(seconds: 2));
      return h;
    });
    _shot('d1-sign-in-failed', (t, b, l) async {
      final h = await _signedOut(t, b, l);
      h.portal.on('POST /api/client/login', networkDown);
      h.session.startSignIn().ignore();
      await UiHarness.settle(t);
      return h;
    }, languages: both);
    _shot('d1-sign-in', _signedOut, size: _small, languages: both, scale: 1.3);
    _shot('d1-sign-in-waiting', waiting,
        size: _small, languages: both, scale: 1.3);

    // My machines (D2).
    _shot('d2-machines', _signedIn, brightness: lightDark, languages: both);
    _shot('d2-machines-all-states', _signedIn,
        size: const Size(390, 6400), languages: both);
    _shot('d2-machines-all-states', _signedIn,
        size: const Size(360, 8600), languages: both, scale: 1.3);
    _shot('d2-machines', _signedIn, size: _small, languages: both);
    _shot('d2-machines', _signedIn, size: _small, languages: both, scale: 1.3);
    _shot('d2-machines-stale', (t, b, l) async {
      final h = await _signedIn(t, b, l);
      h.portal.on('GET /api/orders', networkDown);
      h.portal.on('GET /api/me', networkDown);
      h.portal.on('GET /api/plans', networkDown);
      h.clock = h.clock.add(const Duration(minutes: 12));
      h.machines.refresh().ignore();
      await UiHarness.settle(t);
      return h;
    }, brightness: lightDark, languages: both);
    _shot('d2-machines-update-available',
        (t, b, l) => _signedIn(t, b, l, configure: (p) {
              p.json('GET /api/client/config', configJson(latest: '2.1.0'));
            }));
    _shot('d2-machines-empty', (t, b, l) => _signedIn(t, b, l, orders: []),
        brightness: lightDark);
    _shot('d2-machines-load-failed', (t, b, l) {
      return _signedIn(t, b, l, configure: (p) {
        p.on('GET /api/orders', networkDown);
      });
    }, brightness: lightDark);
    _shot('d2-machines-loading', (t, b, l) async {
      final pending = Completer<http.Response>();
      final h = await _signedIn(t, b, l, configure: (p) {
        p.on('GET /api/orders', (_) => pending.future);
      });
      h.cleanups.add(() => pending.complete(jsonResponse([])));
      return h;
    });
    _shot('d2-machines-unread', (t, b, l) => _signedIn(t, b, l,
        configure: (p) => p.json('GET /api/me', meJson(unread: 128))));
    _shot('d2-landscape', _signedIn, size: const Size(844, 390));

    // A machine (D3).
    _shot('d3-detail', (t, b, l) => _detail(t, b, l, [_inUse]),
        brightness: lightDark, languages: both);
    _shot('d3-detail-full', (t, b, l) => _detail(t, b, l, [_inUse]),
        size: const Size(390, 2200), brightness: lightDark, languages: both);
    _shot('d3-detail-full', (t, b, l) => _detail(t, b, l, [_inUse]),
        size: const Size(360, 2900), languages: both, scale: 1.3);
    _shot(
        'd3-detail-accel-off-full',
        (t, b, l) => _detail(t, b, l, [
              _machine(_offId,
                  hub: rdHubJson(on: false, giftGb: 100, traffic: null))
            ]),
        size: const Size(390, 2600),
        languages: both);
    _shot('d3-detail-accel-off-revealed', (t, b, l) async {
      final h = await _detail(t, b, l, [
        _machine(_offId, hub: rdHubJson(on: false, traffic: traffic(62.8, 100)))
      ]);
      final uu = find.byKey(const ValueKey('macpool-tool-uu'));
      final eye = find.descendant(
          of: uu,
          matching: find.byWidgetPredicate((w) =>
              w is MpIconButton && w.label == MacPoolStrings(l)[S.showPassword]));
      await t.ensureVisible(eye);
      await t.pump();
      await t.tap(eye);
      await UiHarness.settle(t);
      return h;
    }, brightness: lightDark);
    _shot(
        'd3-detail-exhausted-full',
        (t, b, l) => _detail(t, b, l, [_machine(_outId, hub: _usedUp)]),
        size: const Size(390, 2600),
        brightness: lightDark,
        languages: both);
    _shot(
        'd3-detail-no-accel',
        (t, b, l) => _detail(t, b, l, [
              _machine('854d2655-4162-409e-a406-471884cb6ea4', withHub: false)
            ]),
        size: const Size(390, 2200));
    _shot(
        'd3-detail-on-hold',
        (t, b, l) => _detail(t, b, l, [
              _machine('5419e895-db16-466b-a098-5ca4618edf41',
                  onHold: true, presence: null)
            ]),
        languages: both);
    _shot(
        'd3-detail-queued',
        (t, b, l) => _detail(t, b, l, [
              _machine('289ca190-af7b-4e5e-a0f4-80bc0c9b6e3e',
                  state: 'queued',
                  withAccess: false,
                  withHub: false,
                  presence: null)
            ]));
    _shot('d3-detail-stale', (t, b, l) async {
      final h = await _detail(t, b, l, [_inUse]);
      h.portal.on('GET /api/orders', networkDown);
      h.portal.on('GET /api/me', networkDown);
      h.portal.on('GET /api/plans', networkDown);
      h.clock = h.clock.add(const Duration(minutes: 12));
      h.machines.refresh().ignore();
      await UiHarness.settle(t);
      return h;
    }, size: const Size(390, 2200), brightness: lightDark);
    _shot('d3-detail-switching', (t, b, l) async {
      final h = await _detail(t, b, l, [
        _machine(_offId, hub: rdHubJson(on: false, giftGb: 100, traffic: null))
      ]);
      h.portal.json('POST /api/orders/$_offId/rd-hub',
          {'order_id': _offId, 'on': true}, 202);
      h.portal.json('GET /api/orders/$_offId',
          _machine(_offId, hub: rdHubJson(settled: false, traffic: traffic(0, 100))));
      h.machines.setAcceleration(_offId, true).ignore();
      await UiHarness.settle(t);
      await h.elapse(t, const Duration(seconds: 5));
      return h;
    }, languages: both);

    // Acceleration confirmation as a sheet.
    _shot(
        'd3-accel-on-gift',
        (t, b, l) => _sheet(t, b, l,
            _machine(_offId, hub: rdHubJson(on: false, giftGb: 100, traffic: null))),
        brightness: lightDark,
        languages: both);
    _shot('d3-accel-off', (t, b, l) => _sheet(t, b, l, _inUse),
        brightness: lightDark);
    _shot(
        'd3-accel-off-exhausted',
        (t, b, l) => _sheet(t, b, l, _machine(_outId, hub: _usedUp)),
        languages: both);
    _shot('d3-accel-off', (t, b, l) => _sheet(t, b, l, _inUse),
        size: _small, languages: both, scale: 1.3);

    // Buying traffic and waiting for the payment (D4).
    _shot('d4-buy', (t, b, l) => _buy(t, b, l),
        size: const Size(390, 1500), brightness: lightDark, languages: both);
    _shot('d4-buy', (t, b, l) => _buy(t, b, l),
        size: const Size(360, 2000), languages: both, scale: 1.3);
    _shot('d4-buy-blocked', (t, b, l) async {
      return _buy(t, b, l,
          configure: (p) => p.json('GET /api/plans', plansJson(open: false)));
    });
    _shot('d4-waiting-card', (t, b, l) => _paying(t, b, l),
        size: const Size(390, 1100), brightness: lightDark, languages: both);
    _shot('d4-waiting-alipay', (t, b, l) => _paying(t, b, l, method: 'alipay'),
        size: const Size(390, 1100), languages: both);
    _shot('d4-waiting-alipay', (t, b, l) => _paying(t, b, l, method: 'alipay'),
        size: const Size(360, 1500), languages: both, scale: 1.3);
    _shot(
        'd4-browser-not-opened',
        (t, b, l) => _paying(t, b, l, openBrowser: false),
        size: const Size(390, 1200));
    _shot('d4-confirmed', (t, b, l) async {
      final h = await _paying(t, b, l,
          order: _buyMachine(trafficJson: traffic(100, 100, exhausted: true)));
      h.portal.json(
          'GET /api/payments/pay-1', _paymentJson('card', state: 'confirmed'));
      h.portal.json('GET /api/orders',
          [_buyMachine(trafficJson: traffic(100, 200))]);
      await h.elapse(t, const Duration(seconds: 5));
      return h;
    }, size: const Size(390, 1100), languages: both);

    // Notifications (D5).
    _shot('d5-notifications', _notifications,
        brightness: lightDark, languages: both);
    _shot('d5-notifications', _notifications,
        size: _small, languages: both, scale: 1.3);
    _shot('d5-notifications-empty', (t, b, l) => _notifications(t, b, l,
        configure: (p) => p.json('GET /api/notifications', [])));
    _shot('d5-notifications-failed', (t, b, l) => _notifications(t, b, l,
        configure: (p) => p.on('GET /api/notifications', networkDown)));

    // Me, settings and about (D6).
    _shot('d6-me', _me, brightness: lightDark, languages: both);
    _shot('d6-me', _me, size: _small, languages: both, scale: 1.3);
    _shot('d6-me-update-offline', (t, b, l) async {
      final h = await _me(t, b, l, configure: (p) {
        p.json('GET /api/client/config', configJson(latest: '2.1.0'));
      }, networkSettings: true);
      return h;
    });
    _shot('d6-account', (t, b, l) => _me(t, b, l, part: 'profile'),
        brightness: lightDark, languages: both);
    _shot('d6-preferences', (t, b, l) => _me(t, b, l, part: 'preferences'),
        brightness: lightDark, languages: both);
    _shot('d6-preferences', (t, b, l) => _me(t, b, l, part: 'preferences'),
        size: _small, languages: both, scale: 1.3);
    _shot('d6-about', (t, b, l) => _me(t, b, l, part: 'about'),
        size: const Size(390, 1500), brightness: lightDark, languages: both);
    _shot('d6-about', (t, b, l) => _me(t, b, l, part: 'about'),
        size: const Size(360, 2100), languages: both, scale: 1.3);
    _shot('d6-sign-out', (t, b, l) async {
      final h = await _me(t, b, l);
      await _tap(t, 'macpool-me-sign-out');
      return h;
    }, brightness: lightDark, languages: both);
    _shot('d6-notices', (t, b, l) async {
      final h = await _me(t, b, l, part: 'about');
      await _tap(t, 'macpool-about-notices');
      return h;
    });

    // Session outcome (D7) and device code.
    _shot('d7-exhausted', (t, b, l) => _session(t, b, l,
        read: _machine(_inUseId, hub: _usedUp)),
        brightness: lightDark, languages: both);
    _shot('d7-exhausted', (t, b, l) => _session(t, b, l,
        read: _machine(_inUseId, hub: _usedUp)),
        size: _small, languages: both, scale: 1.3);
    _shot('d7-ended-upstream', (t, b, l) => _session(t, b, l,
        text: 'Reset by the peer', connected: true, recheck: true),
        languages: both);
    _shot('d7-wrong-password', (t, b, l) => _session(t, b, l,
        type: 're-input-password', text: 'Do you want to enter again?'),
        brightness: lightDark);
    _shot('d7-unchecked', (t, b, l) => _session(t, b, l,
        text: 'Timeout', readFailure: networkDown));
    _shot('d7-blocked-on-hold', (t, b, l) => _session(t, b, l,
        read: _machine(_inUseId, onHold: true)));
    _shot('d2-device-code', (t, b, l) => _code(t, b, l),
        brightness: lightDark, languages: both);
    _shot('d2-device-code-incomplete',
        (t, b, l) => _code(t, b, l, typed: '8624', submit: true));
    _shot('d2-device-code', (t, b, l) => _code(t, b, l, typed: '862419305'),
        size: _small, languages: both, scale: 1.3);

    // A tablet: the desktop screens with touch-sized controls.
    _shot('tablet-machines', (t, b, l) => _signedIn(t, b, l, adaptive: true),
        size: const Size(1280, 800));
    _shot('tablet-detail', (t, b, l) async {
      final h = await _signedIn(t, b, l, orders: [_inUse], adaptive: true);
      await t.tap(find.byKey(const ValueKey('macpool-details-$_inUseId')));
      await UiHarness.settle(t);
      return h;
    }, size: const Size(1280, 800), brightness: lightDark);
  });
}
