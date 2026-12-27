///|
/// The caller supplies a stable dataset revision. Worker count is deliberately
/// absent so a change of topology does not change the logical epoch.
#derive(Debug, Eq, ToJson, FromJson)
pub(all) struct Settings {
  revision : String
  seed : UInt32
  epoch : Int32
  block_size : Int32
  global_batch : Int32
}

///|
#derive(Debug, Eq)
pub suberror SettingsError {
  MissingRevision
  NegativeEpoch
  InvalidBlockSize
  InvalidGlobalBatch
}

///|
/// A logical epoch. Permute shards first, then resolve local row blocks on demand.
#derive(Debug)
pub struct Plan {
  manifest : Manifest
  settings : Settings
  priv order : Manifest
  priv key : UInt32
}

///|
/// An integer permutation for reproducible sampling. Each xor-shift is
/// invertible and both multipliers are odd. All arithmetic is modulo 2^32.
fn mix(x : UInt32) -> UInt32 {
  let a = (x ^ (x >> 16)) * 0x7feb352dU
  let b = (a ^ (a >> 15)) * 0x846ca68bU
  b ^ (b >> 16)
}

///|
/// Fisher-Yates with a counter stream. Reject the incomplete residue classes
/// at the low end instead of assigning a larger share to small indices.
fn permutation(count : Int32, key : UInt32) -> Array[Int32] {
  let result = Array::makei(count, i => i)
  let mut state = key
  let mut i = count
  while i > 1 {
    let bound = i.reinterpret_as_uint()
    let threshold = (0U - bound) % bound
    state += 0x9e3779b9U
    let mut value = mix(state)
    while value < threshold {
      state += 0x9e3779b9U
      value = mix(state)
    }
    result.swap(i - 1, (value % bound).reinterpret_as_int())
    i -= 1
  }
  result
}

///|
/// Validate scheduling parameters and build the shuffled prefix index.
/// Block sizes from 1 through 65,536 are supported, including non-powers of two.
pub fn plan(input : Manifest, settings : Settings) -> Plan raise {
  guard !settings.revision.trim().is_empty() else { raise MissingRevision }
  guard settings.epoch >= 0 else { raise NegativeEpoch }
  guard settings.block_size > 0 && settings.block_size <= 65536 else {
    raise InvalidBlockSize
  }
  guard settings.global_batch > 0 else { raise InvalidGlobalBatch }
  let key = mix(settings.seed + mix(settings.epoch.reinterpret_as_uint()))
  let order = permutation(input.shards.length(), key)
  let shards = order.map(i => input.shards[i])
  { manifest: input, settings, order: manifest(shards), key, }
}

///|
/// IDs in logical order. Empty shards retain their place in the permutation.
pub fn Plan::shard_order(self : Plan) -> ReadOnlyArray[Shard] {
  self.order.shards
}
