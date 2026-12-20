"""Windows part of the MacPool Remote rebrand (called by rebrand.py; see its header for when to run).

Status: compiled into the x86_64 Flutter build and packed into the single-file exe on a Windows 11
x64 machine (2026-12-16). The portable start has been run and used for sessions; install,
uninstall, upgrade and side-by-side operation with an official RustDesk are NOT verified. arm64
has not been built. The MSI is not supported (below).

Result: MacPoolRemote.exe (Flutter runner, BINARY_NAME) whose version info says "MacPool Remote"
(company "MacPool"), with the new icon; installed by its own EXE installer as
C:\\Program Files\\MacPoolRemote\\MacPoolRemote.exe, service "MacPoolRemote" (display name
"MacPool Remote Service"), pipes \\\\.\\pipe\\MacPoolRemote\\..., config under %APPDATA%\\MacPoolRemote,
ARP entry HKLM\\...\\Uninstall\\MacPoolRemote ("MacPool Remote", publisher "MacPool"), URL protocol
macpoolremote: (HKCR\\macpoolremote, HKCR\\.macpoolremote), firewall rules "MacPoolRemote Service",
startup shortcut "MacPoolRemote Tray.lnk", printer/port "MacPoolRemote Printer", privacy-mode broker
RuntimeBroker_macpoolremote.exe, portable extraction to %LOCALAPPDATA%\\macpoolremote. Most of these
already follow APP_NAME upstream (crate::get_app_name()); this module covers the rest.
With the 2.0 client (rebrand_client.py, applied after this module) the client is controller only,
so its installer creates no service, startup shortcut or printer and does not set
SoftwareSASGeneration; what it does write is listed in client/INTEGRATION.md, section 12.

Goal for the Windows-only edits: MacPool Remote and an official RustDesk can be installed side by
side, and neither installer/uninstaller touches the other's files, services, drivers or registry.

Decisions (the draft's open points):
  1. Exe name = APP_NAME ("MacPoolRemote.exe") through BINARY_NAME. The portable packer extracts
     to %LOCALAPPDATA%\\<exe stem>, try_kill_rustdesk_main_window_process() matches <APP_NAME>.exe and
     the install-time rename becomes a no-op.
  2. Single instance / URI forwarding find the main window by title; titles carry the display
     name (kAppDisplayName), so the runner's FindWindowW, its initial title (get_rustdesk_app_name)
     and core_main's send_message_to_hnwd use APP_DISPLAY_NAME.
  3. Shortcut file names stay "MacPoolRemote.lnk", "Uninstall MacPoolRemote.lnk",
     "MacPoolRemote Tray.lnk" and the start menu folder "MacPoolRemote" (not "MacPool Remote").
     They already differ from RustDesk's, so there is no collision; the names are built from
     app_name at about a dozen create/copy/delete sites (install_me, get_uninstall, update_me, the
     tray-shortcut helpers, get_create_service), and a site missed in an untested install path
     would leave stale shortcuts or a second tray autostart. Cosmetic only; revisit after an
     install test.
  4. Publisher / company: ARP Publisher and the version-info CompanyName of the runner and of the
     packer are "MacPool". LegalCopyright stays upstream's notice verbatim (the code is RustDesk's;
     the About page carries the "based on RustDesk" line from the common part).
  5. Shared drivers and certificate: the printer driver ("RustDesk v4 Printer Driver"), the Amyuni
     virtual display driver (usbmmidd) and the old WDK test certificate are machine-wide and shared
     with an official RustDesk. Upstream's EXE uninstall (which install_me also runs first) removes
     all three. Here: get_uninstall no longer runs --uninstall-cert or --uninstall-amyuni-idd, and
     remote_printer no longer uninstalls the shared printer driver (install reuses an installed
     driver instead of uninstall+reinstall; uninstall deletes only our printer and port). Cost: when
     MacPool Remote was the only user, the driver package / usbmmidd device stay after uninstall.
  6. Privacy-mode broker renamed to RuntimeBroker_macpoolremote.exe (library and portable packer),
     so `taskkill /F /IM <broker>` on install/uninstall/portable start no longer kills an official
     RustDesk's RuntimeBroker_rustdesk.exe. WindowInjection.dll does not depend on the host name.
  7. Temp cleanup at startup (try_remove_temp_update_files) deleted %TEMP%\\rustdesk-*.exe/.msi and
     rustdesk_install_*.bat, i.e. an official RustDesk's downloads; it now matches
     <lowercase APP_NAME>- / _install_ only.
  8. Legacy Inno Setup key {54E86BC2-...}_is1 (official RustDesk <= 1.1.x) replaced by a GUID of our
     own (uuid5(DNS, "remote.macpool.io")), so install/uninstall never adopt and delete that install.
  9. Service display names (normal and the transient --import-config service) use the display name.

Left as upstream on purpose:
  - Privacy window class/title "RustDeskPrivacyWindow[Class]": hard-coded in WindowInjection.dll
    (RustDeskTempTopMostWindow); see "remaining collisions".
  - Driver names/paths (RustDeskPrinterDriver, usbmmidd, RustDeskIddDriver): they must match the
    downloaded, signed driver packages.
  - Flutter method channel "org.rustdesk.rustdesk/host", librustdesk.dll, the packer's data.bin
    identifier and RUSTDESK_APPNAME env key: internal, never seen by users or shared on disk.
  - Update code paths (verified_update, update_me, C:\\ProgramData\\RustDesk\\RustDeskCustomClientStaging,
    rustdesk-verified-*): unreachable, do_check_software_update() is disabled in the common part.
  - Sciter-only paths (%LOCALAPPDATA%\\rustdesk-sciter): not compiled into the Flutter build.
  - SoftwareSASGeneration policy value: set by both installers, removed by neither; same value.

Remaining collisions with an official RustDesk on the same PC (not fixable here):
  - Both use the same shared drivers; with this module neither of our install/uninstall removes
    them, but an official RustDesk's uninstall still removes the printer driver / usbmmidd / test
    cert that MacPool Remote may be using.
  - Privacy mode (topmost-window implementation) finds its windows by the class/title above; if both
    products run privacy mode at the same time, each may count the other's windows.
  - The Flutter window class FLUTTER_RUNNER_WIN32_WINDOW is shared; lookups also match the title,
    which differs ("MacPool Remote" vs "RustDesk").

MSI: not supported by this module (res/msi is untouched and the workflow's MSI steps are not used).
It would need: preprocess.py --app-name MacPoolRemote -m MacPool, a display-name define for
Package Name and shortcuts, ARP links (g_arpsystemcomponent), and the broker name in
Package/Components/RustDesk.wxs and CustomActions/CustomActions.cpp.

Workflow (build-for-windows-flutter) steps that name rustdesk.exe and need adapting (see BUILD.md):
the packer call (`generate.py -e
../../rustdesk/MacPoolRemote.exe`), the output file name (MacPoolRemote-<ver>-<arch>.exe instead of
rustdesk-<ver>-<arch>.exe), "Verify Windows Flutter version" (.\\rustdesk\\MacPoolRemote.exe),
the MSI and template steps (drop). build.py's non --skip-portable-pack path is patched below.

When to run: after the checkout (on arm64 after apply_flutter_3.44_source_patches.sh, which edits
none of the files touched here), before `flutter pub get` and build.py.
"""

# Publisher / company name in the version resources and the ARP entry
PUBLISHER = "MacPool"


def apply(ctx):
    # -- Icon embedded in the exe (window, taskbar, shortcuts, ARP) --
    ctx.copy("windows/app_icon.ico", "flutter/windows/runner/resources/app_icon.ico")

    # -- Exe name = APP_NAME (decision 1) --
    ctx.replace(
        "flutter/windows/CMakeLists.txt",
        'set(BINARY_NAME "rustdesk")\n',
        "# MacPool Remote: the exe is named after APP_NAME (portable extraction dir, MSI, process\n"
        "# matching all derive from it).\n"
        f'set(BINARY_NAME "{ctx.APP_NAME}")\n',
        what="BINARY_NAME",
    )
    # build.py's portable-pack path (not used with --skip-portable-pack) names the exe
    ctx.replace(
        "build.py",
        "        f'python3 ./generate.py -f ../../{flutter_build_dir_2} -o . -e ../../{flutter_build_dir_2}/rustdesk.exe')\n",
        "        f'python3 ./generate.py -f ../../{flutter_build_dir_2} -o . -e ../../{flutter_build_dir_2}/"
        + ctx.APP_NAME
        + ".exe')\n",
        what="build.py generate.py exe name",
    )

    # -- Version resource of the exe --
    rc = "flutter/windows/runner/Runner.rc"
    ctx.replace(
        rc,
        '            VALUE "FileDescription", "RustDesk Remote Desktop" "\\0"\n',
        f'            VALUE "FileDescription", "{ctx.DISPLAY_NAME}" "\\0"\n',
        what="Runner.rc FileDescription",
    )
    ctx.replace(
        rc,
        '            VALUE "InternalName", "rustdesk" "\\0"\n',
        f'            VALUE "InternalName", "{ctx.APP_NAME}" "\\0"\n',
        what="Runner.rc InternalName",
    )
    ctx.replace(
        rc,
        '            VALUE "OriginalFilename", "rustdesk.exe" "\\0"\n',
        f'            VALUE "OriginalFilename", "{ctx.APP_NAME}.exe" "\\0"\n',
        what="Runner.rc OriginalFilename",
    )
    ctx.replace(
        rc,
        '            VALUE "ProductName", "RustDesk" "\\0"\n',
        f'            VALUE "ProductName", "{ctx.DISPLAY_NAME}" "\\0"\n',
        what="Runner.rc ProductName",
    )

    # -- Single instance / URI dispatch find the main window by its title (decision 2) --
    # Runner: initial window title and FindWindowW() lookup
    ctx.replace(
        "src/flutter.rs",
        "    let name = crate::platform::wide_string(&crate::get_app_name());\n",
        "    // MacPool Remote: the runner uses this as the main window title and to find a running\n"
        "    // instance; Flutter sets the title to the display name (kAppDisplayName), so match it.\n"
        "    let name = crate::platform::wide_string(hbb_common::config::APP_DISPLAY_NAME);\n",
        what="get_rustdesk_app_name() returns the display name",
    )
    ctx.replace(
        "flutter/windows/runner/main.cpp",
        '  std::wstring app_name = L"RustDesk";\n',
        f'  std::wstring app_name = L"{ctx.DISPLAY_NAME}";\n',
        what="runner fallback window title",
    )
    # A second process forwards macpoolremote:// links to the window with that title
    ctx.replace(
        "src/core_main.rs",
        "            &crate::platform::FLUTTER_RUNNER_WIN32_WINDOW_CLASS,\n"
        "            &crate::get_app_name(),\n",
        "            &crate::platform::FLUTTER_RUNNER_WIN32_WINDOW_CLASS,\n"
        "            // MacPool Remote: window titles carry the display name\n"
        "            hbb_common::config::APP_DISPLAY_NAME,\n",
        what="uni-link forwarding window title",
    )

    win = "src/platform/windows.rs"
    # -- Legacy Inno Setup key of official RustDesk must never be taken as ours (decision 4) --
    ctx.replace(
        win,
        'const IS1: &str = "{54E86BC2-6C85-41F3-A9EB-1A94AC9B1F93}_is1";\n',
        "// MacPool Remote: upstream's value is official RustDesk's old Inno Setup key; matching it\n"
        "// would make install/uninstall remove that RustDesk installation. Never written by anyone.\n"
        'const IS1: &str = "{8349C53D-ABF2-58B4-9BB4-15B98850AEB6}_is1";\n',
        what="IS1 legacy uninstall key",
    )

    # -- Add/Remove Programs display name (EXE installer) --
    ctx.replace(
        win,
        'reg add {subkey} /f /v DisplayName /t REG_SZ /d \\"{app_name}\\"\n',
        'reg add {subkey} /f /v DisplayName /t REG_SZ /d \\"{display_name}\\"\n',
        what="ARP DisplayName",
    )
    ctx.insert_after(
        win,
        "        display_icon = shortcut_icon_location.as_deref().unwrap_or(exe.as_str()),\n",
        "        display_name = hbb_common::config::APP_DISPLAY_NAME,\n",
        what="ARP DisplayName format argument",
    )

    # -- Service display name (services.msc); the service name itself stays APP_NAME --
    ctx.replace(
        win,
        'sc create {app_name} binpath= \\"\\\\\\"{exe}\\\\\\" --service\\" start= auto DisplayName= \\"{app_name} Service\\"\n'
        "sc start {app_name}\n"
        '",\n'
        "    app_name = crate::get_app_name())\n",
        'sc create {app_name} binpath= \\"\\\\\\"{exe}\\\\\\" --service\\" start= auto DisplayName= \\"{display_name} Service\\"\n'
        "sc start {app_name}\n"
        '",\n'
        "    app_name = crate::get_app_name(),\n"
        "    display_name = hbb_common::config::APP_DISPLAY_NAME)\n",
        what="service DisplayName",
    )

    # -- Caption of the message box that shows CLI output (e.g. --help, --version) --
    ctx.replace(
        win,
        '    let caption = "RustDesk Output"\n',
        '    let caption = format!("{} Output", hbb_common::config::APP_DISPLAY_NAME)\n',
        what="output message box caption",
    )

    # -- Portable packer (the downloadable self-extracting exe): version info --
    ctx.replace(
        "libs/portable/Cargo.toml",
        'ProductName = "RustDesk"\n'
        'OriginalFilename = "rustdesk.exe"\n'
        'FileDescription = "RustDesk Remote Desktop"\n',
        f'ProductName = "{ctx.DISPLAY_NAME}"\n'
        f'OriginalFilename = "{ctx.APP_NAME}.exe"\n'
        f'FileDescription = "{ctx.DISPLAY_NAME}"\n',
        what="portable packer version info",
    )

    # -- Publisher / company (decision 4) --
    ctx.replace(
        win,
        'reg add {subkey} /f /v Publisher /t REG_SZ /d \\"{app_name}\\"\n',
        f'reg add {{subkey}} /f /v Publisher /t REG_SZ /d \\"{PUBLISHER}\\"\n',
        what="ARP Publisher",
    )
    ctx.replace(
        rc,
        '            VALUE "CompanyName", "Purslane Tech Pte. Ltd." "\\0"\n',
        f'            VALUE "CompanyName", "{PUBLISHER}" "\\0"\n',
        what="Runner.rc CompanyName",
    )
    ctx.insert_after(
        "libs/portable/Cargo.toml",
        "[package.metadata.winres]\n",
        f'CompanyName = "{PUBLISHER}"\n',
        what="portable packer CompanyName",
    )

    # -- Shared drivers and test certificate stay untouched (decision 5) --
    # get_uninstall() is also run first by install_me(), so both install and uninstall used to
    # remove the machine-wide Amyuni IDD and the WDK test certificate.
    ctx.replace(
        win,
        '            uninstall_cert_cmd = format!("\\"{}\\" --uninstall-cert", exe_path);\n',
        "            // MacPool Remote: the test certificate is machine-wide and not ours to remove.\n"
        "            let _ = &mut uninstall_cert_cmd;\n",
        what="no --uninstall-cert in get_uninstall",
    )
    ctx.replace(
        win,
        "        uninstall_amyuni_idd=get_uninstall_amyuni_idd(),\n",
        "        // MacPool Remote: the Amyuni IDD (usbmmidd) is shared with RustDesk; never remove it.\n"
        '        uninstall_amyuni_idd = "",\n',
        what="no --uninstall-amyuni-idd in get_uninstall",
    )
    ctx.insert_before(
        win,
        "fn get_uninstall_amyuni_idd() -> String {\n",
        "#[allow(dead_code)]\n",
        what="get_uninstall_amyuni_idd unused",
    )
    setup = "libs/remote_printer/src/setup/setup.rs"
    ctx.replace(
        setup,
        "        Some(_version) => {\n"
        "            delete_printer(&rd_printer_name)?;\n"
        "            allow_err!(uninstall_driver(&rd_printer_driver_name));\n"
        "            true\n"
        "        }\n",
        "        Some(_version) => {\n"
        "            delete_printer(&rd_printer_name)?;\n"
        "            // MacPool Remote: the driver is shared with RustDesk (same name); reuse the\n"
        "            // installed one instead of removing it from under the other product.\n"
        "            false\n"
        "        }\n",
        what="printer install keeps the shared driver",
    )
    ctx.replace(
        setup,
        "    allow_err!(delete_printer(&rd_printer_name));\n"
        "    allow_err!(uninstall_driver(&rd_printer_driver_name));\n",
        "    allow_err!(delete_printer(&rd_printer_name));\n"
        "    // MacPool Remote: leave the shared driver installed (RustDesk may use it).\n"
        "    let _ = &rd_printer_driver_name;\n",
        what="printer uninstall keeps the shared driver",
    )
    ctx.replace(
        setup,
        "    driver::{get_installed_driver_version, install_driver, uninstall_driver},\n",
        "    driver::{get_installed_driver_version, install_driver},\n",
        what="printer setup imports",
    )

    # -- Privacy-mode broker exe of our own (decision 6) --
    broker_old = '"RuntimeBroker_rustdesk.exe"'
    broker_new = f'"RuntimeBroker_{ctx.APP_NAME.lower()}.exe"'
    ctx.replace("src/privacy_mode/win_topmost_window.rs", broker_old, broker_new, what="broker exe (library)")
    ctx.replace("libs/portable/src/main.rs", broker_old, broker_new, count=2, what="broker exe (packer)")

    # -- Startup temp cleanup only matches our own files (decision 7) --
    ctx.replace(
        win,
        '                if (file_name.starts_with("rustdesk-")\n',
        "                // MacPool Remote: only our own files, not an official RustDesk's downloads.\n"
        '                let own = crate::get_app_name().to_lowercase();\n'
        '                if (file_name.starts_with(&format!("{own}-"))\n',
        what="temp cleanup prefix",
    )
    ctx.replace(
        win,
        '                    || (file_name.starts_with("rustdesk_install_") && file_name.ends_with(".bat"))\n',
        '                    || (file_name.starts_with(&format!("{own}_install_")) && file_name.ends_with(".bat"))\n',
        what="temp cleanup prefix (handoff scripts)",
    )

    # -- Transient --import-config service: display name too (decision 9) --
    ctx.replace(
        win,
        '--import-config \\\\\\"{config_path}\\\\\\"\\" start= auto DisplayName= \\"{app_name} Service\\"\n'
        "sc start {app_name}\n"
        "sc stop {app_name}\n"
        "sc delete {app_name}\n"
        '",\n'
        "    app_name = crate::get_app_name(),\n",
        '--import-config \\\\\\"{config_path}\\\\\\"\\" start= auto DisplayName= \\"{display_name} Service\\"\n'
        "sc start {app_name}\n"
        "sc stop {app_name}\n"
        "sc delete {app_name}\n"
        '",\n'
        "    app_name = crate::get_app_name(),\n"
        "    display_name = hbb_common::config::APP_DISPLAY_NAME,\n",
        what="import-config service DisplayName",
    )
