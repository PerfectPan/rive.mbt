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
/// Why: a drag can synthesize another listener pass on its first move. Limit
/// repeated passes on the same artboard without cutting any pass short.
const MAX_DRAG_START_PASSES : Int32 = 64

///|
priv struct PointerListeners {
  indices : Array[Int32]
  mut watches_motion : Bool
  mut watches_down : Bool
  mut watches_up : Bool
}

///|
priv struct PointerPass {
  order : Array[Int32]
  seen : Set[Int32]
  hovered : Set[Int32]
}

///|
fn PointerPass::new() -> PointerPass {
  { order: [], seen: Set([]), hovered: Set([]), }
}

///|
/// Why: one target can cover many siblings. Collect its listeners once at
/// the first eligible drawable, but accumulate hits from every sibling.
fn PointerPass::add(
  self : PointerPass,
  targets : Array[Int32],
  listeners : Map[Int32, PointerListeners],
  hit : Bool,
) -> Unit {
  let merged : Array[Int32] = []
  for target in targets {
    if hit {
      self.hovered.insert(target)
    }
    if self.seen.contains(target) {
      continue
    }
    self.seen.insert(target)
    let indices = listeners[target].indices
    if targets.length() == 1 {
      self.order.append(indices)
    } else {
      merged.append(indices)
    }
  }
  // Why: the object and its ancestors share a hit. Their listeners are
  // interleaved in declaration order within that hit.
  if !merged.is_empty() {
    merged.sort()
    self.order.append(merged)
  }
}

///|
priv struct PointerHitIndex {
  listeners : Map[Int32, PointerListeners]
  regular : PointerPass
  motion : PointerPass
  action : Int32
}

///|
fn PointerHitIndex::new(machine : Machine?, action : Int32) -> PointerHitIndex {
  let listeners : Map[Int32, PointerListeners] = Map([])
  if machine is Some(m) {
    for idx, listener in m.listener_defs {
      if listener.phase != 0 ||
        listener.target < 0 ||
        !listener_has_pointer_triggers(listener) {
        continue
      }
      let group = match listeners.get(listener.target) {
        Some(g) => g
        None => {
          let g : PointerListeners = {
            indices: [],
            watches_motion: false,
            watches_down: false,
            watches_up: false,
          }
          listeners[listener.target] = g
          g
        }
      }
      group.indices.push(idx)
      for trigger in listener.triggers {
        match trigger.kind {
          0 | 1 | 4 | 12 => group.watches_motion = true
          2 => group.watches_down = true
          3 => group.watches_up = true
          6 => {
            group.watches_down = true
            group.watches_up = true
          }
          _ => ()
        }
      }
    }
  }
  let motion = PointerPass::new()
  let regular = if action == 2 || action == 3 {
    PointerPass::new()
  } else {
    motion
  }
  { listeners, regular, motion, action, }
}

///|
/// Why: dragStart and dragEnd only run on components that also track
/// motion. A group and its shapes may supply different parts of that set.
fn PointerHitIndex::record(
  self : PointerHitIndex,
  frame : Frame,
  id : Int32,
  hit : Bool,
  standalone~ : Bool = false,
) -> Unit {
  if self.listeners.is_empty() {
    return
  }
  let targets : Array[Int32] = []
  let mut motion = false
  let mut direct = false
  let mut at = id
  while true {
    // Why: overflowing children cannot extend a layout's own hit region.
    if (at == id || frame.objects[at].kind != 409) &&
      self.listeners.get(at) is Some(group) {
      targets.push(at)
      motion = motion || group.watches_motion
      direct = direct ||
        (self.action == 2 && group.watches_down) ||
        (self.action == 3 && group.watches_up)
    }
    if standalone || at == 0 {
      break
    }
    at = int_field(frame.objects[at], 5, 0)
    if at <= 0 {
      break
    }
  }
  if motion {
    self.motion.add(targets, self.listeners, hit)
  }
  if (self.action == 2 || self.action == 3) && (motion || direct) {
    self.regular.add(targets, self.listeners, hit)
  }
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
/// Dispatch the eligible listeners of one artboard using its current hit results.
fn dispatch_pointer_groups(
  board : Board,
  frame : Frame,
  machine : Machine,
  values : Array[Double],
  nested : Array[NestedInstance],
  pointer_state : PointerState,
  source_path : String,
  pass : PointerPass,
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
  missing~ : Bool = false,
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
      } else if action_kind != 1 && pass.hovered.contains(listener.target) {
        st.is_hovered = true
      }
    }
    for idx in pass.order {
      let listener = machine.listener_defs[idx]
      let st = pointer_state.group_state(idx)
      // Why: dragStart can re-enter before a later group gets its turn.
      // Keep that group's geometric hover until then so it can emit its exit.
      if missing {
        st.is_hovered = false
      }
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
