///|
test "partial success resumes into a different topology without crossing a batch" {
  let c = @epochsplit.plan(training(), standard()).begin().coordinator()
  guard c.dispatch(3) is Some(a) else { fail("empty wave") }
  let prefix = c.snapshot()
  assert_eq(c.confirm(a, 2), 2)
  assert_eq(c.confirm(a, 0), 3)
  assert_eq(c.confirm(a, 2), 0)
  assert_eq(prefix.count, 0L)
  guard c.dispatch(2) is Some(b) else { fail("no remaining work") }
  assert_eq(b.batch.number, 0L)
  assert_eq(b.tasks[0].positions().collect(), [3L, 4L])
  assert_eq(b.tasks[1].positions().collect(), [5L])
  let stale = Ok(c.confirm(a, 1)) catch { e => Err(e) }
  assert_true(stale is Err(@epochsplit.StaleWave))
  assert_eq(c.confirm(b, 1), 1)
  assert_eq(c.confirm(b, 0), 2)
  assert_eq(c.snapshot().count, 8L)
  guard c.dispatch(2) is Some(d) else { fail("no next batch") }
  assert_eq(d.batch.number, 1L)
}

///|
test "identical plans from other coordinators do not share dispatch tickets" {
  let p = @epochsplit.plan(training(), standard()).begin()
  let c = p.coordinator()
  let d = p.coordinator()
  guard c.dispatch(2) is Some(w) else { fail("empty") }
  guard d.dispatch(2) is Some(_) else { fail("empty") }
  let foreign = Ok(d.confirm(w, 0)) catch { e => Err(e) }
  assert_true(foreign is Err(@epochsplit.StaleWave))
  assert_eq(d.snapshot().count, 0L)
  for rank in [-1, 2] {
    let invalid = Ok(c.confirm(w, rank)) catch { e => Err(e) }
    assert_true(invalid is Err(@epochsplit.InvalidRank(_)))
  }
  let bad = Ok(c.dispatch(0)) catch { e => Err(e) }
  assert_true(bad is Err(@epochsplit.InvalidWorld(0)))
  assert_eq(c.confirm(w, 0), 4)
}

///|
test "idle workers add nothing and the final ticket expires on completion" {
  let c = @epochsplit.plan(training(), standard())
    .begin()
    .record({ start: 0L, end: 21L, })
    .coordinator()
  guard c.dispatch(4) is Some(w) else { fail("empty") }
  assert_eq(c.confirm(w, 1), 0)
  assert_eq(c.confirm(w, 0), 1)
  assert_true(c.dispatch(4) is None)
  let late = Ok(c.confirm(w, 0)) catch { e => Err(e) }
  assert_true(late is Err(@epochsplit.StaleWave))
}
