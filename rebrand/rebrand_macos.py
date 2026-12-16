"""macOS part of the MacPool Remote rebrand (called by rebrand.py; see its header for when to run).

Result: "MacPool Remote.app" (bundle id io.macpool.remote) whose executable is "MacPoolRemote".
Upstream ties three things to APP_NAME on macOS: the bundle path /Applications/<APP_NAME>.app,
the executable name Contents/MacOS/<APP_NAME> (checked by the IPC peer authorisation in
src/ipc/auth.rs) and the launchd labels/plists. The executable and labels keep the space-free
APP_NAME; only the bundle directory carries the display name, through get_app_bundle_name() at the
places that build /Applications/<name>.app outside the (disabled) self-update code.

Left as upstream on purpose:
  - ORG stays "com.carriez": write_plists() and the install/uninstall scripts hard-code
    "com.carriez.<APP_NAME>_service/_server" while other code uses ORG; changing ORG would split
    them. Config: ~/Library/Preferences/com.carriez.MacPoolRemote, logs: ~/Library/Logs/MacPoolRemote.
  - The Swift module stays "RustDesk" (PRODUCT_MODULE_NAME), because MainMenu.xib binds
    AppDelegate/MainFlutterWindow with customModule="RustDesk".
  - The self-update code paths (update_me*, update_from_dmg, update.scpt) still build
    /Applications/<APP_NAME>.app; they are unreachable because the update check is disabled.
"""


def apply(ctx):
    # Xcode: bundle name (= user-visible name), executable, module name, bundle id
    ctx.replace(
        "flutter/macos/Runner/Configs/AppInfo.xcconfig",
        "PRODUCT_NAME = RustDesk\n",
        f"PRODUCT_NAME = {ctx.DISPLAY_NAME}\n"
        "// MacPool Remote: the executable keeps the space-free internal name (APP_NAME), which the\n"
        "// IPC peer check and launchd plists expect; the Swift module keeps upstream's name, which\n"
        "// MainMenu.xib refers to.\n"
        f"EXECUTABLE_NAME = {ctx.APP_NAME}\n"
        "PRODUCT_MODULE_NAME = RustDesk\n",
        what="PRODUCT_NAME / EXECUTABLE_NAME / PRODUCT_MODULE_NAME",
    )
    ctx.replace(
        "flutter/macos/Runner/Configs/AppInfo.xcconfig",
        "PRODUCT_BUNDLE_IDENTIFIER = com.carriez.flutterHbb\n",
        f"PRODUCT_BUNDLE_IDENTIFIER = {ctx.APP_ID}\n",
    )
    # The Runner target sets the bundle id itself in its Debug/Profile/Release configurations
    ctx.replace(
        "flutter/macos/Runner.xcodeproj/project.pbxproj",
        "PRODUCT_BUNDLE_IDENTIFIER = com.carriez.rustdesk;",
        f"PRODUCT_BUNDLE_IDENTIFIER = {ctx.APP_ID};",
        count=3,
    )

    # Info.plist: display name, URL scheme (get_uri_prefix() = lowercase APP_NAME)
    plist = "flutter/macos/Runner/Info.plist"
    ctx.insert_after(
        plist,
        "\t<key>CFBundleName</key>\n\t<string>$(PRODUCT_NAME)</string>\n",
        f"\t<key>CFBundleDisplayName</key>\n\t<string>{ctx.DISPLAY_NAME}</string>\n",
        what="CFBundleDisplayName",
    )
    ctx.replace(
        plist,
        "\t\t\t<key>CFBundleURLName</key>\n\t\t\t<string>com.carriez.rustdesk</string>\n",
        f"\t\t\t<key>CFBundleURLName</key>\n\t\t\t<string>{ctx.APP_ID}</string>\n",
    )
    ctx.replace(
        plist,
        "\t\t\t\t<string>rustdesk</string>\n",
        f"\t\t\t\t<string>{ctx.URI_SCHEME}</string>\n",
        what="URL scheme",
    )

    # App icon
    ctx.copy("macos/AppIcon.icns", "flutter/macos/Runner/AppIcon.icns")

    # build.py copies the `service` binary into the bundle by its name
    ctx.replace(
        "build.py",
        "    system2('cp -rf ../target/release/service ./build/macos/Build/Products/Release/RustDesk.app/Contents/MacOS/')\n",
        f"    system2('cp -rf ../target/release/service \"./build/macos/Build/Products/Release/{ctx.DISPLAY_NAME}.app/Contents/MacOS/\"')\n",
        what="build.py service copy",
    )

    # Bundle directory name, separate from APP_NAME
    ctx.insert_after(
        "src/common.rs",
        "#[cfg(target_os = \"macos\")]\n"
        "pub fn get_full_name() -> String {\n"
        "    format!(\n"
        '        "{}.{}",\n'
        "        hbb_common::config::ORG.read().unwrap(),\n"
        "        hbb_common::config::APP_NAME.read().unwrap(),\n"
        "    )\n"
        "}\n",
        "\n"
        "/// Name of the app bundle directory, /Applications/<name>.app. MacPool Remote: the bundle\n"
        "/// carries the display name (with its space); the executable inside keeps APP_NAME.\n"
        "#[cfg(target_os = \"macos\")]\n"
        "pub fn get_app_bundle_name() -> String {\n"
        "    hbb_common::config::APP_DISPLAY_NAME.to_owned()\n"
        "}\n",
        what="get_app_bundle_name()",
    )
    old_path = 'format!("/Applications/{}.app", crate::get_app_name())'
    new_path = 'format!("/Applications/{}.app", crate::get_app_bundle_name())'
    ctx.replace("src/platform/macos.rs", old_path, new_path, count=2,
                what="bundle path in is_installed() / uninstall relaunch")
    ctx.replace("src/ipc.rs", old_path, new_path, count=1, what="bundle path in ipc relaunch")
    ctx.replace(
        "src/ipc/auth.rs",
        '        "/Applications/{}.app/Contents/MacOS/{}",\n'
        "        crate::get_app_name(),\n"
        "        crate::get_app_name()\n",
        '        "/Applications/{}.app/Contents/MacOS/{}",\n'
        "        crate::get_app_bundle_name(),\n"
        "        crate::get_app_name()\n",
        what="installed GUI path in the IPC peer check",
    )
    # launchd plist templates: correct_app_name() later turns the remaining "RustDesk"/"rustdesk"
    # (labels, executable, log names) into APP_NAME; the bundle directory is set here.
    for name in ("agent.plist", "daemon.plist"):
        ctx.replace(
            f"src/platform/privileges_scripts/{name}",
            "/Applications/RustDesk.app/",
            f"/Applications/{ctx.DISPLAY_NAME}.app/",
            count=2,
            what=f"bundle path in {name}",
        )

    # App menu (Rust-built menu bar on macOS)
    ctx.replace(
        "src/platform/delegate.rs",
        '            &format!("Quit {}", crate::get_app_name()),\n',
        '            &format!("Quit {}", hbb_common::config::APP_DISPLAY_NAME),\n',
        what="Quit menu item",
    )
