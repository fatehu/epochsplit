///|
/// Work left inside one original global batch. The final batch may be shorter.
#derive(Debug, Eq, ToJson)
pub struct Batch {
  number : Int64
  window : Run
  pending : ReadOnlyArray[Run]
  count : Int32
}

///|
/// Stay on the first unfinished batch. Completed holes inside it never
/// cause samples from the next batch to be pulled forward.
pub fn Progress::next(self : Progress) -> Batch? {
  let cursor = self.cursor()
  if cursor == self.plan.manifest.count {
    return None
  }
  let width = self.plan.settings.global_batch.to_int64()
  let number = cursor / width
  let start = number * width
  let end = (start + width).min(self.plan.manifest.count)
  let mut pos = cursor
  let mut count = 0L
  let pending : Array[Run] = []
  for run in self.done {
    if run.end <= pos {
      continue
    }
    if run.start >= end {
      break
    }
    if run.start > pos {
      pending.push({ start: pos, end: run.start, })
      count += run.start - pos
    }
    pos = run.end
  }
  if pos < end {
    pending.push({ start: pos, end, })
    count += end - pos
  }
  Some({
    number,
    window: { start, end, },
    pending: ReadOnlyArray::from_array(pending),
    count: count.to_int(),
  })
}
