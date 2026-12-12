# Library measurements

## Measurement workflow

Run `pen tool ink -- bench`, optionally selecting workloads such as
`pen tool ink -- bench physics terrain`. The workload catalog is
`tools/native/workloads.json`; the report is `.cache/bench-library-native.json`.

Keep numerical witnesses, compiler/runner/source identities, workload sizes,
warmup and repeated samples. Separate compile time, warmed guest execution,
packet/presentation work, committed memory and host RSS. Do not infer
application speed from a small fixture or reuse older ownership counters as new
memory data. Run GPU witnesses headlessly and sequentially.

Developer benchmark tools stay outside the distributed source package; source
contracts are in [architecture](architecture.md) and [the library API](squid.md).

## Stream and branch storage

Run `pen tool ink -- bench storage-input storage-audio storage-draw storage-replay storage-undo`.
The stream workloads include construction. Compare `_packed` with `_staged`
to measure consuming a packed stream directly versus converting it to rows.
Use `_rows` to check the cost when a producer can start with contiguous
storage. Compare both elapsed time and committed guest memory.

Replay forks the same command timeline 32 times and simulates each new
eight-command suffix. Undo keeps 16 edited futures live after replacing
the redo entry and decoding the preceding scene. Both check that the
original timeline is intact. Sizes count commands or lanes per scene.

## Independent calculations

Run `pen tool ink -- bench storage-crowd blend_sync_batch compound_batch render_streaming_batch nearest-points`.
The crowd fixture checks every nearest index and horizontal force against
a direct sum. The compound fixture checks mass, center, radius and inertia
for a row of spheres. The 16,384-part case exposes cancellation in F32
first moments. Compound summaries now accumulate mass, first moments
and tensor entries in F64 and return F32 values.

Use `SQUID_THREADS=1` and `SQUID_THREADS=2` for the same sizes and compiler.
The local compiler emitted sequential code for these `<~` groups. Splitting
individual part calculations into worker calls was substantially slower,
so work stays grouped by compound. Parallel speedups depend on what the
compiler dispatches and on the cost of copying captures.

## Ordering and selection

Run `pen tool ink -- bench 'stable sorting' ranking- net_interest profile_grouped`
to compare full ordering and limited selections. The ranking workloads return
every selected index or ID to the native runner. Rust checks the complete
sequence against a full sort, including ties. The timings include input
construction and result transfer.

- `ranking-sort_wide` mixes both signs and varies all four bytes of finite
  F32 keys. Compare it with the repeated keys in `stable sorting`.
- `ranking-interest_wide` gives one observer a budget of one eighth of the
  scene and uses descending full-width IDs. `systems-net_interest_batch`
  keeps the budget at 16 and varies distance.
- `ranking-observers_scan` and `ranking-observers_indexed` compare 1, 2, 4, 16
  and 64 observers on the same 8,192 shuffled entities. Each observer has
  radius 6, a visibility mask and 16 slots. The indexed workload builds one
  grid with cell width 3 per batch. Both reuse the score buffer. Run
  `pen tool ink -- bench ranking-observers` to compare the cost including
  construction against repeated scans.
- `pen tool ink -- bench ranking-ticks` compares rebuilding a packed grid
  with updating a live grid for eight ticks, including the first build.
  Each tick queries 16 observers. On the seven later ticks, the same subset
  of 1, 82, 819, 4,096 or 8,192 entities crosses cell boundaries and wraps
  at the scene edges. The native reference computes positions from elapsed
  ticks and checks every returned ID against a full 3D scan and sort.
- `pen tool ink -- bench ranking-views` compares querying the live grid
  directly with refreshing cached results. Both runs include grid creation,
  eight ticks and every selected ID. Of 64 observers, 56 stay put and eight
  move each tick. Varying the number of moving entities from 1 through 8,
  82 and 8,192 measures local invalidation through full cache misses.
- `ranking-morph_slots` chooses eight targets by absolute weight, including
  equal magnitudes of opposite signs.

## Incremental rendering and change streams

Run `pen tool ink -- bench pipeline- incremental-event_ incremental-branch_ incremental-group_hashes`.

- Compare `pipeline-adaptive_`, `pipeline-tracked` and `pipeline-immediate`
  at 1%, 25%, 50% and 100% movement. The two `_cache` baselines use 1%.
  Each workload builds the same ECS population and encodes 16 Pen frames.
  After the cold upload, tracked writes move the leading group of entities
  every frame. Automatic timings include confirmation and transition costs.
  Check packet lengths, header checksum and the moving entity's position
  sum. These measurements cover guest work through encoding. Host rendering
  and GPU costs depend on the scene. The separate `pen-instances-` workloads
  start from prepared instance data.
- `pipeline-segments_single` and `pipeline-segments_batch` append the same
  stored draws with two payload vectors each. Both reuse frame storage.
- `incremental-event_` compares building and consuming contiguous and packed
  changes. `incremental-branch_` forks a common history 64 times, appends
  eight changes per branch and reads only those IDs. Compare the small and
  large sizes before choosing shared histories.
- `incremental-group_hashes` runs two independent folds over borrowed groups.
  Compare automatic scheduling with `SQUID_THREADS=1` and `SQUID_THREADS=2`
  using the same Wasm hash and CPU affinity. Keep contention measurements
  separate from runs with idle workers.
