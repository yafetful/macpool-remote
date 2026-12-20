// The reports a RustDesk session window sends to the main window about one
// remote session, over upstream's inter-window call channel
// (rustDeskWinManager.call(WindowType.Main, ...)). This file holds what both
// sides agree on and the pure decisions; the sending side is
// session_report.dart (run in the session window, called from the rebrand's
// hooks in models/model.dart and desktop/pages/remote_page.dart), the
// receiving side MacPoolHost.handleSessionCall. No RustDesk imports.

import 'dart:convert';

import 'package:flutter_hbb/macpool/state/state.dart';

/// The method name of the call. Upstream's own main-window methods do not
/// use it; the copied handler (MainWindowHooks) passes unknown methods on.
const kMacPoolSessionEventMethod = 'macpool_session_event';

/// What a session window reports about one RustDesk message box, or null
/// when it does not concern the outcome. The keys are the arguments of
/// [kMacPoolSessionEventMethod].
///
/// - `success` ("Connected, waiting for image..."): connected.
/// - `re-input-password` (the Mac rejected the password; upstream then
///   shows its password box), `relay-hint` / `relay-hint2` (a direct
///   connection failed), and `error` with the title "Connection Error" or
///   "Login Error": an error.
/// - Everything else (asking for a password or 2FA, restarting the remote
///   device, waiting for the remote side, privacy mode, elevation, ...) is
///   left alone: the session goes on.
Map<String, Object?>? sessionReportForMsgbox(
  String peerId, {
  required String type,
  required String title,
  required String text,
  required bool connected,
}) {
  final String kind;
  if (type == 'success') {
    kind = 'connected';
  } else if (type == 're-input-password' ||
      type == 'relay-hint' ||
      type == 'relay-hint2' ||
      (type == 'error' &&
          (title == 'Connection Error' || title == 'Login Error'))) {
    kind = 'error';
  } else {
    return null;
  }
  return {
    'peer_id': peerId,
    'kind': kind,
    if (kind == 'error') ...{'type': type, 'title': title, 'text': text},
    'connected': connected,
  };
}

/// What a session window reports when a session's tab goes away for good
/// (not when it moves to another window).
Map<String, Object?> sessionReportForClose(String peerId,
        {required bool connected}) =>
    {'peer_id': peerId, 'kind': 'closed', 'connected': connected};

/// Reads a call to the main window as a [SessionEvent]; null when it is not
/// one (another method, or arguments in another shape).
SessionEvent? decodeSessionEvent(String method, Object? arguments) {
  if (method != kMacPoolSessionEventMethod) return null;
  Object? args = arguments;
  if (args is String) {
    try {
      args = jsonDecode(args);
    } on FormatException {
      return null;
    }
  }
  if (args is! Map) return null;
  final peer = args['peer_id'];
  if (peer is! String || peer.isEmpty) return null;
  final peerId = peer.replaceAll(RegExp(r'\s'), '');
  final connected = args['connected'] == true;
  String str(String key) {
    final v = args as Map;
    final value = v[key];
    return value is String ? value : '';
  }

  switch (args['kind']) {
    case 'connected':
      return SessionEvent.connected(peerId);
    case 'error':
      return SessionEvent.error(peerId,
          type: str('type'),
          title: str('title'),
          text: str('text'),
          connected: connected);
    case 'closed':
      return SessionEvent.closed(peerId, connected: connected);
  }
  return null;
}
