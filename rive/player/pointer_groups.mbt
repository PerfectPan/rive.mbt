///|
/// Per-listener pointer gesture state, mirroring `rive::ListenerGroup` and its
/// `_PointerData` for the single pointer the player tracks.
#derive(Default)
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
  kind is (0 | 1 | 2 | 3 | 4 | 6 | 9 | 10 | 12)
}

///|
/// Listener input types whose trigger is bound to one pointer button
/// (`listenerTypeHasButton`).
fn pointer_type_has_button(kind : Int32) -> Bool {
  kind is (2 | 3 | 6 | 9 | 10 | 12)
}

///|
fn listener_has_pointer_triggers(listener : ListenerDef) -> Bool {
  listener.triggers.any(tr => is_pointer_listener_type(tr.kind))
}

///|
fn is_pointer_group_listener(listener : ListenerDef) -> Bool {
  listener.phase == 0 && listener_has_pointer_triggers(listener)
}

///|
fn listener_has_type_button(
  listener : ListenerDef,
  event_type : Int32,
  button : Int32,
) -> Bool {
  listener.triggers.any(tr => {
    tr.kind == event_type &&
    (!pointer_type_has_button(event_type) || tr.button == button)
  })
}

///|
/// Why: a drag can synthesize another listener pass on its first move. Limit
/// repeated passes on the same artboard without cutting any pass short.
const MAX_DRAG_START_PASSES : Int32 = 64

///|
#derive(Default)
priv struct PointerListeners {
  indices : Array[Int32]
  mut watches_motion : Bool
  mut watches_down : Bool
  mut watches_up : Bool
}

///|
#derive(Default)
priv struct PointerPass {
  order : Array[Int32]
  seen : Set[Int32]
  hovered : Set[Int32]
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
/// Listener indices become stable after the board drops ineligible
/// targetless listeners. Only the plan is shared, never a press or hover.
#derive(Default)
priv struct PointerPlan {
  targets : Map[Int32, PointerListeners]
  capture : Set[Int32]
  groups : Array[Int32]
  style : Array[Int32]
}

///|
fn Machine::index_pointers(self : Machine) -> Unit {
  let plan = self.pointers
  for idx, listener in self.listener_defs {
    let target = listener.target
    if listener.phase == 1 && target >= 0 && listener_has_trigger(listener, 2) {
      plan.capture.insert(target)
    }
    guard is_pointer_group_listener(listener) else { continue }
    plan.groups.push(idx)
    if target < 0 {
      plan.style.push(idx)
      continue
    }
    let group = plan.targets.get_or_init(target, () => Default::default())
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

///|
fn PointerHitIndex::new(machine : Machine?, action : Int32) -> PointerHitIndex {
  let listeners = match machine {
    Some(m) => m.pointers.targets
    None => Map([])
  }
  let motion : PointerPass = Default::default()
  let regular = if action is (2 | 3) { Default::default() } else { motion }
  { listeners, regular, motion, action, }
}

///|
/// Overflowing children cannot extend a layout's hit region. The artboard
/// and individual text runs register their own standalone hits.
#locals(visit)
fn Frame::pointer_targets(
  frame : Frame,
  id : Int32,
  standalone : Bool,
  visit : (Int32) -> Unit,
) -> Unit {
  let mut at = id
  while true {
    if at == id || frame.objects[at].kind != 409 {
      visit(at)
    }
    if standalone || at == 0 {
      break
    }
    at = frame.parents[at]
    if at <= 0 {
      break
    }
  }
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
  frame.pointer_targets(id, standalone, at => {
    if self.listeners.get(at) is Some(group) {
      targets.push(at)
      motion = motion || group.watches_motion
      direct = direct ||
        (self.action == 2 && group.watches_down) ||
        (self.action == 3 && group.watches_up)
    }
  })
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
  self.groups.get_or_init(group_idx, () => Default::default())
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
  !pointer_invertible(sx * sy)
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
fn Scene::set_pointer_groups(self : Scene, enabled : Bool) -> Unit {
  if enabled {
    self.pointer_state.enable_groups()
  } else {
    self.pointer_state.disable_groups()
  }
  self.each_child((inst, _) => inst.scene.set_pointer_groups(enabled))
}

///|
/// Copy live hover back into the target-keyed mirror read by teardown hooks
/// (list-row recycling fires exit for these targets).
fn PointerState::sync_hovered(self : PointerState, machine : Machine) -> Unit {
  self.hovered.clear()
  for idx, listener in machine.listener_defs {
    guard listener_has_pointer_triggers(listener) else { continue }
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
  ctx : MachineContext,
  listener : ListenerDef,
  state : ListenerGroupState,
  content_p : Point,
  action_kind : Int32,
  button : Int32,
  allow_click : Bool,
  overrides : Map[Int32, Matrix],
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
  let mut should_perform = (
      hover_change &&
      listener_has_trigger(listener, if is_group_hovered { 0 } else { 1 })
    ) ||
    (
      state.phase == 2 &&
      allow_click &&
      listener_has_type_button(listener, 6, state.button)
    ) ||
    (
      is_group_hovered &&
      listener_has_type_button(listener, action_kind, button)
    )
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
    if ctx.run_actions(
        listener.actions,
        source=SrcPointer(content_p, state.prev_pos),
        world_overrides=overrides,
      ) {
      fired = true
    }
    state.is_consumed = true
  }
  state.prev_pos = content_p
  fired
}

///|
/// Dispatch the eligible listeners of one artboard using its current hit results.
fn dispatch_pointer_groups(
  ctx : MachineContext,
  pointer_state : PointerState,
  pass : PointerPass,
  content_p : Point,
  action_kind : Int32,
  button : Int32,
  suppress_click : Bool,
  /// The artboard's own transform is degenerate (`contentsCollapsed`).
  collapsed : Bool,
  overrides : Map[Int32, Matrix],
  synthetic_pass : (Int32, Int32) -> Unit,
  missing~ : Bool = false,
) -> Bool {
  let machine = ctx.instance.machine
  // A click needs the same button down and up. Leaving cancels all presses.
  let pressed = match action_kind {
    3 => pointer_state.pressed.remove_and_get(button)
    1 => {
      pointer_state.pressed.clear()
      None
    }
    _ => None
  }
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
    for idx in machine.pointers.groups {
      let listener = machine.listener_defs[idx]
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
        pressed is Some(held) &&
        held.contains(listener.target)
      if process_group_pointer_event(
          ctx, listener, st, content_p, action_kind, button, allow_click, overrides,
          synthetic_pass,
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
  if ctx.apply_local() {
    any_fired = true
  }
  any_fired
}
