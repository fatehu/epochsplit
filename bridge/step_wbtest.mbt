///|
test "dispatch example and retry with one extra worker" {
  let report = run(example())
  assert_eq(report.total, 36L)
  assert_eq(report.after, 8L)
  assert_eq(report.draws.length(), 12)
  let req : Request = @json.from_json(@json.parse(example()))
  let next = {
    ..req,
    world: 4,
    confirm: [1, 1, 3],
    checkpoint: Some(report.checkpoint),
  }
  let again = run(ToJson::to_json(next).stringify())
  assert_eq(again.before, 8L)
  assert_eq(again.added, [1, 0, 1])
  assert_eq(again.after, 10L)
  assert_eq(again.draws.length(), 4)
  assert_eq(again.draws[0].index, 4L)
}

///|
test "report bad input without silently discarding an unknown field" {
  for
    invalid in [
      "{",
      "true",
      example().replace(old="\"world\": 3", new="\"world\": 0"),
      example().replace(old="\"preview\": 64", new="\"preview\": 4097"),
      example().replace(old="\"world\": 3", new="\"world\": 3,\"typo\": 1"),
    ] {
    assert_true(step(invalid).has_prefix("{\"error\":"))
  }
}
