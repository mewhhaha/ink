#!/usr/bin/env bash
# The Wasm host has no process API. Only the compiler and test runner have
# subprocesses. All paths and overlay contents travel in framed data files.
set -euo pipefail
binary=$1
shift
scratch=$(mktemp -d "${TMPDIR:-/var/tmp}/ink-generator.XXXXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
compiler=${SQUIDC:-../squid-lang/compiler-goose/build/squidc-goose}
coproc TOOL { exec "$binary" --allow-files / --allow-env PEN_TEST_FILTER -- "$@" "$PWD" "$scratch"; }
pid=$TOOL_PID
exec 3<&"${TOOL[0]}" 4>&"${TOOL[1]}"
while IFS= read -r op <&3; do
    case "$op" in
        build)
            "$compiler" serve-project --runtime-index-checks --inference-budget 4000000 \
                --no-parallel-dispatch <"$scratch/request" >"$scratch/reply"
            printf 'ok\n' >&4 ;;
        "batch "*)
            read -r _ entry input result <<<"$op"
            tools/goose/call "$scratch/module.wasm" "$entry" "$input" "$result" --batch \
                <"$scratch/args" >"$scratch/result"
            printf 'ok\n' >&4 ;;
        *) echo "Unexpected generator command $op" >&2; exit 1 ;;
    esac
done
wait "$pid"
