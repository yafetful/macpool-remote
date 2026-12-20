// Renders every screen to PNG files for people to look at. Nothing is
// compared: font rendering differs between machines.
//
// Skipped unless MACPOOL_SHOT_DIR is set (environment or --dart-define).
// The fonts come from files given the same way, each a comma-separated
// list; append `#<n>` to a font collection (.ttc) to pick its n-th face:
//
//   MACPOOL_SHOT_FONT_SANS  Latin sans-serif (regular and bold files)
//   MACPOOL_SHOT_FONT_CJK   Simplified Chinese (regular and bold files)
//   MACPOOL_SHOT_FONT_MONO  monospace

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/macpool/api/api.dart';
import 'package:flutter_hbb/macpool/state/state.dart';
import 'package:flutter_hbb/macpool/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../api/fixtures.dart';
import '../state/harness.dart';
import 'ui_harness.dart';

const _defDir = String.fromEnvironment('MACPOOL_SHOT_DIR');
const _defSans = String.fromEnvironment('MACPOOL_SHOT_FONT_SANS');
const _defCjk = String.fromEnvironment('MACPOOL_SHOT_FONT_CJK');
const _defMono = String.fromEnvironment('MACPOOL_SHOT_FONT_MONO');

String? _setting(String name, String defined) {
  final v = Platform.environment[name];
  if (v != null && v.isNotEmpty) return v;
  return defined.isEmpty ? null : defined;
}

final _dir = _setting('MACPOOL_SHOT_DIR', _defDir);

const _fonts = MacPoolFonts(
  sans: 'ShotSans',
  sansFallback: ['ShotCjk'],
  mono: 'ShotMono',
  monoFallback: ['ShotCjk'],
);

const _shotKey = ValueKey('macpool-shot');
const _scale = 1.5;

/// Reads a font file; `path#n` takes the n-th face of a collection.
ByteData _fontData(String spec) {
  var path = spec.trim();
  int? face;
  final hash = path.lastIndexOf('#');
  if (hash > 0) {
    face = int.parse(path.substring(hash + 1));
    path = path.substring(0, hash);
  }
  final bytes = File(path).readAsBytesSync();
  final isCollection = bytes.length > 12 &&
      String.fromCharCodes(bytes.sublist(0, 4)) == 'ttcf';
  if (!isCollection) return ByteData.sublistView(bytes);
  return ByteData.sublistView(_extractFace(bytes, face ?? 0));
}

/// Copies one face of a TrueType/OpenType collection into a standalone
/// font: its table directory with new offsets, then its tables.
Uint8List _extractFace(Uint8List ttc, int face) {
  final d = ByteData.sublistView(ttc);
  final count = d.getUint32(8);
  if (face < 0 || face >= count) {
    throw ArgumentError('the collection has $count faces, not #$face');
  }
  final at = d.getUint32(12 + 4 * face);
  final numTables = d.getUint16(at + 4);
  final headerSize = 12 + 16 * numTables;
  final tables = <(int tag, int sum, int offset, int length)>[];
  var size = headerSize;
  for (var i = 0; i < numTables; i++) {
    final r = at + 12 + 16 * i;
    final t = (
      d.getUint32(r),
      d.getUint32(r + 4),
      d.getUint32(r + 8),
      d.getUint32(r + 12)
    );
    tables.add(t);
    size += (t.$4 + 3) & ~3;
  }
  final out = Uint8List(size);
  final o = ByteData.sublistView(out);
  out.setRange(0, 12, ttc, at);
  var next = headerSize;
  for (var i = 0; i < numTables; i++) {
    final t = tables[i];
    final r = 12 + 16 * i;
    o.setUint32(r, t.$1);
    o.setUint32(r + 4, t.$2);
    o.setUint32(r + 8, next);
    o.setUint32(r + 12, t.$4);
    out.setRange(next, next + t.$4, ttc, t.$3);
    next += (t.$4 + 3) & ~3;
  }
  return out;
}

Future<void> _loadFamily(String family, String files) async {
  final loader = FontLoader(family);
  for (final f in files.split(',')) {
    if (f.trim().isEmpty) continue;
    loader.addFont(Future.value(_fontData(f)));
  }
  await loader.load();
}

Future<void> _capture(WidgetTester tester, String name) async {
  await UiHarness.settle(tester, 3);
  // Let implicit animations (switches, colours) finish.
  await tester.pump(const Duration(milliseconds: 400));
  final boundary =
      tester.renderObject<RenderRepaintBoundary>(find.byKey(_shotKey));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: _scale);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    File('$_dir/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}

Future<void> _window(WidgetTester tester, Size size) => useWindow(tester, size);

typedef _Setup = Future<UiHarness> Function(
    WidgetTester tester, Brightness brightness, MacPoolLanguage language);

/// One screen, rendered for each brightness and language given.
void _screen(
  String name,
  _Setup setup, {
  Size size = MacPoolMetrics.designWindow,
  List<Brightness> brightness = const [Brightness.light],
  List<MacPoolLanguage> languages = const [MacPoolLanguage.zh],
}) {
  for (final b in brightness) {
    for (final l in languages) {
      final file = '$name-${l.name}-${b.name}';
      testWidgets(file, (tester) async {
        // Tests draw shadows without blur; draw them as the app does, and
        // switch back before the test ends (the framework checks).
        debugDisableShadows = false;
        try {
          await _window(tester, size);
          final h = await setup(tester, b, l);
          await _capture(tester, file);
          await h.tearDown(tester);
        } finally {
          debugDisableShadows = true;
        }
      });
    }
  }
}

Future<UiHarness> _signedOut(WidgetTester t, Brightness b, MacPoolLanguage l,
        {void Function(FakePortal portal)? configure}) =>
    signedOut(t,
        brightness: b,
        language: l,
        fonts: _fonts,
        boundaryKey: _shotKey,
        configure: configure);

Future<UiHarness> _signedIn(WidgetTester t, Brightness b, MacPoolLanguage l,
        {List<Map<String, dynamic>>? orders,
        void Function(FakePortal portal)? configure,
        bool networkSettings = false}) =>
    signedIn(t,
        brightness: b,
        language: l,
        orders: orders,
        fonts: _fonts,
        boundaryKey: _shotKey,
        configure: configure,
        networkSettings: networkSettings);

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
        String termUnit = 'month',
        DateTime? expires,
        DateTime? graceEnds,
        bool noTerm = false,
        bool onHold = false,
        String? holdReason,
        bool moving = false,
        bool withAccess = true,
        String? presence = 'online'}) =>
    uiOrder(
      id: id,
      zh: zh,
      en: en,
      state: state,
      termUnit: termUnit,
      expires: noTerm ? null : expires ?? DateTime(2027, 1, 18, 18),
      graceEnds: noTerm ? null : graceEnds ?? DateTime(2027, 1, 21, 18),
      onHold: onHold,
      holdReason: holdReason,
      moving: moving,
      withAccess: withAccess,
      access: _access,
      withHub: withHub,
      hub: _recent(hub),
      presence: presence,
      lastSeen: UiHarness.t0.subtract(const Duration(minutes: 2)),
    );

/// [hub] with its traffic counted two minutes before the screenshot's
/// clock.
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

/// Signed in with [orders] (the first is opened), on its detail page.
Future<UiHarness> _detail(WidgetTester t, Brightness b, MacPoolLanguage l,
    List<Map<String, dynamic>> orders,
    {void Function(FakePortal portal)? configure}) async {
  final h = await _signedIn(t, b, l, orders: orders, configure: configure);
  final id = orders.first['id'] as String;
  await t.tap(find.byKey(ValueKey('macpool-details-$id')));
  await UiHarness.settle(t);
  return h;
}

/// Opens the acceleration confirmation of the detail page.
Future<UiHarness> _dialog(WidgetTester t, Brightness b, MacPoolLanguage l,
    Map<String, dynamic> order,
    {void Function(FakePortal portal)? configure}) async {
  final h = await _detail(t, b, l, [order], configure: configure);
  await t.tap(find.byKey(ValueKey('macpool-detail-accel-${order['id']}')));
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
  return h;
}

void _webLinkOk(FakePortal p) => p.json('POST /api/client/web-link',
    {'url': '$kBase/api/client/web?code=x&next=y', 'expires_in': 60}, 201);

/// Taps a portal entry of the detail page.
Future<void> _tapOp(WidgetTester t, String op) async {
  await t.tap(find.byKey(ValueKey('macpool-op-$op')));
  await UiHarness.settle(t);
}



// Session outcome (B4, B11) and device code (B9) -----------------------------

const _sessionId = '167532d5-5f78-41bb-a418-7a3a2223ec5a';
const _sessionPeer = '128507336';

/// Signed in; a session to [_sessionId] failed with [text] (after being
/// connected when [connected]); the order reads as [read], or fails with
/// [readFailure]; then the session window was closed. [recheck]: the
/// minute until the second read passed before that.
Future<UiHarness> _session(WidgetTester t, Brightness b, MacPoolLanguage l,
    {Map<String, dynamic>? read,
    http.Response Function(http.Request r)? readFailure,
    String type = 'error',
    String text = 'Reset by the peer',
    bool connected = false,
    bool recheck = false,
    void Function(FakePortal p)? configure,
    Future<void> Function(WidgetTester t, UiHarness h)? before}) async {
  final listed =
      _machine(_sessionId, hub: rdHubJson(traffic: traffic(62.8, 100)));
  final h = await _signedIn(t, b, l, orders: [listed], configure: (p) {
    if (readFailure != null) {
      p.on('GET /api/orders/$_sessionId', readFailure);
    } else {
      p.json('GET /api/orders/$_sessionId', read ?? listed);
    }
    configure?.call(p);
  });
  if (before != null) await before(t, h);
  h.outcomes.sessionStarted(_sessionPeer, orderId: _sessionId);
  if (connected) h.outcomes.handle(const SessionEvent.connected(_sessionPeer));
  h.outcomes.handle(SessionEvent.error(_sessionPeer,
      type: type, title: 'Connection Error', text: text, connected: connected));
  await UiHarness.settle(t);
  if (recheck) await h.elapse(t, kExhaustedRecheckDelay);
  h.outcomes.handle(SessionEvent.closed(_sessionPeer, connected: connected));
  await UiHarness.settle(t);
  return h;
}

Map<String, dynamic> _sessionRead({Map<String, dynamic>? hub,
        bool onHold = false}) =>
    _machine(_sessionId, hub: hub, onHold: onHold);

final _usedUp = rdHubJson(traffic: traffic(100, 100, exhausted: true));

/// Signed in with two machines, the device-code dialog open.
Future<UiHarness> _codeDialog(WidgetTester t, Brightness b, MacPoolLanguage l,
    {String? typed, bool submit = false}) async {
  final h = await _signedIn(t, b, l, orders: [
    _machine(_sessionId, hub: rdHubJson(traffic: traffic(62.8, 100))),
  ]);
  await _openDialog(t, 'macpool-connect-by-code');
  if (typed != null) {
    await t.enterText(find.byKey(const ValueKey('macpool-code-field')), typed);
    await t.pump();
  }
  if (submit) {
    await t.tap(find.byKey(const ValueKey('macpool-code-connect')));
    await t.pump();
  }
  return h;
}

// Buying traffic, notifications, settings ---------------------------------

const _buyId = '167532d5-5f78-41bb-a418-7a3a2223ec5a';

String _checkoutUrl(String id) => 'https://checkout.example.com/pay/$id';

Map<String, dynamic> _createdJson(String id, String method, {int? charge}) => {
      'order_id': _buyId,
      'payment': {
        'id': id,
        'state': 'pending',
        'amount_cents': 1190,
        'currency': 'USD',
        'method': method,
        'charge_amount_cents': charge,
        'charge_currency': charge == null ? null : 'CNY',
        'url': _checkoutUrl(id),
      },
    };

Map<String, dynamic> _paymentJson(String id, String method,
        {String state = 'pending', int? charge}) =>
    paymentJson(state: state)
      ..['id'] = id
      ..['order_id'] = _buyId
      ..['amount_cents'] = 1190
      ..['rd_bytes'] = 100 * kGb
      ..['method'] = method
      ..['charge_amount_cents'] = charge
      ..['charge_currency'] = charge == null ? null : 'CNY'
      ..['url'] = state == 'pending' ? _checkoutUrl(id) : null;

/// Three packs as on the design.
const _packs = [
  {'gb': 100, 'cents': 1190},
  {'gb': 200, 'cents': 2190},
  {'gb': 500, 'cents': 4990},
];

Map<String, dynamic> _buyMachine(
        {Map<String, dynamic>? trafficJson,
        String zh = '大存储版',
        String en = 'High storage',
        List<Map<String, dynamic>> packs = _packs,
        Map<String, dynamic>? pending}) =>
    {
      ..._machine(_buyId,
          zh: zh,
          en: en,
          hub: rdHubJson(
              traffic: trafficJson ?? traffic(62.8, 100), packs: packs)),
      'pending_payment': pending,
    };

/// Signed in with [order], on its buy page (from the detail page).
Future<UiHarness> _buy(WidgetTester t, Brightness b, MacPoolLanguage l,
    {Map<String, dynamic>? order,
    bool alipay = true,
    void Function(FakePortal p)? configure}) async {
  final o = order ?? _buyMachine();
  final h = await _detail(t, b, l, [o], configure: (p) {
    p.json('GET /api/plans', plansJson(alipay: alipay));
    configure?.call(p);
  });
  await t.tap(find.byKey(ValueKey('macpool-detail-buy-${o['id']}')));
  await UiHarness.settle(t);
  return h;
}

/// On the buy page, paid with [method]; the payment pending.
Future<UiHarness> _paying(WidgetTester t, Brightness b, MacPoolLanguage l,
    {String method = 'card',
    Map<String, dynamic>? order,
    bool openBrowser = true,
    void Function(FakePortal p)? configure}) async {
  final charge = method == 'alipay' ? 8568 : null;
  final h = await _buy(t, b, l, order: order, configure: (p) {
    p.json('POST /api/orders/$_buyId/rd-traffic',
        _createdJson('pay-1', method, charge: charge), 201);
    p.json('GET /api/payments/pay-1',
        _paymentJson('pay-1', method, charge: charge));
    configure?.call(p);
  });
  h.openResult = openBrowser;
  await t.tap(find.byKey(ValueKey('macpool-pay-$method')));
  await UiHarness.settle(t);
  return h;
}

void _notificationsConfig(FakePortal p) {
  p.json('GET /api/me', meJson(unread: 3, displayName: 'Demo'));
  p.json('GET /api/notifications', [
    notificationJson(5, 'order_delivered',
        data: {'order_id': '167532d5-5f78-41bb-a418-7a3a2223ec5a'}),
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
        data: {'order_id': 'f9200f54-d0e3-477d-ae6e-e7dd1fb35743', 'used_bytes': 1, 'total_bytes': 1}),
    notificationJson(6, 'rd_traffic_added',
        read: true,
        ago: const Duration(hours: 22),
        data: {
          'order_id': 'f9200f54-d0e3-477d-ae6e-e7dd1fb35743',
          'bytes': 100 * kGb,
          'by': 'purchase'
        }),
    notificationJson(7, 'invoice_paid',
        read: true, ago: const Duration(days: 3), data: {'amount': 1}),
    notificationJson(1, 'client_signed_in',
        read: true,
        ago: const Duration(days: 5),
        data: {
          'device_name': 'Demo-MacBook',
          'platform': 'macOS',
          'version': '2.0.0'
        }),
    notificationJson(8, 'password_reset',
        read: true,
        ago: const Duration(days: 7),
        data: {'order_id': '167532d5-5f78-41bb-a418-7a3a2223ec5a'}),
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
  await t.tap(find.byKey(const ValueKey('macpool-nav-notifications')));
  await UiHarness.settle(t);
  return h;
}

Future<UiHarness> _settings(
    WidgetTester t, Brightness b, MacPoolLanguage l, SettingsTab tab,
    {void Function(FakePortal p)? configure,
    bool networkSettings = false}) async {
  final h = await _signedIn(t, b, l,
      configure: configure, networkSettings: networkSettings);
  await t.tap(find.byKey(const ValueKey('macpool-nav-settings')));
  await UiHarness.settle(t);
  if (tab != SettingsTab.account) {
    await t.tap(find.byKey(ValueKey('macpool-settings-tab-${tab.name}')));
    await UiHarness.settle(t);
  }
  return h;
}

Future<void> _openDialog(WidgetTester t, String key) async {
  await t.tap(find.byKey(ValueKey(key)));
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
}

const _tall = Size(1100, 1500);

/// The payment pages are taller than the design's window.
const _payment = Size(1100, 960);

Future<UiHarness> _waiting(
    WidgetTester t, Brightness b, MacPoolLanguage l) async {
  final h = await _signedOut(t, b, l);
  h.session.startSignIn().ignore();
  await UiHarness.settle(t);
  return h;
}

void main() {
  final dir = _dir;
  final skip = dir == null;

  setUpAll(() async {
    if (dir == null) return;
    final sans = _setting('MACPOOL_SHOT_FONT_SANS', _defSans);
    final cjk = _setting('MACPOOL_SHOT_FONT_CJK', _defCjk);
    final mono = _setting('MACPOOL_SHOT_FONT_MONO', _defMono) ?? sans;
    if (sans == null || cjk == null) {
      throw StateError('MACPOOL_SHOT_DIR is set, but MACPOOL_SHOT_FONT_SANS '
          'and MACPOOL_SHOT_FONT_CJK are not: the screenshots would show '
          'boxes instead of text');
    }
    Directory(dir).createSync(recursive: true);
    await _loadFamily('ShotSans', sans);
    await _loadFamily('ShotCjk', cjk);
    await _loadFamily('ShotMono', mono!);
  });

  group('screenshots', skip: skip, () {
    // Start-up.
    _screen('a1-splash', (t, b, l) async {
      final h = UiHarness();
      h.language = l;
      h.portal.standard();
      await t.pumpWidget(
          h.app(brightness: b, fonts: _fonts, boundaryKey: _shotKey));
      return h;
    });
    _screen(
      'a1-update-required',
      (t, b, l) => _signedIn(t, b, l, configure: (p) {
        p.json('GET /api/client/config',
            configJson(minimum: '2.1.0', latest: '2.3.0'));
      }),
      brightness: Brightness.values,
    );

    // Sign-in.
    _screen('a2-sign-in-idle', _signedOut,
        brightness: Brightness.values, languages: MacPoolLanguage.values);
    _screen('a2-sign-in-waiting', _waiting,
        brightness: Brightness.values, languages: MacPoolLanguage.values);
    _screen('a2-sign-in-check-failed', (t, b, l) async {
      final h = await _waiting(t, b, l);
      h.portal.on(kTokenPath, networkDown);
      await h.elapse(t, const Duration(seconds: 2));
      return h;
    });
    _screen('a2-sign-in-expired', (t, b, l) async {
      final h = await _waiting(t, b, l);
      h.portal.json(kTokenPath, {'state': 'expired'});
      await h.elapse(t, const Duration(seconds: 2));
      return h;
    });
    _screen('a2-sign-in-denied', (t, b, l) async {
      final h = await _waiting(t, b, l);
      h.portal.json(kTokenPath, {'state': 'denied'});
      await h.elapse(t, const Duration(seconds: 2));
      return h;
    });
    _screen('a2-sign-in-failed', (t, b, l) async {
      final h = await _signedOut(t, b, l);
      h.portal.on('POST /api/client/login', networkDown);
      h.session.startSignIn().ignore();
      await UiHarness.settle(t);
      return h;
    });
    _screen('a2-sign-in-browser-not-opened', (t, b, l) async {
      final h = await _signedOut(t, b, l);
      h.openResult = false;
      h.session.startSignIn().ignore();
      await UiHarness.settle(t);
      return h;
    });

    // Machine list.
    _screen('b1-machines', _signedIn,
        brightness: Brightness.values, languages: MacPoolLanguage.values);
    _screen('b1-machines-all-states', (t, b, l) async {
      final h = await _signedIn(t, b, l);
      // A switch under way and one that was refused.
      const on = '584e89d8-81a2-4439-abac-709ef47c1d79';
      h.portal.json('POST /api/orders/$on/rd-hub', {'order_id': on, 'on': true},
          202);
      h.portal.json('GET /api/orders/$on',
          uiOrder(id: on, hub: rdHubJson(settled: false, traffic: null)));
      h.machines.setAcceleration(on, true).ignore();
      const refused = 'e45657b1-0168-4b1e-a099-aec74ff39a5e';
      h.portal.on('POST /api/orders/$refused/rd-hub',
          (_) => errorResponse(409, 'order_ending'));
      h.machines.setAcceleration(refused, false).ignore();
      await UiHarness.settle(t);
      return h;
    },
        size: const Size(1100, 2800),
        brightness: Brightness.values,
        languages: MacPoolLanguage.values);
    _screen('b1-machines-switch-results', (t, b, l) async {
      // Switched off and settled; switched on but changed elsewhere.
      const off = '167532d5-5f78-41bb-a418-7a3a2223ec5a';
      const elsewhere = '584e89d8-81a2-4439-abac-709ef47c1d79';
      final offHub = rdHubJson(on: false, traffic: traffic(62.8, 100));
      final elsewhereHub = rdHubJson(on: false, giftGb: 100, traffic: null);
      final h = await _signedIn(t, b, l, orders: [
        _machine(off, hub: rdHubJson(traffic: traffic(62.8, 100))),
        _machine(elsewhere, zh: '标准版', en: 'Standard', hub: elsewhereHub),
      ]);
      h.portal.json('POST /api/orders/$off/rd-hub',
          {'order_id': off, 'on': false}, 202);
      h.portal.json('GET /api/orders/$off', _machine(off, hub: offHub));
      h.machines.setAcceleration(off, false).ignore();
      h.portal.json('POST /api/orders/$elsewhere/rd-hub',
          {'order_id': elsewhere, 'on': true}, 202);
      h.portal.json('GET /api/orders/$elsewhere',
          _machine(elsewhere, zh: '标准版', en: 'Standard', hub: elsewhereHub));
      h.machines.setAcceleration(elsewhere, true).ignore();
      await UiHarness.settle(t);
      await h.elapse(t, const Duration(seconds: 5));
      return h;
    }, languages: MacPoolLanguage.values);
    _screen('b1-machines-stale', (t, b, l) async {
      final h = await _signedIn(t, b, l);
      h.portal.on('GET /api/orders', networkDown);
      h.portal.on('GET /api/me', networkDown);
      h.portal.on('GET /api/plans', networkDown);
      h.clock = h.clock.add(const Duration(minutes: 12));
      h.machines.refresh().ignore();
      await UiHarness.settle(t);
      return h;
    }, brightness: Brightness.values);
    _screen('b1-machines-update-available', (t, b, l) async {
      return _signedIn(t, b, l, configure: (p) {
        p.json('GET /api/client/config', configJson(latest: '2.1.0'));
      });
    });
    _screen('b1-machines-empty', (t, b, l) => _signedIn(t, b, l, orders: []),
        brightness: Brightness.values);
    _screen('b1-machines-load-failed', (t, b, l) {
      return _signedIn(t, b, l, configure: (p) {
        p.on('GET /api/orders', networkDown);
      });
    }, brightness: Brightness.values);
    _screen('b1-machines-loading', (t, b, l) async {
      final pending = Completer<http.Response>();
      final h = await _signedIn(t, b, l, configure: (p) {
        p.on('GET /api/orders', (_) => pending.future);
      });
      h.cleanups.add(() => pending.complete(jsonResponse([])));
      return h;
    });
    _screen('b1-machines-narrow', _signedIn,
        size: const Size(800, 600), brightness: Brightness.values);
    // Machine detail.
    final inUse = _machine('167532d5-5f78-41bb-a418-7a3a2223ec5a',
        hub: rdHubJson(traffic: traffic(62.8, 100)));
    _screen('b2-detail', (t, b, l) => _detail(t, b, l, [inUse]),
        brightness: Brightness.values, languages: MacPoolLanguage.values);
    _screen('b2-detail-full', (t, b, l) => _detail(t, b, l, [inUse]),
        size: _tall,
        brightness: Brightness.values,
        languages: MacPoolLanguage.values);
    _screen('b2-detail-narrow', (t, b, l) => _detail(t, b, l, [inUse]),
        size: const Size(800, 1300), brightness: Brightness.values);
    _screen(
        'b2-detail-low',
        (t, b, l) => _detail(t, b, l, [
              _machine('c30c88b7-cf10-46ba-a438-01335e314ed9',
                  zh: '标准版',
                  en: 'Standard',
                  expires: UiHarness.t0.add(const Duration(hours: 27)),
                  hub: rdHubJson(traffic: traffic(95.9, 100)))
            ]),
        size: _tall);
    _screen(
        'b2-detail-accel-off',
        (t, b, l) => _detail(t, b, l, [
              _machine('584e89d8-81a2-4439-abac-709ef47c1d79',
                  hub: rdHubJson(on: false, giftGb: 100, traffic: null))
            ]),
        size: _tall,
        languages: MacPoolLanguage.values);
    _screen('b2-detail-accel-off-revealed', (t, b, l) async {
      final h = await _detail(t, b, l, [
        _machine('584e89d8-81a2-4439-abac-709ef47c1d79',
            hub: rdHubJson(on: false, traffic: traffic(62.8, 100)))
      ]);
      await t.tap(find
          .descendant(
              of: find.byKey(const ValueKey('macpool-tool-uu')),
              matching: find.bySemanticsLabel(
                  MacPoolStrings(l)[S.showPassword]))
          .first);
      await t.tap(find
          .descendant(
              of: find.byKey(const ValueKey('macpool-tool-rustdesk')),
              matching: find.bySemanticsLabel(MacPoolStrings(l)
                  .f(S.copyItem, {'item': MacPoolStrings(l)[S.remoteId]})))
          .first);
      await UiHarness.settle(t);
      return h;
    }, size: _tall, brightness: Brightness.values);
    _screen(
        'b2-detail-no-accel',
        (t, b, l) =>
            _detail(t, b, l, [_machine('854d2655-4162-409e-a406-471884cb6ea4', withHub: false)]),
        size: _tall);
    _screen(
        'b2-detail-exhausted',
        (t, b, l) => _detail(
            t,
            b,
            l,
            [
              _machine('f9200f54-d0e3-477d-ae6e-e7dd1fb35743',
                  hub: rdHubJson(traffic: traffic(100, 100, exhausted: true)))
            ]),
        size: _tall,
        brightness: Brightness.values);
    _screen(
        'b2-detail-no-traffic',
        (t, b, l) => _detail(t, b, l, [
              _machine('a468b7f5-d775-4871-a632-581e43c51c89',
                  zh: '标准版',
                  en: 'Standard',
                  termUnit: 'week',
                  hub: rdHubJson(
                      giftGb: 0, traffic: traffic(0, 0), packs: const []))
            ]),
        size: _tall);
    _screen('b2-detail-switching', (t, b, l) async {
      const id = '584e89d8-81a2-4439-abac-709ef47c1d79';
      final h = await _detail(t, b, l, [
        _machine(id, hub: rdHubJson(on: false, giftGb: 100, traffic: null))
      ]);
      h.portal.json('POST /api/orders/$id/rd-hub', {'order_id': id, 'on': true},
          202);
      h.portal.json(
          'GET /api/orders/$id',
          _machine(id,
              hub: rdHubJson(settled: false, traffic: traffic(0, 100))));
      h.machines.setAcceleration(id, true).ignore();
      await UiHarness.settle(t);
      await h.elapse(t, const Duration(seconds: 5));
      return h;
    }, size: _tall, languages: MacPoolLanguage.values);
    _screen('b2-detail-settled', (t, b, l) async {
      const id = '584e89d8-81a2-4439-abac-709ef47c1d79';
      final h = await _detail(t, b, l, [
        _machine(id, hub: rdHubJson(on: false, giftGb: 100, traffic: null))
      ]);
      h.portal.json('POST /api/orders/$id/rd-hub', {'order_id': id, 'on': true},
          202);
      h.portal.json('GET /api/orders/$id',
          _machine(id, hub: rdHubJson(traffic: traffic(0.2, 100))));
      h.machines.setAcceleration(id, true).ignore();
      await UiHarness.settle(t);
      await h.elapse(t, const Duration(seconds: 5));
      return h;
    }, size: _tall);
    _screen('b2-detail-settled-off', (t, b, l) async {
      const id = '167532d5-5f78-41bb-a418-7a3a2223ec5a';
      final h = await _detail(t, b, l, [
        _machine(id, hub: rdHubJson(traffic: traffic(62.8, 100)))
      ]);
      h.portal.json('POST /api/orders/$id/rd-hub', {'order_id': id, 'on': false},
          202);
      h.portal.json('GET /api/orders/$id',
          _machine(id, hub: rdHubJson(on: false, traffic: traffic(62.8, 100))));
      h.machines.setAcceleration(id, false).ignore();
      await UiHarness.settle(t);
      await h.elapse(t, const Duration(seconds: 5));
      return h;
    }, size: _tall, languages: MacPoolLanguage.values);
    _screen('b2-detail-changed-elsewhere', (t, b, l) async {
      const id = '584e89d8-81a2-4439-abac-709ef47c1d79';
      final hub = rdHubJson(on: false, giftGb: 100, traffic: null);
      final h = await _detail(t, b, l, [_machine(id, hub: hub)]);
      h.portal.json('POST /api/orders/$id/rd-hub', {'order_id': id, 'on': true},
          202);
      // Switched off again elsewhere before the first read.
      h.portal.json('GET /api/orders/$id', _machine(id, hub: hub));
      h.machines.setAcceleration(id, true).ignore();
      await UiHarness.settle(t);
      await h.elapse(t, const Duration(seconds: 5));
      return h;
    }, size: _tall, languages: MacPoolLanguage.values);
    _screen('b2-detail-switch-failed', (t, b, l) async {
      const id = 'e45657b1-0168-4b1e-a099-aec74ff39a5e';
      final h = await _detail(t, b, l, [
        _machine(id, hub: rdHubJson(traffic: traffic(30, 100)))
      ]);
      h.portal.on('POST /api/orders/$id/rd-hub',
          (_) => errorResponse(409, 'order_ending'));
      h.machines.setAcceleration(id, false).ignore();
      await UiHarness.settle(t);
      return h;
    }, size: _tall);
    _screen(
        'b2-detail-grace',
        (t, b, l) => _detail(t, b, l, [
              _machine('4b4bb90e-3fa5-4927-a322-a2567850571b',
                  state: 'grace',
                  expires: DateTime(2026, 12, 18, 18),
                  graceEnds: DateTime(2026, 12, 21, 18),
                  hub: rdHubJson(traffic: traffic(62.8, 100), packs: const []))
            ]),
        size: _tall);
    _screen(
        'b2-detail-on-hold',
        (t, b, l) => _detail(t, b, l, [
              _machine('5419e895-db16-466b-a098-5ca4618edf41',
                  onHold: true,
                  holdReason: 'machine_unenrolled',
                  presence: null)
            ]),
        size: _tall,
        brightness: Brightness.values);
    _screen('b2-detail-moving',
        (t, b, l) => _detail(t, b, l, [_machine('5596fdaa-ec28-460f-adbb-d6b61951a157', moving: true)]),
        size: _tall);
    _screen(
        'b2-detail-queued',
        (t, b, l) => _detail(t, b, l, [
              _machine('289ca190-af7b-4e5e-a0f4-80bc0c9b6e3e',
                  state: 'queued',
                  noTerm: true,
                  withAccess: false,
                  withHub: false,
                  presence: null)
            ]),
        size: _tall);
    _screen(
        'b2-detail-ended',
        (t, b, l) => _detail(t, b, l, [
              _machine('1731d9fc-dd30-4641-a3af-7845289899b5',
                  state: 'ended',
                  expires: DateTime(2026, 11, 30, 18),
                  graceEnds: DateTime(2026, 12, 3, 18),
                  withAccess: false,
                  withHub: false,
                  presence: null)
            ]),
        size: _tall);
    _screen('b2-detail-stale', (t, b, l) async {
      final h = await _detail(t, b, l, [inUse]);
      h.portal.on('GET /api/orders', networkDown);
      h.portal.on('GET /api/me', networkDown);
      h.portal.on('GET /api/plans', networkDown);
      h.clock = h.clock.add(const Duration(minutes: 12));
      h.machines.refresh().ignore();
      await UiHarness.settle(t);
      return h;
    }, size: _tall, brightness: Brightness.values);
    _screen('b2-detail-gone', (t, b, l) async {
      final h = await _detail(t, b, l, [inUse]);
      h.portal.json('GET /api/orders', []);
      h.machines.refresh().ignore();
      await UiHarness.settle(t);
      return h;
    });
    _screen('b2-portal-offline', (t, b, l) async {
      final h = await _detail(t, b, l, [inUse],
          configure: (p) => p.on('POST /api/client/web-link', networkDown));
      await _tapOp(t, 'ssh-key');
      return h;
    }, size: _tall, languages: MacPoolLanguage.values);
    _screen('b2-portal-browser-failed', (t, b, l) async {
      final h = await _detail(t, b, l, [inUse], configure: _webLinkOk);
      h.openResult = false;
      await t.tap(find.byKey(const ValueKey('macpool-op-renew')));
      await UiHarness.settle(t);
      return h;
    }, size: _tall);
    _screen('b2-portal-invalid', (t, b, l) async {
      final h = await _detail(t, b, l, [inUse],
          configure: (p) => p.on('POST /api/client/web-link',
              (_) => errorResponse(422, 'invalid_path')));
      await _tapOp(t, 'egress');
      return h;
    }, size: _tall);

    // Acceleration confirmation.
    _screen(
        'b3-on-gift',
        (t, b, l) => _dialog(t, b, l,
            _machine('584e89d8-81a2-4439-abac-709ef47c1d79',
                hub: rdHubJson(on: false, giftGb: 100, traffic: null))),
        brightness: Brightness.values,
        languages: MacPoolLanguage.values);
    _screen(
        'b3-on-remaining',
        (t, b, l) => _dialog(t, b, l,
            _machine('584e89d8-81a2-4439-abac-709ef47c1d79',
                hub: rdHubJson(on: false, traffic: traffic(62.8, 100)))));
    _screen(
        'b3-on-no-traffic',
        (t, b, l) => _dialog(t, b, l,
            _machine('a468b7f5-d775-4871-a632-581e43c51c89',
                termUnit: 'week',
                hub: rdHubJson(on: false, giftGb: 0, traffic: null))),
        languages: MacPoolLanguage.values);
    _screen(
        'b3-on-no-traffic-from',
        (t, b, l) => _dialog(t, b, l,
            _machine('a468b7f5-d775-4871-a632-581e43c51c89',
                termUnit: 'week',
                hub: rdHubJson(
                    on: false,
                    giftGb: 0,
                    traffic: null,
                    packs: const [],
                    packsOnSale: const [
                      {'gb': 50, 'cents': 590},
                      {'gb': 100, 'cents': 1190},
                    ]))),
        languages: MacPoolLanguage.values);
    _screen(
        'b3-on-cannot-buy',
        (t, b, l) => _dialog(
            t,
            b,
            l,
            _machine('a468b7f5-d775-4871-a632-581e43c51c89',
                termUnit: 'week',
                hub: rdHubJson(on: false, giftGb: 0, traffic: null)),
            configure: (p) => p.json('GET /api/plans', plansJson(open: false))));
    _screen(
        'b3-on-unmetered',
        (t, b, l) => _dialog(t, b, l,
            _machine('584e89d8-81a2-4439-abac-709ef47c1d79', hub: rdHubJson(on: false, traffic: null))));
    _screen(
        'b3-off',
        (t, b, l) => _dialog(t, b, l,
            _machine('167532d5-5f78-41bb-a418-7a3a2223ec5a', hub: rdHubJson(traffic: traffic(62.8, 100)))),
        brightness: Brightness.values,
        languages: MacPoolLanguage.values);
    _screen(
        'b3-off-exhausted',
        (t, b, l) => _dialog(t, b, l,
            _machine('f9200f54-d0e3-477d-ae6e-e7dd1fb35743',
                hub: rdHubJson(traffic: traffic(100, 100, exhausted: true)))),
        languages: MacPoolLanguage.values);
    _screen(
        'b3-off-narrow',
        (t, b, l) => _dialog(t, b, l,
            _machine('f9200f54-d0e3-477d-ae6e-e7dd1fb35743',
                hub: rdHubJson(traffic: traffic(100, 100, exhausted: true)))),
        size: const Size(800, 600));
    // Could not connect (B4), the session ended (B11), device code (B9).
    _screen('b4-exhausted', (t, b, l) => _session(t, b, l,
        read: _sessionRead(hub: _usedUp)),
        brightness: Brightness.values, languages: MacPoolLanguage.values);
    _screen(
        'b4-exhausted-no-buy',
        (t, b, l) => _session(t, b, l,
            read: _sessionRead(hub: _usedUp),
            configure: (p) => p.json('GET /api/plans', plansJson(open: false))),
        languages: MacPoolLanguage.values);
    _screen(
        'b4-no-traffic',
        (t, b, l) => _session(t, b, l,
            read: _sessionRead(
                hub: rdHubJson(giftGb: 0, traffic: traffic(0, 0)))));
    _screen(
        'b4-registering',
        (t, b, l) => _session(t, b, l, text: 'Remote desktop is offline',
                before: (t, h) async {
              h.portal.json('POST /api/orders/$_sessionId/rd-hub',
                  {'order_id': _sessionId, 'on': true}, 202);
              h.machines.setAcceleration(_sessionId, true).ignore();
              await UiHarness.settle(t);
              await h.elapse(t, kRdHubSettlePollInterval);
              h.machines.dismissAcceleration(_sessionId);
            }),
        languages: MacPoolLanguage.values);
    _screen(
        'b4-blocked-accel-off',
        (t, b, l) => _session(t, b, l,
            read: _sessionRead(hub: rdHubJson(on: false, traffic: null))));
    _screen('b4-blocked-on-hold',
        (t, b, l) => _session(t, b, l, read: _sessionRead(onHold: true)),
        languages: MacPoolLanguage.values);
    _screen(
        'b4-gone',
        (t, b, l) => _session(t, b, l,
            readFailure: (_) => errorResponse(404, 'no_such_order')));
    _screen('b4-unchecked',
        (t, b, l) => _session(t, b, l, text: 'Timeout', readFailure: networkDown),
        languages: MacPoolLanguage.values);
    _screen(
        'b4-wrong-password',
        (t, b, l) => _session(t, b, l,
            type: 're-input-password', text: 'Do you want to enter again?'),
        brightness: Brightness.values,
        languages: MacPoolLanguage.values);
    _screen(
        'b4-upstream-offline',
        (t, b, l) => _session(t, b, l,
            text: 'Remote desktop is offline', recheck: true),
        languages: MacPoolLanguage.values);
    _screen('b4-upstream-other',
        (t, b, l) => _session(t, b, l, text: 'Key mismatch', recheck: true));
    _screen('b4-checking', (t, b, l) => _session(t, b, l, text: 'Timeout'),
        languages: MacPoolLanguage.values);
    _screen('b4-narrow',
        (t, b, l) => _session(t, b, l, read: _sessionRead(hub: _usedUp)),
        size: const Size(800, 600), brightness: Brightness.values);
    _screen(
        'b11-ended-exhausted',
        (t, b, l) => _session(t, b, l,
            read: _sessionRead(hub: _usedUp), connected: true),
        brightness: Brightness.values,
        languages: MacPoolLanguage.values);
    _screen(
        'b11-ended-upstream',
        (t, b, l) => _session(t, b, l,
            text: 'Reset by the peer', connected: true, recheck: true),
        languages: MacPoolLanguage.values);
    _screen('b11-ended-narrow',
        (t, b, l) => _session(t, b, l,
            text: 'Reset by the peer', connected: true, recheck: true),
        size: const Size(800, 600), brightness: Brightness.values);
    _screen('b9-list-entry', (t, b, l) => _signedIn(t, b, l, orders: [
          _machine(_sessionId, hub: rdHubJson(traffic: traffic(62.8, 100))),
          _machine('c30c88b7-cf10-46ba-a438-01335e314ed9',
              zh: '标准版',
              en: 'Standard',
              hub: rdHubJson(traffic: traffic(95.9, 100))),
        ]),
        languages: MacPoolLanguage.values);
    _screen('b9-code', (t, b, l) => _codeDialog(t, b, l),
        brightness: Brightness.values, languages: MacPoolLanguage.values);
    _screen('b9-code-typed', (t, b, l) => _codeDialog(t, b, l, typed: '862419305'));
    _screen('b9-code-incomplete',
        (t, b, l) => _codeDialog(t, b, l, typed: '86241', submit: true),
        languages: MacPoolLanguage.values);
    _screen('b9-code-not-digits',
        (t, b, l) => _codeDialog(t, b, l, typed: '862419305@x', submit: true));
    _screen('b9-code-narrow', (t, b, l) => _codeDialog(t, b, l),
        size: const Size(800, 600), brightness: Brightness.values);
    _screen('b9-code-failed', (t, b, l) async {
      final h = await _signedIn(t, b, l, orders: [
        _machine(_sessionId, hub: rdHubJson(traffic: traffic(62.8, 100))),
      ]);
      h.outcomes.sessionStarted('862419305');
      h.outcomes.handle(const SessionEvent.error('862419305',
          type: 'error',
          title: 'Connection Error',
          text: 'Remote desktop is offline'));
      h.outcomes.handle(const SessionEvent.closed('862419305'));
      await UiHarness.settle(t);
      return h;
    }, brightness: Brightness.values, languages: MacPoolLanguage.values);
    // Buying traffic (B5).
    _screen('b5-buy', (t, b, l) => _buy(t, b, l),
        brightness: Brightness.values, languages: MacPoolLanguage.values);
    _screen('b5-buy-card-only', (t, b, l) => _buy(t, b, l, alipay: false));
    _screen(
        'b5-buy-used-up',
        (t, b, l) => _buy(t, b, l,
            order: _buyMachine(
                zh: '标准版',
                en: 'Standard',
                trafficJson: traffic(100, 100, exhausted: true))),
        brightness: Brightness.values);
    _screen(
        'b5-buy-no-traffic',
        (t, b, l) => _buy(t, b, l,
            order: _buyMachine(trafficJson: traffic(0, 0))));
    _screen('b5-buy-pack-chosen', (t, b, l) async {
      final h = await _buy(t, b, l);
      await t.tap(find.byKey(const ValueKey('macpool-pack-200')));
      await UiHarness.settle(t);
      return h;
    }, languages: MacPoolLanguage.values);
    _screen(
        'b5-buy-unpaid',
        (t, b, l) => _buy(t, b, l,
            order: _buyMachine(pending: {
              'id': 'pay-1',
              'url': _checkoutUrl('pay-1'),
              'purpose': 'rd_traffic',
              'amount_cents': 1190,
              'currency': 'USD',
              'rd_bytes': 100 * kGb,
            })),
        languages: MacPoolLanguage.values);
    _screen('b5-detail-unpaid', (t, b, l) async {
      final h = await _detail(t, b, l, [
        _buyMachine(pending: {
          'id': 'pay-1',
          'url': _checkoutUrl('pay-1'),
          'purpose': 'rd_traffic',
          'amount_cents': 1190,
          'currency': 'USD',
          'rd_bytes': 100 * kGb,
        })
      ]);
      return h;
    }, size: _tall);
    _screen('b5-buy-stale', (t, b, l) async {
      final h = await _buy(t, b, l);
      h.portal.on('GET /api/orders', networkDown);
      h.portal.on('GET /api/me', networkDown);
      h.portal.on('GET /api/plans', networkDown);
      h.clock = h.clock.add(const Duration(minutes: 12));
      h.machines.refresh().ignore();
      await UiHarness.settle(t);
      return h;
    }, brightness: Brightness.values);
    for (final (name, order, plansOpen) in [
      ('grace', {
        ..._machine(_buyId,
            state: 'grace',
            expires: DateTime(2026, 12, 18, 18),
            graceEnds: DateTime(2026, 12, 21, 18),
            hub: rdHubJson(traffic: traffic(62.8, 100), packs: const [])),
      }, true),
      ('no-packs', _buyMachine(packs: const []), true),
      ('payments-closed', _buyMachine(), false),
    ]) {
      _screen('b5-blocked-$name', (t, b, l) async {
        final h = await _buy(t, b, l);
        // The order or the payment options change while the page is open.
        h.portal.json('GET /api/orders', [order]);
        h.portal.json('GET /api/plans', plansJson(open: plansOpen));
        h.machines.refresh().ignore();
        await UiHarness.settle(t);
        return h;
      }, languages: name == 'grace' ? MacPoolLanguage.values : const [MacPoolLanguage.zh]);
    }
    _screen('b5-buy-narrow', (t, b, l) => _buy(t, b, l),
        size: const Size(800, 1100), brightness: Brightness.values);

    // Waiting for the payment (B6).
    _screen('b6-creating', (t, b, l) async {
      final pending = Completer<http.Response>();
      final h = await _buy(t, b, l, configure: (p) {
        p.on('POST /api/orders/$_buyId/rd-traffic', (_) => pending.future);
      });
      h.cleanups.add(() => pending.complete(jsonResponse(
          _createdJson('pay-1', 'alipay'), 201)));
      await t.tap(find.byKey(const ValueKey('macpool-pay-alipay')));
      await UiHarness.settle(t);
      return h;
    }, size: _payment);
    _screen('b6-waiting-card', (t, b, l) => _paying(t, b, l),
        brightness: Brightness.values, languages: MacPoolLanguage.values, size: _payment);
    _screen('b6-waiting-alipay', (t, b, l) => _paying(t, b, l, method: 'alipay'),
        languages: MacPoolLanguage.values, size: _payment);
    _screen('b6-check-failed', (t, b, l) async {
      final h = await _paying(t, b, l);
      h.portal.on('GET /api/payments/pay-1', networkDown);
      await h.elapse(t, const Duration(seconds: 5));
      return h;
    }, brightness: Brightness.values, size: _payment);
    _screen('b6-browser-not-opened', (t, b, l) => _paying(t, b, l, openBrowser: false),
        languages: MacPoolLanguage.values, size: _payment);
    _screen('b6-timed-out', (t, b, l) async {
      final h = await _paying(t, b, l);
      await h.elapse(t, const Duration(minutes: 10));
      return h;
    }, languages: MacPoolLanguage.values, size: _payment);
    _screen('b6-confirmed', (t, b, l) async {
      final h = await _paying(t, b, l,
          order: _buyMachine(
              zh: '标准版',
              en: 'Standard',
              trafficJson: traffic(100, 100, exhausted: true)));
      h.portal.json('GET /api/payments/pay-1',
          _paymentJson('pay-1', 'card', state: 'confirmed'));
      h.portal.json('GET /api/orders', [
        _buyMachine(zh: '标准版', en: 'Standard', trafficJson: traffic(100, 200))
      ]);
      await h.elapse(t, const Duration(seconds: 5));
      return h;
    }, brightness: Brightness.values, languages: MacPoolLanguage.values, size: _payment);
    _screen('b6-failed', (t, b, l) async {
      final h = await _paying(t, b, l);
      h.portal.json('GET /api/payments/pay-1',
          _paymentJson('pay-1', 'card', state: 'failed'));
      await h.elapse(t, const Duration(seconds: 5));
      return h;
    }, size: _payment);
    _screen('b6-rejected', (t, b, l) async {
      final h = await _buy(t, b, l, configure: (p) {
        p.on('POST /api/orders/$_buyId/rd-traffic',
            (_) => errorResponse(502, 'payment_provider_error'));
      });
      await t.tap(find.byKey(const ValueKey('macpool-pay-card')));
      await UiHarness.settle(t);
      return h;
    }, languages: MacPoolLanguage.values, size: _payment);
    _screen('b6-rejected-network', (t, b, l) async {
      final h = await _buy(t, b, l, configure: (p) {
        p.on('POST /api/orders/$_buyId/rd-traffic', networkDown);
      });
      await t.tap(find.byKey(const ValueKey('macpool-pay-card')));
      await UiHarness.settle(t);
      return h;
    }, size: _payment);
    _screen('b6-detail-waiting', (t, b, l) async {
      final h = await _paying(t, b, l);
      await t.tap(find.byKey(const ValueKey('macpool-pay-later')));
      await UiHarness.settle(t);
      return h;
    }, size: _tall);
    _screen('b6-narrow', (t, b, l) => _paying(t, b, l, method: 'alipay'),
        size: const Size(800, 900), brightness: Brightness.values);

    // Notifications (C1).
    _screen('c1-notifications', _notifications,
        size: const Size(1100, 1100),
        brightness: Brightness.values,
        languages: MacPoolLanguage.values);
    _screen('c1-unread', (t, b, l) async {
      final h = await _notifications(t, b, l);
      await t.tap(find.byKey(const ValueKey('macpool-filter-unread')));
      await UiHarness.settle(t);
      return h;
    });
    _screen('c1-loading', (t, b, l) async {
      final pending = Completer<http.Response>();
      final h = await _notifications(t, b, l, configure: (p) {
        p.on('GET /api/notifications', (_) => pending.future);
      });
      h.cleanups.add(() => pending.complete(jsonResponse([])));
      return h;
    });
    _screen('c1-empty', (t, b, l) => _notifications(t, b, l, configure: (p) {
          p.json('GET /api/me', meJson(displayName: 'Demo'));
          p.json('GET /api/notifications', []);
        }), brightness: Brightness.values);
    _screen('c1-failed', (t, b, l) => _notifications(t, b, l, configure: (p) {
          p.on('GET /api/notifications', networkDown);
        }));
    _screen('c1-stale', (t, b, l) async {
      final h = await _notifications(t, b, l);
      h.portal.on('GET /api/notifications', gatewayDown);
      h.clock = h.clock.add(const Duration(minutes: 12));
      h.notifications.load().ignore();
      await UiHarness.settle(t);
      return h;
    }, size: const Size(1100, 1100), brightness: Brightness.values);
    _screen('c1-mark-failed', (t, b, l) async {
      final h = await _notifications(t, b, l, configure: (p) {
        p.on('POST /api/notifications/read', networkDown);
      });
      await t.tap(find.byKey(const ValueKey('macpool-mark-all-read')));
      await UiHarness.settle(t);
      return h;
    });
    _screen('c1-narrow', _notifications,
        size: const Size(800, 1100), brightness: Brightness.values);

    // Settings (C2).
    _screen('c2-account', (t, b, l) => _settings(t, b, l, SettingsTab.account),
        brightness: Brightness.values, languages: MacPoolLanguage.values);
    _screen('c2-preferences',
        (t, b, l) => _settings(t, b, l, SettingsTab.preferences),
        brightness: Brightness.values, languages: MacPoolLanguage.values);
    _screen('c2-network', (t, b, l) => _settings(t, b, l, SettingsTab.network),
        languages: MacPoolLanguage.values);
    _screen('c2-network-available',
        (t, b, l) => _settings(t, b, l, SettingsTab.network,
            networkSettings: true));
    _screen('c2-sign-out', (t, b, l) async {
      final h = await _settings(t, b, l, SettingsTab.account);
      await _openDialog(t, 'macpool-settings-sign-out');
      return h;
    }, brightness: Brightness.values, languages: MacPoolLanguage.values);
    _screen('c2-account-portal-offline', (t, b, l) async {
      final h = await _settings(t, b, l, SettingsTab.account,
          configure: (p) => p.on('POST /api/client/web-link', networkDown));
      await t.tap(find.byKey(const ValueKey('macpool-settings-devices')));
      await UiHarness.settle(t);
      return h;
    });
    _screen('c2-account-menu', (t, b, l) async {
      final h = await _signedIn(t, b, l);
      await t.tap(find.byKey(const ValueKey('macpool-account')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      return h;
    }, languages: MacPoolLanguage.values);
    _screen('c2-narrow', (t, b, l) => _settings(t, b, l, SettingsTab.account),
        size: const Size(800, 900), brightness: Brightness.values);

    // About (C3).
    _screen('c3-about', (t, b, l) => _settings(t, b, l, SettingsTab.about),
        size: const Size(1100, 1000),
        brightness: Brightness.values,
        languages: MacPoolLanguage.values);
    _screen('c3-update-available', (t, b, l) {
      return _settings(t, b, l, SettingsTab.about, configure: (p) {
        p.json('GET /api/client/config', configJson(latest: '2.1.0'));
      });
    }, size: const Size(1100, 1000));
    _screen('c3-latest', (t, b, l) async {
      final h = await _settings(t, b, l, SettingsTab.about);
      await t.tap(find.byKey(const ValueKey('macpool-about-check')));
      await UiHarness.settle(t);
      return h;
    }, size: const Size(1100, 1000));
    _screen('c3-check-failed', (t, b, l) async {
      final h = await _settings(t, b, l, SettingsTab.about);
      h.portal.on('GET /api/client/config', networkDown);
      await t.tap(find.byKey(const ValueKey('macpool-about-check')));
      await UiHarness.settle(t);
      return h;
    }, size: const Size(1100, 1000), languages: MacPoolLanguage.values);
    _screen('c3-notices', (t, b, l) async {
      final h = await _settings(t, b, l, SettingsTab.about);
      await _openDialog(t, 'macpool-about-notices');
      return h;
    }, size: const Size(1100, 1100), brightness: Brightness.values);
    _screen('c3-narrow', (t, b, l) => _settings(t, b, l, SettingsTab.about),
        size: const Size(800, 1100), brightness: Brightness.values);
  });
}
