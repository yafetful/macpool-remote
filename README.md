# MacPool Remote

MacPool Remote is a remote desktop client for MacPool customers. It is built on
[RustDesk](https://github.com/rustdesk/rustdesk) 1.5.5.

- **2.0** (macOS, Windows and Android): a client for MacPool accounts. The customer signs in to their
  MacPool account in the browser, sees their rented Macs and connects with one click over
  MacPool's relay. The home of RustDesk's desktop app is replaced by MacPool's own screens
  (`client/`); RustDesk's session window is unchanged. It only controls: it cannot be connected to.
- **1.5.5** (the first release): RustDesk with its own name, icons and identifiers, built-in
  ID/relay servers and key, and no upstream update check.

RustDesk is licensed under AGPL-3.0, and so is MacPool Remote. This repository is the corresponding
source of the binaries we distribute.

MacPool Remote is not affiliated with or endorsed by the RustDesk project. "RustDesk" is a
trademark of its owners; the name appears here only to say what this software is based on.

## What is in this repository

| Branch | Content |
|---|---|
| `main` | This file, the build notes, the tool that applies our changes (`rebrand/`), the 2.0 client's own code and its tests (`client/`), and our patch to the relay server (`server/`) |
| [`macos`](../../tree/macos) | Complete source tree the macOS build was made from (head: 2.0.0; the commit before it: 1.5.5) |
| [`windows`](../../tree/windows) | Complete source tree the Windows build was made from (head: 2.0.0; the commit before it: 1.5.5) |
| [`android`](../../tree/android) | Complete source tree the Android build was made from (head: 2.0.0; the commit before it: 1.5.5) |
| [`upstream-1.5.5`](../../tree/upstream-1.5.5) | The unmodified RustDesk 1.5.5 sources the three branches above start from |

Each source branch starts from `upstream-1.5.5`, one commit that imports the unmodified RustDesk 1.5.5 sources
(upstream commit `c8fcee54fa301850cbe22190e0c2dc38ba4f67bf`, with the `libs/hbb_common` submodule
at `4aa4ed26519b15ede45ca3fa5b955c687b4cd3ae` copied in as plain files, because our changes touch
it). The commits after it are our changes, so `git diff upstream-1.5.5 <branch>` shows exactly
what differs from upstream. On `macos` the first commit after the import is upstream's own
build-time source edits; ours are the ones after it. A source branch is what `rebrand/rebrand.py`
produces from the upstream sources, with `client/lib/macpool` copied to `flutter/lib/macpool`.

## Releases

Version 2.0.0 (the app's own version; peers still see RustDesk 1.5.5), built 2026-12-20 from
`main` at the tag `v2.0.0`.

| File | Platform | Branch | SHA-256 |
|---|---|---|---|
| `MacPoolRemote-2.0.0-arm64.dmg` | macOS 12.3+, Apple silicon | `macos` | `41829c665323d85a99b593de5268e54dc8402bfcabf9da562c03b4091cc64839` |
| `MacPoolRemote-2.0.0-x86_64.exe` | Windows 10/11, 64-bit (installer) | `windows` | `ef3010c74e0d4569a50a28fa0c05661779e9b53d458c5c2b8f450d1f9fae050c` |
| `MacPoolRemote-2.0.0-arm64-v8a.apk` | Android 5.1+, arm64 | `android` | `1c3c84ceef086b2c3df902aad33d48ce8fb547f82c7ab70e7e1fc9c352cd18a1` |
| `MacPoolRemote-2.0.0-x86_64.apk` | Android 5.1+, x86_64 (emulators) | `android` | `49ec7c1fbf33860819d35166a998b62b24b9183058af1d64b9cc82403c137065` |

The Android 2.0.0 packages were built on the same day from `main` at the tag `v2.0.0-android`
(the desktop packages' sources plus the phone layout and the Android glue).

What 2.0 changes in RustDesk's own files, why, and what has been verified in real builds:
[client/INTEGRATION.md](client/INTEGRATION.md). The client's own code: [client/README.md](client/README.md).

Version 1.5.5 (the upstream version number, unchanged), built 2026-12-16.

| File | Platform | Branch | SHA-256 |
|---|---|---|---|
| `MacPoolRemote-1.5.5-arm64.dmg` | macOS 12.3+, Apple silicon | `macos` | `dae5c46c068f1445dfc326e7da41b383417129e2e0dfbbce8f70c04a5cd405aa` |
| `MacPoolRemote-1.5.5-x86_64.exe` | Windows 10/11, 64-bit | `windows` | `0efb2f592989eb353e14816d91595897bd1157cffd9866f26c197f39d4a578b2` |
| `MacPoolRemote-1.5.5-arm64-v8a.apk` | Android 5.1+, arm64 | `android` | `c40aa3bf6783957b7553dc77fc2d1de8f77eba248995994c93053e18b0d11cf4` |
| `MacPoolRemote-1.5.5-x86_64.apk` | Android 5.1+, x86_64 (emulators) | `android` | `b9febb25d3de94e0688efdc0b907698e3f453eedc05cebee274a54fad6b10d34` |

How they were built: [BUILD.md](BUILD.md).

## What we changed

1. **Name.** Internal name `MacPoolRemote` (paths, service names, URI scheme `macpoolremote://`),
   user-visible name "MacPool Remote". Bundle id / Android applicationId `io.macpool.remote`, so
   it installs next to an official RustDesk.
2. **Icons and logos.** The MacPool mark.
3. **Servers.** Built-in ID servers `g1.soland.cc:31116`, `g2.soland.cc:31116`,
   `g1.moltdrops.com:31116` and their public key, instead of RustDesk's public server.
4. **Updates.** The check for new upstream versions is disabled.
5. **About page.** One added line: "MacPool Remote is based on RustDesk (AGPL-3.0),
   https://github.com/rustdesk/rustdesk". Upstream's copyright line, licence text and links stay.
6. **Windows only.** Installing or uninstalling MacPool Remote does not remove drivers, the test
   certificate, processes or temporary files that belong to an official RustDesk on the same PC.

Details, including what was left as upstream on purpose: [rebrand/README.md](rebrand/README.md)
and the comments in `rebrand/*.py`.

## Relay server

Our relay runs RustDesk Server OSS 1.1.16 (also AGPL-3.0). `hbbs` is unmodified; `hbbr` has one
added option. The patch and its tests are in [server/](server/).

## Licence

AGPL-3.0, see [LICENSE](LICENSE). Copyright of the RustDesk sources remains with their authors;
our changes are published under the same licence.
