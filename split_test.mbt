///|
test "ranks cover all and only the holes in order with at most one row of imbalance" {
  let p = @epochsplit.plan(training(), standard())
    .begin()
    .record({ start: 2L, end: 3L, })
    .record({ start: 4L, end: 5L, })
    .record({ start: 6L, end: 7L, })
  guard p.next() is Some(b) else { fail("missing batch") }
  for world in 1..<17 {
    let tasks = b.split(world)
    assert_eq(tasks.length(), world)
    let actual = []
    for i, t in tasks {
      assert_eq(i, t.rank)
      assert_true(t.count == 5 / world || t.count == 5 / world + 1)
      let start = actual.length()
      for value in t.positions() {
        actual.push(value)
      }
      assert_eq(actual.length() - start, t.count)
    }
    assert_eq(actual, [0L, 1L, 3L, 5L, 7L])
  }
}

///|
test "invalid topologies are explicit errors" {
  guard @epochsplit.plan(training(), standard()).begin().next() is Some(b) else {
    fail("empty")
  }
  for w in [-1, 0, 65537] {
    let result = Ok(b.split(w)) catch { e => Err(e) }
    assert_true(result is Err(@epochsplit.InvalidWorld(_)))
  }
}

///|
test "the first samples of a billion-row task can be read lazily" {
  let p = @epochsplit.plan(
    @epochsplit.manifest([{ id: "one", rows: 2147483647, }]),
    { ..standard(), global_batch: 2147483647, },
  ).begin()
  guard p.next() is Some(b) else { fail("empty") }
  let tasks = b.split(2)
  assert_eq(tasks[0].count, 1073741824)
  assert_eq(tasks[1].count, 1073741823)
  assert_eq(tasks[1].positions().take(3).collect(), [
    1073741824L, 1073741825L, 1073741826L,
  ])
}
