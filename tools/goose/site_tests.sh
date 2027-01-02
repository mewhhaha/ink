# The parent wrapper owns the temporary directory and compiler flags.
selected() { [[ $1 == *"${PEN_TEST_FILTER:-}"* ]]; }
run_case() {
    local name=$1
    shift
    if selected "$name"; then
        tool test "$@"
        echo "ok $name"
    fi
}
run_case site::tests::site_specs_reference_existing_examples_with_unique_slugs specs
run_case site::tests::index_is_static_and_links_every_page index
run_case site::tests::pen_demo_pages_have_drawer_and_fullscreen_but_no_restart demos
run_case site::tests::wasm_example_pages_have_drawer_and_runner_hooks examples
run_case site::tests::asset_version_tracks_shared_assets versions
name=site::tests::overwrite_guard_rejects_repo_root_and_ancestors
if selected "$name"; then
    for target in "$root" "$root/.."; do
        if safe_target "$target"; then echo "Unsafe overwrite of $target" >&2; exit 1; fi
    done
    echo "ok $name"
fi
run_case minecraft_assets::tests::atlas_png_has_exact_header_and_white_tile minecraft "$work"
run_case doom_assets::tests::freedoom_e1m1_bakes_atlas_mesh_sounds_and_squid_tables doom "$work" "${UPDATE_DOOM_E1M1:-0}"

witness() {
    local expected=$1 result
    shift
    result=$(tools/goose/call "$work/guest.wasm" "$@")
    if [[ $expected == numeric ]]; then
        tool test result "$1" "$result"
    elif [[ $result != "$expected" ]]; then
        echo "$1 expected [$expected], got [$result]" >&2
        exit 1
    fi
}
for game in doom minecraft; do
    name="${game}_assets::tests::mini_${game}_squid_gameplay_suite_passes"
    if selected "$name"; then
        compile "examples/mini_$game.sq" "$work/guest.wasm"
        witness '1.0 0.0' "test_mini_$game" unit floats
        echo "ok $name"
    fi
done
name=distribution::source_distribution_is_complete_and_compiles_in_isolation
if selected "$name"; then
    kit="$work/installed sources"
    tool test pack "$kit"
    for example in orbit ground physics steps game navigation joints ecs collections incremental_ecs rollback showcase_editor; do
        compile "$kit/examples/$example.sq" "$work/guest.wasm" "kit/=$kit/lib"
        case $example in
            orbit) witness numeric orbit f32 floats 1.5707963267948966 ;;
            ground) witness 1.5 height f32 f32 0 ;;
            physics) witness numeric fall f32 floats 10 ;;
            steps) witness numeric advance f32 floats 0.05 ;;
            game) witness numeric sample f32 floats 0.5 ;;
            navigation) witness numeric route u32 floats 0 ;;
            joints) witness numeric pendulum u32 floats 16 ;;
            ecs) witness numeric move f32 floats 0.5 ;;
            collections) witness '12 15 1' example unit words ;;
            incremental_ecs) witness '2 2 2 1' example unit words ;;
            rollback) witness numeric two_peers u32 words 40 ;;
            showcase_editor) witness numeric edit_and_play f32 floats 0.5 ;;
        esac
    done
    echo "ok $name"
fi
name=distribution::documentation_and_workload_inventory_cover_the_source_library
if selected "$name"; then
    tool test docs "$work"
    for doc in "$work"/doc*.sq; do
        compile "$doc" "$work/guest.wasm"
        case $(<"$doc") in
            *"io orbit"*) witness numeric orbit f32 floats 1.5707963267948966 ;;
            *"io doubled"*) witness '' doubled u32 words 0; witness '0 2 4 6' doubled u32 words 4 ;;
            *"io checkpoint"*) witness '3 5' checkpoint unit words ;;
            *"io scene_draws"*) witness '2 2 0 30' scene_draws unit words ;;
            *"io shared_skin"*) witness '2 1 0 0' shared_skin unit words ;;
            *"io mesh_frames"*) witness '2.0 5.0 5.0' mesh_frames unit floats ;;
            *"io tracked_draws"*) witness '1 0 1' tracked_draws unit words ;;
            *"io item"*) witness 42 item unit u32 ;;
            *"io component"*) witness 17 component unit u32 ;;
            *) echo "Missing witness for $doc" >&2; exit 1 ;;
        esac
    done
    echo "ok $name"
fi
