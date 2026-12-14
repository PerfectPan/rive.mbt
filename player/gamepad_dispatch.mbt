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
fn fire_gamepad_listeners_on_machine(
  board : Board,
  frame : Frame,
  machine : Machine,
  values : Array[Double],
  nested : Array[NestedInstance],
  source_path : String,
  target_id : Int32,
  source : InputSource,
  store : VmStore,
  vm_context : Array[Int32],
  queue : EventQueue,
) -> Bool {
  let local_pending : Array[EventRecord] = []
  let bubble_out : Array[EventRecord] = []
  let mut ran = false
  // Mirrors GamepadListenerGroup::gamepadDispatch: every matching listener on
  // the FocusData runs and never stops propagation to peers or ancestors.
  for def in machine.listener_defs {
    if def.target != target_id || def.phase != 0 {
      continue
    }
    if !gamepad_listener_constraints_met(def, source) {
      continue
    }
    for act in def.actions {
      if execute_listener_action(
          board,
          frame,
          machine,
          values,
          nested,
          source_path,
          act,
          store,
          vm_context,
          None,
          queue,
          local_pending,
          bubble_out,
          input_source=source,
        ) {
        ran = true
      }
    }
  }
  if apply_local_events(
      board, frame, machine, values, nested, source_path, store, vm_context, queue,
      local_pending, bubble_out,
    ) {
    ran = true
  }
  ran
}

///|
fn dispatch_instance_gamepad_listeners(
  inst : NestedInstance,
  my_path : String,
  parent_ctx : Array[Int32],
  scope_id : Int32,
  target_id : Int32,
  source : InputSource,
  store : VmStore,
  queue : EventQueue,
) -> (Bool, Bool) {
  let child_ctx = inst.effective_vm_context(store, parent_ctx)
  if inst.focus_scope_id == scope_id {
    let prev_scope = queue.focus.active_scope
    queue.focus.active_scope = scope_id
    let mut any_ran = false
    for anim in inst.animations {
      if anim.runtime is Machine(sm) {
        if fire_gamepad_listeners_on_machine(
            inst.board,
            inst.frame,
            sm.machine,
            sm.values,
            inst.nested,
            my_path,
            target_id,
            source,
            store,
            child_ctx,
            queue,
          ) {
          any_ran = true
        }
      }
    }
    queue.focus.active_scope = prev_scope
    return (true, any_ran)
  }
  dispatch_nested_gamepad_listeners(
    inst.nested,
    my_path,
    child_ctx,
    scope_id,
    target_id,
    source,
    store,
    queue,
    lists=inst.lists,
  )
}

///|
fn dispatch_nested_gamepad_listeners(
  nested : Array[NestedInstance],
  parent_path : String,
  parent_ctx : Array[Int32],
  scope_id : Int32,
  target_id : Int32,
  source : InputSource,
  store : VmStore,
  queue : EventQueue,
  lists~ : Array[ComponentListState] = [],
) -> (Bool, Bool) {
  for inst in nested {
    let my_path = join_source_path(parent_path, nested_path_label(inst))
    let (found, ran) = dispatch_instance_gamepad_listeners(
      inst, my_path, parent_ctx, scope_id, target_id, source, store, queue,
    )
    if found {
      return (true, ran)
    }
  }
  for list_state in lists {
    for row_idx, row_opt in list_state.rows {
      guard row_opt is Some(row) else { continue }
      let my_path = list_row_source_path(parent_path, list_state, row_idx)
      let (found, ran) = dispatch_instance_gamepad_listeners(
        row.inst,
        my_path,
        parent_ctx,
        scope_id,
        target_id,
        source,
        store,
        queue,
      )
      if found {
        return (true, ran)
      }
    }
  }
  (false, false)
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
  let mut cur = self.focus.primary
  // Bubble from primary focus up through all ancestors.
  while cur >= 0 {
    let node = self.focus.nodes[cur]
    if node.is_structural() {
      cur = node.parent
      continue
    }
    if node.scope_id == 0 {
      if self.machine is Some(m) {
        let prev_scope = self.events.focus.active_scope
        self.events.focus.active_scope = 0
        if fire_gamepad_listeners_on_machine(
            self.board,
            self.frame,
            m,
            self.values,
            self.nested,
            "",
            node.target_id,
            source,
            self.vm_store,
            ctx,
            self.events,
          ) {
          any_ran = true
        }
        self.events.focus.active_scope = prev_scope
      }
    } else {
      let (_, ran) = dispatch_nested_gamepad_listeners(
        self.nested,
        "",
        ctx,
        node.scope_id,
        node.target_id,
        source,
        self.vm_store,
        self.events,
        lists=self.lists,
      )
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
  if any_ran ||
    !self.focus.pending.is_empty() ||
    !self.focus.pending_reveals.is_empty() ||
    !self.focus.queued_events.is_empty() {
    self.tick(0.0)
  }
  true
}
