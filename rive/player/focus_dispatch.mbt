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
  for tr in listener.triggers {
    if tr.kind == kind {
      return true
    }
  }
  false
}

///|
fn machine_has_listener_trigger(
  machine : Machine,
  target_id : Int32,
  kind : Int32,
  capture_only : Bool,
) -> Bool {
  for def in machine.listener_defs {
    let phase_ok = if capture_only {
      def.phase == 1
    } else {
      def.phase == 0 || def.phase == 1
    }
    if def.target == target_id && phase_ok && listener_has_trigger(def, kind) {
      return true
    }
  }
  false
}

///|
fn is_text_input_object(frame : Frame, target_id : Int32) -> Bool {
  target_id >= 0 &&
  target_id < frame.objects.length() &&
  frame.objects[target_id].kind == 569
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
fn instance_opted_in(
  inst : NestedInstance,
  target_id : Int32,
  input : HostInput,
) -> Bool {
  for anim in inst.animations {
    if anim.runtime is Machine(sm) &&
      machine_opted_in(sm.machine, target_id, input) {
      return true
    }
  }
  false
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
fn ListenerContext::deliver(
  self : ListenerContext,
  target_id : Int32,
  phase : Int32,
  input : HostInput,
) -> (Bool, Bool) {
  let mut claimed = false
  let mut ran = false
  let target_is_text_input = input is Key(_) &&
    is_text_input_object(self.frame, target_id)
  // Peers on the same FocusData all observe the input. A claim only stops
  // bubbling to ancestors; it never short-circuits the remaining peers.
  for def in self.machine.listener_defs {
    if def.target != target_id {
      continue
    }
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
        if met &&
          self.run_actions(def.actions, None, invocation=InvKey(k.is_down)) {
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
          self.run_actions(def.actions, None, invocation=InvText(text)) {
          ran = true
        }
      Gamepad(source) =>
        if def.phase == phase &&
          gamepad_listener_constraints_met(def, source) &&
          self.run_actions(def.actions, None, input_source=source) {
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
/// Route one input into the nested scope holding `node`.
fn Player::dispatch_input_to_scope(
  self : Player,
  node : FocusNode,
  phase : Int32,
  input : HostInput,
  vm_ctx : Array[Int32],
) -> (Bool, Bool) {
  guard find_scope_instance(
      self.nested,
      "",
      vm_ctx,
      node.scope_id,
      self.vm_store,
      lists=self.lists,
    )
    is Some((inst, my_path, child_ctx)) else {
    return (false, false)
  }
  let prev = self.events.enter_focus(node.scope_id)
  let mut any_claimed = false
  let mut any_ran = false
  if phase == 0 &&
    input.allows_text_edit() &&
    is_text_input_object(inst.frame, node.target_id) &&
    instance_opted_in(inst, node.target_id, input) &&
    run_local_edit(input, inst.frame, inst.text_inputs, node.target_id) {
    any_claimed = true
    any_ran = true
  }
  for anim in inst.animations {
    if anim.runtime is Machine(sm) {
      let ctx = ListenerContext::new(
        inst.board,
        inst.frame,
        sm.machine,
        sm.values,
        inst.nested,
        my_path,
        self.vm_store,
        child_ctx,
        self.events,
      )
      let (claimed, ran) = ctx.deliver(node.target_id, phase, input)
      if claimed {
        any_claimed = true
      }
      if ran {
        any_ran = true
      }
    }
  }
  self.events.restore_focus(prev)
  (any_claimed, any_ran)
}

///|
fn Player::dispatch_node_input_with(
  self : Player,
  node : FocusNode,
  phase : Int32,
  input : HostInput,
  vm_ctx : Array[Int32],
) -> (Bool, Bool) {
  if node.scope_id == 0 {
    match self.machine {
      Some(m) => {
        let prev = self.events.enter_focus(0)
        let edited = phase == 0 &&
          input.allows_text_edit() &&
          is_text_input_object(self.frame, node.target_id) &&
          machine_opted_in(m, node.target_id, input) &&
          run_local_edit(input, self.frame, self.text_inputs, node.target_id)
        let ctx = ListenerContext::new(
          self.board,
          self.frame,
          m,
          self.values,
          self.nested,
          "",
          self.vm_store,
          vm_ctx,
          self.events,
        )
        let (claimed, ran) = ctx.deliver(node.target_id, phase, input)
        self.events.restore_focus(prev)
        (edited || claimed, edited || ran)
      }
      None => (false, false)
    }
  } else {
    self.dispatch_input_to_scope(node, phase, input, vm_ctx)
  }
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
