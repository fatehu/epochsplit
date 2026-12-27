///|
/// A dispatch ticket belongs to exactly one coordinator and one attempt.
/// Keep it on the coordinator while its tasks are in flight.
pub struct Wave {
  batch : Batch
  tasks : ReadOnlyArray[Task]
  priv token : Ref[Bool]
  priv plan : Plan
}

///|
/// Serialize calls on the owning event loop. Only durable confirmations
/// change the immutable snapshot.
struct Coordinator {
  mut progress : Progress
  mut active : Wave?
}

///|
#derive(Debug, Eq)
pub suberror ReceiptError {
  StaleWave
  InvalidRank(Int32)
}

///|
/// Start cleanly from any durable snapshot. Tickets cannot cross a restart.
pub fn Progress::coordinator(self : Progress) -> Coordinator {
  { progress: self, active: None, }
}

///|
/// Read the current immutable snapshot. In-flight work is excluded.
pub fn Coordinator::snapshot(self : Coordinator) -> Progress {
  self.progress
}

///|
/// Cancel previous assignments and repartition the first unfinished batch.
/// An invalid topology leaves the current tickets live.
pub fn Coordinator::dispatch(
  self : Coordinator,
  world : Int32,
) -> Wave? raise SplitError {
  guard world > 0 && world <= 65536 else { raise InvalidWorld(world) }
  guard self.progress.next() is Some(batch) else {
    self.active = None
    return None
  }
  let tasks = batch.split(world)
  let wave = Wave::{
    batch,
    tasks,
    plan: self.progress.plan,
    token: Ref(false),
  }
  self.active = Some(wave)
  Some(wave)
}

///|
/// Confirm a whole rank after its results are durable. Return newly counted
/// rows. Repeated delivery in the same wave and idle ranks add zero.
pub fn Coordinator::confirm(
  self : Coordinator,
  wave : Wave,
  rank : Int32,
) -> Int32 raise ReceiptError {
  guard self.active is Some(active) && physical_equal(active.token, wave.token) else {
    raise StaleWave
  }
  guard rank >= 0 && rank < active.tasks.length() else {
    raise InvalidRank(rank)
  }
  let task = active.tasks[rank]
  if task.count == 0 || self.progress.contains(task.runs[0].start) {
    return 0
  }
  self.progress = self.progress.merge(task.runs)
  task.count
}
