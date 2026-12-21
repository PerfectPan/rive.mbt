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
  for def in machine.listener_defs {
    if def.target == target_id && def.phase == 1 {
      for tr in def.triggers {
        if tr.kind == 15 {
          return true
        }
      }
    }
  }
  false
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
) -> (Bool, Array[EventRecord]) {
  let local_pending : Array[EventRecord] = []
  let bubble_out : Array[EventRecord] = []
  let want = if is_focus { 13 } else { 14 }
  let mut fired = false
  for def in machine.listener_defs {
    if def.target != target_id || def.phase != 0 {
      continue
    }
    let mut matched = false
    for tr in def.triggers {
      if tr.kind == want {
        matched = true
        break
      }
    }
    if matched {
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
            invocation=InvFocus(is_focus),
          ) {
          fired = true
        }
      }
    }
  }
  if apply_local_events(
      board, frame, machine, values, nested, source_path, store, vm_context, queue,
      local_pending, bubble_out,
    ) {
    fired = true
  }
  (fired, bubble_out)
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
  let child_ctx = inst.effective_vm_context(store, parent_ctx)
  if inst.focus_scope_id == scope_id {
    let prev_scope = queue.focus.active_scope
    queue.focus.active_scope = scope_id
    let mut any_fired = false
    if inst.text_inputs.get(target_id) is Some(st) {
      if is_focus {
        st.on_focus(inst.frame, target_id, by_traversal)
      } else {
        st.on_blur()
      }
    }
    for anim in inst.animations {
      if anim.runtime is Machine(sm) {
        let (fired, _) = fire_focus_listeners_on_machine(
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
        )
        if fired {
          any_fired = true
        }
      }
    }
    queue.focus.active_scope = prev_scope
    return (true, any_fired)
  }
  dispatch_nested_focus_event(
    inst.nested,
    my_path,
    child_ctx,
    scope_id,
    target_id,
    is_focus,
    by_traversal,
    store,
    queue,
    lists=inst.lists,
  )
}

///|
fn dispatch_nested_focus_event(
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
  for inst in nested {
    let my_path = join_source_path(parent_path, nested_path_label(inst))
    let (found, fired) = dispatch_instance_focus_event(
      inst, my_path, parent_ctx, scope_id, target_id, is_focus, by_traversal, store,
      queue,
    )
    if found {
      return (true, fired)
    }
  }
  for list_state in lists {
    for row_idx, row_opt in list_state.rows {
      guard row_opt is Some(row) else { continue }
      let my_path = list_row_source_path(parent_path, list_state, row_idx)
      let (found, fired) = dispatch_instance_focus_event(
        row.inst,
        my_path,
        parent_ctx,
        scope_id,
        target_id,
        is_focus,
        by_traversal,
        store,
        queue,
      )
      if found {
        return (true, fired)
      }
    }
  }
  (false, false)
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
      if self.text_inputs.get(ev.target_id) is Some(st) {
        if ev.is_focus {
          st.on_focus(self.frame, ev.target_id, ev.by_traversal)
        } else {
          st.on_blur()
        }
      }
      if self.machine is Some(m) {
        let prev_scope = self.events.focus.active_scope
        self.events.focus.active_scope = 0
        let (fired, _) = fire_focus_listeners_on_machine(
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
        self.events.focus.active_scope = prev_scope
        if fired {
          any_fired = true
        }
      }
    } else {
      let (_, fired) = dispatch_nested_focus_event(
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
fn fire_keyboard_listeners_on_machine(
  board : Board,
  frame : Frame,
  machine : Machine,
  values : Array[Double],
  nested : Array[NestedInstance],
  source_path : String,
  target_id : Int32,
  phase : Int32,
  key : Int32,
  modifiers : Int32,
  is_down : Bool,
  repeat : Bool,
  store : VmStore,
  vm_context : Array[Int32],
  queue : EventQueue,
) -> (Bool, Bool) {
  let local_pending : Array[EventRecord] = []
  let bubble_out : Array[EventRecord] = []
  let is_text_input = target_id >= 0 &&
    target_id < frame.objects.length() &&
    frame.objects[target_id].kind == 569
  let mut claimed = false
  let mut actions_ran = false
  // Peers on the same FocusData all see the key; a claim stops bubbling upward.
  for def in machine.listener_defs {
    if def.target != target_id || def.phase != phase {
      continue
    }
    let mut has_kb = false
    for tr in def.triggers {
      if tr.kind == 15 {
        has_kb = true
        break
      }
    }
    if !has_kb {
      continue
    }
    if phase == 1 {
      if keyboard_listener_constraints_met(def, key, modifiers, is_down, repeat) {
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
              invocation=InvKey(is_down),
            ) {
            actions_ran = true
          }
        }
      }
      if keyboard_listener_owns_key(def, key, modifiers) {
        claimed = true
      }
    } else if keyboard_listener_constraints_met(
        def, key, modifiers, is_down, repeat,
      ) {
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
            invocation=InvKey(is_down),
          ) {
          actions_ran = true
        }
      }
      if !is_text_input || keyboard_listener_owns_key(def, key, modifiers) {
        claimed = true
      }
    }
  }
  if apply_local_events(
      board, frame, machine, values, nested, source_path, store, vm_context, queue,
      local_pending, bubble_out,
    ) {
    actions_ran = true
  }
  (claimed, actions_ran)
}

///|
fn dispatch_instance_key_listeners(
  inst : NestedInstance,
  my_path : String,
  parent_ctx : Array[Int32],
  scope_id : Int32,
  target_id : Int32,
  phase : Int32,
  key : Int32,
  modifiers : Int32,
  is_down : Bool,
  repeat : Bool,
  system_modifier : Int32,
  store : VmStore,
  queue : EventQueue,
) -> (Bool, Bool, Bool) {
  let child_ctx = inst.effective_vm_context(store, parent_ctx)
  if inst.focus_scope_id == scope_id {
    let prev_scope = queue.focus.active_scope
    queue.focus.active_scope = scope_id
    let mut any_claimed = false
    let mut any_ran = false
    // Mirrors FocusData::keyInput: a TextInput's own editing runs once per
    // key ahead of its listeners, only when at least one keyboard listener
    // opted it in.
    if phase == 0 &&
      target_id >= 0 &&
      target_id < inst.frame.objects.length() &&
      inst.frame.objects[target_id].kind == 569 {
      let mut opted_in = false
      for anim in inst.animations {
        if anim.runtime is Machine(sm) &&
          machine_has_any_keyboard_listener(sm.machine, target_id) {
          opted_in = true
          break
        }
      }
      if opted_in && inst.text_inputs.get(target_id) is Some(st) {
        if st.handle_key(
            inst.frame,
            target_id,
            key,
            modifiers,
            is_down,
            st.wrap_width,
            system_modifier~,
          ) {
          any_claimed = true
          any_ran = true
        }
      }
    }
    for anim in inst.animations {
      if anim.runtime is Machine(sm) {
        let (claimed, ran) = fire_keyboard_listeners_on_machine(
          inst.board,
          inst.frame,
          sm.machine,
          sm.values,
          inst.nested,
          my_path,
          target_id,
          phase,
          key,
          modifiers,
          is_down,
          repeat,
          store,
          child_ctx,
          queue,
        )
        if claimed {
          any_claimed = true
        }
        if ran {
          any_ran = true
        }
      }
    }
    queue.focus.active_scope = prev_scope
    return (true, any_claimed, any_ran)
  }
  dispatch_nested_key_listeners(
    inst.nested,
    my_path,
    child_ctx,
    scope_id,
    target_id,
    phase,
    key,
    modifiers,
    is_down,
    repeat,
    system_modifier,
    store,
    queue,
    lists=inst.lists,
  )
}

///|
fn dispatch_nested_key_listeners(
  nested : Array[NestedInstance],
  parent_path : String,
  parent_ctx : Array[Int32],
  scope_id : Int32,
  target_id : Int32,
  phase : Int32,
  key : Int32,
  modifiers : Int32,
  is_down : Bool,
  repeat : Bool,
  system_modifier : Int32,
  store : VmStore,
  queue : EventQueue,
  lists~ : Array[ComponentListState] = [],
) -> (Bool, Bool, Bool) {
  for inst in nested {
    let my_path = join_source_path(parent_path, nested_path_label(inst))
    let (found, claimed, ran) = dispatch_instance_key_listeners(
      inst, my_path, parent_ctx, scope_id, target_id, phase, key, modifiers, is_down,
      repeat, system_modifier, store, queue,
    )
    if found {
      return (true, claimed, ran)
    }
  }
  for list_state in lists {
    for row_idx, row_opt in list_state.rows {
      guard row_opt is Some(row) else { continue }
      let my_path = list_row_source_path(parent_path, list_state, row_idx)
      let (found, claimed, ran) = dispatch_instance_key_listeners(
        row.inst,
        my_path,
        parent_ctx,
        scope_id,
        target_id,
        phase,
        key,
        modifiers,
        is_down,
        repeat,
        system_modifier,
        store,
        queue,
      )
      if found {
        return (true, claimed, ran)
      }
    }
  }
  (false, false, false)
}

///|
fn Player::dispatch_node_key(
  self : Player,
  node_id : Int32,
  phase : Int32,
  key : Int32,
  modifiers : Int32,
  is_down : Bool,
  repeat : Bool,
  system_modifier : Int32,
) -> (Bool, Bool) {
  let node = self.focus.nodes[node_id]
  if node.is_structural() {
    return (false, false)
  }
  let ctx = self.vm_context()
  if node.scope_id == 0 {
    match self.machine {
      Some(m) => {
        let prev_scope = self.events.focus.active_scope
        self.events.focus.active_scope = 0
        let mut edit_claimed = false
        let mut edit_ran = false
        if phase == 0 &&
          node.target_id >= 0 &&
          node.target_id < self.frame.objects.length() &&
          self.frame.objects[node.target_id].kind == 569 &&
          machine_has_any_keyboard_listener(m, node.target_id) {
          if self.text_inputs.get(node.target_id) is Some(st) {
            if st.handle_key(
                self.frame,
                node.target_id,
                key,
                modifiers,
                is_down,
                st.wrap_width,
                system_modifier~,
              ) {
              edit_claimed = true
              edit_ran = true
            }
          }
        }
        let (claimed, ran) = fire_keyboard_listeners_on_machine(
          self.board,
          self.frame,
          m,
          self.values,
          self.nested,
          "",
          node.target_id,
          phase,
          key,
          modifiers,
          is_down,
          repeat,
          self.vm_store,
          ctx,
          self.events,
        )
        self.events.focus.active_scope = prev_scope
        (edit_claimed || claimed, edit_ran || ran)
      }
      None => (false, false)
    }
  } else {
    let (_, claimed, ran) = dispatch_nested_key_listeners(
      self.nested,
      "",
      ctx,
      node.scope_id,
      node.target_id,
      phase,
      key,
      modifiers,
      is_down,
      repeat,
      system_modifier,
      self.vm_store,
      self.events,
      lists=self.lists,
    )
    (claimed, ran)
  }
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
fn Player::capture_key_to(
  self : Player,
  boundary : Int32,
  key : Int32,
  modifiers : Int32,
  is_down : Bool,
  repeat : Bool,
  system_modifier : Int32,
) -> (Int32, Bool) {
  let mut any_ran = false
  for nid in self.focus.capture_path(boundary) {
    let (claimed, ran) = self.dispatch_node_key(
      nid, 1, key, modifiers, is_down, repeat, system_modifier,
    )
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

  let pressed_idx = self.focus.find_captured_press(key)
  if is_down && !repeat {
    if pressed_idx >= 0 {
      ignore(self.focus.captured_presses.remove(pressed_idx))
    }
    let (claimed_by, cap_ran) = self.capture_key_to(
      -1, key, modifiers, is_down, repeat, system_modifier,
    )
    if cap_ran {
      any_ran = true
    }
    if claimed_by >= 0 {
      self.focus.record_captured_press(key, claimed_by)
      if any_ran ||
        !self.focus.pending.is_empty() ||
        !self.focus.pending_reveals.is_empty() ||
        !self.focus.queued_events.is_empty() {
        self.tick(0.0)
      }
      return true
    }
  } else if pressed_idx >= 0 {
    let boundary = self.focus.captured_presses[pressed_idx].claimed_node
    if !is_down {
      ignore(self.focus.captured_presses.remove(pressed_idx))
    }
    let (_, cap_ran) = self.capture_key_to(
      boundary, key, modifiers, is_down, repeat, system_modifier,
    )
    if cap_ran ||
      any_ran ||
      !self.focus.pending.is_empty() ||
      !self.focus.pending_reveals.is_empty() ||
      !self.focus.queued_events.is_empty() {
      self.tick(0.0)
    }
    return true
  } else {
    let (claimed_by, cap_ran) = self.capture_key_to(
      -1, key, modifiers, is_down, repeat, system_modifier,
    )
    if cap_ran {
      any_ran = true
    }
    if claimed_by >= 0 {
      if any_ran ||
        !self.focus.pending.is_empty() ||
        !self.focus.pending_reveals.is_empty() ||
        !self.focus.queued_events.is_empty() {
        self.tick(0.0)
      }
      return true
    }
  }

  let mut cur = self.focus.primary
  while cur >= 0 {
    let (claimed, ran) = self.dispatch_node_key(
      cur, 0, key, modifiers, is_down, repeat, system_modifier,
    )
    if ran {
      any_ran = true
    }
    if claimed {
      if any_ran ||
        !self.focus.pending.is_empty() ||
        !self.focus.pending_reveals.is_empty() ||
        !self.focus.queued_events.is_empty() {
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
