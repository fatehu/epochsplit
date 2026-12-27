///|
test "duplicate, overlapping and out-of-order confirmations collapse" {
  let start = @epochsplit.plan(training(), standard()).begin()
  let q = start
    .record({ start: 10L, end: 15L, })
    .record({ start: 5L, end: 9L, })
    .record({ start: 0L, end: 3L, })
  let s = q.record({ start: 2L, end: 10L, }).record({ start: 4L, end: 5L, })
  assert_eq(start.remaining(), 22L)
  assert_eq(start.cursor(), 0L)
  assert_eq(q.count, 12L)
  assert_eq(q.cursor(), 3L)
  assert_eq(q.done.length(), 3)
  assert_eq(s.cursor(), 15L)
  assert_eq(s.done.length(), 1)
  assert_eq(s.count, 15L)
  assert_eq(s.record({ start: 0L, end: 15L, }).done, s.done)
  assert_eq(s.record({ start: 15L, end: 22L, }).remaining(), 0L)
  for i in -1..<23 {
    assert_eq(s.contains(i.to_int64()), i >= 0 && i < 15)
  }
}

///|
test "invalid confirmations leave the snapshot untouched" {
  let p = @epochsplit.plan(training(), standard()).begin()
  for
    r in (
      [
        { start: 1L, end: 1L, },
        { start: 1L, end: 0L, },
        { start: -1L, end: 1L, },
        { start: 0L, end: 23L, },
      ] : Array[@epochsplit.Run]) {
    let attempt = Ok(p.record(r)) catch { e => Err(e) }
    assert_true(attempt is Err(@epochsplit.InvalidRun(_)))
  }
  assert_eq(p.count, 0L)
}

///|
test "a large prefix takes a single interval" {
  let ds = @epochsplit.manifest([
    { id: "a", rows: 2147483647, },
    { id: "b", rows: 2147483647, },
  ])
  let p = @epochsplit.plan(ds, standard())
    .begin()
    .record({ start: 0L, end: 4294967290L, })
  assert_eq(p.remaining(), 4L)
  assert_eq(p.cursor(), 4294967290L)
  assert_eq(p.done.length(), 1)
}
