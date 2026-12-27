///|
test "contiguous reads scatter physical rows back to logical order across pages" {
  let plan = @epochsplit.plan(training(), { ..standard(), global_batch: 22, })
  let c = plan
    .begin()
    .record({ start: 2L, end: 4L, })
    .record({ start: 6L, end: 7L, })
    .coordinator()
  guard c.dispatch(2) is Some(w) else { fail("no work") }
  for task in w.tasks {
    for limit in [1, 2, 5, 64] {
      let logical = task.positions().collect()
      let mut offset = 0
      let reader = plan.reader()
      while offset < logical.length() {
        let page = w.reads(task.rank, offset, limit)
        let restored : Array[@epochsplit.Sample?] = Array::make(
          page.count,
          None,
        )
        for slice in page.slices {
          for i, slot in slice.slots {
            assert_true(restored[slot] is None)
            restored[slot] = Some({ shard: slice.shard, row: slice.first + i, })
          }
        }
        for i, found in restored {
          assert_eq(found, reader.at(logical[offset + i]))
        }
        offset += page.count
        if offset == logical.length() {
          assert_eq(page.next, None)
        } else {
          assert_eq(page.next, Some(offset))
        }
      }
      assert_eq(w.reads(task.rank, offset, limit).count, 0)
    }
  }
}

///|
test "one full epoch coalesces to one slice per nonempty shard" {
  let c = @epochsplit.plan(training(), { ..standard(), global_batch: 22, })
    .begin()
    .coordinator()
  guard c.dispatch(1) is Some(w) else { fail("no work") }
  let page = w.reads(0, 0, 22)
  assert_eq(page.slices.length(), 4)
  assert_eq(page.slices[0].shard, "p")
  assert_eq(page.slices[0].first, 0)
  assert_eq(page.slices[0].slots.length(), 7)
  for args in [(2, 0, 1), (0, -1, 1), (0, 23, 1), (0, 0, 0), (0, 0, 65537)] {
    let result = Ok(w.reads(args.0, args.1, args.2)) catch { e => Err(e) }
    assert_true(result is Err(_))
  }
}

///|
test "late page lookup skips a billion positions without enumerating them" {
  let ds = @epochsplit.manifest([{ id: "a", rows: 2147483647, }])
  let c = @epochsplit.plan(ds, {
      ..standard(),
      global_batch: 2147483647,
      block_size: 1,
    })
    .begin()
    .coordinator()
  guard c.dispatch(1) is Some(w) else { fail("empty") }
  let page = w.reads(0, 2147483644, 65536)
  assert_eq(page.count, 3)
  assert_eq(page.slices[0].first, 2147483644)
  assert_eq(page.next, None)
}
