# Relay server patch: RELAY_REQUIRE_NET

Our relay runs [RustDesk Server OSS](https://github.com/rustdesk/rustdesk-server) 1.1.16
(AGPL-3.0). `hbbs` is the unmodified upstream binary. `hbbr` is built from upstream with
`hbbr-require-net.patch`, which changes one file, `src/relay_server.rs`.

## What it adds

An environment variable, `RELAY_REQUIRE_NET`: a comma-separated list of IPv4 networks in CIDR
form, for example `10.77.0.0/24`.

- When it is set, a relay pair is made only if at least one of the two connections comes from
  one of these networks. Otherwise both connections are closed, nothing is relayed, and a line
  `Relayrequest <uuid> from <addr> with <addr> refused: no side from required net` is logged.
- The check uses the real socket address of each connection (IPv4, or IPv4-mapped IPv6 as the
  dual-stack listener reports it), never an address taken from a request header.
- An invalid value is an error at start-up: hbbr logs it and exits instead of running without
  the restriction.
- When it is not set, hbbr behaves exactly as upstream.

Why: the relay key is public by nature (every client carries it), so without this anyone who has
the key could use the relay for traffic that has nothing to do with our machines.

## Build

Upstream tag `1.1.16`, commit `73523b31cfd25d77dee862e6fc9f5e1fb5e485ef`, with its `hbb_common`
submodule at `83419b6549636ee39dacef7776c473f5802e08d6`. Rust 1.90.0 and a static musl target, as
upstream's CI uses for its Linux builds.

```bash
git clone --branch 1.1.16 --recurse-submodules https://github.com/rustdesk/rustdesk-server.git
cd rustdesk-server
git apply ../hbbr-require-net.patch
cargo test  --locked --target x86_64-unknown-linux-musl --bin hbbr
cargo build --locked --release --target x86_64-unknown-linux-musl --bin hbbr
```

## Tests

- Unit tests for the parser and the pairing rule are part of the patch (`cargo test` above).
- `test/relay_pair_test.py` opens two relay requests with the same uuid, over TCP or WebSocket,
  and checks whether bytes flow between them. `test/run_case.sh` starts an hbbr on port 19710
  with a given `RELAY_REQUIRE_NET`, runs the client and prints the relevant log lines:

  ```bash
  test/run_case.sh ./hbbr both-outside 10.77.0.0/24 --a ws@127.0.0.1 --b ws@127.0.0.1 --expect refuse
  test/run_case.sh ./hbbr unset -unset- --a ws@127.0.0.1 --b ws@127.0.0.1 --expect pair
  ```

  The client connects to `127.0.0.1`. hbbr treats TCP connections from the loopback address as
  management connections, so TCP sides have to be bound to another local address
  (`--a tcp@<address of a local interface>`).
