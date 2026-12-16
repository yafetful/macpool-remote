# How the 1.5.5 binaries were built

All three builds follow the jobs of upstream's own CI at tag 1.5.5
(`.github/workflows/flutter-build.yml` and `bridge.yml`, both present in the source branches), with
the same tool versions, and apply our changes with `rebrand/rebrand.py` right after the checkout.
The source branches of this repository already contain the result of that step, so a build from a
source branch skips "check out upstream" and "apply rebrand".

What differs from upstream's CI in every build:

1. Nothing is signed with upstream's keys, and nothing is uploaded anywhere.
2. The Flutter/Rust bridge is generated locally with the tools `bridge.yml` uses
   (flutter_rust_bridge_codegen 1.80.1, cargo-expand 1.0.95) instead of being downloaded as a CI
   artifact.
3. vcpkg at commit `9e593bb18ea69cc5095e012465dcd675a822ed0d`, as in the workflow.

To reproduce from upstream instead of from a source branch:

```bash
git clone --branch 1.5.5 --recurse-submodules https://github.com/rustdesk/rustdesk.git
python3 rebrand/rebrand.py rustdesk <macos|windows|android>   # at the point described below
```

## macOS (Apple silicon)

Job `build-for-macOS`, aarch64 row. Rust 1.81, Flutter 3.44.9, minimum macOS 12.3.

1. Source edits the workflow makes before building (already in the `macos` branch, second commit):
   the four `MACOSX_DEPLOYMENT_TARGET` / minimum-version edits for 12.3, then
   `bash .github/patches/apply_flutter_3.44_source_patches.sh` (needs GNU sed).
2. `python3 rebrand.py <tree> macos` (already in the branch, third commit).
3. `cd flutter && flutter pub get --enforce-lockfile`
4. `vcpkg install --triplet arm64-osx --host-triplet arm64-osx`
5. Bridge: `flutter_rust_bridge_codegen --rust-input ./src/flutter_ffi.rs --dart-output
   ./flutter/lib/generated_bridge.dart --c-output ./flutter/macos/Runner/bridge_generated.h`, then
   copy the header to `flutter/ios/Runner/`.
6. `FLUTTER_XCODE_MACOSX_DEPLOYMENT_TARGET=12.3 python3 build.py --flutter --hwcodec
   --unix-file-copy-paste --screencapturekit`. The variable is not in the workflow: a newer Xcode
   refuses the lower deployment targets some pods declare.
7. Signing: nested code first, then the app with upstream's
   `flutter/macos/Runner/Release.entitlements`, hardened runtime, our own Developer ID; notarized
   by Apple and stapled; packed into a disk image that is notarized and stapled as well.

## Windows (x86_64)

Job `build-for-windows-flutter`, x86_64 row. Rust 1.75.0, Flutter 3.24.5 with upstream's custom
engine and `.github/patches/flutter_3.24.4_dropdown_menu_enableFilter.diff` applied to the Flutter
SDK, LLVM 15.0.6, vcpkg triplet `x64-windows-static`.

1. `python rebrand.py <tree> windows` (already in the `windows` branch).
2. Bridge generated with Flutter 3.22.3 as in `bridge.yml` (which temporarily pins
   `extended_text: 13.0.0` and applies `.github/patches/flutter_3.22_bridge_pubspec.lock.diff`).
3. `python build.py --portable --flutter --skip-portable-pack --hwcodec --vram`
4. The workflow's extra files, with the same downloads: `usbmmidd_v2`, the printer driver and
   adapter, and `WindowInjection.dll` built from upstream's RustDeskTempTopMostWindow project.
5. Portable packer, as in the workflow step "Build self-extracted executable": remove the
   `dpiAware` line from `res/manifest.xml`, then in `libs/portable` run
   `python ./generate.py -f ../../rustdesk/ -o . -e ../../rustdesk/MacPoolRemote.exe` (the
   workflow names `rustdesk.exe` there). The resulting
   `target/release/rustdesk-portable-packer.exe` is the released `MacPoolRemote-1.5.5-x86_64.exe`.
6. Not done: the MSI and the workflow's code-signing steps. The exe is not Authenticode-signed.

## Android (arm64-v8a, x86_64)

Job `build-rustdesk-android`. Rust 1.75, cargo-ndk 3.1.2, NDK r28c, Flutter 3.24.5 with the same
dropdown patch as on Windows.

1. `python3 rebrand.py <tree> android` (already in the `android` branch).
2. Bridge generated as for Windows.
3. Native dependencies per ABI: `./flutter/build_android_deps.sh <abi>`.
4. Rust library per ABI: `flutter/ndk_arm64.sh` / `flutter/ndk_x64.sh`, copied into
   `flutter/android/app/src/main/jniLibs/<abi>/` as the workflow does.
5. The workflow's two edits before the Gradle build: `org.gradle.jvmargs=-Xmx2g` in
   `flutter/android/gradle.properties`, and `signingConfigs.release` replaced by
   `signingConfigs.debug` in `flutter/android/app/build.gradle`.
6. `flutter build apk --release --target-platform android-arm64,android-x64 --split-per-abi`
7. The APKs are then re-signed with our own key (`apksigner`), not upstream's. Certificate
   SHA-256: `ea2d70fc1fdc41372635ccdaf8a8f8ae833ee808ebd1c48dcaa5e94a8669bdaf`.
