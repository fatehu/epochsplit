///|
#derive(FromJson, ToJson)
priv struct Request {
  settings : @es.Settings
  shards : Array[@es.Shard]
  world : Int32
  confirm : Array[Int32]
  preview : Int32
  checkpoint : String?
}

///|
/// A fresh loss scenario. Confirm only ranks whose results are durable.
#export_name("example")
pub fn example() -> String {
  let req : Request = {
    settings: {
      revision: "fruit-2026-12",
      seed: 83U,
      epoch: 7,
      block_size: 5,
      global_batch: 12,
    },
    shards: [
      { id: "pear", rows: 10, },
      { id: "cherry", rows: 8, },
      { id: "lime", rows: 11, },
      { id: "kiwi", rows: 7, },
    ],
    world: 3,
    confirm: [0, 2],
    preview: 64,
    checkpoint: None,
  }
  ToJson::to_json(req).stringify(indent=2)
}

///|
#derive(ToJson)
priv struct Draw {
  rank : Int32
  index : Int64
  sample : @es.Sample
}

///|
#derive(ToJson)
priv struct Report {
  total : Int64
  before : Int64
  after : Int64
  batch : @es.Batch?
  tasks : Array[@es.Task]
  draws : Array[Draw]
  added : Array[Int32]
  checkpoint : String
}

///|
fn run(text : String) -> Report raise {
  let raw = @json.parse(text, reject_duplicate_keys=true)
  let req : Request = @json.from_json(raw)
  guard raw == ToJson::to_json(req) else {
    fail("unexpected request field or encoding")
  }
  guard req.preview >= 0 && req.preview <= 4096 else {
    fail("preview must be in 0..4096")
  }
  guard req.world >= 1 && req.world <= 256 else {
    fail("world must be in 1..256")
  }
  guard req.confirm.length() <= 1024 else { fail("too many receipts") }
  let plan = @es.plan(@es.manifest(req.shards), req.settings)
  let prior = match req.checkpoint {
    None => plan.begin()
    Some(text) => plan.restore(text)
  }
  let c = prior.coordinator()
  let draws = []
  let added = []
  let tasks = []
  let batch = if c.dispatch(req.world) is Some(w) {
    let reader = plan.reader()
    for task in w.tasks {
      tasks.push(task)
      for pos in task.positions().take(req.preview - draws.length()) {
        guard reader.at(pos) is Some(sample) else {
          fail("position outside plan")
        }
        draws.push(Draw::{ rank: task.rank, index: pos, sample, })
      }
    }
    for rank in req.confirm {
      added.push(c.confirm(w, rank))
    }
    Some(w.batch)
  } else {
    guard req.confirm.is_empty() else { fail("no batch to confirm") }
    None
  }
  let result = c.snapshot()
  {
    total: plan.manifest.count,
    before: prior.count,
    after: result.count,
    batch,
    tasks,
    draws,
    added,
    checkpoint: result.save(),
  }
}

///|
/// A stateless JSON interface for one dispatch and its immediate confirmations.
/// To resume, pass the returned checkpoint string in the next request.
#export_name("step")
pub fn step(text : String) -> String {
  let report = run(text) catch {
    e => {
      let obj : Json = { "error": e.to_string() }
      return obj.stringify()
    }
  }
  ToJson::to_json(report).stringify()
}
