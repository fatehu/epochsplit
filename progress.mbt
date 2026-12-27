///|
/// A half-open interval of logical epoch positions.
#derive(Debug, Eq, ToJson, FromJson)
pub(all) struct Run {
  start : Int64
  end : Int64
}

///|
/// Invalid intervals are never clipped or silently discarded.
#derive(Debug, Eq)
pub suberror RunError {
  InvalidRun(Run)
}

///|
/// Durable progress as ascending, maximal, non-overlapping intervals.
/// Older snapshots are safe to hold while a new one is constructed.
#derive(Debug)
pub struct Progress {
  plan : Plan
  done : ReadOnlyArray[Run]
  count : Int64
}

///|
/// Initially every sample is pending.
pub fn Plan::begin(self : Plan) -> Progress {
  { plan: self, done: ReadOnlyArray::from_array([]), count: 0L, }
}

///|
/// Number of logical positions without a durable receipt.
pub fn Progress::remaining(self : Progress) -> Int64 {
  self.plan.manifest.count - self.count
}

///|
/// First hole, or the end of the epoch if it is complete.
pub fn Progress::cursor(self : Progress) -> Int64 {
  if self.done.length() > 0 && self.done[0].start == 0L {
    self.done[0].end
  } else {
    0L
  }
}

///|
/// Membership lookup. An out-of-epoch position is never marked complete.
pub fn Progress::contains(self : Progress, index : Int64) -> Bool {
  let mut lo = 0
  let mut hi = self.done.length()
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    if self.done[mid].end <= index {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  lo < self.done.length() && self.done[lo].start <= index
}

///|
/// The caller provides pre-validated, ascending, disjoint additions.
/// The two-way merge also collapses touching boundaries.
fn Progress::merge(self : Progress, additions : ReadOnlyArray[Run]) -> Progress {
  let prev = self.done
  let out : Array[Run] = []
  let mut i = 0
  let mut j = 0
  let mut count = 0L
  while i < prev.length() || j < additions.length() {
    let next = if j == additions.length() ||
      (i < prev.length() && prev[i].start <= additions[j].start) {
      i += 1
      prev[i - 1]
    } else {
      j += 1
      additions[j - 1]
    }
    let last = out.length() - 1
    if last >= 0 && next.start <= out[last].end {
      if next.end > out[last].end {
        count += next.end - out[last].end
        out[last] = { start: out[last].start, end: next.end, }
      }
    } else {
      count += next.end - next.start
      out.push(next)
    }
  }
  { plan: self.plan, done: ReadOnlyArray::from_array(out), count, }
}

///|
/// Record a known durable range. For worker results prefer a coordinator,
/// which also checks receipt ownership. Replaying a range is idempotent.
pub fn Progress::record(self : Progress, run : Run) -> Progress raise RunError {
  guard run.start >= 0L &&
    run.start < run.end &&
    run.end <= self.plan.manifest.count else {
    raise InvalidRun(run)
  }
  self.merge(ReadOnlyArray::from_array([run]))
}
