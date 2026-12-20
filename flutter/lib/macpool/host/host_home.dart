// The MacPool home as the home tab of RustDesk's main window. The rebrand
// puts MacPoolHostHome where upstream's DesktopTabPage
// (desktop/pages/desktop_tab_page.dart) had DesktopHomePage; the tab page
// itself, with its window handling, stays upstream's.

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/formatter/id_formatter.dart';
import 'package:flutter_hbb/desktop/widgets/tabbar_widget.dart';
import 'package:flutter_hbb/macpool/ui/ui.dart';
import 'package:get/get.dart';
import 'package:window_manager/window_manager.dart';

import 'foreground.dart';
import 'host_app.dart';
import 'links.dart';
import 'rustdesk_bridge.dart';
import 'title_bar.dart';

/// The design's minimum window size (800 x 600 without horizontal
/// scrolling).
const kMacPoolMinWindowSize = Size(800, 600);

class MacPoolHostHome extends StatefulWidget {
  const MacPoolHostHome({super.key});

  @override
  State<MacPoolHostHome> createState() => _MacPoolHostHomeState();
}

class _MacPoolHostHomeState extends State<MacPoolHostHome>
    with AutomaticKeepAliveClientMixin, WindowListener {
  final MacPoolHost _host = MacPoolHost.instance;
  late final _hooks =
      MainWindowHooks(onSessionEvent: _host.handleSessionCall);
  late final ForegroundTracker _foreground =
      ForegroundTracker(onChanged: _host.setForeground);

  // Kept alive while RustDesk's settings tab is shown, like upstream's
  // home page.
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _hooks.install();
    registerServiceStoppedFlag();
    MacPoolLinks.handler = _host.handleLink;
    windowManager.addListener(this);
    windowManager.setMinimumSize(kMacPoolMinWindowSize);
    windowManager.isFocused().then((focused) {
      if (!mounted) return;
      focused ? _foreground.focused() : _foreground.blurred();
    });
    _host.start();
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    if (MacPoolLinks.handler == _host.handleLink) MacPoolLinks.handler = null;
    unregisterServiceStoppedFlag();
    _hooks.uninstall();
    super.dispose();
  }

  @override
  void onWindowFocus() => _foreground.focused();

  @override
  void onWindowBlur() => _foreground.blurred();

  @override
  void onWindowMinimize() => _foreground.minimized();

  @override
  void onWindowRestore() => _foreground.restored();

  @override
  void onWindowClose() => _foreground.hidden();

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final tabController = Get.find<DesktopTabController>();
    return Obx(() {
      // The rebrand hides upstream's tab bar while the home tab is the only
      // one; then the home draws its own title bar. With RustDesk's
      // settings tab open, upstream's bar is back and the home starts below
      // it. Windows 7 (compatible UI mode) uses the system's title bar.
      final ownTitleBar =
          !kUseCompatibleUiMode && tabController.state.value.tabs.length <= 1;
      final topInset = ownTitleBar ? kMacPoolTitleBarHeight : 0.0;
      return Stack(
        children: [
          Positioned.fill(
            child: ValueListenableBuilder<String>(
              valueListenable: _host.rustDeskVersion,
              builder: (context, rustDeskVersion, _) => MacPoolRemoteHome(
                session: _host.session,
                machines: _host.machines,
                purchases: _host.purchases,
                notifications: _host.notifications,
                portalLinks: _host.portalLinks,
                preferences: _host.preferences,
                rustDeskVersion: rustDeskVersion,
                onConnect: _host.connect,
                onOpenPortal: _host.openPortal,
                onOpenUrl: (url) {
                  final uri = Uri.tryParse(url);
                  if (uri != null) openInBrowser(uri);
                },
                onNetworkSettings: openRustDeskNetworkSettings,
                outcomes: _host.outcomes,
                deviceCode: DeviceCodeEntry(
                  onConnect: (id) => _host.connectByCode(
                      id, (id) => openDeviceCodeSession(context, id)),
                  // RustDesk's own ID formatting (groups of three digits).
                  inputFormatter: IDTextInputFormatter(),
                  formatId: formatID,
                ),
                topInset: topInset,
              ),
            ),
          ),
          if (ownTitleBar)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: MacPoolTitleBar(tabController: tabController),
            ),
        ],
      );
    });
  }
}
