#!/usr/bin/env bash
# Executable dispatch for the AOT tool, which has no subprocess API.
set -euo pipefail
binary=$1
shift
tool() { "$binary" --allow-files / -- "$@"; }
if [[ $1 == pack ]]; then
    [[ $# == 2 ]] || { echo 'pack OUTPUT_DIRECTORY' >&2; exit 2; }
    [[ ! -L $2 ]] || { echo "Distribution output is a symlink" >&2; exit 1; }
    tool pack "$(realpath -m -- "$2")"
    exit
fi
root=$(pwd -P)
compiler=$(realpath "${SQUIDC:-../squid-lang/compiler-goose/build/squidc-goose}")
std=$(realpath "${SQUID_STD:-../squid-lang/std}")
pen=${PEN_BIN:-${PEN_EXECUTABLE:-pen}}
work=$(mktemp -d "${TMPDIR:-/var/tmp}/ink-site.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
compile() {
    local aliases=(--alias "ink/=$root/lib" --alias "pen/=$root/tests/fixtures/pen")
    if [[ $# == 3 ]]; then aliases=(--alias "$3"); fi
    "$compiler" build-project "$1" "$2" --std-root "$std" --prelude "$std/prelude.sq" \
      "${aliases[@]}" \
      --runtime-index-checks --inference-budget 4000000 >"$work/build.log" || {
        cat "$work/build.log" >&2
        return 1
    }
}
safe_target() {
    local target
    target=$(realpath -m -- "$1") || return 1
    [[ -d $target && ! -L $1 && $target != / && $root/ != "$target/"* ]]
}
if [[ $1 == test ]]; then
    source tools/goose/site_tests.sh
    exit
fi
[[ $1 == site && $# -ge 2 && -n $2 ]] || { echo 'site OUTPUT_DIRECTORY [--overwrite] [--no-docs]' >&2; exit 2; }
output=$2
shift 2
docs=docs
overwrite=0
for flag; do
    case "$flag" in
        --overwrite) overwrite=1 ;;
        --no-docs) docs=no-docs ;;
        *) echo "Unknown site option $flag" >&2; exit 2 ;;
    esac
done
dest=$(realpath -m -- "$output")
if [[ -e $output || -L $output ]]; then
    (( overwrite )) || { echo "Output exists. Pass --overwrite to replace $output" >&2; exit 1; }
    if ! safe_target "$output"; then
        echo "Refusing to overwrite $output" >&2; exit 1
    fi
fi
site=$work/export
mkdir -p "$site/demos/pen" "$site/examples"
if [[ $docs == docs ]]; then squid doc lib --html --out "$site/docs"; fi
tool stage "$work" "$root" "$std" "$compiler" >"$work/demos"
while read -r slug tier; do
    echo "Building $slug ($tier)"
    dir="$site/demos/$slug"
    "$pen" build --project "$work/$slug" --web --gpu --web-features "$tier" --out "$dir"
    host=$site/demos/pen/$tier
    mkdir -p "$host"
    # The detail page and scoped service worker replace Pen's standalone
    # page. Keep all precompressed assets with their corresponding originals.
    rm -f -- "$dir"/{index.html,service-worker.js}{,.gz,.br}
    for file in "$dir"/*.js{,.gz,.br} "$dir"/{player.wasm,pen_web_bg.wasm,LICENSE,THIRD_PARTY_NOTICES.md}{,.gz,.br}; do
        [[ -f $file ]] || continue
        mv -- "$file" "$host/"
    done
    [[ -s $host/player.js && -s $host/player.wasm && -s $dir/game.tar && -s $dir/files.json ]]
    cp "examples/$slug.sq" "$dir/source.sq"
done <"$work/demos"
tool examples >"$work/examples"
while read -r slug; do
    dir=$site/examples/$slug
    mkdir -p "$dir"
    cp "examples/$slug.sq" "$dir/source.sq"
    compile "examples/$slug.sq" "$dir/module.wasm"
    if command -v wasm-opt >/dev/null; then
        wasm-opt -O2 --all-features -o "$dir/module.wasm" "$dir/module.wasm"
    fi
done <"$work/examples"
tool publish "$site" "$docs"
chmod -R a+rX -- "$site"
mkdir -p -- "$(dirname -- "$dest")"
if [[ -e $dest || -L $dest ]]; then
    (( overwrite )) && safe_target "$dest" || exit 1
    rm -rf -- "$dest"
fi
mv -- "$site" "$dest"
echo "Built Ink examples in $dest"
