// Runs in RustDesk's remote-desktop session windows: tells the main window
// what happened to a session, so that the MacPool home can say why it could
// not connect or why it ended. Called from the two hooks the rebrand puts
// into upstream code (rebrand/rebrand_client.py, client/INTEGRATION.md
// item 9):
//   - FfiModel.handleMsgBox (models/model.dart): every message box of a
//     session, before upstream shows it. Upstream's dialog is unchanged.
//   - _RemotePageState.dispose (desktop/pages/remote_page.dart): the
//     session's tab went away, unless it only moved to another window.
// Imports RustDesk code (window type, the inter-window channel); the
// decisions are in session_events.dart.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/utils/multi_window_manager.dart';

import 'session_events.dart';

abstract final class MacPoolSessionReport {
  /// A message box for the session with [peerId]. Only in remote-desktop
  /// session windows; file transfer, port forwarding, camera and terminal
  /// windows report nothing (MacPool Remote does not start them).
  static void msgbox(String peerId, Object? type, Object? title, Object? text,
      {required bool connected}) {
    if (desktopType != DesktopType.remote) return;
    final report = sessionReportForMsgbox(peerId,
        type: '${type ?? ''}',
        title: '${title ?? ''}',
        text: '${text ?? ''}',
        connected: connected);
    if (report != null) _send(report);
  }

  /// The session's tab with [peerId] was closed for good.
  static void closed(String peerId, {required bool connected}) {
    if (desktopType != DesktopType.remote) return;
    _send(sessionReportForClose(peerId, connected: connected));
  }

  static void _send(Map<String, Object?> report) {
    // Fire and forget: the session window must never wait for, or fail
    // because of, the main window.
    unawaited(rustDeskWinManager
        .call(WindowType.Main, kMacPoolSessionEventMethod, jsonEncode(report))
        .then((_) {}, onError: (Object e) {
      debugPrint('[MacPool] session report not delivered: $e');
    }));
  }
}
