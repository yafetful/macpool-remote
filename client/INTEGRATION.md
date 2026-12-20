# Mounting the MacPool home in the RustDesk app

How the MacPool overlay (`lib/macpool/api`, `state`, `ui`) is put into RustDesk 1.5.5's desktop
app on macOS and Windows (part 1, items 1 to 12), and into its Android app (part 2, items A1 to
A10), requirement by requirement.

Paths of RustDesk files are relative to the root of a RustDesk 1.5.5 checkout. Line numbers are
approximate (1.5.5 before the rebrand); search for the function names.

Every statement carries one of these marks:

- **[read]**: read in the 1.5.5 source; not executed.
- **[analysed]**: the code exists and `flutter analyze --no-pub` passes on it inside a 1.5.5 tree
  with the rebrand applied (Flutter 3.24.5, the Windows/Android toolchain version). Not compiled
  into an app, not run.
- **[not verified]**: an expectation or a plan; needs a real build on macOS or Windows.

When this document was first written nothing had run in a real build. Since then sign-in, the
machine list, secure storage and one-click connection have worked in real builds on macOS and
Windows (test runs outside this document; the marks in items 1 to 8 were not all updated).
Items 9 and 10 have not been run in a real build; item 12 (the Windows installer) has not been
built.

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
7. `flutter/lib/models/model.dart` (`FfiModel.handleMsgBox`) and
   `flutter/lib/desktop/pages/remote_page.dart` (`_RemotePageState.dispose`): one call each to
   `MacPoolSessionReport` (`host/session_report.dart`), which tells the main window about a
   session's errors, logins and end (item 9). Upstream's behaviour is unchanged.
8. Windows only (item 12): `libs/portable/src/main.rs` (the packed exe opens the install page
   under any file name), `flutter/lib/desktop/pages/install_page.dart` (MacPool's terms and
   privacy links, no printer option), `src/lang/cn.rs` (Chinese for the new agreement line),
   `src/platform/windows.rs` (no printer in a silent install, the uninstall entry's version,
   no `SoftwareSASGeneration` policy). Rust in the main crate: **not compiled here**.

`rebrand.py <tree> android` applies the same module: edits 3 and 4, the `main.dart` half of 5,
6, and the `model.dart` half of 7 there too (they are not desktop-specific); 1, 2, the
`remote_tab_page.dart` half of 5, the `remote_page.dart` half of 7 and 8 only for macOS and
Windows. The Android-only edits are listed in part 2.

The host directory is the only part of `lib/macpool` that imports RustDesk code, and only in
`host_app.dart` (through `rustdesk_bridge.dart`), `host_home.dart`, `rustdesk_bridge.dart`,
`session_report.dart` (runs in the session windows) and `title_bar.dart`.
`test/macpool/host/boundary_test.dart` enforces that. The other host files
(`app_info.dart`, `links.dart`, `foreground.dart`, `file_stores.dart`, `connect_request.dart`,
`session_events.dart`, `macos_keychain.dart`, `windows_dpapi.dart`) import only Dart, Flutter,
`ffi`, `win32` and the
MacPool layers; their logic is unit-tested in `test/macpool/host/` (except the two FFI adapters,
which need their platform).

Analysis results on fresh copies of the 1.5.5 tree (`git archive 1.5.5` plus the `hbb_common`
submodule at its 1.5.5 commit) with `rebrand.py <tree> macos` and `rebrand.py <tree> windows`
applied (`--check` afterwards: 0 pending, 126 in place for macOS, 151 for Windows, at the time;
136 and 161 with the phone layout and the Android host files of part 2; a second
apply changes nothing), compared with an unedited 1.5.5 copy [analysed]:

- `flutter analyze --no-pub lib/macpool`: no issues (both trees); the overlay's own tests and
  analysis (`client/tool/run_tests.sh`) also pass.
- The edited RustDesk files (`common.dart`, `main.dart`, `desktop_tab_page.dart`,
  `remote_tab_page.dart`, `tabbar_widget.dart`, `models/model.dart`, `remote_page.dart`,
  `install_page.dart`): 40 issues, the same 40 (by file, message and rule) as in the unedited
  files (upstream's own infos and one warning), on both trees.
- Rust that can be checked on Linux: `libs/hbb_common` (`cargo check --offline -p hbb_common`)
  and the packer `libs/portable` (`cargo check --offline`; its Windows-only code is not compiled
  there; the edit adds two "unused `arg_exe`" warnings that exist only on non-Windows targets).
- Whole app, `flutter analyze --no-pub lib` (macOS tree): 283 issues, 0 errors, 4 warnings; per
  file identical to unedited 1.5.5.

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
| BUILTIN_SETTINGS | `hide-tray` | `Y` | no tray icon: it only offers "Stop service"; the Windows installer starts `--tray` once after installing (item 12). Read only in `src/tray.rs`; `hbb_common` compiles with it |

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

## 9. Session outcome ("could not connect", "the session ended")

**What the main window learned before** [read]: nothing per session. Session windows are separate
Flutter engines in the same process. They call the main window only for window-level events
(`kWindowEventShow` / `kWindowEventHide` with the window id, from `windowOnTop` and the tab
close), `kWindowConnect`, `kWindowBumpMouse` and a few others (`rustDeskWinManager.call(
WindowType.Main, …)`).

**Where the outcome is known** [read]: in the session window. The Rust session sends events to its
FFI stream; `FfiModel.startEventListener` → `handleMsgBox(evt, sessionId, peerId)`
(`flutter/lib/models/model.dart`) with `type`, `title`, `text`, `link`, `hasRetry`. Texts (all
untranslated keys):

- From the ID server (`src/client.rs`, punch-hole failure): "ID does not exist", "Remote desktop is
  offline", "Key mismatch", "Key overuse".
- Connection: "Failed to connect to rendezvous server", "Failed to connect via relay server: …",
  "Reset by the peer", "Timeout" (`src/client/io_loop.rs`, after 30 s without data), types
  `relay-hint` / `relay-hint2` (`on_establish_connection_error`).
- A close reason sent by the controlled side (`misc::CloseReason`), as "Connection Error".
- Login: `re-input-password` (title "Wrong Password", text "Do you want to enter again?", from
  `handle_login_error`), `input-password` (no password given), other login errors as type `error`
  with title "Login Error".
- A successful login: type `success`, "Connected, waiting for image..."
  (`src/ui_session_interface.rs`, also replayed by `handleCachedPeerData` when a tab moves).
- Restart: type `restarting` / `restarting-show` (reconnect control, not an error).
- `check_if_retry` (`src/client.rs`) sets `hasRetry` for most "Connection Error" texts except
  offline / not exist / failed / mismatch …; upstream then reconnects on a doubling timer behind its
  dialog, and auto-retries "Remote desktop is offline" for about 30 s after a session was up
  (`shouldAutoRetryOnOffline`).

### Implemented

**Hooks in upstream code** (rebrand edit 8, `rebrand_client.py`) [analysed]. Both call
`MacPoolSessionReport` (`host/session_report.dart`), which does nothing outside remote-desktop
session windows (`desktopType != DesktopType.remote`) and sends fire-and-forget
`rustDeskWinManager.call(WindowType.Main, 'macpool_session_event', <JSON>)`:

1. `FfiModel.handleMsgBox` (`flutter/lib/models/model.dart`), right after it reads `type`, `title`,
   `text`, `link`, before any of upstream's branches:

   ```dart
       final title = evt['title'];
       final text = evt['text'];
       final link = evt['link'];
       // MacPool Remote: …
       MacPoolSessionReport.msgbox(peerId, type, title, text,
           connected: _pi.isSet.isTrue);
   ```

   Why here: every message box of a session passes through this one function, both those that
   come from the Rust core (`startEventListener`, `name == 'msgbox'`) and the replay after a tab
   move; it has the peer id, and `_pi.isSet` says whether the peer's information had arrived
   (the session was connected). What is reported is decided in `host/session_events.dart`
   (`sessionReportForMsgbox`): `success` → "connected"; `re-input-password`, `relay-hint`,
   `relay-hint2`, and `error` with the title "Connection Error" or "Login Error" → "error" with
   type, title, text. Everything else (password or 2FA prompts, restarts, waiting for the remote
   side, privacy mode, elevation, file transfer messages) is not reported: the session goes on.
2. `_RemotePageState.dispose` (`flutter/lib/desktop/pages/remote_page.dart`), right after upstream
   decides whether the session is really closed:

   ```dart
     Future<void> dispose() async {
       final closeSession = closeSessionOnDispose.remove(widget.id) ?? true;
       // MacPool Remote: …
       if (closeSession) {
         MacPoolSessionReport.closed(widget.id,
             connected: _ffi.ffiModel.pi.isSet.isTrue);
       }
   ```

   Why here: every way a remote-desktop tab goes away ends in this dispose: the toolbar's close,
   the tab's close button and menu, the window's close button (`handleWindowCloseButton` →
   `tabController.clear()`), upstream's own `closeConnection()` (the OK of an error dialog, the
   "Connecting..." cancel), and closing all sub-windows when the app quits. `closeSessionOnDispose`
   is upstream's flag for "the tab only moved to another window"
   (`kWindowEventGetCachedSessionData`); that case is not a close and is not reported.

The two Dart files analyse with the same issues as unedited 1.5.5 (see "How the changes are
carried").

**Main window** [analysed]: `MainWindowHooks` passes unknown methods to
`MacPoolHost.handleSessionCall`, which decodes the call (`decodeSessionEvent`) and hands it to
`SessionOutcomeController` (`state/session_outcome_controller.dart`). `MacPoolHost.connect(order)`
and `connectByCode` tell the controller first which peer id belongs to which order
(`sessionStarted`); reports for any other peer are ignored.

**Rules of the controller** [analysed; unit-tested with `fake_async` in
`test/macpool/state/session_outcome_controller_test.dart`]:

1. The first error of a session (since it last connected) starts finding the reason at once, for a
   machine: `MachinesController.readOrder` (`GET /api/orders/{id}`, the list shows the order as
   read).
   - Traffic used up (`machineViewOf` = `trafficExhausted`: `rd_hub.traffic.exhausted`, or
     `total_bytes` 0) → "traffic used up".
   - Any other status than `canConnect` (on hold, moving, reconfiguring/reinstalling, ended or
     grace over → history, acceleration off, switching, no acceleration, no access) → "the order
     no longer allows connecting", with the detail page's own note text for that status.
   - 404 `no_such_order` → "no longer in your account"; other failures → "the reason could not be
     checked" (the cached entry still allows "Try again").
   - Still `canConnect`, and this client switched acceleration on and it settled less than
     `kRelayRegistrationDelay` (3 minutes) before the failure
     (`MachinesController.accelerationSettledOnAt`, kept until sign-out, also after the progress
     note is dismissed) → "the Mac may need another 1 to 3 minutes to register", no second read.
   - Otherwise the order is read again after `kExhaustedRecheckDelay` (1 minute); exhausted or
     blocked as above, a failure → "could not be checked", still `canConnect` → RustDesk's own
     reason.
   - `re-input-password` needs no reading → "wrong password" (document section 7.2, item 4: only
     the customer can have changed it on the Mac).
   - A device-code session has no order → RustDesk's own reason at once.
2. "connected" (RustDesk reconnected on its own, or the customer typed the right password into
   upstream's box) forgets the error and stops the reading.
3. Nothing is shown until the session's tab is closed, and only if an error is pending then. The
   outcome is shown once; a second close report changes nothing; connecting the same machine again
   hides it; sign-out clears everything.
4. "Could not connect" when the session never connected, "The session ended" when it had
   (a "connected" report, or `connected` in the error or close report).

RustDesk's texts map to short sentences (`upstreamFailureOf`): offline, ID not found, MacPool's
servers unreachable ("rendezvous"/"relay"), timeout, wrong password, refused/reset, other (shown
as RustDesk wrote it). The raw text is shown under "Message from RustDesk" with a copy button for
support.

**Decision: RustDesk's own dialog stays** [read]. The session window is not changed at all; the
hooks only report. Upstream's dialog (with its retry countdown where `hasRetry`) remains the place
where the customer can retry or type a password. The MacPool screen appears in the main window
only after the customer closed that dialog or the session window, so it never sits in front of a
session that is still retrying (product rule 4), and nothing reconnects behind it. The cost: two
dialogs in sequence (upstream's terse one, then ours with the reason).

**Decision: customer close vs. unexpected end** [read]: there is no signal that says "the customer
closed it"; all closes end in the same dispose. The conservative rule above is used: the screen is
shown only when an error was reported and not followed by a successful login. Consequences: a
customer closing a working session sees nothing; a customer closing the window while an error is
shown sees the screen once (it did end because of the error); a session that ends without any
message box (e.g. upstream's `close_connection` event, used for non-default connection types in
`src/flutter.rs`) shows nothing.

**Main window to the front** [analysed]: when a close report makes an outcome visible,
`mainWindowToFrontForSession()` (`rustdesk_bridge.dart`) first calls
`rustDeskWinManager.registerActiveWindow(kWindowMainId)` synchronously (it adds the window before
its first `await`), then `windowOnTop(null)`. Reason [read]: the closing session window sends
`kWindowEventHide` after our report on the same channel (`_DesktopTabState.onWindowClose`); if the
main window was closed to hidden and not registered as active by then, `onActiveWindowChanged()`
would quit the app. That the order of the two calls holds in practice is [not verified].

**UI** [analysed; widget tests in `test/macpool/ui/session_outcome_test.dart`, screenshots
`b4-*`, `b11-*`]: `MacPoolRemoteHome(outcomes:)` opens the machine's detail page (list below it)
from whatever section was shown and draws `SessionOutcomePanel` over the window (a veil and a
card, as the designs' dialogs). Per reason:

| Reason | Text | Actions |
|---|---|---|
| checking | spinner, "Checking the reason with MacPool…", RustDesk's reason | Close |
| traffic used up | used up / no traffic yet; buy hint or "can't be bought now", UU not affected by the switch | Buy traffic (when `offerFor().canBuy`), Use UU Remote (when `otherTools` ≠ none; closes and scrolls to the detail page's block), "Turn off acceleration and use another tool" (the existing confirmation, `offExhausted` variant), Contact support when nothing can be bought |
| registering | "may need another 1 to 3 minutes … wait and try again" | Close, Retry |
| order blocked | the detail page's note for the status | View details (closes) |
| order gone | "no longer in your list" | Back to my machines |
| could not be checked | "MacPool can't be reached … try again with the saved details", RustDesk's reason and message | Close, Retry |
| wrong password | "The Mac did not accept the remote password from your account … only when RustDesk's password was changed on the Mac … MacPool cannot know it"; "a password box appears, type the password you set" | Close, Connect again |
| RustDesk's reason | short sentence, "try again; if it keeps failing contact support", message | Contact support (`PortalLinks.open('/help')`), Close, Retry |

The wrong-password screen never mentions the portal, support or resetting (a test checks the texts
in both languages). "Retry" calls the host's `connect(order)`, which still requires `canConnect`.

**Risks / not verified**: everything about the real session windows: that the hooks run as read
(including on Windows when the window is closed from the taskbar), that `invokeMethod` from a
closing window is delivered before its engine goes away, the ordering with `kWindowEventHide`, and
which texts real failures produce (in particular when the relay cuts a session for traffic: expected
"Reset by the peer" or "Timeout" followed by relay connection failures) [not verified].

## 10. Connect by device code

**Upstream pieces** [read]: `connect(context, id)` (`flutter/lib/common.dart`), called without a
password: it strips spaces, handles the `/r` relay suffix and `id@server` through
`bind.mainHandleRelayId`, and in the main window calls `connectMainDesktop`, which opens the session
window; the session then asks for the password with upstream's dialog (`input-password`).
`IDTextInputFormatter` / `formatID` (`flutter/lib/common/formatter/id_formatter.dart`) group the
digits by three. `ConnectionPage` is not reused (peer tabs, status bar, `Get` registrations).

**Implemented** [analysed]:

- Entry: a quiet "Connect with a device code" link under the machine list (design B9's place),
  shown when the list is ready or failed (`MachineListPage.onConnectByCode`).
- Dialog (`ui/device_code.dart`): one field with upstream's `IDTextInputFormatter` (passed in by
  `host_home.dart`; the UI layer cannot import RustDesk), Cancel / Connect. The design's recent
  devices, file transfer and in-app password box are not built: the password is asked by
  upstream's box in the session window.
- Accepted input (`state/device_code.dart`, `checkDeviceCode`): digits and whitespace only, 6 to 10
  digits after removing spaces. Digit-only RustDesk IDs are automatic ones [read in
  `libs/hbb_common/src/config.rs`: MAC-derived, 29 bits, at most 9 digits; changed or mobile IDs
  are random 10-digit numbers; chosen IDs must start with a letter]. Anything with `@`, `/r`,
  letters or dots is refused with "A device code has digits only", so a typed value cannot point
  the session at another ID server or force a route (item 5).
- Start: `MacPoolHost.connectByCode` checks again, tells the outcome controller (no order), and
  calls `openDeviceCodeSession(context, id)` → upstream's `connect(context, id)`. No forced relay:
  the same built-in servers as every session.
- Failures: the generic part of item 9 (RustDesk's reason; for "ID does not exist" / "offline" also
  "check the code and make sure that device uses MacPool's route"); Retry connects the same code
  again. A rejected password there is "The password was not accepted".

**Risks** [read]: if the customer ticks "Remember password" in upstream's dialog, RustDesk stores
the hash of that password for the peer, as in item 2. Whether 6 digits is ever too strict for a
real MAC-derived ID (about 2 in 10 000 are shorter) [not verified].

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
constant and the User-Agent. Windows "Apps & features" shows 2.0.0 too (item 12; not compiled).

**One source**: `APP_VERSION` in `rebrand/rebrand_client.py` feeds the pubspec edit and the
uninstall entry's version on Windows. The Dart constant cannot be generated (the overlay's tests
read it), so the rebrand stops with an error when `kMacPoolAppVersion` differs from
`APP_VERSION`: change both together.

## 12. Windows: the shipped exe is the installer

Windows ships as an installed app, because the `macpoolremote://` scheme is registered only by
installing (item 6). The exe we ship is upstream's packed portable exe; these changes make it
behave as the installer. Everything in this item is from reading the 1.5.5 source; none of it
has been compiled for Windows or run.

### How the packed exe starts the app [read]

- The packer (`libs/portable`, `generate.py`) wraps the Release folder. Its `main()`
  (`libs/portable/src/main.rs`) extracts it to `%LOCALAPPDATA%\macpoolremote\` (`setup`,
  `app_dir_name`: named after the inner exe), rewriting the folder when the packer's timestamp
  differs or when `clear` is set; it then starts `%LOCALAPPDATA%\macpoolremote\MacPoolRemote.exe`
  (`execute`) with its own arguments, or with `--install` / `--quick_support` if it chose one,
  and the environment variable `RUSTDESK_APPNAME` = its own file name; then it exits.
- What each process sees as `arg_exe` (`argv[0]`):

  | Started as | Process that decides | `arg_exe` | Arguments |
  |---|---|---|---|
  | The downloaded exe, any name | packer `main()` | the downloaded file, e.g. `…\MacPoolRemote-2.0.0-x86_64 (1).exe` | none on a double click |
  | … which then starts the inner exe | `core_main()` (`src/core_main.rs`) | `%LOCALAPPDATA%\macpoolremote\MacPoolRemote.exe` | what the packer passed |
  | The installed app (shortcut, link handler) | `core_main()` | `<install folder>\MacPoolRemote.exe` | none, or the link |
  | The unpacked Release folder (test runs) | `core_main()` | `…\Release\MacPoolRemote.exe` | none |

- Upstream's rule lives in two places. The packer: `click_setup = args.is_empty() &&
  arg_exe.ends_with("install.exe")` → `--install` on the inner exe's command line and a clean
  re-extraction. `core_main`: `is_setup(&arg_exe)` (`src/common.rs`) → `--install` in the
  arguments handed to Flutter; it only matters when the inner exe itself is named `…install.exe`,
  which never happens here (it is always `MacPoolRemote.exe`).
- The runner (`flutter/windows/runner/main.cpp`) hands its command line plus Rust's list to Dart;
  `main.dart` runs `runInstallPage()` when the arguments contain `--install`. `--install` is on
  the runner's allow-list for a second instance, so the page opens even while the app runs; any
  other start without arguments only brings the running window forward.

### The rule (rebrand edit 9a, packer only)

**Started without arguments, the packed exe opens the install page, whatever its file name**
(`let click_setup = args.is_empty();`). The installed app and a Release folder never go through
the packer, so they start the app as before; with arguments (`--silent-install`,
`--silent-install printer=0 debug`, …) the packer passes them through as before. The packer is
the right place: it is the only process that knows it was the download, and `--install` on the
command line is what the runner's allow-list and Dart read. Set in `core_main` instead, the flag
would reach only Rust's list for Flutter, and with the app already running the runner would just
bring the old window forward.

Edge cases [read; not verified]:

1. "Run without install" stays: upstream shows that button on this page (`Offstage(offstage:
   bind.installShowRunWithoutInstall())`, and that function is false when the page was opened
   with `--install`). It starts the inner exe with `--noinstall`: the portable app, without
   links. Needed by customers without administrator rights. Every later start of the downloaded
   exe shows the install page again.
2. Started again after installing: the install page again (reinstall), not the app; the
   customer opens the installed app from its shortcuts or a link.
3. An older 2.0 installed: an upgrade. The page shows the saved folder (`InstallLocation`) and
   shortcut choices. `install_me` (`src/platform/windows.rs`) first runs the uninstall script
   (`get_uninstall(false, false)`): it kills every `MacPoolRemote.exe` but itself (an open main
   window and its sessions close), deletes the scheme keys, firewall rules, uninstall entry,
   install folder and shortcuts, then installs. User data stays (see the table).
4. A 1.5.5 test build installed (same folder `C:\Program Files\MacPoolRemote`, same uninstall
   entry `MacPoolRemote`, same scheme): the same upgrade. The uninstall script also stops and
   deletes its `MacPoolRemote` service (`service_control_command("remove", …)` falls back to
   `sc stop` / `sc delete` because the running exe is not the installed one) and deletes the
   `MacPoolRemote Tray.lnk` startup shortcut; the install's `--uninstall-remote-printer` removes a
   "MacPoolRemote Printer" and its port if one was installed (the shared driver stays, decision 5
   in `rebrand_windows.py`). Left over from 1.5.5: `SoftwareSASGeneration` = 1 (no installer ever
   removes it), the service's config under `C:\Windows\ServiceProfiles\LocalService\AppData\Roaming\MacPoolRemote`,
   and the 1.5.5 ID and password in `%APPDATA%\MacPoolRemote\config` (unused by a controller).
5. A portable copy ("Run without install") still running from `%LOCALAPPDATA%\macpoolremote`
   when the downloaded exe is started: the clean re-extraction cannot replace files in use, as
   with upstream's `…install.exe` [not verified what the customer sees].
6. Quick-support file names (`-qs-`) no longer mean anything to the packed exe (nothing to
   support on a controller).
7. Installing needs administrator rights (UAC prompt for the elevated script), as upstream.

### Install page (rebrand edit 9b) [analysed]

- Agreement: "By installing, you accept the terms of service and the privacy policy.", then two
  links in upstream's link style, "Terms of service" → `https://macpool.io/terms` and "Privacy
  policy" → `https://macpool.io/privacy` (the portal's public pages, constants in
  `rebrand_client.py`). The Chinese texts go into `src/lang/cn.rs` and use the overlay's own words
  for "terms of service" and "privacy policy".
- Key or text: upstream's `agreement_tip` ("…you accept the license agreement.") and the link
  label "End-user license agreement" are translated into about 40 languages through `translate()`
  → `src/lang/*.rs`. New keys are cleaner than new text: the English sentence is its own key (no
  entry needed in `en.rs`), `cn.rs` gets the Chinese, and every other language falls back to
  English (`translate_locale`: language table, then the English table, then the key) instead of
  showing a "license agreement" sentence next to links to terms and a privacy policy. zh-TW and
  zh-HK locales use upstream's `tw.rs` and therefore see the English line. The sentence is short
  on purpose: the column it sits in has no width limit (upstream layout), so a long line would
  overflow rather than wrap.
- Printer: the "Install … Printer" row is gone and `printer` is no longer read from the saved
  `PRINTER` value, so it stays false: the page never probes (`is-printer-installed`) and never
  passes `printer` to `install_me`. A silent install never installs or probes one either (edit
  9c, `get_silent_install_options`), whatever `printer=1` or a saved value says.
- `--uninstall-remote-printer` stays: with the printer off, `install_me` runs it on Windows 10 and
  later, and uninstall runs it too. It is the only thing that removes a printer a 1.5.5 test
  build may have added; where there is none it fails quietly (`allow_err`). It installs nothing
  and, after decision 5, never removes the shared driver.
- Layout and styling are upstream's otherwise.

### Versions in the registry (rebrand edit 9d)

| Value (uninstall entry, `HKLM\…\Uninstall\MacPoolRemote`) | Written by | Now | Why |
|---|---|---|---|
| `DisplayVersion` | `install_me` | 2.0.0 | shown by "Apps & features" |
| `Version` (string) | `install_me` | 2.0.0 | product metadata; nothing in the 1.5.5 source reads it |
| `VersionMajor` / `VersionMinor` / `VersionBuild` (DWORD) | `install_me` | 2 / 0 / 0 | product metadata for inventory tools; nothing in the source reads them |
| `BuildDate` | `install_me` | unchanged | read by upstream: `is_installed_lower_version()` compares it with `BUILD_DATE` |
| `DisplayName` / `Publisher` | `install_me` | MacPool Remote / MacPool | `rebrand_windows.py` |
| `WindowsInstaller` = 0 | `install_me` | unchanged | not a version: marks an EXE install for the MSI checks |
| The same values, plus the MSI entry's `DisplayVersion` | `update_me` | unchanged (1.5.5) | unreachable: the update check is disabled and `--update` runs only after a verified custom-client update. Change these too if updates are ever enabled |

`crate::VERSION` stays 1.5.5. The value comes from `MACPOOL_APP_VERSION` in `windows.rs`, which
the rebrand writes from `APP_VERSION` (item 11). The exe's file version is 2.0.0 (edit 6); the
downloaded installer's own file version still comes from `libs/portable/Cargo.toml` (1.5.5).

### What installing does on a customer's PC (2.0, controller only)

Every line read in source (`install_me`, `get_after_install`, `get_uninstall`,
`get_before_uninstall`, `run_after_run_cmds` in `src/platform/windows.rs`, the packer), not
observed on a PC. The install commands run as one elevated script (`run_cmds`).

| What | Details | Removed by uninstall |
|---|---|---|
| Install folder | default `%ProgramFiles%\MacPoolRemote` (a chosen folder is kept on upgrade): copy of the extracted Release folder (`MacPoolRemote.exe`, `librustdesk.dll`, Flutter DLLs, `data\`), `RuntimeBroker_macpoolremote.exe` (copy of the system's RuntimeBroker, for privacy mode), `Uninstall MacPoolRemote.lnk` | yes |
| Extraction folder | `%LOCALAPPDATA%\macpoolremote\` (written by the packer, also for "Run without install") | no |
| Installer script | a self-deleting script and staged shortcuts in a protected temporary folder | deleted by itself |
| User data (written by the app, not the installer) | `%APPDATA%\MacPoolRemote\` (RustDesk config, peers, logs); `%APPDATA%\MacPool\MacPool Remote\` (DPAPI-encrypted sign-in, `cache.json`) | no |
| Shortcuts | Start menu folder `%ProgramData%\Microsoft\Windows\Start Menu\Programs\MacPoolRemote\` (`MacPoolRemote.lnk`, `Uninstall MacPoolRemote.lnk`) if chosen; `%PUBLIC%\Desktop\MacPoolRemote.lnk` if chosen | yes |
| Uninstall entry | `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\MacPoolRemote`: the values above plus `DisplayIcon`, `InstallLocation`, `UninstallString` (`"…\MacPoolRemote.exe" --uninstall`), `EstimatedSize` | yes |
| URL scheme | `HKCR\macpoolremote` ("URL Protocol"; open command `"…\MacPoolRemote.exe" "%1"`) | yes |
| File association | `HKCR\.macpoolremote`: the install choices (`DESKTOPSHORTCUTS`, `STARTMENUSHORTCUTS`, `PRINTER` = 0, `FIREWALLRULES`), `DefaultIcon`, open command `"…" --play "%1"` | yes |
| Registry cleanup | deletes `HKCU\Software\Classes\<exe path>` (upstream's cleanup of an old registration) | n/a |
| Firewall | two rules "MacPoolRemote Service" (inbound and outbound, allow, program = the installed exe), unless `FIREWALLRULES=0` was given or saved | yes |
| Services | none (`get_create_service`, `get_import_config` return nothing for outgoing only); a 1.5.5 service is stopped and deleted | n/a |
| Startup entries | none (no tray shortcut for outgoing only); a leftover `MacPoolRemote Tray.lnk` is deleted | yes |
| Processes after installing | the installed app after 2 s (not with `--silent-install`); `MacPoolRemote.exe --tray`, which exits at once with `hide-tray` (item 3) | n/a |
| Scheduled tasks | none | n/a |
| Printer | none installed; a "MacPoolRemote Printer" and its port are removed if present; the shared driver is never touched | (same call) |
| Drivers, certificates | none (virtual display drivers are installed only on demand, on a controlled side) | n/a |
| Policy | `HKLM\…\Policies\System\SoftwareSASGeneration` = 1: written by upstream's installer; **not** for outgoing only (edit 9e) | upstream never removes it |

Removed through the rebrand because a controller-only client should not install them: the tray
icon (`hide-tray`), the printer (option and silent default) and the `SoftwareSASGeneration`
policy (only a controlled side's service sends Ctrl+Alt+Del; upstream's `send_sas` also sets
it temporarily when needed).

**Left for a decision**

1. Firewall rules: named "… Service" although no service exists, but they are per program and
   cover the app itself: the controller binds UDP sockets on all interfaces for the NAT test and
   hole punching (`src/common.rs`). Without the inbound rule Windows may ask "allow access" or
   direct connections may succeed less often; this cannot be checked here, so they stay. The
   installer already accepts `FIREWALLRULES=0` for none.
2. The `.macpoolremote` file association (`--play`): opening such a file with the app running
   becomes `macpoolremote://play/…`, which the links handler refuses; with the app not running,
   `--play <path>` reaches upstream's `handleUriLink(cmdArgs:)`, which starts a session to that
   name (upstream's password box). The key must stay (it carries the install choices); its open
   command could be dropped. Not done.
3. Uninstall leaves the user data, the extraction folder and the 1.5.5 leftovers listed above
   (upstream behaviour). The sign-in file is DPAPI-encrypted for that Windows user.
4. The downloaded installer still says 1.5.5 in its own file version (and in the name the
   workflow gives it).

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
6. Windows: ship the packed exe as the installer (decided; item 12). The workflow's packer step
   stays as it is; the file name the workflow gives it no longer matters.

## Results of the first real builds (2026-12-20)

Test builds of this branch (macOS arm64 with an ad hoc signature, run from the build folder;
Windows x86_64 run from the runner's Release folder, not installed), pointed at a test portal with
simulated machines plus one order that carries a real Mac's connection details. Three builds were
made that day; the session-outcome screens and the device-code entry (sections 9 and 10) are in the
last one and have **not** been exercised yet.

Verified on macOS:

1. Builds with the workflow's Flutter 3.44.9; `rebrand.py --check` reports nothing pending;
   `flutter analyze` of `lib/macpool` there: no errors. The app starts, shows sign-in; the title
   area and system buttons were reported as correct by a person at the screen.
2. Sign-in through the browser completes; the window comes back after "Allow"; the machine list
   shows the portal's orders.
3. Keychain: two generic-password items with service `io.macpool.remote` (token, machine access)
   exist after sign-in; the non-secret cache file contains the orders without any access data and
   no token; after the fix in this branch the cache file is created `0600`.
4. One-click connection to the real Mac through the relay, twice: no password prompt. A fresh peer
   record written by that session has an empty `password`. (A record left by an older 1.5.5 build
   in which "remember password" had been ticked keeps its saved password; 2.0 does not clear it.)
5. Controller only: the log shows the NAT test and no registration with the ID server.
6. Token invalidated on the portal while the app was running: the app returned to sign-in and
   removed both keychain items and the cached list.
7. An ad hoc signed rebuild is a different code identity: reading the items of the previous build
   makes macOS ask for the login keychain password. Expected for unsigned test builds; it must be
   checked that a Developer ID signed build can read the items of the previous signed build
   without a prompt (checklist item 3).

Verified on Windows:

1. Builds; the runner's file version is 2.0.0+74; the packed exe still carries 1.5.5 in its name
   and outer file version (the packer takes Cargo's version).
2. Starts, shows sign-in; sign-in through the browser completes by polling; the machine list
   renders (seen by a person at the screen).
3. `%APPDATA%\MacPool\MacPool Remote\macpool\secrets\` holds two `.secret` files that are not
   readable text; `cache.json` holds no access data and no token.

Not verified in a real build so far: everything in sections 9 and 10; links on an installed Windows
build; connecting and the peer record on Windows; staying signed in across a restart (macOS: the
restart happened with a rebuilt binary, see item 7; Windows: not observed); buying traffic;
closing/reopening the main window; a signed and notarized macOS build.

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

Windows (x86_64), with the packed exe the workflow produces (item 12). Before installing, note
`reg query HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System /v SoftwareSASGeneration`.

1. Fresh install from a renamed download, on a PC that never had MacPool Remote: rename the exe as
   a browser does (`MacPoolRemote-2.0.0-x86_64 (1).exe`) and double-click it. Expected: the
   extraction splash, then the install page (not the app): start menu and desktop options, **no**
   printer option, the agreement line in English (Chinese on a Chinese system), "Terms of
   service" and "Privacy policy" opening `https://macpool.io/terms` and `/privacy` in the
   browser, "Run without install". Accept: UAC prompt, then the installed app opens; no tray icon
   appears.
2. Compare the PC with the table in item 12: install folder and shortcuts;
   `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\MacPoolRemote`;
   `HKCR\macpoolremote`; `HKCR\.macpoolremote` with `PRINTER` = 0; two firewall rules
   (`netsh advfirewall firewall show rule name="MacPoolRemote Service"`); `sc query MacPoolRemote`
   finds nothing; no `MacPoolRemote Tray.lnk` in the common Startup folder;
   `schtasks /query | findstr /i macpool` is empty; no "MacPoolRemote Printer" under Printers;
   `SoftwareSASGeneration` as before installing. Report anything the table does not list.
3. "Apps & features" and Control Panel → Programs and Features: "MacPool Remote", publisher
   MacPool, version **2.0.0**; the uninstall key shows `DisplayVersion` and `Version` 2.0.0,
   `VersionMajor` 2, `VersionMinor` 0, `VersionBuild` 0. The installed exe's file properties
   say 2.0.0; Settings → About shows RustDesk 1.5.5; a peer's connection log shows the controller
   version 1.5.5.
4. Links from a browser, with the app running (window in front, behind, minimised, closed to
   hidden) and with it not running: `macpoolremote://signed-in` and `macpoolremote://paid` (the
   portal's pages, or typed into the address bar) bring the window up and re-check the sign-in /
   payment; note the browser's prompt.
5. Test runs: the Release folder's `MacPoolRemote.exe` still starts the app, not the install
   page.
6. "Run without install": the app runs from `%LOCALAPPDATA%\macpoolremote` (sign-in completes by
   polling); starting the download again shows the install page again.
7. Upgrade over a 1.5.5 test build (installed, its service running and tray icon shown; if
   possible with its printer option ticked): start the 2.0 download; the page shows the old
   folder; install. Expected: service `MacPoolRemote` gone, tray icon and its startup shortcut
   gone, "MacPoolRemote Printer" gone, one entry in "Apps & features" saying 2.0.0, links open
   2.0. Note what remains (`SoftwareSASGeneration`, the service's config under
   `C:\Windows\ServiceProfiles\LocalService\AppData\Roaming\MacPoolRemote`).
8. Upgrade over 2.0 with the app open and a session running: both close, the install completes,
   the app reopens still signed in.
9. Start the download while the installed app runs: the install page opens (not only the running
   window).
10. Silent: from an elevated prompt, `"<download>.exe" --silent-install` on a clean PC: no page,
    the "Installation Successful!" notification, the result of item 2 with both shortcuts, the
    app is not started. `--silent-install printer=1` installs no printer either.
11. Uninstall from "Apps & features": everything the table marks "yes" is gone (folder,
    shortcuts, uninstall entry, both `HKCR` keys, firewall rules) and nothing new remains; what it
    marks "no" stays (`%APPDATA%\MacPoolRemote`, `%APPDATA%\MacPool\MacPool Remote`,
    `%LOCALAPPDATA%\macpoolremote`). Links then do nothing.
12. Title area: minimise, maximise, close (hides; quits when no session), resizing edges.
13. `%APPDATA%\MacPool\MacPool Remote\macpool\secrets\*.secret` exist and contain no readable
    token; restart stays signed in; another Windows user cannot use them.
14. Items 4 to 11 of the macOS list.

Session outcome and device code (items 9 and 10), on macOS and on Windows. Use the test portal's
order that carries a real Mac's connection details, a second machine you may disconnect, and a
second computer with RustDesk on our servers for the device code:

1. Customer close: connect, work, close with the toolbar's close, the tab's close button and the
   window's close button (Windows: also from the taskbar). The main window must not come up and no
   screen appears.
2. Traffic cut mid-session: while connected, use up the order's traffic on the test portal's
   developer page. Expected: upstream's error dialog in the session window (note the exact text and
   whether it counts down to a retry); close it. The main window comes to the front on the
   machine's detail page with "The session ended" and, within about a minute, "used up" with Buy /
   Use UU Remote / Turn off. Check that nothing reconnects after the window closed, and that Buy
   opens the buy page.
3. Traffic used up before connecting (portal already says exhausted, list not refreshed yet): the
   click fails; after closing upstream's dialog: "Could not connect", "used up" at once.
4. Registration delay: switch acceleration on in the app, connect right after it says settled.
   If it fails: "may need another 1 to 3 minutes". Retry after a few minutes connects.
5. Order state: end or change the order on the test portal's admin between the list read and the
   click (or while connected); the screen says the detail page's text for the new state.
6. Portal unreachable: block the portal's address (hosts file or firewall), make a session fail
   (e.g. power off the Mac's network): "the reason could not be checked"; Retry uses the saved
   details.
7. Wrong password: change RustDesk's permanent password on the Mac, connect. Upstream's password
   box must appear in the session window; typing the new password connects (no screen afterwards);
   cancelling it shows the wrong-password screen, which mentions neither the portal nor resetting.
   Change the password back afterwards.
8. Main window hidden: close the main window to hidden, make a session fail and close the session
   window. The app must not quit; the main window comes back with the screen. Also with the main
   window minimised.
9. Two sessions in one window (connect a second machine while the first is open): an error in one
   tab and closing that tab shows the screen for that machine only; moving a tab to a new window
   shows nothing.
10. Device code: "Connect with a device code" under the list; letters, `@host`, `/r` and fewer than
    six digits are refused in the dialog; a valid code opens upstream's session window with its
    password box; a wrong code ("ID does not exist") or an offline device shows the device-code
    screen after closing upstream's dialog; Retry tries the same code.
11. Note for each failure the text upstream showed and the reason our screen gave; report texts
    that ended as "other".

---

# Part 2: Android

How the overlay is mounted in RustDesk 1.5.5's Android app (Flutter, `flutter/android`), on top of
the 1.5.5 Android rebrand (`rebrand_android.py`: applicationId `io.macpool.remote`, label, icons,
link scheme `macpoolremote`). The phone screens are `MacPoolRemoteAdaptiveHome` (phone layout, or
the desktop screens with touch-sized controls on a tablet; see `README.md`, "Phone layout").

Marks as in part 1, plus:

- **[built]**: compiled into the signed release APKs (arm64-v8a, x86_64) on the Linux build
  machine with the Android toolchain of the 1.5.5 APKs (Flutter 3.24.5, NDK r28c, Rust 1.75), and
  checked in the APK without running it (merged manifest, version, signature, strings). Nothing
  in part 2 has been run on a phone or an emulator.

## How the changes are carried (Android)

| What | Where | How it gets into a build |
|---|---|---|
| Dart host glue | `client/lib/macpool/host/`: `mobile_host_home.dart` (the app's home, imports RustDesk), `android_channel.dart` (native calls, no RustDesk imports), and the shared files (`host_app.dart`, `rustdesk_bridge.dart`, `session_report.dart`, `foreground.dart`, `links.dart`, ...) | Copied with the overlay into `flutter/lib/macpool/` |
| Kotlin | `client/android/kotlin/MacPoolChannel.kt` | Copied by `rebrand_client.py` next to upstream's `MainActivity.kt` (`flutter/android/app/src/main/kotlin/com/carriez/flutter_hbb/`) |
| Resource | `client/android/res/xml/macpool_data_extraction_rules.xml` | Copied into `flutter/android/app/src/main/res/xml/` |
| Edits to RustDesk's files | `_apply_android()` in `rebrand/rebrand_client.py` | `rebrand.py <tree> android` (exact text, idempotent, `--check`) |

The Android edits (10a to 10d in `rebrand_client.py`), all exact-text against 1.5.5 after
`rebrand_android.py`:

1. `flutter/lib/main.dart` (`_AppState.build`): `home:` of the app's `GetMaterialApp` is
   `MacPoolMobileHostHome()` instead of `HomePage()` on Android (desktop and web unchanged), and
   the import.
2. `flutter/lib/mobile/pages/remote_page.dart` (`_RemotePageState.dispose`): one call at the start,
   `MacPoolSessionReport.closed(widget.id, connected: gFFI.ffiModel.pi.isSet.isTrue)`, and one
   after upstream gives the system bars back, `MacPoolSessionReport.sessionPageGone()`; and the
   import.
3. `flutter/android/app/src/main/kotlin/.../MainActivity.kt` (`initFlutterChannel`): right after
   upstream's own `documentPicker.handle(call, result)`, `MacPoolChannel.handle(this, call,
   result)` takes the calls whose names start with `macpool_`; every other call goes on to
   upstream's `when`.
4. `flutter/android/app/src/main/AndroidManifest.xml`: permissions, components, backup and
   `launchMode` (items A3, A5, A7).

Plus the shared edits of part 1 (links, built-in settings, the version, the `handleMsgBox` hook,
the launch-args print). Nothing in Gradle, `src/flutter_ffi.rs` or Rust beyond part 1's
`config.rs` edit changes; no package is added.

## A1. The MacPool home is the app's home

**Upstream** [read]: `main()` → `runMobileApp()` (`flutter/lib/main.dart`): `initEnv` (FFI, global
models), `checkUpdate()`, `androidChannelInit()` (the handler for calls from Kotlin: permission
results, `on_state_changed`, `msgbox`), the Android config path, the address-book and group caches,
`refreshCurrentUser()`, `runApp(App())`, `initUniLinks()`. `App` builds a `GetMaterialApp` (the
navigator key `globalKey`, upstream's themes, Material/Widgets/Cupertino localization delegates,
`supportedLocales`, a builder that pins the text scale to 1.0 on Android) whose `home` is
`HomePage` on Android: tabs for `ConnectionPage` (ID field, peer and address-book tabs, the
update banner), `ChatPage` and `ServerPage` ("Share screen", only when not outgoing-only) and
`SettingsPage` (account, ID/relay server, proxy, about with rustdesk.com links, ...).
`ConnectionPage` also starts the uni-links stream (`listenUniLinks()`).

**Change** [built]: edit 1 replaces only the `home` widget. Everything else in `runMobileApp` and
`App` stays, because the session page needs it: the FFI and global models (`gFFI`), the Kotlin
channel handler, the navigator key (`closeConnection()` pops to the route named `/`, which is the
`home` route), the dialog manager's overlay, the theme. Checked for what the session page uses
[read]: `WakelockManager` (enabled by `RemotePage` itself), the clipboard (`RdClipboardManager`,
set up in `MainActivity.onCreate`; `try_sync_clipboard` from `RemotePage` on resume), the soft
keyboard (`enable_soft_keyboard` from `RemotePage`, `flutter_keyboard_visibility`), the microphone
permission for a voice call (requested from the session's toolbar), none of which depends on
`HomePage`. `HomePage.homeKey` is only read with `?.` (`chat_model.dart`, `settings_page.dart`).

`MacPoolMobileHostHome` (`host/mobile_host_home.dart`) [built]:

- Builds `MacPoolRemoteAdaptiveHome` from `MacPoolHost` (same controllers as desktop), created by
  `MacPoolHost.prepare()` once the device name has been read (A9); until then (milliseconds) it
  shows the page colour.
- Back: `onBackAtRoot` → `MacPoolAndroidApp.moveTaskToBack()` → Kotlin `moveTaskToBack(true)`:
  the app goes to the background and comes back as it was. On the tablet layout (desktop
  screens, which leave back to the route) a `PopScope(canPop: false)` does the same at the root.
  Inside the app, back closes a sheet, the outcome, a page, as the phone layout defines.
- Edge to edge: `SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge)` when mounted and
  again after every session page (`sessionPageGone`, edit 2), because `RemotePage` hides the bars
  while it runs and restores them with `SystemUiMode.manual` on its way out. No `SafeArea` or
  `Scaffold` around the client: the phone screens read `MediaQuery` padding and insets. Android 9
  and older ignore `edgeToEdge` (the bars stay outside the app; the padding is then 0); Android
  15 and later draw edge to edge anyway (target SDK 36).
- Status bar icons: the phone layout's own `AnnotatedRegion` (light or dark icons per appearance);
  for the tablet layout the host adds one.
- Text size: upstream's builder pins the text scale to 1.0 for its own pages; the MacPool screens
  get the system's text scale back (`MediaQueryData.fromView(View.of(context)).textScaler`).
  The session page keeps upstream's 1.0.
- Material localizations: the app's delegates already include `GlobalMaterialLocalizations` and
  `zh`/`en` in `supportedLocales`; the host wraps the screens in `Localizations.override` with
  `zh_CN` or `en` from the customer's language choice, so Material's own texts (text selection
  menu, pull to refresh) follow the app's language, not only the system's.
- Starts the uni-links stream (`listenAppLinks()` = upstream's `listenUniLinks()`) and sets
  `MacPoolLinks.handler`, `MacPoolSessionReport.localSink` and `afterSessionPage`; clears them on
  dispose.
- `onNetworkSettings` → `openRustDeskProxySettings()` = upstream's `changeSocks5Proxy()`, the
  dialog upstream's mobile settings open for "Socks5/Http(s) Proxy". No other RustDesk settings
  are reachable.

**Risks**: a later upstream change that moves something `RemotePage` needs into `HomePage` or
`ConnectionPage` would show up as a broken session page [not verified: nothing has run]. On a
tablet that switches between layouts the phone layout's stacks restart (documented in
`adaptive.dart`).

## A2. Connect without a prompt, and without RustDesk remembering the password

[read in source, built] `MacPoolHost.connect(order, open:)` → `connectRequestFor(order)` (as on
desktop) → `openMobileRemoteSession(context, request)` (`rustdesk_bridge.dart`) → upstream's
`connect(context, id, password: <account password>, isSharedPassword: true)`
(`flutter/lib/common.dart`). On Android `connect()` strips spaces, runs `mainHandleRelayId` (only
`…/r` changes an ID; MacPool's IDs are digits) and pushes
`RemotePage(id:, password:, isSharedPassword: true, forceRelay: false)`
(`flutter/lib/mobile/pages/remote_page.dart`) on the home's navigator. `RemotePage.initState` →
`gFFI.start(id, password:, isSharedPassword:)` (`FFI.start`, `flutter/lib/models/model.dart`) →
`bind.sessionAddSync(…, password: password, isSharedPassword: true, forceRelay: false)`: the same
Rust entry point (`session_add`) as desktop's session windows, so part 1 item 2 applies unchanged:
the shared password is tried first, used for this login and never written to the peer's config
(`LoginConfigHandler::handle_peer_info`). No forced relay.

Risks as on desktop: a wrong password opens upstream's password dialog with its "Remember password"
box; the peer gets a "recent sessions" entry. Android has one session at a time (`gFFI`); a second
connect while a session page is open is not possible from the home (it is covered).

## A3. Controller only

[read, built] The built-in `HARD_SETTINGS`/`BUILTIN_SETTINGS` of part 1 item 3 (`conn-type =
outgoing`, `disable-account`, `disable-ab`, `hide-server-settings`, `hide-toolbar-switch-sides`,
`register-device = N`) are compiled into `librustdesk.so` the same way. On Android the screen
sharing side starts only from `ServerModel.startService()` (`init_service` on the channel →
`MainService` + media projection) or from `BootReceiver` when "start on boot" was switched on in
upstream's settings; both entry points (`ServerPage`, `SettingsPage`) are in `HomePage`, which is
not shown. `MainActivity.onStop` starts `FloatingWindowService` only when `MainService.isReady`.

Manifest (edit 4) [built; checked in the merged manifest, see "Build results"]:

| Upstream (1.5.5 rebrand) | 2.0 | Why |
|---|---|---|
| `MainService` (foreground service: media projection, microphone, special use) | removed (`tools:node="remove"`) | screen capture and incoming connections |
| `FloatingWindowService` | removed | the overlay button while the screen is shared |
| `InputService` (accessibility service "MacPool Remote Input") | removed | lets a remote controller drive this phone; also no entry in Settings > Accessibility |
| `BootReceiver` (BOOT_COMPLETED, QUICKBOOT_POWERON, the debug action) | removed | started the screen-sharing service on boot |
| `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MEDIA_PROJECTION`, `FOREGROUND_SERVICE_MICROPHONE`, `FOREGROUND_SERVICE_SPECIAL_USE`, `POST_NOTIFICATIONS`, `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`, `SYSTEM_ALERT_WINDOW`, `RECEIVE_BOOT_COMPLETED` | removed (`tools:node="remove"`, so no library can add them back) | used only by the components above or by upstream's settings toggles for them |
| `CAMERA` (merged in by the QR scanner library) | removed | upstream's server-config QR scan (settings, connection page), not shown |
| `INTERNET`, `ACCESS_NETWORK_STATE` | kept | |
| `WAKE_LOCK` | kept | the session keeps the screen on (upstream's wake lock) |
| `RECORD_AUDIO` | kept | a voice call from the session's toolbar uses this phone's microphone (`MainActivity.onVoiceCallStarted`); asked only then |
| `PermissionRequestTransparentActivity` | kept | not exported, no permission; only started by the media-projection request, which is unreachable. Left as upstream to keep the edit small |

The Kotlin classes stay (unused); the CI check that JNI natives live only in `ffi.FFI` still
passes. No permission prompt at start [read]: nothing on the start path requests one (the
requests are in `ServerModel` and the settings page); whether a library prompts on its own was
not seen [not verified].

## A4. Nothing points to RustDesk's services

[read] Reachable surfaces: the MacPool screens; RustDesk's mobile session page with its toolbar
(keyboard, mouse modes, display and quality settings, chat, voice call, "Transfer file",
privacy mode etc. as upstream; "Switch sides" hidden by `hide-toolbar-switch-sides`), its dialogs
(password, 2FA, errors), and upstream's proxy dialog. Not reachable: upstream's account login,
address book, peer tabs, ID/relay server settings, the update banner, the About dialog with its
rustdesk.com links, `ServerPage`, the deploy dialog (`android_needs_deploy` comes only from ID
registration, which outgoing-only never does). The update check is disabled (common rebrand) and
`checkUpdate()` does nothing for a custom client; `refreshCurrentUser()` returns at once with
`disable-account`.

What remains in reachable places: error dialogs whose message box carries a link to RustDesk's
documentation (X11 and login-screen help for Linux peers, `src/client.rs`), and the Wayland
keyboard notice's link to a GitHub issue (Linux Wayland peers, `common/widgets/toolbar.dart`).
Neither appears for a Mac. "Transfer file" from the session toolbar opens upstream's file manager
as a new session (it asks for the password with upstream's dialog) [read]; not changed.

## A5. Links

[read, built] The intent filter (`VIEW`, `DEFAULT`, `BROWSABLE`, scheme `macpoolremote`) is the
1.5.5 rebrand's. `uni_links` (rustdesk-org fork) reads the activity's VIEW intents: the starting
intent becomes `getInitialLink()` (`runMobileApp` → `initUniLinks()` → `handleUriLink(uriString:)`),
later ones arrive through `onNewIntent` on `uriLinkStream` (`listenAppLinks()` →
`handleUriLink(uri:)`). Both reach `MacPoolLinks.intercept()` first (part 1 edit 3): `signed-in` →
`SessionController.checkNow()`, `paid` → `recheckPayments()`, any other `macpoolremote://` link is
claimed and does nothing. On Android `handleLink` does not call `windowOnTop` (the system already
brought the activity forward). Tests: `test/macpool/host/android_test.dart` ("links as Android
delivers them") and `host_pure_test.dart`.

`launchMode` [built]: upstream's `singleTop` reuses the activity only when it is on top of the task
the intent starts in. A browser that starts the link without `FLAG_ACTIVITY_NEW_TASK` would get a
second `MainActivity` in its own task, with a second Flutter engine; closing that one runs
`MainActivity.onDestroy` → `FFI.closeAllSessions()`, which would end a session open in the
first. Edit 4 makes it `singleTask`: one instance, a link always arrives by `onNewIntent` in the
running app. The open session page is a route of that same activity and stays as it is; the
link only re-checks the sign-in or payments in the home underneath [read; not verified on a
device]. Nothing else in the app starts `MainActivity` for a result.

Cold start with a link: `MacPoolLinks.handler` is set once the host is prepared; a link that
arrives before is dropped, as on desktop (a fresh process has no sign-in or payment waiting).

## A6. Foreground state

[built; tested] `MobileForegroundTracker` (`host/foreground.dart`): active while the app's lifecycle
is `resumed` and no session page covers the home; `inactive` (notification shade, app switcher,
a system dialog), `hidden`, `paused`, `detached` count as not active, like a window without focus
on desktop. The home marks a session page open right before it pushes one (`connect`, device
code) and closed when the page's dispose reports the end (edit 2), or when opening failed. It
calls `MachinesController.setActive`, so the list is not read every minute while the customer
works on a Mac or the app is in the background, and is read at once when the list is seen again.
Tests: `android_test.dart` ("foreground on Android").

## A7. Secure storage

[built; Dart side tested with a fake channel] `AndroidKeystoreSecretStore` (`host/android_channel.dart`)
→ `macpool_secret_available` / `_read` / `_write` / `_delete` on the app's channel →
`MacPoolChannel.kt`:

- Key: AES-256, `AndroidKeyStore`, alias `io.macpool.remote.secrets.v1`, purpose encrypt/decrypt,
  GCM, no padding, randomized encryption required, no user authentication (the app must read its
  sign-in at start without a prompt). Created on the first write. The key material never leaves
  the Keystore; on phones with a TEE or a secure element the Keystore keeps it in hardware (no
  StrongBox request: it is slow and not on every phone).
- One file per key (the state layer's fixed names; both sides refuse anything with path
  characters) under the app's `no_backup/macpool-secrets/`: 1 byte format version, 12-byte random
  IV, ciphertext and 16-byte tag; the key name is the associated data. Written through a
  temporary file and a rename. Plaintext byte arrays are zeroed after use (the Dart and Java
  strings cannot be).
- Calls run on one background thread in order; errors reach Dart as `PlatformException` with a
  short code only (no messages, nothing logged). `MacPoolStorage` treats a failed read as
  "nothing stored" (the sign-in screen), as on desktop.
- Android 5.1 (API 22, still upstream's `minSdkVersion`) has no Keystore AES: `available` is false
  and secrets stay in memory only (signed in until the app is closed). Nothing is written in plain
  text.
- Non-secret cache: `FileCacheStore` in `files/macpool/cache.json` (path_provider's application
  support directory is `Context.getFilesDir()` on Android), app-private like every file there.
- Backups: `android:allowBackup="false"` (no cloud backup, no `adb backup`) and
  `android:dataExtractionRules` (`macpool_data_extraction_rules.xml`) that exclude `no_backup/` and
  `files/macpool/` from cloud backup and from the device-to-device transfer of Android 12 and
  later, which `allowBackup="false"` does not stop. `no_backup/` is never backed up anyway.

Threat model, honestly:

- Other apps cannot read the files (app sandbox) [read].
- A backup or a moved phone does not carry them; if the files ever left the phone (a rooted
  copy), they are useless without the Keystore key, which cannot be exported.
- A rooted phone, or malware running as this app, can ask the Keystore to decrypt (the key needs
  no authentication) and read the token and the machine passwords; hardware backing stops only
  the extraction of the key, not its use on the phone. The same holds for any app that must sign
  in silently at start.
- RustDesk's own config (`peers/`, its ID) is not excluded from device transfer by these rules
  (upstream behaviour, unchanged); with `allowBackup="false"` it is not in cloud backups any more.
- Not verified: the Keystore calls on real phones (vendor Keystore quirks, the first-write latency),
  and that `allowBackup="false"` plus the rules behave as documented on Android 12+ transfers.

## A8. Session outcome and connect with a device code

[built] Android has one window and one engine, so no inter-window channel:
`MacPoolSessionReport` (`host/session_report.dart`) sends to `localSink` on Android (set by the
mobile home) instead of `rustDeskWinManager.call`. Hooks: the shared `FfiModel.handleMsgBox` hook
(errors, logins) and edit 2 in the mobile `RemotePage.dispose` (end of the page, with
`connected` from `gFFI.ffiModel.pi.isSet` before `gFFI.close()` resets it). The home passes each
report to `MacPoolHost.handleSessionCall` → `decodeSessionEvent` (accepts the map) →
`SessionOutcomeController`, the same rules as desktop: our screen appears only after an error was
reported and the page closed without a successful login since. On a phone that is: upstream's
error dialog in the session page → its OK (`closeConnection()` pops to the home) → the page's
dispose → the outcome sheet over the machine's detail page (`mobile_outcome.dart`). Nothing is
brought to the front on Android (`mainWindowToFrontForSession` is desktop only).

Device code: the phone layout's "Connect with a device code" page → `MacPoolHost.connectByCode` →
`openDeviceCodeSession(context, id)` = upstream's `connect(context, id)` without a password: the
same `RemotePage` with upstream's password dialog. Retry from the outcome connects the same code.

Risks [not verified]: the order of upstream's dialog, the pop and the dispose on a real phone;
what a session that ends while the app is in the background shows when the customer comes back.

## A9. Version

[built] The shared edit sets `version: 2.0.0+74` in `flutter/pubspec.yaml`; Flutter writes
`versionName 2.0.0` and, with `--split-per-abi`, `versionCode` = ABI code × 1000 + 74: arm64-v8a
2074, x86_64 4074 (armeabi-v7a 1074, x86 3074). The 1.5.5 APKs have 2073 / 4073 (read from them
with `aapt2`), so 2.0 installs over them (same applicationId, same signing key). The portal sees
`kMacPoolAppVersion` 2.0.0, platform `android` (`clientPlatformFor('android')`), User-Agent system
`Android` and architecture `arm64` / `x86_64` (`archFor(Abi.androidArm64 / androidX64)`), and the
device name from `macpool_device_name` (the name set in the phone's settings,
`Settings.Global.DEVICE_NAME`, Android 7.1+, else maker and model; `Platform.localHostname` is
"localhost" on Android). Peers still see RustDesk 1.5.5 (`Cargo.toml` unchanged).

## A10. Opening URLs

[read] `openInBrowser` uses `url_launcher`'s `launchUrl(mode: LaunchMode.externalApplication)`.
`url_launcher_android` 6.3.14 starts an `ACTION_VIEW` intent directly and returns false on
`ActivityNotFoundException`; it does not query packages first, so no `<queries>` entry is needed
for it on Android 11+. Upstream's `<queries>` for `CustomTabsService` stays. The sign-in, payment
and portal pages therefore open in the default browser, outside the app; the links back
(`macpoolremote://…`) come in as A5 describes.

## Flutter versions (Android)

Upstream's Android job builds with `ANDROID_FLUTTER_VERSION` = 3.24.5 (`flutter-build.yml` at
1.5.5); 3.22.3 is only the Flutter of the bridge generator (`bridge.yml`, default row), which
compiles none of `lib/macpool`. `lib/macpool` (with the phone layout and the Android host) analyses
without issues with 3.24.5 and has been compiled into the APKs with it. Analysed with 3.22.3 as
well (in a copy with that SDK's packages): two errors, both `PopScope.onPopInvokedWithResult`
(added in 3.24; `mobile_home.dart` and `mobile_host_home.dart`). Not changed: its 3.22 predecessor
`onPopInvoked` is deprecated from 3.24 on, and no Android build of this project uses 3.22.3. The
desktop builds (3.24.5 Windows, 3.44.9 macOS) are unaffected by part 2: no shared UI code changed.

## Build results (Android)

Built 2026-12-20 from commit 762f3bf of this branch (`rebrand.py <tree> android` on a clean 1.5.5
checkout with submodules, then upstream's Android job: cargo-ndk, `flutter build apk --release
--split-per-abi` with Flutter 3.24.5, re-signed with the same key as the 1.5.5 APKs). Release
APKs, not run anywhere [built]:

| File | Size (bytes) | SHA-256 |
|---|---|---|
| `MacPoolRemote-2.0.0-arm64-v8a.apk` | 28 398 357 | `1c3c84ceef086b2c3df902aad33d48ce8fb547f82c7ab70e7e1fc9c352cd18a1` |
| `MacPoolRemote-2.0.0-x86_64.apk` | 27 960 073 | `49ec7c1fbf33860819d35166a998b62b24b9183058af1d64b9cc82403c137065` |

Read from the APKs with the SDK's `aapt2` and `apksigner` [built]:

- `package: io.macpool.remote`, `versionName 2.0.0`, `versionCode 2074` (arm64-v8a) / `4074`
  (x86_64); the 1.5.5 APKs: 2073 / 4073. `minSdkVersion 22`, `targetSdkVersion 36`, label
  "MacPool Remote".
- Signing certificate SHA-256 `ea2d70fc1fdc41372635ccdaf8a8f8ae833ee808ebd1c48dcaa5e94a8669bdaf`, the
  same as both 1.5.5 APKs (v1, v2 and v3 signatures verify).
- Merged manifest, permissions: 1.5.5 had `ACCESS_NETWORK_STATE`, `CAMERA`, `FOREGROUND_SERVICE`,
  `FOREGROUND_SERVICE_MEDIA_PROJECTION`, `FOREGROUND_SERVICE_MICROPHONE`,
  `FOREGROUND_SERVICE_SPECIAL_USE`, `INTERNET`, `POST_NOTIFICATIONS`, `RECEIVE_BOOT_COMPLETED`,
  `RECORD_AUDIO`, `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`, `SYSTEM_ALERT_WINDOW`, `WAKE_LOCK` and
  `io.macpool.remote.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` (androidx); 2.0 has
  `ACCESS_NETWORK_STATE`, `INTERNET`, `RECORD_AUDIO`, `WAKE_LOCK` and the androidx one.
- Components: `MainActivity` (exported, `launchMode` singleTask, intent filters MAIN/LAUNCHER and
  VIEW/DEFAULT/BROWSABLE with scheme `macpoolremote`), `PermissionRequestTransparentActivity`
  (not exported), and what the libraries merge in (url_launcher's `WebViewActivity`, the image
  picker's file provider and the androidx startup provider with `io.macpool.remote.` authorities,
  `ProfileInstallReceiver` guarded by `android.permission.DUMP`, the barcode library's
  `CaptureActivity`, a Play-services metadata service; none exported except the profile
  receiver). No `MainService`, `FloatingWindowService`, `InputService` or `BootReceiver`.
- `android:allowBackup="false"`; `android:dataExtractionRules` points at
  `xml/macpool_data_extraction_rules` (its content is in the APK as written).
- `MacPoolChannel` and its method names are in the dex; `librustdesk.so` contains our three ID
  servers and key and none of upstream's server, key or update URL; the Dart code (`libapp.so`)
  contains `https://macpool.io` and not the test portal's address.

The build script's checks (package, label, versionCode/versionName against 1.5.5, the forbidden
components and permissions, `allowBackup`, servers and key, the portal address) pass for both
ABIs. Analysis: `flutter analyze --no-pub lib/macpool` in the rebranded Android tree, no issues
(Flutter 3.24.5); the edited RustDesk files (`main.dart`, `common.dart`,
`mobile/pages/remote_page.dart`, `models/model.dart`) have the same 35 upstream issues as without
part 2. `rebrand.py --check` on fresh 1.5.5 copies: android 0 pending, 172 in place; macOS 136 and
Windows 161 in place (126 and 151 on `main`; the difference is the 10 new overlay files, eight of
the phone layout and two of the Android host; every other file of those trees is identical to
`main`'s result).

## First-run checklist (Android)

Nothing of part 2 has run yet. On an emulator (x86_64 APK, Android 12 or later with Google Play
services is closest to a phone; the production portal must be reachable from it) and on a real
phone (arm64-v8a APK; ideally one with the 1.5.5 APK installed, and one without):

1. Install over the 1.5.5 APK (`adb install -r`): accepted (same key, versionCode 2074 / 4074 above
   2073 / 4073). Fresh install too. The launcher shows "MacPool Remote" with the MacPool icon.
2. First start: the MacPool splash, then sign-in in the phone layout; **no** permission prompt
   (notifications, overlay, battery, accessibility, screen capture, camera), no notification, no
   "Share screen" anywhere. Settings > Apps > MacPool Remote > Permissions lists only the
   microphone (not granted); Settings > Accessibility has no "MacPool Remote Input".
3. Status bar and navigation bar: content not under the status bar, the camera cut-out or the
   gesture bar; status bar icons readable in light and dark appearance; with the system font size
   at its largest the screens still fit (text scales).
4. Sign in through the browser: the browser opens outside the app; after "Allow" the page's
   `macpoolremote://signed-in` brings the app back and the list appears (also when the app was in
   the background for minutes, and after the system killed it: then the sign-in screen, polling
   continues only in a living app). Note the browser (Chrome, Samsung Internet, Firefox) and
   whether it asked before opening the app.
5. Back button: from a detail page back to the list, from "Me" back to the machines tab, at the
   list's root the app goes to the background (not closed: reopening shows the same screen,
   without the splash).
6. Connect to an accelerated machine: RustDesk's session page opens, no password prompt, the
   session works (touch, keyboard, toolbar). Leave with back > confirm: the list again, no outcome
   sheet. On an emulator image that allows `adb root`: the peer's file under the app's data
   (RustDesk's config directory, `peers/<id>.toml`) has an empty `password`. On a phone: a second
   connect still needs no prompt.
7. Session outcome: make a connection fail (machine offline, traffic used up on the test portal,
   wrong RustDesk password on the Mac): upstream's error dialog in the session page; after its OK
   the detail page with the outcome sheet and the right reason. With the right password typed
   into upstream's box after a rejection: no sheet.
8. A link while a session runs: open `macpoolremote://paid` from the browser (another app in
   front): the app comes back to the **session page**, the session continues; back in the list
   the payment is re-checked. A link with another path (`macpoolremote://123456789`) does
   nothing. Only one MacPool Remote appears in the recent-apps list.
9. Device code: "Connect with a device code", a valid code opens the session page with upstream's
   password box; letters, `@`, `/r`, fewer than 6 digits are refused.
10. Lifecycle: the list refreshes when coming back from another app, not every minute while a
    session page is open or the app is in the background (watch the portal's request log or the
    "updated" time).
11. Restart (swipe the app away, open it again): still signed in, no keychain-like prompt; Android
    5.1 only: signed out after a restart (memory only, expected).
12. Secret files: on an emulator image that allows `adb root`, `no_backup/macpool-secrets/`
    holds `macpool.token.secret` and `macpool.machine_access.secret`, not readable text;
    `files/macpool/cache.json` holds no token and no passwords. `adb backup` gives nothing of the
    app; a device-to-device transfer to a second phone (Android 12+) arrives signed out.
13. About: version 2.0.0 and RustDesk 1.5.5; the portal's "signed-in devices" shows the phone's
    name (Settings > About phone > Device name), not "localhost".
14. Proxy: "Me" > network settings opens upstream's Socks5/Http(s) proxy dialog; nothing else of
    RustDesk's settings is reachable.
15. Tablet or a large emulator in landscape: the desktop screens with touch-sized controls; back at
    the root goes to the background.
