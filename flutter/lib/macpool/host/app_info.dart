// This app's identity as the portal and the customer see it, kept apart
// from the RustDesk version that remote peers see. No RustDesk imports.

import 'dart:ffi' show Abi;

import 'package:flutter_hbb/macpool/api/api.dart';

/// MacPool Remote's own version: shown to the customer, sent to the portal
/// (User-Agent, sign-in request) and compared with the portal's minimum and
/// latest versions.
///
/// The RustDesk version is a different number and stays upstream's: it is
/// the `version` in the RustDesk tree's Cargo.toml, compiled into the Rust
/// library as `crate::VERSION`, sent to peers in every login and punch-hole
/// request, and read in Dart with `bind.mainGetVersion()`. Never derive one
/// from the other.
const kMacPoolAppVersion = '2.0.0';

/// The URL scheme of this app (the rebrand sets it to the lowercase
/// internal name, `MacPoolRemote`).
const kMacPoolUriScheme = 'macpoolremote';

/// The platform value of the sign-in request for [operatingSystem]
/// (`Platform.operatingSystem`).
ClientPlatform clientPlatformFor(String operatingSystem) =>
    switch (operatingSystem) {
      'macos' => ClientPlatform.macOS,
      'windows' => ClientPlatform.windows,
      'android' => ClientPlatform.android,
      _ => ClientPlatform.other,
    };

/// The system name in the User-Agent.
String systemNameFor(String operatingSystem) => switch (operatingSystem) {
      'macos' => 'macOS',
      'windows' => 'Windows',
      'android' => 'Android',
      'linux' => 'Linux',
      'ios' => 'iOS',
      _ => operatingSystem,
    };

/// The architecture in the User-Agent, named as in the release file names
/// (`arm64`, `x86_64`).
String archFor(Abi abi) {
  if (abi == Abi.macosArm64 ||
      abi == Abi.windowsArm64 ||
      abi == Abi.linuxArm64 ||
      abi == Abi.androidArm64 ||
      abi == Abi.iosArm64) {
    return 'arm64';
  }
  if (abi == Abi.macosX64 ||
      abi == Abi.windowsX64 ||
      abi == Abi.linuxX64 ||
      abi == Abi.androidX64 ||
      abi == Abi.iosX64) {
    return 'x86_64';
  }
  return abi.toString();
}

/// The device name sent with the sign-in request, from the host name
/// (`Platform.localHostname`). macOS adds `.local` (Bonjour); it says
/// nothing to the customer and is dropped. [SessionController] trims and
/// shortens the result further and falls back to a fixed name when empty.
String deviceNameFromHostname(String hostname) {
  var name = hostname.trim();
  if (name.toLowerCase().endsWith('.local')) {
    name = name.substring(0, name.length - '.local'.length);
  }
  return name;
}
