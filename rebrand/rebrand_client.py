"""MacPool Remote 2.0 client: mounts the MacPool home in the desktop app (called by rebrand.py for
macos and windows, after the platform module; see its header for when to run).

What it does (details and the reasons in client/INTEGRATION.md):
  1. Copies the Dart overlay client/lib/macpool into flutter/lib/macpool.
  2. The main window's home tab shows the MacPool home (macpool/host/host_home.dart) instead of
     DesktopHomePage. The tab page, its window handling (close hides, minimise, frame saving) and
     the session windows stay upstream's.
  3. Upstream's tab bar is hidden while the home tab is the only tab of the main window; the
     MacPool home then draws its own title bar. With RustDesk's settings tab open the bar is back.
  4. Links with the app's scheme (macpoolremote://) are taken by the MacPool host before
     RustDesk's link handling, which would otherwise read "macpoolremote://signed-in" as
     "connect to the ID signed-in".
  5. Controller only, no RustDesk account/address book/server settings, no switch-sides, no API
     server: built-in values of hbb_common's HARD_SETTINGS / BUILTIN_SETTINGS, the maps upstream
     fills from a signed custom-client file (custom.txt) that a source build cannot produce.
  6. Two debug prints that would write a session's password (it travels in the session window's
     arguments) print only the method name / first argument.
  7. The Flutter app version (macOS bundle version, Windows file version) becomes the app's own
     version 2.0.0; Cargo.toml's version, which peers see, stays upstream's.
  8. Session outcome: a remote-desktop session window reports to the main window, over upstream's
     inter-window call channel, each connection error / successful login (FfiModel.handleMsgBox,
     before upstream shows its dialog, which stays unchanged) and the end of a session's tab
     (_RemotePageState.dispose, not when the tab only moves to another window). The MacPool home
     then says why it could not connect or why it ended (macpool/host/session_report.dart).

Android is not touched by this module.

Status: the Dart edits are applied to a copy of the 1.5.5 tree and pass `flutter analyze --no-pub`
there (no new issues in the edited files); with the Rust edit (5) libs/hbb_common compiles (cargo check, Rust 1.75, Linux host) and its
library tests pass, but the app itself has NOT been compiled; nothing here has been run in a real
build yet.
"""

APP_VERSION = "2.0.0"
# Flutter build number (macOS CFBundleVersion, the 4th part of the Windows file version). Must be
# higher than the 1.5.5 builds' 73 for macOS to treat the app as newer.
APP_BUILD = "74"


def apply(ctx):
    # -- 1. The overlay --
    ctx.copy_tree("client/lib/macpool", "flutter/lib/macpool")

    # -- 2. The MacPool home replaces DesktopHomePage in the main window's home tab --
    tab_page = "flutter/lib/desktop/pages/desktop_tab_page.dart"
    ctx.replace(
        tab_page,
        "import 'package:flutter_hbb/desktop/pages/desktop_home_page.dart';\n",
        "// MacPool Remote: the home tab shows the MacPool home.\n"
        "import 'package:flutter_hbb/macpool/host/host_home.dart';\n",
        what="tab page imports the MacPool home",
    )
    ctx.replace(
        tab_page,
        "        page: DesktopHomePage(\n"
        "          key: const ValueKey(kTabLabelHomePage),\n"
        "        )));\n",
        "        page: MacPoolHostHome(\n"
        "          key: const ValueKey(kTabLabelHomePage),\n"
        "        )));\n",
        what="home tab page",
    )

    # -- 3. No upstream tab bar over the MacPool home while it is the only tab --
    ctx.replace(
        "flutter/lib/desktop/widgets/tabbar_widget.dart",
        "            !(kUseCompatibleUiMode && isHideSingleItem())) {\n",
        "            // MacPool Remote: the main window's home draws its own title bar.\n"
        "            !((kUseCompatibleUiMode || tabType == DesktopTabType.main) &&\n"
        "                isHideSingleItem())) {\n",
        what="main window tab bar hidden with only the home tab",
    )

    # -- 4. The app's own links go to the MacPool host first --
    common = "flutter/lib/common.dart"
    ctx.insert_after(
        common,
        "import 'package:uni_links/uni_links.dart';\n",
        "import 'package:flutter_hbb/macpool/host/links.dart';\n",
        what="common.dart imports the MacPool links",
    )
    ctx.insert_after(
        common,
        "bool handleUriLink({List<String>? cmdArgs, Uri? uri, String? uriString}) {\n",
        "  // MacPool Remote: macpoolremote:// links only bring the window up and re-check the\n"
        "  // sign-in or payment (macpool/host/links.dart); RustDesk's own link actions are not\n"
        "  // offered. false: at start-up the main window is shown, not kept hidden.\n"
        "  if (MacPoolLinks.intercept(cmdArgs: cmdArgs, uri: uri, uriString: uriString)) {\n"
        "    return false;\n"
        "  }\n",
        what="handleUriLink hands macpoolremote:// links to the MacPool host",
    )

    # -- 5. Outgoing only and the hidden RustDesk services (Rust; only hbb_common compiled so far) --
    ctx.replace(
        "libs/hbb_common/src/config.rs",
        "    pub static ref HARD_SETTINGS: RwLock<HashMap<String, String>> = Default::default();\n"
        "    pub static ref BUILTIN_SETTINGS: RwLock<HashMap<String, String>> = Default::default();\n",
        "    // MacPool Remote: built in, what upstream's signed custom-client file (custom.txt) carries\n"
        "    // for an \"outgoing only\" client. read_custom_client() only inserts into these maps.\n"
        "    pub static ref HARD_SETTINGS: RwLock<HashMap<String, String>> = RwLock::new(\n"
        "        [\n"
        "            // Controller only: no ID registration, no incoming connections, no service.\n"
        '            ("conn-type", "outgoing"),\n'
        "            // No RustDesk account and no address book.\n"
        '            ("disable-account", "Y"),\n'
        '            ("disable-ab", "Y"),\n'
        "        ]\n"
        "        .iter()\n"
        "        .map(|(k, v)| (k.to_string(), v.to_string()))\n"
        "        .collect()\n"
        "    );\n"
        "    pub static ref BUILTIN_SETTINGS: RwLock<HashMap<String, String>> = RwLock::new(\n"
        "        [\n"
        "            // No ID/relay/API server or key fields in the network settings.\n"
        '            ("hide-server-settings", "Y"),\n'
        "            // The controlled Mac must never be offered control of this computer.\n"
        '            ("hide-toolbar-switch-sides", "Y"),\n'
        "            // get_api_server() returns \"\": nothing is ever sent to admin.rustdesk.com.\n"
        '            ("register-device", "N"),\n'
        "        ]\n"
        "        .iter()\n"
        "        .map(|(k, v)| (k.to_string(), v.to_string()))\n"
        "        .collect()\n"
        "    );\n",
        what="built-in outgoing-only settings",
    )

    # -- 6. Do not print a session's password --
    ctx.replace(
        "flutter/lib/main.dart",
        '  debugPrint("launch args: $args");\n',
        "  // MacPool Remote: a session window's arguments carry the session password.\n"
        "  debugPrint(\"launch args: ${args.isEmpty ? '' : args.first}\");\n",
        what="launch args print without the window arguments",
    )
    ctx.replace(
        "flutter/lib/desktop/pages/remote_tab_page.dart",
        '        "[Remote Page] call ${call.method} with args ${call.arguments} from window $fromWindowId");\n',
        "        // MacPool Remote: the arguments of a new session carry its password.\n"
        '        "[Remote Page] call ${call.method} from window $fromWindowId");\n',
        what="remote window call print without arguments",
    )

    # -- 7. The app's own version for the OS; peers keep seeing Cargo.toml's --
    ctx.replace(
        "flutter/pubspec.yaml",
        "version: 1.5.5+73\n",
        "# MacPool Remote: the app's own version (bundle / file version). Cargo.toml keeps RustDesk's,\n"
        "# which is what remote peers see.\n"
        f"version: {APP_VERSION}+{APP_BUILD}\n",
        what="Flutter app version",
    )

    # -- 8. Session outcome: session windows report to the main window --
    model = "flutter/lib/models/model.dart"
    ctx.insert_after(
        model,
        "import 'package:flutter_hbb/utils/multi_window_manager.dart';\n",
        "import 'package:flutter_hbb/macpool/host/session_report.dart';\n",
        what="model.dart imports the MacPool session report",
    )
    ctx.insert_after(
        model,
        "    final link = evt['link'];\n",
        "    // MacPool Remote: tell the main window about connection errors and logins, so that the\n"
        "    // MacPool home can say why a session failed or ended. Upstream's handling below is\n"
        "    // unchanged (macpool/host/session_report.dart).\n"
        "    MacPoolSessionReport.msgbox(peerId, type, title, text,\n"
        "        connected: _pi.isSet.isTrue);\n",
        what="handleMsgBox reports to the MacPool home",
    )
    remote_page = "flutter/lib/desktop/pages/remote_page.dart"
    ctx.insert_after(
        remote_page,
        "import '../../models/shortcut_model.dart';\n",
        "import '../../macpool/host/session_report.dart';\n",
        what="remote_page.dart imports the MacPool session report",
    )
    ctx.insert_after(
        remote_page,
        "    final closeSession = closeSessionOnDispose.remove(widget.id) ?? true;\n",
        "    // MacPool Remote: the session's tab is gone for good (false: it moved to another\n"
        "    // window); tell the main window (macpool/host/session_report.dart).\n"
        "    if (closeSession) {\n"
        "      MacPoolSessionReport.closed(widget.id,\n"
        "          connected: _ffi.ffiModel.pi.isSet.isTrue);\n"
        "    }\n",
        what="remote page dispose reports the session's end to the MacPool home",
    )
