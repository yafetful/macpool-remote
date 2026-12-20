"""Android part of the MacPool Remote rebrand (called by rebrand.py; see its header for when to run).

Built into the release APKs (arm64-v8a, x86_64) of 2026-12-16; see BUILD.md at the top of the
repository.

Result: an APK with applicationId io.macpool.remote and label "MacPool Remote", which installs
next to official RustDesk (com.carriez.flutter_hbb), opens macpoolremote:// links (the scheme the
Rust side reports through get_uri_prefix() = lowercase APP_NAME), and uses the MacPool icons.
Version: upstream's, unchanged: versionName 1.5.5 and versionCode 73 from flutter/pubspec.yaml
(1.5.5+73); `flutter build apk --split-per-abi` turns that into 2073 (arm64-v8a) and 4073
(x86_64), as in upstream's own APKs. The 2.0 client module (rebrand_client.py, applied after this
one) changes the version to 2.0.0+74 (versionCode 2074 / 4074) and makes the manifest controller
only; see client/INTEGRATION.md, part 2.

Decisions:
  1. Only applicationId changes; the Gradle namespace, the manifest `package` attributes (main,
     debug, profile) and the Kotlin package com.carriez.flutter_hbb stay. Since AGP 7 the
     namespace (R class, BuildConfig, relative component names like ".MainService") is separate
     from the applicationId (the installed identity), so no source move is needed. Nothing reads
     the package name as a literal at runtime: Kotlin uses context.packageName, JNI natives are
     bound through ffi.FFI (the CI step "Check JNI natives are in ffi.FFI" forbids com/carriez in
     the Rust sources), and the Dart package flutter_hbb and the method channel names are
     internal.
  2. Identifiers that must be unique per app: the app's own manifest has no <provider> and no
     <permission>; the ones the libraries merge in are built from ${applicationId} and follow it
     (checked in the built APK's merged manifest: providers io.macpool.remote.androidx-startup
     and io.macpool.remote.flutter.image_provider, permission
     io.macpool.remote.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION). The custom broadcast action DEBUG_BOOT_COMPLETED (an adb-only debug aid
     on an exported receiver) is changed to io.macpool.remote.DEBUG_BOOT_COMPLETED, so a
     broadcast for one app does not start the other's service.
  3. User-visible strings: app label, accessibility service label and description (shown in
     Settings > Accessibility), foreground-service subtype text (shown to Play review), the
     notification title, the notification channel name/description (Settings > Notifications),
     the "is Open" toast after boot. The channel id "RustDesk" is per-app and stays. Texts that
     go through translate() ("Show RustDesk" in the overlay menu, "Keep RustDesk background
     service", "RustDesk storage", "About RustDesk", permission tips) are mapped to the display
     name by the common part (src/lang.rs).
  4. Icons: legacy and round launcher PNGs, adaptive foreground, status-bar icon (ic_stat_logo)
     and the background colour are replaced. Upstream's adaptive icon reuses the foreground as
     <monochrome>; our foreground is only the white dot on the blue background layer, so the
     themed icon would show a dot. The new ic_launcher_monochrome.png (full silhouette) is
     copied into every mipmap density and the two adaptive-icon XMLs point at it.
  5. The overlay button shown while the screen is shared (res/drawable/floating_window.xml) is
     assets/android/floating_window.xml: upstream's layout (white disc, mark centred) with the
     48-unit MacPool mark (SQUARE_48 / DOT_48 of assets/gen_assets.py, scaled 0.6). It is
     written by hand from those constants; gen_assets.py does not generate it.

Build-side notes (handled by the build, see BUILD.md, not here): the release is built with
upstream's CI edit (signingConfigs.release -> debug) and then re-signed with our own key; output
files are named MacPoolRemote-1.5.5-<abi>.apk; librustdesk.so and System.loadLibrary("rustdesk")
are internal and stay.

Still open:
  1. Upstream links in mobile settings (flutter/lib/mobile/pages/settings_page.dart, shared Dart,
     the common part's file): `launchUrlString('https://rustdesk.com/privacy.html')` and the
     About dialog's `https://rustdesk.com/` / `Text('rustdesk.com')`. User-initiated only.
  2. Remaining "rustdesk" strings judged not user-visible: the virtual display name
     "RustDeskVD" (MainService.kt), exported log/temp file names "rustdesk-<ts>-*.txt",
     ".rustdesk-import-*", DocumentStorage TREE_ROOT "/@rustdesk/tree/", wake lock tag
     "rustdesk:wakelock", the notification channel id "RustDesk".
  3. Store metadata: fastlane/metadata/android (F-Droid listing) is RustDesk's; not used by the
     build.
  4. Test on a device that has official RustDesk installed: both apps install and run, the
     accessibility service and notification channel show "MacPool Remote", a macpoolremote://
     link opens MacPool Remote and a rustdesk:// link still opens RustDesk, themed icon
     (Android 13+) shows the full mark, the overlay button shows the MacPool mark.
"""

DENSITIES = ("mdpi", "hdpi", "xhdpi", "xxhdpi", "xxxhdpi")
RES = "flutter/android/app/src/main/res"
KT = "flutter/android/app/src/main/kotlin/com/carriez/flutter_hbb"


def apply(ctx):
    # -- Installed identity (decision 1): applicationId only; namespace/package stay --
    ctx.replace(
        "flutter/android/app/build.gradle",
        '        applicationId "com.carriez.flutter_hbb"\n',
        "        // MacPool Remote: own identity next to official RustDesk. The namespace above and\n"
        "        // the Kotlin package stay com.carriez.flutter_hbb (internal only).\n"
        f'        applicationId "{ctx.APP_ID}"\n',
        what="applicationId",
    )

    # -- Manifest: app label, accessibility service label, deep-link scheme --
    manifest = "flutter/android/app/src/main/AndroidManifest.xml"
    ctx.replace(
        manifest,
        '        android:label="RustDesk"\n',
        f'        android:label="{ctx.DISPLAY_NAME}"\n',
        what="application label",
    )
    ctx.replace(
        manifest,
        '            android:label="RustDesk Input"\n',
        f'            android:label="{ctx.DISPLAY_NAME} Input"\n',
        what="accessibility service label",
    )
    ctx.replace(
        manifest,
        '                <data android:scheme="rustdesk" />\n',
        f'                <data android:scheme="{ctx.URI_SCHEME}" />\n',
        what="deep-link scheme",
    )

    # -- strings.xml --
    strings = f"{RES}/values/strings.xml"
    ctx.replace(
        strings,
        '    <string name="app_name">RustDesk</string>\n',
        f'    <string name="app_name">{ctx.DISPLAY_NAME}</string>\n',
        what="app_name string",
    )
    ctx.replace(
        strings,
        "virtual touch, when RustDesk screen sharing is established</string>\n",
        f"virtual touch, when {ctx.DISPLAY_NAME} screen sharing is established</string>\n",
        what="accessibility service description",
    )
    ctx.replace(
        strings,
        '<string name="foreground_service_special_use_subtype">Keeps the RustDesk remote desktop host available',
        f'<string name="foreground_service_special_use_subtype">Keeps the {ctx.DISPLAY_NAME} host available',
        what="foreground service subtype text",
    )

    # -- Kotlin: notification title, notification channel, boot toast --
    ctx.replace(
        f"{KT}/MainService.kt",
        'const val DEFAULT_NOTIFY_TITLE = "RustDesk"\n',
        f'const val DEFAULT_NOTIFY_TITLE = "{ctx.DISPLAY_NAME}"\n',
        what="notification title",
    )
    ctx.replace(
        f"{KT}/MainService.kt",
        '            val channelName = "RustDesk Service"\n',
        f'            val channelName = "{ctx.DISPLAY_NAME} Service"\n',
        what="notification channel name",
    )
    ctx.replace(
        f"{KT}/MainService.kt",
        '                description = "RustDesk Service Channel"\n',
        f'                description = "{ctx.DISPLAY_NAME} Service Channel"\n',
        what="notification channel description",
    )
    ctx.replace(
        f"{KT}/BootReceiver.kt",
        '            Toast.makeText(context, "RustDesk is Open", Toast.LENGTH_LONG).show()\n',
        f'            Toast.makeText(context, "{ctx.DISPLAY_NAME} is Open", Toast.LENGTH_LONG).show()\n',
        what="boot toast",
    )

    # -- Debug boot action: an app-specific action string, so an adb broadcast meant for one app
    #    does not also start the other one's service (decision 2) --
    debug_action_old = "com.carriez.flutter_hbb.DEBUG_BOOT_COMPLETED"
    debug_action_new = f"{ctx.APP_ID}.DEBUG_BOOT_COMPLETED"
    ctx.replace(
        manifest,
        f'                <action android:name="{debug_action_old}" />\n',
        f'                <action android:name="{debug_action_new}" />\n',
        what="debug boot action (manifest)",
    )
    ctx.replace(
        f"{KT}/BootReceiver.kt",
        f'const val DEBUG_BOOT_COMPLETED = "{debug_action_old}"\n',
        f'const val DEBUG_BOOT_COMPLETED = "{debug_action_new}"\n',
        what="debug boot action (BootReceiver.kt)",
    )

    # -- Overlay button shown while sharing the screen: MacPool mark instead of RustDesk's --
    ctx.copy("android/floating_window.xml", f"{RES}/drawable/floating_window.xml")

    # -- Icons (decision 4) --
    for d in DENSITIES:
        for name in ("ic_launcher", "ic_launcher_round", "ic_launcher_foreground", "ic_stat_logo"):
            ctx.copy(f"android/mipmap-{d}/{name}.png", f"{RES}/mipmap-{d}/{name}.png")
        # New file: the themed-icon silhouette
        ctx.copy(
            f"android/mipmap-{d}/ic_launcher_monochrome.png",
            f"{RES}/mipmap-{d}/ic_launcher_monochrome.png",
            must_exist=False,
        )
    ctx.copy("android/ic_launcher_background.xml", f"{RES}/values/ic_launcher_background.xml")
    for name in ("ic_launcher.xml", "ic_launcher_round.xml"):
        ctx.replace(
            f"{RES}/mipmap-anydpi-v26/{name}",
            '    <monochrome android:drawable="@mipmap/ic_launcher_foreground"/>\n',
            '    <monochrome android:drawable="@mipmap/ic_launcher_monochrome"/>\n',
            what=f"themed icon in {name}",
        )

    # Still open (see the module docstring): the rustdesk.com links in
    # flutter/lib/mobile/pages/settings_page.dart (shared Dart, the common part's file).
