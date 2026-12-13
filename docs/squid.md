# Library API

Import modules as `ink/math`, `ink/ecs`, or `ink/pen/host`. `pub` declarations in
`lib/` define the supported API and appear in generated docs and editor
completions. Unmarked declarations can still be imported. Ordinary modules
depend on Ink and the standard library. The optional Pen adapter imports
generated `pen/` bindings. Applications own state layout, loops, clocks,
assets, policies and resource lifetime.

This guide describes current named-owner contracts. See
[architecture](architecture.md) and [testing](testing.md) for boundaries,
commands and native checks.

Pass the editor a `hooks` record with `despawn`, `stash_scene` and
`restore_scene` callbacks. Each callback takes the world with `own` and returns
its successor. The editor's `begin` callback follows the same rule. Gdev
supplies these hooks at composition time.

## Functions, owners and borrowing

Use `func` and explicit `return`, curried `->` arguments, `$Constructor`, `true`
/ `false`, and short-circuit `and` / `or`. A result annotation precedes `=>`.
`return` exits the function; `break value` finishes the nearest `do` expression.
Contiguous arrays use `#[...]`. Lists use `[...]`.

```squid
io doubled (count: U32) : Array U32 => return do:
  let values: Array U32 = #[]
  for index in 0 .. count:
    values := @storage.push self (index * 2)
  return values
```

`Array T` (`#[T]`) is a dynamic contiguous array permitting indexed writes,
`@storage.push`, `@storage.pop`, and `@storage.truncate` when uniquely owned;
`#[N; T]` fixes the length statically. Declare every owner independently.
`@freeze` produces an O(1) read-only `*T` handle; `@copy` makes
independent outer storage; copy nested payloads under an explicit policy when
rows contain spans, links or views.

`&[T]` captures a borrowed range and length, `&T` names a place, and `^T` is a
checked pool link. None copies data or extends an owner's lifetime.
`values.view start end` uses an exclusive end, like `&values[start..end]`.
Use `&values[..]` for the whole array. For a suffix the local compiler
requires `&values[start..values.length]` and rejects `&values[start..]`.
`array.slice start count values` instead copies a range specified by count.

Use `%[T]` for a packed stream consumed in order and `~[T]` for a sequence
you plan to slice, concatenate or branch. An explicit `@copy` of a sequence
shares storage until an edit. Declare these parameter types on functions
that loop over them. With an unconstrained parameter, Squid can lower
`for edit in edits` to an unavailable `.iter` member. Check an empty borrowed
range with `view.length == 0`. Views lack `.is_empty`.

Already have a packed stream? Pass it to `input.receive_packed`,
`sound.play_packed`, `sound.keep_packed` or `render.emit_packed` in order.
Input retains the final event's transient state. Route events one at a time
when every intermediate press matters. Physics trigger diffs and 2D steps
produce `%[triggers.Event]`. Iterate them directly and only use `.to_array`
for indexed access. For contiguous audio and draw buffers keep using views.
At the Pen boundary, `host.append_frame_with_streams` appends packed draws,
sounds and voices after each corresponding frame section. Draw spans still
refer to the frame's vector pool. Supply empty streams for unused sections.

For 32 or more main draws or any explicit joint matrices, the adapter
writes mesh rows in blocks using the generated
protocol offsets. Parameters, extra vectors and a packed suffix can
share this path. The generated writer still validates and writes fixed
inset rows. The adapter appends their vectors in inset order after
the main draw vectors, even when insets reuse the same draw span.
Keep an existing contiguous draw buffer as a borrowed view. If the
producer already emits a packed stream, pass it through directly.

For packed U32 command IDs, `history.record` starts a log. Pass the log
returned by `history.play log first end state apply` to the next call.
Whole playback reads the packed stream directly. Partial playback indexes
frozen rows once. `history.fork log prefix edits` returns the parent and
the speculative future, sharing those rows through a sequence. The compiler
rejects freezing an open generic array with `OWN_FUNCTION_VALUE`. Use a
concrete row type at that boundary. For generic commands or a known
branching workflow, start with a sequence.

Use `history.branch prefix commands edits` for a replay timeline. Replay a
half-open interval with `history.replay commands first end state apply`.
Copy simulation state explicitly for each speculative future. Keep external
effects out of a speculative interpreter unless they are meant to run.
For linear scene undo, use `editor/history.checkpoint_lanes` and `step_to`.
For simultaneous futures, start with `branch entries lanes`, checkpoint
with `checkpoint_branch`, and call `step_branch forward history` to move
and return an independent scene for decoding. Use `fork base` to share
frozen scenes. On the local compiler, copying the entire branch record
with `@copy` copied nested scene data in the retained-forks benchmark.
Slicing its sequence explicitly avoided this cost.

Adjacent `use a <~ ...` and `use b <~ ...` defer independent work until the
results are needed. Ink uses this for independent reservations, track
samples, trigger sorting, compound inertia and radius, and streaming sorts.
These batches can execute locally in source order. The main savings in
the local builds come from blending in one pass, folding neighbours
without a hit list, and keeping distance keys only for load candidates.
Keep dependent edits in source order. For pure, allocation-free work,
Squid can emit `squid:par::dispatch`. Plain inline records and tuples can capture multiple
guest views of flat elements. The compiler describes their exact ranges
in the worker packet, up to 32 spans. Boxed records and indirect elements
in records stay local. See the [two group folds](../tests/perf/relationship_batches.sq).

Check both a direct caller and a consumer that imports a deferred helper
without calling it. Squid now exports `squid:par_run` whenever it imports
dispatch, even when specialization leaves no worker table.

Native Pen uses Wasmtime for these modules. Automatic dispatch compares
local and worker wall time per call site and transfer size class. Before
starting replicas, the host takes two local samples and checks whether even
perfect load balancing could cover dispatch overhead. With warm replicas,
a new class needs one sample. The comparison includes
queueing, transfer and merge time, skips a full pool and backs off after two
consecutive runs without a 5% win. It retries after 16 local runs and
resamples local cost after 31 worker runs. An explicit thread count bypasses
adaptive timing. For flat guest
arrays and views, workers copy the referenced ranges and owner metadata.
Overlapping ranges transfer once per worker. Packed or indirect captures
can require a full input copy. Each lane returns just its result slots.
Small batches, metered or sandboxed invocations and large memory footprints
can run sequentially. Compare the same workload
with `SQUID_THREADS=1` and `SQUID_THREADS=2` before splitting a hot loop.

Persistent rows contain fixed data and scalar spans into separately named
payload pools. An access record gathers aliases for a call; assigning it does
not make a snapshot. Declare payload owners before rows borrowing them.
Temporary owners can surround a known consumer that finishes reading and
encoding before the scope closes. Never return a fresh aggregate of several
owning arrays.

```squid
io checkpoint () : Array U32 => return do:
  let live: Array U32 = #[3, 5]
  let saved = @copy live
  live := @storage.push self 7
  live[0] := 11
  return saved
```

Removing a record parameter annotation does not guarantee structural
polymorphism. The compiler inferred `Cells` for `span grid` and rejected
`CellLayout` even though both have all the fields it reads. Pass a shared
layout explicitly for calculations used by both record types.

Readonly generic helpers use `.length` and `.at index`; mutation needs a
concrete owner contract. Bind aliases from an access record before mutation
loops, so the backedge carries the needed pool rather than an entire record.
Known callbacks must retain their actual latent effects and live captures. They
are not runtime callable storage. Host calls retain explicit `Foreign`.
When a callback consumes an owner, spell out its type at the receiving
boundary. In a geometry builder, inference treated an unannotated callback
parameter as `Source -> Geometry -> ...` and rejected the implementation
that took `Source -> own Geometry -> ...`.

`std/array.flatten ranges payload` reads checked `{start,count}` spans from one
separately owned payload. `flatten_read read length ranges` binds a concrete
reader. For unrelated collections, append elements into one local `Array` and
return it directly; do not build nested owning-array rows.

Quirks met while writing physics: a union variant and the constructor of a
record it wraps may share a name (`Shape.$Mesh` and `mesh.Mesh`): qualify the
record's as `$mesh.Mesh {...}`. `x.field := v` on a record read out of an array
element is `aliased_update`; write `values[i] := f self` through a helper that
takes and returns the record. Using `pool := self.truncate 0` inside a `for` loop
whose body also takes a borrowed slice `&pool[..]` can trigger `aliased_update`
on the back-edge; move the iteration body into a helper function returning only
scalar values so the borrow ends before the next iteration. A closure-captured
array cannot go to an `own` parameter: declare it inside the closure. A `func`
value defined inside another function may `return` early from its own body, so
BVH visitors written as local closures (`mesh.ray_hit`) can use ordinary
control flow. `@spark` marks an array comprehension for SIMD vectorization.
Indented statement blocks support `else cond:`, `else if cond:`, and
`else let pat = expr:` chains, labeled loops (`for[name]`, `break[name]`,
`continue[name]`), and `do try:` early-return propagation (`use ident <- expr`
takes a plain identifier on the LHS; destructure tuples with `let (a, b) = p`
on the following line). In `for ever:` loops (such as `pen/program.run`),
a boxed loop-carried `Access` record (> 16 words) only releases per-frame temporary
allocations when every 4-byte word in the carried record stays unchanged (or below
the loop's `owner_mark`/`stack_mark`). Keep mutable scalar/float/hash world state
inside a 1-element `#[WorldScalars]` slot (with no nested arrays) and hold
persistent entity/scene arrays as pre-allocated fields on `Access`, mutated in place
via `@storage.truncate`/`@storage.push` rather than replaced with fresh arrays.

An unchanged outer descriptor alone does not guarantee reclamation. Writing
a whole row with an optional array payload into an older pool can pin the
iteration's temporaries, even when the option is empty. In Wchair, updating
plain collision fields individually and copying the full row only for new
slots or custom geometry allowed repeated restores to reuse memory. Avoid
writing back an already empty nested array just to clear it. A generic
`#for field in #fields a` patch using `rows[i].(field) := value.(field)`
hit `ALIASED_UPDATE` with an owned source and `RESULT_NOT_OWNED` with a
borrowed one. Concrete field writes compiled. For a polymorphic access
record, put array slicing and replacement in a helper with a concrete
owner type if inference confuses `#[F32]` with `&[F32]`.

Similarly, `for` loops only emit per-iteration `runtime.rewind_stack` when every
loop-carried value is a plain value or a plain-element array/tuple/record (never a
`nominal` wrapper containing arrays such as `shapes.Geometry`) and no
memory-holding store occurs in the loop body; split hot build passes that need no
geometry mutations from `nominal` array containers so they run in O(1) stack. Inside
a `case` arm, wrap multi-line `if ... then ... else ...` bodies in `do:` with `break`
to avoid `GPU_FRONTEND_SYNTAX_ERROR`. Note that `break` inside a `do:` block
exits the `do:` block rather than an enclosing `for` loop, and in a `for` loop
that mutates an array (`arr[j] := ...`), indexing `arr[j - 1].field` directly in
an `if ... else: break` header can trigger `aliased_update`; bind
`let prev = arr[j - 1]` into a plain local before branching and `break`ing.
Union variants with record payloads (`$Box { half_w: F32, half_h: F32 }`) must be
destructured by field pattern (`$Box { half_w, half_h } =>` or `$mod.Box { half_w, half_h } =>`
across modules) rather than bound as a single variable, because single-variable
binding exposes the positional tuple rather than named fields; and `case` arms
are expressions (wrap statements or `return` inside `do:` or bind first).
Multi-line boolean conditions in statement `if ...:` headers can trigger
`LAYOUT_SUITE` when the closing line before `:` is indented to the same column
as the body; bind long conditions in a `let cond = (...)` local first.
Replacing an `own #[T]` binding with a freshly created array inside an `if`
branch can trigger `RESULT_NOT_OWNED`
when returned; route conditional replacement through a small `own` helper
(`func adopt (dst: own #[T]) -> (src: own #[T]) : #[T]`). In hot polymorphic
loops, prefer `for item in rows:` over `rows[i].field`, and call view methods
directly (`values.at i`) rather than binding `let read: U32 -> U32 = values.at`,
which prevents specialization and forces indirect calls (~3x slower). Note that
iterating an array field of an `own` record via `for x in rec.arr:` keeps the
hidden `for` borrow alive across subsequent statements and can trigger
`OWN_ARGUMENT` if `rec` is later moved to an `own` parameter; use indexed
`for k in 0 .. rec.arr.length:` in that case. Similarly, an `else: break` branch or `continue`
inside a `for` loop that contains a nested loop mutating an `own` record or
array can trigger `ALIASED_UPDATE`; prefer an early `return` (when the loop ends
the function) or guard the body with `if / else` without `break` or `continue`. Inside an effectful `use` call such as `use test.eq "label" expected actual`,
bind any pure function call, array `.length`, or dotted method projection into a
plain `let` local first — Squid typechecks the entire argument expression tree of
a `use` statement under the enclosing effect row and reports `effect_mismatch`
otherwise. When testing CPS helpers that pass `own` storage into a callback
(such as `with_access` or `with_columns`), return observed plain values/tuples
from the callback and assert them inside `@[test.suite] test "..." :` instead of
wrapping `own`-mutating code in `test.run`, which triggers `OWN_ARGUMENT` on
captured owners. Passing or returning `simd.F32x4` / `simd.U32x4` across non-inlined helper
function boundaries boxes/spills vector tuples and can cause 2–3x slowdowns;
inline SIMD arithmetic directly inside hot loops (`simd.*_splat`, branch joins,
and SIMD loop carries stay zero-spill in Wasm `v128` locals). `@storage.push` returns `#[a]` rather than `Unit`, so do not pair
`@storage.push` with `()` in opposite arms of a `case` expression (use `if let`
or an explicit trailing `()`). Finally, `@array.fill` allocates against Squid's
bounded invocation stack (`rt.stack_live_bytes`): replacing large long-lived
caller-owned `own` arrays with fresh `@array.fill` buffers (or calling
record-returning closures inside large `0 .. n` loops) can pin tens of MiB on
the stack across nested owners and trap in `runtime.stack_slow`; populate large
caller-owned buffers in place instead.

For wide rows in borrowed arrays, compare a direct field read with
binding the entire row first. In the Pen encoder, passing draw fields
separately avoided copying each 100-byte draw. Constructing a 19-word
joint row in a projection and pushing it also made two 76-byte stack
copies. Keeping the 16-word matrices in their own array and the draw
metadata in a separate span per palette eliminated both. Check the generated
Wasm and the replay probe's `runtime.stack.bytes` counter when changing
these loops.

Passing `wire_node` directly in the Pen projection record specialized its
context to the entire frame. Calls from UI tests using only nodes, parents
and labels then failed with `type_mismatch`. The projection now passes
`context.ui` through a small wrapper, so both calls use the same record.
The three clipped text views remain valid only through the current encode.

A changing bank selector inside a large simulation record kept the
Wchair debris loop from reclaiming solver scratch. Keeping one contact
array at a stable owner removed that selector. A separate issue arose
when an `@array.generate` closure captured the owned cache to resolve
proxy ids. Even after the last lookup, updating the cache in that
function produced `aliased_update`. Pass a borrowed cache into the
solver and update its owner after the solver returns.

For repeated hull placement, generating fresh arrays of transformed
vertices, planes, centers and directions before packing them into the
geometry pools also exhausted the invocation stack in Wchair's 1,800-step
debris check. Reserve and append to the caller's pools directly. Resolve
face anchors relative to the start of the newly appended vertex span.

Even a helper that returns an unchanged `Vec3` can matter in a long loop.
With the local compiler, calling `render.follow_probe_center` on every tick
of Wchair's 1,800-step debris test triggered `runtime.stack_slow` inside
the physics function `shape_of`. The same test passed when the caller
checked squared distance using scalar fields and constructed the vectors
only when the grid needed to move.

`@storage.with_capacity n` at top level
(outside loops and inlined helpers) likewise allocates on the bump stack: if
pushes exceed `n`, growth moves to the heap while pinning the stack slab until
return, so use `@storage.with_capacity` only for exact or guaranteed upper
bounds and `let out = #[]; @storage.reserve out estimate` when the capacity is
only an estimate. Use `@storage.extend` for bulk copies of non-trivial slices,
not tiny 1–3 element appends inside hot loops where direct `@storage.push`
avoids extend overhead. Guarding a hot indexed write loop with a conditional
`if out.length < n: @storage.reserve out ...` invalidates cached array bounds at
the branch merge, so avoid redundant reserve branches when callers already pass
exact-sized buffers. `@array.fill n 0` defaults `0` to `U32`; bind a typed
local (`let zero64: U64 = 0`) when filling `#[U64]`. On polymorphic text views,
indexed `for i in 0 .. len: text.at i` avoids iterator overhead compared to
`for code in text:`. Over-inlining medium helpers into hot loops can bloat Wasm
locals and spill registers in the host compiler. Any tuple, record, or nominal
type larger than 16 words (`box_words = 16`; `#[T]` is 2 words, `&[T]` is 4
words) is heap-boxed and prevents the compiler from inlining functions that
return it — keep hot return values (such as `Maybe audio.Prepared` or flat pool
descriptors) at or below 16 words, or write directly into caller-owned arrays.
Updating a scalar field directly on an `own` nominal wrapper that also holds
`#[...]` array fields (e.g. `pool.flags := 1`) can trigger `RESULT_NOT_OWNED`
when returning the wrapper; destructure the wrapper, update the local, and
reconstruct it on return. Mutating fields on a local copy of a boxed (>16-word)
struct allocates a fresh boxed copy, whereas mutating `output[i].field := v`
writes directly into the array slot; likewise, avoid binding >16-word view
elements into locals (`let entry = nodes[i]`) or copying them with per-element
`@storage.push` when `@storage.extend` plus direct `output[i].field` reads and
in-place field patches can be used instead. Keep `#for` unrolling for small,
straight-line bodies — unrolling large multi-branch loops (such as a full radix
scatter pass) inflates Wasm locals and can cause host register spills. `KnownClosure` currently specializes bare
top-level function references passed directly to a callee, not record-field
functions (such as `map.u32.equal`) or function parameters forwarded through
intermediate helpers; hoist curried calls (`let eq = equal a`) out of hot loops
to avoid allocating a partial closure per iteration. In tight scalar loops with
known final length, pre-sized `@array.fill` + indexed `arr[k] := v` +
`@storage.truncate` avoids per-iteration capacity checks from `@storage.push`.
Top-level `let` bindings that build mutable arrays re-evaluate on every
reference; keep reusable fixtures local to the caller when measuring. Bare
`return` inside a nested `do:` block (such as a `case` arm `=> do:`) exits that
`do:` block lexically rather than the enclosing function; use `break` or a
sentinel/flag when exiting from an enclosing function with an owning result
(named `return[fn]` currently requires a non-owning result in the direct
backend). An unannotated polymorphic helper that contains an untyped numeric
literal interacting with a parameter field or length (`0` in `access.control[0]
:= 0`, `0 .. proxies.length`, or `!= 0`) defers generalization until module end,
which can unify distinct same-module call sites; annotate those literals
(`0u32`, `0.0f32`) or the local/helper parameter so it generalizes immediately.
Core Ink modules import lightweight array helpers from `ink/arrays` rather than
`std/array`, because `std/array` transitively imports `std/map` and `std/set`
(~358k associated-type normalization steps), and `std/vector` imports `std/text`
and `std/char` (multi-module graphs like `tests/hardening.sq` need a higher
`inferenceBudget` in `pen.json`). Top-level literal scalar arrays (`const t:
#[U32] = #[...]`) and `#run` scalar arrays (`const t: #[F32] = #run (...)`) go
into Wasm `.rodata` only when referenced directly at the read or extend site
(`t[i]`, `t.length`, `@simd.load t i`, or `@storage.extend dst t`); binding a
local alias (`let a = t`), slicing (`&t[0..n]`), or storing tuples/records in a
constant array (`#[(U32, ...)]`) materializes the array on the heap on every
evaluation. `@storage.extend dst src` also constrains an unannotated
polymorphic `src` parameter to `#[T]`, so pass concrete `&[T]` views directly
at the call site rather than through an unannotated forwarding helper.
Similarly, passing the result of an unannotated callback or record field
(`codec.encode v`) straight to a `&[T]` parameter unifies the callback's return
type with `&[T]` rather than auto-borrowing `#[T]`; bind `let buf: #[T] = ...`
first so auto-borrow applies cleanly. Even with `@[inline]`, functions whose
return type exceeds `box_words` (16 words) or multi-loop helpers taking a
freshly built `#[T]` are not scalarized away and can inhibit stack/escape
optimizations in hot builders. Hoist mutable fixed-size `#[N; T]` scratch
arrays outside large `for` loops and overwrite their lanes in place rather than
constructing fresh `#[...]` literals per iteration (which allocates against the
bounded invocation stack and can trap in `runtime.open_array`). Prefer prelude
`a.checked_add b`, `a.checked_mul b`, `xs.has_slice start len`, and
`xs.try_slice start len` over hand-written `4294967295` division/subtraction
bounds checks; view provenance now propagates cleanly through `Maybe` (e.g.
`graph.bind`). Mark rare rehash/rebuild/promotion helpers `@[cold]` so they
stay out of hot callers (`lib/map.sq`, `lib/ecs.sq`). `$"..."` templates adapt
to `Text` (`#[U32]`) cleanly for UI labels (`ui.short`, `sketch.format_percent`),
but currently route through an intermediate UTF-8 `#[U8]` buffer via
`Display.append_utf8`, so tight per-word/per-frame `#[U32]` formatters
(`ui.digits`, `sketch.format_f32_2`) should push `U32` codepoints directly to
avoid extra bump-heap allocation. For internal unordered `U32 -> U32` lookup
tables where insertion order is unneeded, `std/map.U32Map` avoids `Entry`/`Maybe`
boxing (`lib/schedule.sq`, ~22% faster); conversely, `std/sort.sort_stable_by`
dispatches a 3-way `I32` comparator through a non-inlined function (~2.2–2.5x
slower than Ink's specialized `ink/sort` on F32/closure sorts).

## Math, transforms and time

`math` adds Vec4, Quat, Color and Ray to `std/vector`'s Vec2/Vec3. Coordinates
are right-handed, +Y up and -Z forward. Quaternions store x,y,z,w; `a * b`
applies b before a. Angles are radians unless a particular API says otherwise.
`numeric` adds consumer-controlled zero-abstraction NaN handling: unboxed
`Finite`/`NonZeroFinite`/`UnitF32` opaque scalars (raw Wasm `f32`), zero-sized
compile-time `NanPolicy` traits (`fast_ieee`, `fallback`, `strict_trap`), scoped
`Numeric` effect handlers (`guard`, `div`, `safe_sin`, `normalize3`,
`run_fallback`, `run_strict`, `run_collecting`), and compile-time `#for #fields`
record validators/sanitizers (`record_finite`, `first_non_finite_field`,
`sanitize_record`, `check_record`).
`normalize_quat` and `normalize3` reject zero/nonfinite inputs and avoid
overflow for finite magnitudes. Zero-axis rotation uses identity; parallel
look/up vectors choose a deterministic perpendicular. Scalar kernels preserve
vector operation order; `unit_quat`, `rotate_parts` and `nlerp_parts` expose
those calculations.

Transform poses store position, rotation and scale; affine transforms store
translation and basis columns. Composition applies child before parent and
preserves shear from rotated nonuniform scales. Inverse rejects singular or
nonfinite results. Pose interpolation uses linear position/scale and the shorter
rotation arc, with unclamped weight.

`time.fixed step limit remainder delta` returns checked steps, remainder,
interpolation alpha and dropped seconds. Whole ticks beyond the catch-up limit
are discarded; zero limit discards all whole ticks. Seconds must be finite and
nonnegative, step positive. Boundaries follow F32 precision. Timers expose tick,
one-time expiration and overshoot; there is no hidden clock.

`clock.advance` runs known checkpoint/update stages against a named clock owner.
`app.stages` composes
reset/start/normalize/checkpoint/route/interface/event/update/ render/settle
functions over explicit application access. Each stage has its own effect row.
Parenthesize a curried stage's final callable to attach effects to that call.
Control and wall time have separate owners. Invalidate after explicit restore;
normalize/checkpoint run at the next boundary. Reset output only after preceding
encoding finishes.

Random state is an explicit U32 seed. Zero restarts from a fixed seed; unit
samples use the high 24 bits in [0,1). Noise repeats for fixed seed/coordinates,
and zero fractal octaves yield zero. Use explicit U32/F32 conversions at packet
boundaries. F32 cannot preserve every U32 above 2^24: use the U32 ABI, word
codecs or exact 16-bit halves for identities.

## Ordering and bounded selection

Use `ink/sort` when you need the full permutation. `sort.order` and
`sort.order_u32` accept arrays and borrowed ranges. For example,
`sort.order &heights[0..used]` ignores unused capacity. Indices start at zero
within the supplied range. `sort.order_by (func (p: Point3) => p.z) vertices`
computes one F32 key per row in source order. All three keep equal keys in
source order. Both zeros tie and all NaNs sort last. Large unsorted inputs
use at most four stable byte passes.

Use `ink/rank` for a limited number of slots. With
`slots := rank.best_into before candidate count limit self`, `candidate i`
returns `$Just row` or `$Nothing` for each index in `0..count`. A zero limit
clears the output and skips the scan. The result holds at most `limit` rows,
best first. Include the source index in the comparison if ties must keep
input order. The heap uses the output array itself and takes
O(count × log(limit + 1)) time for a positive limit.

For disjoint ranges, call
`slots := rank.best_ranges_into before candidate bounds ranges limit self`.
For each range index in `0..ranges`, `bounds` returns a half-open
`(start, end)` pair. All ranges share the same budget. No temporary array
of candidates is needed. For linked rows, use
`rank.best_chains_into before candidate chain next chains limit out`.
Each chain supplies a first index and a count. The traversal calls `next`
after each candidate, including the last one.

For morph targets, use
`active := morph.top_k_into weights k threshold self` with a
`#[morph.Active]` buffer. Ties in absolute weight favor lower target indices.
The weight range may be borrowed. Each call replaces the previous results.

For network updates, `interest.select_relevant observer entities budget`
returns IDs. To reuse storage and read the scores too, declare
`let slots: #[interest.Scored] = #[]` once and call
`slots := interest.ranked_into observer entities budget self` per observer.
A tie favors the lower full-width ID.

When many observers query a small part of the same scene, use
`interest.with_index cell_size entities (func index => ...)`. Inside the
callback, reuse `slots := interest.indexed_into observer index budget self`.
Keep the index inside the callback and the entities fixed for its duration.
The X/Z grid selects candidates. The final radius and score use all three
coordinates. Start with cells half the typical radius and measure with your
own distribution. For a single observer or a view covering most of the scene,
`ranked_into` avoids grid construction and extra storage.

### Reusing interest cells across ticks

When source slots are stable, retain a live grid alongside the entity array.

1. Declare `let buckets: #[spatial.Bucket] = #[]` and
   `let links: #[spatial.Link] = #[]` separately. Build once with
   `let grid = interest.build_grid cell_size entities (spatial.grid buckets links)`.
2. After editing entities, call `grid := interest.update_grid self entities dirty`
   before querying. Use source indices relative to the supplied range.
   Include all X/Z changes, even transitions to or from nonfinite coordinates.
   Duplicates are safe. **For cached observers, also include changes to height,
   ID, mask and priority.** Omitted edits can leave old results in the cache.
3. For a fresh query, reuse
   `slots := interest.grid_into observer grid entities budget self`.
   It reads heights, IDs, masks and priorities directly.

Each dirty slot takes constant time to update. Movement within a cell marks
its revision without changing links. A list at least as long as the entity
array refills the cells in the existing layout. The grid retains 12 bytes
per source slot and 16 bytes per cell, excluding spare capacity and descriptors.
It keeps no borrow of the entities.

Rebuild after reordering or resizing with
`grid := interest.build_grid cell_size entities self`. Passing the existing grid
preserves the revision sequence and invalidates every cached neighbourhood.
Outlying positions still match correctly, but collect in edge cells. Rebuild
to fit the bounds again if many entities move away.

### Caching observer results

Use a cache when observers often stay still and edits are local. When most
observers move or their cells change each tick, `grid_into` avoids the cache
checks and result copies. Compare the [observer benchmarks](benchmarks.md#ordering-and-selection)
on a representative scene.

Declare `let watches = Array.create observer_count interest.cold`,
`let scores: #[interest.Scored] = #[]` and `let scratch: #[interest.Scored] = #[]`.
Bind them once with `let cache = $interest.Cache { watches, scores, scratch }`.
Use one slot per observer, from zero through `observer_count - 1`.

- Call `cache := interest.refresh self slot observer grid entities budget`
  before reading. An observer can skip ticks. Its position, radius, mask,
  budget and the revisions in the query square determine reuse. A move
  between cells marks both ends. Extreme radii that require a full scan
  invalidate on any grid edit.
- Read `interest.results cache slot` until the next cache write. This borrowed
  range contains the same scores and IDs as a fresh query. Each slot retains
  its own result span. Growing it can relocate the span in the scores pool.
- Keep the cache with one grid and its successors. Start cold with empty
  pools on restore or when binding a different grid. Revisions are local to
  each grid.

### Live cells for other systems

`spatial.build_grid_by cell_size count point_at grid` and
`spatial.update_grid_by grid count point_at dirty` take a stable accessor
from source index to position. Use `spatial.layout_span grid.layout x z reach`
for the inclusive cell rectangle. For each bucket, start at `bucket.first`
and follow `grid.links[i].next` exactly `bucket.count` times. Store the grid's
U64 revision alongside a derived result. For the same square on a later
tick, `spatial.changed_since grid revision center reach` checks for edits.

Both stored point grids and observer results use `arrays.Span`. To store a
variable number of rows yourself, `arrays.save_rows pool span minimum rows`
returns the updated span and pool. The minimum sets the initial capacity.

For a temporary packed grid, use `spatial.with_cells_by size count point_at consume`.
The accessor must return the same position for each index across the bounds
and placement passes. The grid retains source indices and skips nonfinite X/Z.

## Maps, sets, deltas and handles

Maps are caller-owned `map.Map [key,value]` values created with `map.empty ()`
holding insertion-ordered rows and hash buckets together. Policies are known
hash/equality functions. `map.u32` preserves full-width keys; `map.text` reads
character views whose owners must outlive stored keys. F32 policies explicitly
define NaN/signed zero.

| Operation                                                        | Contract                                        |
| ---------------------------------------------------------------- | ----------------------------------------------- |
| `get policy key table`                                           | Optional lookup                                 |
| `set policy key value table`                                     | Insert/replace; retain first equivalent key     |
| `remove policy key table`                                        | Remove and return updated map                   |
| `from policy entries table`                                      | Ordered insertion; later duplicate values win   |
| `set_many`, `remove_many`, `edit_many`                           | Ordered edits returning the updated map         |
| `entries table`, `keys table`, `values table`                    | Independent arrays in surviving insertion order |
| `copy_into policy copy_key copy_value destination source`        | Explicit destination and payload policy         |
| `clear table`                                                    | Reset rows and buckets                          |

Removed rows are tombstones; enumeration scans inserted rows. Compact/reset
explicitly. Sets are Unit-valued maps (`set.Set k = map.Map [k, Unit]`), with
owned updates. `map/frozen.from policy entries` builds one fixed ordered
table with an open-addressing hash index for expected O(1) lookup. Hashes are deterministic and
noncryptographic; save logical entries rather than bucket positions.

`changes.borrow reset updated removed` borrows a logical delta. `make_into` and
`compose_into` normalize into distinct updated/removed owners: removals win and
composition applies the later batch last.
`reconcile.match_keys before after
previous added removed` writes three named
outputs and returns their views. Duplicate inputs are rejected before publishing
output.

Page writers take the owner and return its successor. For example,
`rows := pages.set index value rows` updates one row. Use `pages.copy_using`
to keep the old rows. Buffer and command pools have separately named owners.
Views borrow; retaining predecessors requires explicit copies. History has a
separate ring and metadata containing capacity/head/count.
`history.values
buffer meta` returns chronological values. Timestamped history
rejects backward or nonfinite samples.

Handles tie opaque `Handle kind` to nominal `Store [kind,value]`, which owns
the payload, dense-owner IDs, slots, free slots and metadata as one caller-owned
value. This protects storage access, not merely the handle's annotation.

```squid
import * as handles from "ink/handles"

type Item is data = $Item
io item () : U32 => return do:
  let values: handles.Store [Item, U32] = handles.empty $Item 7 1 8
  let (found, values) = handles.insert $Item 42 values
  let $Just target = found else:
    return 0
  return Maybe.unwrap_or 0 (handles.get target values)
```

`handles.handle_pool kind` creates one named opaque-handle pool. Stale
generations and foreign region/origin are rejected. Dense swap-removal updates
the moved slot; serialization preserves U32 identities. Mutations take
`own Store` and return the updated store explicitly.

## ECS, queries and commits

`ecs.Entities` packs entity live bits 64 per `U64` word (`ecs.entities ()`); every
component has a separate `ecs.Pool a` (`ecs.pool ()`) that stays direct-indexed
with zero side-allocation when dense and hole-free, adds a `U32` presence bitset
on removals, and promotes to a compact sparse set on gaps. Borrowed read-only
views use `ecs.rows pool : ecs.PoolRead a`.
Entity/component metadata and application resources have independent owners.
There is no registration builder, ambient world lookup or implicit component
store.

```squid
import * as ecs from "ink/ecs"

io component () : U32 => return do:
  let alive: ecs.Entities = ecs.entities ()
  let entity_meta = ecs.metadata 1
  let values: ecs.Pool U32 = ecs.pool ()
  let value_meta = ecs.metadata 1
  let (id, alive, entity_meta) = ecs.spawn alive entity_meta
  let (values, value_meta) = ecs.insert alive values value_meta id 17
  return Maybe.unwrap_or 0 (ecs.read values id)
```

IDs grow monotonically within an epoch. Despawn clears relevant columns through
the explicit application schema. Structural/payload revisions remain observable.
`ecs.copy_into copy_value destination source` copies under an explicit payload
policy; current/previous columns must have distinct owners. A view is not an old
world. Identity compaction/remapping must also rewrite application references
and reset transient caches.

Query filters are flat With/Without/Optional/All/Any terms. Bind each source
with `query.source key pool metadata`. It borrows the pool’s sparse IDs or
packed presence words for this read phase. Conjunctions start with the
smallest required component and return live IDs in ascending order. `query.prepare alive entity_meta filter sources key indices meta`
writes explicit cache identity and selection. Supply fresh source views each
invocation; membership caching does not cache component values. Epochs identify
one lineage; replacements/forks require a fresh epoch or cold independent cache.
Revision counters trap before wrapping.

`commands.apply alive pool meta edits` accepts a borrowed range of Put/Remove
edits. Ordered ranges need no temporary keys or sort. For a packed stream
use `commands.apply_packed`. It reads strictly ascending entity IDs directly
and materializes rows for duplicates or inversions. Both paths skip dead
IDs and commit only the last edit per entity, in ascending ID order.
Generic commands use an application ADT and known interpreter. Flush runs
in source order and truncates the queue. Schedule follow-up work separately.

Recipe requirements contain spans into one dependency-key pool.
`recipe.plan
definitions requirements roots destination` validates
keys/spans/dependencies and reachable cycles, then writes dependency-first keys
with declaration-order ties. Plan outside spawn loops. Apply runs overrides
before missing defaults; presence checks and constructors are application
functions.

### Relationships

`relations.link` and `unlink` update a forward map. For one-off reverse
lookups on arbitrary target types use `sources` or `fold_sources`. Feed an
ordered `%[relations.Edit [s, t]]` to `relations.apply policy edits edges`.
Use `apply_history` for a `~[relations.Edit [s, t]]` sequence or a slice of
one. Both replay links and unlinks in order. Retargeting keeps a source's
position. Unlinking and reinserting moves it to the end.

For repeated reads of U32 targets in `0..count`, create a caller-owned
`relations.index starts members` with separate `#[U32]` offsets and `#[s]`
source storage. See [incremental_ecs](../examples/incremental_ecs.sq).

1. Run `index := relations.prepare_incoming count edges self` after edits.
   An unchanged revision and domain cost O(1). A single retarget in dense
   rows moves the affected range in place. Other changes rebuild in
   O(rows + count). The retarget also takes linear time in the worst case.
2. Borrow `let groups = relations.groups edges index` once per read phase.
   It rejects a stale revision. `relations.incoming target groups` returns
   a borrowed `&[s]` in insertion order in O(1), empty outside the domain.
   `relations.fold_incoming reduce initial target groups` visits just that range.
3. Finish reads before editing. Revisions are local to one relation owner.
   After replacing or restoring that owner, start cold with `relations.index`
   even if the revision matches. `relations.copy_into` advances the
   destination revision.

Keep group borrows inside a helper if a loop also updates the two owners.
When a conditional rebinds an owner inside the loop, Squid can reject the
next `own` argument as aliased. A helper taking the owner and returning its
successor keeps the conditional local to one invocation.

## Messages, journals, queues and derived values

Messages use separate log and `messages.metadata epoch capacity` owners.
`read reader log meta destination` copies ordered retained rows into the named
destination and returns borrowed Items or Reset. Gaps/wrong epochs/ahead readers
reset to the current end. Zero capacity discards rows but advances sequence;
restart needs a fresh epoch and sequence overflow traps.

Use `messages.write_packed` or `journal.record_packed` to consume `%[T]`
directly. Keep contiguous input when available. `write_many` and `record_many`
can copy contiguous spans into the ring in bulk. All batch writes advance
sequence numbers for every input, including rows evicted in the same batch.

Journals record Added/Updated/Removed/Replaced through bounded storage.
Dense IDs use one byte per ID for the last operation, capped at four bytes
per event. Sparse IDs use stable sorting, including full-width U32 keys.
For one consumer, `journal.affected_packed entries ids` reads a sequential
`%[journal.Change]` directly. Use `affected_rows` with an existing borrowed
range. For branches, take an explicit `@copy` of a `~[journal.Change]` history,
append edits, then call `journal.affected_history prefix_length branch ids`.
The prefix must match the consumer’s state. Rebuild on divergent history.
Each call returns a reset flag and sorted unique affected IDs. Replacement
or a prefix beyond the end requests a rebuild. The ring and independent
cursors remain useful for readers running at different rates.

`journal.read_into reader log meta scratch updated removed` coalesces into
explicit owners. Gaps/replacement return Reset, never partial deltas. Adopt a
reader only after consuming its result. Readers do not consume one another.

`task_queue` is a typed application data queue, not a language task runtime.
Name queue, metadata, history and accepted-result owners independently. Tickets
contain epoch/sequence. Encode/decode take explicit metadata and known codecs.
Completion, cancellation, rejection and publication retain separate boundaries.
Persist data through the application schema rather than retaining live host
work.

Derived Source/Cache contain fixed values and metadata. Variable source payloads
belong in named pools, referenced by scalar length/span. Evaluate takes explicit
dependencies, known compute, scalar cache and retained dependency owner. A fork
needs copied cache metadata, independent dependency storage and a payload
policy. Causes, hit/compute counters, clock region and ordered keys remain
observable.

## Graphs, schedules and copied workers

Graphs use compressed adjacency in separate starts/target owners. `from_edges`
and `from_lists` write explicit outputs; the latter reads borrowed list views.
Edges retain source order/duplicates. Reverse writes a separate graph; reachable
includes seeds and visits permitted targets once. Waves use ascending ready
indices, delaying newly ready nodes to the next wave; cycles/zero width reject.

Schedules contain flat read/write/after spans into a channel owner.
`plan width
nodes channels dependency_starts dependency_targets wave_starts wave_nodes`
writes all four destinations. Ordered/Unknown modes form barriers. Prepare
validates and borrows waves, whose owners must remain live and unchanged.
`execute plan access dispatch commit` returns Bool and mutates explicit access;
`execute_prepared` skips repeated validation. Dispatch reads an ascending wave;
all result counts are checked before that wave commits in source order.

Partition ranges coarsen count into balanced nonempty jobs, capped by maximum
and at least minimum unless the entire input is smaller. Zero count gives no
ranges; zero limits trap.

Pure multi-core batches use Squid's first-class `#kernel` declarations with
prepared immutable contexts (`KernelPool`) and isolated stateful `#process`
workers (`Processes`); legacy `pen/workers` and `pen/worker_session` callback
adapters are retired. Workers never share a live ECS world; callers revalidate
application revisions before accepting stale results.

For local crowds, transfer finite positions to `kernel_kits.crowd_local`.
Use `crowd_update` with changed IDs and new positions while membership
stays fixed. Rebuild if movement spoils spatial locality. `crowd_batch_into`
takes interleaved x, y, z, radius lanes and replaces the output with nearest
ID (or -1) and three separation lanes per query. Group nearby queries in
fours to reuse the tree traversal. Nearest distance uses x/z, with the
lowest ID winning ties. Separation uses all three coordinates.

For copied workers, `kernel_kits.dispatch_changes` takes changed F32 lane
indices relative to the last acknowledged context. Pass the complete new
wire view and its hash. The transport sends offset/value pairs when they
fit in one request and save bandwidth. A missing base, changed layout or
rejected patch triggers a full upload on retry. Pen verifies the whole
image before committing it. The host still copies and hashes that image.

## Persistence and generated codecs

Use `lanes.splice start end replacement values` for a half-open packet
edit. The replacement can borrow the same source. The result is a fresh
array containing the prefix, replacement and suffix. Use `lanes.insert`
for an insertion. Squid accepts `&values[..]` for the whole range.
For a suffix, write `&values[start..values.length]` with the explicit end.

Persistence runs known schema functions over concrete application access.
Section metadata, payload, outcomes, requests and packets have separate owners.
Decode mutates explicit destinations; restore resets derived caches and
journal/query epochs. Previews need independent pools, including payloads.

Word persistence retains exact U32 payloads. Current component rows require live
IDs. Only the previous-snapshot restore path permits historical rows despawned
since the checkpoint, within the saved column/alive extent. This does not revive
entities or change their epoch. Counts, sorted/unique IDs, widths, decoder
bounds and exact packet consumption remain checked.

Use `lanes.finite_span values start count` on an F32 view. It returns false
for missing lanes, infinities and NaNs. An empty span at the end is valid.
`lanes.vec3` and `lanes.quaternion` read components at an offset without a
temporary array. The quaternion also checks the squared norm. Use
`lanes.record values start count` when a decoder needs its own array.

`codec.pack` splits U32 into
exact F32 halves with strict capacity/padding. Preserve signed-zero/word-level
witnesses. Models use flat spans with separate payload sections. Change
inputs/templates and regenerate, never hand-edit derived source or bypass custom
codec policy to hide an emission failure. See [state](state.md).

## Geometry, terrain and physics

For repeated sphere queries, import `ink/spatial/spheres`. Allocate
`spheres.lanes count` floats per group of 0 to 32 spheres. A
`spheres.block start count` describes a group at a float offset in that
array. Initialize each target with `rows := spheres.set b i p radius self`.
Use finite coordinates and nonnegative radii at a scale where squared
distances and squared sums of radii fit in F32.

`spheres.overlaps b rows centre radius` returns a U32. Bit `i` means the
query overlaps target `i` strictly. Touching alone does not count. For
each nonzero mask, `U32.trailing_zeros mask` gives the first hit. Clear
it with `mask := self & (self - 1)`. After correcting a target, update
its centre with `rows := spheres.move b i p self`. If the query centre
also moved, recompute the mask and keep only later indices with
`mask := spheres.overlaps b rows centre radius & (0xfffffffe << i)`.
This preserves ascending contact order even when a correction brings
a previously separated pair into contact.

For many 2D sight rays from one origin, import `ink/spatial/rays`.
Prepare each axis-aligned box with `rays.bounds origin low high` and
each direction with `rays.ray direction`. For a nonnegative reach,
`rays.clip ray box reach` returns a hit flag and the entry parameter.
A hit at zero means the origin is in or on the box. Keep testing any
more precise geometry inside it.

For a full circle, keep `let samples = rays.fan count` across frames.
Sample zero points along −Y. Increasing indices turn toward +X in equal
steps. Each sample stores its unit `direction` and the matching `ray`.
When the origin moves, rebuild the relative bounds and reuse the samples.

For each box, take `let (first, length) = rays.fan_span samples.length box`.
For each `offset` in `0..length`, test index
`(first + offset) % samples.length` with `rays.clip`. This range can wrap
through zero. It includes a small angular margin, so always check the
exact hit. A box touching or surrounding the origin covers the entire
fan. For several height layers, share the hit and keep separate nearest
distances. See [the room benchmark](../tests/perf/ray_fan.sq).

For a convex polygon, save `first = edges.length` before calling
`edges := rays.append_convex origin count vertex self` on a named
`#[rays.Edge]` buffer. The callback supplies counterclockwise vertices
once in index order. Omit the repeated closing vertex. Save the new
length as `end`. After building the buffer, use
`rays.entry direction (&edges[first..end]) reach` for each candidate.
This returns the first positive entry or the supplied reach for a miss
or a polygon containing the origin. Use the same coordinates for the
origin, polygon and direction. Rebuild when the origin or geometry moves.

Inputs should be finite. Use unit directions for distances in world
units. The parallel threshold is 0.00001 on box direction components
and on direction dot unnormalized edge normal for polygons. This is
intended for game-scale visibility. Very short edges can fall below
the threshold even for a perpendicular ray.

Terrain borrows a named sample owner. Make takes origin, square size, cells,
grid and procedural parameters. Samples are (cells+1)^2 in row-major -Z/-X
order; scale authored heights first. Missing samples contribute zero. Height
continues at the border outside the square, as does procedural detail. Normal/
gradient default to 0.5 m central differences. Applications integrate gravity.

Terrain collision is finite, static and world-authored, with boundary walls;
source rotation/scale do not transform it. Numerical closest-point refinement
uses half-grid/quarter finest-detail wavelength and a 0.1 mm floor, not an
analytic global-distance guarantee. Work grows with footprint/frequency. Lower
collision bounds use -1e9 m sentinel.

Static triangle meshes (`ink/mesh`) are finite, double-sided, world-space level
geometry: `shapes.cook_mesh geometry vertices indices` stores a vertex pool, a
seven-word record per triangle (corners, seam flags, edge neighbours), unit
planes and a BVH over triangle bounds in the existing point/plane/index/height
pools, and returns `Maybe mesh.Mesh`. Non-finite vertices, indices outside the
vertices, a length that is not a multiple of three and an empty result return
nothing; repeated, collinear and sliver triangles (width under 1e-5 of length)
are dropped and equal positions weld, so duplicated vertices still share edges.
`scene.level id mesh` is a static source; `$Mesh` colliders ignore rotation,
scale and rigid bodies like terrain, and are never solid inside (a thin sheet:
`point_solid` is false). Capsules and spheres use the closest-point gap, hulls a
separating-axis test per candidate triangle, rays an exact BVH traversal (casts
with a radius advance conservatively on the gap). Seams: an edge or vertex
contact on a triangle is active (a convex feature seen from the body's side),
smooth (neighbours within five degrees: the face normal and plane distance
replace the edge's) or concave (the neighbour's face covers it: dropped from
contacts); boundary and non-manifold edges are always active. Hull axes that
only touch a smooth or concave seam are rejected, so tessellated floors give the
same contacts as one plane. Contacts of one pair closer than the 0.15 m warm-start
radius merge, keeping the deepest, because the cache would otherwise hand each
one the same impulse; a mesh manifold keeps at most four. Cooking costs
O(n log n) and `scene.build_into` copies the cooked pools, so cook once, keep
the source in a prepared fixed world (`physics/prepared`) and report a changed
mesh source through `scene.update` (equal-sized pools are reused in place).
Prepared and rebuilt worlds are bit-identical on meshes.

`shapes.Geometry` aliases six named point/plane/ring/index/height/source-plane
owners. StoredShape/StoredPoly contain spans; logical geometry borrows them.
Brush edits take the destination face pool first. Stored brushes hold fixed
placement and spans. Editor drag origins require independently copied faces.
For picking, `brush.hit_stored ray row faces` reads the span directly. It
returns the world-space ray parameter and local face index. Use
`brush.world_face row faces index` for the corresponding world plane.
A ray starting inside a brush returns zero and the exit face.
`editor.nearest source ray` skips those hits so the editor can see out.
`editor.unobstructed_distance source ray limit` counts them as blockers
and caps the result at the supplied limit.

`brush.stored_world_bounds row faces` validates the row's face span.
It uses translated extents for an unturned brush and computes corners
from the transformed planes for a turned brush. No owning copy of the
source faces is needed.

`editor.declare_toolbar access title edit edit_keys details` declares
the title and mode toggle in both modes. In edit mode it then invokes
`details` once with the updated owner. Resolve the other labels there
and call `editor.declare_tools access settings words presentation`.
`editor.Words` takes fixed arrays of four tool names and eleven command
names, with matching shortcut labels. Each entry borrows a codepoint
view until declaration copies it into the UI label pool. The brush
list stops after 64 live entries. Selection is independent of that cap.

Keep label owners separate from the record that receives the UI nodes.
With the local compiler, a view returned by reading Gdev's locale cache
through its frame record kept the whole record borrowed. Even passing
only `access.ui_labels` as an owner produced `OWN_ARGUMENT`. Binding
the resolved labels to local arrays first lets the record move into
the declaration while those labels are borrowed.

Scene Sources carry world pose, collider, optional rigid/walker and borrowed
planes. Persistent authored source storage splits optional `Rigid`/`Walker`
payloads into a separate `scene.Bodies` side pool so static `SourceRow` entries
stay compact (`physics.source_rigid`, `physics.set_rigid`). Source indices
address caller rows; unique positive U32 IDs determine query/contact ordering.
`scene.access` takes named geometry, proxy, BVH and slot owners. `build_into
destination sources` takes and returns a Scene. Geometry can contain authored
payloads. Clear it only after its borrowers have finished. `update sources
current changed_indices` returns the updated scene. Report every pose, shape,
body kind, layer and collider edit. Source count or collider presence changes
rebuild the tree. Dirty hull updates reuse compatible geometry spans.
Retaining an old scene requires independent geometry, proxy and tree pools and
an explicit nested-payload copy policy.

Spatial build/copy take named destinations and store compact `2N - 1`-node
trees without power-of-two padding. Refit takes parallel dirty indices
and bounds, ignores invalid indices, keeps the last duplicate and traps on
length mismatch. Rebind the index from the result. Query results retain source
order. Closest ties choose smaller source index. Closest lower bounds must
conservatively cover descendants and the score limit is inclusive. Refit retains
leaf partition; rebuild after widespread motion when pruning deteriorates.

Scoped cell/area constructors keep scratch alive through known consumers.
Nonfinite points or invalid bounds are omitted. Stored point grids preserve
source identity; query order is not a tie policy. Resolve ties explicitly.

Start with `physics.empty_step ()` to allocate independent owners for the
source rows, bodies, geometry, contacts and results. Populate them with
`step := physics.load_sources_into sources step`. Loading clears the cache
and results. To restore a saved contact array after loading, use
`step.cache := self.extend saved` with the original sorted U32 id pairs.

`step := physics.step_into config dt step` solves and applies the results.
Use `step_joints_into` for joints or `simulate_into` to solve against a
built scene without applying results. Each solve reads the old contacts,
keeps sleeping pairs in order and merges the solved contacts into the
same array. Stale ids are discarded. Triggers are queryable and excluded
from the solver.

For repeated steps on the same scenery, import `ink/physics/prepared` as
`prepared`. Keep `let fixed = prepared.empty ()` alongside the moving step.
On a level load or edit, use `fixed := prepared.prepare_into key scenery fixed`
and load only the moving sources into the step. Give the two sets distinct
U32 ids. Each tick, use
`step := prepared.step_into (prepared.read fixed) config dt step`.
The read borrows the current fixed geometry for that call. Change the
revision on an edit and the lineage on a restore if you use `refresh_into`
to skip unchanged builds. Joint indices address moving sources first,
then fixed sources in authored order.

The fixed scene owns the collision geometry. Its `prepared.Static.sources`
view contains only solver poses and indices into `prepared.Static.rigids`.
It includes joint anchors without colliders. Keep authored sources separately
if you need to edit them later.

Loading an explicit moving `$scene.Brush` stores its local convex hull in
the step's geometry pool. Position, rotation and scale can change every
tick. Treat source planes as immutable until the next `load_sources_into`.
Reload after editing planes so the hull and contact cache reflect the edit.

`physics.read_cache step.cache` borrows the current contacts including
their points, normals and impulses. Finish using that view before the
next step. Use `physics.copy_cache_into (physics.read_cache step.cache) saved`
with a separate owner to keep a snapshot. Low-level simulation calls
return `(cache, results)` directly. No bank selection is needed.

Config controls gravity/substeps/sleep. Static sources stay fixed; kinematic
motion belongs to callers. Walkers receive velocity including caller gravity/
jumps; rigid bodies use gravity_scale. Nonpositive/nonfinite dt does no update.
Queries take masks/skip IDs; solids ignore triggers, overlaps include them.
Walker slope is degrees, quaternion angles radians. Joints use source indices,
metre anchors and local axes; springs N/m and N·s/m, motors rad/s and Nm.
Invalid/self joints are ignored and connected dynamics remain awake. One joint
pass per substep has no break threshold or warm-start cache. See
[physics](../examples/physics.sq), [steps](../examples/steps.sq) and
[joints](../examples/joints.sq).

Joint kinds: `distance`, `spring`, `hinge`, `ball`, `cone_twist`, `slider` and
`fixed`. `limit j lower upper` bounds hinge angle, ball twist about `axis_a`
(radians) or slider translation along it (metres); `cone_twist` adds a swing
half-angle. Angles are zero at `rest`, the relative rotation `conj(a) * b`
(`at_rest j rotation_a rotation_b` captures the current one). `motor j speed
torque` targets a velocity; `drive j target torque hertz zeta` is a soft
position spring and `pose_drive j rotation torque hertz zeta` drives a ball
joint's relative rotation. Limits are unilateral soft rows (60 Hz, damping ratio
2, speculative approach); motors are capped per substep by torque times h.
Each row is solved sequentially against the bodies' own inertia, so a position
drive is much softer than its hertz suggests on light limbs: raise `hertz`
(at most a quarter of the substep rate applies) and torque, and use 8 or more
substeps for chains. Invalid limits (lower above upper, angles beyond pi, swing
outside 0..pi), zero axes, zero rest rotations and nonfinite lanes are ignored.

`physics/triggers` canonicalizes full-width `(trigger, body)` overlap sets and
diffs previous/current overlaps into sorted `Enter`, `Stay` and `Exit` events.
`physics/compound` combines spheres, boxes and capsules into total mass, center
of mass, rotated and parallel-axis-shifted symmetric 3×3 inertia tensors, and
compound containment queries. `physics/vehicle` computes Ackermann steering
angles, Pacejka slip forces, spring-damper wheel loads, anti-roll transfer, and
friction-ellipse-clamped chassis forces and torques. `physics/soft` runs XPBD
distance/bending cloth and rope constraints with pin masks and sphere/plane
colliders, plus Archimedes spherical-cap pontoon buoyancy and hydrodynamic drag.
`physics/fracture` accumulates bond damage and splits intact connectivity into
deterministic grounded/detached islands.

`ragdoll` builds capsule bodies and cone-twist joints from an animation skeleton
(`parents`, local bind `Pose3`, U32 max roots). `default_bones parents bind
radius swing twist_low twist_high strength` makes per-bone settings (tails run to
the first child); `bodies id_base layer mask parents bind bones` returns dynamic
capsule sources (bone `i` is source `first + i`, entity `id_base + i`), and
`joint_list first parents bind bones` the cone-twist joints between them. Give
the ragdoll one layer and leave it out of its own mask: neighbouring capsules
overlap at every joint. `powered parents bones animated strength hertz zeta
links` retargets those joints to an animated local pose (strength scales each
bone's torque; zero relaxes it); `pose first parents bind bones sources` reads
animation-local poses back from simulated bodies (bone lengths keep the bind
pose; the root takes the world position) and `blend animated simulated weight
mask` mixes poses like `animation.blend`. Bone scales are ignored; invalid
skeletons give empty arrays.

Tiles use bottom-left row-major IDs and solid/oneway/ladder/hazard flags. Slide
returns corrected position/velocity and collision directions; drop permits
passage through one-way platforms.

## Netcode: rollback and replication

Transport, clocks and loops stay in hosts; both modules exchange `#[U32]`
packet words and take every owner explicitly (see
[the two-peer example](../examples/rollback.sq)).

`rollback` follows GGPO. `Config {players, lanes, window, delay, local,
interval, redundancy}` is shared by all peers; inputs are `lanes` U32 words per
player. `make config` returns a `Rollback` holding only input rings, ack and
checksum bookkeeping. The caller owns `state`, a saved-state `ring` of
`snapshots config` slots (`slot config frame`) and four compile-known
callbacks: `save slot state ring`, `load slot ring state`, `checksum slot ring`
and `step state inputs` (inputs are `players * lanes` words), plus
`predict player frame lane last_word` (`repeat_last`, or your own).

| Operation | Contract |
| --- | --- |
| `advance predict step save load checksum local_input s state ring` | Roll back and resimulate if a remote input contradicted a prediction, then simulate one frame. Returns `(s, state, ring, Outcome)`; `$Window`/`$Backlog` stall without consuming the input |
| `resolve predict step save load checksum s state ring` | The rollback half alone, for draining after the last frame or while stalling |
| `receive packet s` | Validate the whole packet, then apply inputs, acks, advantage and checksum report; returns `(s, Bool)`. Duplicates, reordering and overlap are safe; malformed packets change nothing |
| `encode s to latency` | Fresh packet for peer `to`: up to `redundancy` inputs from its acknowledgement, our acks for everyone, advantage, latest final checksum, trailing hash |
| `local_frame s`, `current`, `frontier`, `settled`, `input_at` | Sample index is `local_frame s - delay`; the frontier is the first frame lacking a confirmed input; states up to it never roll back |
| `advantage s player latency`, `recommend s latency` | Frames ahead of a peer (latency in frames from your clock) and how many frames to stall to even the lead |
| `desynced s`, `desync_frame s` | Set when a final-frame checksum differs from a peer's report (every `interval` frames) |

A local sample taken for frame `f` applies at `f + delay`; frames below `delay`
are zero everywhere. Rollback depth is at most `window`; at that depth `advance`
stalls. `s.deepest`, `rollbacks`, `resimulated` and `stalls` count it. The ring
holds `2 * (window + delay) + 4` frames per player, so a peer that stops
acknowledging stalls us instead of overwriting unsent inputs. Frames are plain
U32; the module assumes sessions shorter than 2^31 frames.

`replication` keeps a `Snapshots lanes capacity` store of time-ordered rows
(server baseline history or client jitter buffer). `push time seq row store`
inserts in order and rejects duplicates, non-finite times and rows older than a
full store; `trim time` discards rows that can no longer bracket it. `sample
store time max_extrapolation lerp out` returns `(out, Sample)`: exact rows copy
untouched, between rows `lerp lane a b t` blends words (`lerp_f32` blends F32
bits), extrapolation uses weight above one for at most `max_extrapolation`
seconds, and earlier times or a single row hold. Callers subtract their render
delay from their own server-time estimate.

`encode seq time baseline base current` writes a full row (`baseline = none`)
or a changed-lane mask plus changed words, comparing words so NaN payloads and
signed zero survive. `decode_header lanes packet` validates framing, hash, mask
padding and exact length; `decode_into packet base out` reconstructs or leaves
`out` untouched. `receive packet store` finds the baseline by sequence and
returns an outcome (`accepted`, `malformed`, `missing_baseline`, `rejected`).
Servers call `encode_for acked history seq time current` with
`acknowledge client seq acked` per client (stored as sequence plus one, never
lowered) and `encode_ack`/`decode_ack`.

## Navigation, steering and placement

Navigation grids borrow validated four-neighbor costs: positive enters a cell,
zero is wall. `astar_into cells grid start goal limit` writes named path
storage; `flow_into costs next grid goal` writes reverse costs/successors.
Unreachable cost is 3e38 and successor sentinel cell count. Budgets and ties are
explicit; no scratch/cache is global.

Ground uses named box/round/word/shape storage or scoped construction over valid
inputs. Make/reuse/read operate on fixed Stored spans. Reuse requires identical
ordered shapes/radius. Packet version 1 allows at most 1,024 obstacles and
finite coordinates/radii bounded by 1,000,000; invalid rectangles, negative
radii, fractional counts and trailing lanes reject. Encode does not clamp data
to fit.

Lookahead has eight waypoints and 128 steps of at most one second, writing
points to explicit storage. Selection prefers arrivals, then shorter arrivals;
unfinished forecasts compare progress then shorter distance. First exact ties
win; over eight alternatives reject. Revalidate actor/world revisions before
accepting old work.

`navigation/mesh` holds convex polygons on the XZ plane: `Storage` owns flat
`vertices` (x,y,z triples; y is height), `corners` (vertex ids), `links`
(polygon across each edge or `mesh.none`), `polys` (`{start,count}` spans) and
area `centers`; `mesh.read storage` borrows a `Mesh`. Polygons wind so
`cross(a,b,c) = (bx-ax)(cz-az)-(bz-az)(cx-ax)` is positive; collinear corners
are allowed. `make_into storage positions counts indices` returns
`(ok, storage)` and rejects (leaving storage unchanged) NaN, fewer than three
corners, repeated or coincident consecutive vertices, zero area, concave or
self-overlapping rings, clockwise winding and edges shared by more than two
polygons or twice in one direction. Links come only from shared vertex ids: a
T-junction does not link, so split the long edge. `from_grid_into storage grid
left front size` merges equal-cost walkable cells greedily (row-major, widest
run, then deepest rows) and puts every grid vertex on a rectangle's boundary so
neighbours link along unit edges; coverage equals the walkable cells exactly.
`index_into` buckets polygons into a caller-owned uniform grid (`IndexStorage`
plus `Frame`; `index_read`); `locate` returns the lowest containing polygon
(1e-5 m slack), `locate_spot`/`closest` return a `Spot` with interpolated height
(`poly == none` when nothing is found). `walk mesh poly sx sz ex ez` follows a
straight segment across shared edges and reports `blocked`, the last polygon and
the reached fraction.

`navigation/heap` is the shared lazy min-heap (smaller key, larger tie, smaller id).
`navigation/corridor` searches polygons with A*: stepping P to Q costs the
distance from P's centre to the midpoint of their portal (the run of edges
linking them) plus on to Q's centre, so the result is the exact cheapest polygon
route. `search_into work mesh start goal limit` takes `Spot`s (use `closest` to
snap outside points), writes `work.corridor` and returns `(work, Route)` with
status `found`/`unreachable`/`exhausted` (budget in expansions)/`invalid`.
`navigation/funnel.pull_into work mesh start goal radius` string-pulls the
corridor into `work.path` (x,y,z triples). Each portal's ends move `radius`
toward each other (a portal narrower than `2*radius` collapses to its midpoint),
so corners keep `radius` from wall vertices; oblique crossings can still pass
closer, so erode the mesh for exact clearance. All work pools are reset per
search (linear in polygon count).

`navigation/anyangle` adds `astar8_into` (eight neighbours, no corner cutting,
cost `costs[entered] * length`, octile heuristic) and `theta_into` (Theta*,
any-angle, uniform cost, Euclidean lengths, exact integer line of sight where a
segment through a grid corner needs all four cells walkable); both return
`(work, Result)` with waypoint cells in `work.cells`. `navigation/flow` builds
resumable Dijkstra integration fields from many goals: `begin_into`, repeated
`step_into flow grid limit` (reports done), then `directions_into` writes unit
directions (two per cell) following the cheapest legal move; `flow_into` does
all three. Buffers are caller-owned and reused.

`avoidance` is RVO2's ORCA: `velocity_into work agents index neighbours set
edges preferred_x preferred_y params` builds half-planes for neighbour agents
(rows of x,y,vx,vy,radius) and obstacle edges (`add_into` makes vertex records
from closed polygons or two-vertex walls; counter-clockwise keeps agents
outside), solves RVO2's incremental 2D program, and falls back to its 3D
program when infeasible. It returns `(work, Velocity)` with status
`feasible`/`relaxed`/`invalid`; `work.lines` keeps the constraints. Neighbours
are sorted by distance then index and capped by `max_neighbours`, so caller
order does not matter. A zero horizon leaves only overlap responses; coincident
agents split along ±x by index; nonfinite input yields a zero velocity.

Steering is pure, using caller neighbor snapshots/integration. Scoped flock
construction indexes position/velocity/group arrays. Neighborhood collects same-
group center/heading and all-group separation, bounded by first candidates in
cell order. Coincident members separate by deterministic index direction;
nowhere members do not participate. Flocking caps acceleration, angular stray,
turn rate and speed. Stray below a right angle preserves progress toward a goal.

Avoid makes one solid sphere cast along velocity for the horizon. Urgency is
1-distance/reach: remove inward goal motion, steer along the surface and push
out of overlap. Clear/nonfinite/zero motion yields zero. Terrain participates
unless excluded by mask. Physics handles motion steering misses.

Placement uses deterministic priority thinning in global integer cells.
Half-open adjacent chunks join, including negatives within F32 exact integer
range. It guarantees minimum spacing, not maximal fill. Neighbor work grows with
spacing/cell ratio. Weighted choice skips zero and rejects invalid/all-zero
input.

## Motion, animation and behavior

Camera projection/picking helpers use explicit perspective or orthographic
parameters and the caller's world pose. Distances are metres, vertical field of
view radians, NDC +Y up and depth [0,1]. Both depth directions are supported and
quaternions normalized. Project/unproject/pick reject invalid/nonfinite results;
matrix/frustum require a valid camera. Culling returns input-order indices and
is conservative. Render visibility and LOD remain separate policies.

Color linear/sRGB conversion preserves alpha and HDR range. Exposure is stops;
tone mapping uses an ACES-inspired fitted curve, not the full ACES pipeline.
`color.grade grade cdl table_a table_b light u v` is the colour grade Pen's present
pass applies, formula for formula: a vignette, exposure offset and white balance,
contrast about `pivot` in an ACEScc-like log encoding (`cc_encode_one`,
`cc_decode_one`), ASC CDL in linear light (slope `gain`, offset `lift`, power
1 / `gamma`), saturation and vibrance about the luminance, then up to two
look-up tables in log (`lut_lookup`, trilinear with texel centres at
i / (size - 1); the part of the encoding outside 0 to 1 passes through, so black
and highlights are not clipped). `color.neutral` is the identity, and
`Grade.lut_a` / `lut_b` name the host's tables by material (`color.table material`,
0 for none) while the Squid reference takes the tables themselves (`color.Table {size, texels}`, texel
(r, g, b) at ((g * size + b) * size + r) * 3). `color.histogram_bin`,
`trimmed_average`, `exposure_goal` and `adapt` are the metering and adaptation
steps of auto exposure (`render.Exposure`): a bin per 1/16 stop over the
histogram's range, the average of log2 luminance between two percentiles, the
stops that bring it to middle grey plus compensation within limits, and a step
that closes `1 - exp(-rate * dt)` of the distance at the brighten or darken
rate. `render.fixed_exposure` is the default (nothing changes) and
`render.auto_exposure` brightens over a third of a second and darkens over a
second; set `frame.settings[0].exposure`, `.grade` and `.cdl` in the render stage, as
every frame setting is (`render.begin_frame` resets them). The adapter fills
`exposure.dt` (the game's seconds, 0 while paused) and sets `exposure.cut` on the
first frame after `app.invalidate`; `app.control ()` has a fourth lane for that.
Power takes finite nonnegative bases; checked logarithm requires positive finite
input. Low-level log2 floors positive subnormals to 1.17549435e-38 and exp2
bounds exponents to [-126,126]. Material BRDF includes NoL before incoming
radiance; directions point out of the surface. Local lights have finite range.
Environment samples include solid-angle weights summing to 4π; nine real SH
coefficients give diffuse irradiance before albedo/π. `environment.project sky
rows columns` integrates a sky's gradient, its sun left to the directional
light, on a rows × columns equal-area midpoint grid (16 × 32 is enough; the
sqrt-height kink at the horizon and the grid's band-2 error cost about 0.5%).
`environment.diffuse irradiance ambient` turns that into the nine albedo-ready
terms a host shades with (irradiance/π, scaled per channel so the sky's average
over all directions is the flat `ambient`; a uniform sky returns it to the grid's 0.25%,
a dark channel stays dark) and the per-channel `tint` from sky colors to that
light. `graphics.ambient lighting` applies it to `graphics.sky`, and
`pen/host` sends the tint and coefficients as `sky.tint` and `sky.sh0..8`,
which Pen's renderer reflects and shades with (`ambient_light` and
`sky_reflection` in its `ENVIRONMENT_WGSL`). Its cube map of the sky is the
same horizon/zenith/ground gradient, so Squid and the host share one sky
definition. `probes` bakes bounced light into a caller-owned lattice (below).

`shadow.splits near far count blend` cuts the camera's depth range into `count`
slices, nearest first, as the practical scheme: blend 0 is linear, 1 logarithmic,
the last split is exactly `far` and they strictly increase. A nonpositive or
nonfinite `near`, `far <= near`, a zero count or a nonfinite blend give an empty
array. `shadow.fit view projection direction count texels distance blend` fits
`count` sun cascades to a frame's camera (a rigid view matrix and
`Mat4.perspective` or an orthographic projection of `camera.lens`'s shape, either
depth direction; near and far come from the projection) and returns
`Maybe Fit {view: Mat4, cascades: #[Cascade {projection: Mat4, texel: F32, far: F32}]}`.
The slices run from the near plane (at least 0.01) to `min distance far`. A
cascade's window is a square around the smallest sphere holding its slice, with
that radius rounded up to a sixteenth and enlarged by `texels / (texels - 1)`,
and its centre is snapped to whole texels of the light's view: the radius and
`texel` depend only on the lens and the splits, so a camera that moves or turns
shifts a window by whole texels only (the translation lanes `wx`, `wy` are exact
multiples of `2 / texels`). All cascades share `view`, which looks along
`direction` from 1000 units back along it from the origin; a window's depth range
is its sphere's distance along the light plus or minus its radius and 60. Nothing
for a zero or nonfinite direction, an unusable camera, `texels < 2`, a count of
zero or over four, or no distance to cover. A perspective camera's far plane is read back from its
matrix to about `far / near * 6e-8` of itself.
`graphics.shadow frame texels` composes this with the player's tier
(`graphics.tier texels`: 0 none; 1024 two cascades, PCF, no contact, no local
casters; 2048 three cascades, PCSS, 12 contact steps, two local casters of 512;
4096 four cascades, PCSS, 20 steps, four casters of 1024) and the frame's
`render.ShadowSettings {distance 80, softness 0.04, contact_length 0.5}`
(`frame.shadow`, reset by `render.begin_frame`). It returns `graphics.Shadow`
(`view`, `texels`, `filter`, `softness`, `contact`, `contact_length`, `local`,
`local_texels`, `cascades`), all zero with no cascades when the tier is off or the
camera or light cannot be fitted, such as a frame that sets no view or projection.

`probes.Grid {origin, spacing, nx, ny, nz}` names a lattice of diffuse light
probes, stored flat in a caller owner of `probes.stride` (28) floats each:
nine RGB SH terms as `environment.diffuse` has them (irradiance/π) and a
validity weight. `probes.empty_values grid` makes the owner;
`probes.bake_range scene light grid albedo previous first budget values` bakes
that many probes from `first` (`probes.resume` gives the next start, wrapping),
and `bake_listed` the probes a `probes.region grid low high margin` list names
after solids in the box changed. Each probe casts `light.rays` rays on a
spherical Fibonacci set (no random state) through `scene.ray`: escapes see
`light.sky` times `light.tint`; hits reflect `albedo id` times the sun, with a
shadow ray, plus the sky's ambient. Pass an earlier bake as `previous` for a
further bounce: hits then take its light (trilinear, as sampled) instead of
the open ambient, which darkens a closed room as it should. A probe inside a
solid, or with at least a quarter of its rays starting inside one, is invalid
(zeros, validity 0) and weighs nothing in sampling. `probes.sample grid values
position normal bias` interpolates in Squid: trilinear at the point lifted
`bias` along the normal, each corner weighed by validity and a smooth facing
term, exact at a probe's centre with bias 0; `confidence` is 0 outside the
lattice, fading in over one cell beyond its edge, and the share of valid
corners inside; blend toward the sky with it. Publish a volume with
`render.ProbeSet`: `values` the whole owner when the revision changes, an
empty view otherwise, and the host keeps it. Scene rays march distance
fields, so a probe's rays cost like any other cast; budget bakes across frames.

Local reflection probes: `render.ReflectionProbe {id, revision, priority,
capture, position, centre, extent, blend, parallax_centre, parallax_extent,
far}` names a box of the world (`centre`, half size `extent`) whose glossy
surfaces reflect a cube the host draws from `position` with the frame's own
opaque draws, sun, shadows and lights over the sky. Publish them as
`settings.reflection_probes := $Just ($render.ReflectionProbes {list})` over an
owner the game keeps (at most 64; the host keeps 8 cubes, `reflections.choose`
says which). The host draws a cube when its probe has none, when `revision`
changes (bump it when the room changes) or when `capture` rises, at most
`settings.reflection_budget` faces a frame (6 make a cube; 2 by default), over
as many frames as that takes, never while assets load; the old cube is used
until the new one is whole. The influence box must contain the surfaces that
should reflect it: a floor lying on a face of the box is outside it. Inside the
box the probe fades in over `blend` metres. Boxes that overlap give the surface
to the higher `priority` first, and equal priorities blend by weight
(`reflections.influence`, `shares`, `coverage`: each probe's weight is the
smoothstep of the distance in from the nearest face over `blend`; at most four
count; the shares add up to the coverage, and the sky has the rest).
`parallax_centre` and `parallax_extent` are the box of the room the cube was
drawn in: the lookup direction becomes where the reflected ray leaves it, seen
from `position` (`reflections.box_projected`); any half size of 0 or less looks
the cube up at infinity. `room_probe id revision centre half` makes the usual
one. The host scales a cube by how the diffuse probe lattice's (or the sky's)
mean light at the probe has changed since it was drawn, within a factor of four,
so one drawn under other light does not glow; the sun and the lights it
captured stay as captured, so raise `revision` when they change much.
`settings.screen_reflections` (0 off, 1 low, 2 high; 2 by default) asks for
screen-space reflections, capped by the player's `Quality.reflections`
(preference lane 14: 0 off, 1 low, 2 high). With no probes and no
screen-space reflections a frame shows the sky's reflection alone, as before;
they march the depth of casting materials in the picture, read last frame's
resolved picture, need a perspective camera, and make Pen turn temporal
antialiasing on. Pen's `ARCHITECTURE.md` has the details and limits.

Fog and volumetrics: `render.Fog {radius, density, height, edge, distance,
albedo, anisotropy, sun, ambient, sky, noise, noise_scale, drift}` is the
global medium (`settings.fog`, reset by `render.begin_frame`): extinction
`density` per world unit that falls off with height above y = 0 over `height`,
cleared inside `radius` of the vertical axis through the origin (rising to full
over `edge` past it), varied by `noise` (0 to 1) of a 3D noise whose coarsest
cell is `noise_scale` and which the game carries by `drift` (wind times time).
`distance` is how far ahead of the camera, along the view, the froxel volume
reaches; beyond it the mist is analytic, and 0 draws no volume at all. `albedo`
is the share of light scattered, `anisotropy` the Henyey-Greenstein g (-0.95
to 0.95: positive gives shafts toward the sun), `sun` and `ambient` scale those
lights' in-scattering and `sky` blends the ambient toward the sky's own colour
(1 fades distant objects into the sky). Publish up to 32 local volumes as
`settings.fog_volumes := $Just ($render.FogVolumes {list})` over an owner the
game keeps: `FogVolume {shape, centre, extent, density, albedo, emission,
falloff}` is a box (shape 0) or ellipsoid (1) of half sizes `extent` whose
medium adds to the mist's inside it, rising over `falloff` of the half size in
from its edge; `emission` is radiance per unit of density. `settings.volumetrics`
(0 off, 1 low, 2 high; 2 by default) is the scene's tier, capped by the player's
`Quality.volumetrics` (preference lane 15; `Quality.fog` stays the density
scale, 0 to 2). The tiers are `volumetrics.grid tier`: low 80 x 45 froxels,
32 slices, one sun-shadow tap, two noise octaves; high 160 x 90, 64, sixteen
taps, three. `ink/render/volumetrics` is the reference Pen's shaders are held to:
`boundary_depth distance slices b` slices by depth along the view,
`knee * (exp (b / N * ln 65) - 1)` with `knee = distance / 64`, and
`boundary_coordinate` inverts it; `medium_at fog volumes octaves p` gives the
extinction, the scattering by channel and the emission at a point
(`global_density`, `noise_factor`, `local_weight`); `height_optical_depth`
integrates the mist along a segment in closed form (exact above y = 0, as the
host's analytic fog uses it); `phase_scaled g c` is pi times the Henyey-Greenstein
phase function (`phase_hg` integrates to 1 over the sphere), `scatter_source`
adds a froxel's `scattering * (sun + ambient + lights) + emitted`;
`integrate_column slices` integrates a column front to back (`light += T *
source * (1 - exp(-sigma delta)) / sigma`, `T *= exp(-sigma delta)`) into the
light and optical depth at each boundary, `apply scene light tau` attenuates
the scene by `exp(-tau)` and adds the light, and `history_weight`,
`blend_history` are the temporal blend (the history counts for less as the
extinction changed). `noise.value3 seed p` and `noise.fbm_value3 seed octaves p`
are the 3D value noise and its fractal sum (octave i uses `seed + 101 i`, twice
the frequency and half the strength), written so a shader can repeat them.
`render.set_fog fog settings` writes the frame's fog (below). Squid has no
native `exp` or `ln`: `math.exp` reduces by whole powers of two before a
series, so it holds F32 to a few ulps where `math.exp2` alone is off by up to
2e-6 near a half, and `math.ln` is `math.log2` scaled. A slice's
`1 - exp(-sigma delta)` is evaluated by its series below 0.01, because the plain
subtraction cancels (the host's shader does not, so very thin media are noisier
there than here; below `sigma` of 1e-6 both add `source * delta`).

Director evaluates shots through known `U32 -> Pose`. A settled blend keeps its
outgoing shot live; interruption freezes the reached pose to prevent jumps.
Blending to the current live shot changes nothing; zero duration cuts and
invalid times reject. Pose interpolation uses linear position, slerp and equal
focal-length ratios for positive finite lenses, with exact endpoints. Shake is
camera-local translation in metres and axis-angle rotation in radians. Its
16-lane codec retains full-width shot IDs through exact halves.

A scene query borrows its proxy rows, bounds, ordering and shape geometry as
slices. Preparing physics adds read-only source and ID columns. Both views end
before the owner is resized or refreshed. Use `scene.copy_into` when a later
frame must retain an independent snapshot.

`path.prepare points` returns a prepared polyline with a read-only view of its
points and one owned table of cumulative distances and headings. Sampling skips
zero-length legs, clamps finite distances and rejects nonfinite distances.
Cumulative F32 distance rounding can differ from repeated subtraction in
`path.along` near boundaries; choose one representation for replay.

Spline preparation writes two separate resizable coefficient/arc-table owners
with `spline.make_into` or `make_loop_into`. The returned Spline borrows both;
invalid input leaves the destinations unchanged. Open curves need two distinct
points and loops three; nearby consecutive duplicates are skipped. The curve is
centripetal Catmull-Rom. Arc tables use 16 steps per segment, three-point
Gauss-Legendre quadrature and compensated accumulation, followed by bounded
lookup/refinement for sampling. Open distances clamp; loops wrap. Keep table
owners live and unchanged while retaining the descriptor. Rig dolly/follow
helpers consume these explicit paths without owning a camera or clock.

Rig follow settings use metre offsets/dead zones, seconds of lookahead, angular
spring frequency and damping ratio. The anchor follows the lead point only
outside its dead zone; focus and eye springs treat goals as moving steadily
through the timestep. Turn uses 1-exp(-rate×dt), while invalid/nonpositive dt
keeps state. Start fresh after cuts/teleports. Framing finds an eye for the
specified rotation and angular padding, rejecting empty/nonfinite points or an
unrepresentable near/far fit. Collision sweeps a sphere from pivot to eye;
overlap starts stop at the pivot, and masks/skip/trigger policy stay explicit.
Dolly aim is Along, At a point or Fixed rotation.

Motion integration is semi-implicit Euler: velocity first, then position.
Scalar, four-lane and column forms preserve operation order and signed zero;
unequal columns trap. Signed finite timesteps are supported and overflow follows
F32. Retain columns rather than repacking records for each SIMD call.

Springs use angular rad/s and damping ratio across all damping regimes. Checked
inputs are finite, frequency/damping/dt nonnegative and frequency×dt ≤8192.
`springs.columns_into` takes its position and velocity outputs with `own` and
returns them as `(p, v)`. It uses prepared coefficients, scalar ordering and
scalar tails. At zero dt it copies the input values. Output lengths are checked
before writing. Seeded kicks/settling carry
explicit camera impulses. Particles use fixed scalar rows; stable expiry follows
constant acceleration. Billboard corners are BL,BR,TR,TL and atlas UVs top-left.
Packed vertices are xyz uv rgba, nine F32/36 bytes, facing local +Z; invalid
atlases yield no UVs.

Animation keys/tracks/events have separate owners. Track `{start,count}` spans
the key pool; Clip borrows all three. Validate finite positive duration, poses,
span bounds and sorted key/event times at import. Keys lie in [0,duration],
events [0,duration); later duplicate keys win. `sample_track keys track time`
uses bounded upper-bound search. Parents precede children; U32 max marks roots.
Root motion unwraps reverse/forward loops with exact cycle indices within ±2^24.
Events cross (previous,current]; reverse windows produce none. Cycle difference
must be below 4096 and candidate cycle×event count fit U32. Invalid windows
yield neutral motion/no events. Preserve U32 event identity and wrap ordering.

`animation/ik` works on world-space joints and rotations. `two_bone root mid
end target pole soft weight` returns `Maybe Chain` (new `mid`/`end` plus the
world `root_delta` and `mid_delta` rotations). A pole is a direction from the
root. Bone lengths hold for every weight, because weight turns the two bone
directions along their arcs (zero returns the input, weights clamp to [0,1]).
Reach follows `soft_reach low high soft distance`: identity up to
`high - soft*high`, then a C1 rational approach to `high`; soft zero is a hard
clamp, and targets nearer than |l1-l2| fold the chain. A pole parallel to the
reach axis keeps the current bend side, then takes a deterministic
perpendicular; zero-length bones, a target at the root and nonfinite inputs
(Nothing) are defined. `aim_rotation rotation axes direction up limit weight`
turns caller-chosen local `forward`/`up` axes at a world direction (zero `up`
means swing only). Limit bounds the total turn in radians; weight scales it.
`aim_chain` spreads one aim over a spine/neck/head chain by nonnegative shares
and the tip reaches the aim unless limited. Results are world rotations;
convert to local with the parent's conjugate.
`animation/feet.place settings dt pelvis feet slots` takes caller ground hits
(height and normal per foot at the animated sole; the caller ran the
terrain/scene queries) and a `plant` weight per foot. It returns `(ok, pelvis,
slots)` taking `slots` with `own`. The pelvis offset follows the lowest planted
ground (clamped, exponentially smoothed by `pelvis_rate`/`foot_rate` per
second), each slot gets a sole/ankle target, a foot rotation aligned to the
normal within `align_limit`, and a sole never below its ground. dt zero keeps
all state; invalid input returns `ok` false with state unchanged. Start slots
from `feet.rest`.
`animation/blend_space` turns a parameter into `Weights`, at most three
(clip, weight) pairs, nonnegative, summing to one. `evaluate1` is linear
between sorted samples and clamps (equal positions step to the later sample).
`evaluate2` uses caller-authored `Triangle` rows into the sample pool: the
nearest valid triangle (distance zero inside) supplies barycentrics, so weights
are continuous across edges and exact at samples. Degenerate triangles are
skipped, and with none the nearest sample wins. Outside a nonconvex mesh the
nearest-point rule may jump between ties. `duration` is the weighted cycle
time, `advance` steps a normalised phase, and `sample` blends the clips at one
phase so different-length cycles stay in step.
`animation/machine` is a state machine over caller tables: `Graph` borrows
`State`, `Transition` and marker pools; `Machine` and four `Slot` rows are the
caller's runtime state and `step graph durations flags dt machine slots`
returns `(ok, machine, slots)`. Transitions read caller flags (`step`) or a
known callback (`step_with`), fire first-match per step, and cross-fade by a
`tween` ease with `Sync` none, phase or markers. Slot weights sum to one and are
monotone while fading; interruption keeps the running blend and obeys the
`Interrupt` policy. `evaluate slots sample` blends the pose a callback returns
for each active state/phase, so a state may be a clip or a blend space.
`layers base rows poses references masks` applies override layers (masked
`lerp3`) and additive layers (`base + weight*(layer - reference)`, exact
identity when the layer equals its reference). The module keeps no clock; dt,
durations and flags are explicit, and dt zero advances nothing.

`animation.bind_inverses rest parents joints` computes inverse bind affines
from a rest pose. `animation.socket world_pose bone local` computes an
attachment point's world transform.

When a rig stores each subtree contiguously in preorder, use
`world := animation.rotate_branch joint end rotation self` to rotate the
world transforms in `[joint, end)` around the joint's current position.
Pass the first index after the subtree as `end`. The joint's axes rotate
along with its descendants, preserving scale and shear. Apply parent edits
first so each child uses its updated pivot. An empty range does nothing.

For a rig used once per frame, call
`render.push_skin_pose inset draw world joints inverse_bind frame` with
borrowed views of the world transforms, joint indices and inverse binds.
Use inset zero for a main draw. The result is `(ok, frame)`. On success
the frame owns the computed joint matrices and you can reuse your pose
buffer immediately. If the mapping has a bad index or mismatched lengths,
the call returns false and leaves earlier palettes intact.

For a custom row format, `animation.skin_into world joints inverse_bind row out`
checks the whole mapping before calling `row joint matrix` in order.
If you already have matrices, `render.push_skin_palette inset draw matrices frame`
copies the palette into the frame in one operation. Both push functions
append one `render.Skin` to `frame.skins` for each nonempty palette.
The matrices themselves live in `frame.bone_matrices` as `#[math.Mat4]`.

To share a pose across draws, reuse the span from the first draw. Here
two pieces of the same model use one stored palette. Starting a new frame
clears both the bindings and the matrices.

```squid
import * as math from "ink/math"
import * as render from "ink/render"
import * as transform from "ink/transform"

io shared_skin (): #[U32] =>
  let frame = render.empty_frame ()
  for mesh in 0..2:
    frame := render.push (render.draw transform.identity ($render.Appearance { mesh, material: 0 })) self
  frame := render.push_skin_palette 0 0 #[math.Mat4.identity] self
  let span = frame.skins[0].matrices
  frame.skins := self.push (render.skin 0 1 span)
  let bindings = frame.skins.length
  let stored = frame.bone_matrices.length
  frame := render.begin_frame self
  return #[bindings, stored, frame.skins.length, frame.bone_matrices.length]
```

Each skin overrides consecutive joints starting at zero. For a partial
override, set `first_joint` on the skin and use a subrange of the matrix
pool. The adapter expands spans in skin order and counts every use in
the packet size.

**Keeping poses between frames**

Put reusable palettes first in `frame.bone_matrices`, followed by any
one-frame poses. After encoding, call
`frame := render.begin_frame_with_palettes keep frame` to retain the
first `keep` **matrices**. The call clears every draw and skin binding.
It rejects a count beyond the previous pool length. The usual
`render.begin_frame` keeps zero matrices.

Track each span by stable actor identity. When the rig or any pose input
changes, refresh the span before binding it to this frame's draw. Call
`animation.update_skin span.start world joints inverse_bind frame.bone_matrices`
and assign the returned pool back to the frame. Check that the joint count
matches the slot size. The function checks the destination bounds and
the entire joint mapping before writing. It returns `(false, pool)` with
the original values on failure. Rebuild the layout if a rig changes size.

Use `render.skin inset draw span` to bind a current palette, including
after a change in draw order. Only bound spans enter the packet. Finish
all updates before borrowing the frame. Bindings share live matrices.
Clear the retained prefix and its keys together on restore or reset.
For a pose with fixed rig and head angle, Wchair compares the bits of
the input landmarks before running inverse kinematics. This also catches
movement while a body was offscreen.

The local compiler accepted a `#run` loop building spans from fixed
rig lengths and flags. Calling Wchair's `skeleton` helper in that loop
or evaluating `rider.resting_world ()` with `#run` produced
`STORAGE_UNSUPPORTED` (expected a supported closed expression). Keep
the precomputed layout separate from the runtime pose calculation.

`animation/ik` also provides
multi-bone `fabrik` (with optional per-joint cone limits and `chain_rotations`)
and `ccd` (cyclic coordinate descent with optional per-joint rotation limits).
`animation/inertialize` implements critically damped spring dead-blending over
caller-owned `Bone` offset arrays (`pose_velocity`, `transition`, `step`) using
exponential-map rotation vectors (`quat_to_rotvec`, `rotvec_to_quat`).
`animation/secondary` simulates Verlet + rest-spring secondary bone chains
(`init`, `step`, `rotations`) with bone-length projection, cone clamping, and
sphere/capsule collider push-out. `animation/retarget` transfers world-space
rest-pose rotation deltas across skeletons and scales root translation by
`height_scale`. `animation/motion_match` searches a flat feature database
(`search`, `stats`, `standardize`) with weighted squared distance and a
continuing-pose cost bias. `animation/morph` blends weight vectors, selects the
top-K active targets for GPU slots (`top_k`), and applies sparse position/normal
deltas (`apply`).

`navigation/links` adds capability-filtered off-mesh links and dynamic obstacle
carving (`carve_mask`, `search`) over polygon graphs. `navigation/voxel` bakes
indexed 3D triangles into walkable heightfield grids with slope filtering, agent
erosion and connected region labels. `ai/bt` ticks flat-table Behavior Trees
(`Sequence`, `Selector`, `Parallel`, `Invert`, `Repeat`, `Cooldown`) over
caller-owned `Slot` memory. `ai/utility` scores normalized response curves
(`Linear`, `InverseLinear`, `Quadratic`, `Logistic`) with compensation and
momentum bias. `ai/goap` plans minimum-cost bitmask action chains via bounded
A*. `ai/perception` tracks vision-cone/hearing target memory and scores tactical
EQS ring candidates. `gameplay/tags` provides prefix-matching hierarchical tag
pools, and `gameplay/attributes` evaluates stacked Add/Multiply/Override
modifiers with timed buffs and cooldowns.

Tweens use caller time and type-provided lerp. Invalid times, negative duration
and overflowing ends reject; zero duration jumps at start. Eases hold exact
endpoints; Back may overshoot and zero Steps acts like Hold. Quaternions use
shorter-arc slerp with near-angle normalized fallback. Redirects start at
current values to avoid jumps.

Timelines hold endpoints outside their interval and later duplicate keys win.
Cues preserve equal-time order. Playback supports Once/Loop/PingPong and
negative speed, with finite nonnegative elapsed time. At most 64 passes emit;
excess whole traversals drop, paired for PingPong continuity. Forward fires
(from,to], reverse [to,from); inclusive start applies after play/seek/restart.
Traversal order stays observable, including equal-time reverse cues.

Behavior Program borrows sorted node rows; build_into writes named node storage.
State has fixed version/step/time/local/status. Frames and visited IDs are named
owners passed to advance with time/budget/stack limit and known
action/condition/ cleanup functions. Successful advance publishes frame/trace
outputs; invalid input leaves them unchanged. Encode takes state plus frames,
restore_into takes destination frames. Generated graphs use these same owners
and originate from graph/model inputs, never manually edited derived files.

## Rendering, UI, sound and services

`render.PointLight {position, radius, intensity, direction, inner, outer, shadow, id}`
is a point light when `outer` is -1.0 and a spot light otherwise (`inner` and
`outer` are cosines; `direction` is a unit vector). `render.point_light position
radius intensity` and `render.spot_light position direction radius intensity inner
outer` (half-angles in radians) build them without shadows; set `shadow` and a
stable, distinct `id` to ask the host to cast shadows from a light. The host admits
the player's allowance of them, nearest first, `id` breaking ties.

FrameAccess aliases named settings/output pools. Begin resets only after prior
encoding. Emit copies draw rows into the pool; finish borrows current
RenderFrame. It neither copies a snapshot nor flushes a hidden chunk builder.
Copy stage-local text/extra vectors/nested draws into older frame payload owners
before publishing rows. Solids borrow faces, fields borrow numeric patches and
insets borrow draws.

When several Pen materials sample one texture, call `render.push_field`
once for its owner. Set `"fieldSource": "ground.material.json"` on each
reader, using the owner's material key from the catalog. Binding 3 follows
the owner's patches and resizes. Before the first patch it uses the
reader's normal texture or a flat normal. This needs a Pen host with
`fieldSource` support.

For independently updated textures that sometimes receive identical data,
call `render.store_field_values` once and use its returned span in each
`render.Field`. The span survives growth of the current frame pool. All
descriptors referencing it see the same data. The encoder still writes one
complete patch per descriptor in order.

`render.layer draw access presentation` offsets only new inset boundaries by the
prior sprite count. Equal boundaries preserve order. Standalone column helpers
test visibility before interpolation and keep entity order; missing previous
pose uses current pose. Retained rendering names state/entries/ID payload
separately. Update reads borrowed group views and normalizes dirty IDs. Keyed
update requests necessary keys; host rejection requires full replay, not another
simulation advance. Independent forks copy all retained owners.

For unfiltered mesh frames keep a separate `cache.Stream` across frames.
It appends unchanged draws in bulk and interpolates moving runs directly
into the frame. Start with `cache.stream ()`. Here the first frame uses
the previous pose, the second interpolates one moving mesh, and the third
keeps its last displayed position.

```squid
import * as cache from "ink/render/cache"
import * as render from "ink/render"
import * as transform from "ink/transform"

io mesh_frames (): #[F32] =>
  let current = #[$Just (transform.from_xyz 8.0 0.0 0.0)]
  let previous = #[$Just (transform.from_xyz 2.0 0.0 0.0)]
  let looks = #[$Just ($render.Appearance { mesh: 0, material: 1 })]
  let stream = cache.stream ()
  let frame = render.empty_frame ()
  let (stream, frame) = cache.update_emit current previous looks 0.0 #[] stream frame
  let first = frame.draws[0].matrix.wx
  let (stream, frame) = cache.update_emit current previous looks 0.5 #[0] stream (render.begin_frame frame)
  let second = frame.draws[0].matrix.wx
  let (_, frame) = cache.update_emit current previous looks 0.5 #[] stream (render.begin_frame frame)
  return #[first, second, frame.draws[0].matrix.wx]
```

Include every slot whose pose, previous pose or appearance changed, plus
interpolating slots when alpha changes. Duplicate and unsorted IDs are
accepted. If you already have sorted, disjoint source intervals, call
`cache.update_ranges` with a borrowed view of `render.Span` values instead
of IDs. Both calls skip holes and append in source order.

The first call samples all slots. After restore or replacement use
`stream := cache.prepare current previous looks alpha self`. Moving slots
are absent from the retained data or stale until they stop. To inspect
all slots, call `stream := cache.freeze current previous looks self` before
changing the source columns and check `stream.live[i]` before reading
`stream.retained[i]`. For visibility predicates use the general cache with
separate `update` and `emit` calls, or `update_changes` for explicit removals.

For dense stored draws, pass borrowed row and payload ranges to
`cache.emit_batch`. Both this path and filtered `cache.emit` combine adjacent
vector spans, preserving order and offsets in a partially filled frame.

### Editable scene hierarchies

Keep nodes in parent-before-child order, with unique U32 IDs. Parents
refer to source indices. Keep a separate live world table and change list
per scene. Call `instances.scene_block` between immediate draws. Here a
hidden group removes its child while the other root stays in place.

```squid
import * as graph from "ink/scene_graph"
import * as instances from "ink/pen/instances"
import * as render from "ink/render"
import * as transform from "ink/transform"

io scene_draws (): #[U32] =>
  let nodes = #[
    graph.root_node 10 transform.identity graph.no_mesh 0,
    graph.root_node 20 transform.identity 1 1,
    graph.child_node 30 0 transform.identity 2 1,
  ]
  let scene = graph.empty ()
  let changed: #[U32] = #[]
  let dirty = #[0]
  let frame = render.empty_frame ()
  let (scene, changed, frame) = instances.scene_block true (&nodes[0..3]) (&dirty[0..0]) scene changed frame
  let count = frame.updates.length
  nodes[0].visible := false
  frame := render.begin_frame self
  let (_, changed, frame) = instances.scene_block false (&nodes[0..3]) (&dirty[0..1]) scene changed frame
  return #[count, changed.length, frame.updates.length, frame.removed[0]]
```

Pass every edited source index in `dirty`. Ordered, distinct indices skip
sorting. Ancestor edits include descendants even when other branches
interleave them. `changed` lists each visited index once, in traversal
order. `scene[i].value` holds the resolved affine and inherited visibility.
Hidden nodes and `graph.no_mesh` groups draw nothing. Visible meshes use
node ID for identity and source index for draw order. The adapter uses
default material parameters. This consumes the frame's one retained block.

A changed length or a reported edit to an ID or parent rebuilds the table.
Set `reset` on replacement, restore, skipped publication or host rejection.
Resume from authoritative nodes without ticking the simulation again.
Treat the table and journal as derived scratch. For non-Pen callers,
`graph.update reset nodes dirty scene changed` takes borrowed inputs and
returns the rebuild flag and both updated owners. Use `graph.resolve` for
a one-off traversal. Affine matrix conversion now lives in
`transform.affine_to_mat4`.

### Static Pen draws

For a contiguous group of fixed meshes, use
`frame := instances.static_block rebuild (fixtures layout) self` between
immediate draws. Import `ink/pen/instances` as `instances`. The builder
takes an `own render.FrameAccess`, appends plain draws and returns the
frame. Keep animation, draw indices, lights and frame-local extra vectors
outside the builder. Pen owns one retained block per frame.

Pass `true` on first use, after a restore, skipped frame publication or
host rejection, and whenever the layout changes. On other frames the
builder is skipped. The call still sets the insertion point, so the number
of preceding draws can vary. Pen reuses the retained draws and keeps GPU
slots for eligible batches. Rebuilds send the whole group. For frequent
individual edits use the tracked or adaptive pipeline below.

For a fixed backdrop and scrolling strips, call `instances.begin_block reset`
at the insertion point. On reset append the backdrop with
`instances.group base build`. Each group needs its own non-overlapping
range of IDs, which also determine draw order. For each strip call
`instances.slide before after offset build` on every frame. The two
spans are item indices. Item `i` emits one plain draw for each ID in
`[offset i, offset (i+1))`. The builder runs only for entering items.
A reset ignores the previous interval. Keep the last published interval
and reset if the layout or the offset mapping changes.

The direct backend can report an unbound local at the draw truncation
when a test passes an unconditional `@panic` function as the unused warm
builder. Use the actual builder with a guard, as in `tests/pen-instances.sq`.

### Adaptive Pen rendering

For one draw per entity, share a journal across the pose and
appearance pools. Use `ecs.insert_tracked`, `write_tracked` and `remove_tracked`
for every change. Each derived system can consume `journal.affected_into`
independently. It returns a reset flag, the next cursor and sorted unique IDs.
A removal invalidates the entity so the system can sample its remaining inputs.
Record `$journal.Replaced` for untracked bulk changes.

Bind your ID scratch, cache and publication flags with `instances.pipeline`.
The pipeline holds the journal cursor and aliases those owners. Keep it
between frames. Call `instances.adaptive` once per fresh or begun frame.
Pass interpolating IDs as `extra` when alpha changes. Use an empty range for
static poses. See the [complete packet example](../tests/pen-instances.sq).

```squid
import * as instances from "ink/pen/instances"
import * as ecs from "ink/ecs"
import * as transform from "ink/transform"
import * as journal from "ink/journal"
import * as render from "ink/render"
import * as cache from "ink/render/cache"

io tracked_draws (): #[U32] =>
  let alive = ecs.spawn_entity (ecs.entities ())
  let current: ecs.Pool transform.Pose3 = ecs.pool ()
  let previous: ecs.Pool transform.Pose3 = ecs.pool ()
  let looks: ecs.Pool render.Appearance = ecs.pool ()
  let revision = ecs.metadata 1
  let log = journal.empty ()
  let meta = journal.metadata 1 32
  let ids: #[U32] = #[]
  let cached = cache.empty ()
  let published = instances.cold ()
  let state = instances.pipeline meta ids cached published
  let frame = render.empty_frame ()
  current := ecs.put_row alive self 0 (transform.from_xyz 2.0 0.0 0.0)
  looks := ecs.put_row alive self 0 ($render.Appearance { mesh: 0, material: 0 })
  let (ok, state, frame) = instances.adaptive (ecs.rows current) (ecs.rows previous) (ecs.rows looks) 1.0 #[] log meta state frame
  let count = frame.updates.length
  let (looks, _, log, meta) = ecs.remove_tracked looks revision log meta 0
  frame := render.begin_frame self
  let (next_ok, _, frame) = instances.adaptive (ecs.rows current) (ecs.rows previous) (ecs.rows looks) 1.0 #[] log meta state frame
  if not (ok and next_ok):
    return @panic "unsupported retained frame"
  return #[count, frame.updates.length, frame.removed.length]
```

The first call uploads the scene. The planner uses sorted, distinct changes
from the current and previous calls. Inspect `state.strategy` after success.

- `$Retained` sends only changed entities and structural edits. This is the
  default for sparse or scattered changes and after a size change.
- `$Hybrid { first, end }` keeps slots `[first, end)` retained. Consecutive
  changed slots at the two edges become immediate draws when they cover
  more than one eighth of the slots on both calls. Holes produce no draw.
  Crossing the boundary updates or removes only the affected IDs.
- `$Immediate` emits the whole scene directly when both calls touched every
  slot. Pen clears the retained scene, so returning to retained rendering
  requires a fresh upload.

The pipeline samples moving edges directly into the frame. Its internal
cache covers only the retained interval. When an edge stops moving, clean
slots use their last displayed alpha and dirty slots use the new alpha.

The planner uses entity indices for stable IDs and order. It appends after
existing draws and takes over the frame's single retained stream. Further
immediate draws can follow. Reserve enough space for those extra draws.
A journal gap or replacement rebuilds the scene. On restore bind a fresh
pipeline. After host rejection use `state := instances.retry self` and
publish the current simulation into a fresh frame without advancing it.
An unsupported order or a draw limit failure returns false with the frame
unchanged. The cache and cursor advance and the next call starts cold.

To keep the stream retained throughout, use `instances.tracked` with
`journal.cursor meta` and the separate owners. For a populated cache use
`instances.publish_cache reset dirty rows published frame` with all affected
IDs, including removals. Extra vector payloads require immediate draws.
After host rejection use `published := instances.rejected self` on these
paths.

When returning a scratch owner from a function, pass its range directly to
the consuming call. A named range that remains in scope can cause
`RESULT_NOT_OWNED` on the returned tuple. Move owner replacement outside a
loop that reads the same owner and breaks, to avoid `SPENT_VALUE`.

Sphere columns validate finite equal lengths/nonnegative radii.
`bounds.classify_into` writes caller-owned visibility and projected-diameter
arrays, checking their lengths first and preserving source order with
independent SIMD lanes and scalar tails. LOD requires positive near/focal and
representable arithmetic. Field dirty comparisons include missing zeros, treat
NaNs as changed and signed zeros equal. Preserve packet padding/tail and scalar
numerical witnesses.

Input pointer/held/new/button state has separate owners. Read borrows them;
decode_into restores explicit destinations. Copy keys when old shortcut/replay
input must survive later events. UI Nodes borrow label/description/value text;
declare_owned copies into older label storage first. Focus and marked nodes
have separate owners. Rebind Focus from `tree.settle` and `tree.decode_into`.
For older saves, run `tree.migrate version values` before decoding. Rebind
prepared topology from `tree.prepare` or `tree.update_prepared`. A topology
revision covers node IDs and parents, and dirty indices cover property edits.

Editor history uses entry spans, saved lanes, metadata, stash and scratch. Undo/
redo decode into explicit access. A drag origin, undo state or preview cannot be
retained by alias assignment. Text reads U32 characters from arrays or views;
console ordering is stable code-point order. Applications own fonts, layout,
dialog and outline state; encode temporary UI payloads before scopes close.

Audio mixing validates gain/pan/Doppler/lowpass inputs; scene query casts once
after validation. Playback and query cadence belong to host/application. Sound
Access aliases named sound/voice/bus pools. Services aliases next ID, requests,
waiting, partial answers, answers, statuses and numeric payload; rows use spans.
Retries and answer consumption have explicit boundaries.

Pen host encodes inside these lifetimes. Session protocol 2 retains explicit
checkpoint/restore and presentation acknowledgment. Semantic observations carry
caller-selected schema/identities/decisions in extensions without mutating
simulation. Generated wire bindings come from the sibling generator.

For a custom session, call
`program.run execute acknowledge access schema scenes host` from
`ink/pen/program`. The session reuses its own outgoing array. The host
returns a fresh request and `execute` receives a view of the payload
after the acknowledgement and operation. Copy anything that must survive
the callback. The reply starts with the operation. Append to it with
`push`, `extend` or `extend_view` and return the updated access and reply.
A failed publication leaves simulation changes in place.

## Surface lobes

**Known divergence from Pen's WGSL base lobe.** Pen's shipped shaders (and so
Gdev's frames) light diffuse as `albedo * (1 - metallic) * radiance * nl` with no
`(1 - F)` factor, and a back-facing view still receives diffuse; `lighting.brdf`
weights diffuse by `(1 - F)` and returns nothing for a back-facing view. Pen
keeps its model so that existing frames do not change; the GPU tests therefore
compare the specular and every optional lobe against this module and the f64
reference, and pin the diffuse difference explicitly (docs/materials.md, "The
standard surface"). Ambient sheen is `tint * Es * irradiance` in Pen and has no
Ink counterpart; ambient transmission is `tr * behind * base * (1 - Fspec) *
(1 - metallic)`; the cheap subsurface's back-lit term goes into the specular sum
there.

`lighting.Material` is the base: `base`, `metallic`, `roughness`, `emission` and
what sets its face-on reflectance, `ior`, `specular` and `specular_color`
(1.5, 1 and white are the glTF default and give `f0 = 0.04` exactly). A
`lighting.Surface` adds optional groups, each off at weight 0 and then costing
nothing: `Coat` (weight, roughness), `Sheen` (colour, roughness), `Anisotropy`
(strength in [-1, 1], rotation), `Transmission` (weight, thickness,
attenuation colour and distance) and `Subsurface` (amount, colour, thin). A
`Frame` holds the shading normal, the geometric `coat_normal` (a zero vector
means the shading normal), the mesh tangent and its handedness, and the unit view
toward the eye. `lighting.plain material` is a surface with no group on, and
`surface_response surface frame light` is `brdf` exactly for it (not nearly:
bit for bit). `shade_surface` scales the response by a sample's radiance.
Every response is per unit radiance with NoL included. Pen's lights are scaled
so that a diffuse surface is albedo times colour times the cosine; its
specular terms are therefore multiplied by pi, as `cluster_light_response`
does. Pen's WGSL surface library follows the rules below, and
`tools/native/src/surface.rs` holds this module to an independent f64
reference of each. The Ink core shaders in `shaders/` do not use any of it.

Base: `r = clamp(roughness, 0.04, 1)`, `alpha = r^2`, GGX with `a2 = alpha^2`,
height-correlated Smith visibility floored at 1e-6 in its denominator. The
dielectric `f0 = min(((ior - 1) / (ior + 1))^2 * specular_color, 1) * specular`
per channel with `ior` at least 1, evaluated as `(ior - 1)^2 / (ior + 1)^2` (two
products and one division) so that 1.5 is the F32 nearest 0.04; `f0` runs to the
base colour with `metallic`, `f90 = mix(specular, 1, metallic)` and
`F = f0 + (f90 - f0) (1 - vh)^5`. `specular` is not clamped: keep it in [0, 1].
A back-facing view (`n . v <= 0`) and a zero light vector shade nothing; a
light behind the surface (`n . l <= 0`) zeroes the specular and sheen lobes
(and one behind the coat normal the coat), and leaves only the diffuse lobe's
subsurface terms.

Layering, per channel, with `tr` the transmission weight: `base = (diffuse *
(1 - tr) + specular) * sheen_keep * coat_keep`, `result = base + sheen +
coat`. The sheen is not dimmed by the coat (the contract's `base_lobes` are the
diffuse and specular lobes), and the back light below belongs to the diffuse
lobe. Weights clamp to [0, 1].

- Coat: coat roughness `rc` clamped like `r`, `ac = rc^2`, `ac2 = ac^2`, GGX of
  `ac2` at `nhc = saturate(nc . h)`, and the base lobe's height-correlated Smith
  visibility at the coat's alpha and normal, `V = 0.5 / max(1e-6, nlc
  sqrt(nvc^2 (1 - ac2) + ac2) + nvc sqrt(nlc^2 (1 - ac2) + ac2))` with `nlc =
  saturate(nc . l)` and `nvc = max(1e-5, nc . v)`. The coat's own response is
  `coat = w Fc(vh) D V nlc` with `Fc(vh) = 0.04 + 0.96 (1 - vh)^5` from the half
  vector's angle to the view. What the layers below keep (diffuse and specular,
  and the back light) is `coat_keep = 1 - w Fc(nvc)` with `Fc(nvc) = 0.04 + 0.96
  (1 - clamp(nvc, 1e-5, 1))^5`: the coat's Fresnel at the view, the same for
  every light. `coat_response` returns the pair; `coat_ibl` gives `w (0.04
  split_x + split_y)` and the same `1 - w Fc(nvc)` for the coat normal's view
  cosine. Energy: the coat's own albedo is a GGX lobe's, at most 0.90 over view
  cosines down to 0.02 and roughness 0.04 to 1 at full weight. The uncoated base
  already has an albedo above 1 at grazing views (1.84 at a cosine of 0.02 with
  roughness 0.04, 1.23 with 0.4: its Lambert lobe gives up `1 - F(vh)` per light
  while its specular lobe reflects `F` of the view's angle), so the layered
  albedo is bounded by `max(1, uncoated base) + 1e-3` (at most 7e-4 over it on
  the tested grid of view cosines 0.02 to 1, coat roughness 0.04 to 1, base
  roughness 0.1, 0.4 and 1), not by 1: it reaches 1.21 at a cosine of 0.1 with
  both roughnesses at their least, where the uncoated base is 1.55.
- Sheen: roughness clamped to [0.07, 1], `as = rs^2`, `Ds = (2 + 1/as)
  (1 - nh^2)^(0.5/as) / 2 pi`, `Vs = 1 / (4 (nl + nv - nl nv))`, `sheen = s Ds Vs
  nl`, `sheen_keep = max(0, 1 - max(s) * sheen_albedo(nv, rs))`. `sheen_albedo` is
  the integral of `Ds Vs nl` over the hemisphere, capped at 1 (it is higher at
  grazing views with low roughness), as a 32 x 16 bilinear table: columns
  evenly spaced in `sqrt(nv)`, rows in `sqrt((rs - 0.07) / 0.93)`, entry
  `32 row + column`, arguments clamped. The table at the end of `lighting.sq` is
  generated by `tools/native/src/surface.rs` (`INK_WRITE_SHEEN_TABLE=1 pen
  test-squid --filter sheen_table` rewrites it; the test fails if the file
  differs) from a 256 x 256 midpoint quadrature, and is within 0.006 of the exact
  integral. A white base under a white sheen stays within that error of 1, or of its own albedo.
- Anisotropy: `a` clamped to [-1, 1], `at = mix(alpha, 1, a^2)`, `ab = alpha`, the
  distribution and visibility of the contract with the visibility's denominator
  floored at 1e-6 like the isotropic one. The tangent is the mesh tangent made
  perpendicular to the normal; one that is missing or along the normal becomes
  the unit cross product of the normal and the coordinate axis it is least along
  (Squid has no derivatives to derive one from). It turns about the normal by
  `rotation` (`t cos + (n x t) sin`) and `b = (n x t) * handedness`. A strength
  of exactly 0 takes the isotropic path (`aniso_response` forces the anisotropic
  formulas and agrees with it to better than 1e-4 relative at 0). `bent_normal` and
  `aniso_reflection` give the image-based direction; the bent normal is the shading
  normal where the mix vanishes.
- Subsurface: the diffuse lobe's Lambert factor `nl` becomes `(1 - s) max(x, 0) +
  s wrap(x, 0.5) saturate(sc + max(x, 0))` with `x = n . l` unclamped and
  `wrap(x, w) = saturate((x + w) / (1 + w)^2)`, inside the same `base (1 - F)
  (1 - metallic) / pi`. The back light `s sc (1 - thin) back base / pi 2` has
  `back = saturate(v . -normalize(l + 0.2 n))^4`, computed as two squares, and
  neither `(1 - F)` nor `(1 - metallic)`. With a white tint the diffuse lobe
  integrates to 1 over the sphere for any amount.
- Transmission: `refract` is GLSL's (zero vector at total internal
  reflection); `transmission_ray` refracts the negated view by `1 / max(1, ior)`;
  `volume_exit` adds `thickness_world` (the material's thickness times the model's
  scale, supplied by the caller) along it; a thin-walled surface (thickness 0)
  exits where it entered. `volume_attenuation` is `color^(thickness_world /
  distance)` per channel and white for a distance or thickness of 0 or less.
  `transmission_level` is `min(last, log2(width) * clamp(r * clamp(2 ior - 2, 0,
  1), 0, 1))`. `transmit` returns `tr * behind * base * attenuation * (1 -
  Fspec) * (1 - metallic)` with `Fspec = f0 split_x + split_y` and no clamp;
  the caller reads `behind` and the table. Punctual lights get none of it.
- Parallax: heights are in [0, 1] (1 the surface) and clamped; the view and light
  are unit tangent-space directions. The layer count is `N = floor(mix(32, 8,
  |z|))` with `mix(a, b, t) = a + (b - a) t` in F32 and `|z|` at most 1, that is
  `floor(32 - 24 |z|)`: 8 for a view along the normal, 32 across it. The steep
  search samples layers `k = 0 ..= N` at `uv + k step` with `step = (-view.xy / max(z,
  1e-4)) * scale / N` and ray height `1 - k / N` (computed as `f32(k) / f32(N)`),
  stopping at the first layer whose sampled height is at or above the ray
  height (the sample the ray has gone under; layer N always qualifies); the one
  linear refinement blends it with the layer before it by `w = gap / (gap -
  previous_gap)` (`gap = sampled - ray`, `result = hit + (before - hit) w`). A
  hit at layer 0 or a view with `z <= 0` leaves the coordinates alone. The
  self-shadow starts at the displaced point's height `h` and marches `k = 1 ..=
  N` (N from the light's `z`) along `light.xy / max(z, 1e-4) * scale * (1 - h) *
  k / N` rising from `h` to 1; `shadow = 1 - saturate(8 * max(0, most any sample
  stands above the ray))`, and 0 for a light with `z <= 0`. `grid_height` reads a
  height texture's red channel bilinearly at texel centres with repeat
  addressing. Parallax takes any `F32 -> F32 -> F32` height function.

## Systems: audio mixing, UI layout, gestures, netcode, ribbons and streaming

- `audio/mix` allocates hardware vs virtual voices (`prioritize`), steps bus compressors and sidechain duckers (`step_compressor`), and blends 3D spherical reverb zones (`reverb_weights`). `audio/music` provides a tempo-locked beat/bar clock with `Immediate`/`Beat`/`Bar` quantized segment switches (`start`, `queue`, `advance`) and vertical stem fades (`step_stems`). `audio/acoustics` runs deterministic multi-bounce acoustic ray tracing over `ink/physics/scene` with 3-band surface absorption/scattering/transmission materials (`concrete`, `stone`, `wood`, `carpet`, `glass`, `foliage`, ...), volumetric direct occlusion & 1-bounce doorway edge diffraction (`trace_source`), stochastic Eyring RT60 & stereo early reflection tracing (`trace_room`), exponential smoothing (`smooth_room`, `smooth_source`), and `sound`/`render` bridges (`apply_to_panner`, `apply_to_voice`, `to_reverb_zone`, `emit_extension` for `ACOUSTICS_EXT_TAG = 65004`).
- `sound` exposes optional 3D `Listener` and `Panner` records (`set_listener`, `pan`, `panner_for_voice`, `panner_for_sound`) projected directly into Pen's wire `listener` and `panners` sections by `pen/host`.
- `ui/layout` computes single-axis Flexbox rectangles (`layout_flex`) and O(1) virtualized scroll windows (`visible_window`). `ui/rich_text` wraps styled code-point runs with space, newline and CJK character-boundary line breaking (`wrap_runs`, `is_cjk`). `ui/sketch` provides an asset-free egui-style immediate-mode UI (`panel`, `heading`, `label`, `button`, `checkbox`, `toggle`, `slider`, `radio`, `progress`, `collapsing`, `text_box`, `doodle_pad`) rendered purely via `ink/render/d2` SDF overlays (`65008`) and `ink/render/lines` 2D polylines (`65006`) with deterministic wobble, 5 fps line boil, printable-ASCII marker stroke glyphs, and `ui/tree` semantic accessibility nodes.
- `input/gestures` detects taps, double-taps and holds (`step_button`), edge-triggered multi-key chords (`chord_triggered`), radial deadzone/curve analog stick shaping (`stick_curve`), and dual-motor ASR haptic envelopes (`sample_haptic`).
- `net/predict` records bounded pending client inputs and reconciles authoritative server acks via deterministic replay (`record`, `reconcile`). `net/interest` budgets area-of-interest relevance (`select_relevant`) and rewinds spherical hitboxes for lag-compensated raycasts (`rewind_sphere`, `ray_hit_sphere`).
- `particles/ribbons` builds camera-facing mitered ribbon/trail triangle lists (`build`). `render/streaming` plans spatial cell loads and byte-budget LRU evictions (`plan_cells`) plus smooth LOD dither crossfades (`lod_crossfade`).

## Compiler quirks and limits

In a loop over a borrowed view of large records, compare indexed access
with iteration by value. In the Pen encoder, changing a pass from
`for draw in frame.draws` to `for i in 0..frame.draws.length` with
`let draw = frame.draws[i]` saved about 448 KiB at 4,096 draws. Packed
streams only support sequential iteration, so validate each row while
writing it to avoid a separate pass.

To swap two owned arrays inside a record, destructure the record first
and rebuild it with the owners exchanged. Binding one field to a local
before assigning the other can leave the local borrowed and report
`OWN_ARGUMENT` on truncation. See `render/cache.settle`.

A loop that appends a view to an owner and immediately continues can
report `SPENT_VALUE` on the loop itself. In Gdev's terrain row encoder,
putting the remaining appends in an explicit `else` kept the same owner
live across both paths.

In `#for field in #fields t`, `value.(field)` reads the reflected field,
`value.(field) := expr` updates it in place (including `self`), and expression-position
`#for field in #fields t:` builds records field-by-field using `break value` and
`field.default`. `codec.decode_lanes` and `codec.decode_record` use this to derive
generic decoders alongside `codec.encode_lanes`, `codec.encode_record`, and
`codec.lane_count`. Custom lane decoders can still advance a typed cursor with
`codec.read_lane` when enforcing extra domain ranges or invariants.

Concrete result/reader types matter across imported generic boundaries. Use real
Maybe/Array/row contracts when early empty constructors or generic reads leave
payload evidence open. Explicit numeric conversions avoid unresolved `from`
inside a comparison. Preserve effects and guards; no dummy owner or unchecked
cast repairs missing evidence.

A `break` inside a loop that updates fields of an `own` record in place (`s.a[i] := x`) can raise `aliased_update`; carry a Bool flag through the loop instead. Take `own` arguments from separate locals: `x := f x.field` on a record you also read later is `spent_value`/`own_argument`, so read what you need before the call. `a |> f` does not exist. An empty `#[]` in a record needs an annotated local (`let rows: #[~Row] = #[]`) first.

A `continue` placed right after rebinding an `own` local (`work := f work; continue`) loses that rebinding at the loop's back edge (`spent_value` at the next iteration's first use, or `own_argument`). Move the body into a helper that `return`s the successor, or set a flag and `continue` after the branch. A loop bound such as `for k in 0 .. work.order.length` holds `work` for the loop; copy the length into a local first. Reading a field of an `own` local in the result expression (`return (work, $R { cost: work.costs[g] })`) is `result_not_owned`: bind the scalar first. `import` lines must precede all declarations, and a type annotation is needed on empty `#[]` locals (`let a: #[~U32] = #[]`).

A module's own `func wrap` silently shadows the prelude's `wrap period value` when the shapes agree: a later `wrap w x` in the module calls the local one with no diagnostic (the subsurface kernel's `wrap` once turned `grid_height`'s addressing into garbage); give helpers names distinct from prelude functions (`wrap`, `lerp`, `clamp`, `saturate`, ...). `min a b` is `if a < b then a else b` and `max` likewise, so a NaN first argument gives the second and a NaN second argument gives the NaN: `min nan 1.0` is 1 (`min (ratio * tint) 1.0` turns a NaN index of refraction into a perfect mirror's `f0`) while `clamp` and `saturate`, whose NaN is the second argument of both, pass it through. Test NaN only for inputs that must propagate (geometry), and write `if length <= eps: <fallback> else: <normalize>` so a NaN falls into the normalizing branch. `pen test-squid tests/x.sq` does not compile a module that has no `test_` entries; compile it through a Rust `Fixture` (`tools/native`) to see diagnostics, which carry byte offsets only. Closures passed as `F32 -> F32 -> F32` parameters, six-element tuple results, thirteen curried scalars and `:=` on names destructured from tuples inside `if`/`else` all compile.

`math.Vec3` is not a type (`Vec3` comes from `std/vector`); the diagnostic is the cryptic `unsupported_type: This annotation type is not implemented in the native compiler`. A module with an `io` cannot be imported by another test (`entry_module`): keep shared test helpers, such as `tests/shadow_support.sq`, free of entries.

Assigning a record of more than about sixteen scalar lanes into a field of an
array element (`settings[0].grade := g`) is `storage_unsupported: update of a boxed
field inside an element`, whether its lanes are scalars, `Vec3`s or `U32`s; fewer
(`Clouds`, `Lighting`, 15 lanes) compile. `color.Grade` and `color.Cdl` are two
records for that reason, as `render.Settings.grade` and `.cdl`.

The limit is 16 scalar lanes: a 16-lane record assigns into an element's field and
a 17-lane one is `storage_unsupported` (checked with plain F32 records). `render.Fog`
has 17 (five scalars, three albedo lanes, four light and sky scales, the noise's
amount and scale, the drift's three), so `access.frame.settings[0].fog := fog` no
longer compiles. Write the fields (`settings[0].fog.density := ...` works), or
`access.frame.settings := render.set_fog fog self`, which reads the row, replaces the
field and writes the row back (the whole `Settings` row assigns fine). Where `access`
has no known type yet (a `draw (own access)` that nothing annotates) that update is
`ambiguous_operator: Unresolved update requirement`: use `access.frame := render.prepare_fog
fog self`, the same on a typed frame. Splitting the
record, as `Grade` and `Cdl` were, would have changed the wire-mirroring shape.

Writing `access.frame.settings[0].exposure.dt := ...` after binding aliases of
other fields of `access` (`let control: Control = access.control`) is
`aliased_update`, in a function that goes on to use `access`: read what you need
as a scalar (`let seconds = if app.paused access.control then 0.0 else
access.wall[0].seconds`) and write after, or the later field writes see the earlier
borrows. A `$Just x` argument of a curried call needs its own parentheses
(`color.grade g ($Just first) other ...`). `case` on a `Maybe` is a fine way to
return a computed value but not to mutate `let` locals in its arms; pull the
arm's work into a helper that returns the successor (`color.grade_tables`) or
`let $Just first = a else:` and return early.

Squid has no `else if`: nest an `if` inside `else:` (the checker reports the
whole declaration as a grammar error). Vector methods are qualified through the
imported module, `vector.Vec3.dot`, not `Vec3.dot`. Rebinding a fresh array from
a callback result or another name needs `@copy`; an `own` argument is
spent by the call, so pass `(@copy x)` to keep reading it.
Parenthesize negative argument literals and bitwise-or array elements; use do
for statement-bearing case arms and nest block if inside else. Compare record
fields explicitly. Recursive functions combining `own` array parameters with
callback parameters can fail with `type_mismatch`; rewrite bounded walks
(such as `ai/bt.tick`) iteratively over an explicit local stack array. Keep
generated constant caches modest and build discardable
indices at runtime when constant evaluation cannot support them.

Auto-borrowing `#[T]` to `&[T]` applies at direct call sites, which lets APIs
such as `ink/codec` (`unpack`, `LaneDecode`, `ByteDecode`, `decode_record`) and
`arrays.replace_into` accept both owned arrays and borrowed views through a
single `&[T]` signature. Three boundaries still require explicit annotations or
eta-wrappers: (1) an unannotated lambda parameter passed straight to a `&[T]`
callee is inferred as `&[T]`, so annotate `(xs: #[T])` when storing the lambda
into a `#[T] -> R` record field; (2) passing a `&[T] -> R` function as a
higher-order argument where `#[T] -> R` is expected requires an eta-wrapper
`func xs => callee xs`; (3) string literals (`Text`) do not auto-borrow to
`&[U32]`. `#run` evaluates closed flat scalar expressions and `@array.generate` /
`@array.fill` tables; nested array literals (`#[#[U32]]`) and `@storage.push`
are not supported inside `#run`, so pack multi-entry static lookup tables into
flat `.rodata` `#[U32]` literals directly. `Vec2`, `Vec3`, and `Vec4` all come
from `std/vector`.

In `lib/environment.sq`, the compile-time evaluator rejected both a tuple
result and `let (s, c) = sin_cos angle` inside the `#run` loop. Reduce the
angle once with `f32_reduced_radians`, call `f32_sin_reduced` and
`f32_cos_reduced` separately, and return a flat `#[F32]`. This keeps the
same ordered sums for precomputed and runtime grids.

Keep `scene.cast_shape` marked `@[noinline]`. Inlining its optional tuple
inside a filtered loop can zero the hit fields. A ray to a wall two metres
away returned zero distance, and the ordered cast benchmark summed to zero
instead of 24. A callback whose entire body is `@panic` can also trigger
`STORAGE_UNSUPPORTED` on a later loop when inlined. A named `@[noinline]`
function keeps the trap in `tests/retained.sq` and compiles.

In `sort.radix`, swapping the source and destination arrays inside a conditional
can trigger `aliased_update` at the next scatter. Use an early `continue` for
a uniform digit so the swap follows the scatter unconditionally.
