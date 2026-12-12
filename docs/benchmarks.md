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

On Linux each size also reports `processCpuMilliseconds` and the raw
`processCpuSamplesMs`. This clock sums CPU time across the benchmark
process, including workers. It excludes time spent waiting for a core.
Use elapsed time for latency. Check both clocks when the machine is busy
or comparing worker counts. A parallel run can finish sooner and use
more CPU time.

## Stream and branch storage

Run `pen tool ink -- bench storage-input storage-audio storage-draw storage-replay storage-undo`.
The stream workloads include construction. Compare `_packed` with `_staged`
to measure consuming a packed stream directly versus converting it to rows.
Use `_rows` to check the cost when a producer can start with contiguous
storage. Compare both elapsed time and committed guest memory.

Run `pen tool ink -- bench storage-staged_host storage-packed_host` to
compare complete packets with parameterized meshes, trailing vectors,
spatial sounds and voices. Both workloads start with packed streams.
The packet fixture compares every lane independently of the timing run.

Replay forks the same command timeline 32 times and simulates each new
eight-command suffix. Compare `replay_auto` with `replay_packed_copy`
for a packed source. `replay_branch` starts with a sequence, which avoids
the initial conversion when the producer already knows it will branch.
Undo keeps 16 edited futures live after replacing
the redo entry and decoding the preceding scene. Both check that the
original timeline is intact. Sizes count commands or lanes per scene.

Run `pen tool ink -- bench storage-migrate` to insert two lanes midway
through a saved section. The fixture checks both sides of the edit, both
endpoints, the new length and the original source. At 32,768 lanes the
single-destination version used 512 KiB and 0.011 ms of median process CPU
time. The earlier slice-and-concatenate version used 768 KiB and 0.103 ms.

## Independent calculations

Run `pen tool ink -- bench storage-crowd blend_sync_batch compound_batch render_streaming_batch nearest-points`.
The crowd fixture checks every nearest index and horizontal force against
a direct sum. `storage-crowd_queries` includes the wire round trip and
individual queries. `storage-crowd_batch` transfers local positions and
groups four consecutive queries per traversal. The spatial order matters
when measuring the benefit of shared traversal.

Run `pen tool ink -- bench storage-streaming` with shuffled resident ages.
The room case has enough space for the pending load. The full case must
evict the oldest cell. Neither needs a full sort. The planner sorts on
the second eviction and preserves input order among equal ages.

The compound fixture checks mass, center, radius and inertia
for a row of spheres. The 16,384-part case exposes cancellation in F32
first moments. Compound summaries now accumulate mass, first moments
and tensor entries in F64 and return F32 values.

Use `SQUID_THREADS=1` and `SQUID_THREADS=2` for the same sizes and compiler.
Splitting individual part calculations into worker calls was substantially slower,
so work stays grouped by compound. Parallel speedups depend on what the
compiler dispatches and on the cost of copying captures.

### Storage measurements on 12 December 2026

Two paired Linux runs used `SQUID_THREADS=1`, CPU affinity 2–3, 20
warmups and nine samples per size. Each interval below spans the two
median process CPU times in milliseconds. Concurrent work made elapsed
times noisy. For example, the original crowd workload took 14.3–18.4 ms
of wall time and the batch took 5.3–8.9 ms. These are fixture results.

| Workload | Reference CPU ms | Updated CPU ms | Committed guest KiB |
| --- | ---: | ---: | ---: |
| 2,048 nearby agents, individual queries | 8.91–9.68 | 7.27–7.60 | 512 → 512 |
| Same queries, local four-agent batches | 8.91–9.68 | 3.31–3.66 | 512 → 448 |
| 8,192 cells, one eviction | 1.07–1.15 | 0.116–0.131 | 448 → 384 |
| 8,192 cells, room for the load | 1.03–1.13 | 0.110–0.124 | 448 → 384 |
| 32 forks from 32,768 packed IDs | 0.146–0.147 | 0.020–0.021 | 768 → 448 |
| 4,096 parameterized draws plus audio | 1.13–1.18 | 0.94–1.17 | 3,520 → 2,496 |

Crowd and streaming compare Ink `476ea65` and compiler `c97833b837cc`
with the updated library and compiler `89df57ff479f` (SHA-256 prefixes).
Replay and host compare the two paths in the updated build. The host
timings overlap. Its reliable gain was lower guest memory. Every replay
kept the same committed memory after warmup.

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

Run `pen tool ink -- bench pipeline- incremental-event_ incremental-branch_ incremental-group_hashes incremental-record_hashes`.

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
  `incremental-record_hashes` wraps each view and seed in a record.
  Compare automatic scheduling with `SQUID_THREADS=1` and `SQUID_THREADS=2`
  using the same Wasm hash and CPU affinity. Keep contention measurements
  separate from runs with idle workers.
