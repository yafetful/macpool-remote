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
        bool buyTraffic = false}) =>
    signedIn(t,
        brightness: b,
        language: l,
        orders: orders,
        fonts: _fonts,
        boundaryKey: _shotKey,
        configure: configure,
        buyTraffic: buyTraffic);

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
    {void Function(FakePortal portal)? configure,
    bool buyTraffic = false}) async {
  final h = await _signedIn(t, b, l,
      orders: orders, configure: configure, buyTraffic: buyTraffic);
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

const _tall = Size(1100, 1500);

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
      h.language.value = l;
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
      const on = 'MP-261210-5X2A';
      h.portal.json('POST /api/orders/$on/rd-hub', {'order_id': on, 'on': true},
          202);
      h.portal.json('GET /api/orders/$on',
          uiOrder(id: on, hub: rdHubJson(settled: false, traffic: null)));
      h.machines.setAcceleration(on, true).ignore();
      const refused = 'MP-261125-7519';
      h.portal.on('POST /api/orders/$refused/rd-hub',
          (_) => errorResponse(409, 'order_ending'));
      h.machines.setAcceleration(refused, false).ignore();
      await UiHarness.settle(t);
      return h;
    },
        size: const Size(1100, 2800),
        brightness: Brightness.values,
        languages: MacPoolLanguage.values);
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
    final inUse = _machine('MP-261218-8K2F',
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
              _machine('MP-261208-3P7M',
                  zh: '标准版',
                  en: 'Standard',
                  expires: UiHarness.t0.add(const Duration(hours: 27)),
                  hub: rdHubJson(traffic: traffic(95.9, 100)))
            ]),
        size: _tall);
    _screen(
        'b2-detail-accel-off',
        (t, b, l) => _detail(t, b, l, [
              _machine('MP-261210-5X2A',
                  hub: rdHubJson(on: false, giftGb: 100, traffic: null))
            ]),
        size: _tall,
        languages: MacPoolLanguage.values);
    _screen('b2-detail-accel-off-revealed', (t, b, l) async {
      final h = await _detail(t, b, l, [
        _machine('MP-261210-5X2A',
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
            _detail(t, b, l, [_machine('MP-261205-7514', withHub: false)]),
        size: _tall);
    _screen(
        'b2-detail-exhausted',
        (t, b, l) => _detail(
            t,
            b,
            l,
            [
              _machine('MP-261201-7512',
                  hub: rdHubJson(traffic: traffic(100, 100, exhausted: true)))
            ],
            buyTraffic: true),
        size: _tall,
        brightness: Brightness.values);
    _screen(
        'b2-detail-no-traffic',
        (t, b, l) => _detail(t, b, l, [
              _machine('MP-261215-8R13',
                  zh: '标准版',
                  en: 'Standard',
                  termUnit: 'week',
                  hub: rdHubJson(
                      giftGb: 0, traffic: traffic(0, 0), packs: const []))
            ]),
        size: _tall);
    _screen('b2-detail-switching', (t, b, l) async {
      const id = 'MP-261210-5X2A';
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
      const id = 'MP-261210-5X2A';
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
    _screen('b2-detail-switch-failed', (t, b, l) async {
      const id = 'MP-261125-7519';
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
              _machine('MP-261118-7518',
                  state: 'grace',
                  expires: DateTime(2026, 12, 18, 18),
                  graceEnds: DateTime(2026, 12, 21, 18),
                  hub: rdHubJson(traffic: traffic(62.8, 100)))
            ]),
        size: _tall);
    _screen(
        'b2-detail-on-hold',
        (t, b, l) => _detail(t, b, l, [
              _machine('MP-261103-7517',
                  onHold: true,
                  holdReason: 'machine_unenrolled',
                  presence: null)
            ]),
        size: _tall,
        brightness: Brightness.values);
    _screen('b2-detail-moving',
        (t, b, l) => _detail(t, b, l, [_machine('MP-261102-7522', moving: true)]),
        size: _tall);
    _screen(
        'b2-detail-queued',
        (t, b, l) => _detail(t, b, l, [
              _machine('MP-261218-7523',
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
              _machine('MP-261001-7525',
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
            _machine('MP-261210-5X2A',
                hub: rdHubJson(on: false, giftGb: 100, traffic: null))),
        brightness: Brightness.values,
        languages: MacPoolLanguage.values);
    _screen(
        'b3-on-remaining',
        (t, b, l) => _dialog(t, b, l,
            _machine('MP-261210-5X2A',
                hub: rdHubJson(on: false, traffic: traffic(62.8, 100)))));
    _screen(
        'b3-on-no-traffic',
        (t, b, l) => _dialog(t, b, l,
            _machine('MP-261215-8R13',
                termUnit: 'week',
                hub: rdHubJson(on: false, giftGb: 0, traffic: null))),
        languages: MacPoolLanguage.values);
    _screen(
        'b3-on-cannot-buy',
        (t, b, l) => _dialog(
            t,
            b,
            l,
            _machine('MP-261215-8R13',
                termUnit: 'week',
                hub: rdHubJson(on: false, giftGb: 0, traffic: null)),
            configure: (p) => p.json('GET /api/plans', plansJson(open: false))));
    _screen(
        'b3-on-unmetered',
        (t, b, l) => _dialog(t, b, l,
            _machine('MP-261210-5X2A', hub: rdHubJson(on: false, traffic: null))));
    _screen(
        'b3-off',
        (t, b, l) => _dialog(t, b, l,
            _machine('MP-261218-8K2F', hub: rdHubJson(traffic: traffic(62.8, 100)))),
        brightness: Brightness.values,
        languages: MacPoolLanguage.values);
    _screen(
        'b3-off-exhausted',
        (t, b, l) => _dialog(t, b, l,
            _machine('MP-261201-7512',
                hub: rdHubJson(traffic: traffic(100, 100, exhausted: true)))),
        languages: MacPoolLanguage.values);
    _screen(
        'b3-off-narrow',
        (t, b, l) => _dialog(t, b, l,
            _machine('MP-261201-7512',
                hub: rdHubJson(traffic: traffic(100, 100, exhausted: true)))),
        size: const Size(800, 600));
  });
}
