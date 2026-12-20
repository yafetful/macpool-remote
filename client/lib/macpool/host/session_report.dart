// Runs in RustDesk's remote-desktop session windows (desktop) or next to the
// mobile session page (Android): tells the MacPool home what happened to a
// session, so that it can say why it could not connect or why it ended.
// Called from the hooks the rebrand puts into upstream code
// (rebrand/rebrand_client.py, client/INTEGRATION.md items 9 and A8):
//   - FfiModel.handleMsgBox (models/model.dart): every message box of a
//     session, before upstream shows it. Upstream's dialog is unchanged.
//   - _RemotePageState.dispose (desktop/pages/remote_page.dart): the
//     session's tab went away, unless it only moved to another window.
//   - Android: _RemotePageState.dispose (mobile/pages/remote_page.dart): the
//     session's page went away; and, at the end of that dispose, the page
//     gave the system bars back (sessionPageGone).
// On desktop the report goes over upstream's inter-window channel to the
// main window. On Android the page and the MacPool home share one Flutter
// engine, so it goes straight to [MacPoolSessionReport.localSink], which the
// mobile home sets. Imports RustDesk code (window type, the inter-window
// channel, the platform flags); the decisions are in session_events.dart.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/utils/multi_window_manager.dart';

import 'session_events.dart';

abstract final class MacPoolSessionReport {
  /// Android: where the reports go (set by the mobile home while it is
  /// mounted). Null: nothing is reported.
  static void Function(Map<String, Object?> report)? localSink;

  /// Android: called when a session page has given the system bars back on
  /// its way out (set by the mobile home, which draws edge to edge again).
  static void Function()? afterSessionPage;

  /// Whether this engine reports: a remote-desktop session window on
  /// desktop (file transfer, port forwarding, camera and terminal windows
  /// report nothing; MacPool Remote does not start them), or the Android
  /// app while the MacPool home listens.
  static bool get _reports =>
      isAndroid ? localSink != null : desktopType == DesktopType.remote;

  /// A message box for the session with [peerId].
  static void msgbox(String peerId, Object? type, Object? title, Object? text,
      {required bool connected}) {
    if (!_reports) return;
    final report = sessionReportForMsgbox(peerId,
        type: '${type ?? ''}',
        title: '${title ?? ''}',
        text: '${text ?? ''}',
        connected: connected);
    if (report != null) _send(report);
  }

  /// The session's tab (Android: page) with [peerId] was closed for good.
  static void closed(String peerId, {required bool connected}) {
    if (!_reports) return;
    _send(sessionReportForClose(peerId, connected: connected));
  }

  /// Android: the session page restored the system bars at the end of its
  /// dispose.
  static void sessionPageGone() {
    if (isAndroid) afterSessionPage?.call();
  }

  static void _send(Map<String, Object?> report) {
    if (isAndroid) {
      // Same engine: straight to the MacPool home, never blocking the page.
      final sink = localSink;
      if (sink == null) return;
      try {
        sink(report);
      } catch (e) {
        debugPrint('[MacPool] session report not handled: $e');
      }
      return;
    }
    // Fire and forget: the session window must never wait for, or fail
    // because of, the main window.
    unawaited(rustDeskWinManager
        .call(WindowType.Main, kMacPoolSessionEventMethod, jsonEncode(report))
        .then((_) {}, onError: (Object e) {
      debugPrint('[MacPool] session report not delivered: $e');
    }));
  }
}
