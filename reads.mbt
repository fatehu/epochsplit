///|
/// Read slots.length contiguous rows from this shard at first. Place the
/// i-th row into slots[i] of the returned page to restore logical order.
#derive(Debug, Eq, ToJson)
pub struct Slice {
  shard : String
  first : Int32
  slots : ReadOnlyArray[Int32]
}

///|
/// A bounded storage request. Offsets count samples within a single rank.
#derive(Debug, Eq, ToJson)
pub struct ReadPage {
  offset : Int32
  count : Int32
  slices : ReadOnlyArray[Slice]
  next : Int32?
}

///|
#derive(Debug, Eq)
pub suberror ReadError {
  InvalidOffset(Int32)
  InvalidLimit(Int32)
  InvalidPosition(Int64)
}

///|
priv struct RequestRow {
  sample : Sample
  slot : Int32
}

///|
/// Coalesce contiguous physical reads without changing consumption order.
/// Seek through runs by their lengths before resolving individual samples.
pub fn Wave::reads(
  self : Wave,
  rank : Int32,
  offset : Int32,
  limit : Int32,
) -> ReadPage raise {
  guard rank >= 0 && rank < self.tasks.length() else { raise InvalidRank(rank) }
  let task = self.tasks[rank]
  guard offset >= 0 && offset <= task.count else { raise InvalidOffset(offset) }
  guard limit > 0 && limit <= 65536 else { raise InvalidLimit(limit) }
  let count = limit.min(task.count - offset)
  let reader = self.plan.reader()
  let rows : Array[RequestRow] = []
  let mut skip = offset.to_int64()
  for run in task.runs {
    if rows.length() == count {
      break
    }
    let length = run.end - run.start
    if skip >= length {
      skip -= length
      continue
    }
    let mut pos = run.start + skip
    skip = 0L
    while pos < run.end && rows.length() < count {
      guard reader.at(pos) is Some(sample) else { raise InvalidPosition(pos) }
      rows.push({ sample, slot: rows.length(), })
      pos += 1L
    }
  }
  rows.sort_by(fn(a, b) {
    let order = a.sample.shard.compare(b.sample.shard)
    if order == 0 {
      a.sample.row.compare(b.sample.row)
    } else {
      order
    }
  })
  let slices : Array[Slice] = []
  let mut i = 0
  while i < count {
    let first = rows[i].sample
    let slots = [rows[i].slot]
    i += 1
    while i < count &&
          rows[i].sample.shard == first.shard &&
          rows[i].sample.row == first.row + slots.length() {
      slots.push(rows[i].slot)
      i += 1
    }
    slices.push({
      shard: first.shard,
      first: first.row,
      slots: ReadOnlyArray::from_array(slots),
    })
  }
  let next = if offset + count < task.count {
    Some(offset + count)
  } else {
    None
  }
  { offset, count, slices: ReadOnlyArray::from_array(slices), next, }
}
