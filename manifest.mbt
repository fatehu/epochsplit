///|
/// Stable shard identity plus count of addressable rows. Empty shards are
/// represented explicitly so checkpoint comparisons retain the input layout.
#derive(Debug, Eq, ToJson, FromJson)
pub(all) struct Shard {
  id : String
  rows : Int32
}

///|
/// Row offsets are zero-based and local to a shard.
#derive(Debug, Eq, ToJson, FromJson)
pub(all) struct Sample {
  shard : String
  row : Int32
}

///|
/// An immutable prefix index. Positions are 64-bit even if every shard fits Int.
#derive(Debug)
pub struct Manifest {
  shards : ReadOnlyArray[Shard]
  count : Int64
  priv ends : ReadOnlyArray[Int64]
  priv by_id : Map[String, Int32]
}

///|
/// Input identifiers must be nonempty and unique. A zero-row shard is valid.
#derive(Debug, Eq)
pub suberror ManifestError {
  BlankId(Int32)
  DuplicateId(String)
  NegativeRows(String, Int32)
}

///|
/// Copy the caller's shard list into a checked random-access index.
pub fn manifest(shards : ArrayView[Shard]) -> Manifest raise ManifestError {
  let by_id : Map[String, Int32] = Map([])
  let ends = []
  let mut count = 0L
  for i, shard in shards {
    if shard.id.trim().is_empty() {
      raise BlankId(i)
    }
    if by_id.contains(shard.id) {
      raise DuplicateId(shard.id)
    }
    if shard.rows < 0 {
      raise NegativeRows(shard.id, shard.rows)
    }
    by_id[shard.id] = i
    count += shard.rows.to_int64()
    ends.push(count)
  }
  {
    shards: ReadOnlyArray::from_array(shards),
    count,
    ends: ReadOnlyArray::from_array(ends),
    by_id,
  }
}

///|
/// Find the first prefix strictly greater than index. This skips any
/// consecutive empty shards, including at the start of the manifest.
fn locate(ends : ReadOnlyArray[Int64], index : Int64) -> Int32 {
  let mut lo = 0
  let mut hi = ends.length()
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    if ends[mid] <= index {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  lo
}

///|
/// Resolve an unshuffled row index to a stable shard and local row.
pub fn Manifest::at(self : Manifest, index : Int64) -> Sample? {
  if index < 0L || index >= self.count {
    return None
  }
  let n = locate(self.ends, index)
  let shard = self.shards[n]
  let row = (index - (self.ends[n] - shard.rows.to_int64())).to_int()
  Some({ shard: shard.id, row, })
}

///|
/// Map a shard-local sample back to its index in the original manifest.
pub fn Manifest::position(self : Manifest, sample : Sample) -> Int64? {
  guard self.by_id.get(sample.shard) is Some(n) else { return None }
  let rows = self.shards[n].rows
  if sample.row < 0 || sample.row >= rows {
    return None
  }
  Some(self.ends[n] - (rows - sample.row).to_int64())
}
