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
  flutter analyze --no-pub lib/macpool test/macpool
fi
flutter test --no-pub test/macpool "$@"
