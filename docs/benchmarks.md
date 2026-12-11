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
- `ranking-morph_slots` chooses eight targets by absolute weight, including
  equal magnitudes of opposite signs.
