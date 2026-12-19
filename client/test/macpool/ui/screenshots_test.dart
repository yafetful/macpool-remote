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
        await _window(tester, size);
        final h = await setup(tester, b, l);
        await _capture(tester, file);
        await h.tearDown(tester);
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
        void Function(FakePortal portal)? configure}) =>
    signedIn(t,
        brightness: b,
        language: l,
        orders: orders,
        fonts: _fonts,
        boundaryKey: _shotKey,
        configure: configure);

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
  });
}
