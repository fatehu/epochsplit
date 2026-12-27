///|
test "round trip durable successes and repartition only the missing rows" {
  let plan = @epochsplit.plan(training(), { ..standard(), seed: 4294967295U, })
  let p = plan
    .begin()
    .record({ start: 4L, end: 7L, })
    .record({ start: 0L, end: 2L, })
  let raw = p.save()
  let q = plan.restore(" \n" + raw)
  assert_eq(q.count, 5L)
  assert_eq(q.done, p.done)
  assert_eq(q.save(), raw)
  let c = q.coordinator()
  guard c.dispatch(2) is Some(w) else { fail("missing work") }
  assert_eq(w.tasks[0].positions().collect(), [2L, 3L])
  assert_eq(w.tasks[1].positions().collect(), [7L])
}

///|
test "require the correct revision, settings and complete ordered manifest" {
  let p = @epochsplit.plan(training(), standard())
  let raw = p.begin().save()
  for
    cfg in [
      { ..standard(), seed: 0U, },
      { ..standard(), epoch: 5, },
      { ..standard(), global_batch: 4, },
      { ..standard(), revision: "v8", },
      { ..standard(), block_size: 2, },
    ] {
    let m = @epochsplit.plan(training(), cfg)
    let attempt = Ok(m.restore(raw)) catch { e => Err(e) }
    assert_true(attempt is Err(@epochsplit.SettingsChanged))
  }
  let reversed = @epochsplit.manifest([
    { id: "q", rows: 0, },
    { id: "p", rows: 7, },
    { id: "r", rows: 1, },
    { id: "s", rows: 10, },
    { id: "t", rows: 4, },
  ])
  let result = Ok(@epochsplit.plan(reversed, standard()).restore(raw)) catch {
    e => Err(e)
  }
  assert_true(result is Err(@epochsplit.ManifestChanged))
}

///|
test "reject hidden fields, invalid schemas and all non-canonical ranges" {
  let plan = @epochsplit.plan(training(), standard())
  let raw = plan.begin().save()
  let good = "{\"start\":\"1\",\"end\":\"3\"}"
  for
    runs in [
      "[{\"start\":\"-1\",\"end\":\"2\"}]",
      "[{\"start\":\"2\",\"end\":\"2\"}]",
      "[{\"start\":\"4\",\"end\":\"2\"}]",
      "[{\"start\":\"2\",\"end\":\"23\"}]",
      "[" + good + "," + good + "]",
      "[" + good + ",{\"start\":\"3\",\"end\":\"5\"}]",
      "[" + good + ",{\"start\":\"0\",\"end\":\"1\"}]",
      "[{\"start\":\"01\",\"end\":\"4\"}]",
    ] {
    let bad = raw.replace(old="\"done\":[]", new="\"done\":" + runs)
    let result = Ok(plan.restore(bad)) catch { e => Err(e) }
    assert_true(result is Err(_))
  }
  for
    bad in [
      raw.replace(old="\"done\":[]", new="\"done\":[],\"done\":[]"),
      raw.replace(old="\"done\":[]", new="\"done\":[],\"count\":11"),
      raw.replace(old="epochsplit/v1", new="epochsplit/v2"),
      raw.replace(old="\"epoch\":2", new="\"epoch\":2.5"),
      "null",
      "{",
      "[]",
    ] {
    let result = Ok(plan.restore(bad)) catch { e => Err(e) }
    assert_true(result is Err(_))
  }
}

///|
test "exact integer positions survive a cross-runtime wire round trip" {
  let ds = @epochsplit.manifest([
    { id: "a", rows: 2147483647, },
    { id: "b", rows: 2147483647, },
  ])
  let plan = @epochsplit.plan(ds, standard())
  let p = plan.begin().record({ start: 2147483646L, end: 4294967294L, })
  let raw = p.save()
  assert_true(raw.find("\"4294967294\"") is Some(_))
  assert_eq(plan.restore(raw).count, 2147483648L)
}
