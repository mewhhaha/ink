#!/usr/bin/env bash
# The callback has its own Goose runtime so that it can execute while the
# host is paused inside the wtime library. Guest code is always wtime-aot.
set -euo pipefail
source tools/goose/toolchain
src=tools/goose
work=$(mktemp -d "${TMPDIR:-/var/tmp}/ink-workers.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
build() {
    local goosew=${GOOSEW_BIN:-goosew}
    "$goosew" "$src/worker_callback.goose" --target c --shared --standalone \
        --header "$work/callback.h" -o "$work/callback.c"
    cc -fPIC -shared "$work/callback.c" -ldl -lm -pthread -o "$work/libworker.so"
    "$goosew" "$src/workers.goose" --target c -o "$work/host.c"
    cc "$work/host.c" -ldl -lm -pthread -Wl,-rpath,'$ORIGIN' -o "$work/host"
    compiler=$("$src/build" generate)
}
run() {
    local name=$1 file=$2
    if [[ $name != *"${PEN_TEST_FILTER:-}"* ]]; then return; fi
    if [[ ! -x $work/host ]]; then build; fi
    "$src/generate.sh" "$compiler" compile "tests/$file.sq" "$work/module.wasm"
    "$WTIME_AOT" "$work/module.wasm" --cdylib -o "$work/guest.so"
    (cd "$work" && timeout "${PEN_TEST_DEADLINE_SECONDS:-120}" ./host "${file##*/}")
    echo "ok $name" >&2
}
run state::application_event_order_and_observation_callbacks app-hooks
run simd_batches::prepared_client_executes_ordered_waves_and_validates_before_effects fixtures/simd_workers
run simd_batches::kernel_kits_match_scalar_references_on_four_worker_pool concurrency_kits
