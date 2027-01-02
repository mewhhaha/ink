#!/usr/bin/env bash
set -euo pipefail
source tools/goose/toolchain
src=tools/goose
dest=.cache/simd-five
mkdir -p "$dest"
work=$(mktemp -d "$dest/qualify.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
"$src/ink" compile tests/perf/worker_sessions.sq "$work/guest.wasm"
"$WTIME_AOT" "$work/guest.wasm" --cdylib -o "$work/guest.so"
cp "$("$src/build" qualify)" "$work/host"
"$work/host" >"$work/result"
mv "$work/result" "$dest/worker-results.json"
echo "Wrote $dest/worker-results.json"
