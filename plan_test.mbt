///|
fn standard() -> @epochsplit.Settings {
  { revision: "v7", seed: 42U, epoch: 2, block_size: 3, global_batch: 8, }
}

///|
fn training() -> @epochsplit.Manifest raise {
  @epochsplit.manifest([
    { id: "p", rows: 7, },
    { id: "q", rows: 0, },
    { id: "r", rows: 1, },
    { id: "s", rows: 10, },
    { id: "t", rows: 4, },
  ])
}

///|
test "shard ordering is stable across independently constructed manifests" {
  let p = @epochsplit.plan(training(), standard())
  let q = @epochsplit.plan(training(), { ..standard(), global_batch: 1, })
  assert_eq(p.shard_order(), q.shard_order())
  let next = @epochsplit.plan(training(), { ..standard(), epoch: 3, })
  assert_true(p.shard_order() != next.shard_order())
  assert_eq(
    @epochsplit.plan(@epochsplit.manifest([]), standard())
    .shard_order()
    .length(),
    0,
  )
}

///|
test "reject meaningless schedules before the first draw" {
  for
    cfg in [
      { ..standard(), revision: " ", },
      { ..standard(), epoch: -1, },
      { ..standard(), block_size: 0, },
      { ..standard(), block_size: 65537, },
      { ..standard(), global_batch: 0, },
    ] {
    let result = Ok(@epochsplit.plan(training(), cfg)) catch { e => Err(e) }
    assert_true(result is Err(_))
  }
}
