///|
/// The middle worker fails after its neighbors have persisted their results.
/// Resume in a new coordinator, with two workers instead of three.
fn demonstrate() -> Unit raise {
  let data = @es.manifest([{ id: "west", rows: 5, }, { id: "east", rows: 8, }])
  let plan = @es.plan(data, {
    revision: "example-v1",
    seed: 42U,
    epoch: 2,
    block_size: 4,
    global_batch: 8,
  })
  let owner = plan.begin().coordinator()
  guard owner.dispatch(3) is Some(initial) else { return }
  for t in initial.tasks {
    println(
      "rank " +
      t.rank.to_string() +
      " receives " +
      ToJson::to_json(t.runs).stringify(),
    )
  }
  ignore(owner.confirm(initial, 2))
  ignore(owner.confirm(initial, 0))
  let checkpoint = owner.snapshot().save()
  println("durable " + checkpoint)
  let resumed = plan.restore(checkpoint).coordinator()
  let reader = plan.reader()
  while resumed.dispatch(2) is Some(wave) {
    println("batch " + wave.batch.number.to_string())
    for t in wave.tasks {
      for index in t.positions() {
        guard reader.at(index) is Some(sample) else {
          fail("assigned position outside the manifest")
        }
        println(
          "  rank " +
          t.rank.to_string() +
          " reads " +
          sample.shard +
          "/" +
          sample.row.to_string() +
          " at " +
          index.to_string(),
        )
      }
      // In an application, wait for the durable write before confirming.
      ignore(resumed.confirm(wave, t.rank))
    }
  }
  println(
    "complete " +
    resumed.snapshot().count.to_string() +
    "/" +
    data.count.to_string(),
  )
}

///|
fn main {
  demonstrate() catch {
    e => abort(e.to_string())
  }
}
