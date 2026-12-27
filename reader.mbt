///|
/// One reader per consumer. Only the most recently addressed block is retained.
pub struct Reader {
  plan : Plan
  priv mut shard_index : Int32
  priv mut start : Int32
  priv mut rows : Array[Int32]
  priv mut inverse : Array[Int32]
}

///|
/// Open an independent cursor without expanding any samples.
pub fn Plan::reader(self : Plan) -> Reader {
  { plan: self, shard_index: -1, start: 0, rows: [], inverse: [], }
}

///|
fn Reader::prepare(self : Reader, shard_index : Int32, row : Int32) -> Unit {
  let block_size = self.plan.settings.block_size
  let block = row / block_size
  let start = block * block_size
  if self.shard_index == shard_index && self.start == start {
    return
  }
  let shard = self.plan.order.shards[shard_index]
  let size = (shard.rows - start).min(block_size)
  let stream = mix(
    self.plan.key ^ mix(0x27d4eb2dU + shard_index.reinterpret_as_uint()),
  )
  let key = mix(stream + block.reinterpret_as_uint())
  let forward = permutation(size, key)
  let inverse = Array::make(size, 0)
  for i, offset in forward {
    inverse[offset] = i
  }
  self.start = start
  self.shard_index = shard_index
  self.rows = forward
  self.inverse = inverse
}

///|
/// Resolve a logical epoch position. A row always belongs to the same local
/// block as the corresponding position within its shuffled shard.
pub fn Reader::at(self : Reader, index : Int64) -> Sample? {
  let order = self.plan.order
  if index < 0L || index >= order.count {
    return None
  }
  let n = locate(order.ends, index)
  let shard = order.shards[n]
  let within = (index - (order.ends[n] - shard.rows.to_int64())).to_int()
  self.prepare(n, within)
  Some({ shard: shard.id, row: self.start + self.rows[within - self.start], })
}

///|
/// Resolve an input sample to its unique shuffled position, with no scan.
pub fn Reader::position(self : Reader, sample : Sample) -> Int64? {
  let order = self.plan.order
  guard order.by_id.get(sample.shard) is Some(n) else { return None }
  let rows = order.shards[n].rows
  guard sample.row >= 0 && sample.row < rows else { return None }
  self.prepare(n, sample.row)
  let within = self.start + self.inverse[sample.row - self.start]
  Some(order.ends[n] - (rows - within).to_int64())
}
