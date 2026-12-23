///|
fn gamepad_button_phase_matches(phase : UInt32, is_pressed : Bool) -> Bool {
  let mask = phase & 3U
  if mask == 0U {
    return false
  }
  if is_pressed {
    (mask & 1U) != 0U
  } else {
    (mask & 2U) != 0U
  }
}

///|
/// Mirrors `ListenerInputTypeGamepad::gamepadInputMatches` and
/// `fillStandardIntent` from `gamepad_batch.cpp`. Unknown `kind` or `mapping`
/// values never match.
fn gamepad_input_matches(spec : GamepadInputSpec, source : InputSource) -> Bool {
  match spec.kind {
    2U => source is SrcGamepadConnected(_)
    3U => source is SrcGamepadDisconnected
    0U | 1U =>
      match source {
        SrcGamepadEvent(snap, change) => {
          let want_button = spec.kind == 0U
          let expected_kind = if want_button { 0 } else { 1 }
          if change.kind != expected_kind || change.index < 0 {
            return false
          }
          let ch_idx = change.index.reinterpret_as_uint()
          if spec.mapping == 0U {
            // Standard mapping requires a standard-mapped device and an index
            // within the W3C standard button (<= 16) or axis (<= 5) range.
            if snap.mapping != 0 {
              return false
            }
            let max_std = if want_button { 16U } else { 5U }
            if ch_idx > max_std || ch_idx != spec.input_index {
              return false
            }
          } else if spec.mapping == 1U {
            if ch_idx != spec.input_index {
              return false
            }
          } else {
            return false
          }
          if want_button {
            gamepad_button_phase_matches(spec.button_phase, change.value >= 0.5)
          } else {
            true
          }
        }
        _ => false
      }
    _ => false
  }
}

///|
/// Mirrors `ListenerInputTypeGamepad::gamepadListenerConstraintsMet`.
/// A gamepad listener with zero `GamepadInput` children matches any gamepad
/// invocation (connected, update event, or disconnected).
fn gamepad_listener_constraints_met(
  listener : ListenerDef,
  source : InputSource,
) -> Bool {
  for tr in listener.triggers {
    if tr.kind != 17 {
      continue
    }
    if tr.gamepads.is_empty() {
      return true
    }
    for gi in tr.gamepads {
      if gamepad_input_matches(gi, source) {
        return true
      }
    }
  }
  false
}

///|
fn Player::dispatch_gamepad_invocation(
  self : Player,
  source : InputSource,
) -> Bool {
  if self.focus.nodes.is_empty() {
    return false
  }
  let mut any_ran = self.focus.drop_focus_if_target_hidden()
  let ctx = self.vm_context()
  let input : HostInput = Gamepad(source)
  let mut cur = self.focus.primary
  while cur >= 0 {
    let node = self.focus.nodes[cur]
    if !node.is_structural() {
      let (_, ran) = self.dispatch_node_input_with(node, 0, input, ctx)
      if ran {
        any_ran = true
      }
    }
    cur = node.parent
  }
  any_ran
}

///|
/// Submit an upstream v2 little-endian gamepad batch (`uint32 version = 2`
/// followed by `connected (0)`, `update (1)`, and `disconnected (2)` records).
/// Parses and validates the entire batch before mutating this player's device
/// snapshots or dispatching listeners. Returns `false` with no state changes
/// on malformed, out-of-range, non-finite, or unknown-device batches.
pub fn Player::submit_gamepads(self : Player, data : Bytes) -> Bool {
  if self.in_tick {
    return false
  }
  guard parse_and_validate_gamepad_batch(data, self.gamepads.devices)
    is Some(records) else {
    return false
  }
  if records.is_empty() {
    return true
  }
  self.sync_focus_state()
  let mut any_ran = false
  for rec in records {
    match rec {
      GpRecConnected(snap) => {
        self.gamepads.devices[snap.device_id] = snap
        if self.dispatch_gamepad_invocation(SrcGamepadConnected(snap.clone())) {
          any_ran = true
        }
      }
      GpRecUpdate(device_id, changes) =>
        if self.gamepads.devices.get(device_id) is Some(snap) {
          for ch in changes {
            ignore(apply_gamepad_change(snap, ch))
          }
          // Every dispatched event in this update sees the same final snapshot.
          let final_snap = snap.clone()
          for ch in changes {
            if self.dispatch_gamepad_invocation(SrcGamepadEvent(final_snap, ch)) {
              any_ran = true
            }
          }
        }
      GpRecDisconnected(device_id) => {
        self.gamepads.devices.remove(device_id)
        if self.dispatch_gamepad_invocation(SrcGamepadDisconnected) {
          any_ran = true
        }
      }
    }
  }
  if self.focus_tick_needed(any_ran, include_reveals=true) {
    self.tick(0.0)
  }
  true
}
