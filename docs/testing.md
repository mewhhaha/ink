# Native checks and tools

Squid test suites in `tests/` use first-class `@[test.suite]` + `test "..." :` /
`test expect_trap "..." :` declarations with `std/test` assertions (plus
`tests/support/bits.sq` for bit-exact float comparisons). You can run them
standalone via `squid test` (configured by `squid.json`) or together with Ink's
Goose reference and headless GPU suite via `pen test-squid` (configured by
`pen.json`):

- `squid test` runs every Squid test module and `tests/rejected/` compile-rejection
  fixture declared in `squid.json` (backed by Ink's `squid-workspace.yaml`). Pass
  `--filter TEXT` or explicit `.sq` paths to narrow the run; pass
  `--std-root ../squid-lang/std` if a sibling `../squid-lang` checkout's `std/flat` needs
  `--std-root` intrinsic privilege rather than a package alias.
- `pen test-squid --aot` runs the configured Squid modules, then the
  `tests.native` executable in `pen.json`. Use `--filter TEXT` for names or
  pass a Squid file to run just that guest. `--jobs N` controls concurrent
  modules. The replay deadline applies to each module process.

Build the sibling Pen checkout with `bash pen-goose/build.sh --guest-aot --gpu`.
Use a current goosew, Pen’s bundled wtime-aot and the compiler and standard
library named in `pen.json`. Run tools from Ink's root. The command scripts
use Bash, jq, GNU coreutils, gzip and a system C compiler. Goose builds the
library loader and callback workers via its C backend for dynamic linking.
The generators, site builder, GPU checks and Squid modules use wtime-aot.

The runner compiles each selected module once, starts a new instance per
case and compares every returned lane with a fixed reference or expected
unreachable trap. The stored cases cover the original seeded inputs. They
cannot compute a reference for a new input. The [case format](../tools/goose/witnesses/README.md)
describes how to inspect and extend them. Live tests additionally exercise
worker callbacks, tower stability, numerical quadrature, code generation,
packaging and headless shader pixels. The suite runs all fixed sizes of
each benchmark. `pen tool ink -- bench` times every size and checks rotating replays.
`pen tool ink -- qualify` checks worker session reuse and writes
`.cache/simd-five/worker-results.json`.

`pen tool ink -- fmt --check` checks trailing whitespace and Goose types.
`squid doc lib --html --out DIR` exports the HTML API reference.
The distribution tests check links and run examples from the README and
the architecture, Squid and shader guides.
`pen tool ink -- generate tools/generate.json` checks generated fixtures without
changing them; append `--write` to regenerate. Generation config has a `jobs`
array with these alternatives:

- `codec`: `source`, `schema`, `output`; optional `published` input baseline,
  `manifest` output, or `generic: true` to disable scalar specialization.
- `behavior`: `source`, `graph`, `output`; optional `selector: true`.
- `dataflow`: `graph`, `output`; optional dependency/wave `manifest` output.

All jobs accept `prefix`, `suffix` and an `entry` that instantiates the emitted
module. Paths are relative to the selected checkout. For another application:
`pen tool ink -- generate /path/to/jobs.json --project /path/to/game`. The
generator checks models and output through that project's Pen compiler settings,
and validates all jobs before writing. The codec shape scanner is intentionally
narrower than Squid; unsupported types require handwritten codecs.

`pen tool ink -- pack DIR` writes a fresh source directory and `ink.json`
hashes. It refuses an existing destination. Consumers only need an alias to its
`lib/`. Tests use an isolated package under a different alias and directory with
spaces.

`pen tool ink -- site DIR [--overwrite] [--no-docs]` builds Ink's static GitHub
Pages examples gallery: it compiles the interactive asset-free Pen demos via
`pen build --web` (sharing one deduplicated `pen/` WebGPU runtime across all
demos), compiles every standalone `examples/*.sq` fixture to ABI 8 Wasm for
in-browser execution, and runs `squid doc lib --html` into `DIR/docs`.
`.github/workflows/pages.yml` builds and publishes this site to GitHub Pages.

Pen owns compiler caching and deadlines. Runtime correctness assertions live in
Squid (`tests/`) and Goose checks (`tools/goose/`); shader
checks execute WGSL headlessly. Rejected fixtures in `tests/rejected/` verify
compile-time contracts (pure derived callbacks, Unit-returning fixed updates,
distinct handle kinds, and non-escaping scene query storage).
