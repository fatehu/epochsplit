///|
test "empty shards at every boundary carry no rows" {
  let rows : Array[@epochsplit.Shard] = [
    { id: "empty", rows: 0, },
    { id: "west", rows: 2, },
    { id: "boundary", rows: 0, },
    { id: "east", rows: 3, },
    { id: "end", rows: 0, },
  ]
  let m = @epochsplit.manifest(rows)
  rows[1] = { id: "changed", rows: 99, }
  assert_eq(m.count, 5L)
  assert_eq(m.at(-1L), None)
  assert_eq(m.at(2L), Some({ shard: "east", row: 0, }))
  assert_eq(m.at(5L), None)
  for p in 0..<5 {
    guard m.at(p.to_int64()) is Some(row) else { fail("lost row") }
    assert_eq(m.position(row), Some(p.to_int64()))
  }
  assert_eq(m.position({ shard: "west", row: 2, }), None)
  assert_eq(m.position({ shard: "missing", row: 0, }), None)
  assert_eq(m.position({ shard: "end", row: 0, }), None)
}

///|
test "offsets exceed signed 32-bit row numbers without expanding the dataset" {
  let m = @epochsplit.manifest([
    { id: "a", rows: 2147483647, },
    { id: "b", rows: 2147483647, },
  ])
  assert_eq(m.count, 4294967294L)
  assert_eq(m.at(4294967293L), Some({ shard: "b", row: 2147483646, }))
  assert_eq(m.position({ shard: "b", row: 27, }), Some(2147483674L))
}

///|
test "reject ambiguous identifiers and negative lengths before indexing" {
  let dup = Ok(
    @epochsplit.manifest([{ id: "a", rows: 2, }, { id: "a", rows: 0, }]),
  ) catch {
    e => Err(e)
  }
  let negative = Ok(@epochsplit.manifest([{ id: "bad", rows: -1, }])) catch {
    e => Err(e)
  }
  let blank = Ok(@epochsplit.manifest([{ id: " ", rows: 2, }])) catch {
    e => Err(e)
  }
  assert_true(dup is Err(@epochsplit.DuplicateId("a")))
  assert_true(negative is Err(@epochsplit.NegativeRows("bad", -1)))
  assert_true(blank is Err(@epochsplit.BlankId(0)))
  assert_eq(@epochsplit.manifest([]).at(0L), None)
}
