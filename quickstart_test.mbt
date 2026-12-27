///|
test "only the failed middle rank is reassigned" {
  let ds = @epochsplit.manifest([{ id: "train", rows: 13, }])
  let plan = @epochsplit.plan(ds, {
    revision: "train-v1",
    seed: 42U,
    epoch: 0,
    block_size: 4,
    global_batch: 8,
  })
  let c = plan.begin().coordinator()
  guard c.dispatch(3) is Some(w) else { fail("missing work") }
  assert_eq(c.confirm(w, 2), 2)
  assert_eq(c.confirm(w, 0), 3)
  let saved = c.snapshot().save()
  let next = plan.restore(saved).coordinator()
  guard next.dispatch(2) is Some(retry) else { fail("missing retry") }
  assert_eq(retry.tasks[0].positions().collect(), [3L, 4L])
  assert_eq(retry.tasks[1].positions().collect(), [5L])
  assert_eq(next.snapshot().remaining(), 8L)
}
