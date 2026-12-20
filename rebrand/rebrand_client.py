"""MacPool Remote 2.0 client: mounts the MacPool home in the desktop app or the Android app (called
by rebrand.py for macos, windows and android, after the platform module; see its header for when to
run).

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
  9. Windows only: the shipped (packed) exe is the installer. It opens the install page whatever
     its file name; the install page links MacPool's terms and privacy policy and has no printer
     option; a silent install never installs or probes a printer; the uninstall entry ("Apps &
     features") shows APP_VERSION; a controller-only install does not set the machine-wide
     SoftwareSASGeneration policy. Item 5 also hides the tray icon (hide-tray), which the
     installer would otherwise start once after installing.

  10. Android only (items 2, 3 and 6b and the desktop half of 8 are not applied there): the
     app's home is the MacPool home (macpool/host/mobile_host_home.dart) instead of RustDesk's
     mobile HomePage; the mobile session page reports its end to it in-process and gives the
     system bars back; MainActivity hands MacPool's calls on its method channel to
     MacPoolChannel.kt (Android Keystore secret store, device name, back to the background);
     the manifest declares no screen-sharing service, overlay window, accessibility service or
     boot receiver and none of their permissions, no backup of MacPool's files, and one activity
     instance for links (singleTask). Items 1, 4, 5, 6a, 7 and the model.dart half of 8 apply
     as on desktop.

Status: the Dart edits are applied to a copy of the 1.5.5 tree and pass `flutter analyze --no-pub`
there (no new issues in the edited files); with the Rust edit (5) libs/hbb_common compiles (cargo
check, Rust 1.75, Linux host) and its library tests pass; the packer edit (9) passes `cargo check`
of libs/portable on Linux (its Windows-only code is not compiled there). The edits to
src/platform/windows.rs and src/lang/cn.rs (9) and the app itself have NOT been compiled here.
What has run in real builds is listed in client/INTEGRATION.md; item 9 has not been built or run.
Item 10 has been built into release APKs (arm64-v8a, x86_64) on Linux; not run on a device or an
emulator (client/INTEGRATION.md, part 2).
"""

from pathlib import Path

HERE = Path(__file__).resolve().parent

# The app's own version: Flutter's version (bundle / file version) and, on Windows, the version
# of the uninstall entry. Must equal kMacPoolAppVersion in client/lib/macpool/host/app_info.dart
# (checked on every run).
APP_VERSION = "2.0.0"
# Flutter build number (macOS CFBundleVersion, the 4th part of the Windows file version). Must be
# higher than the 1.5.5 builds' 73 for macOS to treat the app as newer.
APP_BUILD = "74"

# Windows install page: the agreement line (its own English text is the translation key) and the
# portal's public pages it links to.
AGREEMENT_TIP = "By installing, you accept the terms of service and the privacy policy."
PORTAL_TERMS = "https://macpool.io/terms"
PORTAL_PRIVACY = "https://macpool.io/privacy"


def apply(ctx):
    # -- 1. The overlay --
    ctx.copy_tree("client/lib/macpool", "flutter/lib/macpool")
    _check_dart_version(ctx)

    desktop = ctx.platform in ("macos", "windows")

    # -- 2. The MacPool home replaces DesktopHomePage in the main window's home tab --
    if desktop:
        _apply_desktop_home(ctx)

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
        "            // No tray icon: it would only offer the service that a controller never runs\n"
        "            // (the Windows installer starts \"--tray\" once after installing).\n"
        '            ("hide-tray", "Y"),\n'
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
    if desktop:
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
    if desktop:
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

    if ctx.platform == "windows":
        _apply_windows_installer(ctx)
    if ctx.platform == "android":
        _apply_android(ctx)


def _apply_desktop_home(ctx):
    """2 and 3: the MacPool home as the desktop main window's home tab, without upstream's tab bar
    while it is the only tab."""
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


def _check_dart_version(ctx):
    """APP_VERSION is the one place to change the app version; the overlay's Dart constant
    (sent to the portal, tested by the overlay's tests) must say the same."""
    app_info = HERE.parent / "client/lib/macpool/host/app_info.dart"
    if f"const kMacPoolAppVersion = '{APP_VERSION}';" not in app_info.read_text("utf-8"):
        raise ctx.error(
            f"client/lib/macpool/host/app_info.dart: kMacPoolAppVersion is not {APP_VERSION!r} "
            "(APP_VERSION in rebrand/rebrand_client.py); change both together"
        )


def _apply_windows_installer(ctx):
    """9. Windows: the shipped exe is the installer (client/INTEGRATION.md, section 12)."""
    # -- 9a. The packed exe always opens the install page when started without arguments --
    # Upstream does that only when the exe's name ends with "install.exe"; browsers rename
    # downloads ("... (1).exe"), which would turn the installer into a portable run without the
    # macpoolremote:// links. The installed app, a build folder and the install page's "Run
    # without install" start the inner MacPoolRemote.exe directly, never this packer.
    ctx.replace(
        "libs/portable/src/main.rs",
        '    let click_setup = args.is_empty() && arg_exe.to_lowercase().ends_with("install.exe");\n',
        "    // MacPool Remote: this packed exe is the installer whatever the browser named the\n"
        "    // download. The installed app and a build folder start the inner exe directly, never\n"
        "    // this packer; arguments such as --silent-install are passed through as before.\n"
        "    let click_setup = args.is_empty();\n",
        what="packed exe opens the install page under any file name",
    )

    # -- 9b. Install page: MacPool's terms and privacy policy; no printer option --
    page = "flutter/lib/desktop/pages/install_page.dart"
    ctx.replace(
        page,
        "    printer.value = installOptions['PRINTER'] == '1';\n",
        "    // MacPool Remote: a controller-only client installs no printer; the option stays off\n"
        "    // (and is not probed) whatever an earlier installation saved.\n",
        what="install page: printer option stays off",
    )
    ctx.replace(
        page,
        "              Option(printer, label: 'Install {$appName} Printer'),\n",
        "              // MacPool Remote: no \"Install ... Printer\" option (controller only).\n",
        what="install page: no printer option",
    )
    ctx.replace(
        page,
        "                          Text(translate('agreement_tip'))\n"
        "                              .marginOnly(bottom: em),\n"
        "                          InkWell(\n"
        "                            hoverColor: Colors.transparent,\n"
        "                            onTap: () => launchUrlString(\n"
        "                                'https://rustdesk.com/privacy.html'),\n"
        "                            child: Tooltip(\n"
        "                              message: 'https://rustdesk.com/privacy.html',\n"
        "                              child: Row(children: [\n"
        "                                Icon(Icons.launch_outlined, size: 16)\n"
        "                                    .marginOnly(right: 5),\n"
        "                                Text(\n"
        "                                  translate('End-user license agreement'),\n"
        "                                  style: const TextStyle(\n"
        "                                      decoration: TextDecoration.underline),\n"
        "                                )\n"
        "                              ]),\n"
        "                            ),\n"
        "                          ),\n",
        "                          // MacPool Remote: MacPool's terms of service and privacy policy\n"
        "                          // (public portal pages) instead of RustDesk's page. English is the\n"
        "                          // key itself; src/lang/cn.rs has the Chinese.\n"
        f"                          Text(translate('{AGREEMENT_TIP}'))\n"
        "                              .marginOnly(bottom: em),\n"
        "                          Row(children: [\n"
        "                            for (final link in const {\n"
        f"                              'Terms of service': '{PORTAL_TERMS}',\n"
        f"                              'Privacy policy': '{PORTAL_PRIVACY}',\n"
        "                            }.entries)\n"
        "                              InkWell(\n"
        "                                hoverColor: Colors.transparent,\n"
        "                                onTap: () => launchUrlString(link.value),\n"
        "                                child: Tooltip(\n"
        "                                  message: link.value,\n"
        "                                  child: Row(children: [\n"
        "                                    Icon(Icons.launch_outlined, size: 16)\n"
        "                                        .marginOnly(right: 5),\n"
        "                                    Text(\n"
        "                                      translate(link.key),\n"
        "                                      style: const TextStyle(\n"
        "                                          decoration: TextDecoration.underline),\n"
        "                                    )\n"
        "                                  ]),\n"
        "                                ),\n"
        "                              ).marginOnly(right: 2 * em),\n"
        "                          ]),\n",
        what="install page: MacPool's terms and privacy links",
    )
    ctx.insert_after(
        "src/lang/cn.rs",
        '        ("End-user license agreement", "用户协议"),\n',
        "        // MacPool Remote: the install page's agreement line and its links.\n"
        f'        ("{AGREEMENT_TIP}", "开始安装即表示接受服务条款和隐私政策。"),\n'
        '        ("Terms of service", "服务条款"),\n'
        '        ("Privacy policy", "隐私政策"),\n',
        what="Chinese for the install page's agreement line",
    )

    win = "src/platform/windows.rs"
    # -- 9c. Silent install: no printer, and no printer probe, for a controller-only client --
    ctx.replace(
        win,
        "    if !is_win_10_or_greater() {\n"
        '        return "desktopicon startmenu";\n'
        "    }\n",
        "    // MacPool Remote: a controller-only client installs no printer (and does not probe for\n"
        "    // one), whatever printer=1 or an earlier installation says.\n"
        "    if !is_win_10_or_greater() || config::is_outgoing_only() {\n"
        '        return "desktopicon startmenu";\n'
        "    }\n",
        what="silent install: no printer when outgoing only",
    )

    # -- 9d. "Apps & features" shows the app's version; crate::VERSION stays RustDesk's --
    ctx.insert_after(
        win,
        'pub const REG_NAME_INSTALL_PRINTER: &str = "PRINTER";\n',
        "// MacPool Remote: the product version written to the uninstall entry (\"Apps & features\").\n"
        "// crate::VERSION stays RustDesk's: peers see it, and BuildDate (not a version) is what\n"
        "// upstream compares with an installed copy.\n"
        f'const MACPOOL_APP_VERSION: &str = "{APP_VERSION}";\n',
        what="uninstall entry version constant",
    )
    ctx.replace(
        win,
        "        exe = exe.replace(&_path, &path);\n"
        "    }\n"
        '    let mut version_major = "0";\n'
        '    let mut version_minor = "0";\n'
        '    let mut version_build = "0";\n'
        '    let versions: Vec<&str> = crate::VERSION.split(".").collect();\n',
        "        exe = exe.replace(&_path, &path);\n"
        "    }\n"
        '    let mut version_major = "0";\n'
        '    let mut version_minor = "0";\n'
        '    let mut version_build = "0";\n'
        "    // MacPool Remote: VersionMajor/Minor/Build of the uninstall entry, from the app's version\n"
        '    let versions: Vec<&str> = MACPOOL_APP_VERSION.split(".").collect();\n',
        what="install_me: VersionMajor/Minor/Build from the app version",
    )
    ctx.replace(
        win,
        '        version = crate::VERSION.replace("-", "."),\n',
        "        // MacPool Remote: DisplayVersion and Version of the uninstall entry\n"
        "        version = MACPOOL_APP_VERSION,\n",
        what="install_me: DisplayVersion/Version from the app version",
    )

    # -- 9e. No machine-wide Ctrl+Alt+Del policy for a controller-only client --
    ctx.replace(
        win,
        "    {create_service}\n"
        "    reg add HKEY_LOCAL_MACHINE\\\\Software\\\\Microsoft\\\\Windows\\\\CurrentVersion\\\\Policies"
        "\\\\System /f /v SoftwareSASGeneration /t REG_DWORD /d 1\n"
        '    ", create_service=get_create_service(&exe))\n',
        "    {create_service}\n"
        "    {software_sas}\n"
        '    ", create_service=get_create_service(&exe),\n'
        "    // MacPool Remote: only a service that is controlled sends Ctrl+Alt+Del; a controller-only\n"
        "    // client leaves this machine-wide policy alone.\n"
        "    software_sas = if config::is_outgoing_only() {\n"
        '        ""\n'
        "    } else {\n"
        '        "reg add HKEY_LOCAL_MACHINE\\\\Software\\\\Microsoft\\\\Windows\\\\CurrentVersion\\\\Policies'
        '\\\\System /f /v SoftwareSASGeneration /t REG_DWORD /d 1"\n'
        "    })\n",
        what="after-install: no SoftwareSASGeneration when outgoing only",
    )


# --- Android -------------------------------------------------------------------------------------
ANDROID_MAIN = "flutter/android/app/src/main"
ANDROID_KT = f"{ANDROID_MAIN}/kotlin/com/carriez/flutter_hbb"
ANDROID_MANIFEST = f"{ANDROID_MAIN}/AndroidManifest.xml"

# Why each upstream component is not in the 2.0 Android app (controller only)
_REMOVED = {
    "BootReceiver": "it started the screen-sharing service on boot",
    "InputService": "the accessibility service that lets a remote controller drive this phone",
    "MainService": "screen capture and incoming connections, with their notification",
    "FloatingWindowService": "the overlay button shown while the screen is shared",
}


def _apply_android(ctx):
    """10. Android (client/INTEGRATION.md, part 2): the MacPool home is the app's home; the mobile
    session page stays upstream's and reports to it; controller only in the manifest; the secret
    store, the device name and "back to the background" on the app's method channel; no backup of
    MacPool's files; one activity instance for links."""
    # -- 10a. The app's home: the MacPool home instead of RustDesk's mobile HomePage --
    main = "flutter/lib/main.dart"
    ctx.insert_after(
        main,
        "import 'mobile/pages/home_page.dart';\n",
        "import 'macpool/host/mobile_host_home.dart';\n",
        what="main.dart imports the MacPool mobile home",
    )
    ctx.replace(
        main,
        "                  ? WebHomePage()\n"
        "                  : HomePage(),\n",
        "                  ? WebHomePage()\n"
        "                  // MacPool Remote: the MacPool home instead of RustDesk's mobile home\n"
        "                  // (connection, address book, screen sharing and settings tabs).\n"
        "                  : const MacPoolMobileHostHome(),\n",
        what="the Android app's home is the MacPool home",
    )

    # -- 10b. The mobile session page reports its end and gives the system bars back --
    page = "flutter/lib/mobile/pages/remote_page.dart"
    ctx.insert_after(
        page,
        "import '../../utils/image.dart';\n",
        "import '../../macpool/host/session_report.dart';\n",
        what="mobile remote_page.dart imports the MacPool session report",
    )
    ctx.insert_after(
        page,
        "  Future<void> dispose() async {\n"
        "    HardwareKeyboard.instance.removeHandler(_handleLocalKeyEvent);\n",
        "    // MacPool Remote: this session's page is gone; tell the MacPool home before the session\n"
        "    // is closed below (macpool/host/session_report.dart).\n"
        "    MacPoolSessionReport.closed(widget.id,\n"
        "        connected: gFFI.ffiModel.pi.isSet.isTrue);\n",
        what="mobile remote page dispose reports the session's end",
    )
    ctx.replace(
        page,
        "        overlays: SystemUiOverlay.values);\n"
        "    WakelockManager.disable(_uniqueKey);\n",
        "        overlays: SystemUiOverlay.values);\n"
        "    // MacPool Remote: the MacPool home draws edge to edge again.\n"
        "    MacPoolSessionReport.sessionPageGone();\n"
        "    WakelockManager.disable(_uniqueKey);\n",
        what="mobile remote page dispose hands the system bars back",
    )

    # -- 10c. Kotlin: MacPool's calls on the app's method channel (MacPoolChannel.kt) --
    ctx.copy_tree("client/android/kotlin", ANDROID_KT)
    ctx.insert_after(
        f"{ANDROID_KT}/MainActivity.kt",
        "            if (documentPicker.handle(call, result)) return@setMethodCallHandler\n",
        "            // MacPool Remote: secret store, device name, back to the background\n"
        "            if (MacPoolChannel.handle(this, call, result)) return@setMethodCallHandler\n",
        what="MainActivity hands MacPool's channel calls to MacPoolChannel",
    )

    # -- 10d. Manifest: controller only --
    # Permissions of the screen-sharing side (MainService, its notification and overlay window,
    # start on boot). tools:node="remove" also drops them if a library manifest declares them.
    ctx.replace(
        ANDROID_MANIFEST,
        '    <uses-permission android:name="android.permission.POST_NOTIFICATIONS" />\n'
        '    <uses-permission android:name="android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS" />\n'
        '    <uses-permission android:name="android.permission.INTERNET" />\n'
        '    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />\n'
        '    <uses-permission android:name="android.permission.FOREGROUND_SERVICE" />\n'
        '    <uses-permission android:name="android.permission.FOREGROUND_SERVICE_MEDIA_PROJECTION" />\n'
        '    <uses-permission android:name="android.permission.FOREGROUND_SERVICE_MICROPHONE" />\n'
        '    <uses-permission android:name="android.permission.FOREGROUND_SERVICE_SPECIAL_USE" />\n'
        '    <uses-permission android:name="android.permission.RECORD_AUDIO" />\n'
        '    <uses-permission android:name="android.permission.WAKE_LOCK" />\n'
        '    <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED" />\n'
        '    <uses-permission android:name="android.permission.SYSTEM_ALERT_WINDOW" />\n',
        "    <!-- MacPool Remote: controller only. Kept: network, the wake lock of a session, the\n"
        "         microphone for a voice call from the session's toolbar. Removed: what only the\n"
        "         screen-sharing side used (its foreground service and notification, the battery\n"
        "         and overlay-window permissions, start on boot). -->\n"
        '    <uses-permission android:name="android.permission.INTERNET" />\n'
        '    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />\n'
        '    <uses-permission android:name="android.permission.RECORD_AUDIO" />\n'
        '    <uses-permission android:name="android.permission.WAKE_LOCK" />\n'
        '    <uses-permission android:name="android.permission.POST_NOTIFICATIONS" tools:node="remove" />\n'
        '    <uses-permission android:name="android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS" tools:node="remove" />\n'
        '    <uses-permission android:name="android.permission.FOREGROUND_SERVICE" tools:node="remove" />\n'
        '    <uses-permission android:name="android.permission.FOREGROUND_SERVICE_MEDIA_PROJECTION" tools:node="remove" />\n'
        '    <uses-permission android:name="android.permission.FOREGROUND_SERVICE_MICROPHONE" tools:node="remove" />\n'
        '    <uses-permission android:name="android.permission.FOREGROUND_SERVICE_SPECIAL_USE" tools:node="remove" />\n'
        '    <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED" tools:node="remove" />\n'
        '    <uses-permission android:name="android.permission.SYSTEM_ALERT_WINDOW" tools:node="remove" />\n'
        "    <!-- MacPool Remote: merged in by the QR scanner library for upstream's server-config\n"
        "         scan (settings and connection page), which the 2.0 app does not show. -->\n"
        '    <uses-permission android:name="android.permission.CAMERA" tools:node="remove" />\n',
        what="manifest: controller-only permissions",
    )
    # No backup of MacPool's files (secrets in no_backup/, the cache in files/macpool/): no cloud
    # backup or adb backup at all, and the device-to-device transfer of Android 12+ (which
    # allowBackup does not stop) leaves them out.
    ctx.replace(
        ANDROID_MANIFEST,
        '        android:roundIcon="@mipmap/ic_launcher"\n'
        '        android:supportsRtl="true">\n',
        '        android:roundIcon="@mipmap/ic_launcher"\n'
        '        android:allowBackup="false"\n'
        '        android:dataExtractionRules="@xml/macpool_data_extraction_rules"\n'
        '        android:supportsRtl="true">\n',
        what="manifest: no backup, no transfer of MacPool's files",
    )
    ctx.copy_tree("client/android/res", f"{ANDROID_MAIN}/res")
    # Start on boot, the accessibility service ("input control"), the screen-sharing service and
    # its overlay button: marked tools:node="remove", which the manifest merger drops from the
    # merged manifest (the elements' own lines stay, so the platform module's edits to them still
    # find their text). Their Kotlin classes stay, unused.
    for name, opening in (
        ("BootReceiver", "        <receiver\n"),
        ("InputService", "        <service\n"),
        ("MainService", "        <service\n"),
        ("FloatingWindowService", "        <service\n"),
    ):
        ctx.replace(
            ANDROID_MANIFEST,
            f'{opening}            android:name=".{name}"\n',
            f"        <!-- MacPool Remote: controller only, not in the app ({_REMOVED[name]}). -->\n"
            f'{opening}            android:name=".{name}"\n'
            '            tools:node="remove"\n',
            what=f"manifest: no {name}",
        )
    # One instance of the activity: a macpoolremote:// link from a browser always reaches the
    # running app (onNewIntent), whatever flags the browser starts it with, instead of a second
    # instance with its own Flutter engine in the browser's task.
    ctx.replace(
        ANDROID_MANIFEST,
        '            android:launchMode="singleTop"\n',
        '            android:launchMode="singleTask"\n',
        what="manifest: single activity instance for links",
    )
