///|
/// Wire format v1 fixes the shuffle algorithm as well as the field schema.
/// Persist the complete shard layout so recovery can compare it directly.
#derive(ToJson, FromJson)
priv struct Checkpoint {
  format : String
  settings : Settings
  shards : Array[Shard]
  done : Array[Run]
}

///|
#derive(Debug, Eq)
pub suberror RecoveryError {
  UnknownFormat(String)
  UnexpectedFieldsOrEncoding
  SettingsChanged
  ManifestChanged
  NonCanonicalRuns(Int32)
}

///|
/// Encode a snapshot. Positions are decimal strings on the wire.
pub fn Progress::save(self : Progress) -> String {
  let state : Checkpoint = {
    format: "epochsplit/v1",
    settings: self.plan.settings,
    shards: self.plan.manifest.shards.iter().collect(),
    done: self.done.iter().collect(),
  }
  ToJson::to_json(state).stringify()
}

///|
/// Decode against the caller's expected plan. Counts are recomputed only
/// after checking every run. Receipt ownership is never serialized.
pub fn Plan::restore(self : Plan, text : StringView) -> Progress raise {
  let raw = @json.parse(text, reject_duplicate_keys=true)
  let state : Checkpoint = @json.from_json(raw)
  guard state.format == "epochsplit/v1" else {
    raise UnknownFormat(state.format)
  }
  guard ToJson::to_json(state) == raw else { raise UnexpectedFieldsOrEncoding }
  guard state.settings == self.settings else { raise SettingsChanged }
  guard state.shards[:] == self.manifest.shards[:] else {
    raise ManifestChanged
  }
  let mut previous = -1L
  let mut count = 0L
  for i, run in state.done {
    guard run.start > previous &&
      run.start < run.end &&
      run.end <= self.manifest.count else {
      raise NonCanonicalRuns(i)
    }
    count += run.end - run.start
    previous = run.end
  }
  { plan: self, done: ReadOnlyArray::from_array(state.done), count, }
}
