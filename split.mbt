///|
/// A rank receives zero or more runs in logical order. A zero-count rank is idle.
#derive(Debug, Eq, ToJson)
pub struct Task {
  rank : Int32
  runs : ReadOnlyArray[Run]
  count : Int32
}

///|
/// The rank count is bounded because the result includes idle workers.
#derive(Debug, Eq)
pub suberror SplitError {
  InvalidWorld(Int32)
}

///|
/// Assign every remaining position exactly once within this batch. The
/// first count % world ranks receive one extra item.
pub fn Batch::split(
  self : Batch,
  world : Int32,
) -> ReadOnlyArray[Task] raise SplitError {
  guard world >= 1 && world <= 65536 else { raise InvalidWorld(world) }
  let base = self.count / world
  let extra = self.count % world
  let mut part = 0
  let mut start = self.pending[0].start
  let output : Array[Task] = []
  for rank in 0..<world {
    let count = base + (if rank < extra { 1 } else { 0 })
    let mut need = count.to_int64()
    let runs : Array[Run] = []
    while need > 0L {
      let part_end = self.pending[part].end
      let take = need.min(part_end - start)
      runs.push({ start, end: start + take, })
      need -= take
      start += take
      if start == part_end {
        part += 1
        if part < self.pending.length() {
          start = self.pending[part].start
        }
      }
    }
    output.push({ rank, runs: ReadOnlyArray::from_array(runs), count, })
  }
  ReadOnlyArray::from_array(output)
}

///|
/// Iterate lazily, including fragmented assignments. The iterator does not
/// allocate a batch-sized array and can be stopped early.
pub fn Task::positions(self : Task) -> Iter[Int64] {
  let mut part = 0
  let mut pos = if self.count > 0 { self.runs[0].start } else { 0L }
  Iter(fn() {
    if part == self.runs.length() {
      return None
    }
    let current = pos
    pos += 1L
    if pos == self.runs[part].end {
      part += 1
      if part < self.runs.length() {
        pos = self.runs[part].start
      }
    }
    Some(current)
  })
}
