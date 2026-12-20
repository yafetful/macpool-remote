#!/usr/bin/env bash
# Copies the overlay into a RustDesk source tree, analyzes and tests it there,
# and removes the copies again, also when a step fails or is interrupted.
#
#   RUSTDESK_SRC=<rustdesk tree> client/tool/run_tests.sh [flutter test args]
#
# RUSTDESK_SRC is the RustDesk checkout (the directory that contains
# flutter/). Its packages must already be fetched: this script runs Flutter
# with --no-pub and never touches the network. Set SKIP_ANALYZE=1 to skip
# `flutter analyze`.
#
# The host glue (lib/macpool/host) imports the RustDesk app, which needs the
# generated Flutter/Rust bridge (flutter/lib/generated_bridge.dart). When the
# tree has none, the host files that import the app are left out of the
# analysis (and said so); everything else, and all tests, still run. The
# tests never import those files.
set -euo pipefail

if [[ -z "${RUSTDESK_SRC:-}" ]]; then
  echo "RUSTDESK_SRC must point to the RustDesk source tree" >&2
  exit 2
fi

overlay="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
flutter_dir="$(cd "$RUSTDESK_SRC" && pwd)/flutter"
if [[ ! -f "$flutter_dir/pubspec.yaml" ]]; then
  echo "no flutter/pubspec.yaml under $RUSTDESK_SRC" >&2
  exit 2
fi

lib_dst="$flutter_dir/lib/macpool"
test_dst="$flutter_dir/test/macpool"
for d in "$lib_dst" "$test_dst"; do
  if [[ -e "$d" ]]; then
    # Never overwrite or delete something this script did not create.
    echo "$d already exists; remove it first" >&2
    exit 2
  fi
done

cleanup() {
  rm -rf -- "$lib_dst" "$test_dst"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

cp -R "$overlay/lib/macpool" "$lib_dst"
cp -R "$overlay/test/macpool" "$test_dst"

cd "$flutter_dir"
if [[ "${SKIP_ANALYZE:-0}" != 1 ]]; then
  if [[ -f lib/generated_bridge.dart ]]; then
    flutter analyze --no-pub lib/macpool test/macpool
  else
    # Keep in step with test/macpool/host/boundary_test.dart.
    app_coupled=(host_app.dart host_home.dart mobile_host_home.dart rustdesk_bridge.dart session_report.dart title_bar.dart)
    targets=(lib/macpool/api lib/macpool/state lib/macpool/ui test/macpool)
    for f in lib/macpool/host/*.dart; do
      skip=0
      for a in "${app_coupled[@]}"; do
        [[ "$(basename "$f")" == "$a" ]] && skip=1
      done
      [[ $skip == 0 ]] && targets+=("$f")
    done
    echo "no lib/generated_bridge.dart: not analysing ${app_coupled[*]} (lib/macpool/host)" >&2
    flutter analyze --no-pub "${targets[@]}"
  fi
fi
flutter test --no-pub test/macpool "$@"
