// The screenshot machinery shared by the desktop and the phone screenshot
// tests: where the PNGs go, the fonts, and the capture. Nothing is
// compared: font rendering differs between machines.
//
// Skipped unless MACPOOL_SHOT_DIR is set (environment or --dart-define).
// The fonts come from files given the same way, each a comma-separated
// list; append `#<n>` to a font collection (.ttc) to pick its n-th face:
//
//   MACPOOL_SHOT_FONT_SANS  Latin sans-serif (regular and bold files)
//   MACPOOL_SHOT_FONT_CJK   Simplified Chinese (regular and bold files)
//   MACPOOL_SHOT_FONT_MONO  monospace

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/macpool/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';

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

/// Where the PNGs go; null: the screenshot tests are skipped.
final shotDir = _setting('MACPOOL_SHOT_DIR', _defDir);

/// The fonts loaded by [loadShotFonts].
const shotFonts = MacPoolFonts(
  sans: 'ShotSans',
  sansFallback: ['ShotCjk'],
  mono: 'ShotMono',
  monoFallback: ['ShotCjk'],
);

/// The key of the RepaintBoundary that is captured.
const shotKey = ValueKey('macpool-shot');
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

/// Renders the app (the RepaintBoundary with [shotKey]) to [name].png.
Future<void> captureShot(WidgetTester tester, String name) async {
  await UiHarness.settle(tester, 3);
  // Let implicit animations (switches, colours) finish.
  await tester.pump(const Duration(milliseconds: 400));
  final boundary =
      tester.renderObject<RenderRepaintBoundary>(find.byKey(shotKey));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: _scale);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    File('$shotDir/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}


/// Loads the fonts named by MACPOOL_SHOT_FONT_* and creates [shotDir].
/// Throws when the fonts are missing: the screenshots would show boxes.
Future<void> loadShotFonts() async {
  final dir = shotDir;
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
}
