// Only the host glue may import the RustDesk app. The API, state and UI
// layers, and the host files the tests run without the app, must not:
// they are tested on their own and must stay usable without RustDesk's
// generated bridge. Runs from the flutter/ directory of the tree the
// overlay is copied into (as `flutter test` does).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Host files that import RustDesk code on purpose.
const _hostFilesWithAppImports = {
  'host_app.dart', // through rustdesk_bridge.dart only
  'host_home.dart',
  'mobile_host_home.dart', // the Android app's home
  'rustdesk_bridge.dart',
  'session_report.dart', // runs in the session windows (desktop) or pages
  'title_bar.dart',
};

final _import = RegExp(r'''^\s*(?:import|export)\s+['"]([^'"]+)['"]''',
    multiLine: true);

bool _isAppImport(String uri) =>
    uri.startsWith('package:flutter_hbb/') &&
    !uri.startsWith('package:flutter_hbb/macpool/');

void main() {
  final root = Directory('lib/macpool');

  test('the overlay is where the test expects it', () {
    expect(root.existsSync(), isTrue);
  });

  test('only the listed host files import the RustDesk app', () {
    final offenders = <String>[];
    for (final f in root.listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      final rel = f.path.substring(root.path.length + 1).replaceAll(r'\', '/');
      final allowed = rel.startsWith('host/') &&
          _hostFilesWithAppImports.contains(rel.substring('host/'.length));
      if (allowed) continue;
      final source = f.readAsStringSync();
      for (final m in _import.allMatches(source)) {
        final uri = m.group(1)!;
        // Relative imports inside host/ must not reach the app-coupled files
        // either, or the "pure" file would pull the app in.
        final reachesAppFile = rel.startsWith('host/') &&
            !uri.contains(':') &&
            _hostFilesWithAppImports.contains(uri);
        if (_isAppImport(uri) || reachesAppFile) offenders.add('$rel: $uri');
      }
    }
    expect(offenders, isEmpty);
  });
}
