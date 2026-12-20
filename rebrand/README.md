# The rebrand tool

`rebrand.py` turns a clean RustDesk 1.5.5 source tree into MacPool Remote. Python 3 standard
library only; runs on macOS, Windows and Linux.

```bash
python3 rebrand.py <tree> macos            # or windows / android
python3 rebrand.py <tree> macos --check    # only report whether everything is applied
```

Every edit is an exact-text replacement against the 1.5.5 sources. An edit already in place is
skipped; an anchor that is neither in its original nor in its patched form stops the run with an
error. `src/flutter_ffi.rs` is not touched, so the generated bridge is the same as upstream's.

## Files

- `rebrand.py`: entry point and the changes common to all platforms.
- `rebrand_macos.py`, `rebrand_windows.py`, `rebrand_android.py`: the per-platform parts. Their
  header comments list the decisions, what was left as upstream on purpose, and what is still open.
- `rebrand_client.py`: MacPool Remote 2.0, applied after the platform part for every platform.
  It copies the Dart overlay (`client/lib/macpool`, and for Android `client/android`) into the
  tree and mounts it in the desktop app or the Android app; see "2.0 client" below.
- `assets/`: the icons and logos that replace upstream's, and `assets/gen_assets.py`, which
  generates them from the MacPool mark (needs `rsvg-convert` and Pillow; the outputs are
  committed, so the rebrand itself needs neither).

## What changes

### Name

1. Internal name `MacPoolRemote`: the default of hbb_common's `APP_NAME`, which makes this a
   "custom client" in upstream's sense. Config and log directories, IPC paths, launchd labels,
   Windows service and pipe names, the URI scheme (`macpoolremote://`) and the macOS executable
   name follow it.
2. Display name `MacPool Remote`: `APP_DISPLAY_NAME` in Rust, `kAppDisplayName` in Dart. Used for
   translated texts, window titles, tray tooltips, the macOS "Quit" menu item, the mobile home
   title and the macOS bundle name.
3. Why two names: upstream accepts only `[A-Za-z0-9_-]` in an application name at install time,
   several shell and AppleScript snippets interpolate the name unquoted, and a URI scheme cannot
   contain a space.

### Identifiers

1. macOS: bundle id `io.macpool.remote`, URL scheme `macpoolremote`. The organisation prefix
   `com.carriez` in the config directory and launchd labels stays, because upstream hard-codes it
   in some places and reads it from a variable in others.
2. Android: applicationId `io.macpool.remote`; the Gradle namespace and Kotlin package stay.
3. Windows: exe, service, registry keys, URL protocol and install directory are named after
   `MacPoolRemote`.

### Servers, updates, About

1. Built-in ID servers and public key (see `rebrand.py`). Relay and NAT-test ports are the ID
   port +1 and -1, as upstream derives them.
2. `do_check_software_update()` returns at once, so nothing asks upstream for a newer version.
3. The About page gains the line "MacPool Remote is based on RustDesk (AGPL-3.0),
   https://github.com/rustdesk/rustdesk". Upstream's copyright line, licence text, website and
   privacy links, and the "Powered by RustDesk" note on the home page stay.
4. The TOTP issuer name for two-factor authentication becomes "MacPool Remote".

### 2.0 client (macOS, Windows and Android)

Details, the reasons and what is verified: [client/INTEGRATION.md](../client/INTEGRATION.md).

1. The main window's home tab shows the MacPool home instead of RustDesk's home page; upstream's
   tab bar is hidden while it is the only tab (the home draws its own title bar). Session windows
   are unchanged.
2. `macpoolremote://` links go to the MacPool home first; RustDesk's own link actions are not
   offered.
3. Built-in "outgoing only" settings in `libs/hbb_common/src/config.rs` (controller only, no
   RustDesk account or address book, no server fields, no "Switch sides", no API server).
   `hbb_common` compiles with it; the app has not been built with it yet.
4. Two debug prints no longer print a session window's arguments (they carry the password).
5. The Flutter app version (bundle and file version) is 2.0.0; `Cargo.toml` keeps 1.5.5, which is
   what peers see. `APP_VERSION` in `rebrand_client.py` is the one place to change it (the run
   stops if the overlay's `kMacPoolAppVersion` says something else).
6. Windows: the shipped exe is the installer under any file name; the install page links
   MacPool's terms and privacy policy and offers no printer; "Apps & features" shows 2.0.0; a
   controller-only install sets no machine-wide Ctrl+Alt+Del policy and shows no tray icon.
   Not compiled or run yet (the Rust edits are in `src/platform/windows.rs`, `src/lang/cn.rs`
   and the packer `libs/portable`).
7. Android: the MacPool home is the app's home (RustDesk's mobile session page stays); the
   manifest declares no screen-sharing service, overlay window, accessibility service or boot
   receiver, none of their permissions and no camera; MacPool's files are kept out of backups and
   device transfers and its secrets are encrypted with an Android Keystore key; one activity
   instance receives the links; `versionName` 2.0.0, `versionCode` 2074 (arm64-v8a) / 4074
   (x86_64), above the 1.5.5 APKs. Built into release APKs, not run on a device yet.

## Upstream addresses still in the program

| Address | When it is contacted |
|---|---|
| `api.rustdesk.com/version/latest` | Never: the string is still in the binary, the update check is disabled |
| `admin.rustdesk.com` | 1.5.5 builds: only if the user signs in to an account or uses the address book without setting an API server. 2.0 client: never (no account, no address book, empty API server; not yet verified in a build) |
| Public STUN servers (Cloudflare, Google, antisip, Nextcloud) | NAT test at start-up and on network changes, as upstream |
| `rustdesk.com` pages | Only when the user clicks a link (About, help, privacy) |
| `rs-ny.rustdesk.com` and upstream's key | Replaced; not in the binary |
