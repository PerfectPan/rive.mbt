///|
fn gamepad_button_phase_matches(phase : UInt32, is_pressed : Bool) -> Bool {
  let bit = if is_pressed { 1U } else { 2U }
  (phase & bit) != 0U
}

///|
/// Mirrors `ListenerInputTypeGamepad::gamepadInputMatches` and
/// `fillStandardIntent` from `gamepad_batch.cpp`. Unknown `kind` or `mapping`
/// values never match.
fn gamepad_input_matches(spec : GamepadInputSpec, source : InputSource) -> Bool {
  match (spec.kind, source) {
    (2U, SrcGamepadConnected(_)) | (3U, SrcGamepadDisconnected) => true
    (0U | 1U, SrcGamepadEvent(snap, change)) => {
      guard change.kind == spec.kind.reinterpret_as_int() &&
        change.index >= 0 &&
        change.index.reinterpret_as_uint() == spec.input_index else {
        return false
      }
      let button = spec.kind == 0U
      match spec.mapping {
        0U if snap.mapping == 0 && change.index <= (if button { 16 } else { 5 }) =>
          ()
        1U => ()
        _ => return false
      }
      !button ||
      gamepad_button_phase_matches(spec.button_phase, change.value >= 0.5)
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
  listener.triggers.any(tr => {
    tr.kind == 17 &&
    (
      tr.gamepads.is_empty() ||
      tr.gamepads.any(gi => gamepad_input_matches(gi, source))
    )
  })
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
  guard parse_and_validate_gamepad_batch(data, self.gamepads) is Some(records) else {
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
        self.gamepads[snap.device_id] = snap
        if self.dispatch_gamepad_invocation(SrcGamepadConnected(snap)) {
          any_ran = true
        }
      }
      GpRecUpdate(device_id, changes) =>
        if self.gamepads.get(device_id) is Some(snap) {
          let final_snap = snap.updated(changes)
          self.gamepads[device_id] = final_snap
          for ch in changes {
            if self.dispatch_gamepad_invocation(SrcGamepadEvent(final_snap, ch)) {
              any_ran = true
            }
          }
        }
      GpRecDisconnected(device_id) => {
        self.gamepads.remove(device_id)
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
