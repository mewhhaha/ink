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
