///|
/// Per-listener pointer gesture state, mirroring `rive::ListenerGroup` and its
/// `_PointerData` for the single pointer the player tracks.
priv struct ListenerGroupState {
  mut is_hovered : Bool
  mut is_prev_hovered : Bool
  mut has_dragged : Bool
  /// 0 = out, 1 = down, 2 = clicked
  mut phase : Int32
  /// Button of the press that put the group into the down phase.
  mut button : Int32
  mut prev_pos : Point
  mut is_consumed : Bool
}

///|
fn ListenerGroupState::new() -> ListenerGroupState {
  {
    is_hovered: false,
    is_prev_hovered: false,
    has_dragged: false,
    phase: 0,
    button: 0,
    prev_pos: pt(0.0, 0.0),
    is_consumed: false,
  }
}

///|
fn ListenerGroupState::reset(self : ListenerGroupState) -> Unit {
  self.is_consumed = false
  self.is_prev_hovered = self.is_hovered
  self.is_hovered = false
  if self.phase == 2 {
    self.phase = 0
  }
}

///|
fn ListenerGroupState::release(self : ListenerGroupState) -> Unit {
  self.is_hovered = false
  self.is_prev_hovered = false
  self.has_dragged = false
  self.phase = 0
  self.prev_pos = pt(0.0, 0.0)
  self.is_consumed = false
}

///|
/// Listener input types that hit-test the pointer against the listener's
/// target (`kPointerHitListenerTypes`).
fn is_pointer_listener_type(kind : Int32) -> Bool {
  kind == 0 ||
  kind == 1 ||
  kind == 2 ||
  kind == 3 ||
  kind == 4 ||
  kind == 6 ||
  kind == 9 ||
  kind == 10 ||
  kind == 12
}

///|
/// Listener input types whose trigger is bound to one pointer button
/// (`listenerTypeHasButton`).
fn pointer_type_has_button(kind : Int32) -> Bool {
  kind == 2 || kind == 3 || kind == 6 || kind == 9 || kind == 10 || kind == 12
}

///|
fn listener_has_pointer_triggers(listener : ListenerDef) -> Bool {
  for tr in listener.triggers {
    if is_pointer_listener_type(tr.kind) {
      return true
    }
  }
  false
}

///|
fn listener_has_type(listener : ListenerDef, event_type : Int32) -> Bool {
  for tr in listener.triggers {
    if tr.kind == event_type {
      return true
    }
  }
  false
}

///|
fn listener_has_type_button(
  listener : ListenerDef,
  event_type : Int32,
  button : Int32,
) -> Bool {
  for tr in listener.triggers {
    if tr.kind == event_type &&
      (!pointer_type_has_button(event_type) || tr.button == button) {
      return true
    }
  }
  false
}

///|
fn PointerState::group_state(
  self : PointerState,
  group_idx : Int32,
) -> ListenerGroupState {
  match self.groups.get(group_idx) {
    Some(st) => st
    None => {
      let st = ListenerGroupState::new()
      self.groups[group_idx] = st
      st
    }
  }
}

///|
/// A pointer that left is forgotten by every group, and whatever turned the
/// pointers off no longer holds (`ListenerGroup::releaseEvent`).
fn PointerState::release_groups(self : PointerState) -> Unit {
  for _, st in self.groups {
    st.release()
  }
  self.disabled = false
}

///|
/// Contents that collapsed under a press end whatever gesture it was running
/// (`ListenerGroup::cancelPointer`). Returns `true` when a live drag ended and
/// still owes its dragEnd.
fn ListenerGroupState::cancel(self : ListenerGroupState) -> Bool {
  if self.phase == 0 {
    return false
  }
  let was_dragging = self.has_dragged && self.phase == 1
  self.phase = 0
  self.has_dragged = false
  was_dragging
}

///|
/// Why: the determinant of the artboard's own transform is independent
/// of rotation. Group transforms below the artboard must not affect it.
fn artboard_contents_collapsed(f : Frame) -> Bool {
  let sx = f.num(0, 16, 1.0)
  let sy = f.num(0, 17, 1.0)
  let det = sx * sy
  !det.is_finite() || det.abs() < 1.0e-12
}

///|
/// `StateMachineInstance::enablePointerEvents`: a drag ending turns every
/// group of the machine back on, which also drops any press it was holding.
fn PointerState::enable_groups(self : PointerState) -> Unit {
  for _, st in self.groups {
    st.phase = 0
  }
  self.disabled = false
}

///|
/// `ListenerGroup::disable`: while off, a group keeps the hover its listeners
/// last reported and takes no part in pointer events.
fn PointerState::disable_groups(self : PointerState) -> Unit {
  self.disabled = true
}

///|
/// Turn the pointers of one artboard instance and everything nested in it on
/// or off (`HitNestedArtboard::enablePointerEvents`, reached through the
/// nested state machines of a drag's host).
fn set_pointer_groups_tree(
  pointer_state : PointerState,
  nested : Array[NestedInstance],
  enabled : Bool,
  lists~ : Array[ComponentListState] = [],
) -> Unit {
  if enabled {
    pointer_state.enable_groups()
  } else {
    pointer_state.disable_groups()
  }
  for inst in nested {
    set_pointer_groups_tree(
      inst.pointer_state,
      inst.nested,
      enabled,
      lists=inst.lists,
    )
  }
  for list_state in lists {
    for row_opt in list_state.rows {
      if row_opt is Some(row) {
        set_pointer_groups_tree(
          row.inst.pointer_state,
          row.inst.nested,
          enabled,
          lists=row.inst.lists,
        )
      }
    }
  }
}

///|
/// What the synthetic passes raised inside one pointer event contributed, so
/// the event that raised them reports it to its own caller and host.
priv struct SyntheticPassReport {
  mut any_hit : Bool
  mut any_fired : Bool
  mut did_start : Bool
  mut did_end : Bool
}

///|
/// Copy live hover back into the target-keyed mirror read by teardown hooks
/// (list-row recycling fires exit for these targets).
fn PointerState::sync_hovered(self : PointerState, machine : Machine) -> Unit {
  self.hovered.clear()
  for idx, listener in machine.listener_defs {
    if !listener_has_pointer_triggers(listener) {
      continue
    }
    if self.groups.get(idx) is Some(st) && st.is_hovered {
      self.hovered.insert(listener.target)
      self.target_prev_pos[listener.target] = st.prev_pos
    }
  }
}

///|
/// Run one listener group through a pointer event, matching
/// `ListenerGroup::processEvent`. `synthetic_pass` re-enters this artboard's
/// listener dispatch for the runtime-only dragStart (9) and dragEnd (10)
/// events a drag start or end raises.
fn process_group_pointer_event(
  board : Board,
  frame : Frame,
  machine : Machine,
  values : Array[Double],
  nested : Array[NestedInstance],
  source_path : String,
  listener : ListenerDef,
  state : ListenerGroupState,
  content_p : Point,
  action_kind : Int32,
  button : Int32,
  allow_click : Bool,
  overrides : Map[Int32, Matrix],
  store : VmStore,
  vm_context : Array[Int32],
  queue : EventQueue,
  local_pending : Array[EventRecord],
  bubble_out : Array[EventRecord],
  synthetic_pass : (Int32, Int32) -> Unit,
) -> Bool {
  if state.is_consumed {
    return false
  }
  let prev_phase = state.phase
  let is_group_hovered = state.is_hovered
  let hover_change = state.is_prev_hovered != is_group_hovered
  // Why: entering re-bases the previous position so the first event after an
  // enter never measures from wherever the pointer was before it left.
  if hover_change && is_group_hovered {
    state.prev_pos = content_p
  }
  if is_group_hovered {
    if action_kind == 2 {
      if state.phase != 1 {
        state.phase = 1
        state.button = button
      }
    } else if action_kind == 3 && state.phase == 1 && state.button == button {
      state.phase = 2
    }
  } else if (action_kind == 2 || action_kind == 3) &&
    (state.phase != 1 || state.button == button) {
    state.phase = 0
  }
  let mut fired = false
  if prev_phase == 1 && state.phase != 1 && state.has_dragged {
    let drag_button = state.button
    state.has_dragged = false
    synthetic_pass(10, drag_button)
  }
  let mut should_perform = false
  if hover_change {
    if is_group_hovered && listener_has_type(listener, 0) {
      should_perform = true
    } else if !is_group_hovered && listener_has_type(listener, 1) {
      should_perform = true
    }
  }
  if state.phase == 2 &&
    allow_click &&
    listener_has_type_button(listener, 6, state.button) {
    should_perform = true
  } else if is_group_hovered &&
    listener_has_type_button(listener, action_kind, button) {
    should_perform = true
  }
  // Why: a pressed drag listener keeps receiving moves outside its bounds.
  if state.phase == 1 &&
    listener_has_type_button(listener, 12, state.button) &&
    action_kind == 4 {
    should_perform = true
    if !state.has_dragged {
      state.has_dragged = true
      synthetic_pass(9, state.button)
    }
  }
  if should_perform {
    let input_source = SrcPointer(content_p, state.prev_pos)
    for act in listener.actions {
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
          Some(content_p),
          queue,
          local_pending,
          bubble_out,
          input_source~,
          world_overrides=overrides,
        ) {
        fired = true
      }
    }
    state.is_consumed = true
  }
  state.prev_pos = content_p
  fired
}

///|
/// Normal-phase pointer dispatch for one artboard instance, matching
/// `StateMachineInstance::{beginListeners,processListeners,endListeners}`.
/// `hit_targets` holds the listener targets under the pointer in this pass.
fn dispatch_pointer_groups(
  board : Board,
  frame : Frame,
  machine : Machine,
  values : Array[Double],
  nested : Array[NestedInstance],
  pointer_state : PointerState,
  source_path : String,
  hit_targets : Set[Int32],
  content_p : Point,
  action_kind : Int32,
  button : Int32,
  pressed : Set[Int32]?,
  suppress_click : Bool,
  /// The artboard's own transform is degenerate (`contentsCollapsed`).
  collapsed : Bool,
  overrides : Map[Int32, Matrix],
  store : VmStore,
  vm_context : Array[Int32],
  queue : EventQueue,
  local_pending : Array[EventRecord],
  bubble_out : Array[EventRecord],
  synthetic_pass : (Int32, Int32) -> Unit,
) -> Bool {
  let mut any_fired = false
  // A drag on the artboard hosting this one turned its pointers off: the
  // groups keep the hover they last reported and none of them is processed
  // until the drag ends or the pointer leaves.
  let frozen = pointer_state.disabled
  // Button of a drag the collapse ended, which still owes its dragEnd.
  let mut drag_ended = -1
  if !frozen {
    // Why: a drag action can re-enter dispatch. Prepare every group
    // before invoking the first one to preserve pending exits.
    for idx, listener in machine.listener_defs {
      if listener.phase != 0 || !listener_has_pointer_triggers(listener) {
        continue
      }
      let st = pointer_state.group_state(idx)
      st.reset()
      if collapsed {
        if st.cancel() {
          drag_ended = st.button
        }
      } else if action_kind != 1 && hit_targets.contains(listener.target) {
        st.is_hovered = true
      }
    }
    for idx, listener in machine.listener_defs {
      if listener.phase != 0 || !listener_has_pointer_triggers(listener) {
        continue
      }
      let st = pointer_state.group_state(idx)
      let allow_click = !suppress_click &&
        (match pressed {
          Some(held) => held.contains(listener.target)
          None => false
        })
      if process_group_pointer_event(
          board, frame, machine, values, nested, source_path, listener, st, content_p,
          action_kind, button, allow_click, overrides, store, vm_context, queue,
          local_pending, bubble_out, synthetic_pass,
        ) {
        any_fired = true
      }
    }
  }
  if action_kind == 1 {
    pointer_state.release_groups()
  }
  if drag_ended >= 0 {
    synthetic_pass(10, drag_ended)
  }
  pointer_state.sync_hovered(machine)
  // Why: event listeners still run while the host owns the pointer.
  if apply_local_events(
      board, frame, machine, values, nested, source_path, store, vm_context, queue,
      local_pending, bubble_out,
    ) {
    any_fired = true
  }
  any_fired
}
