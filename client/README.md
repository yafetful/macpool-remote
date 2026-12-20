# MacPool Remote client additions

Dart code that turns the RustDesk Flutter app into a client for MacPool accounts: after sign-in
it lists the customer's rented Macs and connects with one click. This directory is an overlay on
the RustDesk 1.5.5 tree, not a standalone package.

It holds three layers that import nothing from the RustDesk app, and the host glue that mounts
them in it:

1. The API layer, `lib/macpool/api/`: models, an HTTP client and error mapping for the MacPool
   portal's public client API, plus a few pure helpers (PKCE, version comparison, what the client
   may do with a machine, which payment methods to offer and the estimated Alipay amount,
   recommended polling intervals, and how a plan name and an order number are shown:
   `planDisplayName` and `shortOrderNumber` in `display.dart`, the portal's own rules).
2. The state layer, `lib/macpool/state/`, between the API layer and the UI (see below).
3. The UI, `lib/macpool/ui/`: theme, strings, the sign-in screens, the machine list, a
   machine's detail page, the acceleration confirmation, buying traffic and waiting for the
   payment, notifications, settings and about, as plain widgets (see below).
4. The host glue, `lib/macpool/host/`: builds the controllers and storage for the app and connects
   `MacPoolRemoteHome` (desktop) and `MacPoolRemoteAdaptiveHome` (Android) to RustDesk (session
   start, links, window, settings). The only part that imports RustDesk code; on Android it has
   a Kotlin part, `android/kotlin/MacPoolChannel.kt`. How it is mounted, requirement by
   requirement, with what has and has not been verified: [INTEGRATION.md](INTEGRATION.md).

## State layer

`ChangeNotifier`s the UI listens to. Everything that touches the outside world is injected (the
`MacPoolApi`, the clock, the storage, opening URLs), so the tests run on fakes and `fake_async`.

1. `storage.dart`: two interfaces with in-memory implementations. `SecretStore` holds the bearer
   token and every machine's connection details; nothing secret goes anywhere else. `CacheStore`
   holds the rest: the last machine list without its `access`, the last account summary, the last
   client config. The platform implementations come with the platform work.
2. `app_storage.dart`: what is stored under which key. Operations run one after another, and
   writes of account data carry a generation number, so data of a session that has been signed
   out is never written back. Cached orders are read back through `Order.fromJson`, so the API
   layer's rules (e.g. an order on hold never exposes `access`) apply to cached data as well.
3. `SessionController`: start-up from the stored token, sign-in in the system browser with PKCE
   (code, URLs, expiry, polling at the given interval, "continue" and "cancel"), sign-out, the
   client config (at start and every 6 hours; update required / available, download links) and
   `handleSignedOut()`, the one place every 401 `not_signed_in` is reported to. Only that 401 and
   signing out clear the token and the cached data; a network failure or a 5xx leaves the session
   signed in but `offline`, with the cached account.
4. `MachinesController`: the machine list with the account summary and the payment options, every
   60 seconds while `active` (the window is in the foreground), at once on `refresh()` and when it
   becomes active again. A failed read keeps the list, marks it stale with the time of the last
   good read and the kind of failure, and retries with backoff (5 seconds doubling up to 60). The
   last good list is shown, stale, at the next start. Each order comes with the API layer's
   `MachineView`. `setAcceleration()` switches acceleration and polls the order every 5 seconds
   until `rd_hub.on` equals the requested position and `rd_hub.settled` is true, for at most 10
   minutes, with typed errors for the documented codes. If a read has `on` different from the
   request (changed elsewhere meanwhile: support, or the customer on the web), it stops waiting
   with the outcome `changedElsewhere`, not a success; the list shows the order as read.
5. `TrafficPurchaseController`: buying traffic packs, as a separate object that reads the machine
   list and the payment options from `MachinesController` and asks it to refresh. `offerFor()`
   gives an order's packs, the payment methods, the estimated Alipay amount (marked as an
   estimate) or why nothing can be bought (`PackOfferBlock`). `buy()` creates the payment, opens
   its checkout page (with "could not open the browser" and the URL to copy), then reads the
   payment every 5 seconds for at most 10 minutes and afterwards only with each list read.
   Buying again for the same order replaces the unpaid payment; only the new one is followed
   (the earlier one is read once first, so a payment that went through meanwhile is not paid
   twice). On confirmation the list is read again. `resume()` follows an order's unpaid
   `pending_payment` again without creating a new one (its `method` and charged amount, when the
   portal sends them, are shown at once; the payment is still read once for its state); `cancel()` only stops waiting locally
   (the portal has no call to cancel a payment). Failed reads never end a wait. Amounts stay
   integer minor units with their currency.
6. `NotificationsController`: the notification list, read when the panel opens (`load()`) and
   when the unread count of the account summary changes (which `MachinesController` already
   reads every 60 seconds; there is no poll of its own). Kinds the client shows natively are
   typed; any other kind is "view it on the web". Mark one or all read is optimistic and undone
   when the call fails; a failed load keeps the list, stale. Cleared on sign-out.
7. `PortalLinks`: opens portal pages on a click through a one-time signed-in link, requested at
   that moment and never cached, stored or written out. Pages that need no sign-in open
   directly. Failures are typed (offline, rejected, signed out, browser not opened); when no
   link can be had, `openWithoutSignIn()` opens the plain page and the portal asks the customer
   to sign in there.
8. `SessionOutcomeController`: what to tell the customer when a remote session could not connect
   or ended unexpectedly. It takes the session windows' reports (error, connected, closed) for the
   sessions the host started, finds the reason by reading the order again
   (`MachinesController.readOrder`: traffic used up, the order's state, "acceleration was switched
   on moments ago" within `kRelayRegistrationDelay` of a switch this client made, a second read
   after `kExhaustedRecheckDelay`, the portal unreachable, a rejected password) or else maps
   RustDesk's own text, and shows the result only after the session's tab was closed with an
   error pending, once. `device_code.dart`: which device codes are accepted (digits only, 6 to 10).

## UI layer

Plain Flutter widgets on top of the controllers. They import nothing from the RustDesk app
(no `common.dart`, models or FFI) and run under `flutter test` on their own.

1. `theme.dart`: the design tokens (colours for light and dark, radii, type scale, spacing,
   durations) as a `ThemeExtension`, and the `ThemeData` built from them. Text uses the
   platform's own UI font with the CJK fonts of the design's font stack as fallback; no fonts
   are bundled.
2. `strings.dart`: Simplified Chinese and English texts keyed by the `S` enum, with `{name}`
   placeholders. `format.dart` formats dates, times (local), relative times and traffic.
3. `icons.dart`, `svg_path.dart`, `art.dart`: the design's line icons (Lucide, ISC License), the
   logo and the Mac mini illustration, drawn from their SVG path data with a small parser, so
   there are no asset files.
4. `widgets.dart`, `menus.dart`: buttons, badges, meter, notes, switch, spinner, blocks, rows of
   connection details (masked until revealed, with a copy button), pop-up menus.
5. Screens and helpers: `dialogs.dart` (sign-out confirmation, notices), `portal_failure.dart`
   (a portal page that could not be opened), `startup.dart` (splash, "update required"),
   `sign_in.dart` (sign-in in the browser: two actions, then the waiting view with the
   confirmation code), `shell.dart` (sidebar with the unread count, account menu with settings,
   appearance, language, about and sign-out, "update available" and account notes, offline
   indicator), `machine_list.dart` and `machine_card.dart` (the list, its stale banner and the
   loading, empty and failed states; the card's name and chevron open the details),
   `machine_detail.dart` (one machine: why it cannot connect and what to do, acceleration and
   traffic, "use another tool" with UU Remote and official RustDesk, the Mac's login, the rental
   facts, and the portal pages for everything that stays on the web, with the typed failures
   of `PortalLinks`), `acceleration.dart` (the confirmation before switching acceleration;
   which variant is shown comes from the order's `rd_hub`, and whether traffic can be bought
   after switching on from `rd_hub.packs_on_sale` (not empty), `ordering_open` and the order not
   being in grace; the lowest price on sale is shown when buying will be possible; an older
   portal without `packs_on_sale` is judged by the other two).
6. `traffic_purchase.dart`: buying traffic and waiting for the payment, one page per order.
   What can be bought comes from `TrafficPurchaseController.offerFor()` only (packs and prices
   from the order, integer cents, card and Alipay as offered, the Alipay amount marked as an
   estimate until the payment carries the exact one); the "Buy data" entries of the card and
   the detail page follow it (`buyEntryOf`: a link while traffic remains, the main action once
   it is used up, a reason where buying is blocked, hidden while acceleration is off). The
   waiting view follows `PurchaseProgress` (creating, waiting, browser not opened with the link
   to copy, last check failed, timed out, confirmed, failed, rejected with a text per typed
   error), with "pay another way", "I have paid, check now" and "stop waiting". An unpaid
   payment found in the order is offered for continuing on the detail and the buy page. While
   the list is stale, buying says it waits for the connection.
   Byte counts are decimal, as in the portal (1 GB = 1 000 000 000 bytes, 1 MB = 1 000 000;
   `format.dart`): traffic is shown with one decimal in GB, or whole MB below 1 GB, always
   rounded down; a positive amount below 1 MB is "<1 MB" and "0.0 GB" means none.
7. `notifications_page.dart`: the notification list grouped by local day, unread marks, "mark
   all read", an unread filter, the stale note and failed marks. The kinds the portal's
   document lists are shown with their own text and, where the order is in the list, a link to
   its detail page; any other kind is "view it on the web" (the portal's notifications page).
8. `settings_page.dart`: the account (e-mail, billing and signed-in devices on the web, sign
   out with confirmation), language and appearance (`preferences.dart`: follow the system or
   choose, kept in the non-secret store and kept on sign-out), the host's network settings, and
   About: version, "check for updates", the RustDesk version, the AGPL-3.0 licence, the link to
   the source code and RustDesk's repository, and the third-party notices (`licenses.dart`).
9. `session_outcome.dart`: "could not connect" / "the session ended" over the machine's detail
   page, per reason, with buy traffic, use UU Remote, turn off acceleration, retry and contact
   support where they apply. `device_code.dart`: "connect with a device code", a quiet entry under
   the machine list and a dialog with one field (RustDesk's own ID formatter is passed in by the
   host; the password is asked by RustDesk's own box).
10. `app.dart`: `MacPoolRemoteHome`, the root widget for the desktop (the phone's: below). It picks the splash, the "update required"
   screen, the sign-in screen or the shell from the `SessionController` and keeps a stack of
   pages per sidebar section (list, detail, buy, notifications, settings), by order id, so a
   page follows list refreshes and says so when the order has left the list. It confirms
   acceleration switches, opens portal pages through `PortalLinks` and takes language and
   appearance from `MacPoolPreferences`. What only the host can do is a callback: `onConnect`,
   `onOpenPortal`, `onOpenUrl` (downloads, source code), optional `onAccelerationConfirmed`,
   `onOpenHelp` and `onNetworkSettings`, and the optional `outcomes` (session outcomes, shown over
   the detail page it opens) and `deviceCode` (the device-code entry). Mount it below a
   `MaterialApp`; it brings its own theme.

### Phone layout

`mobile/mobile_home.dart`: `MacPoolRemoteMobileHome`, the same screens and state for a phone
(Android), with the inputs of `MacPoolRemoteHome` plus `onBackAtRoot`; `adaptive.dart`:
`MacPoolRemoteAdaptiveHome`, which picks the phone screens, or the desktop screens with
touch-sized controls when the window is at least 840 wide and its shorter side at least 600 (a
phone turned on its side stays on the phone screens). The pages are the desktop's pages; what
differs is decided by `layout.dart`'s `MacPoolLayout` (no scope: desktop, unchanged): touch
targets of at least 44, tooltips on a long press, the design's compact spacing, one column,
dialogs as bottom sheets (`dialog_frame.dart`), credentials with the value under the label,
choices as radio rows, rows that wrap instead of overflowing, and paragraphs that do not leave a
word alone on their last line (`MpBalancedText`).

1. Three tabs in a bottom bar (machines; notifications with the unread count; "me"), a stack of
   pages per tab. The bar is on the tabs' first pages, the parts of "me" and the device code page;
   a machine's detail page has an action bar with its main action instead (`machineActionsOf`,
   shared with the card), buying has none.
2. "Me" (`mobile_me.dart`): the account, language and appearance, the host's network settings,
   help, about, sign-out with confirmation; the parts open `SettingsPage(embedded: true)`.
3. "Connect with a device code" is a page (`DeviceCodeDialog(asPage: true)`); the session outcome
   is a sheet over the detail page (`mobile_outcome.dart`, content from `sessionOutcomeParts`).
4. System back: closes a dialog or the outcome, then goes back a page, then returns to the
   machines tab, then calls `onBackAtRoot` (null: the enclosing route may pop). On the sign-in
   code view it cancels the sign-in. `MacPoolRemoteMobileHomeState.handleBack()` for hosts with
   their own back handling.
5. Pull-to-refresh on the list, a detail page, the buy page and the notifications; the status
   bar, display cut-outs, gesture bar and keyboard are kept clear (`MediaQuery` padding and
   insets); status bar icons follow the appearance.

`test/macpool/ui/mobile_test.dart` covers what is particular to the phone;
`mobile_screenshots_test.dart` (group `phone screenshots`, same settings as above) renders the
phone screens at 390 x 844, some at 360 x 640 with the text at 1.3x, some taller, and a tablet.

Every machine name comes from `planDisplayName` and every order number shown or copied is
`shortOrderNumber` (the first 8 characters of the order's UUID, upper-cased); API calls and
portal paths keep the full `id`.

What can be done with a machine is taken from the API layer's `MachineView` only; the card
and the detail page decide how it looks, not what is allowed. MacPool Remote connects only
through the accelerated route (`canConnect`); the other tools are shown exactly as
`otherTools` says. Passwords are masked until revealed and never put in semantics labels
before that, in `toString()` or in logs.

### Screenshots

`test/macpool/ui/screenshots_test.dart` renders every screen to PNG files for review, in light
and dark, Chinese and English, at the design's window size (1100 x 720, written at 1.5x; some
detail pages taller, to show the whole page), dialogs included and with real shadows. It is
skipped unless `MACPOOL_SHOT_DIR` is set. Real fonts are loaded from files given in
`MACPOOL_SHOT_FONT_SANS`, `MACPOOL_SHOT_FONT_CJK` and `MACPOOL_SHOT_FONT_MONO`
(comma-separated; `file.ttc#2` picks the third face of a font collection). Without them the
test font would draw boxes, so the test refuses to run. The PNGs are not compared with anything
(font rendering differs between machines) and are not committed.

```bash
MACPOOL_SHOT_DIR=<output dir> \
MACPOOL_SHOT_FONT_SANS=<Roboto-Regular.ttf>,<Roboto-Bold.ttf> \
MACPOOL_SHOT_FONT_CJK='<NotoSansCJK-Regular.ttc>#2,<NotoSansCJK-Bold.ttc>#2' \
MACPOOL_SHOT_FONT_MONO=<a monospace .ttf> \
RUSTDESK_SRC=<rustdesk> client/tool/run_tests.sh --name '^screenshots'
```

The same settings can be passed as `--dart-define`s instead of environment variables.

## Host glue

`MacPoolHostHome` (`host_home.dart`) is the home tab of RustDesk's main window on desktop, and
`MacPoolMobileHostHome` (`mobile_host_home.dart`) is the home of RustDesk's Android app; the
rebrand tool (`rebrand/rebrand_client.py`, applied for macOS, Windows and Android) puts them there
and makes the other edits to RustDesk's files. Of the host files only `host_app.dart` (through
`rustdesk_bridge.dart`), `host_home.dart`, `mobile_host_home.dart`, `rustdesk_bridge.dart`,
`session_report.dart` and `title_bar.dart` import the app; `test/macpool/host/boundary_test.dart`
checks that nothing else does.

1. `app_info.dart`: the app's own version (`2.0.0`, separate from RustDesk's), the URL scheme, the
   platform, system, architecture and device name for the portal.
2. `links.dart`: `macpoolremote://signed-in` and `macpoolremote://paid`, taken before RustDesk's
   link handling; other links with the scheme are refused.
3. `connect_request.dart` and `rustdesk_bridge.dart`: "Connect" opens RustDesk's session window
   with the account's password as a shared password, which RustDesk does not store.
4. `foreground.dart`: the main window's focus, minimise and close as the machine list's active
   flag.
5. `file_stores.dart`, `macos_keychain.dart`, `windows_dpapi.dart`: the storage: login keychain
   (macOS) and DPAPI-encrypted files (Windows) for secrets, a JSON file for the cache. On macOS
   and Linux the files are made owner-only (0600, the secret directory 0700), also when they
   already existed with wider permissions (`owner_only.dart`, `chmod` through `dart:ffi`); no
   change on Windows. No new package: `dart:ffi` with the `ffi` and `win32` packages the app
   already depends on.
6. `title_bar.dart`: the window's drag area and (Windows) window buttons over the home.
7. `session_events.dart`, `session_report.dart`: the session windows' reports to the main window
   (a connection error, a login, the end of a session's tab), sent from two hooks the rebrand puts
   into RustDesk's `FfiModel.handleMsgBox` and `_RemotePageState.dispose`, over RustDesk's own
   inter-window call channel; RustDesk's dialogs in the session window stay as they are.
   `connectByCode` opens a session for a device code through RustDesk's `connect()`.
8. Android: `mobile_host_home.dart` (the app's home: system back to the background, edge to edge,
   the system's text size and the app's language for Material's texts, the app lifecycle as the
   list's active flag, the session page's reports in the same engine), `android_channel.dart`
   (the secret store encrypted with an Android Keystore key, the device name, "back to the
   background", over the app's existing method channel; the native side is
   `android/kotlin/MacPoolChannel.kt`), `android/res/xml/macpool_data_extraction_rules.xml`
   (MacPool's files stay out of backups and device transfers).
9. `host_app.dart`, `host_home.dart`: the process-wide state and the widget. The API client is
   built with a 15-second request timeout (`kMacPoolRequestTimeout`; the API layer's default
   stays 30), so that while the portal is unreachable a failed refresh is noticed sooner.

## Layout

| Path | Copied to (in the RustDesk tree) |
|---|---|
| `lib/macpool/` | `flutter/lib/macpool/` (the rebrand tool copies it for macOS, Windows and Android) |
| `android/kotlin/` | `flutter/android/app/src/main/kotlin/com/carriez/flutter_hbb/` (Android only) |
| `android/res/` | `flutter/android/app/src/main/res/` (Android only) |
| `test/macpool/` | `flutter/test/macpool/` |
| `tool/run_tests.sh` | not copied |

Files import each other as `package:flutter_hbb/macpool/...` (the RustDesk app's package name)
and use only packages the RustDesk tree already resolves: `http`, `crypto` for SHA-256, and
Flutter itself (`foundation` for `ChangeNotifier`, `widgets` and `material` for the UI); the host
glue also `ffi`, `win32`, `path`, `path_provider`, `url_launcher`, `window_manager`,
`window_size` and `get`, all direct dependencies of the app. `crypto` is currently only a transitive
dependency of the tree; it has to be added to `flutter/pubspec.yaml` before this code is built
into the app (until then `pkce.dart` silences the `depend_on_referenced_packages` lint). The same
goes for `fake_async` in the tests, which comes with `flutter_test`.

## Applying the overlay

For a build, `python3 rebrand/rebrand.py <rustdesk> macos` (or `windows`, `android`) copies
`lib/macpool` and mounts it. To look at the code in a tree by hand, copy the two directories:

```bash
cp -R client/lib/macpool  <rustdesk>/flutter/lib/macpool
cp -R client/test/macpool <rustdesk>/flutter/test/macpool
```

## Running the tests

The tests use `package:http/testing.dart`'s `MockClient` and `fake_async`; nothing goes to the
network and no test waits in real time.

```bash
RUSTDESK_SRC=<rustdesk> client/tool/run_tests.sh
```

`RUSTDESK_SRC` is the RustDesk checkout (the directory that contains `flutter/`), with its Dart
packages already fetched. The script copies the overlay in, runs
`flutter analyze --no-pub lib/macpool test/macpool` and `flutter test --no-pub test/macpool`, and
removes the copies afterwards, also when a step fails. Extra arguments go to `flutter test`;
`SKIP_ANALYZE=1` skips the analyzer. It refuses to run if `flutter/lib/macpool` or
`flutter/test/macpool` already exists in the tree (so not on a tree the 2.0 rebrand has been
applied to, which contains the overlay). The host files that import the app need the generated
bridge (`flutter/lib/generated_bridge.dart`); without it they are left out of the analysis, with
a notice. The tests never import them.
