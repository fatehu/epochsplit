///|
test "round trip across short final blocks and nonsequential access" {
  for size in [1, 2, 3, 4, 7, 31, 65536] {
    let plan = @epochsplit.plan(training(), { ..standard(), block_size: size, })
    let r = plan.reader()
    let s = plan.reader()
    let unshuffled = @epochsplit.manifest(plan.shard_order()[:])
    let mut seen = 0
    for i in 0..<22 {
      let pos = (i * 13 % 22).to_int64()
      guard r.at(pos) is Some(sample) else { fail("out of range") }
      assert_eq(s.position(sample), Some(pos))
      assert_eq(r.position(sample), Some(pos))
      guard unshuffled.at(pos) is Some(original) else { fail("lost row") }
      assert_eq(original.shard, sample.shard)
      assert_eq(original.row / size, sample.row / size)
      seen += 1
    }
    assert_eq(seen, 22)
  }
}

///|
test "read either end of a multibillion-row dataset" {
  let ds = @epochsplit.manifest([
    { id: "a", rows: 2147483647, },
    { id: "b", rows: 2147483647, },
  ])
  let plan = @epochsplit.plan(ds, {
    ..standard(),
    seed: 4294967295U,
    block_size: 65536,
  })
  let r = plan.reader()
  for pos in [0L, 65535L, 2147483646L, 2147483647L, 4294967293L] {
    guard r.at(pos) is Some(sample) else { fail("lost input") }
    assert_eq(r.position(sample), Some(pos))
  }
  assert_eq(r.at(-1L), None)
  assert_eq(r.at(4294967294L), None)
  assert_eq(r.position({ shard: "!", row: 0, }), None)
  assert_eq(r.position({ shard: "a", row: -1, }), None)
  assert_eq(r.position({ shard: "b", row: 2147483647, }), None)
}

///|
test "freeze the first logical epoch as a portable test vector" {
  let r = @epochsplit.plan(training(), standard()).reader()
  let ids = []
  for i in 0..<22 {
    guard r.at(i.to_int64()) is Some(s) else { fail("missing") }
    ids.push(s.shard + s.row.to_string())
  }
  assert_eq(
    ids.join(","),
    "t1,t0,t2,t3,r0,p0,p2,p1,p5,p3,p4,p6,s0,s2,s1,s3,s4,s5,s6,s7,s8,s9",
  )
}
