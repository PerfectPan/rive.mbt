///|
/// Upstream v2 little-endian gamepad batch protocol constants
/// (`include/rive/input/gamepad_batch.hpp`).
const GAMEPAD_BATCH_WIRE_VERSION : UInt32 = 2U

///|
const GAMEPAD_MAX_BUTTONS : Int32 = 32

///|
const GAMEPAD_MAX_AXES : Int32 = 16

///|
const GAMEPAD_MAX_DEVICES : Int32 = 64

///|
const GAMEPAD_MAX_BATCH_BYTES : Int32 = 65536

///|
const GAMEPAD_MAX_BATCH_RECORDS : Int32 = 1024

///|
/// A filter attached to a `ListenerInputTypeGamepad` (973).
/// Mirrors `GamepadInput` (974) using full `UInt32` wire fields:
/// - `kind` (1021): 0 = button, 1 = axis, 2 = connected, 3 = disconnected
/// - `mapping` (1018): 0 = standard W3C slot, 1 = raw index
/// - `input_index` (1019): button or axis slot index
/// - `button_phase` (1020): bit 0 = down (>= 0.5), bit 1 = up (< 0.5); default 1
priv struct GamepadInputSpec {
  kind : UInt32
  mapping : UInt32
  input_index : UInt32
  button_phase : UInt32
}

///|
priv struct GamepadChange {
  kind : Int32 // 0 = button, 1 = axis
  index : Int32
  value : Double
}

///|
priv struct GamepadSnapshot {
  device_id : Int32
  mapping : Int32 // 0 = standard, 1 = unknown
  mut button_mask : UInt64
  button_values : Array[Double]
  axes : Array[Double]
}

///|
priv enum GamepadRecord {
  GpRecConnected(GamepadSnapshot)
  GpRecUpdate(Int32, Array[GamepadChange])
  GpRecDisconnected(Int32)
}

///|
/// Per-player tracked gamepad snapshots. Never shared across players or
/// retained across artboard re-selection.
priv struct GamepadState {
  devices : Map[Int32, GamepadSnapshot]
}

///|
fn GamepadState::new() -> GamepadState {
  { devices: Map([]), }
}

///|
fn recompute_button_mask(snap : GamepadSnapshot) -> Unit {
  let mut mask : UInt64 = 0UL
  for i, v in snap.button_values {
    if i < 64 && v >= 0.5 {
      mask = mask | (1UL << i)
    }
  }
  snap.button_mask = mask
}

///|
fn GamepadSnapshot::clone(self : GamepadSnapshot) -> GamepadSnapshot {
  {
    device_id: self.device_id,
    mapping: self.mapping,
    button_mask: self.button_mask,
    button_values: self.button_values.copy(),
    axes: self.axes.copy(),
  }
}

///|
fn GamepadSnapshot::button_value_at(
  self : GamepadSnapshot,
  index : UInt32,
) -> Double {
  if index < self.button_values.length().reinterpret_as_uint() {
    self.button_values[index.reinterpret_as_int()]
  } else {
    0.0
  }
}

///|
fn GamepadSnapshot::axis_value_at(
  self : GamepadSnapshot,
  index : UInt32,
) -> Double {
  if index < self.axes.length().reinterpret_as_uint() {
    self.axes[index.reinterpret_as_int()]
  } else {
    0.0
  }
}

///|
fn apply_gamepad_change(snap : GamepadSnapshot, ch : GamepadChange) -> Bool {
  if ch.kind == 0 {
    if ch.index < 0 || ch.index >= GAMEPAD_MAX_BUTTONS {
      return false
    }
    while snap.button_values.length() <= ch.index {
      snap.button_values.push(0.0)
    }
    snap.button_values[ch.index] = ch.value
    recompute_button_mask(snap)
    true
  } else if ch.kind == 1 {
    if ch.index < 0 || ch.index >= GAMEPAD_MAX_AXES {
      return false
    }
    while snap.axes.length() <= ch.index {
      snap.axes.push(0.0)
    }
    snap.axes[ch.index] = ch.value
    true
  } else {
    false
  }
}

///|
priv struct GamepadWireReader {
  data : Bytes
  mut pos : Int32
}

///|
fn GamepadWireReader::read_u8(self : GamepadWireReader) -> Int32? {
  if self.pos >= self.data.length() {
    return None
  }
  let v = self.data[self.pos].to_int()
  self.pos += 1
  Some(v)
}

///|
fn GamepadWireReader::read_u32_le(self : GamepadWireReader) -> UInt32? {
  if self.pos + 4 > self.data.length() {
    return None
  }
  let b0 = self.data[self.pos].to_uint()
  let b1 = self.data[self.pos + 1].to_uint()
  let b2 = self.data[self.pos + 2].to_uint()
  let b3 = self.data[self.pos + 3].to_uint()
  self.pos += 4
  Some(b0 | (b1 << 8) | (b2 << 16) | (b3 << 24))
}

///|
fn GamepadWireReader::read_i32_le(self : GamepadWireReader) -> Int32? {
  match self.read_u32_le() {
    Some(u) => Some(u.reinterpret_as_int())
    None => None
  }
}

///|
fn GamepadWireReader::read_finite_f32_le(self : GamepadWireReader) -> Double? {
  match self.read_u32_le() {
    Some(bits) => {
      let v = Float::reinterpret_from_uint(bits).to_double()
      if v.is_finite() {
        Some(v)
      } else {
        None
      }
    }
    None => None
  }
}

///|
/// Parse and validate a complete v2 little-endian gamepad batch in a single
/// pass before mutating any device snapshot or dispatching any listener.
/// Returns `None` on wrong version, truncated payload, unknown record/change
/// kind, out-of-range button/axis counts or indices, non-finite float32 values,
/// device/record cap overflow, or updates targeting an unconnected device.
fn parse_and_validate_gamepad_batch(
  data : Bytes,
  existing : Map[Int32, GamepadSnapshot],
) -> Array[GamepadRecord]? {
  let len = data.length()
  if len < 4 || len > GAMEPAD_MAX_BATCH_BYTES {
    return None
  }
  let reader : GamepadWireReader = { data, pos: 0, }
  guard reader.read_u32_le() is Some(version) &&
    version == GAMEPAD_BATCH_WIRE_VERSION else {
    return None
  }
  let sim_connected : Set[Int32] = Set([])
  for id, _ in existing {
    sim_connected.insert(id)
  }
  let records : Array[GamepadRecord] = []
  while reader.pos < len {
    if records.length() >= GAMEPAD_MAX_BATCH_RECORDS {
      return None
    }
    guard reader.read_u8() is Some(rec_type) else { return None }
    match rec_type {
      0 => {
        guard reader.read_i32_le() is Some(device_id) else { return None }
        guard reader.read_u8() is Some(mapping_byte) else { return None }
        guard reader.read_u8() is Some(n_buttons) else { return None }
        guard reader.read_u8() is Some(n_axes) else { return None }
        guard reader.read_u8() is Some(_) else { return None } // alignment pad
        if n_buttons < 0 ||
          n_buttons > GAMEPAD_MAX_BUTTONS ||
          n_axes < 0 ||
          n_axes > GAMEPAD_MAX_AXES {
          return None
        }
        if !sim_connected.contains(device_id) &&
          sim_connected.length() >= GAMEPAD_MAX_DEVICES {
          return None
        }
        let button_values : Array[Double] = []
        for _ in 0..<n_buttons {
          guard reader.read_finite_f32_le() is Some(v) else { return None }
          button_values.push(v)
        }
        let axes : Array[Double] = []
        for _ in 0..<n_axes {
          guard reader.read_finite_f32_le() is Some(v) else { return None }
          axes.push(v)
        }
        let snap : GamepadSnapshot = {
          device_id,
          mapping: if mapping_byte == 0 {
            0
          } else {
            1
          },
          button_mask: 0UL,
          button_values,
          axes,
        }
        recompute_button_mask(snap)
        sim_connected.insert(device_id)
        records.push(GpRecConnected(snap))
      }
      1 => {
        guard reader.read_i32_le() is Some(device_id) else { return None }
        guard reader.read_u8() is Some(n_changes) else { return None }
        if !sim_connected.contains(device_id) {
          return None
        }
        let changes : Array[GamepadChange] = []
        for _ in 0..<n_changes {
          guard reader.read_u8() is Some(ch_kind) else { return None }
          guard reader.read_u8() is Some(ch_index) else { return None }
          guard reader.read_finite_f32_le() is Some(fval) else { return None }
          if ch_kind == 0 {
            if ch_index < 0 || ch_index >= GAMEPAD_MAX_BUTTONS {
              return None
            }
          } else if ch_kind == 1 {
            if ch_index < 0 || ch_index >= GAMEPAD_MAX_AXES {
              return None
            }
          } else {
            return None
          }
          changes.push({ kind: ch_kind, index: ch_index, value: fval, })
        }
        records.push(GpRecUpdate(device_id, changes))
      }
      2 => {
        guard reader.read_i32_le() is Some(device_id) else { return None }
        sim_connected.remove(device_id)
        records.push(GpRecDisconnected(device_id))
      }
      _ => return None
    }
  }
  Some(records)
}
