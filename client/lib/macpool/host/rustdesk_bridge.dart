// The calls into the RustDesk app that the MacPool host needs. Unlike the
// rest of lib/macpool, this file imports RustDesk code; keep every such
// call here or in host_home.dart / title_bar.dart (desktop) and
// mobile_host_home.dart (Android).

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show BuildContext;
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/pages/desktop_setting_page.dart'
    show DesktopSettingPage, SettingsTabKey, changeSocks5Proxy;
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/utils/multi_window_manager.dart';
import 'package:flutter_hbb/utils/platform_channel.dart';
import 'package:get/get.dart';
import 'package:window_size/window_size.dart' as window_size;

import 'connect_request.dart';

/// Opens RustDesk's remote-desktop window for [request], as upstream's
/// connectMainDesktop() (common.dart) does for a click in its own UI.
///
/// The password goes in as a "shared" password (`isSharedPassword: true`,
/// the flag upstream uses for address-book peers shared by others). In the
/// Rust core (src/flutter.rs session_add, src/client.rs handle_hash and
/// LoginConfigHandler::handle_peer_info) a shared password is used for this
/// login only and is never written to the peer's stored config, and it is
/// tried before any password stored there. Reconnects within the session
/// reuse the hashed password kept in memory.
Future<void> openRemoteSession(MacPoolConnectRequest request) =>
    connectMainDesktop(
      request.peerId,
      isFileTransfer: false,
      isViewCamera: false,
      isTerminal: false,
      isTcpTunneling: false,
      isRDP: false,
      password: request.password,
      isSharedPassword: true,
    );

/// Android: opens RustDesk's mobile session page for [request] through
/// upstream's connect() (common.dart), the function its own ID field and
/// peer list call. On Android connect() pushes `RemotePage(id:, password:,
/// isSharedPassword: true, forceRelay: false)` (mobile/pages/remote_page.dart)
/// on [context]'s navigator; its initState calls `gFFI.start(id, password:,
/// isSharedPassword:)` (models/model.dart), which hands both to the Rust core
/// through `sessionAddSync`, the same path as desktop's session windows: a
/// shared password is used for this login only and never stored for the
/// peer (see [openRemoteSession]). The ID is digits only for MacPool's
/// machines, so connect()'s `/r` (forced relay) handling does not apply.
Future<void> openMobileRemoteSession(
        BuildContext context, MacPoolConnectRequest request) =>
    connect(
      context,
      request.peerId,
      password: request.password,
      isSharedPassword: true,
    );

/// "Connect with a device code": opens RustDesk's session window for [id]
/// through upstream's connect() (common.dart), the entry point of its own
/// ID field, without a password, so upstream's password box asks for it.
/// [id] has been checked to be digits only (checkDeviceCode), so connect()'s
/// handling of `id@server` and the `/r` suffix never applies; spaces are
/// removed there. [context] is not used on desktop; on Android the session
/// page is pushed on its navigator.
Future<void> openDeviceCodeSession(BuildContext context, String id) =>
    connect(context, id);

/// The RustDesk version of the Rust library (`crate::VERSION`), which is
/// what remote peers see. Shown on the About page next to this app's own
/// version.
Future<String> readRustDeskVersion() => bind.mainGetVersion();

/// Brings the main window to the front (upstream's windowOnTop(null)).
Future<void> mainWindowToFront() => windowOnTop(null);

/// Brings the main window to the front for a session that failed or ended,
/// reported by a session window that is closing. The main window is
/// registered as active first, synchronously: the closing window's
/// kWindowEventHide follows on the same channel, and if the hidden main
/// window were not active by then, upstream's onActiveWindowChanged()
/// would quit the app (no window left). registerActiveWindow() adds the
/// window before its first await.
void mainWindowToFrontForSession() {
  unawaited(rustDeskWinManager.registerActiveWindow(kWindowMainId));
  unawaited(windowOnTop(null));
}

/// Opens RustDesk's settings page (a tab of the main window, as upstream)
/// on the network tab: proxy settings. The ID/relay server fields there are
/// hidden by the rebrand's built-in `hide-server-settings` option; display,
/// keyboard and the other general settings of the remote window stay.
void openRustDeskNetworkSettings() =>
    DesktopSettingPage.switch2page(SettingsTabKey.network);

/// Android: RustDesk's proxy dialog, the one entry of upstream's mobile
/// settings that a controller on MacPool's servers needs (Settings >
/// "Socks5/Http(s) Proxy" calls the same function). The ID/relay server
/// entry is hidden there by `hide-server-settings` and not offered here.
void openRustDeskProxySettings() => changeSocks5Proxy();

/// Android: the uni-links stream for links that arrive while the app runs
/// (upstream's mobile ConnectionPage starts it, which the MacPool home
/// replaces). Every link goes to handleUriLink(), where the rebrand hands
/// this app's links to MacPoolLinks first.
StreamSubscription? listenAppLinks() => listenUniLinks();

/// Upstream's DesktopHomePage registers this flag (the "stop service"
/// state) and the settings page's general tab looks it up with Get.find,
/// so it must exist before settings can open. MacPool Remote runs no
/// service (outgoing only), so it is read once and not polled.
void registerServiceStoppedFlag() {
  if (Get.isRegistered<RxBool>(tag: 'stop-service')) return;
  Get.put<RxBool>(RxBool(mainGetBoolOptionSync(kOptionStopService)),
      tag: 'stop-service');
}

void unregisterServiceStoppedFlag() {
  if (Get.isRegistered<RxBool>(tag: 'stop-service')) {
    Get.delete<RxBool>(tag: 'stop-service');
  }
}

/// What upstream's DesktopHomePage (desktop/pages/desktop_home_page.dart,
/// initState) sets up for the main window, which the MacPool home replaces:
/// the handler for calls from session windows, the listener that quits
/// the app when no window is left, and the uni-links stream.
///
/// The method handler is a copy of upstream's for 1.5.5, with the same
/// methods and behaviour; calls it does not know go to [onSessionEvent]:
/// the session windows' reports (session_report.dart, client/INTEGRATION.md
/// item 9).
class MainWindowHooks {
  MainWindowHooks({this.onSessionEvent});

  /// Called with calls this copy does not know: none from upstream's
  /// session windows, only the MacPool session reports.
  final Future<dynamic> Function(String method, dynamic arguments,
      int fromWindowId)? onSessionEvent;

  StreamSubscription? _uniLinks;
  bool _installed = false;

  void install() {
    if (_installed) return;
    _installed = true;
    rustDeskWinManager.registerActiveWindowListener(onActiveWindowChanged);
    rustDeskWinManager.setMethodHandler(_handle);
    _uniLinks = listenUniLinks();
  }

  void uninstall() {
    if (!_installed) return;
    _installed = false;
    _uniLinks?.cancel();
    _uniLinks = null;
    rustDeskWinManager.unregisterActiveWindowListener(onActiveWindowChanged);
  }

  static Map<String, dynamic> _screenToMap(window_size.Screen screen) => {
        'frame': {
          'l': screen.frame.left,
          't': screen.frame.top,
          'r': screen.frame.right,
          'b': screen.frame.bottom,
        },
        'visibleFrame': {
          'l': screen.visibleFrame.left,
          't': screen.visibleFrame.top,
          'r': screen.visibleFrame.right,
          'b': screen.visibleFrame.bottom,
        },
        'scaleFactor': screen.scaleFactor,
      };

  Future<dynamic> _handle(dynamic call, int fromWindowId) async {
    // Upstream logs the arguments too; they can carry a password
    // (kWindowConnect), so only the method name is logged here.
    if (call.method != kWindowBumpMouse) {
      debugPrint('[Main] call ${call.method} from window $fromWindowId');
    }
    final method = call.method as String;
    final args = call.arguments;
    if (method == kWindowMainWindowOnTop) {
      windowOnTop(null);
    } else if (method == kWindowRefreshCurrentUser) {
      gFFI.userModel.refreshCurrentUser();
    } else if (method == kWindowGetScreenList) {
      return jsonEncode(
          (await window_size.getScreenList()).map(_screenToMap).toList());
    } else if (method == kWindowActionRebuild) {
      reloadCurrentWindow();
    } else if (method == kWindowEventShow) {
      await rustDeskWinManager.registerActiveWindow(args['id']);
    } else if (method == kWindowEventHide) {
      await rustDeskWinManager.unregisterActiveWindow(args['id']);
    } else if (method == kWindowConnect) {
      await connectMainDesktop(
        args['id'],
        isFileTransfer: args['isFileTransfer'],
        isViewCamera: args['isViewCamera'],
        isTerminal: args['isTerminal'],
        isTcpTunneling: args['isTcpTunneling'],
        isRDP: args['isRDP'],
        password: args['password'],
        forceRelay: args['forceRelay'],
        connToken: args['connToken'],
        loginMethod: args['loginMethod'] ?? '',
      );
    } else if (method == kWindowBumpMouse) {
      return RdPlatformChannel.instance
          .bumpMouse(dx: args['dx'], dy: args['dy']);
    } else if (method == kWindowEventMoveTabToNewWindow) {
      final parts = (args as String).split(',');
      int? windowId;
      try {
        windowId = int.parse(parts[0]);
      } catch (e) {
        debugPrint('Failed to parse window id: $e');
      }
      WindowType? windowType;
      try {
        windowType = WindowType.values.byName(parts[3]);
      } catch (e) {
        debugPrint('Failed to parse window type: $e');
      }
      if (windowId != null && windowType != null) {
        await rustDeskWinManager.moveTabToNewWindow(
            windowId, parts[1], parts[2], windowType);
      }
    } else if (method == kWindowEventOpenMonitorSession) {
      final a = jsonDecode(args);
      final windowId = a['window_id'] as int;
      final peerId = a['peer_id'] as String;
      final display = a['display'] as int;
      final displayCount = a['display_count'] as int;
      final windowType = a['window_type'] as int;
      final screenRect = parseParamScreenRect(a);
      await rustDeskWinManager.openMonitorSession(
          windowId, peerId, display, displayCount, screenRect, windowType);
    } else if (method == kWindowEventRemoteWindowCoords) {
      final windowId = int.tryParse(args);
      if (windowId != null) {
        return jsonEncode(
            await rustDeskWinManager.getOtherRemoteWindowCoords(windowId));
      }
    } else {
      return onSessionEvent?.call(method, args, fromWindowId);
    }
  }
}
