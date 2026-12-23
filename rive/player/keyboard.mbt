///|
/// A key/phase/modifier matcher attached to a `ListenerInputTypeKeyboard` (665).
/// Uses full `UInt32` wire fields matching `KeyboardInputBase`:
/// - `key_type`: `0xFFFF_FFFFU` matches any key; otherwise exact `rive::Key` code.
/// - `key_phase`: bit 0 = down, bit 1 = repeat, bit 2 = up; `0U` matches none.
/// - `modifiers`: bit 0 = shift, bit 1 = ctrl, bit 2 = alt, bit 3 = meta.
priv struct KeyboardInputSpec {
  key_type : UInt32
  key_phase : UInt32
  modifiers : UInt32
}

///|
const KEY_TYPE_WILDCARD : UInt32 = 0xFFFF_FFFFU

///|
fn key_phase_matches(key_phase : UInt32, is_down : Bool, repeat : Bool) -> Bool {
  let mask = key_phase & 7U
  if mask == 0U {
    return false
  }
  if is_down && repeat {
    (mask & 2U) != 0U
  } else if is_down {
    (mask & 1U) != 0U
  } else {
    (mask & 4U) != 0U
  }
}

///|
fn keyboard_input_matches(
  spec : KeyboardInputSpec,
  key : Int32,
  modifiers : Int32,
  is_down : Bool,
  repeat : Bool,
) -> Bool {
  if key < 0 || modifiers < 0 {
    return false
  }
  let key_u = key.reinterpret_as_uint()
  let mod_u = modifiers.reinterpret_as_uint()
  if spec.key_type != KEY_TYPE_WILDCARD && spec.key_type != key_u {
    return false
  }
  if spec.modifiers != mod_u {
    return false
  }
  key_phase_matches(spec.key_phase, is_down, repeat)
}

///|
/// Mirrors `ListenerInputTypeKeyboard::keyboardListenerConstraintsMet`.
/// A keyboard input type with zero `KeyboardInput` children matches any key.
fn keyboard_listener_constraints_met(
  listener : ListenerDef,
  key : Int32,
  modifiers : Int32,
  is_down : Bool,
  repeat : Bool,
) -> Bool {
  for tr in listener.triggers {
    if tr.kind != 15 {
      continue
    }
    if tr.keys.is_empty() {
      return true
    }
    for ki in tr.keys {
      if keyboard_input_matches(ki, key, modifiers, is_down, repeat) {
        return true
      }
    }
  }
  false
}

///|
/// Mirrors `ListenerInputTypeKeyboard::keyboardListenerOwnsKey`: true only when
/// the listener names this exact key and modifier combination (not wildcard).
fn keyboard_listener_owns_key(
  listener : ListenerDef,
  key : Int32,
  modifiers : Int32,
) -> Bool {
  if key < 0 || modifiers < 0 {
    return false
  }
  let key_u = key.reinterpret_as_uint()
  let mod_u = modifiers.reinterpret_as_uint()
  for tr in listener.triggers {
    if tr.kind != 15 {
      continue
    }
    for ki in tr.keys {
      if ki.key_type == key_u && ki.modifiers == mod_u {
        return true
      }
    }
  }
  false
}

///|
fn machine_has_capture_keyboard(machine : Machine, target_id : Int32) -> Bool {
  machine_has_listener_trigger(machine, target_id, 15, true)
}

///|
fn fire_focus_listeners_on_machine(
  board : Board,
  frame : Frame,
  machine : Machine,
  values : Array[Double],
  nested : Array[NestedInstance],
  source_path : String,
  target_id : Int32,
  is_focus : Bool,
  store : VmStore,
  vm_context : Array[Int32],
  queue : EventQueue,
) -> Bool {
  let ctx = ListenerContext::new(
    board, frame, machine, values, nested, source_path, store, vm_context, queue,
  )
  let want = if is_focus { 13 } else { 14 }
  let mut fired = false
  for def in machine.listener_defs {
    if def.target == target_id &&
      def.phase == 0 &&
      listener_has_trigger(def, want) &&
      ctx.run_actions(def.actions, None, invocation=InvFocus(is_focus)) {
      fired = true
    }
  }
  if ctx.apply_local() {
    fired = true
  }
  fired
}

///|
fn fire_focus_event_instance(
  inst : NestedInstance,
  my_path : String,
  child_ctx : Array[Int32],
  scope_id : Int32,
  target_id : Int32,
  is_focus : Bool,
  by_traversal : Bool,
  store : VmStore,
  queue : EventQueue,
) -> (Bool, Bool) {
  let prev = queue.enter_focus(scope_id)
  let mut any_fired = false
  apply_focus_text_input(
    inst.text_inputs,
    inst.frame,
    target_id,
    is_focus,
    by_traversal,
  )
  for anim in inst.animations {
    if anim.runtime is Machine(sm) &&
      fire_focus_listeners_on_machine(
        inst.board,
        inst.frame,
        sm.machine,
        sm.values,
        inst.nested,
        my_path,
        target_id,
        is_focus,
        store,
        child_ctx,
        queue,
      ) {
      any_fired = true
    }
  }
  queue.restore_focus(prev)
  (true, any_fired)
}

///|
fn dispatch_instance_focus_event(
  inst : NestedInstance,
  my_path : String,
  parent_ctx : Array[Int32],
  scope_id : Int32,
  target_id : Int32,
  is_focus : Bool,
  by_traversal : Bool,
  store : VmStore,
  queue : EventQueue,
) -> (Bool, Bool) {
  guard find_scope_in_instance(inst, my_path, parent_ctx, scope_id, store)
    is Some((found, found_path, child_ctx)) else {
    return (false, false)
  }
  fire_focus_event_instance(
    found, found_path, child_ctx, scope_id, target_id, is_focus, by_traversal, store,
    queue,
  )
}

///|
fn dispatch_focus_event_to_scope(
  nested : Array[NestedInstance],
  parent_path : String,
  parent_ctx : Array[Int32],
  scope_id : Int32,
  target_id : Int32,
  is_focus : Bool,
  by_traversal : Bool,
  store : VmStore,
  queue : EventQueue,
  lists~ : Array[ComponentListState] = [],
) -> (Bool, Bool) {
  guard find_scope_instance(
      nested,
      parent_path,
      parent_ctx,
      scope_id,
      store,
      lists~,
    )
    is Some((inst, my_path, child_ctx)) else {
    return (false, false)
  }
  fire_focus_event_instance(
    inst, my_path, child_ctx, scope_id, target_id, is_focus, by_traversal, store,
    queue,
  )
}

///|
fn Player::process_focus_events(self : Player) -> Bool {
  if self.focus.queued_events.is_empty() {
    return false
  }
  // Move out before dispatching: actions may queue new focus events.
  let batch = self.focus.queued_events.copy()
  self.focus.queued_events.clear()
  let ctx = self.vm_context()
  let mut any_fired = false
  for ev in batch {
    if ev.scope_id == 0 {
      apply_focus_text_input(
        self.text_inputs,
        self.frame,
        ev.target_id,
        ev.is_focus,
        ev.by_traversal,
      )
      if self.machine is Some(m) {
        let prev = self.events.enter_focus(0)
        let fired = fire_focus_listeners_on_machine(
          self.board,
          self.frame,
          m,
          self.values,
          self.nested,
          "",
          ev.target_id,
          ev.is_focus,
          self.vm_store,
          ctx,
          self.events,
        )
        self.events.restore_focus(prev)
        if fired {
          any_fired = true
        }
      }
    } else {
      let (_, fired) = dispatch_focus_event_to_scope(
        self.nested,
        "",
        ctx,
        ev.scope_id,
        ev.target_id,
        ev.is_focus,
        ev.by_traversal,
        self.vm_store,
        self.events,
        lists=self.lists,
      )
      if fired {
        any_fired = true
      }
    }
  }
  any_fired
}

///|
fn FocusManager::capture_path(
  self : FocusManager,
  boundary : Int32,
) -> Array[Int32] {
  let mut node = self.primary
  if boundary >= 0 {
    let mut anc = node
    while anc >= 0 && anc != boundary {
      anc = self.nodes[anc].parent
    }
    if anc >= 0 {
      node = anc
    }
  }
  while node >= 0 && !self.nodes[node].captures_input {
    node = self.nodes[node].parent
  }
  if node < 0 {
    return []
  }
  let rev : Array[Int32] = []
  let mut cur = node
  while cur >= 0 {
    if self.nodes[cur].captures_input {
      rev.push(cur)
    }
    cur = self.nodes[cur].parent
  }
  let out : Array[Int32] = []
  for i = rev.length() - 1; i >= 0; i = i - 1 {
    out.push(rev[i])
  }
  out
}

///|
fn FocusManager::find_captured_press(self : FocusManager, key : Int32) -> Int32 {
  for i, entry in self.captured_presses {
    if entry.key == key {
      return i
    }
  }
  -1
}

///|
/// Maximum number of active captured key presses tracked per player when key
/// releases are dropped (e.g. window blur).
const MAX_CAPTURED_PRESSES : Int32 = 32

///|
/// Valid upstream `rive::Key` numeric range (`1..0xFFFF`) and `KeyModifiers`
/// bitmask (`0..15`). Rejects zero/negative/out-of-range inputs before routing
/// so wildcard keyboard listeners never observe invalid keys or modifiers.
fn is_valid_key_input(key : Int32, modifiers : Int32) -> Bool {
  key > 0 && key <= 0xFFFF && modifiers >= 0 && (modifiers & 15) == modifiers
}

///|
fn FocusManager::record_captured_press(
  self : FocusManager,
  key : Int32,
  claimed_node : Int32,
) -> Unit {
  if key <= 0 || key > 0xFFFF || claimed_node < 0 {
    return
  }
  let existing = self.find_captured_press(key)
  if existing >= 0 {
    ignore(self.captured_presses.remove(existing))
  } else if self.captured_presses.length() >= MAX_CAPTURED_PRESSES {
    ignore(self.captured_presses.remove(0))
  }
  self.captured_presses.push({ key, claimed_node, })
}

///|
/// Dispatch a keyboard event along the active focus path using upstream Rive
/// `Key` and `KeyModifiers` codes. `system_modifier` selects the active
/// platform shortcut modifier for `TextInput` editing (`2` = Ctrl on Windows,
/// `8` = Meta elsewhere; default `8`), while keyboard listeners always observe
/// the raw `modifiers`. Returns `true` when a focused listener or `TextInput`
/// handled or claimed the key, or `false` so the host may continue handling it.
pub fn Player::key_input(
  self : Player,
  key : Int32,
  modifiers~ : Int32 = 0,
  is_down~ : Bool = true,
  repeat~ : Bool = false,
  system_modifier~ : Int32 = 8,
) -> Bool {
  if self.in_tick ||
    !is_valid_key_input(key, modifiers) ||
    (system_modifier != 2 && system_modifier != 8) ||
    self.focus.nodes.is_empty() {
    return false
  }
  self.sync_focus_state()
  let dropped = self.focus.drop_focus_if_target_hidden()
  let mut any_ran = dropped || !self.focus.queued_events.is_empty()
  let input : HostInput = Key({
    key,
    modifiers,
    is_down,
    repeat,
    system_modifier,
  })

  let pressed_idx = self.focus.find_captured_press(key)
  if is_down && !repeat {
    if pressed_idx >= 0 {
      ignore(self.focus.captured_presses.remove(pressed_idx))
    }
    let (claimed_by, cap_ran) = self.capture_input(-1, input)
    if cap_ran {
      any_ran = true
    }
    if claimed_by >= 0 {
      self.focus.record_captured_press(key, claimed_by)
      if self.focus_tick_needed(any_ran, include_reveals=true) {
        self.tick(0.0)
      }
      return true
    }
  } else if pressed_idx >= 0 {
    let boundary = self.focus.captured_presses[pressed_idx].claimed_node
    if !is_down {
      ignore(self.focus.captured_presses.remove(pressed_idx))
    }
    let (_, cap_ran) = self.capture_input(boundary, input)
    if self.focus_tick_needed(any_ran || cap_ran, include_reveals=true) {
      self.tick(0.0)
    }
    return true
  } else {
    let (claimed_by, cap_ran) = self.capture_input(-1, input)
    if cap_ran {
      any_ran = true
    }
    if claimed_by >= 0 {
      if self.focus_tick_needed(any_ran, include_reveals=true) {
        self.tick(0.0)
      }
      return true
    }
  }

  let mut cur = self.focus.primary
  while cur >= 0 {
    let (claimed, ran) = self.dispatch_node_input_at(cur, 0, input)
    if ran {
      any_ran = true
    }
    if claimed {
      if self.focus_tick_needed(any_ran, include_reveals=true) {
        self.tick(0.0)
      }
      return true
    }
    cur = self.focus.nodes[cur].parent
  }
  if any_ran {
    self.tick(0.0)
  }
  false
}
