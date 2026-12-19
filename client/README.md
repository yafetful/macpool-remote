# MacPool Remote client additions

Dart code that turns the RustDesk Flutter app into a client for MacPool accounts: after sign-in
it lists the customer's rented Macs and connects with one click. This directory is an overlay on
the RustDesk 1.5.5 tree, not a standalone package.

So far it holds only the API layer, `lib/macpool/api/`: models, an HTTP client and error mapping
for the MacPool portal's public client API, plus a few pure helpers (PKCE, version comparison,
what the client may do with a machine, which payment methods to offer and the estimated Alipay
amount, recommended polling intervals). It has no UI, no storage and no calls into the RustDesk
bridge.

## Layout

| Path | Copied to (in the RustDesk tree) |
|---|---|
| `lib/macpool/` | `flutter/lib/macpool/` |
| `test/macpool/` | `flutter/test/macpool/` |
| `tool/run_tests.sh` | not copied |

Files import each other as `package:flutter_hbb/macpool/...` (the RustDesk app's package name)
and use only packages the RustDesk tree already resolves: `http`, and `crypto` for SHA-256.
`crypto` is currently only a transitive dependency of the tree; it has to be added to
`flutter/pubspec.yaml` before this code is built into the app (until then `pkce.dart` silences the
`depend_on_referenced_packages` lint).

## Applying the overlay

Copy the two directories into a RustDesk source tree:

```bash
cp -R client/lib/macpool  <rustdesk>/flutter/lib/macpool
cp -R client/test/macpool <rustdesk>/flutter/test/macpool
```

## Running the tests

The tests use `package:http/testing.dart`'s `MockClient`; nothing goes to the network.

```bash
RUSTDESK_SRC=<rustdesk> client/tool/run_tests.sh
```

`RUSTDESK_SRC` is the RustDesk checkout (the directory that contains `flutter/`), with its Dart
packages already fetched. The script copies the overlay in, runs
`flutter analyze --no-pub lib/macpool test/macpool` and `flutter test --no-pub test/macpool`, and
removes the copies afterwards, also when a step fails. Extra arguments go to `flutter test`;
`SKIP_ANALYZE=1` skips the analyzer. It refuses to run if `flutter/lib/macpool` or
`flutter/test/macpool` already exists in the tree.
