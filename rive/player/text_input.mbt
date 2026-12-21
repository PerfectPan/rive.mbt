///|
fn machine_has_capture_text(machine : Machine, target_id : Int32) -> Bool {
  for def in machine.listener_defs {
    if def.target == target_id && def.phase == 1 {
      for tr in def.triggers {
        if tr.kind == 8 {
          return true
        }
      }
    }
  }
  false
}

///|
fn machine_has_any_text_listener(machine : Machine, target_id : Int32) -> Bool {
  for def in machine.listener_defs {
    if def.target == target_id && (def.phase == 0 || def.phase == 1) {
      for tr in def.triggers {
        if tr.kind == 8 {
          return true
        }
      }
    }
  }
  false
}

///|
fn machine_has_any_keyboard_listener(
  machine : Machine,
  target_id : Int32,
) -> Bool {
  for def in machine.listener_defs {
    if def.target == target_id && (def.phase == 0 || def.phase == 1) {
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
fn find_instance_is_text_input(
  inst : NestedInstance,
  scope_id : Int32,
  target_id : Int32,
) -> Bool? {
  if inst.focus_scope_id == scope_id {
    let ok = target_id >= 0 &&
      target_id < inst.frame.objects.length() &&
      inst.frame.objects[target_id].kind == 569
    return Some(ok)
  }
  find_nested_is_text_input(inst.nested, scope_id, target_id, lists=inst.lists)
}

///|
fn find_nested_is_text_input(
  nested : Array[NestedInstance],
  scope_id : Int32,
  target_id : Int32,
  lists~ : Array[ComponentListState] = [],
) -> Bool? {
  for inst in nested {
    if find_instance_is_text_input(inst, scope_id, target_id) is Some(found) {
      return Some(found)
    }
  }
  for list_state in lists {
    for row_opt in list_state.rows {
      guard row_opt is Some(row) else { continue }
      if find_instance_is_text_input(row.inst, scope_id, target_id)
        is Some(found) {
        return Some(found)
      }
    }
  }
  None
}

///|
fn Player::is_focus_node_text_input(self : Player, node_id : Int32) -> Bool {
  guard self.focus.nodes.get(node_id) is Some(node) else { return false }
  if node.scope_id == 0 {
    node.target_id >= 0 &&
    node.target_id < self.frame.objects.length() &&
    self.frame.objects[node.target_id].kind == 569
  } else {
    find_nested_is_text_input(
      self.nested,
      node.scope_id,
      node.target_id,
      lists=self.lists,
    ).unwrap_or(false)
  }
}

///|
fn fire_text_listeners_on_machine(
  board : Board,
  frame : Frame,
  machine : Machine,
  values : Array[Double],
  nested : Array[NestedInstance],
  source_path : String,
  target_id : Int32,
  phase : Int32,
  text : String,
  store : VmStore,
  vm_context : Array[Int32],
  queue : EventQueue,
) -> (Bool, Bool) {
  let local_pending : Array[EventRecord] = []
  let bubble_out : Array[EventRecord] = []
  let mut actions_ran = false
  // Mirrors KeyboardListenerGroup::textInput / captureTextInput in non-scripted
  // mode: all matching peer listeners run their actions, and pure listeners
  // observe without claiming (returning false).
  for def in machine.listener_defs {
    if def.target != target_id || def.phase != phase {
      continue
    }
    let mut has_text = false
    for tr in def.triggers {
      if tr.kind == 8 {
        has_text = true
        break
      }
    }
    if !has_text {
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
          invocation=InvText(text),
        ) {
        actions_ran = true
      }
    }
  }
  if apply_local_events(
      board, frame, machine, values, nested, source_path, store, vm_context, queue,
      local_pending, bubble_out,
    ) {
    actions_ran = true
  }
  (false, actions_ran)
}

///|
fn dispatch_instance_text_listeners(
  inst : NestedInstance,
  my_path : String,
  parent_ctx : Array[Int32],
  scope_id : Int32,
  target_id : Int32,
  phase : Int32,
  text : String,
  store : VmStore,
  queue : EventQueue,
) -> (Bool, Bool, Bool) {
  let child_ctx = inst.effective_vm_context(store, parent_ctx)
  if inst.focus_scope_id == scope_id {
    let prev_scope = queue.focus.active_scope
    queue.focus.active_scope = scope_id
    let mut any_claimed = false
    let mut any_ran = false
    // Mirrors FocusData::textInput: a TextInput's own insert runs once ahead
    // of its listeners, only when at least one text listener opted it in.
    if phase == 0 &&
      target_id >= 0 &&
      target_id < inst.frame.objects.length() &&
      inst.frame.objects[target_id].kind == 569 {
      let mut opted_in = false
      for anim in inst.animations {
        if anim.runtime is Machine(sm) &&
          machine_has_any_text_listener(sm.machine, target_id) {
          opted_in = true
          break
        }
      }
      if opted_in && inst.text_inputs.get(target_id) is Some(st) {
        if st.apply_text(inst.frame, target_id, text, st.wrap_width) {
          any_claimed = true
          any_ran = true
        }
      }
    }
    for anim in inst.animations {
      if anim.runtime is Machine(sm) {
        let (claimed, ran) = fire_text_listeners_on_machine(
          inst.board,
          inst.frame,
          sm.machine,
          sm.values,
          inst.nested,
          my_path,
          target_id,
          phase,
          text,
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
  dispatch_nested_text_listeners(
    inst.nested,
    my_path,
    child_ctx,
    scope_id,
    target_id,
    phase,
    text,
    store,
    queue,
    lists=inst.lists,
  )
}

///|
fn dispatch_nested_text_listeners(
  nested : Array[NestedInstance],
  parent_path : String,
  parent_ctx : Array[Int32],
  scope_id : Int32,
  target_id : Int32,
  phase : Int32,
  text : String,
  store : VmStore,
  queue : EventQueue,
  lists~ : Array[ComponentListState] = [],
) -> (Bool, Bool, Bool) {
  for inst in nested {
    let my_path = join_source_path(parent_path, nested_path_label(inst))
    let (found, claimed, ran) = dispatch_instance_text_listeners(
      inst, my_path, parent_ctx, scope_id, target_id, phase, text, store, queue,
    )
    if found {
      return (true, claimed, ran)
    }
  }
  for list_state in lists {
    for row_idx, row_opt in list_state.rows {
      guard row_opt is Some(row) else { continue }
      let my_path = list_row_source_path(parent_path, list_state, row_idx)
      let (found, claimed, ran) = dispatch_instance_text_listeners(
        row.inst,
        my_path,
        parent_ctx,
        scope_id,
        target_id,
        phase,
        text,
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
fn Player::dispatch_node_text(
  self : Player,
  node_id : Int32,
  phase : Int32,
  text : String,
) -> (Bool, Bool) {
  let node = self.focus.nodes[node_id]
  let ctx = self.vm_context()
  if node.scope_id == 0 {
    match self.machine {
      Some(m) => {
        let prev_scope = self.events.focus.active_scope
        self.events.focus.active_scope = 0
        let mut any_claimed = false
        let mut any_ran = false
        if phase == 0 &&
          node.target_id >= 0 &&
          node.target_id < self.frame.objects.length() &&
          self.frame.objects[node.target_id].kind == 569 &&
          machine_has_any_text_listener(m, node.target_id) {
          if self.text_inputs.get(node.target_id) is Some(st) {
            if st.apply_text(self.frame, node.target_id, text, st.wrap_width) {
              any_claimed = true
              any_ran = true
            }
          }
        }
        let (claimed, ran) = fire_text_listeners_on_machine(
          self.board,
          self.frame,
          m,
          self.values,
          self.nested,
          "",
          node.target_id,
          phase,
          text,
          self.vm_store,
          ctx,
          self.events,
        )
        self.events.focus.active_scope = prev_scope
        (any_claimed || claimed, any_ran || ran)
      }
      None => (false, false)
    }
  } else {
    let (_, claimed, ran) = dispatch_nested_text_listeners(
      self.nested,
      "",
      ctx,
      node.scope_id,
      node.target_id,
      phase,
      text,
      self.vm_store,
      self.events,
      lists=self.lists,
    )
    (claimed, ran)
  }
}

///|
fn Player::capture_text(self : Player, text : String) -> (Bool, Bool) {
  let mut any_ran = false
  for nid in self.focus.capture_path(-1) {
    let (claimed, ran) = self.dispatch_node_text(nid, 1, text)
    if ran {
      any_ran = true
    }
    if claimed {
      return (true, any_ran)
    }
  }
  (false, any_ran)
}

///|
/// Dispatch host-committed text along the active focus path (capture from root
/// to focus, then bubble from focus to root). Returns `true` when a focused
/// `TextInput` accepts the text, or `false` when unhandled or only observed by
/// non-claiming text listeners.
pub fn Player::text_input(self : Player, text : String) -> Bool {
  if self.in_tick || self.focus.nodes.is_empty() {
    return false
  }
  self.sync_focus_state()
  let dropped = self.focus.drop_focus_if_target_hidden()
  let mut any_ran = dropped || !self.focus.queued_events.is_empty()
  let (cap_claimed, cap_ran) = self.capture_text(text)
  if cap_ran {
    any_ran = true
  }
  if cap_claimed {
    if any_ran ||
      !self.focus.pending.is_empty() ||
      !self.focus.queued_events.is_empty() {
      self.tick(0.0)
    }
    return true
  }
  let mut cur = self.focus.primary
  while cur >= 0 {
    let (claimed, ran) = self.dispatch_node_text(cur, 0, text)
    if ran {
      any_ran = true
    }
    if claimed {
      if any_ran ||
        !self.focus.pending.is_empty() ||
        !self.focus.queued_events.is_empty() {
        self.tick(0.0)
      }
      return true
    }
    cur = self.focus.nodes[cur].parent
  }
  if any_ran ||
    !self.focus.pending.is_empty() ||
    !self.focus.queued_events.is_empty() {
    self.tick(0.0)
  }
  false
}
