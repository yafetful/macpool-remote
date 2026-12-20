#!/usr/bin/env python3
"""Rebrand a RustDesk 1.5.5 source tree as "MacPool Remote".

Usage:  python3 rebrand.py TREE PLATFORM        PLATFORM = macos | windows | android
        python3 rebrand.py TREE PLATFORM --check   (only report whether it is fully applied)

Python 3 standard library only; runs on macOS, Windows and Linux.

What it does: the common changes below plus the platform module rebrand_<PLATFORM>.py, then the
2.0 client module rebrand_client.py (copies the Dart overlay client/lib/macpool into the tree and
mounts it in the desktop app or the Android app; see client/INTEGRATION.md). Every edit
is an exact-text replacement or insertion against the upstream 1.5.5 sources; an edit that is
already in place is skipped, and an anchor that is neither in its original nor in its patched form
stops the run with an error (nothing is ever skipped silently). Asset files are copied over the
upstream ones each run.

When to run it, in each build (always on a clean `git checkout 1.5.5` with submodules):
  - macOS arm64 (flutter-build.yml `build-for-macOS`, aarch64): after "Patch RustDesk sources for
    Flutter 3.44" and the MIN_MACOS_VERSION sed edits, before `flutter pub get`, the bridge
    generation and build.py.
  - Windows (`build-for-windows-flutter`): after the checkout and, on arm64, after
    apply_flutter_3.44_source_patches.sh; before `flutter pub get` and build.py.
  - Android (`build-rustdesk-android`): after the checkout (and any 3.44 patch that build uses);
    before `flutter pub get`, the cargo ndk build and `flutter build apk`.
The changes do not touch src/flutter_ffi.rs, so the CI bridge artifacts stay valid.

Naming decision (see README.md in this directory): the internal name is the space-free "MacPoolRemote" (hbb_common
APP_NAME: config/log directories, IPC paths, launchd labels, Windows service/pipe names, URI scheme
"macpoolremote://", macOS executable); the user-visible name is "MacPool Remote" (APP_DISPLAY_NAME
in hbb_common, kAppDisplayName in Dart). Upstream itself refuses non [A-Za-z0-9_-] application
names for installation (src/platform/mod.rs validate_install_app_name), and several shell/AppleScript
snippets interpolate the name unquoted, so a space there is not safe.
"""
import importlib.util
import shutil
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent

# --- Brand constants (shared with the platform modules) ------------------------------------------
APP_NAME = "MacPoolRemote"  # internal name (hbb_common APP_NAME)
DISPLAY_NAME = "MacPool Remote"  # user-visible name
APP_ID = "io.macpool.remote"  # macOS bundle identifier, Android applicationId
URI_SCHEME = APP_NAME.lower()  # get_uri_prefix() = lowercase APP_NAME + "://"
RENDEZVOUS_SERVERS = ["g1.soland.cc:31116", "g2.soland.cc:31116", "g1.moltdrops.com:31116"]
RS_PUB_KEY = "bEkLufJwkSwz95aESiiw5Fw+iosGCp83HpejuO7GZno="
UPSTREAM_NOTE = f"{DISPLAY_NAME} is based on RustDesk (AGPL-3.0), https://github.com/rustdesk/rustdesk"

UPSTREAM_TAG = "1.5.5"

# Platforms that get the MacPool Remote 2.0 client (rebrand_client.py: the MacPool home in the main
# window or as the Android app's home, outgoing only).
CLIENT_PLATFORMS = ("macos", "windows", "android")


class RebrandError(Exception):
    pass


class Context:
    """Edit helpers handed to the platform modules. Paths are relative to the source tree and use
    forward slashes. Files are read and written as UTF-8 with their line endings preserved."""

    def __init__(self, tree, check_only=False, platform=None):
        self.tree = Path(tree).resolve()
        self.assets = HERE / "assets"
        self.check_only = check_only
        self.platform = platform  # macos / windows / android, for edits that differ by platform
        self.applied = 0
        self.already = 0
        self.pending = []
        # Brand constants, for the modules
        self.APP_NAME = APP_NAME
        self.DISPLAY_NAME = DISPLAY_NAME
        self.APP_ID = APP_ID
        self.URI_SCHEME = URI_SCHEME
        self.UPSTREAM_NOTE = UPSTREAM_NOTE

    # -- low level --
    def path(self, rel):
        p = self.tree / rel
        if not p.is_file():
            raise RebrandError(f"{rel}: file not found")
        return p

    def _read(self, rel):
        data = self.path(rel).read_bytes().decode("utf-8")
        crlf = "\r\n" in data
        return data.replace("\r\n", "\n"), crlf

    def _write(self, rel, text, crlf):
        if crlf:
            text = text.replace("\n", "\r\n")
        self.path(rel).write_bytes(text.encode("utf-8"))

    def _done(self, rel, what, changed):
        if changed:
            if self.check_only:
                self.pending.append(f"{rel}: {what}")
            else:
                self.applied += 1
        else:
            self.already += 1

    # -- edits --
    def replace(self, rel, old, new, count=1, what=None):
        """Replace exactly `count` occurrences of `old` with `new`. Already applied when `old` is
        gone and `new` occurs `count` times (when `new` contains `old`: when `new` occurs `count`
        times). Anything else is an error."""
        what = what or f"replace {old[:60]!r}"
        text, crlf = self._read(rel)
        n_old, n_new = text.count(old), text.count(new)
        if old in new:
            if n_new == count:
                return self._done(rel, what, False)
            if n_old == count and n_new == 0:
                if not self.check_only:
                    self._write(rel, text.replace(old, new), crlf)
                return self._done(rel, what, True)
        else:
            if n_old == 0 and n_new == count:
                return self._done(rel, what, False)
            if n_old == count:
                if not self.check_only:
                    self._write(rel, text.replace(old, new), crlf)
                return self._done(rel, what, True)
        raise RebrandError(
            f"{rel}: anchor not in the expected state for {what}: "
            f"found original {n_old}x, patched {n_new}x, expected {count}x"
        )

    def insert_after(self, rel, anchor, text_to_insert, what=None):
        """Insert `text_to_insert` right after the single occurrence of `anchor`."""
        self.replace(rel, anchor, anchor + text_to_insert, 1, what or f"insert after {anchor[:60]!r}")

    def insert_before(self, rel, anchor, text_to_insert, what=None):
        """Insert `text_to_insert` right before the single occurrence of `anchor`."""
        self.replace(rel, anchor, text_to_insert + anchor, 1, what or f"insert before {anchor[:60]!r}")

    def copy_tree(self, repo_rel, tree_rel):
        """Copy every file under <this repository>/<repo_rel> to <tree>/<tree_rel>, keeping the
        layout (the Dart overlay). Files only in the target are left alone; on a clean checkout
        there are none."""
        src_root = HERE.parent / repo_rel
        if not src_root.is_dir():
            raise RebrandError(f"overlay missing: {src_root}")
        for src in sorted(p for p in src_root.rglob("*") if p.is_file()):
            if "__pycache__" in src.parts:
                continue
            rel = src.relative_to(src_root).as_posix()
            dst = self.tree / tree_rel / rel
            same = dst.is_file() and dst.read_bytes() == src.read_bytes()
            if not same and not self.check_only:
                dst.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(src, dst)
            self._done(f"{tree_rel}/{rel}", f"copy {repo_rel}/{rel}", not same)

    def error(self, message):
        """An error that stops the run (for checks of the modules' own inputs)."""
        return RebrandError(message)

    def require(self, rel, text, what=None):
        """Fail unless `text` is present (a guard for assumptions other edits rely on)."""
        if text not in self._read(rel)[0]:
            raise RebrandError(f"{rel}: expected text not found: {what or text[:80]!r}")

    def copy(self, asset_rel, tree_rel, must_exist=True):
        """Copy assets/<asset_rel> over <tree>/<tree_rel>. With must_exist, the target has to
        exist upstream (guards against a moved file being re-added somewhere unused)."""
        src = self.assets / asset_rel
        dst = self.tree / tree_rel
        if not src.is_file():
            raise RebrandError(f"asset missing: {src}")
        if must_exist and not dst.is_file():
            raise RebrandError(f"{tree_rel}: target file not found")
        same = dst.is_file() and dst.read_bytes() == src.read_bytes()
        if not same and not self.check_only:
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(src, dst)
        self._done(tree_rel, f"copy {asset_rel}", not same)


def apply_common(ctx):
    cfg = "libs/hbb_common/src/config.rs"
    # Internal name: makes this a "custom client" in upstream's sense (is_custom_client() is
    # APP_NAME != "RustDesk"), which already turns off the update checks in the UI, keeps
    # "Powered by RustDesk" on the home page and moves config/log/IPC paths off RustDesk's.
    ctx.replace(
        cfg,
        'pub static ref APP_NAME: RwLock<String> = RwLock::new("RustDesk".to_owned());',
        f'pub static ref APP_NAME: RwLock<String> = RwLock::new("{APP_NAME}".to_owned());',
    )
    # Built-in ID servers (host:port; relay = port+1, NAT test = port-1) and their key, plus the
    # display name constant next to them.
    servers = ", ".join(f'"{s}"' for s in RENDEZVOUS_SERVERS)
    ctx.replace(
        cfg,
        'pub const RENDEZVOUS_SERVERS: &[&str] = &["rs-ny.rustdesk.com"];\n'
        'pub const RS_PUB_KEY: &str = "OeVuKk5nlHiXp+APNn0Y3pC1Iwpwn44JGqrQCsWqmBw=";\n',
        f"pub const RENDEZVOUS_SERVERS: &[&str] = &[{servers}];\n"
        f'pub const RS_PUB_KEY: &str = "{RS_PUB_KEY}";\n'
        "/// User-visible product name. APP_NAME stays the space-free internal name used for paths,\n"
        "/// IPC, service names and the URI scheme.\n"
        f'pub const APP_DISPLAY_NAME: &str = "{DISPLAY_NAME}";\n',
        what="servers, key and APP_DISPLAY_NAME",
    )

    # Never ask upstream for a new version: SOFTWARE_UPDATE_URL then stays empty, so no update
    # banner, no auto/root update and no manual "check for updates" ever offers official RustDesk.
    ctx.insert_after(
        "src/common.rs",
        "pub async fn do_check_software_update() -> hbb_common::ResultType<()> {\n",
        "    // MacPool Remote: updates never come from api.rustdesk.com / GitHub releases.\n"
        "    if true {\n"
        '        log::info!("software update check is disabled in this build");\n'
        "        return Ok(());\n"
        "    }\n",
        what="disable do_check_software_update",
    )

    # Translations: upstream swaps "RustDesk" for the custom client's name; use the display name
    ctx.replace(
        "src/lang.rs",
        "                let app_name = crate::get_app_name();\n"
        '                if !app_name.contains("RustDesk") {',
        "                let app_name = hbb_common::config::APP_DISPLAY_NAME.to_owned();\n"
        '                if !app_name.contains("RustDesk") {',
        what="translate() uses the display name",
    )

    # Tray tooltip (Windows/Linux/macOS desktop tray)
    ctx.replace(
        "src/tray.rs",
        '                "{} {}",\n                crate::get_app_name(),\n',
        '                "{} {}",\n                hbb_common::config::APP_DISPLAY_NAME,\n',
        what="tray tooltip (idle)",
    )
    ctx.replace(
        "src/tray.rs",
        '                "{} - {}\\n{}",\n                crate::get_app_name(),\n',
        '                "{} - {}\\n{}",\n                hbb_common::config::APP_DISPLAY_NAME,\n',
        what="tray tooltip (sessions)",
    )

    # 2FA: authenticator apps show the TOTP issuer ("<issuer> Connection")
    ctx.replace(
        "src/auth_2fa.rs",
        'const ISSUER: &str = "RustDesk";\n',
        f'const ISSUER: &str = "{DISPLAY_NAME}";\n',
        what="TOTP issuer",
    )

    # Dart: window titles and app title use the display name
    ctx.insert_before(
        "flutter/lib/common.dart",
        "String getWindowName({WindowType? overrideType}) {\n",
        "// MacPool Remote: user-visible product name (bind.mainGetAppNameSync() is the internal,\n"
        "// space-free name used for paths and printer names).\n"
        f"const String kAppDisplayName = '{DISPLAY_NAME}';\n\n",
        what="kAppDisplayName",
    )
    ctx.replace(
        "flutter/lib/common.dart",
        "String getWindowName({WindowType? overrideType}) {\n  final name = bind.mainGetAppNameSync();\n",
        "String getWindowName({WindowType? overrideType}) {\n  final name = kAppDisplayName;\n",
        what="window titles",
    )
    ctx.replace(
        "flutter/lib/main.dart",
        "              : bind.mainGetAppNameSync(),\n",
        "              : kAppDisplayName,\n",
        what="app title",
    )
    ctx.replace(
        "flutter/lib/mobile/pages/home_page.dart",
        "    return Text(bind.mainGetAppNameSync());\n",
        "    return Text(kAppDisplayName);\n",
        what="mobile home title",
    )

    # About (desktop settings and mobile dialog): say plainly that this is RustDesk-based; the
    # upstream copyright, licence text and links stay as they are.
    ctx.insert_after(
        "flutter/lib/desktop/pages/desktop_setting_page.dart",
        "                          Text(\n"
        "                            'Copyright © ${DateTime.now().toString().substring(0, 4)} Purslane Tech Pte. Ltd.\\n$license',\n"
        "                            style: const TextStyle(color: Colors.white),\n"
        "                          ),\n",
        "                          Text(\n"
        f"                            '{UPSTREAM_NOTE}',\n"
        "                            style: const TextStyle(color: Colors.white),\n"
        "                          ),\n",
        what="desktop About: based on RustDesk",
    )
    ctx.insert_after(
        "flutter/lib/mobile/pages/settings_page.dart",
        "      content: Wrap(direction: Axis.vertical, spacing: 12, children: [\n"
        "        Text('Version: $version'),\n",
        f"        Text('{UPSTREAM_NOTE}'),\n",
        what="mobile About: based on RustDesk",
    )

    # Icons and logos shared by the platforms
    for name in ("icon.png", "mac-icon.png", "32x32.png", "64x64.png", "128x128.png",
                 "128x128@2x.png", "icon.ico", "tray-icon.ico", "mac-tray-dark-x2.png",
                 "mac-tray-light-x2.png", "logo.svg", "scalable.svg"):
        ctx.copy(f"res/{name}", f"res/{name}")
    ctx.copy("flutter/assets/icon.svg", "flutter/assets/icon.svg")
    # Not in upstream: picked up by loadIcon() / the tray loader and loadLogo() (custom-client hooks)
    for name in ("icon.png", "logo.png", "logo_light.png", "logo_dark.png"):
        ctx.copy(f"flutter/assets/{name}", f"flutter/assets/{name}", must_exist=False)


def load_platform(platform):
    path = HERE / f"rebrand_{platform}.py"
    if not path.is_file():
        raise RebrandError(f"unknown platform {platform!r} (no {path.name})")
    spec = importlib.util.spec_from_file_location(f"rebrand_{platform}", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def main(argv):
    args = [a for a in argv if not a.startswith("--")]
    check_only = "--check" in argv
    if len(args) != 2:
        print(__doc__.split("\n\n")[1], file=sys.stderr)
        return 2
    tree, platform = args
    if platform == "client":
        print("error: 'client' is not a platform (it is applied with every platform)", file=sys.stderr)
        return 2
    ctx = Context(tree, check_only, platform)
    if not (ctx.tree / "libs/hbb_common/src/config.rs").is_file():
        print(f"error: {ctx.tree} is not a RustDesk tree with submodules", file=sys.stderr)
        return 1
    try:
        mod = load_platform(platform)
        apply_common(ctx)
        mod.apply(ctx)
        if platform in CLIENT_PLATFORMS:
            load_platform("client").apply(ctx)
    except RebrandError as e:
        print(f"error: {e}", file=sys.stderr)
        return 1
    if check_only:
        for p in ctx.pending:
            print("pending:", p)
        print(f"{len(ctx.pending)} pending, {ctx.already} in place")
        return 1 if ctx.pending else 0
    print(f"rebrand ({platform}): {ctx.applied} applied, {ctx.already} already in place")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
