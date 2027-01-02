# Numerical fixtures

These are input and output packets, with no executable code. At Ink
`d48c816a`, the original independent references checked the guest results
before migration. The capture included a pass over all 430 workloads at
every declared size. Retain the expected answers independently of the
compiler and runtime under test. Avoid refreshing a failing snapshot from
the failing guest.

`index.tsv` lists the source path, test name and record count. The module
path with slashes replaced by underscores names its gzip file. Decompress
with `gzip -dc` and inspect the records with `od`. Records use the following
layout, with little-endian 32-bit words.

- A zero byte and a NUL-terminated case name start a new guest instance.
- Each call is a NUL-terminated export name, one argument and one result.
  The next zero byte at a record boundary begins another case.
- A value is a one-byte kind, a word count and the words. Kinds 0 through
  6 mean unit, U32, Bool, F32, F32 array, U32 array and unreachable trap.
  Float words preserve all bits. Replay allows different NaN payloads.
- Tower records hold the initial and final states of 600 consecutive
  steps. The Goose test feeds each result into the next invocation and
  checks sag, drift and sleep independently.
- A benchmark case name starts with `bench::` and follows the catalog
  order of sizes. Ordinary tests check all sizes. Bench runs
  check every size, warmup, sample and rotating replay.

For new behavior prefer a live reference in Goose or a Squid assertion.
To add a fixed case, derive its answers independently, append the block
to the decompressed module, recompress with `gzip -n`, update the index
and run `pen test-squid --aot --filter NAME`.
