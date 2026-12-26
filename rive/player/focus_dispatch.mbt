///|
priv struct KeyEvent {
  key : Int32
  modifiers : Int32
  is_down : Bool
  repeat : Bool
  system_modifier : Int32
}

///|
priv enum HostInput {
  Key(KeyEvent)
  Text(String)
  Gamepad(InputSource)
}

///|
fn HostInput::allows_text_edit(self : HostInput) -> Bool {
  match self {
    Gamepad(_) => false
    _ => true
  }
}

///|
fn listener_has_trigger(listener : ListenerDef, kind : Int32) -> Bool {
  listener.triggers.any(tr => tr.kind == kind)
}

///|
fn machine_has_listener_trigger(
  machine : Machine,
  target_id : Int32,
  kind : Int32,
  capture_only : Bool,
) -> Bool {
  machine.listener_defs.any(def => {
    def.target == target_id &&
    (def.phase == 1 || (!capture_only && def.phase == 0)) &&
    listener_has_trigger(def, kind)
  })
}

///|
fn is_text_input_object(frame : Frame, target_id : Int32) -> Bool {
  frame.objects.get(target_id) is Some({ kind: 569, .. })
}

///|
fn machine_opted_in(
  machine : Machine,
  target_id : Int32,
  input : HostInput,
) -> Bool {
  match input {
    Key(_) => machine_has_listener_trigger(machine, target_id, 15, false)
    Text(_) => machine_has_listener_trigger(machine, target_id, 8, false)
    Gamepad(_) => false
  }
}

///|
/// An opted-in kind-569 `TextInput` edits at most once per phase-0 input,
/// before any peer listener on that node sees it. Capture never edits.
fn run_local_edit(
  input : HostInput,
  frame : Frame,
  text_inputs : Map[Int32, TextInputState],
  target_id : Int32,
) -> Bool {
  guard text_inputs.get(target_id) is Some(st) else { return false }
  match input {
    Key(k) =>
      st.handle_key(
        frame,
        target_id,
        k.key,
        k.modifiers,
        k.is_down,
        st.wrap_width,
        system_modifier=k.system_modifier,
      )
    Text(text) => st.apply_text(frame, target_id, text, st.wrap_width)
    Gamepad(_) => false
  }
}

///|
fn MachineContext::deliver(
  self : MachineContext,
  target_id : Int32,
  phase : Int32,
  input : HostInput,
) -> (Bool, Bool) {
  let mut claimed = false
  let mut ran = false
  let target_is_text_input = input is Key(_) &&
    is_text_input_object(self.events.frame, target_id)
  // Peers on the same FocusData all observe the input. A claim only stops
  // bubbling to ancestors; it never short-circuits the remaining peers.
  for def in self.instance.machine.listener_defs {
    guard def.target == target_id else { continue }
    match input {
      Key(k) => {
        if def.phase != phase || !listener_has_trigger(def, 15) {
          continue
        }
        let met = keyboard_listener_constraints_met(
          def,
          k.key,
          k.modifiers,
          k.is_down,
          k.repeat,
        )
        if met && self.run_actions(def.actions, source=SrcKey(k.is_down)) {
          ran = true
        }
        if phase == 1 {
          if keyboard_listener_owns_key(def, k.key, k.modifiers) {
            claimed = true
          }
        } else if met &&
          (
            !target_is_text_input ||
            keyboard_listener_owns_key(def, k.key, k.modifiers)
          ) {
          claimed = true
        }
      }
      Text(text) =>
        if def.phase == phase &&
          listener_has_trigger(def, 8) &&
          self.run_actions(def.actions, source=SrcText(text)) {
          ran = true
        }
      Gamepad(source) =>
        if def.phase == phase &&
          gamepad_listener_constraints_met(def, source) &&
          self.run_actions(def.actions, source~) {
          ran = true
        }
    }
  }
  if self.apply_local() {
    ran = true
  }
  (claimed, ran)
}

///|
fn Player::dispatch_node_input_with(
  self : Player,
  node : FocusNode,
  phase : Int32,
  input : HostInput,
  vm_ctx : Array[Int32],
) -> (Bool, Bool) {
  guard self.input_scope(node.scope_id, vm_ctx) is Some(scope) else {
    return (false, false)
  }
  let prev = self.events.enter_focus(node.scope_id)
  let scene = scope.scene
  let edited = phase == 0 &&
    input.allows_text_edit() &&
    is_text_input_object(scene.frame, node.target_id) &&
    scene.machines.any(sm => machine_opted_in(sm.machine, node.target_id, input)) &&
    run_local_edit(input, scene.frame, scene.text_inputs, node.target_id)
  let mut any_claimed = edited
  let mut any_ran = edited
  for sm in scene.machines {
    let (claimed, ran) = scope
      .listener(sm)
      .deliver(node.target_id, phase, input)
    any_claimed = any_claimed || claimed
    any_ran = any_ran || ran
  }
  self.events.restore_focus(prev)
  (any_claimed, any_ran)
}

///|
fn Player::dispatch_node_input_at(
  self : Player,
  node_id : Int32,
  phase : Int32,
  input : HostInput,
) -> (Bool, Bool) {
  let node = self.focus.nodes[node_id]
  if input is Key(_) && node.is_structural() {
    return (false, false)
  }
  let vm_ctx = self.vm_context()
  self.dispatch_node_input_with(node, phase, input, vm_ctx)
}

///|
fn Player::capture_input(
  self : Player,
  boundary : Int32,
  input : HostInput,
) -> (Int32, Bool) {
  let mut any_ran = false
  for nid in self.focus.capture_path(boundary) {
    let (claimed, ran) = self.dispatch_node_input_at(nid, 1, input)
    if ran {
      any_ran = true
    }
    if claimed {
      return (nid, any_ran)
    }
  }
  (-1, any_ran)
}

///|
fn Player::focus_tick_needed(
  self : Player,
  any_ran : Bool,
  include_reveals~ : Bool,
) -> Bool {
  any_ran ||
  !self.focus.pending.is_empty() ||
  (include_reveals && !self.focus.pending_reveals.is_empty()) ||
  !self.focus.queued_events.is_empty()
}

///|
fn apply_focus_text_input(
  text_inputs : Map[Int32, TextInputState],
  frame : Frame,
  target_id : Int32,
  is_focus : Bool,
  by_traversal : Bool,
) -> Unit {
  if text_inputs.get(target_id) is Some(st) {
    if is_focus {
      st.on_focus(frame, target_id, by_traversal)
    } else {
      st.on_blur()
    }
  }
}

///|
/// Why: repeats and releases of a captured key stay on the original path.
/// Unclaimed keys only tick for work that ran. Committed text also drains
/// queued focus work but never initiates a pending reveal by itself.
fn Player::dispatch_focused(self : Player, input : HostInput) -> Bool {
  guard !self.in_tick && !self.focus.nodes.is_empty() else { return false }
  self.sync_focus_state()
  let dropped = self.focus.drop_focus_if_target_hidden()
  let mut ran = dropped || !self.focus.queued_events.is_empty()
  let mut boundary = -1
  if input is Key(k) {
    let index = self.focus.find_captured_press(k.key)
    if index >= 0 {
      if !k.is_down || k.repeat {
        let target = self.focus.captured_presses[index].target
        boundary = self.focus.node_by_target.get(target).unwrap_or(-1)
      }
      if !k.is_down || !k.repeat {
        ignore(self.focus.captured_presses.remove(index))
      }
    }
  }
  let (owner, captured) = self.capture_input(boundary, input)
  ran = ran || captured
  if owner >= 0 && input is Key(k) && k.is_down && !k.repeat {
    self.focus.record_captured_press(k.key, owner)
  }
  let mut claimed = owner >= 0 || boundary >= 0
  let mut cur = self.focus.primary
  while !claimed && cur >= 0 {
    let (accepted, changed) = self.dispatch_node_input_at(cur, 0, input)
    ran = ran || changed
    claimed = accepted
    if !claimed {
      cur = self.focus.nodes[cur].parent
    }
  }
  let tick = if !claimed && input is Key(_) {
    ran
  } else {
    self.focus_tick_needed(ran, include_reveals=input is Key(_))
  }
  if tick {
    self.tick(0)
  }
  claimed
}
