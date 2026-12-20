// The window's own title bar over the top of the MacPool home (the design
// draws the window controls into the page). Imports RustDesk code: it
// reuses upstream's drag and window-button behaviour of the main window.

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/widgets/tabbar_widget.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:get/get.dart';

/// Height of the title bar area the MacPool home leaves free at the top
/// (MacPoolRemoteHome's default topInset).
const kMacPoolTitleBarHeight = 36.0;

/// A transparent strip at the top of the main window: dragging it moves
/// the window, a double click maximises (as upstream's tab bar). On Windows
/// it carries upstream's minimise, maximise and close buttons
/// (WindowActionPanel), which behave exactly as upstream: close hides the
/// main window (desktop/widgets/tabbar_widget.dart, onWindowClose). On
/// macOS the system's own buttons are drawn by the window at the top left.
class MacPoolTitleBar extends StatefulWidget {
  const MacPoolTitleBar({super.key, required this.tabController});

  /// The main window's tab controller (DesktopTabPage registers it).
  final DesktopTabController tabController;

  @override
  State<MacPoolTitleBar> createState() => _MacPoolTitleBarState();
}

class _MacPoolTitleBarState extends State<MacPoolTitleBar> {
  final _invisibleTabKeys = RxList<String>.empty();
  int _lastClick = 0;

  void _onTap() {
    final now = DateTime.now().millisecondsSinceEpoch;
    final elapsed = now - _lastClick;
    _lastClick = now;
    if (elapsed < bind.getDoubleClickTime()) {
      toggleMaximize(true).then((value) => stateGlobal.setMaximized(value));
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: kMacPoolTitleBarHeight,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: _onTap,
              onPanStart: (_) => startDragging(true),
              onPanCancel: () {
                if (isMacOS) setMovable(true, false);
              },
              onPanEnd: (_) {
                if (isMacOS) setMovable(true, false);
              },
            ),
          ),
          if (!isMacOS)
            SizedBox(
              // Upstream's tab bar height, which its buttons are sized for.
              height: kDesktopRemoteTabBarHeight,
              child: WindowActionPanel(
                isMainWindow: true,
                state: widget.tabController.state,
                tabController: widget.tabController,
                invisibleTabKeys: _invisibleTabKeys,
              ),
            ),
        ],
      ),
    );
  }
}
