# Library measurements

## Measurement workflow

Run `pen tool ink -- bench`, optionally selecting workloads such as
`pen tool ink -- bench physics terrain`. The workload catalog is
`tools/native/workloads.json`; the report is `.cache/bench-library-native.json`.

Format 2 stores shared source hashes once in `dependencies`. Each module
records its Wasm hash and compile times. The recorded witnesses are fixed
at the catalog sizes. Recheck new cases independently before adding them.
The historical results below identify the runtimes used when measured.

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

## Game frame replays, 12 December 2026

Use a development export with its runtime symbols and the same scene and
script for each candidate. Keep game sources fixed, including animation
data. Changing the pose source during a Wchair run changed frame 302.

```sh
dir=$(mktemp -d /var/tmp/ink-replay.XXXXXX)
game=wchair
script='down=w wait=185 up=w key=c wait=400 down=w wait=160 up=w wait=12'
# For Gdev, use the following pair instead.
# game=gdev
# script='wait=100 console=7,0 wait=20 console=3,12 wait=40 click=470,150 wait=15 click=470,152 wait=15 click=471,150 wait=15 console=6 wait=60 move=480,330 wait=120'
pen export --project "../$game" --out "$dir/game"
pen packets "$dir/packets" --game "$dir/game" --script "$script"
node tools/profile-frames.mjs "$dir/game" "$dir/packets"
```

Compare the two packet directories with `diff -qr`, including inputs and
the final native snapshot. The Node probe reports `packet.bytes` for the
encoded frame, excluding the session envelope. It replays the
recorded inputs against an instrumented in-memory copy, verifies every
output byte, and omits the first 120 frames from the statistics. It targets
Squid ABI 8, session protocol 2 and version 1 scene files. The temporary
array, heap and stack counters record nonempty requests, including reused
blocks. The counters can overlap, so read each independently. In particular,
`runtime.stack.bytes` measures cumulative requests within a frame. Stack
rewinds allow the next loop iteration to reuse the same space.
Linear memory is the final Wasm buffer size. Host RSS is separate.

The table reports median guest milliseconds from three Wasmtime packet
replays with CPU affinity 2–5, reversing candidate order on the second
pass. It excludes GPU work. Every output and final snapshot matched.
Concurrent builds made tail times particularly noisy.

| Game | Frames | Baseline | Bulk encoding | With game changes | Baseline / final p95 |
| --- | ---: | ---: | ---: | ---: | ---: |
| Gdev crowd | 392 | 0.36 | 0.33 | 0.29 | 0.95 / 0.49 |
| Wchair movement and recovery | 762 | 2.16 | 1.00 | 1.00 | 3.96 / 2.27 |

In Wchair, 65 materials read one span of 3,072 floats. The guest avoids
768 KiB of repeated field stores on that frame. Median temporary array
requests fell from 146 to 128 and linear memory from 6,272 to 5,312 KiB.
That build still encoded the values for every material. In Gdev, changed
rows retain their clearing bounds so untouched wear can be copied in bulk.
Median temporary requests stayed at 126. Linear memory grew from 3,392 to
3,456 KiB. Neither game imported the parallel dispatcher in these builds.

### One sight field per frame

Pen `9981712` lets materials share a field at binding 3. Wchair sends
one 3,072-float patch with `render.push_field`. Its world and screen
materials name that owner with [`fieldSource`](squid.md#rendering-ui-sound-and-services).
This eliminates duplicate encoding, validation and texture updates.
Independent textures can still use separate patches.

These are paired replays of a later Wchair scene with 66 or 68 patches
per frame before sharing. The script above produced 762 frames. The
profiler and timings omit the first 120 frames.

| Measure | Shared guest span | Shared Pen field |
| --- | ---: | ---: |
| Median packet bytes | 945,956 | 145,416 |
| p95 packet bytes | 975,240 | 150,068 |
| Final Wasm linear memory, KiB | 5,312 | 3,264 |
| Median field upload calls | 66 | 1 |
| Median input texels | 202,752 | 3,072 |
| Median guest time, ms | 1.16 | 1.05 |

Guest times are the median of five alternating Wasmtime runs on CPUs
2–5. Individual medians overlapped. All inputs and final snapshots
matched. For each frame, resolving each original material through its
new binding gave identical patch bounds and values. All bytes outside
the field section and its two counts matched. Total packet bytes across
all frames fell from 722,391,400 to 108,537,328.

To separate host costs, run each export from a fresh data directory.

```sh
mkdir -p "$dir/data" "$dir/shots"
PEN_FRAME_TIMES=1 pen --game "$dir/game" --data "$dir/data" \
  --headless --mute --size 1280x720 --script "$script shot=last quit" --shots "$dir/shots"
```

In three alternating pairs on an RTX 4080 SUPER with the earlier 65–67
patch scene, median decode plus validation fell from 0.154 to 0.040 ms.
Median total frame time was essentially flat at 3.92 versus 3.98 ms.
At 640×360 it fell from 2.93 to 2.21 ms. Repeated 720p captures differed
by about 0.29 levels per RGB channel out of 255 both within and between
builds. The packet comparison is the deterministic check.

SHA-256 witnesses for the two pairs follow in baseline and final order.

```text
66–68   c35ed2304100d487802e0915513dc71eff60a6adc46332dae1b5aca76e86f583
        16c9c6828d610b79749d28f33b02c63fa1112673890088080d2c26e7c2b3e21e
65–67   b4cc6f7997f0821cc3bb15be7f2997e5ffa2ea34a3bcb2673b9dcee2e7a4c851
        7ac8d25e8c27f56516b33598285a40bc0d7e39510d114fc27f2d2b026ffc4543
Snapshot 4a7947f2be22e8350d6009f7f6a0cc8b26b1cd0afbddb318a8da3be5ad886cac
```

### Retained scenery and GPU pass timings

A later Wchair build used `instances.static_block` for the arches, pipes,
chains and visible grates. The block rebuilt on frames 0, 616, 665 and
712 (zero-based). The immediate prefix changed length 54 times. Pen
`b390f7e` keeps GPU slots relative to the block, so moving it does not
invalidate the layout. Smaller batches can also take immediate draws.

On the movement script above, Pen's decoder and retained scene resolver
reconstructed identical states and complete render frames for all 762
inputs. The final native snapshots matched. After warmup, median packet
size fell from 158,592 to 135,264 bytes and p95 from 163,048 to 139,908.
Rebuilds send the whole group with IDs and order, raising the maximum
from 163,844 to 164,976. Total bytes fell from 118,172,048 to 100,497,392.

Use `PEN_GPU_TIMES=1` with the headless command above for GPU pass times.
Draw counts are current. GPU samples arrive asynchronously and can repeat.
The GPU total spans the first to last timestamp. For wall-clock timing
leave GPU timestamps off because they can reduce overlap between passes.

The scene pass was the largest cost. The shaders now compute the wrapped
low and high probe coordinates once per axis and select between them for
each of the eight corners. This preserves edge clamping and negative
scroll offsets. A check of 2,212,722 axis lookups matched the old formula.

Using Pen `b390f7e` on an RTX 4080 SUPER, three pairs of headless
1280×720 replays reversed order on the second pair. Numbers below are
medians of run medians after 120 warmup frames. The movement script plus
a final screenshot and quit produced 764 rendered frames per run.

| Measure | Immediate draws and original shader | Retained block and shared probe indices |
| --- | ---: | ---: |
| Scene pass, ms | 2.958 | 2.383 |
| GPU total, ms | 5.342 | 4.626 |
| Instance upload calls | 10 | 7 |
| Instance upload bytes | 10,320 | 10,800 |
| Draw calls | 136 | 138 |

The retained block changes where batches split. Fixed GPU slots cut the
number of writes at the cost of slightly larger transfers and two extra
draws. The main GPU gain came from probe indexing. In a separate test of
the shader alone on an earlier scene, scene time fell from 2.76 ms to
2.03–2.08 ms. Skipping lighting at zero visibility did not consistently
help and was dropped.

With GPU timestamps off, per-run median frame times were 8.19, 9.68 and
7.49 ms before and 5.78, 5.65 and 8.54 ms after. Background work varied
and one pair regressed. The GPU timings and byte counts were more stable
than wall-clock times.
Final captures differed by about 0.4 levels per RGB channel out of 255
on both repeated captures and paired comparisons.

SHA-256 witnesses for the paired game exports and common snapshot follow.

```text
Before   8e7dfe85a18094728a26746542673abf77558e4a321a61876196ddb4ce0ab8af
After    63b064eaf44437dbfde6c9f05972264da0999202a99a71a17b0d758417b58674
Snapshot 106d85c27e08b7b284aeb6ba148da898195cec24501f05e6a099b705b00d9c05
```

### Query and worker measurements

Run `pen tool ink -- bench incremental-query_ incremental-group_hashes incremental-record_hashes`.
The join fixtures prepare the same intersection for 32 frames. At 8,192
entities, five paired runs on CPUs 4–5 gave the following median times.
They include creating both columns. The payload-only case built once and
returned 262,144 IDs in total. The edit case built 32 times, returned
261,616 IDs and ended at ID 8,159.

| 32 frames | Before (ms) | After (ms) |
| --- | ---: | ---: |
| Cached single column | 0.102 | 0.107 |
| Rebuilt single column | 0.425 | 0.368 |
| Cached intersection | 0.244 | 0.125 |
| Intersection with removals | 6.240 | 0.293 |

The cached single-column ranges overlapped. Its fast path is unchanged.
The cached intersection used 256 KiB, down from 320 KiB.

`firstCallsMs` records the first four calls at each size, including the
initial witness. The fold workloads start at 192 rows to exercise a cold
pool near the dispatch threshold. In five alternating runs on CPUs 6–7,
pooling the direct and record variants, the median sum of these four calls
fell from 0.620 to 0.497 ms. At 1,024 rows it rose from 2.535 to 2.665 ms.
At 8,192 rows it fell from 21.18 to 19.61 ms. Steady 192-row calls took
0.105 and 0.111 ms respectively. The main gain was avoiding cold setup on
short jobs. Worker timing remains sensitive to other processes.

Wasm SHA-256 values for the paired runs follow in baseline and final order.
Both worker runs used the same guest.

```text
Gdev    1112cfcb755f908bcc7827d663cc96642286e755cabc981c9e8e35ff1b734e45
        0f2fa2693482a2d18f3a9f074119640f8c46a8f187bcb56b0a0ba0916adbbd49
Wchair  09c0c95640b932352a34fd80aa531b38dbfff19d94a2b95c7b38bb0ac266a621
        825dec3faa49066ad6e5519b167eae36c139a54798a20bbd51b9d9f10be890e2
Queries 63328f036786f3c1657734dd2555f9649a048c665f368d09ae13c679d780be2a
        d8fc325bf8ff16dfdaa0ce0c5f85e2b05c236eb2e797517cecec6e98041f1b21
Folds   762e7172ff7fe9d3d43c41484997a62002431570b5e873d3542eb7d343c5ebe2
```

### Incremental scene hierarchies

Run `pen tool ink -- bench scene_edits scene_graph_batch`. Both edit
fixtures build the same forest of eight-node chains, start cold, then move
one root per tick for 31 ticks. The full path resolves all worlds each
tick. The incremental path keeps the world table and child links alive.
The sampled leaf translations sum to 720 in both paths. At 4,096 nodes,
the two paths visit 131,072 and 4,344 nodes respectively.

| Nodes | Full resolve, 32 ticks | Incremental, 32 ticks |
| ---: | ---: | ---: |
| 64 | 0.200 ms | 0.038 ms |
| 512 | 1.975 ms | 0.095 ms |
| 4,096 | 20.076 ms | 0.524 ms |

These are median wall times on a shared machine. At 4,096 nodes, median
process CPU time was 14.577 and 0.524 ms respectively. Both reached 960
KiB of Wasm memory. This measures Ink's hierarchy work in isolation.
The benefit depends on how much of the forest changes. A parent edit
visits all its descendants, and a topology change rebuilds the table.
Wasm SHA-256 was
`d6342b42f6a85fe53871809852b788f190a881c0e8099557dfdfe9532a2dcc21`.

### Resident culling and draw preparation

Pen `b737807` retains culling inputs and copies clean indirect templates
on the GPU before testing visibility. `PEN_GPU_TIMES=1` reports the
fixed instance count (`resident`), bytes a full culling upload would
require (`cull_input`) and bytes actually sent (`cull_upload`). These
exclude instance data and GPU-local copies. The full size includes the
padded view uniform that Pen `b390f7e` always uploaded.

Using the same frozen games for both hosts at 1280×720 on an RTX 4080
SUPER, discard 120 frames and include the final capture and quit frames.
Draw counts, instanced draw counts, instances, triangles and local shadow
counts matched on every measured frame.

| Game | Frames | Full culling bytes | Actual bytes | Frames with zero culling writes | Peak instance bytes before → after |
| --- | ---: | ---: | ---: | ---: | ---: |
| Wchair | 644 | 1,979,188 | 303,372 | 248 | 97,360 → 45,840 |
| Gdev | 274 | 689,384 | 39,160 | 169 | 57,360 → 16,400 |

Wchair had 224 fixed GPU slots at the median. Gdev's single retained draw
stayed on the CPU. Its larger immediate batches reused culling inputs.
Splitting CPU and GPU instance uploads avoids sending unused alignment
space. This cost 10 additional instance writes across the Wchair sample
and four across Gdev. Median instance bytes stayed at 10,800 and 5,760.

Use the Wchair movement script above. For Gdev use the same headless
command with this script before the final capture and quit.

```sh
script='wait=100 console=7,0 wait=20 console=3,12 wait=40 click=470,150 wait=15 click=470,152 wait=15 click=471,150 wait=15 console=6 wait=60 move=480,330 wait=120'
```

With GPU timestamps off, three alternating pairs gave median frame times
of 6.07 → 6.30 ms for Wchair and 1.51 → 1.31 ms for Gdev. Wchair's
baseline medians alone ranged from 4.63 to 7.19 ms under concurrent
load. Mean absolute differences between final images were 0.40–0.42
levels per channel out of 255 for Wchair and below 0.001 for Gdev,
similar to repeats of the same host.

Repeating three Wchair pairs on CPUs 2–5 gave 4.704 → 4.756 ms at the
median and 7.081 → 6.686 ms at p95. The frame-time results are mixed.
The reduction in bytes was repeatable. All six runs sent 10,543,440
instance bytes on the old host or 10,389,120 on the new host, including
warmup.

SHA-256 witnesses for the frozen guests and the two local release builds
include the concurrent work present in the checkouts at build time.

```text
Wchair  8fb45185b7b7d739ae7efe3d5294b2d25b208ef3db3c205c8d81284740c8aeb1
Gdev    beb8f705da24647a57bec310331218da2ebc2ae5fafc4cb438e31a317a123ff4
Before  cdd85f64899675c3bef30005725c8b01341fd3313025b949569d2aacd9e1dcd2
After   e2fa55cabc41b5a700cb14b8d5e3db083d971aea6977fb14a6a08b2f744bb20a
```

### Resident light lists and filtered probe lighting

Pen `9ae81a9` shares the 32 × 32 BRDF table's binding with two bordered
probe cascades. Forward materials request two filtered samples for each
of eight corners instead of reading and interpolating eight texels per
corner. The atlas costs about 2.24 MiB extra per environment on supported
devices. The renderer copies the live tiles on the GPU and packs texels
for secondary rays only when ray tracing is active. It keeps updating
temporal lighting, including when a light changes colour without moving.
Wchair uses Pen's environment, lights and surface includes with its own
shadows. Gdev already includes Pen's environment module.

Repeat the two scripts above with the previous host (`b737807`) and the
new host, the same guests, CPUs 2–5 and a 1280×720 headless target.
With `PEN_GPU_TIMES=1`, discard frames 1–120. The new counters compare
the bytes needed to upload each full active table with the actual writes.
The totals exclude uniform and light parameter updates, GPU copies and
driver acceleration structure builds.

| Replay | Table | Full bytes | Uploaded bytes |
|---|---|---:|---:|
| Wchair, 644 frames | Cluster ranges and light indices | 24,690,728 | 435,436 |
| Wchair, 644 frames | Ray scene records | 44,349,760 | 8,048,160 |
| Gdev, 274 frames | Cluster ranges and light indices | 8,033,680 | 0 |

All three Wchair runs gave the same byte counts. Gdev had no ray scene
updates. Per-frame draw and triangle counts matched across both games.
Mean absolute RGB differences in final captures were 0.409–0.414 levels
out of 255 for Wchair (0.409 between two baseline runs) and 0.0003 for
Gdev.

On the shared RTX 4080 SUPER, median Wchair scene time across three
alternating pairs went from 4.37 to 3.64 ms. Run medians varied from
3.59 to 4.57 ms before and 1.80 to 4.53 ms after. Two pairs had slightly
slower scene medians. The 10th percentile improved in all three pairs
(median 2.22 → 1.70 ms). GPU timestamps are asynchronous and can repeat.
One Gdev pair measured 0.467 → 0.455 ms for the scene.

With GPU timestamps off, Wchair frame medians were 15.79, 10.62 and
9.44 ms before and 8.77, 7.81 and 10.75 ms after. Median p95 fell from
25.95 to 21.13 ms. Concurrent workloads varied enough that these timings
do not establish a stable speedup. The upload reductions were repeatable.

The CPU still resolves edited branches. At 4,096 nodes, repeating
`pen tool ink -- bench scene_edits` gave 19.093 ms full and 0.571 ms incremental,
with the same 720 translation witness. These figures measure the existing
Ink code independently of the renderer changes.

SHA-256 witnesses for the frozen inputs and local builds follow. The
builds include concurrent changes in the working trees.

```text
Wchair  8fb45185b7b7d739ae7efe3d5294b2d25b208ef3db3c205c8d81284740c8aeb1
Gdev    beb8f705da24647a57bec310331218da2ebc2ae5fafc4cb438e31a317a123ff4
Before  e2fa55cabc41b5a700cb14b8d5e3db083d971aea6977fb14a6a08b2f744bb20a
After   2209f76f562107ae9e695ceeeed0995e629084cde970656dde578c10142a52b2
Env     e2d386b64b2d76e9fa19fde0d332acd9e8f873bad7fbdbf91a0aaf8ef9ac2baa
DDGI    27ad674af1a519da7e8003fb1839ff030ad72175b261e59d94a63974843e0f0a
```

### Incremental live probe updates

Ink `9edd630` adds `render.follow_probe_center spacing radius center focus`.
Wchair moves the grid by whole 4.2 m cells once the focus is more than
9.5 m from the grid center.
Pen `636d687` wraps the overlapping cells and resets lighting and relocation
in the entering slices. A cut resets the full grid. Fractional cell
translations, spacing changes and dimension changes rebuild explicit grids.

Pen uses a primary ray budget. It keeps the authored grid and varies the
density of refreshed cells. The first 12 frames refresh all cells.
After that, a quarter of the grid plus a quarter of the settling cells
are scheduled, rounding each term up. Entering cells and cells eight
frames old always run, even if they exceed the budget. Frustum coverage and
time since the last sample raise priority. When an object or light
changes, cells near its old and new bounds get priority for six
observations. This estimates convergence
without reading back the GPU. Distant effects of changes can take
several frames to propagate.

Using the frozen Wchair script and settings above, we compared Pen `9ae81a9` plus
the new pass timers against the complete change. Each of three pairs
used the same guest and assets. After 120 warmup frames, we took the
median of the sum of the five reported probe pass times for each run,
then the median across runs. Each run contributed 644 measured frames.
These GPU times exclude CPU scheduling, copies to the forward atlas
and forward shading. The probe passes now
have separate counters from `scene`.

| Wchair after warmup | Full | Incremental |
|---|---:|---:|
| Mean primary probe rays per frame | 18,432 | 6,938 |
| Median relocation time | 16 µs | 4 µs |
| Median time for all five probe passes | 79.7 µs | 66.1 µs |
| Median total GPU time | 4.282 ms | 4.308 ms |

Each pair reduced probe time (79.7 → 66.4, 79.7 → 66.1 and
79.9 → 66.1 µs). The overall frame results varied on the shared machine.
There was no clear end-to-end speedup. Pen cached unchanged instance
transforms. The ray scene needed new inverses and bounds for 44,639
of 277,186 instance records over 644 frames.
Draw counts matched. Final RGB differences averaged 0.409–0.415 levels
out of 255 compared with 0.409–0.411 between full-refresh repeats.
Gdev had no active DDGI, matched draw counts and averaged 0.0004 levels
of difference on the paired replay.

The first adaptive implementation saved rays but took 78–79 µs versus
80 µs for full refresh. Relocation still scanned every ray serially
within each active cell. One GPU workgroup now reduces distances for
each cell and reconstructs just the winning directions. Ties keep the
first ray in sampling order.

A separate export of the updated Wchair game exercises grid shifts.
At 1280×720 with `PEN_GPU_TIMES=1`, entering the editor exposed 87
cells. Moving sideways and returning exposed 48 cells each time, so
144 of the 192 cells kept their history on each of those two shifts.
Use the same headless command with this script before capture and quit.

```sh
script='wait=135 down=Control key=e up=Control wait=36 shot=entered down=d wait=74 up=d wait=25 shot=shifted down=a wait=74 up=a wait=40'
```

SHA-256 witnesses for the local builds include concurrent checkout work.

```text
Full    4182accbf6679a914d5483b043c36abcabd448120ab8f09a789433c3667c4bf6
Final   79a594a6b51a81eae9943b16cfebba1652d73bed34a549af61feec53a58ebc11
Wchair  8fb45185b7b7d739ae7efe3d5294b2d25b208ef3db3c205c8d81284740c8aeb1
Editor  78ea8746a643072e03c81256d1708f95edb6ca85990afde6cbd02372bb7b9ee8
Gdev    beb8f705da24647a57bec310331218da2ebc2ae5fafc4cb438e31a317a123ff4
WGSL    6884003217d0a5c6179e8e7eb1be331a10594aeb9d37b6052e6aecf3314a2d55
Plan    18e4455be4b980395ee00b8d98d6faf06439b6aa0c01b3901041c23138eaf446
```

### Host submission and forward lighting

Pen `d97620f` adds a `submission` line to `PEN_FRAME_TIMES=1`. Its
seven wall-clock intervals separate setup, batches, item preparation,
resources, command recording, finishing the encoder and submitting the
buffer. The last two can include waits. Use `PEN_GPU_TIMES=1` separately
when investigating GPU passes.

We tested three ways to reduce submission work on the frozen Wchair
movement and Gdev editor replays above.

- Sorting opaque draws by depth within material batches changed Wchair
  scene time from 1.915 to 1.799 ms in one pair and from 1.760 to
  1.982 ms in the reverse pair. We dropped it.
- Splitting after shadows and finishing the two command buffers on
  separate threads cut median Wchair finish time from 1.868 to 1.294 ms.
  Submission rose from 0.717 to 1.449 ms. The frame took 4.402 and
  4.446 ms respectively. Repeated Gdev runs also failed to show a
  consistent frame gain. We removed the worker.
- Checking GPU batches against each local shadow face on the CPU
  eliminated some empty draws. With six faces the shadow pass took
  0.425 and 0.427 ms before, 0.426 and 0.423 ms after. We kept GPU
  culling alone.

Pen `d7cf858` shares the environment lookup between base and layered
materials, skips shadow sampling when a light's strength is zero and
simplifies direction and weight calculations for the eight live probe
corners. The diffuse product precedes the reflection lookup to preserve
the base lobe's floating-point rounding. Both the 1,200-case comparison
and rendered material reference passed.

The comparison uses the same Wchair and Gdev exports as the incremental
probe benchmark, Pen `636d687` as the reference, CPUs 2–5 and a 1280×720
headless Vulkan target on the RTX 4080 SUPER. Each of three pairs dropped
120 warmup frames, leaving 644 Wchair and 274 Gdev frames per run. We
reversed the order for the middle pair. The table gives medians of the
three per-run statistics in milliseconds. Both sets logged host times.
Only the GPU rows used GPU timestamps. Their asynchronous readbacks
can repeat across frames.

| Time in ms | Wchair before | Wchair after | Gdev before | Gdev after |
|---|---:|---:|---:|---:|
| GPU scene median | 1.813 | 1.630 | 0.440 | 0.438 |
| GPU total median | 4.556 | 4.225 | 1.452 | 1.535 |
| Frame median | 4.490 | 4.152 | 1.139 | 1.104 |
| Frame p95 | 6.141 | 6.902 | 2.224 | 2.245 |

Wchair scene times fell in all three pairs (1.813 → 1.630, 1.796 →
1.585, 1.846 → 1.662 ms). Gdev's named pass times changed little.
The GPU total includes gaps between passes. In three more Gdev pairs
with only GPU timestamps enabled and reversed starting order, the
median GPU total went from 1.720 to 1.501 ms. The two sets disagree
on the direction of the change in total time.

There was no reliable reduction in slow frames. Wchair p95s were
5.65, 6.14 and 21.05 ms before and 9.18, 5.59 and 6.90 ms after.
On the slowest 5% of frames in the first updated run, median queue
submission time was 5.85 ms. In the next two runs it was 0.49 and
0.56 ms, and finishing commands took 2.88 and 3.86 ms. Median batch
preparation stayed below 0.10 ms on those frames. More work on CPU
batch caching alone would have little impact here.

Draw counts matched throughout the six original GPU-timed pairs. Mean
absolute differences between final captures were 0.406–0.411 RGB
levels out of 255 for Wchair (0.403–0.407 between baseline repeats)
and 0.00031–0.00034 for Gdev.

SHA-256 witnesses for the local builds and shader sources follow. The
builds include concurrent checkout changes.

```text
Before  79a594a6b51a81eae9943b16cfebba1652d73bed34a549af61feec53a58ebc11
After   2274278b61b4f72fe8520bf2ac94c741ed73b2baf504de213aa67d3c5952fa4e
Surface 04f0629c2ee4d7724299ade1fc4dceca2b135582a5ddd12bc20eb43370e5f77c
Env     e8ffd3eadf8dd4e1f29e788ac238a3dd037d5579191b091178368fc8c48476c3
Lights  cf78bea75d63acc68c945d27e1ac310ce49f9056f30cfcaa52736bacdbcdc059
```

### Reusing shadow draws

Pen compares the individual mesh draws in a depth-only light view and
records a wgpu render bundle when the same list repeats. The cutoff of
16 visible meshes is a heuristic. Each joint palette slot has its own
commands so motion vectors still have the previous pose. Buffer contents
can change. Geometry replacement, bindings, dynamic offsets, LOD and
visibility changes invalidate reuse.

A single list per view missed every Wchair frame because the joint
buffers alternate. Keeping both slots still lost about a third of draws
to changing instance ranges. Sorting individual meshes together lets
instance batches and solids stay live. Contact depth and main camera
draws also stay live. The first prototype rebuilt every changed list.
The final version waits for a repeat to avoid recording transient lists.

The following comparison uses the preceding replay setup, the same
frozen exports and Pen `d7cf858` versus `6d886d1`. Wchair replayed a
mean of 508.6 draws and recorded 18.7 per measured frame. These counts
exclude direct draws and already valid local-light faces. No Gdev
view reached the recording threshold.

| Time in ms | Wchair before | Wchair after | Gdev before | Gdev after |
|---|---:|---:|---:|---:|
| Encode median | 0.406 | 0.309 | 0.081 | 0.080 |
| Finish median | 3.409 | 2.710 | 0.544 | 0.567 |
| Encode plus finish median | 3.818 | 3.041 | 0.625 | 0.652 |
| Frame median | 6.539 | 5.298 | 1.236 | 1.313 |
| Frame p95 | 12.558 | 8.838 | 2.427 | 3.012 |
| GPU shadow median | 0.433 | 0.437 | 0.089 | 0.087 |

Encode plus finish uses the sum for each frame before taking medians.
Load varied substantially during these runs. Wchair's baseline
frame median alone ranged from 5.28 to 9.95 ms. The full frame
differences in the table cannot be attributed to the change.

For a closer estimate, a separate diagnostic build switched reuse on
and off every 16 renderer frames, reversing the starting mode for runs
two and four. It used Linux thread CPU time around encoding and
finalization, keeping the mesh sort in both modes. We dropped the first
two frames of each block after warmup and paired adjacent blocks with
at least 12 samples each. Results are medians of the within-pair changes.

- Wchair used 0.193 ms less CPU time for encode plus finish (5.7%).
  It improved in 52 of 77 pairs. Encoding alone improved in 64 pairs.
  Whole-frame wall time fell by only 0.047 ms, with 40 of 77 pairs
  improving. This does not establish a frame-rate gain.
- Gdev used 0.006 ms more CPU time for encode plus finish (0.7%).
  Its small passes used direct drawing throughout.
  Four further release pairs with balanced ordering reversed the
  direction of the earlier slowdown. Median encode plus finish went
  from 0.723 to 0.712 ms and frame time from 1.712 to 1.672 ms.
  There was no consistent change for Gdev.

All 2,754 measured GPU-frame pairs matched on reported draw counts.
Mean absolute RGB differences between final captures were 0.402–0.412
levels out of 255 for Wchair and below 0.0006 for Gdev. A separate GPU
test moved a column and compared the resulting image to a fresh direct
draw pixel for pixel. Removing the column invalidated the bundle.

The release builds include concurrent checkout changes. The diagnostic
switch and thread timer were confined to the measurement build.
SHA-256 witnesses follow.

```text
Before      2274278b61b4f72fe8520bf2ac94c741ed73b2baf504de213aa67d3c5952fa4e
After       8326b61f4953626298cde74713a7dcfeb89f2017ad51ef295ef9795eeb576040
Diagnostic  f9c21896ce8a80c5db25e806bd2825b2b3c5c31df38ee4e6b833dd6581e5d5d4
```

## Prefabs and editor history

Run `pen tool ink -- bench scene_prefab scene_subtree`. The reference
uses Ink `7bec638` with the same new fixtures, workload definitions and
numerical checks. Both runs used the same Squid compiler and Pen/Wasmtime
development engine on CPUs 2 and 3, with one Squid thread. The native
runner was built separately in each checkout. Each cell gives median
process CPU time in milliseconds over nine samples after 20 warmups.

| Operation | Nodes | Before | After |
| --- | ---: | ---: | ---: |
| Instantiate and resolve | 16 | 0.00763 | 0.00518 |
| | 256 | 0.23543 | 0.04642 |
| | 2,048 | 9.50225 | 0.42126 |
| Delete, undo and redo | 16 | 0.00601 | 0.00399 |
| | 256 | 0.23114 | 0.04298 |
| | 2,048 | 11.91230 | 0.36686 |

The prefab uses descending IDs starting at U32 max. Two overrides target
each fourth node. Indexing the overrides preserves source order for each
field. Validation checks increasing IDs in one pass and uses radix sorting
for unordered IDs. The fixture checks world position, material and tag at
every node. Final Wasm memory fell from 1,088 to 896 KiB.

The editor removes one of two interleaved chains. It compacts the affected
suffix once and expands it backward on undo, using one temporary U32 per
suffix position. History still holds individual commands. The fixture
checks every surviving ID and parent after each operation. Final Wasm
memory fell from 640 to 448 KiB. Neither workload grew memory on replay.
Both produced identical numerical results at all three sizes. These
measurements include fixture construction and result collection.

SHA-256 witnesses for the paired runs follow.

```text
Compiler   2866a8cad2a58535c27b097eaec892180d3058b118425e3e0ba6ecf73c8e4909
Fixture    81faa0dc704ace0e7f7f9b4da578d4d3eac3a6361cab6130753f520ee032871c
Wasm old   6817146a409e2bfcd7d72d495ab402cc8f3a14f100d84833005db9e39af79ca3
Wasm new   18587756b3b08dbb154265c5f32f2a73316280b4f711b175fca68a622258eeca
Graph old  f57ade9cccb5e8f74ad8a507187c2f968642de511fd8293c929531a998e7a57c
Graph new  05b42d12484eea5a3ddb6210d7fed6818c93dd0d0bf12feac457c5bece639572
Editor old 8794d1a942844bc2ab409043be338eb6a05a272cf529ac0ba5cd016244e0096e
Editor new 8a318810cc6ed60e8a5e60ce0e7ddbadc74ae9a69770ed1f0d1a2cc4a7f20596
```

## Picking from packed brushes

Run `pen tool ink -- bench brush_scan brush_ceiling "editor picking and view projection"`.
The two scans build a shared face pool and cast 16 rays per call. Every
fourth column has a rotated box and every fourth ray misses. The ceiling
case follows Wchair's rule for hiding raised boxes. The Rust reference
checks the selected row, distance and local face index for each ray,
plus the Z component of the placement normal for ceiling picks.

The reference used Ink `f0a8b36` with the new workloads. Its ceiling
loop unpacked each row, tested the lower world bound, generated the
world planes, then intersected the ray. Both builds used the same
native runner and Squid compiler. We alternated build order across
three pairs on CPUs 2–3 with one Squid thread. Times are medians of
the three process CPU medians in milliseconds, each from nine samples
after 20 warmups. The machine was shared.

| Workload | Count | Before | After |
| --- | ---: | ---: | ---: |
| Editor scan | 16 brushes | 0.086 | 0.021 |
| | 128 brushes | 0.668 | 0.149 |
| | 512 brushes | 2.673 | 0.602 |
| Ceiling scan | 16 brushes | 0.156 | 0.031 |
| | 128 brushes | 1.160 | 0.194 |
| | 512 brushes | 4.695 | 0.759 |
| Existing pick and projection | 1,024 iterations | 0.712 | 0.594 |

The direct scan reads the stored span and clips against one transformed
plane at a time. A miss can stop early. Wchair computes exact bounds
only when the hit is closer than its current selection. All returned
values matched across builds and sizes. Wasm memory stayed at 192 KiB
for each scan and 64 KiB for the projection workload, with no replay
growth. These timings include setup and cover whole batches of rays.

A separate shortcut for brushes without rotation gave inconsistent
results and was dropped. At 16 brushes the full ceiling scan now costs
about 31 microseconds for 16 rays including setup. A persistent spatial
index could skip distant rows in larger scenes, but would need updates
for moves, rotations, clipping and undo. The small-scene measurements
leave little time to recover that maintenance cost.

SHA-256 witnesses follow.

```text
Compiler    2866a8cad2a58535c27b097eaec892180d3058b118425e3e0ba6ecf73c8e4909
Fixture old 126498247ef4058a96348c86aaabc8c0fd53415a58885a2e572f45e3b22dbc68
Fixture new b10767af4d4bfac408f03d98b7eb7a83081c7ffb4036a761d0c51a2c5a3f5292
Brush old   3534dd963f84d0f46b61fe37bf69551f621fc8df50bbd6ca64c6e2520f1b7af8
Brush new   9d5be0ed9daf98fbb1236fde73e5a5a9fb51a3abfbf04af9a9fe8ac7e18a3f86
Editor old  789d17c1d0a305d9f4bcc3fe775b6500a45880796667f284b2b8768cb4000906
Editor new  c4c0013157cb46738d31078286a2e1d2e6983b14e73540aaa0b2949e1a75fd73
Wasm old    bde6d1e025adbc502f26f8b61b15a5a9c0506a8e7a3437c171a8a6d011cce11b
Wasm new    e94e019bd55b082072fa513c28d87a95424af70c36a2d79c58f6338620b686b2
```

## Retained mesh runs and moving edges

Run `pen tool ink -- bench render-cache- pipeline-adaptive_ pipeline-immediate`.
The baseline is Ink `a7f87c0`. The updated mesh fixture seeds the plain
draw stream in place of the general payload cache, including in the
uncached control. Each call includes setup and 16 frames. Pipeline calls
also include ECS writes, journal reads and Pen packet encoding.

These are process CPU milliseconds per frame at 4,096 objects on a
shared machine. Each value is the median of three run medians divided
by 16, with 20 warmups and nine samples per run. We alternated build
order on CPUs 2–3 with one Squid thread.

| Workload | Before | After |
| --- | ---: | ---: |
| Static | 0.181 | 0.058 |
| 40 moving | 0.189 | 0.055 |
| All moving | 0.349 | 0.269 |
| All moving, uncached | 0.247 | 0.265 |
| Immediate, 1% | 0.333 | 0.163 |
| Immediate, 25% | 0.480 | 0.212 |
| Immediate, 50% | 0.455 | 0.280 |
| Immediate, 100% | 0.500 | 0.477 |
| Adaptive, 1% | 0.072 | 0.067 |
| Adaptive, 25% | 0.255 | 0.186 |
| Adaptive, 50% | 0.371 | 0.312 |
| Adaptive, 100% | 0.553 | 0.597 |

All numerical witnesses matched at every size. At 4,096 objects the
draw counts were 65,536, with position sums of 134,156,336 for static
frames, 134,157,184 for sparse frames and 134,246,384 for full motion.
The adaptive packets contained 126,352, 483,488, 856,224 and 1,593,504
words respectively, with a header sum of 74,728,560 and position sum
of 120. Committed guest memory was unchanged across all comparisons.
The cached mesh workloads used 2,560 KiB and uncached used 3,264 KiB.

The biggest gains came from copying unchanged runs in bulk. The
all-moving mesh stream finished within 0.004 ms of direct collection.
Timing at 100% movement in the adaptive pipeline was inconsistent.
The table shows an 8% slowdown. Repeating just `pipeline-adaptive_100`
and `pipeline-immediate_100` for five alternating pairs on CPU 3 gave
0.593 to 0.525 ms adaptive and 0.527 to 0.440 ms immediate. Treat the
adaptive result at full motion as inconclusive. The immediate path still
avoids confirmation and the initial retained upload for known motion.

SHA-256 prefixes for the measured inputs and modules follow.

```text
compiler                 bf62d367c2d5e8be
nativeRunner             a38b6c2c5177c46f
lib/render.sq            c9f61deed487b6f5 -> e543b1668b2a621d
lib/render/cache.sq      6e0839113ccf1c6a -> 3140b3fd309c35b7
lib/pen/instances.sq     dd385def6c710578 -> f2f4363f4e9bf9f4
tests/render-cache.sq    1fc7496f729b6494 -> aede993a00639765
tests/pen-instances.sq   8a37732336b59307 -> bac102093dd2b64f
pen-instances.wasm       b8aa706b9e5cf3c7 -> df64a3164d15ca75
render-cache.wasm        550fcacb0516da9e -> 80f21ea6f4dcf715
```

## Mixed mesh packets

Run `pen tool ink -- bench storage-staged_host storage-packed_host pen-instances- pipeline-adaptive_ pipeline-immediate_`.
The reference is Ink `3e6709e` with the same packet fixture. Previously a
single parameter or extra vector sent the entire frame through scalar
encoding. Both contiguous rows and packed streams now write the fixed
mesh lanes directly, validating each vector span as they go. At this
revision, inset payloads still used the generated encoder. See
[inset vectors and row copies](#inset-vectors-and-row-copies) for the
subsequent change.

Times below are median process CPU milliseconds per call across three
alternating pairs on CPUs 2–3 with one Squid thread, 20 warmups and
nine samples per size. Each call builds and encodes a frame with one
initial mesh, the indicated parameterized draws, one extra vector per
draw, and up to 128 spatial sounds and voices.

| Draws | Staged before | Staged after | Packed before | Packed after |
| ---: | ---: | ---: | ---: | ---: |
| 64 | 0.039 | 0.028 | 0.042 | 0.025 |
| 256 | 0.091 | 0.078 | 0.114 | 0.064 |
| 4,096 | 0.920 | 0.562 | 0.950 | 0.443 |

Committed guest memory fell from 3,520 to 2,624 KiB staged and from
2,496 to 2,048 KiB packed. Replaying all sizes produced no further
growth. Both paths preserved the largest witness of 117,467 lanes,
4,097 draws, 129 sounds, 128 voices and a final scalar of 6. The packet
test also compares a mixed frame with two copies of a smaller generated
draw section, including a prefix, absent parameters and clamped spans.

The machine was shared. Results for ordinary moving meshes varied more
than the mixed packet results. At 4,096 moving entities the full
adaptive pipeline took 0.688 to 0.652 ms per frame and immediate took
0.480 to 0.459 ms. At half motion adaptive went from 0.345 to 0.350 ms
and immediate from 0.346 to 0.357 ms.

Plain immediate packets took 0.226 to 0.260 ms per frame in that run.
A focused repeat over five alternating pairs on CPU 4 measured 0.259
to 0.262 ms, with 512 KiB less committed memory. The packed mixed case
still improved from 0.977 to 0.571 ms in that repeat.

Using the [game replays](#game-frame-replays-12-december-2026) above,
762 of 762 Wchair frames and 292 of 392 Gdev frames had at least 32
main draws with parameters or extra vectors. Every input, output and
final snapshot matched byte for byte. Across three alternating pairs,
Gdev's median guest time moved from 0.27 to 0.25 ms and Wchair's from
1.23 to 1.24 ms. Whole-frame timings overlapped. Wchair's final Wasm
linear memory fell from 3,136 to 3,072 KiB and Gdev stayed at 3,392 KiB.

SHA-256 prefixes for the measured inputs and modules follow.

```text
compiler                 bf62d367c2d5e8be
nativeRunner             89490219b440d394
lib/pen/host.sq          730cb691ac645804 -> 57ad7fcf0101bbca
tests/pen-instances.sq   9b3aeaf56978f611
protocol_render.sq       68a48ff9e9e38b04
pen-instances.wasm       df64a3164d15ca75 -> 7c5a9fbe8175cc3d
Gdev game.wasm           558e73778822fe7f -> e14ffd9c5ec2ad1d
Wchair game.wasm         e94340920b759b74 -> eea22ac6ec703d57
```

## Joint palettes and packet encoding

Run `pen tool ink -- bench skin-packet-`. Each rig has 65 joints in
reverse node order. The staged workload computes an intermediate palette
and appends it to the frame. The direct workload uses
`render.push_skin_pose` to append the same matrices in one pass after
mapping validation. Both encode the whole packet, including a morph
weight and a trailing draw vector.

The reference is Ink `4ac7a21` with the staged fixture. That revision of
the adapter used SIMD stores for each matrix with at least 32 joints
and short subsequent fixed sections. The current adapter handles all
[explicit joint palettes](#shared-joint-palettes) in blocks.
The following times are median process CPU milliseconds per call across
three alternating pairs on CPUs 2–3, with one Squid thread, 20 warmups
and nine samples per size.

| Rigs | Joints | Before | Staged | Direct |
| ---: | ---: | ---: | ---: | ---: |
| 1 | 65 | 0.027 | 0.025 | 0.016 |
| 16 | 1,040 | 0.198 | 0.087 | 0.133 |
| 64 | 4,160 | 0.640 | 0.338 | 0.451 |

The machine was shared. At 16 rigs the staged medians spanned 0.087–0.146
ms and direct spanned 0.087–0.149 ms. The direct path saves temporary
arrays. Its timing advantage over staging was inconclusive. All variants
committed 1,728 KiB with no growth in rotating replays. The 16-rig
witness was 20,802 lanes, 1,040 joints, draw 15, joint 64, translation
0.5, morph weight 0.75 and final vector component 4. Packet tests compare
every lane and exercise overlapping header moves with one main draw.

In the [Wchair replay](#game-frame-replays-12-december-2026), a median
frame contained 1,100 matrices, or 20,900 of 34,181 lanes. Wchair now
computes the initial world pose once per group, copies it into reusable
working storage for each character and appends the fitted pose directly.
The median temporary array request volume per frame fell from 129,692
to 18,108 bytes. Median heap requests stayed at 30,080 bytes and final
linear memory at 3,072 KiB.

Three alternating Wasmtime replay pairs on CPUs 2–5 gave median guest
times of 1.23 and 1.08 ms after 120 warmup frames. The median of p95
times went from 2.59 to 1.95 ms. These timings include the Wchair
changes and exclude the GPU. All 762 Wchair and 392 Gdev packets,
inputs and final snapshots matched their respective baselines.

SHA-256 prefixes for the measured inputs and modules follow.

```text
compiler                 2a25a52ebb0722d4
nativeRunner             69792075245dac94
lib/animation.sq         6290f4f558d806fe -> ffcf407261ee8311
lib/render.sq            e543b1668b2a621d -> 40c1c78113794ff0
lib/pen/host.sq          57ad7fcf0101bbca -> 759aeae58c454e77
tests/pen-instances.sq   ff3873313fef1057 -> 20848e6665259351
protocol_render.sq       68a48ff9e9e38b04
pen-instances.wasm       98a7797a995eaf45 -> 0d6c214e4b07e02b
Wchair game.wasm         eea22ac6ec703d57 -> 152959763e30b00a
```

## World-space branch rotations

Run `pen tool ink -- bench animation_rig-branch`. The two workloads make
eight overlapping branch edits per 67-node rig. The scalar loop rotates
the relative position and each basis vector separately. The SIMD loop
rotates all four together. Both include pose setup and a checksum.
A Rust reference permutes axes in both directions around the current
pivot. At 64 rigs the position sums were (318912, 283008, 247104) and
the weighted basis sums were (8416, 8576, 8736) for both loops.

Median process CPU milliseconds per call across three runs on CPUs 2–3,
one Squid thread, 20 warmups and nine samples per size follow. Both
versions committed 64 KiB.

| Rigs | Scalar | SIMD |
| ---: | ---: | ---: |
| 1 | 0.018 | 0.007 |
| 16 | 0.245 | 0.073 |
| 64 | 0.953 | 0.288 |

The [Wchair replay](#game-frame-replays-12-december-2026) compared Ink
`a31d9cc`, the new branch operation, then an additional Wchair change
that skips joint pairs outside conservative body bounds. Those bounds
grow with corrections during each contact pass. All six run orders used
CPUs 2–5. The process CPU column includes startup, warmup and writing
all 762 packets. The frame column gives the median of Wasmtime medians
after 120 warmup frames, excluding GPU time. Shared machine load made
wall time noisier than CPU time.

| Wchair variant | Process CPU (s) | Frame (ms) |
| --- | ---: | ---: |
| Baseline | 0.960 | 1.195 |
| Branch rotation | 0.807 | 0.935 |
| Rotation and contact filtering | 0.645 | 0.670 |

Every input, output and final snapshot matched. Wchair linear memory
stayed at 3,072 KiB. Gdev's 392 frames and snapshot also matched.

SHA-256 prefixes for the measured inputs and modules follow.

```text
compiler                 67e5eb5f643dbf98
nativeRunner             108037422a544705
lib/animation.sq         142bbad4fe2c5445
tests/perf/animation_rig.sq  28f5e96d154b899f
animation_rig.wasm       cd8e826bcb2a43c0
Wchair rider_pose.sq     b8637e5831912ec9 -> 98f4c1b9c1afa81c
Wchair ragdoll.sq        ff2e3f00defa9d4f -> df19956d3759454b
Wchair game.wasm         d8900c7e7b5dcacf -> db73c1e6ce15d911 -> 5f904259ea936af0
```

## Placing moving collision hulls

Run `pen tool ink -- bench geometry-place-hulls`. Each call scales and
rotates a local hull, translates each copy, appends the results to one
geometry pool, then checks the bounds of all stored hulls. For 256 hulls
the sums of maximum X, minimum Y and maximum Z were 35712, −256 and
2304, with 1536 planes. The shared-pool test also checks every vertex
against the plane of its transformed face.

The table gives median process CPU milliseconds across three runs per
variant with the same settings as the branch benchmark. Writing directly
to the destination removes four temporary arrays per hull. Both runs
committed 320 KiB. The single-hull result was within run-to-run variation.

| Hulls | Temporary arrays | Direct |
| ---: | ---: | ---: |
| 1 | 0.0045 | 0.0047 |
| 32 | 0.045 | 0.039 |
| 256 | 0.340 | 0.290 |

Wchair's 1,800-step debris check trapped in `runtime.stack_slow` on
`a31d9cc` and passed with direct placement. Four alternating replay pairs
compared that original baseline to the final build with all three changes.
Median process CPU time fell from 0.818 to 0.580 seconds, and median
guest frame time from 1.060 to 0.625 ms. These pairs ran separately
from the three-way comparison above. The contact bounds added one heap
request per median frame, taking requested bytes from 30,080 to 30,608.
Committed linear memory stayed at 3,072 KiB. Both games matched every
baseline packet and snapshot.

Two further experiments changed affine composition across the library.
Wchair replay CPU medians were 0.614 seconds before, 0.619 with forced
inlining, and 0.615 with SIMD composition. Neither change was retained.

SHA-256 prefixes for the measured inputs and modules follow.

```text
compiler                 67e5eb5f643dbf98
nativeRunner             2d072a324d668c00
lib/physics/shapes.sq    2fa20221b25a9a44 -> 6746cc0530c2ae1e
tests/perf/geometry.sq   d8e0a4a6a0efebdb
geometry.wasm            3638c1885f13a0b4 -> 7526a3b74208799a
Wchair game.wasm         d8900c7e7b5dcacf -> 7e521d9b3771f24b
Gdev game.wasm           97eb885bc024c34a
```

## Sight rays from a shared origin

Run `pen tool ink -- bench ray-fan-`. Both workloads cast a fan at
a hexagonal column. Each ray gets the same box test. The direct loop
reads constant vertices and computes each edge as needed. The prepared
loop includes building a six-edge buffer once per fan. Rust checks every
returned parameter against the analytic entry at `x = 1 + abs(y)` up
to the corners at (2, ±1). Rays outside that span return 8.

Median process CPU microseconds per fan across five runs on CPUs 2–3,
one Squid thread, 20 warmups and nine samples per size follow. Both
workloads committed 64 KiB.

| Rays | Direct | Prepared |
| ---: | ---: | ---: |
| 16 | 3.19 | 3.29 |
| 256 | 12.00 | 11.18 |
| 1,024 | 38.76 | 33.22 |

Preparation alone was slower for constant vertices. Using the signed
gap to skip divisions for edges that cannot change the entry or exit
made the larger fans faster. The 16-ray runs overlapped.

The [Wchair replay](#game-frame-replays-12-december-2026) now prepares
each nearby blocker once for 1,024 directions and shares intersections
between two height layers. It also sizes the contact bounds array once
per simulation step and overwrites it on each pass. Six runs per variant
on CPUs 2–5 covered every order of baseline, prepared and prepared with
a precomputed direction table. The game sources were held fixed for the
comparison. Median CPU seconds for the whole replay were 0.683, 0.608
and 0.620 respectively. The table added 7,130 Wasm bytes and was
discarded. Median guest frame time after 120 warmups fell from 0.830 to
0.740 ms. Shared machine load made elapsed times variable.

Median heap requests fell from 159 to 148 per frame and requested bytes
from 30,608 to 26,120. Temporary array requests rose by 528 bytes, from
18,108 to 18,636. Linear memory stayed at 3,072 KiB. All 762 inputs,
packets and the final snapshot matched. A second comparison on the live
checkout after independent audio edits also matched byte for byte.

Measured SHA-256 prefixes follow. The library source gained comments
between the Wchair and fixture runs.

```text
compiler                 ccf4904ea734271e
nativeRunner             268b9a8f1ec20569
lib/spatial/rays.sq      2c9643f0a0f91f18 -> 83c634a259fd063f
tests/perf/ray_fan.sq    c11fb5d5354b4a7a
ray_fan.wasm             fa6b595142989029
Wchair camera_vision.sq  a1a03c3fbcf15b3d -> 736a8e38b1bd6128
Wchair wheelchair.sq     c0921ef08bb0b044 -> 5f8355a88ed20ec4
Wchair ragdoll.sq        ff1dc3c9c0061626 -> fd3522e329ef4388
Wchair game.wasm         26168c80519c94a6 -> da52f147abcedfad
```

## Inset vectors and row copies

In 292 of 392 Gdev packets, ten vectors on the last icon sent the whole
frame through the generated encoder. The block writer now defers inset
vectors until after all main draw vectors. It also reads fields directly
from borrowed rows. This avoids copying 76 bytes per joint and 100 bytes
per contiguous draw to the invocation stack in the measured Wasm.

Run `pen tool ink -- bench icons-packet-encode crowd-packet-encode`.
The reference was Ink `9fc7937` with the same fixtures and pinned compiler.
Each call builds one frame and encodes it 16 times into a reused buffer.
The table gives amortized process CPU microseconds per packet, including
setup, across five alternating pairs on CPU 4 with one Squid thread.
Each cell is the median of five medians after 20 warmups and nine
samples per size.

| Frame | Before (µs) | After (µs) |
|---|---:|---:|
| Four insets, 32 main draws | 7.69 | 6.78 |
| Four insets, 198 main draws | 23.75 | 15.84 |
| Four insets, 1,024 main draws | 111.31 | 65.89 |
| 266 draws, 1 joint | 19.45 | 20.38 |
| 266 draws, 1,100 joints | 41.44 | 34.15 |
| 266 draws, 4,160 joints | 107.48 | 87.62 |

The one-joint median rose 4.8% with overlapping run ranges. Batching
the packet header copy gave inconsistent results and was dropped.
Linear memory stayed at 512 KiB for icons and 1,792 KiB for the crowd.
The middle sizes returned `[6138, 198, 4, 0, 1, 296]` and
`[29026, 266, 1100, 16, 59, 1099.5, 6008]`. These check packet length,
section counts, vector order or final joint data, and a sum across all
16 encodes.

Both [game replays](#game-frame-replays-12-december-2026) matched every
input, output packet and final snapshot byte for byte. After 120 warmup
frames the median cumulative stack bytes requested per frame fell from
453,024 to 342,928 in Wchair and 764,716 to 723,840 in Gdev. This measures
traffic through `runtime.stack`. Peak stack usage was not measured.
Median heap and temporary array requests were unchanged. Linear memory
remained at 3,072 KiB and 3,392 KiB respectively.

Across six alternating pairs on CPUs 2–5, median whole-replay process
CPU time including startup and file writes was essentially flat for
Wchair (0.546 to 0.547 s) and fell slightly for Gdev (0.174 to 0.170 s).
The first Wchair baseline took 4.831 s and is included. Median warmed
guest frame times were 0.625 to 0.635 ms and 0.265 to 0.250 ms respectively.
Shared machine load limits the precision of small timing differences.

Measured SHA-256 prefixes follow.

```text
compiler                 5a53384750b5e014
nativeRunner             a65bc66d3f407ffd
lib/pen/host.sq          759aeae58c454e77 -> 7bbd89fee68e99c4
tests/pen-instances.sq   f8fa06438cee56c9
pen-instances.wasm       42aab837fd2df7d0 -> 6d7d6b1a3dc7d61d
tools/profile-frames.mjs b9407a7d3cd3b7d2
Wchair game.wasm         7e5ed83c9cf2c0a2 -> 2aefefb6ad58274b
Gdev game.wasm           21e6356651bd7714 -> 658368c9973a852e
```

## Shared joint palettes

Run `pen tool ink -- bench skin-packet- crowd-packet-encode`. The reference
was Ink `cae0148`. Both versions used the same compiler, native runner
and game sources. Each cell below is the median process CPU time per
call in microseconds across seven alternating pairs on CPU 4, with one
Squid thread, 20 warmups and nine samples per size.

| 65 joints per draw, including packet output | 1 draw | 16 draws | 64 draws |
|---|---:|---:|---:|
| Staged before | 16.06 | 79.82 | 299.29 |
| Staged after | 13.55 | 45.44 | 162.40 |
| Direct before | 15.94 | 79.06 | 291.96 |
| Direct after | 13.47 | 45.74 | 158.61 |
| One pose shared by all draws | 13.52 | 23.04 | 57.30 |

The fixture fills out small scenes to 32 main draws. Staged builds a
temporary palette per rig. Direct appends into the frame. Shared appends
once and reuses the same matrix span. All three send 1,040 joint rows at
16 rigs and return `[20802, 1040, 15, 64, 0.5, 0.75, 4]`. The last four
values check joint index, translation, morph and trailing vector. Linear
memory was 1,728 KiB for staged and direct, 768 KiB for shared.

The original producer made two 76-byte stack copies per posed joint in
Wasm. Filling reserved rows in place reduced median stack requests in
the Wchair replay from 342,928 to 183,408 bytes per frame. Separating
draw metadata from the matrices reduced that further to 175,144 bytes
and allowed shared spans. A 65-joint palette now occupies 4,180 bytes
including one 20-byte binding, down from 4,940 bytes before capacity
rounding. The animation loop computes all four columns together with
SIMD, preserving affine composition order.

The separate 266-draw encoding fixture builds a frame once and writes
16 packets. At 1, 1,100 and 4,160 joints, amortized CPU microseconds per
packet changed from 19.88 to 20.09, 32.89 to 31.50 and 67.96 to 63.58.
The one-joint ranges overlapped. The middle witness remained
`[29026, 266, 1100, 16, 59, 1099.5, 6008]`.

All 762 Wchair and 392 Gdev [replay](#game-frame-replays-12-december-2026)
inputs and packets and both final snapshots matched byte for byte.
Six alternating pairs on CPUs 2–5 gave the following medians. CPU time
includes startup and file writes, including the 3.919 s first Wchair
baseline. Guest frame times omit the first 120 frames.

| Game | Replay CPU (s) | Guest frame (ms) | Linear memory (KiB) |
|---|---:|---:|---:|
| Wchair | 0.438 → 0.425 | 0.460 → 0.445 | 3,072 → 2,944 |
| Gdev | 0.141 → 0.144 | 0.200 → 0.200 | 3,392 → 3,392 |

Wchair crossed 1,024 joints at frame 176. Heap requests reached 155,996
bytes there, offset by a smaller initial allocation. Including startup,
the total requested across all frames rose by 200 bytes to 21,291,900.
Gdev used no joint palettes. Its median stack traffic rose from 723,840
to 725,632 bytes per frame. Timing ranges overlapped on the shared machine.

None of Wchair's 13,918 warmed draw palettes matched another in the same
frame. Across adjacent frames, 204,720 of 692,810 joint rows belonged
to byte-identical complete palettes. Cross-frame caching would require
retained pose data and invalidation. Even perfect reuse would still
require writing every row into the current packet.

Measured SHA-256 prefixes follow.

```text
compiler                 ca3cdb874d9a00da
nativeRunner             1e2cd62ffb9c6b15
lib/animation.sq         142bbad4fe2c5445 -> 2589cd22271dcfc7
lib/render.sq            40c1c78113794ff0 -> 038dc7f3f1c6f23a
lib/pen/host.sq          7bbd89fee68e99c4 -> 9da2a84c05d1f544
tests/pen-instances.sq   f8fa06438cee56c9 -> 1df72db52b433ac6
pen-instances.wasm       6d7d6b1a3dc7d61d -> 98e63c184a0aae3f
Wchair game.wasm         2aefefb6ad58274b -> 88d3dca1a9ab5cb1
Gdev game.wasm           658368c9973a852e -> 9de034ca05ac4c32
```

## Keeping joint palettes between frames

Run `pen tool ink -- bench skin-packet-direct skin-frames-`. Each
16-frame call includes the cold frame, 16 rigs of 65 joints, alternating
draw order and all packet writes. The refresh path retains matrix slots
by rig and updates only moving rigs. The table shows median process CPU
microseconds per call across five runs on CPU 4 with one Squid thread,
20 warmups and nine samples per size.

| Moving rigs | Rebuild all | Refresh | Weighted translation |
|---:|---:|---:|---:|
| 1 | 1,003.39 | 486.26 | 262,200 |
| 12 | 1,060.64 | 931.15 | 273,552 |
| 16 | 1,071.77 | 1,045.48 | 277,440 |

Both paths used 448 KiB and returned 20,410 packet lanes, 1,040 joints
and the sum above. The native reference weights each translation by its
current draw position. With every rig moving, the timing ranges overlapped.
The existing direct path at 1, 16 and 64 draws changed from 22.49, 85.04
and 275.21 µs in `dd99a2c` to 23.00, 81.55 and 224.90 µs. The small
one-draw increase was within the observed variation.

Wchair keeps 905 matrices for 19 bodies in the existing frame pool.
It compares 285 landmark positions (3,420 bytes of data) before fitting
a visible body. Later arrivals use transient slots. A separate cache
that copied the ledge poses into each frame cost another 64 KiB of linear
memory. Keeping a prefix avoids that copy and requires the caller to
invalidate the layout on reset or a rig change.

All 762 Wchair and 392 Gdev [replay](#game-frame-replays-12-december-2026)
inputs, packets and final snapshots matched byte for byte against
`dd99a2c`. Gdev uses no skin palettes. Wchair also skips copying its
whole game state when checking collision revisions and reading the lift.
The original 1,800-step debris test exhausted the Wasm stack with and
without pose reuse. After the smaller reads, both that test and a
separate 1,860-step run passed. Longer loops can still retain stack data.

| Wchair warmed median per frame | Before | After both changes |
|---|---:|---:|
| Heap requests | 152 | 112 |
| Heap bytes requested | 28,008 | 19,700 |
| Open array bytes requested | 18,876 | 15,132 |
| Stack bytes requested | 183,712 | 182,540 |
| Packet bytes | 138,692 | 138,692 |

Linear memory stayed at 2,944 KiB. Six alternating pairs on CPUs 2–5
gave median whole-replay process CPU times of 0.477 and 0.459 s including
startup and file writes. All six pairs improved. Median guest time after
120 warmup frames went from 0.555 to 0.545 ms. An earlier six-pair run
with just pose reuse measured 0.528 to 0.475 s and 0.610 to 0.565 ms.
Machine load varied, so the two series cannot isolate the cost of the
collision changes.

Measured SHA-256 prefixes for the fixed source copies follow.

```text
compiler                 ca3cdb874d9a00da
nativeRunner             da5df80c9b1f076e
lib/animation.sq         2589cd22271dcfc7 -> 9179178e241549a4
lib/render.sq            038dc7f3f1c6f23a -> b4afcb5d4e236284
tests/pen-instances.sq   1df72db52b433ac6 -> 54c585867d185de8
pen-instances.wasm       98e63c184a0aae3f -> 4fd4802743d7e5f8
Wchair game.sq           65138bcf6b85fd0b -> 0b73418f8c84b4da
Wchair gaol.sq           cc51d66fe2188501 -> ebcdb7d8a6d56dc6
Wchair presentation.sq   bbe2218be0ce2a5e -> 430687cb99469074
Wchair game.wasm         0c4d320b89072094 -> af0bf0f9516d368f
Gdev game.wasm           9de034ca05ac4c32 -> a00c1f87c6b9a1db
```

## Sustained contact solves

The previous cache selected one of two arrays with a changing Boolean.
In the large Wchair simulation record, that change prevented the loop
from reclaiming solver scratch. Wchair stored the selector in a separate
one-element array and restored it for each solve. This kept the stack
bounded at the cost of an extra owner and a per-tick handoff.

Ink now finishes all warm-start reads before modifying the same contact
array. It reuses the first endpoint column of the wake graph to identify
surviving contacts, compacts them in order and merges from the end.
The all-awake case bulk-appends the new rows. At a steady 81 contacts
the two arrays previously held 7,776 bytes of contact values. One array
holds 3,888 bytes. These counts exclude capacity rounding and scratch.

The local Wchair comparison used the same in-place collision hull updates
in every variant. A private copy ran the original 1,800-step debris test
for 3,600 steps, kicking all 12 bodies every 30 ticks. Pen ran the test
without instrumentation. A separate Wasm probe sampled live stack bytes
after each simulation step before the enclosing loop could rewind.

| Cache | Step 600 | Step 1,800 | Step 3,600 |
|---|---:|---:|---:|
| Two arrays, selector directly in the record | 45,348,416 | trapped after 1,780 | — |
| Two arrays, Wchair workaround | 1,540,368 | 1,540,368 | 1,540,368 |
| One array | 1,466,608 | 1,466,608 | 1,466,608 |

The peak sample fell from 1,541,216 to 1,467,440 bytes versus the working
baseline. A separate trace compared every debris snapshot and all 249,016
contact rows, including full-width ids, points, normals and both impulses.
The two completed runs matched across all 14,587,968 bytes.

Run `pen tool ink -- bench physics-mixed-contacts prepared-physics-workload`.
The first fixture solves eight sphere supports per tick and puts alternate
spheres to sleep after the cold solve. It verifies row count and a weighted
sum of ordered U32 ids. At 512 ticks both versions returned
`[4096, 86016]`. The prepared fixture builds a static scene and runs
16 solves with eight moving bodies. All sizes returned
`[54.2900505065918, 128]`.

At 8,192 fixed boxes, the cache change alone left the prepared
fixture at 18,432 KiB. Checking body and collider fields without loading
whole source rows cut that to 15,616 KiB. Packing primitive rows directly
from the source fields brought it to 14,208 KiB. The mixed contact
fixture stayed at 64 KiB. Neither fixture grew on replay.

Timing separate processes was noisy on the shared machine. Across six
alternating pairs of runs on CPU 4, medians at 512 ticks were 8.281 and
9.094 ms. At 8,192 boxes they were 3.578 and 3.622 ms. To separate load
variation from solver cost, a temporary native runner loaded both modules
in one process. Their Wasm hashes matched the ordinary benchmark exactly.
It alternated which guest ran first on each pair, using one Squid thread,
20 warmup pairs and 200 measured pairs per size. Each call had to pass
the same numerical witness. The last column is the median of the individual
paired CPU time changes. Times in the middle columns are separate medians.

| Workload | `d6eaf3d` (µs) | One array and narrower reads (µs) | Paired CPU change |
|---|---:|---:|---:|
| 16 ticks | 240.8 | 237.3 | −1.7% |
| 128 ticks | 1,894.8 | 1,862.7 | −1.7% |
| 512 ticks | 8,347.8 | 8,063.9 | −1.4% |
| 256 boxes | 491.1 | 485.7 | −0.5% |
| 2,048 boxes | 1,057.9 | 994.0 | −5.6% |
| 8,192 boxes | 3,583.5 | 3,317.7 | −8.4% |

The largest prepared case improved in 145 of 200 pairs. The 256-box
case improved in 108, so the small difference there is inconclusive.

Measured SHA-256 prefixes follow.

```text
compiler                      af5895250f1c1785
nativeRunner (paired copies)  5ef2c3e5ae13b19a
nativeRunner (interleaved)    f1303746cdb65338
lib/physics.sq                b20307c1d0d13e7d -> 8f2e3b892424e293
lib/physics/prepared.sq       325d71b8c4349c16 -> 2d86c4478225e88d
lib/physics/scene.sq          594d3a773f944f4f -> 39116ee711c7387c
tests/physics_support.sq      701d726bdee78443 -> d6b4d89d2f545d15
tests/cache.sq                079e43e510062c08
tests/prepared-physics.sq     9f9200c1dc1dd334
cache.wasm                    f67d3d10fce74883 -> 4ec9f4a277a9411a
prepared-physics.wasm         31bbf1accfdb3525 -> ae5de2ba68f854be
Wchair game.sq                31e60a4291a7b588
Wchair debris_physics.sq      3f842081342f601e -> 796e8855247b70ab
3,600-step test Wasm          45fbc2c918b5b78b -> cf483e9a5c9bfb2c
debris and contact trace      fb95c49d14bf22d9
```

## Reusing fixed scenery and moving brush hulls

Run `pen tool ink -- bench prepared-physics-brushes prepared-physics-workload prepared-physics-reference`.
The brush case loads twelve moving six-plane brushes and twelve fixed
supports. Each solve changes the yaw and reuses contacts. An edited plane
requires a reload. The 128-step witness (summed result height and contact
count) stayed at `[742.4921264648438, 6144]`. The sphere case includes
one cold build and 16 solves. Its witness stayed at `[54.2900505065918, 128]`
for both prepared and rebuilt scenery.

Caching local hulls saves the plane intersections on every subsequent
placement. It keeps both the authored planes and the local hull. For
fixed sources the collision scene already owns the geometry, so preparation
retains only poses and optional rigid bodies for solving. This brought the
8,192-box case from 14,208 to 12,928 KiB. The brush case used 192 KiB
before and after. Neither grew on replay.

The machine was busy enough that separate wall times were misleading.
For example, the 128-step brush case took 43 and 113 ms of elapsed time
but 31.7 and 21.5 ms of process CPU time. A temporary native runner loaded
both Wasm modules in one process on CPU 4 with one Squid thread. It used
the same benchmark fixture on both sides, omitting the new tests that
require the new API. It alternated the order for 20 warmup pairs and
200 measured pairs per size and checked exact witnesses on every call.
Times below are median process CPU times. The final column is the median
of the differences within each pair as a percentage of the original time.

| Workload | `6aeeb00` (µs) | Reusing geometry (µs) | Paired CPU change |
|---|---:|---:|---:|
| 1 brush step | 221.1 | 218.1 | −1.8% |
| 16 brush steps | 4,025.2 | 3,050.9 | −24.7% |
| 128 brush steps | 29,953.5 | 22,063.5 | −25.9% |
| 256 fixed boxes | 837.2 | 829.3 | −1.1% |
| 2,048 fixed boxes | 1,803.6 | 1,659.1 | −7.8% |
| 8,192 fixed boxes | 5,173.3 | 4,713.6 | −9.7% |

The largest brush case improved in 200 of 200 pairs and the largest box
case in 167. The 256-box case improved in 105, so its timing is inconclusive.
A separate experiment deferred copying moving hulls until a sweep hit.
The isolated Wchair step changed from 323 to 321 µs and the full step
from 1,288 to 1,307 µs. That experiment was dropped.

Wchair's sustained debris scenario has 397 fixed sources, twelve loose
brushes and a player capsule. Wchair now prepares the fixed sources at
collision rebuilds and keeps the capsule with the moving sources. A
temporary guest recorded all twelve body snapshots and each cached contact
after every step at 60 Hz with renewed motion every 30 steps. The complete
1,800-step trace including 126,704 contacts matched byte for byte.

For timing, two temporary exports in the same Wchair guest captured only
the final snapshot and contacts. Node 24.19.0 ran both guests on CPU 4,
alternating order with a one-step warmup, a full warmup and five timed
pairs. Every final packet matched. The median CPU cost per step, including
initialization spread over the run, fell from 4,565 to 356 µs for 120
isolated debris updates and from 4,817 to 866 µs for 1,800 full simulation
steps. Final linear memory for the latter was 3,008 and 2,880 KiB.
This measures simulation without rendering or host frame scheduling.

Measured SHA-256 prefixes follow.

```text
compiler (paired and Wchair)  af5895250f1c1785
compiler (ordinary bench)     98a98cbfc1acad89
nativeRunner (paired)         ae7e60acac75574f
nativeRunner (ordinary)       7eaa34fa2003c955
lib/physics.sq                8f2e3b892424e293 -> 603c5361b238f8ae
lib/physics/prepared.sq       2d86c4478225e88d -> 2ce4b366a3c0a00c
lib/physics/scene.sq          39116ee711c7387c -> e28f093336869625
tests/physics_support.sq      d6b4d89d2f545d15 -> 5f2929ed0417c929
tests/prepared-physics.sq     bf8b035465650ea9 -> 589253015e0fe315
prepared-physics.wasm paired  3f5dca9e5782f1bd -> 885fc75aec05e50e
prepared-physics.wasm normal  3f5dca9e5782f1bd -> 10cab564e5bbd443
Wchair game.sq                82f0cec32590560e
Wchair debris_physics.sq      796e8855247b70ab -> c2baf9cee9ddb22a
Wchair instrumented guest     aef8a1ebd8891a71 -> 6a5ec1b337bbe3a5
debris and contact trace      bf8257e1e74b6f2a
```

## Full-circle sight rays

Run `pen tool ink -- bench ray-fan-room-`. Both cases build an evenly
spaced fan and a square room with 32 panels along each wall. The reference
keeps one nearest distance per ray while visiting all 128 panels. The
second visits panels in the same order and uses `rays.fan_span` to clip
only rays between the two tangent corners, including a rounding margin.
Boxes at the origin still require the whole fan.

Rust checks each individual distance against the analytic room boundary
`8 / max(abs(sin(theta)), abs(cos(theta)))`. Both output arrays were
identical at every size. Each guest used 128 KiB with zero replay growth.
Median process CPU times in µs across five runs on CPU 4 with one Squid
thread, 20 warmups and nine measured samples per size follow.

| Directions | All panels | Angular spans |
|---:|---:|---:|
| 16 | 9.82 | 5.99 |
| 256 | 131.16 | 12.85 |
| 1,024 | 510.10 | 34.35 |

Wchair keeps 1,024 directions and their reciprocal components in a
caller-owned array. It reuses one edge buffer across blockers and shares
hits between the two vision layers. In a separate 240-step comparison,
keeping the array across frames reduced median simulation CPU time from
288 to 274 µs per step compared with generating it each frame.

For the 1,800-step debris scenario, a temporary fixture recorded both
visibility layers, metadata, body snapshots and contacts every tick.
The traces matched byte for byte. With Node 24.19.0 on CPU 4, five
alternating pairs after warmup took 857 and 335 µs of median CPU time
per simulation step. Linear memory went from 2,880 to 2,944 KiB in this
fixture. The test guest includes initialization in the timed run.

In the exported game, all 762 recorded inputs, output packets and the
final snapshot matched. Across six alternating pairs on CPUs 2–5 the
median process CPU cost of the full Pen replay fell from 0.474 to
0.446 seconds. The median of guest frame medians after 120 warmup frames
fell from 0.555 to 0.510 ms. Linear memory stayed at 3,776 KiB in
`tools/profile-frames.mjs`. The 95th percentile of heap bytes requested
per frame fell from 27,564 to 23,816. These measurements exclude GPU time.

Measured SHA-256 prefixes follow.

```text
compiler                      98a98cbfc1acad89
nativeRunner                  ab411b6e84912447
lib/spatial/rays.sq           83c634a259fd063f -> 24d2b25a58e6f426
tests/perf/ray_fan.sq         cf879e964963591e
ray_fan.wasm                  8b61535b6fa41e15
Wchair camera_vision.sq       426d895672017282 -> 7bee64e69b69eca7
Wchair game.sq                14388b3e2f092630 -> 4c7d8d337e04f846
Wchair instrumented guest     bd9dc35e6c65e0e8 -> c56f35e7248e5b46
Wchair exported game          ca6f57cf96b8fea2 -> c25175a221dcb395
vision, bodies and contacts   f66552d298d44ff0
```

## Convex edge projections

Run `pen tool ink -- bench contact prepared-physics-brushes`. For each
potential edge axis, the solver projects a vertex from each hull at a
time. The minimum projection on the second hull can only decrease and
the maximum on the first can only increase. Once the gap cannot beat
the best accepted contact or separate the shapes, the solver stops
projecting vertices on that axis. It still visits the remaining axes.

A temporary native runner on CPU 4 alternated the original and updated
modules for ten warmup pairs and 100 measured pairs per size with one
Squid thread. At 256 iterations the contact witness stayed at
`[256, -1408, 0]`. Median process CPU times went from 673.0 to 628.3 µs
with an improvement in 84 pairs. The median paired reduction was 6.9%.
At 128 rotating brush steps the paired reduction was 1.9% with 60 pairs
improving. The witness stayed at `[742.4921264648438, 6144]`.

On the Wchair fixture above, using the same angular spans on both sides,
nine alternating pairs reduced median CPU time per step from 236 to
203 µs over 900 isolated debris updates and from 409 to 378 µs over
1,800 simulation steps. Every recorded word still matched. Both test
guests used 2,944 KiB in the full simulation.

A fresh comparison of both changes against `5ad6368` on a busier machine
measured 1,170 to 404 µs per step over 1,800 steps in five alternating
pairs. In six alternating pairs of 762-frame Pen replays, median process
CPU time went from 0.623 to 0.543 seconds. Median guest frame time
went from 0.670 to 0.625 ms. All inputs, packets and the final snapshot
matched. Compare times within each run because machine load varied.

Measured SHA-256 prefixes follow.

```text
compiler                      98a98cbfc1acad89
nativeRunner (paired)         c34f99eb743074b4
lib/physics/contact.sq        78bd5d71da6e713a -> ecea4f45043f5992
tools/library-bench.sq        e1424a5e086af79d
contact Wasm                  df1f8c496be6edbe -> 075375daecb8ae66
prepared-physics.wasm         10cab564e5bbd443 -> 2862f4c1d9255f52
Wchair instrumented guest     c56f35e7248e5b46 -> 34ab14c3d58928a2
Wchair exported game          c25175a221dcb395 -> aaf1471caa22306e
vision, bodies and contacts   f66552d298d44ff0
```

## Ordered sphere contacts

Run `pen tool ink -- bench sphere-mask-`. Each call creates the same
landmarks and returns 256 U32 overlap masks. The direct loop scans each
landmark. The grouped loop includes packing four columns once and tests
four spheres at a time. Rust checks every bit independently using integer
coordinates in quarter units, including tangencies and bit 31.

Median process CPU microseconds per call across five runs on CPU 4 with
one Squid thread follow. Each run used 20 warmups and nine samples per
size. Both workloads used 64 KiB of linear memory. Machine load varied,
particularly for 32 targets, where direct medians ranged from 36 to 69 µs
and grouped medians from 10 to 19 µs.

| Targets | Direct (µs) | Grouped (µs) | Sum of all 256 masks |
|---:|---:|---:|---:|
| 4 | 11.24 | 6.94 | 248 |
| 15 | 24.21 | 11.28 | 981672 |
| 32 | 60.91 | 10.09 | 64258374312 |

Wchair tests 15 landmarks per body. After a contact moves both landmarks,
the solver updates the target in its group and queries again for later
indices. This keeps corrections in the original order. In preliminary
runs, caching the current point alone saved less than 1% of replay CPU
time. Starting each subsequent SIMD scan at the first unvisited group
also failed to improve on rescanning the four groups.

In eight alternating pairs on CPUs 2–5, the updated 762-frame
[Wchair replay](#game-frame-replays-12-december-2026) took less process
CPU time in every pair. The median fell from 0.513 to 0.476 seconds
including startup and file writes. The median of guest frame medians
after 120 warmup frames went from 0.620 to 0.550 ms. These timings
exclude GPU work. Median temporary array requests rose from 15,408 to
20,760 bytes per frame. Heap requests and linear memory (3,776 KiB)
were unchanged.

The comparison used a fixed snapshot of the local game and compiler
for both variants. All Wchair inputs, packets and the final snapshot
matched byte for byte. An earlier snapshot also matched, though under
heavy contention its median guest time rose from 0.82 to 0.91 ms while
process CPU time fell from 0.556 to 0.528 seconds. Gdev's 392 frames
and snapshot matched and its Wasm hash stayed unchanged.

Measured SHA-256 prefixes follow.

```text
compiler (benchmark and Wchair) 04eb1b2e86d7dafc
nativeRunner                    4b8abb2ae1f84d88
lib/spatial/spheres.sq          48d3cb588cc69ed2
tests/perf/spheres.sq           51218e8a8664eaa1
tools/native/src/workloads.rs   743df957d8f968cb
spheres.wasm                    af796ae8ba473ebb
Wchair ragdoll.sq               fd3522e329ef4388 -> 55f80615296e17c8
Wchair game.wasm                ed86fdb082948506 -> 29c8508739809188
compiler (earlier and Gdev)     c67511a5450fd952
earlier Wchair game.wasm        1aa7acb39d819575 -> 3f56f2645117dc23
Gdev game.wasm                  a00c1f87c6b9a1db
```

## Editor toolbar and brush list

Run `pen tool ink -- bench editor-toolbar`. The reference uses Ink
`29106c2` and the same workload with the former toolbar call. Each call
builds a brush pool with every other entity vacant, selects the last
brush, declares the toolbar and hashes the label pool. Rust constructs
the expected text independently, including the selected brush beyond
the first 64 entries. The toolbar now stops at 64 live entries, shares
each brush's bounds between its description and screen rectangle and
reuses one scratch array for names and descriptions.

The table reports median process CPU microseconds per call across five
runs per version on CPU 4 with one Squid thread. Each size used 20
warmups and nine samples per run. Both versions used 384 KiB of linear
memory. The witness contains node count, label length and a U32 hash.

| Live brushes | Before (µs) | After (µs) | Witness |
|---:|---:|---:|---|
| 1 | 12.70 | 10.47 | `[21, 81, 2110765573]` |
| 64 | 138.92 | 90.16 | `[84, 1290, 3957380902]` |
| 1,024 | 353.11 | 160.19 | `[84, 1291, 4068642035]` |

In Gdev, play mode needs only two of the 24 localized toolbar labels.
Deferring the remaining controls removed 29 temporary arrays per typical
gameplay frame. During editing, passing views of the resolved labels
directly removed the intermediate text pool. Fixed arrays check the
four tool and eleven command slots at compile time. Their measured
allocation counts matched those of the variable-length arrays.

The [gameplay replay](#game-frame-replays-12-december-2026) covers 392
frames. The 344-frame editor replay uses the following Pen script.

```text
wait=100 console=7,0 wait=20 console=3,12 wait=40 key=Tab wait=90 key=c wait=45 key=Tab wait=44
```

All inputs, packets and final snapshots matched in both replays and in
Wchair's 762 frames. Median requests per frame after 120 warmups follow.
Linear memory stayed at 3,392 KiB in gameplay and 4,160 KiB in the
editor replay.

| Gdev replay | Temporary arrays | Temporary bytes | Heap calls | Heap bytes |
|---|---:|---:|---:|---:|
| Gameplay | 126 → 97 | 12,604 → 10,652 | 74 → 68 | 18,660 → 16,648 |
| Editor | 81 → 77 | 5,000 → 4,320 | 52 → 35 | 11,012 → 8,280 |

Across eight alternating pairs on CPUs 2–5, median process CPU time
including startup and file writes went from 0.200 to 0.196 seconds for
gameplay and 0.151 to 0.148 seconds for the editor replay. The first
gameplay reference took 11.744 seconds and is included. The run ranges
overlap and the editor improved in only three pairs. Whole-game
timings remain inconclusive under this load.

Measured SHA-256 prefixes follow.

```text
compiler                      04eb1b2e86d7dafc
nativeRunner                  4b6178a82ab20bb0
lib/editor.sq                 c4c0013157cb4673 -> 205b8fbda7c69133
lib/brush.sq                  9d5be0ed9daf98fb -> f11db4c0152683a4
tests/perf/editor_toolbar.sq  050f2700168b20df -> 9d7913437b76a468
editor_toolbar.wasm           4186a20c9a8a0d20 -> 79e0acc9b76d56df
Gdev game/presentation.sq     b2534089dafb09c6 -> 3f29bd4c46fa6a6f
Gdev game.wasm                22bf1a9f709af8ee -> a42bde071e04c7b0
Wchair game.wasm              706be03ea711dc1c -> 097f76ad87521a86
```

## Pen requests and pose decoding

Run `pen tool ink -- bench "Pen session" "persistence pose lanes" "persistence round trips" persist-words-bridge_roundtrip persist-words-codec_bridge`.
The command fixture sums a restore payload. The checkpoint fixture retains
the payload, checks the restore report, declines publication, requests a
snapshot and compares every lane. The pose fixture includes packet creation
and reads interleaved positions and unit quaternions at nonzero offsets.

The reference uses Ink `3b32785` with the same workloads and the previous
session arguments. In the first five runs on CPU 4, replacing scalar pushes
with bulk copies alone reduced the 4,096-lane checkpoint median from 41.75
to 31.98 µs. Borrowing the request and giving the session its own reply
buffer took 31.77 µs. Checking four exponent fields per load accounted for
most of the remaining gain. A single-lane component uses a scalar check and
push. Passing an extra view to validate every wide component slowed the word
bridge by 2.1% in a paired comparison, so the writer kept its array check.

A temporary native runner loaded both Wasm versions on CPU 4 with one Squid
thread. It alternated order for 20 warmup pairs and 200 measured pairs per
size, checking the numerical reference and exact equality. The table gives
median process CPU time per call and the median percentage change within
each pair. Load varied across runs. All six workloads had zero replay growth
and unchanged committed guest memory in the ordinary benchmark.

| Workload | Before (µs) | After (µs) | Paired CPU change | Witness |
|---|---:|---:|---:|---|
| 4,096 command lanes | 72.97 | 34.94 | −52.2% | `[4,8386560,1]` |
| 4,096 checkpoint lanes | 81.39 | 32.79 | −59.8% | `[4096,0,4095]` |
| 1,024 poses | 177.90 | 87.86 | −50.5% | `[524800,2048]` |
| 1,024 persisted entities | 298.44 | 282.90 | −4.1% | `[1024,1024,523776,5140]` |
| 1,024 word bridge entities | 1386.44 | 1383.45 | −0.1% | `[1,1024,9,7,534016,0,4294967295]` |
| 1,024 standalone bridge codecs | 168.76 | 156.44 | +1.6% | `[523776,67584]` |

All 200 pairs improved in each of the first three cases. The bridge
round trip improved in 105 pairs and the standalone codec in 65. The
standalone codec bypasses the changed persistence writer.

The local Wchair and Gdev exports produced identical inputs, replies and
final snapshots over 762 Wchair, 392 Gdev gameplay and 344 Gdev editor
frames. Wchair now writes saves directly to the session reply and reads
frame input from the request view. Median temporary array calls per frame
fell from 146 to 145 and bytes from 20,760 to 20,740. Gdev's editor used
4,096 KiB of linear memory instead of 4,160 KiB. Median process CPU times
for complete Pen replays including startup and file writes were 441 → 437 ms
for Wchair (six alternating pairs), 182 → 181 ms for Gdev gameplay and
140 → 136 ms for the editor (eight pairs each). The ranges overlap.

A separate Node replay loaded the scene, ran 30 input frames and restored
the same snapshot 128 times, requesting a fresh snapshot after each restore.
All reports and snapshots matched. After three warmups and nine alternating
runs the median CPU time per pair was 269 → 231 µs in Wchair and
1,536 → 1,497 µs in Gdev. Both ranges overlap. Final linear memory changed
from 16,256 to 14,720 KiB in Wchair and 39,040 to 39,104 KiB in Gdev.
Repeated restores still grow memory. Snapshot-only replays stayed flat.

Measured SHA-256 prefixes follow. The paired persistence fixture omits the
new test for `finite_span` on both sides. The final Wasm hashes match the
ordinary benchmark. Game hashes refer to the local working trees.

```text
compiler                      c715f3543aecbb6e
nativeRunner (paired)         7af2e907f399002b
nativeRunner (ordinary)       d002f596b49e0b63
lib/pen/program.sq            09a85711fa24e6dc -> b6df616cfd19366f
lib/pen/host.sq               9da2a84c05d1f544 -> 6984baec68a67a37
lib/pen/simulation.sq         2d58cecaac546d00 -> 847ddc8c8d566756
lib/lanes.sq                  51c19cc2d56edb5c -> 9c4e5b1efba37273
lib/codec.sq                  afa6bd78987a3ff4 -> a0cb24064aaf400a
lib/persist.sq                2edb0635198a33a7 -> 6bd19ec9f6afb0bf
tests/perf/adapters.sq        fe220ced8da9a455 -> 963735e16bd6b8ba
tests/persist.sq (paired)     0ab1778aeeb6e89d
adapters.wasm                 5d8823b46cecd72e -> 146d077e19355223
persist.wasm                  c62a51d70e8723e1 -> 4656db69191697a8
word-persist.wasm             d0b80411351e1662 -> 97285ba96b3bb5f4
Wchair src/game.sq            f001af7dfccac98d -> 2877d94c4465ce65
Wchair game.wasm              097f76ad87521a86 -> 48562b0d8205fb37
Gdev game.wasm                64fbe7dbbf5e4e45 -> 3d27106f96139dad
Wchair restore trace          91a5f4eba8221712
Gdev restore trace            fd6e40aaa8d4a84a
```

## Whole-grid masks and repeated restores, 13 December 2026

Use `radial.raster_into grid (&patches[..]) pixels` to replace a square
row-major mask. It clears the caller's array, clips each stamp once and
updates the covered spans in stamp order. Use `radial.row` for isolated
dirty rows. Gdev compares the validated stamps before overwriting live
slots, so restoring the same mask skips rasterization. Changed masks use
the whole-grid path. Both paths still invalidate the surface cache.

Run `SQUID_THREADS=1 taskset -c 4 pen tool ink -- bench 'soft circle'`.
The reference appended each of 193 freshly generated rows into a reserved
array. Both fixtures count covered and fully opaque samples. Median elapsed
µs over nine samples after 20 warmups include that scan.

| Circles | Row assembly | Whole grid | Witness [length, covered, opaque] |
|---:|---:|---:|---|
| 1 | 40.90 | 30.84 | [37249, 9, 5] |
| 32 | 98.68 | 33.90 | [37249, 288, 160] |
| 128 | 275.78 | 44.44 | [37249, 1152, 640] |

Both mask fixtures committed 320 KiB at 128 circles. The existing
128-circle single-row fixture measured 5.64 → 5.65 µs. A separate Squid
check compares every output sample to unclipped scalar evaluation,
including overlap, tails, shrinking a reused grid and removing all stamps.

With the [frame replay inputs](#game-frame-replays-12-december-2026), run

```sh
node tools/profile-frames.mjs "$dir/game" "$dir/packets" --restore 128 30
node tools/profile-frames.mjs "$dir/game" "$dir/packets" --restore 1024 30
```

The last argument selects how many recorded frames to verify before
saving (default 30). This mode runs the original Wasm. Each pair restores
the same host-owned save and asks for a fresh snapshot. Compare
`traceSha256` across builds at the same pair count. It covers the initial
save and every report and snapshot, including opcodes. Compare
`initialBytes`, `firstPairBytes` and `linearMemoryBytes` for growth.

Wchair retained body, blood, pier, prop and ordinary collision storage.
Changing only the outer arrays saved 320 KiB at 128 pairs. Tracing writes
into the prop and collision pools exposed the remaining nested storage.
Gdev retained kite line nodes even when the save omitted that section.
This allowed temporary storage from the whole restore to be reclaimed.

| Local game and prefix | Save bytes | Before, 128 pairs KiB | After, 128 pairs KiB | After, 1,024 pairs KiB | 128-pair trace SHA-256 prefix |
|---|---:|---:|---:|---:|---|
| Wchair 30 | 7,700 | 14,720 | 3,776 | 3,776 | `91a5f4eba8221712` |
| Wchair 762 | 8,828 | 15,168 | 3,840 | 3,840 | `33f493f2564f3589` |
| Gdev 30 | 3,856 | 39,104 | 1,984 | 1,984 | `fd6e40aaa8d4a84a` |
| Gdev 392 | 10,256 | 44,800 | 3,328 | 3,328 | `ef2252ee0d3feeb0` |

All four traces matched. Pen packet directories including final snapshots
matched for 762 Wchair, 392 Gdev gameplay and 344 Gdev editor frames.
In a separate Node timing pass after 30 frames, three warmups and 15
alternating runs of 128 pairs on CPU 4, median process CPU per pair fell
from 221.8 to 105.3 µs in Wchair and 952.5 to 631.5 µs in Gdev. Gdev's
ranges overlapped. These results cover repeated restores of a fixed save.
Switching levels or restoring new nested geometry can require fresh storage.

Game hashes refer to local working trees including Wchair's in-progress
winch and Gdev's syntax migration. The isolated Wchair checkpoint also
matched the 762-frame replay and restore trace against its own parent,
with 14,080 → 3,840 KiB at 128 pairs after 30 frames.

```text
SHA-256 prefixes
compiler                     7d150ba864679e4b
nativeRunner                 8c3ac1e42d7024e0
lib/radial.sq                5752fcfb43d2d0fa -> 54cef5c2b7fa792a
tests/perf/radial.sq         fdc86d031332a394 -> 771c2f4adb54ec1d
radial.wasm                  5240012678f41388 -> 61fd46c65ae1dc7d
tools/profile-frames.mjs     d286280c1df717e2
Wchair src/game.sq           2877d94c4465ce65 -> d465933e376173e7
Wchair src/level_state.sq    188f5f279efa50c5 -> 422e38bb2ce8aa83
Wchair src/blood.sq          358efb896bb6441f -> 2c384a4d77aa961d
Wchair src/gaol.sq           433a6eead326cc4c -> 4119dbb972daaa53
Wchair game.wasm             48562b0d8205fb37 -> fa8639b405b1d8cf
Gdev src/actors/kite_line.sq 0d81391074ec3123 -> 25b5eaf7453bcaad
Gdev src/world/trails.sq     699e2fa57934bab0 -> c5a1712c67c656d0
Gdev game.wasm               1e28d5671bc097de -> 7e16686288548d8b
```

## Sky projection, scoped UI parents and packet scratch

```sh
SQUID_THREADS=1 taskset -c 4 pen tool ink -- bench \
  "Pen UI parent encoding" "scoped UI parents" sky-projection environment \
  icons-packet-encode crowd-packet-encode "Pen frame packing"
```

Compare Ink `83501c8` and the changed library with the same fixtures.
A local copy of the native runner warmed both builds for 20 calls and
alternated their order over 100 pairs on CPU 4 with one worker. Times are
median process CPU in µs per fixture call, excluding compilation. The
percentage is the median of the individual paired changes. The ordinary
runner produced matching Wasm hashes and zero replay growth. All paired
witnesses matched.

| Workload | Size | Before µs | After µs | Paired change | Faster pairs |
|---|---:|---:|---:|---:|---:|
| Sky projection, 16 × 32 | 1,024 skies | 1300.14 | 348.85 | −72.9% | 100 |
| Environment integration | 1,536 samples | 34.88 | 23.11 | −33.9% | 100 |
| Scoped UI parents, 32 passes | 11 nodes | 13.22 | 11.20 | −16.3% | 98 |
| Scoped UI parents, 32 passes | 21 nodes | 23.78 | 16.71 | −29.5% | 100 |
| Scoped UI parents, 32 passes | 1,024 nodes | 815.58 | 558.53 | −31.4% | 100 |
| Pen UI parent encoding | 2,048 nodes | 763.00 | 698.72 | −9.0% | 96 |
| Icons, 16 encodes | 198 draws | 471.58 | 459.13 | −2.8% | 59 |
| Crowd, 16 encodes | 1,100 joints | 853.17 | 827.54 | −3.4% | 70 |
| Pen frame packing | 256 items | 39.73 | 38.19 | −4.9% | 68 |
| Pen frame packing | 4,096 items | 362.40 | 364.44 | −0.5% | 54 |

Precomputing the five ordered azimuth sums for 32 columns alone saved
34.4% at 1,024 skies. Accumulating RGB in parallel brought the saving to
72.9% while preserving the sample order per channel. Other column counts
compute the five weights at runtime. Gdev gameplay used 11 scoped nodes
and the editor used 21 or 22. Reusing the previous sibling's parent is
cheap at those sizes. Larger sparse trees trade temporary U32 slots for
fewer searches, falling back to stable sorting after 32 probes.

The packet writer shares indices across UI, buses and probes. The benefit
diminished as payloads grew. A larger project would have Pen generate
direct indexed traversal to eliminate the remaining index array. That
requires generator changes and wire equivalence checks across consumers.
The large-packet result suggests limited CPU upside from indices alone.

### Local game replays

All 1,498 frames and final snapshots matched byte for byte. Heap request
counts and bytes are per-frame medians from `tools/profile-frames.mjs`
after 120 warmup frames. Linear memory stayed unchanged. CPU covers the
whole Pen packet process including startup and writes, with eight
alternating pairs on CPUs 2–5. All ranges overlapped. These runs show
lower Gdev allocation traffic and no demonstrated whole-game speedup.

| Replay | Frames | Heap requests | Heap bytes | Temporary bytes | Median CPU ms |
|---|---:|---:|---:|---:|---:|
| Gdev gameplay | 392 | 68 → 58 | 16,648 → 15,112 | 10,652 → 10,324 | 175.94 → 176.49 |
| Gdev editor | 344 | 35 → 22 | 8,280 → 5,212 | 4,320 → 3,464 | 139.29 → 140.58 |
| Wchair | 762 | 112 → 112 | 19,700 → 19,700 | 20,740 → 20,432 | 489.89 → 495.67 |

### Numerical witnesses and build identifiers

```text
sky-projection          [1024, 1478.13818359375, 11403.994140625]
environment             [1536, 56.319644927978516, 1.6450881958007812e-05]
scoped UI parents       [11, 352] [21, 3392] [1024, 17580032]
Pen UI parent encoding  [2048, 2096128, 2098176, 2048]
icons-packet-encode     [6138, 198, 4, 0, 1, 296]
crowd-packet-encode     [29026, 266, 1100, 16, 59, 1099.5, 6008]
Pen frame packing       [6460, 256, 32640] [98620, 4096, 8386560]

SHA-256 prefixes
compiler                     7d150ba864679e4b
nativeRunner                 1239914a8d0ff859
paired runner                09c2e823976e2323
lib/environment.sq           a09def41f302ae9b -> 0ea7756de7127e3b
lib/pen/host.sq              6984baec68a67a37 -> 4ea0994c7994112d
lib/ui/tree.sq               3363e2401deb557c -> bccf72d8d70977bd
tools/library-bench.sq       23cb6e452eeac476
tests/perf/adapters.sq       b94863ce8d3049ff
tests/pen-instances.sq       54c585867d185de8
library-bench.wasm           80c931b523f587e8 -> 4fe9a07837b61f44
adapters.wasm                d035b728ed77a795 -> 813a4e292e23a8c1
pen-instances.wasm           4fd4802743d7e5f8 -> e48f0236c5c16511
Gdev game.wasm               7e16686288548d8b -> 8af3c254114986b9
Wchair game.wasm             fa8639b405b1d8cf -> 03a808fd5a12fe8c
```

## Indexed packet projections and grouped header stores

Pen `fd95611` passes the ordinal to UI, service, bus and probe projections.
Ink reads borrowed source pools and writes clipped UI text directly into
the destination. Canonical services precede kernel services, with each
side reading its own payload. The writer reserves space for the packet
and UI headers by extending with a constant zero block, then stores four
lanes at a time and handles the final scalar lanes. This trades an initial
zero fill for fewer capacity checks.

```sh
SQUID_THREADS=1 taskset -c 4 pen tool ink -- bench \
  "Pen UI text packing" "Pen service packing" "Pen frame packing" \
  icons-packet-encode crowd-packet-encode
```

Compare Ink `a5491ea` and the new generator and adapter using the same
fixtures. A temporary copy of the runner loaded both Wasm modules and
alternated call order on CPU 4 for 20 warmup pairs and 100 measured
pairs. Times are median process CPU per fixture call in µs. Changes are
the median of the individual paired percentages. All witnesses matched.
The regular runner produced the same new module hashes with zero replay
growth. The UI workload used 512 → 448 KiB of linear memory.

| Workload | Size | Before µs | After µs | Paired change | Faster pairs |
|---|---:|---:|---:|---:|---:|
| UI text, 16 encodes | 11 nodes | 73.77 | 66.00 | −10.5% | 99 |
| UI text, 16 encodes | 21 nodes | 103.95 | 93.87 | −9.6% | 100 |
| UI text, 16 encodes | 512 nodes | 1536.23 | 1453.93 | −5.3% | 100 |
| Services, 16 measurements and encodes | 1 request | 46.45 | 39.43 | −15.2% | 100 |
| Services, 16 measurements and encodes | 16 requests | 70.99 | 55.62 | −21.6% | 100 |
| Services, 16 measurements and encodes | 256 requests | 1019.14 | 900.04 | −11.6% | 100 |
| Icons, 16 encodes | 198 draws | 243.38 | 237.23 | −2.7% | 82 |
| Crowd, 16 encodes | 1,100 joints | 491.40 | 489.61 | −0.7% | 61 |
| Frame packing | 4,096 draws | 221.34 | 222.36 | +0.2% | 45 |

The smallest change, direct indices alone, saved 3.5–4.2% in the UI
workload. Iterating over polymorphic text views lost those gains.
Concrete indexed reads and grouped header stores recovered them. The
larger change required regenerating all consumers and updating the
round-trip bridge. Benefits were greatest on small packets and service
bursts. For large draw blocks the change was within run variation.

### Replay verification

All packet directories matched byte for byte, including all 1,498 frames
and three final snapshots. Pen also checked 2,000 random input frames
and 2,000 random render frames against the Rust codec. The allocation
figures are medians after the first 120 frames with `tools/profile-frames.mjs`.
Linear memory was unchanged in all three game replays.

| Replay | Frames | Heap requests | Heap bytes | Temporary bytes |
|---|---:|---:|---:|---:|
| Gdev gameplay | 392 | 58 → 57 | 15,112 → 14,516 | 10,324 → 10,104 |
| Gdev editor | 344 | 22 → 21 | 5,212 → 3,932 | 3,464 → 3,024 |
| Wchair | 762 | 112 → 112 | 19,700 → 19,700 | 20,432 → 20,412 |

Whole-process CPU time included Pen startup and packet writes. After
warming the module cache, 16 alternating pairs on CPUs 2–5 gave median
times of 142.88 → 141.83 ms for Gdev, 98.58 → 100.80 ms for the editor
and 360.18 → 381.31 ms for Wchair. The median paired changes were +2.3%,
0.0% and +0.5%. Wchair was slower in 10 of 12 additional pairs on CPU 4
(median paired change +2.4%). The process measurements show no reliable
end-to-end improvement.

To separate guest execution from process and file costs, a temporary
runner loaded both Wasm modules into Pen's `Program` on CPU 4. It created
each game, loaded the same scene and replayed the recorded inputs in
eight-frame blocks, alternating which build went first across blocks
and repetitions. It measured process CPU around frame requests and
acceptance, excluding the first 120 frames and checking every reply
against the original output outside the timer. Each row covers 12
replays. Times are medians for the timed portion of one replay.

| Wasmtime engine | Replay | Before ms | After ms | Median paired change | Faster pairs |
|---|---|---:|---:|---:|---:|
| Development | Gdev | 52.43 | 52.09 | −1.0% | 11 |
| Development | Editor | 30.65 | 30.61 | −0.8% | 9 |
| Development | Wchair | 246.06 | 242.40 | −1.6% | 11 |
| Standard | Gdev | 47.10 | 46.31 | −1.7% | 11 |
| Standard | Editor | 25.19 | 24.66 | −2.1% | 12 |
| Standard | Wchair | 241.70 | 240.65 | +0.1% | 6 |

Compare builds within each row. The development engine uses the
incremental compiler and epoch checks. The standard engine uses the
same inlining defaults as `pen packets`. Wchair's faster build reversed
with block order on the standard engine, so its frame cost is unresolved.
Gdev saved about one millisecond or less over each timed replay.

### Witnesses and build identifiers

UI witnesses cover packet length, node count, UI lanes and a checksum
over name, description and value boundaries. Services check measured
length against the encoded result and sum the second clipboard lane.
The separate mixed-request fixture checks both canonical payloads and
the kernel binding hash, including a canonical id of 8,388,608.

```text
UI text     [800, 11, 484, 30096] [1240, 21, 924, 57456] [22844, 512, 22528, 1400832]
Services    [326, 1, 10, 1040] [476, 16, 160, 18560] [2876, 256, 2560, 788480]
Icons       [6138, 198, 4, 0, 1, 296]
Crowd       [29026, 266, 1100, 16, 59, 1099.5, 6008]
Frame       [98620, 4096, 8386560]

SHA-256 prefixes
compiler                     f272194b92301f08
Pen CLI                      8907e582e42ed62d
Squid plugin                 3e7dc1f0bcb861f6
compiler hello, fixtures      42504ae7594c97a9
compiler hello, Gdev          b6bdc68e9de2822e
compiler hello, Wchair        f86df9032d582eed
nativeRunner                 c97a9d7252499638
paired runner                02e994accb9fdaf3
development replay runner    51a43314979bbabf
standard replay runner       a1cbd2bca5392d50
Pen program.rs               58355b190a1b548f
Pen generator source set     30bb637e74045a7b
protocol_render.sq           68a48ff9e9e38b04 -> 329a3f3fb51ebcf6
lib/pen/host.sq              4ea0994c7994112d -> 2eb6c712e9ab9779
tests/perf/adapters.sq       8fdc78ba6baf97bd
tests/pen-instances.sq       54c585867d185de8
adapters.wasm                032ac216d2563fb4 -> 13b2ca2d5caf2022
pen-instances.wasm           e48f0236c5c16511 -> 97e77a04c0e0d002
Gdev game.wasm               8af3c254114986b9 -> 04ccbc1d139310f0
Wchair game.wasm             03a808fd5a12fe8c -> 4bf3d562e4d427c8
```

These hashes identify the local builds, including the ongoing Squid
syntax migration and game edits. The staged Pen source was also built
separately and passed freshness checks for all three examples.
