// Cross-check the compact MoonBit state against an explicit, per-position
// model. The oracle expands only these small fixtures and never merges runs.
import assert from 'node:assert/strict'
import { example, step } from '../_build/js/release/build/bridge/bridge.js'

let state = 6097
function random(n) {
  state = (Math.imul(state, 1664525) + 1013904223) >>> 0
  return Math.floor((state / 4294967296) * n)
}
const range = n => Array.from({ length: n }, (_, i) => i)
const expand = runs => runs.flatMap(({ start, end }) =>
  range(Number(end) - Number(start)).map(i => i + Number(start)))
const call = req => {
  const reply = JSON.parse(step(JSON.stringify(req)))
  assert.ok(!reply.error, reply.error)
  return reply
}
let waves = 0, rows = 0
for (let trial = 0; trial < 180; trial++) {
  const shards = range(random(8)).map(i => ({ id: 'piece-' + i, rows: random(23) }))
  const keys = shards.flatMap(s => range(s.rows).map(i => s.id + '/' + i))
  const table = new Set(keys)
  const settings = {
    revision: 'fixture-' + trial,
    seed: random(4294967296),
    epoch: random(20000),
    block_size: 1 + random(17),
    global_batch: 1 + random(32)
  }
  const base = { settings, shards, preview: 256 }
  // Establish a serial reference independent of failures and rank allocation.
  const serial = call({
    ...base, settings: { ...settings, global_batch: 256 }, world: 1, confirm: []
  })
  const sequence = serial.draws.map(d => d.sample.shard + '/' + d.sample.row)
  assert.equal(sequence.length, keys.length)
  assert.deepEqual(new Set(sequence), table)
  const done = new Set()
  const indices = range(keys.length)
  let checkpoint
  while (done.size < keys.length) {
    const first = indices.find(i => !done.has(i))
    const width = settings.global_batch
    const number = Math.floor(first / width)
    const open = indices.filter(i => Math.floor(i / width) === number && !done.has(i))
    const world = 1 + random(9)
    const confirm = range(world).filter(() => random(5) < 3).reverse()
    // Ensure every round produces at least one durable result.
    confirm.push(random(Math.min(open.length, world)), 0, 0)
    const result = call({ ...base, world, confirm, checkpoint })
    assert.equal(result.before, String(done.size))
    assert.equal(result.batch.number, String(number))
    assert.deepEqual(expand(result.batch.pending), open)
    assert.deepEqual(result.draws.map(d => Number(d.index)), open)
    assert.deepEqual(result.tasks.flatMap(t => expand(t.runs)), open)
    for (const d of result.draws) {
      assert.equal(d.sample.shard + '/' + d.sample.row, sequence[Number(d.index)])
    }
    assert.equal(result.tasks.length, world)
    result.tasks.forEach((t, r) => {
      assert.equal(t.rank, r)
      assert.equal(t.count, Math.floor(open.length / world) + Number(r < open.length % world))
      assert.deepEqual(result.draws.filter(d => d.rank === r).map(d => Number(d.index)), expand(t.runs))
    })
    const expected = confirm.map(r => {
      const before = done.size
      for (const i of expand(result.tasks[r].runs)) done.add(i)
      return done.size - before
    })
    assert.deepEqual(result.added, expected)
    assert.equal(result.after, String(done.size))
    checkpoint = result.checkpoint
    assert.deepEqual(expand(JSON.parse(checkpoint).done), indices.filter(i => done.has(i)))
    waves++
  }
  const final = call({ ...base, world: 3, confirm: [], checkpoint })
  assert.equal(final.batch, undefined)
  assert.deepEqual(final.tasks, [])
  assert.equal(final.after, String(keys.length))
  rows += keys.length
}

const trace = JSON.parse(example())
const checkpoint = call(trace).checkpoint
const incompatible = { ...trace, checkpoint, settings: { ...trace.settings, epoch: 99 } }
assert.match(JSON.parse(step(JSON.stringify(incompatible))).error, /SettingsChanged/)
const huge = call({ ...trace, shards: [{ id: 'a', rows: 2147483647 }, { id: 'b', rows: 2147483647 }],
  settings: { ...trace.settings, global_batch: 2147483647 }, preview: 3, world: 1, confirm: [0] })
assert.equal(huge.total, '4294967294')
assert.equal(huge.after, '2147483647')
assert.equal(huge.draws.length, 3)
console.log('Verified 180 epochs, %d dispatches and %d logical samples.', waves, rows)
