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
/// A validated record is applied to a copy so all of its listeners see the
/// same final state, including when the same button changes twice.
fn GamepadSnapshot::updated(
  self : GamepadSnapshot,
  changes : Array[GamepadChange],
) -> GamepadSnapshot {
  let snap = {
    ..self,
    button_values: self.button_values.copy(),
    axes: self.axes.copy(),
  }
  for change in changes {
    let values = if change.kind == 0 { snap.button_values } else { snap.axes }
    while values.length() <= change.index {
      values.push(0.0)
    }
    values[change.index] = change.value
  }
  snap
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
  guard data.length() <= GAMEPAD_MAX_BATCH_BYTES &&
    data is [u32le(version), .. body] &&
    version == GAMEPAD_BATCH_WIRE_VERSION else {
    return None
  }
  let mut rest = body
  fn values(count : Int32) -> Array[Double]? {
    let numbers : Array[Double] = []
    for _ in 0..<count {
      guard rest is [u32le(bits), .. tail] else { return None }
      let value = Float::reinterpret_from_uint(bits).to_double()
      guard value.is_finite() else { return None }
      numbers.push(value)
      rest = tail
    }
    Some(numbers)
  }
  let connected = Set::from_iter(existing.keys())
  let records : Array[GamepadRecord] = []
  while !rest.is_empty() {
    guard records.length() < GAMEPAD_MAX_BATCH_RECORDS &&
      rest is [tag, i32le(device_id), .. payload] else {
      return None
    }
    match tag {
      b'\x00' => {
        guard payload is [mapping, buttons, axes, _, .. samples] &&
          buttons.to_int() <= GAMEPAD_MAX_BUTTONS &&
          axes.to_int() <= GAMEPAD_MAX_AXES &&
          (
            connected.contains(device_id) ||
            connected.length() < GAMEPAD_MAX_DEVICES
          ) else {
          return None
        }
        rest = samples
        guard values(buttons.to_int()) is Some(button_values) &&
          values(axes.to_int()) is Some(axes) else {
          return None
        }
        connected.insert(device_id)
        records.push(
          GpRecConnected({
            device_id,
            mapping: if mapping == b'\x00' {
              0
            } else {
              1
            },
            button_values,
            axes,
          }),
        )
      }
      b'\x01' => {
        guard connected.contains(device_id) && payload is [count, .. entries] else {
          return None
        }
        rest = entries
        let changes : Array[GamepadChange] = []
        for _ in 0..<count.to_int() {
          guard rest is [tag, slot, u32le(bits), .. tail] else { return None }
          let kind = tag.to_int()
          let index = slot.to_int()
          let limit = match kind {
            0 => GAMEPAD_MAX_BUTTONS
            1 => GAMEPAD_MAX_AXES
            _ => return None
          }
          let value = Float::reinterpret_from_uint(bits).to_double()
          guard index < limit && value.is_finite() else { return None }
          changes.push({ kind, index, value, })
          rest = tail
        }
        records.push(GpRecUpdate(device_id, changes))
      }
      b'\x02' => {
        connected.remove(device_id)
        records.push(GpRecDisconnected(device_id))
        rest = payload
      }
      _ => return None
    }
  }
  Some(records)
}
