///|
test "holes preserve batch boundaries instead of pulling new samples in" {
  let p = @epochsplit.plan(training(), standard())
    .begin()
    .record({ start: 2L, end: 4L, })
    .record({ start: 5L, end: 10L, })
  guard p.next() is Some(b) else { fail("missing batch") }
  assert_eq(b.number, 0L)
  assert_eq(b.count, 3)
  assert_eq(b.window, { start: 0L, end: 8L, })
  assert_eq(b.pending.length(), 2)
  assert_eq(b.pending[0], { start: 0L, end: 2L, })
  assert_eq(b.pending[1], { start: 4L, end: 5L, })
  let q = p.record({ start: 0L, end: 5L, })
  guard q.next() is Some(c) else { fail("missing next batch") }
  assert_eq(c.number, 1L)
  assert_eq(c.count, 6)
  assert_eq(c.pending[0], { start: 10L, end: 16L, })
}

///|
test "a short last batch is consumed without padding" {
  let p = @epochsplit.plan(training(), standard())
    .begin()
    .record({ start: 0L, end: 16L, })
  guard p.next() is Some(b) else { fail("missing tail") }
  assert_eq(b.number, 2L)
  assert_eq(b.count, 6)
  assert_eq(b.window, { start: 16L, end: 22L, })
  assert_eq(p.record(b.window).next(), None)
  assert_eq(
    @epochsplit.plan(@epochsplit.manifest([]), standard()).begin().next(),
    None,
  )
}

///|
test "large batch boundaries are computed in 64-bit space" {
  let m = @epochsplit.manifest([
    { id: "a", rows: 2147483647, },
    { id: "b", rows: 2147483647, },
  ])
  let p = @epochsplit.plan(m, { ..standard(), global_batch: 2147483647, })
    .begin()
    .record({ start: 0L, end: 2147483648L, })
  guard p.next() is Some(b) else { fail("missing tail") }
  assert_eq(b.window, { start: 2147483647L, end: 4294967294L, })
  assert_eq(b.count, 2147483646)
}
