# Mounting the MacPool home in the RustDesk desktop app

How the MacPool overlay (`lib/macpool/api`, `state`, `ui`) is put into RustDesk 1.5.5's desktop
app on macOS and Windows, requirement by requirement. Android is not covered.

Paths of RustDesk files are relative to the root of a RustDesk 1.5.5 checkout. Line numbers are
approximate (1.5.5 before the rebrand); search for the function names.

Every statement carries one of these marks:

- **[read]**: read in the 1.5.5 source; not executed.
- **[analysed]**: the code exists and `flutter analyze --no-pub` passes on it inside a 1.5.5 tree
  with the rebrand applied (Flutter 3.24.5, the Windows/Android toolchain version). Not compiled
  into an app, not run.
- **[not verified]**: an expectation or a plan; needs a real build on macOS or Windows.

Nothing in this document has been run in a real build yet.

## How the changes are carried

| What | Where | How it gets into a build |
|---|---|---|
| Host glue (adapters, window glue, storage) | `client/lib/macpool/host/` | Copied with the rest of the overlay into `flutter/lib/macpool/` |
| Edits to RustDesk's own files | `rebrand/rebrand_client.py` | Applied by `rebrand.py <tree> macos` / `windows` after the platform module, like every other rebrand edit (exact-text, idempotent, `--check` reports) |

`rebrand_client.py` also copies the overlay (`ctx.copy_tree`), so a rebranded tree is complete.
Its edits, all exact-text against 1.5.5 [analysed for the Dart ones]:

1. `flutter/lib/desktop/pages/desktop_tab_page.dart`: the home tab's page is `MacPoolHostHome`
   instead of `DesktopHomePage` (and the import changes accordingly).
2. `flutter/lib/desktop/widgets/tabbar_widget.dart` (`_DesktopTabState.build`): the main window's
   tab bar is hidden while the home tab is its only tab, as upstream already does in compatible
   UI mode.
3. `flutter/lib/common.dart`: `handleUriLink()` first calls `MacPoolLinks.intercept()` (item 6).
4. `libs/hbb_common/src/config.rs`: built-in values for `HARD_SETTINGS` and `BUILTIN_SETTINGS`
   (items 3 to 5). Rust: `libs/hbb_common` compiles with it (`cargo check --offline -p hbb_common`,
   Rust 1.75, Linux host) and its library tests pass except `websocket::tests::test_check_ws`,
   which fails the same way without this edit. The RustDesk app itself was not compiled.
5. `flutter/lib/main.dart` and `flutter/lib/desktop/pages/remote_tab_page.dart`: two debug prints
   no longer print a session window's arguments, which carry the session password (item 2).
6. `flutter/pubspec.yaml`: `version: 2.0.0+74` (item 11).

The host directory is the only part of `lib/macpool` that imports RustDesk code, and only in
`host_app.dart` (through `rustdesk_bridge.dart`), `host_home.dart`, `rustdesk_bridge.dart` and
`title_bar.dart`. `test/macpool/host/boundary_test.dart` enforces that. The other host files
(`app_info.dart`, `links.dart`, `foreground.dart`, `file_stores.dart`, `connect_request.dart`,
`macos_keychain.dart`, `windows_dpapi.dart`) import only Dart, Flutter, `ffi`, `win32` and the
MacPool layers; their logic is unit-tested in `test/macpool/host/` (except the two FFI adapters,
which need their platform).

Analysis results on a copy of the 1.5.5 tree with `rebrand.py <tree> macos` applied (which now
includes the client module) [analysed]:

- `flutter analyze --no-pub lib/macpool test/macpool`: no issues.
- The edited RustDesk files (`common.dart`, `main.dart`, `desktop_tab_page.dart`,
  `remote_tab_page.dart`, `tabbar_widget.dart`): 27 issues, the same 27 as the unedited files
  (upstream's own infos and one warning).
- Whole app, `flutter analyze --no-pub lib`: 283 issues, 0 errors, 4 warnings; per file
  identical to the same tree without the client module.

Not analysed: against Flutter 3.44.9, which the macOS arm64 build uses (see "Before a build").

---

## 1. The MacPool home replaces the desktop home

**Upstream** [read]

- `flutter/lib/main.dart`: `main()` → `runMainApp(true)` for the main window; `App.build()` uses
  `DesktopTabPage` as `home` on desktop. Session windows start from the same `main()` with
  `multi_window` arguments and never build `DesktopTabPage`.
- `flutter/lib/desktop/pages/desktop_tab_page.dart`: `_DesktopTabPageState()` creates the main
  window's `DesktopTabController`, registers it with `Get.put`, and adds the home tab
  (`DesktopHomePage`, not closable). The settings icon at the end of the tab bar adds the settings
  tab (`DesktopTabPage.onAddSetting`).
- `flutter/lib/desktop/widgets/tabbar_widget.dart`: `DesktopTab` / `_DesktopTabState` is the
  window frame: tab bar with drag area and (Windows) window buttons (`WindowActionPanel`), and the
  `WindowListener` that implements close (hide the main window, `onWindowClose`), minimise,
  maximise and saving the frame.
- `flutter/lib/desktop/pages/desktop_home_page.dart`: `DesktopHomePage` is the left pane (ID,
  one-time password, help cards that ask for permissions or installation) and the right pane
  (`ConnectionPage`: ID field, peer tabs, the status bar with "Ready" and the self-hosting hint).
  Its `initState()` also sets up things the main window needs whatever the page shows: the method
  handler for calls from session windows (`rustDeskWinManager.setMethodHandler`), the listener that
  quits the app when no window is left (`registerActiveWindowListener(onActiveWindowChanged)`),
  the uni-links stream (`listenUniLinks()`), and `Get.put<RxBool>(…, tag: 'stop-service')`, which
  the settings page's general tab looks up with `Get.find`.

**Change** [analysed]

- Rebrand edit 1 mounts `MacPoolHostHome` (`host/host_home.dart`) as the home tab. `DesktopTabPage`
  and `DesktopTab` stay, so window handling is upstream's (item 7).
- `MacPoolHostHome` builds `MacPoolRemoteHome` from the process-wide `MacPoolHost`
  (`host/host_app.dart`: API client, storage, the five controllers, preferences) and does what
  `DesktopHomePage.initState()` did for the window: `MainWindowHooks` (`host/rustdesk_bridge.dart`)
  installs a copy of upstream's method handler (same methods, but it logs only method names) and
  the active-window listener, and starts the uni-links stream; `registerServiceStoppedFlag()`
  registers the `stop-service` flag (read once; no service runs).
- Not carried over on purpose: the one-second timer of `DesktopHomePage` (own ID, error text,
  service state, macOS permission watches), `buildRemoteBlock`, the help cards and the install
  card.
- Rebrand edit 2 hides upstream's tab bar while only the home tab is open. The home then draws its
  own title bar (`host/title_bar.dart`): a drag strip over the top 36 px (`topInset` of
  `MacPoolRemoteHome`), double click maximises, and on Windows upstream's `WindowActionPanel`
  (minimise, maximise, close with upstream's behaviour). On macOS the system's buttons are drawn
  by the window itself (hidden title bar style, as upstream). In compatible UI mode (Windows 7)
  the system title bar is used and the inset is 0.
- RustDesk's settings stay reachable: `onNetworkSettings` calls
  `DesktopSettingPage.switch2page(SettingsTabKey.network)`, which opens (or switches to) the
  settings tab on the network tab, exactly like upstream's own entries. While that tab is open the
  upstream tab bar is back (two tabs), and the MacPool home drops its own title bar and inset.
- Minimum window size 800 x 600 (`windowManager.setMinimumSize`).

**Risks**

- The method handler is a copy of 1.5.5's. A later upstream update must be merged by hand
  (`rustdesk_bridge.dart` says where it comes from) [read].
- Other code may rely on something else `DesktopHomePage` or `ConnectionPage` registered. Found
  and handled: `stop-service`. `ConnectionPage` registers `IDTextEditingController`, which
  `connect()` only uses if registered [read]. Anything missed shows up as a `Get.find` error when
  a RustDesk page opens [not verified].
- Look of the title bar: the overlap of macOS's buttons with the sidebar's top, and the Windows
  buttons' colours (upstream's theme) on the MacPool page [not verified].
- With the settings tab open, the upstream tab bar shows a home icon and the settings tab in
  RustDesk's style [read]; a later design step may want settings as a page instead.

**Verify in a real build**: the home appears after start; dragging, double click, the Windows
buttons, resizing (Windows `DragToResizeArea` is upstream's); settings open on the network tab and
come back to the home; a remote session window looks exactly as upstream.

## 2. Connect without a password prompt, and without RustDesk remembering it

**Upstream entry point** [read]

- `flutter/lib/common.dart`: `connect(context, id, {password, isSharedPassword, …})` and, below it,
  `connectMainDesktop(id, {…, password, isSharedPassword, …})`, which calls
  `rustDeskWinManager.newRemoteDesktop(id, password:, isSharedPassword:, forceRelay:)`
  (`flutter/lib/utils/multi_window_manager.dart`, `newSession`). The values go into the JSON
  argument of the new session window (or of `kWindowEventNewRemoteDesktop` for an existing one);
  `remote_tab_page.dart` passes them to `RemotePage`, which calls `session_add_sync`.
- `src/flutter.rs` `session_add()`: with `is_shared_password` the password is *not* the preset
  password; it goes to `LoginConfigHandler::initialize(…, shared_password, …)`.
- `src/client.rs` `handle_hash()`: the password order is: the last password of this session (kept
  in memory for reconnects), the preset password, the shared password (overrides both and sets
  `password_source = SharedAb`), the peer's stored password, the personal address book, the
  built-in default password.

**"Remember password"** [read]

- Stored per peer as `PeerConfig.password` (a salted hash, in the peer's TOML file under the
  config directory's `peers/`), written in `LoginConfigHandler::handle_peer_info()`
  (`src/client.rs`).
- `remember` starts as "a password is already stored" (`initialize`) and is set by
  `handle_login_from_ui(…, remember)`, i.e. by the "Remember password" checkbox of the password
  dialog (`_connectDialog` in `flutter/lib/common/widgets/dialog.dart`, `gFFI.login(…,
  rememberPassword)` → `session_login`).
- In `handle_peer_info()` a password whose source is the shared password is never written: the
  "remember" branch skips it (`!password_source.is_shared_ab(…)`), the other branch only writes
  personal-address-book passwords or clears. The "sync to personal address book" event is also
  skipped for shared passwords. Upstream built this for address-book peers shared by others.

**Change** [analysed]: `MacPoolHost.connect(order)` → `connectRequestFor(order)`
(`host/connect_request.dart`: only when `machineViewOf(order).canConnect` and
`order.usableAccess` has an ID and a password; spaces are removed from the ID) →
`openRemoteSession()` (`host/rustdesk_bridge.dart`) → `connectMainDesktop(id, …, password:
remotePassword, isSharedPassword: true)`. No forced relay: the built-in servers decide the route.

So the account's password is used for that login, takes precedence over anything stored, and is
never stored by RustDesk [read]. If a session window for the same ID is already open, upstream
switches to it instead of opening a second one [read].

**Risks**

- If the delivered password is wrong (the customer changed it on the Mac; the portal's document
  asks to let the customer type it then), upstream's dialog appears with its "Remember password"
  checkbox. If the customer ticks it, RustDesk stores the hash of *that* typed password for the
  peer. The account's password still wins on the next connect [read]. Hiding the checkbox would
  change the session window; not done.
- The password travels in-process in the session window's JSON arguments, as upstream's
  address-book passwords do. Two upstream debug prints wrote those arguments (`main.dart`
  "launch args", `remote_tab_page.dart` "[Remote Page] call …"); rebrand edit 5 removes the
  arguments from both [analysed]. Where `print` output of a release build goes (stdout, the
  system log) was not checked [not verified]. No Rust log line prints a password [read].
- The peer still gets a "recent sessions" entry (host name, user name of the Mac, no password),
  and the last remote ID is saved (`LocalConfig::set_remote_id`) [read].
- Reconnect after a network drop reuses the hashed password kept in memory [read], not tested
  [not verified].

**Verify in a real build**: one click opens the session without a prompt; afterwards the peer's
TOML file in the config directory has an empty `password`; a wrong password shows the dialog;
reconnect after pulling the network works.

## 3. Controller only ("outgoing only")

**How upstream decides it** [read]

- `libs/hbb_common/src/config.rs`: `is_outgoing_only()` is `HARD_SETTINGS["conn-type"] ==
  "outgoing"`; `is_incoming_only()`, `is_disable_account()`, `is_disable_ab()`,
  `is_disable_settings()`, `is_disable_installation()` read the same map; `BUILTIN_SETTINGS` holds
  the `hide-*` options read by `bind.mainGetBuildinOption`.
- The maps are empty by default and filled only by `read_custom_client()` (`src/common.rs`) from a
  `custom.txt` next to the executable (`Contents/Resources` on macOS), called from
  `load_custom_client()` (`src/core_main.rs`, `src/flutter_ffi.rs` `initialize`, `src/service.rs`).
  The file must be signed with RustDesk's key (`read_custom_client` verifies against a fixed
  public key): it comes from RustDesk's paid custom-client generator. A source build cannot make
  one.
- Dart reads the same values through FFI (`bind.isOutgoingOnly()` etc.).
- Effects of outgoing only: `RendezvousMediator::start_all()` (`src/rendezvous_mediator.rs`) runs
  the NAT test and then idles: no ID registration, no `hbbs_http` sync, no direct-access server;
  the Windows installer creates no service, no tray autostart and no import-config service
  (`src/platform/windows.rs`); the settings page has no security tab; the home page shows no
  ID/password; `--deploy` is refused.

**Change** (rebrand edit 4; `hbb_common` compiles with it, the app was not built): the two maps
start with built-in values instead of
empty, so every process (GUI, `--server`, `--service`, `--cm`) sees them from the first read,
regardless of load order:

| Map | Key | Value | Why |
|---|---|---|---|
| HARD_SETTINGS | `conn-type` | `outgoing` | controller only |
| HARD_SETTINGS | `disable-account` | `Y` | no RustDesk account (item 4) |
| HARD_SETTINGS | `disable-ab` | `Y` | no address book (item 4) |
| BUILTIN_SETTINGS | `hide-server-settings` | `Y` | no ID/relay/API server and key fields (item 4) |
| BUILTIN_SETTINGS | `hide-toolbar-switch-sides` | `Y` | the Mac must not get control of this computer |
| BUILTIN_SETTINGS | `register-device` | `N` | `get_api_server()` returns "" (item 4) |

`read_custom_client()` only inserts, so these values stay unless a file signed with RustDesk's key
overrides them [read].

Prompts: the macOS permission and "install service" cards and the Windows "install" card live in
`DesktopHomePage`, which is no longer shown (item 1) [read]. `disable-installation` is *not* set:
on Windows the URL scheme is registered only by installing (item 6), and an outgoing-only install
creates no service [read].

**Risks**: only `hbb_common` was compiled, not the app; that every reader of the maps behaves as
read is [not verified]. `register-device=N` is meant for unregistered devices; its effect
here is only that the API server is empty, but other effects in client paths were not searched
exhaustively [read, partly]. A "Switch sides" keyboard shortcut is registered by the shortcut model
independently of the toolbar option [read]; with outgoing only this side runs no server, so a
switched connection has nothing to reach [read], but this was not tried [not verified]. A session
window on macOS may still ask for Input Monitoring / Accessibility to capture keyboard shortcuts;
that is upstream's controller behaviour [not verified].

**Verify in a real build**: no ID or password anywhere; the device does not appear as online on
the ID server; no launchd agent/daemon (macOS) and no service (Windows, also after installing);
settings show no security, account or server fields; the remote toolbar has no "Switch sides".

## 4. Nothing points to RustDesk's own services

**Where they were** [read]: `ConnectionPage` (status bar "Ready" and the self-hosting hint,
peer tabs with address book, accessible devices, groups), `DesktopHomePage` ("Powered by",
help cards), the settings page's account tab (RustDesk login), the network tab's server fields,
the API server default `https://admin.rustdesk.com` (`get_api_server_()` in `src/common.rs`).

**Change**: the home is replaced (item 1) [analysed]; `disable-account`, `disable-ab`,
`hide-server-settings`, `register-device=N` (item 3) [hbb_common compiled; app not built].

**What remains on purpose** [read]: Settings → About (RustDesk's copyright, licence, website and
privacy links; the rebrand's "based on RustDesk" line), required by the licence notices. Some
error dialogs in session windows carry a link to RustDesk's documentation (e.g. X11 on Linux
peers). Not searched exhaustively: every string of the general and display tabs [not verified].

## 5. No silent fallback to RustDesk's public server

[read] The rendezvous server comes from `Config::get_rendezvous_server()` /
`get_rendezvous_servers()` (`libs/hbb_common/src/config.rs`), through
`crate::get_rendezvous_server()` (`src/common.rs`, via IPC from the server process when there is
one), in this order: the Windows exe-name licence (`get_license_from_exe_name`, only if the
executable is renamed to carry a host), the `custom-rendezvous-server` option, a production
override, the fastest measured built-in server, the server list pushed by our ID server, and
finally the built-in `RENDEZVOUS_SERVERS`, which the rebrand sets to our servers. RustDesk's
public server and key are not in the binary at all. The `@public` ID suffix
(`PUBLIC_SERVER` in `src/client.rs`) also resolves to `RENDEZVOUS_SERVERS`. The relay comes from
the ID server's answer or the `relay-server` option. When none of our servers answers, the
connection fails ("Failed to connect to rendezvous server"); there is no other candidate.

The option fields that could point elsewhere are hidden (`hide-server-settings`), and
`macpoolremote://config/…` links are refused (item 6). Remaining outside traffic: the public STUN
servers of the NAT test, as in the 1.5.5 builds. **Verify**: block our servers and check that the
connection fails without any connection attempt to `*.rustdesk.com` [not verified].

## 6. Links `macpoolremote://signed-in` and `macpoolremote://paid`

**Upstream paths** [read] — all end in `handleUriLink()` (`flutter/lib/common.dart`):

- macOS: the scheme is in `flutter/macos/Runner/Info.plist` (rebranded). The `uni_links_desktop`
  plugin receives `application:openURLs:`: a link at launch becomes the initial link
  (`initUniLinks()` → `getInitialLink()` in `runMainApp`), a link while running goes to
  `uriLinkStream` (`listenUniLinks()`, started by `DesktopHomePage.initState`, now by
  `MainWindowHooks`). Links that another process of the app forwards (e.g. `handle_url_scheme`,
  `core_main_invoke_new_connection`) arrive over the `_url` IPC (`start_ipc_url_server` in
  `src/server.rs`) as the global event `on_url_scheme_received` → `FfiModel.onUrlSchemeReceived`
  (`flutter/lib/models/model.dart`).
- Windows: `HKCR\macpoolremote` is written only when installing (`get_after_install` in
  `src/platform/windows.rs`); the portable exe registers nothing. A click starts
  `MacPoolRemote.exe "<link>"`; the runner (`flutter/windows/runner/main.cpp`) finds the running
  main window by class and title (the display name, rebranded) and sends the link with
  `DispatchToUniLinksDesktop` (WM_COPYDATA) → `uriLinkStream`. Without a running window the app
  starts with the link as argument: `handleUriLink(cmdArgs: kBootArgs)` and `getInitialLink()`
  (which reads `argv[1]`).
- Without a change, `urlLinkToCmdArgs()` reads `macpoolremote://signed-in` as
  `rustdesk://<connect-id>` and starts a session to the ID "signed-in"; at launch it would also
  keep the main window hidden (`runMainApp` hides it when a link was "handled").

**Change** [analysed]: rebrand edit 3 calls `MacPoolLinks.intercept()` (`host/links.dart`) first
in `handleUriLink()`. Every link with the app's scheme is claimed (`handleUriLink` then returns
false, so at launch the window is shown and the IPC path brings it to the front) and passed to
`MacPoolHost.handleLink`: bring the main window to the front (`windowOnTop(null)`), then
`signed-in` → `SessionController.checkNow()`; `paid` → `TrafficPurchaseController.checkNow()` for
every order whose purchase is waiting or timed out, plus `MachinesController.refresh()`. Trailing
slash, case, parameters are tolerated. **All other `macpoolremote://` links are refused** (window to
the front only): RustDesk's link actions (connect to an ID with a password in the query, file
transfer, `config/…`) would let a web page start a session to a machine of its choosing. Process
arguments that are not links (`--connect <id>` from a command line) are left to upstream. Tests:
`test/macpool/host/host_pure_test.dart`.

**Risks**: on Windows, links work only after installing (portable: nothing registered). Sign-in
and payments still complete by polling, so a link that does nothing costs only the window focus
[read]. At a cold start the handler may not be set yet; the link is then dropped, and nothing is
pending in a fresh process anyway [read]. On Windows at a cold start both paths see the link;
the handler runs twice, harmlessly [read].

**Verify in a real build**: clicking each link in a browser with the app running (window in the
background, minimised, closed to hidden), and with the app not running; on Windows after
installing; browser prompts.

## 7. Foreground state and window behaviour

**Change** [analysed]: `MacPoolHostHome` is a `WindowListener` on the main window; focus, blur,
minimise, restore and close feed `ForegroundTracker` (`host/foreground.dart`: active = visible,
not minimised, focused), which calls `MachinesController.setActive`. The initial value comes from
`windowManager.isFocused()`.

Close and minimise stay upstream's [read]: close hides the main window
(`_DesktopTabState.onWindowClose`); when no window is active any more, `onActiveWindowChanged()`
(`common.dart`) closes the session windows and quits; while a session window is open the app keeps
running and quits when the last one closes. How the hidden main window comes back (the dock icon
on macOS, starting the exe again on Windows) is upstream's and was not traced here
[not verified].

**Risks**: "inactive while a session window has the focus" is a choice (no list reads while the
customer works on a Mac; focusing the main window reads at once). Whether every platform sends
focus on show/restore as expected [not verified]. Upstream does not restore a maximised main
window for outgoing-only clients (`restoreWindowPosition`, `common.dart`) [read].

## 8. Secure storage

**Options** [read]

| Option | Protection | Cost |
|---|---|---|
| `flutter_secure_storage` (or similar plugin) | Keychain / DPAPI | Not in the local package cache: a new dependency with native code (CocoaPods, CMake), fetched on a machine with network; its versions must suit Flutter 3.24.5 (Windows) and 3.44.9 (macOS) |
| Platform APIs through `dart:ffi`, with the `ffi` and `win32` packages | macOS login keychain; Windows DPAPI | No new dependency: both packages are direct dependencies of the RustDesk app already; FFI code of our own |
| RustDesk's config store (`LocalConfig` options, TOML under the config directory) | Options are plain text; a few fields (permanent password, peer passwords) are encrypted with a key derived from the machine ID (`symmetric_crypt` in `libs/hbb_common/src/password_security.rs`), which binds them to the machine but any program of the user can derive | No new code, but does not meet the portal's "system secure storage only" |
| A Rust crate (e.g. keyring) behind new FFI functions | Keychain / Credential Manager | Changes `src/flutter_ffi.rs`, so the bridge must be regenerated; the rebrand avoids that |

**Recommendation and implementation** [analysed, not run]: the second option.

- macOS: `KeychainSecretStore` (`host/macos_keychain.dart`): generic-password items, service
  `io.macpool.remote`, account = the state layer's key, label "MacPool Remote"; `SecItemCopyMatching`,
  `SecItemUpdate` then `SecItemAdd`, `SecItemDelete` with CoreFoundation dictionaries, through
  `dart:ffi`. File-based login keychain (the data-protection keychain would need a
  keychain-access-groups entitlement and a provisioning profile). Native copies of plaintext are
  wiped after use.
- Windows: `EncryptedFileSecretStore` + `DpapiCipher` (`host/file_stores.dart`,
  `host/windows_dpapi.dart`): one file per key under `<app support>\macpool\secrets`, encrypted
  with `CryptProtectData` (user scope, fixed entropy, no UI). Same protection as the Credential
  Manager (other users and other machines cannot decrypt, programs of the same user can), without
  its 2560-byte limit per entry, which the connection details of many machines could exceed.
- Non-secret cache: `FileCacheStore` (`host/file_stores.dart`): one JSON file
  `<app support>/macpool/cache.json`, written through a temporary file and a rename.
- File permissions: on macOS (and Linux) the cache file, and the secret files and their
  directory where `EncryptedFileSecretStore` is used, are made owner-only (files 0600, the
  directory 0700) with `chmod` through `dart:ffi` (`host/owner_only.dart`). The temporary file
  is narrowed before anything is written to it, and an existing file with wider permissions is
  narrowed when it is next read or written (a real Mac had `cache.json` at 0644). Windows is
  unchanged. Tested on the Linux host (`file_stores_test.dart`); on macOS
  [not verified].
- `<app support>` is `path_provider`'s `getApplicationSupportDirectory()` (a direct dependency).

The file stores are tested with a fake cipher (`test/macpool/host/file_stores_test.dart`). The
keychain and DPAPI code compiles here but can only run on its platform.

**Risks**: FFI signatures written from the headers, checked by the analyzer but not executed
[not verified]. macOS: a differently signed build (ad hoc, local debug) is expected to get a
keychain prompt, and the calls are synchronous, so a prompt would block the UI until answered
[not verified]. Windows: `File.rename` over an existing file, and the exact `<app support>` path
(`path_provider` derives it from the exe's company and product names) [not verified]. Read
failures count as "nothing stored" in `MacPoolStorage`, so a broken keychain shows the sign-in
screen instead of crashing [read].

## 9. Session outcome ("could not connect", "disconnected in mid-session") — study only

**What the main window learns today** [read]: nothing per session. Session windows are separate
Flutter engines in the same process. They call the main window only for window-level events
(`kWindowEventShow` / `kWindowEventHide` with the window id, from `windowOnTop` and the tab
close), `kWindowConnect`, `kWindowBumpMouse` and a few others (`rustDeskWinManager.call(
WindowType.Main, …)`). `newRemoteDesktop()` returns the window id.

**Where the outcome is known** [read]: in the session window. The Rust session sends events to its
FFI stream; `FfiModel.startEventListener` → `handleMsgBox(evt, sessionId, peerId)`
(`flutter/lib/models/model.dart`) with `type`, `title`, `text`, `link`, `hasRetry`. Whether the
session had connected: `ffiModel.pi.isSet` (peer info received). Examples of `text` (all with
title "Connection Error" unless noted; untranslated keys):

- From the ID server (`src/client.rs`, punch-hole failure): "ID does not exist", "Remote desktop is
  offline", "Key mismatch", "Key overuse".
- Connection: "Failed to connect to rendezvous server", "Failed to connect via relay server: …",
  "Reset by the peer", "Timeout" (`src/client/io_loop.rs`), types `relay-hint` / `relay-hint2`.
- A close reason sent by the controlled side (`misc::CloseReason`).
- Password: type `input-password` (none known), `re-input-password` with "Wrong Password".
- Restart: type `restarting` / `restarting-show` (reconnect control, not an error).
- Upstream auto-retries "Remote desktop is offline" for about 30 s after a session was up
  (`shouldAutoRetryOnOffline`).

**Proposed** [not verified]: one more rebrand edit in `handleMsgBox` (start of the function) and
in the session close path (`closeConnection` / `FFI.close`) that sends
`rustDeskWinManager.call(WindowType.Main, 'macpool_session_event', jsonEncode({peer_id, kind:
'msgbox'|'closed', type, title, text, connected: pi.isSet}))`. The main window receives it in
`MainWindowHooks.onSessionEvent` (already the fallback of the copied handler); a small controller
maps it: not connected + error → "could not connect" with the reason category of the design
(traffic used up from the order's `rd_hub`, offline, network, other with the raw text);
connected + error or closed → "disconnected". Decide whether upstream's own dialog in the session
window stays (requirement: session window as upstream) and whether the main window comes to the
front.

## 10. Connect by device code — study only

Smallest upstream piece [read]: `connect(context, id)` (`flutter/lib/common.dart`), called without
a password: it strips spaces, handles the `/r` relay suffix and `id@server` through
`bind.mainHandleRelayId`, and opens the session window, which then asks for the password with
upstream's dialog. For the field: `IDTextEditingController` / `IDTextInputFormatter` / `formatID`
(`flutter/lib/common/formatter/id_formatter.dart`). Do not reuse `ConnectionPage`: it brings the
peer tabs, the status bar with the self-hosting hint and its `Get` registrations.

Recommendations [not verified]: accept digits and spaces only, so that `id@other-server` cannot
point a session at another ID server (item 5); put it behind a small entry on the machine list as
the design says; the password dialog's "Remember password" then stores what the customer typed
(item 2).

## 11. Version: 2.0.0 for the app, 1.5.5 for peers

**Where each is read** [read]

- RustDesk's version: `version` in the root `Cargo.toml` (1.5.5) → `hbb_common::gen_version()`
  (from `build.rs`) writes `src/version.rs` → `crate::VERSION`. Sent to peers in `LoginRequest`
  (`src/client.rs`) and `PunchHoleRequest`, used in rendezvous registration, `--version` (checked
  by upstream's CI), Windows Add/Remove Programs `DisplayVersion` and version fields
  (`src/platform/windows.rs`), `build.py` `get_version()` (artefact names), and Dart
  `bind.mainGetVersion()` (settings About). The controlled side reads the controller's version
  from the login request.
- Flutter's app version: `version:` in `flutter/pubspec.yaml` (`1.5.5+73`) → macOS
  `CFBundleShortVersionString` / `CFBundleVersion` (`Info.plist`, `$(FLUTTER_BUILD_NAME)`),
  Windows `FileVersion` / `ProductVersion` (`flutter/windows/runner/Runner.rc`), and
  `package_info_plus` (`PlatformFFI.version`, not used elsewhere in the 1.5.5 Dart code).

**Change** [analysed]: `kMacPoolAppVersion = '2.0.0'` (`host/app_info.dart`) is what the portal
and the customer see (User-Agent, sign-in request, update checks, About). The About page's
RustDesk version comes from `bind.mainGetVersion()` at run time. Rebrand edit 6 sets the Flutter
version to `2.0.0+74` (build number above the 1.5.5 builds' 73), so Finder and Windows file
properties say 2.0.0. `Cargo.toml` is not touched, so peers keep seeing 1.5.5. Tests assert the
constant and the User-Agent.

**Risks**: Windows Add/Remove Programs still shows 1.5.5 (from `crate::VERSION`) [read]; changing
it means editing `src/platform/windows.rs` (not done). Two places hold "2.0.0" (the Dart constant
and the pubspec edit in `rebrand_client.py`); keep them in step.

---

## Before a build (on a machine with network access), in order

1. Nothing new has to be fetched for this integration: the host uses only packages the RustDesk app
   already depends on directly (`ffi`, `win32`, `path`, `path_provider`, `url_launcher`,
   `window_manager`, `window_size`, `get`, `desktop_multi_window`) [read in `flutter/pubspec.yaml`].
   Optional, carried over from the overlay's README: making `crypto` a direct dependency (it is
   transitive today and compiles as is) needs `flutter pub get` and a new `pubspec.lock`, which
   `--enforce-lockfile` in the CI steps would otherwise refuse.
2. Fresh `git clone --branch 1.5.5 --recurse-submodules`, the workflow's own source edits, then
   `python3 rebrand/rebrand.py <tree> macos|windows` from this branch, then `--check` (must report
   0 pending). The overlay is copied by the rebrand.
3. The full Rust build on each platform (only `libs/hbb_common` has been compiled with the edit, on
   Linux).
4. macOS arm64 uses Flutter 3.44.9: run `flutter analyze` on `lib/macpool` and the edited files
   there; this has only been done with 3.24.5.
5. Generate the bridge as before (`src/flutter_ffi.rs` is unchanged).
6. Windows: decide between the installer (needed for links) and the portable exe.

## First-run checklist

macOS (Apple silicon, signed with the Developer ID, notarized):

1. Start: the MacPool splash, then sign-in; the main window has the MacPool title area, the system
   buttons sit over it correctly, dragging and double click work, min size 800 x 600.
2. Sign in through the browser; the "Allow" page's `macpoolremote://signed-in` brings the window up
   (also when it was closed to hidden and when the app was not running).
3. Keychain Access shows items "MacPool Remote" (service `io.macpool.remote`); quit and restart
   stays signed in; no keychain prompt for the signed build.
4. Connect to an accelerated machine: no password prompt, session window as upstream; afterwards
   the peer file under `~/Library/Preferences/com.carriez.MacPoolRemote/peers/` has no password.
5. Wrong password path: the dialog appears; reconnect after a network drop works.
6. Buy traffic, pay, `macpoolremote://paid` brings the window up and the payment is confirmed.
7. No ID/password anywhere, no launchd agent/daemon installed, no permission prompts from the main
   window; settings: network tab without server fields, no account/security tabs; no
   "Switch sides" in the remote toolbar.
8. Close the main window with and without a session open (app keeps running / quits as upstream);
   reopen from the dock.
9. The list refreshes when the window is focused again, not while a session window is in front.
10. Finder "Get Info" says 2.0.0; Settings → About shows RustDesk 1.5.5; a peer's connection log
    shows the controller version 1.5.5.
11. Block the built-in servers: connecting fails, no traffic to `*.rustdesk.com`.

Windows (x86_64):

1. Portable exe: start, sign in (the link does nothing, polling completes the sign-in), connect.
2. Installed: `HKCR\macpoolremote` exists, no service "MacPoolRemote", no tray autostart; both
   links bring the window up from a browser, with the app running and not running.
3. Title area: minimise, maximise, close (hides; quits when no session), resizing edges.
4. `%APPDATA%\MacPool\MacPool Remote\macpool\secrets\*.secret` exist and contain no readable token;
   restart stays signed in; another Windows user cannot use them.
5. Items 4 to 11 of the macOS list; file properties say 2.0.0, Add/Remove Programs says 1.5.5.
