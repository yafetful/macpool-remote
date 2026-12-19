# MacPool Remote client additions

Dart code that turns the RustDesk Flutter app into a client for MacPool accounts: after sign-in
it lists the customer's rented Macs and connects with one click. This directory is an overlay on
the RustDesk 1.5.5 tree, not a standalone package.

So far it holds two layers, with no UI and no calls into the RustDesk bridge yet:

1. The API layer, `lib/macpool/api/`: models, an HTTP client and error mapping for the MacPool
   portal's public client API, plus a few pure helpers (PKCE, version comparison, what the client
   may do with a machine, which payment methods to offer and the estimated Alipay amount,
   recommended polling intervals).
2. The state layer, `lib/macpool/state/`, between the API layer and the UI (see below).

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
   until `rd_hub.settled`, for at most 10 minutes, with typed errors for the documented codes.

## Layout

| Path | Copied to (in the RustDesk tree) |
|---|---|
| `lib/macpool/` | `flutter/lib/macpool/` |
| `test/macpool/` | `flutter/test/macpool/` |
| `tool/run_tests.sh` | not copied |

Files import each other as `package:flutter_hbb/macpool/...` (the RustDesk app's package name)
and use only packages the RustDesk tree already resolves: `http`, `crypto` for SHA-256, and
Flutter's `foundation` library for `ChangeNotifier`. `crypto` is currently only a transitive
dependency of the tree; it has to be added to `flutter/pubspec.yaml` before this code is built
into the app (until then `pkce.dart` silences the `depend_on_referenced_packages` lint). The same
goes for `fake_async` in the tests, which comes with `flutter_test`.

## Applying the overlay

Copy the two directories into a RustDesk source tree:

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
`flutter/test/macpool` already exists in the tree.
