// Replay unstripped ABI 8 game exports using recorded Pen inputs. The
// allocator counters can overlap. Do not sum them or use
// instrumented execution for timing. No files in the game bundle are changed.
import assert from 'node:assert/strict'
import { createHash } from 'node:crypto'
import { readFileSync, readdirSync } from 'node:fs'
import { join } from 'node:path'

const [bundle, packets, option, pairs, prefix = '30', ...extra] = process.argv.slice(2)
const restores = Number(pairs ?? 0)
const frames = Number(prefix)
assert(packets && !extra.length && (option === undefined || (option === '--restore' &&
  Number.isSafeInteger(restores) && restores > 0 && Number.isSafeInteger(frames) && frames >= 0)),
  'usage: node tools/profile-frames.mjs EXPORTED_GAME PEN_PACKETS [--restore PAIRS [FRAMES]]')
const wasm = readFileSync(join(bundle, 'game.wasm'))
const original = new WebAssembly.Module(wasm)
const imports = WebAssembly.Module.imports(original)
assert(imports.every(i => i.kind === 'function'))
const counters = ['runtime.open_array', 'runtime.heap_alloc', 'runtime.stack']

// Keep all function indices unchanged. Add two mutable i32 globals per
// allocator to count nonempty requests and their first argument (bytes).
function uleb(n) {
  const bytes = []
  do {
    const low = n & 127
    n >>>= 7
    bytes.push(n ? low | 128 : low)
  } while (n)
  return Buffer.from(bytes)
}

function reader(bytes) {
  let pos = 0
  function take(n) {
    assert(pos + n <= bytes.length, 'truncated Wasm')
    pos += n
    return bytes.subarray(pos - n, pos)
  }
  function uint() {
    let n = 0
    for (let shift = 0; shift < 35; shift += 7) {
      const byte = take(1)[0]
      n |= (byte & 127) << shift
      if (byte < 128) return n >>> 0
    }
    throw Error('invalid Wasm u32')
  }
  return { take, uint, block: () => take(uint()), rest: () => bytes.subarray(pos) }
}

function sections(bytes, visit) {
  const r = reader(bytes)
  const out = []
  while (r.rest().length) {
    const id = r.take(1)
    const data = r.block()
    const result = visit(id[0], reader(data)) ?? data
    out.push(id, uleb(result.length), result)
  }
  return Buffer.concat(out)
}

function instrument() {
  const functions = new Map()
  for (const names of WebAssembly.Module.customSections(original, 'name')) {
    sections(Buffer.from(names), (id, r) => {
      if (id !== 1) return
      for (let i = r.uint(); i; i--) {
        const index = r.uint()
        const name = r.block().toString()
        if (counters.includes(name)) functions.set(index, counters.indexOf(name) * 2)
      }
    })
  }
  assert.equal(functions.size, counters.length, 'need unstripped Squid runtime symbols')
  const labels = counters.flatMap(name => [name + '.calls', name + '.bytes'])
  let base
  const body = sections(wasm.subarray(8), (id, r) => {
    if (id === 6) {
      base = r.uint()
      const zero = Buffer.from([0x7f, 1, 0x41, 0, 0x0b])
      return Buffer.concat([uleb(base + labels.length), r.rest(), ...labels.map(() => zero)])
    }
    if (id === 7) {
      assert(Number.isInteger(base))
      const exports = [uleb(r.uint() + labels.length), r.rest()]
      labels.forEach((s, i) => exports.push(uleb(s.length), Buffer.from(s), Buffer.of(3), uleb(base + i)))
      return Buffer.concat(exports)
    }
    if (id !== 10) return
    const n = r.uint()
    const code = [uleb(n)]
    for (let i = 0; i < n; i++) {
      let fn = r.block()
      const offset = functions.get(imports.length + i)
      if (offset !== undefined) {
        const locals = reader(fn)
        for (let j = locals.uint(); j; j--) {
          locals.uint()
          locals.take(1) // Squid runtime locals have numeric types
        }
        const body = locals.rest()
        const calls = uleb(base + offset)
        const bytes = uleb(base + offset + 1)
        fn = Buffer.concat([fn.subarray(0, fn.length - body.length),
          Buffer.of(0x20, 0, 0x04, 0x40), // if local.get 0
          Buffer.of(0x23), calls, Buffer.of(0x41, 1, 0x6a, 0x24), calls,
          Buffer.of(0x23), bytes, Buffer.of(0x20, 0, 0x6a, 0x24), bytes, Buffer.of(0x0b), body])
      }
      code.push(uleb(fn.length), fn)
    }
    return Buffer.concat(code)
  })
  return new WebAssembly.Module(Buffer.concat([wasm.subarray(0, 8), body]))
}

const scene = readFileSync(join(bundle, 'main.scene'))
assert.equal(scene.toString('ascii', 0, 8), 'GDEVSAVE')
assert.equal(scene.readUInt32LE(8), 1)
assert.equal(scene.length, 20 + scene.readUInt32LE(16) * 4)
const files = readdirSync(join(packets, 'input')).filter(f => f.endsWith('.f32')).sort()
const warmup = 120
if (restores) {
  assert(frames <= files.length, 'not enough recorded frames')
  files.length = frames
} else assert(files.length > warmup)
const samples = []
const trace = createHash('sha256')
let snapshot, initialBytes, firstPairBytes
let completed = 0
let op = 0
let step = 0
function exchange(_, address) {
  const mem = guest['squid:memory']
  const length = new Uint32Array(mem.buffer, address, 1)[0]
  const reply = new Float32Array(mem.buffer, address + 4, length)
  assert.equal(reply[0], step === 0 ? 4670544 : op)
  if (step === 0) assert.equal(reply[1], 2)
  if (op === 2) {
    const output = readFileSync(join(packets, 'output', files[step - 3]))
    assert(output.equals(Buffer.from(mem.buffer, address + 8, (length - 1) * 4)), 'frame ' + (step - 3))
    if (!restores && step - 3 >= warmup) {
      const sample = { 'packet.bytes': output.length }
      for (const name of counters) {
        sample[name + '.calls'] = guest[name + '.calls'].value >>> 0
        sample[name + '.bytes'] = guest[name + '.bytes'].value >>> 0
      }
      samples.push(sample)
    }
  } else if (op === 3 || op === 4) {
    // Include each opcode and every payload byte, including the initial save.
    // The host must own the snapshot before the next guest allocation.
    const bytes = Buffer.from(mem.buffer, address + 4, length * 4)
    trace.update(bytes)
    if (!snapshot) {
      snapshot = Buffer.from(bytes.subarray(4))
      initialBytes = mem.buffer.byteLength
    } else if (op === 3) {
      completed++
      if (completed === 1) firstPairBytes = mem.buffer.byteLength
    }
  }
  if (step === 0) op = 1
  else if (step === 1) op = 6
  else if (step - 2 < files.length) op = 2
  else if (completed < restores) op = op === 3 ? 4 : 3
  else op = 0
  const data = op === 6 ? scene.subarray(20) :
    op === 2 ? readFileSync(join(packets, 'input', files[step - 2])) :
    op === 4 ? snapshot : Buffer.alloc(0)
  step++
  const ptr = guest['squid:allocate'](data.length + 12)
  new Uint32Array(mem.buffer, ptr, 1)[0] = 2 + data.length / 4
  new Float32Array(mem.buffer, ptr + 4, 2).set([op ? 1 : 0, op])
  new Uint8Array(mem.buffer, ptr + 12, data.length).set(data)
  if (!restores) for (const name of counters) {
    guest[name + '.calls'].value = 0
    guest[name + '.bytes'].value = 0
  }
  return ptr
}

const guest = new WebAssembly.Instance(restores ? original : instrument(), {
  'squid:host/1': { call_array_f32_array_f32: exchange },
  'squid:par': { dispatch: ptr => guest['squid:par_run'](ptr) },
}).exports
guest.main(null)
assert.equal(completed, restores)
if (!restores) assert.equal(samples.length, files.length - warmup)
const metrics = {}
for (const name of Object.keys(samples[0] ?? {})) {
  const sorted = samples.map(s => s[name]).sort((a, b) => a - b)
  const percentile = f => sorted[Math.floor((sorted.length - 1) * f)]
  metrics[name] = { median: percentile(0.5), p95: percentile(0.95), max: sorted.at(-1) }
}
const result = restores
  ? { restores, snapshotBytes: snapshot.length, initialBytes, firstPairBytes, traceSha256: trace.digest('hex') }
  : { warmup, metrics }
console.log(JSON.stringify({ sha256: createHash('sha256').update(wasm).digest('hex'),
  frames: files.length, linearMemoryBytes: guest['squid:memory'].buffer.byteLength, ...result }, null, 2))
