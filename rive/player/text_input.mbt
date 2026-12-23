///|
fn machine_has_capture_text(machine : Machine, target_id : Int32) -> Bool {
  machine_has_listener_trigger(machine, target_id, 8, true)
}

///|
fn find_instance_is_text_input(
  inst : NestedInstance,
  scope_id : Int32,
  target_id : Int32,
) -> Bool? {
  if inst.focus_scope_id == scope_id {
    return Some(is_text_input_object(inst.frame, target_id))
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
    is_text_input_object(self.frame, node.target_id)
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
  let input : HostInput = Text(text)
  let (claimed_by, cap_ran) = self.capture_input(-1, input)
  if cap_ran {
    any_ran = true
  }
  if claimed_by >= 0 {
    if self.focus_tick_needed(any_ran, include_reveals=false) {
      self.tick(0.0)
    }
    return true
  }
  let mut cur = self.focus.primary
  while cur >= 0 {
    let (claimed, ran) = self.dispatch_node_input_at(cur, 0, input)
    if ran {
      any_ran = true
    }
    if claimed {
      if self.focus_tick_needed(any_ran, include_reveals=false) {
        self.tick(0.0)
      }
      return true
    }
    cur = self.focus.nodes[cur].parent
  }
  if self.focus_tick_needed(any_ran, include_reveals=false) {
    self.tick(0.0)
  }
  false
}
