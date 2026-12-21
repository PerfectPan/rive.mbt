///|
/// Hard cap on a semantic action or focus key.
const MAX_SEMANTIC_KEY_LEN : Int32 = 256

///|
fn Player::semantic_target(self : Player, key : String) -> RawSemanticNode? {
  if key.is_empty() || key.length() > MAX_SEMANTIC_KEY_LEN {
    return None
  }
  let (arena, _, by_key) = self.build_semantic_snapshot()
  guard by_key.get(key) is Some(idx) else { return None }
  Some(arena[idx])
}

///|
/// Request focus on the component owning a visible `semantic_nodes()` key.
/// Returns `false` for missing, hidden or unfocusable targets. No semantic
/// action or pointer event is required.
pub fn Player::focus_semantic(self : Player, key : String) -> Bool {
  if self.in_tick || self.focus.nodes.is_empty() {
    return false
  }
  guard self.semantic_target(key) is Some(raw) else { return false }
  self.focus_in_scope(raw.focus_scope_id, raw.owner_id)
}

///|
fn semantic_action_code(action : String) -> Int32 {
  match action {
    "tap" => 0
    "increase" => 1
    "decrease" => 2
    _ => -1
  }
}

///|
fn semantic_action_name(code : Int32) -> String {
  match code {
    0 => "tap"
    1 => "increase"
    2 => "decrease"
    _ => ""
  }
}

///|
fn listener_matches_semantic(
  listener : ListenerDef,
  action_code : Int32,
) -> Bool {
  if action_code < 0 || action_code > 2 {
    return false
  }
  for tr in listener.triggers {
    if tr.kind == 16 &&
      (
        tr.semantic_actions.is_empty() ||
        tr.semantic_actions.contains(action_code)
      ) {
      return true
    }
  }
  false
}

///|
/// Matches `StateMachineInstance` semantic listener registration: a listener
/// targeting a component binds to its first `SemanticData` child only.
fn is_first_semantic_data_of_owner(
  f : Frame,
  owner_id : Int32,
  sd_id : Int32,
) -> Bool {
  if owner_id < 0 || owner_id >= f.children.length() {
    return false
  }
  for child in f.children[owner_id] {
    if f.objects[child].kind == 668 {
      return child == sd_id
    }
  }
  false
}

///|
fn collect_semantic_actions(
  f : Frame,
  owner_id : Int32,
  sd_id : Int32,
  machines : Array[Machine],
) -> Array[String] {
  let actions : Array[String] = []
  if machines.is_empty() || !is_first_semantic_data_of_owner(f, owner_id, sd_id) {
    return actions
  }
  for code in [0, 1, 2] {
    let mut supported = false
    for m in machines {
      for listener in m.listener_defs {
        if listener.target == owner_id &&
          listener_matches_semantic(listener, code) {
          supported = true
          break
        }
      }
      if supported {
        break
      }
    }
    if supported {
      actions.push(semantic_action_name(code))
    }
  }
  actions
}

///|
fn active_nested_machines(
  inst : NestedInstance,
) -> Array[(Machine, Array[Double])] {
  let out : Array[(Machine, Array[Double])] = []
  for anim in inst.animations {
    if anim.runtime is Machine(sm) {
      out.push((sm.machine, sm.values))
    }
  }
  out
}

///|
fn find_semantic_list_row(
  lists : Array[ComponentListState],
  lists_by_id : Map[Int32, Int32],
  host_id : Int32,
  row_key : Int32,
) -> (Int32, ComponentListState, ComponentListRow)? {
  guard lists_by_id.get(host_id) is Some(lidx) else { return None }
  let list_state = lists[lidx]
  for row_idx, row_opt in list_state.rows {
    if row_opt is Some(row) && row.row_key == row_key {
      return Some((row_idx, list_state, row))
    }
  }
  None
}

///|
/// Read-only pre-check that `host_path` resolves to an artboard owning a
/// matching semantic listener, avoiding any VM context allocation on misses.
fn can_dispatch_semantic(
  frame : Frame,
  machines : Array[(Machine, Array[Double])],
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  lists : Array[ComponentListState],
  lists_by_id : Map[Int32, Int32],
  host_path : Array[SemanticPathSeg],
  step : Int32,
  owner_id : Int32,
  sd_id : Int32,
  action_code : Int32,
) -> Bool {
  if step < host_path.length() {
    match host_path[step] {
      NestedHost(host_id) | SwappedHost(host_id, _) => {
        guard nested_by_id.get(host_id) is Some(idx) else { return false }
        let inst = nested[idx]
        return can_dispatch_semantic(
          inst.frame,
          active_nested_machines(inst),
          inst.nested,
          inst.nested_by_id,
          inst.lists,
          inst.lists_by_id,
          host_path,
          step + 1,
          owner_id,
          sd_id,
          action_code,
        )
      }
      ListRow(host_id, row_key) => {
        guard find_semantic_list_row(lists, lists_by_id, host_id, row_key)
          is Some((_, _, row)) else {
          return false
        }
        let inst = row.inst
        return can_dispatch_semantic(
          inst.frame,
          active_nested_machines(inst),
          inst.nested,
          inst.nested_by_id,
          inst.lists,
          inst.lists_by_id,
          host_path,
          step + 1,
          owner_id,
          sd_id,
          action_code,
        )
      }
    }
  }
  if !is_first_semantic_data_of_owner(frame, owner_id, sd_id) {
    return false
  }
  for entry in machines {
    for listener in entry.0.listener_defs {
      if listener.target == owner_id &&
        listener_matches_semantic(listener, action_code) {
        return true
      }
    }
  }
  false
}

///|
/// Walk down `host_path` to fire matching semantic listeners through the shared
/// `execute_listener_action` / `apply_local_events` / `notify_event_listeners`
/// pipeline, bubbling any emitted Rive events back up the nested chain.
fn dispatch_semantic_along_path(
  board : Board,
  frame : Frame,
  machines : Array[(Machine, Array[Double])],
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  lists : Array[ComponentListState],
  lists_by_id : Map[Int32, Int32],
  source_path : String,
  host_path : Array[SemanticPathSeg],
  step : Int32,
  owner_id : Int32,
  action_code : Int32,
  store : VmStore,
  vm_context : Array[Int32],
  queue : EventQueue,
) -> Array[EventRecord] {
  let local_pending : Array[EventRecord] = []
  let bubble_out : Array[EventRecord] = []
  if step < host_path.length() {
    let (host_id, inst, child_path) = match host_path[step] {
      NestedHost(hid) | SwappedHost(hid, _) => {
        guard nested_by_id.get(hid) is Some(idx) else { return bubble_out }
        let n = nested[idx]
        (hid, n, join_source_path(source_path, nested_path_label(n)))
      }
      ListRow(hid, row_key) => {
        guard find_semantic_list_row(lists, lists_by_id, hid, row_key)
          is Some((row_idx, list_state, row)) else {
          return bubble_out
        }
        let list_label = if list_state.spec.name != "" {
          list_state.spec.name
        } else {
          "list#" + hid.to_string()
        }
        (
          hid,
          row.inst,
          join_source_path(
            source_path,
            list_label + "[" + row_idx.to_string() + "]",
          ),
        )
      }
    }
    let child_ctx = inst.effective_vm_context(store, vm_context)
    let prev_scope = queue.focus.active_scope
    queue.focus.active_scope = inst.focus_scope_id
    let child_bubble = dispatch_semantic_along_path(
      inst.board,
      inst.frame,
      active_nested_machines(inst),
      inst.nested,
      inst.nested_by_id,
      inst.lists,
      inst.lists_by_id,
      child_path,
      host_path,
      step + 1,
      owner_id,
      action_code,
      store,
      child_ctx,
      queue,
    )
    queue.focus.active_scope = prev_scope
    if !child_bubble.is_empty() {
      for entry in machines {
        let (m, vals) = entry
        if notify_event_listeners(
            board, frame, m, vals, nested, source_path, child_bubble, host_id, store,
            vm_context, queue, local_pending, bubble_out,
          ) {
          ignore(
            apply_local_events(
              board, frame, m, vals, nested, source_path, store, vm_context, queue,
              local_pending, bubble_out,
            ),
          )
        }
      }
    }
    return bubble_out
  }
  for entry in machines {
    let (m, vals) = entry
    for listener in m.listener_defs {
      if listener.target == owner_id &&
        listener_matches_semantic(listener, action_code) {
        for act in listener.actions {
          ignore(
            execute_listener_action(
              board,
              frame,
              m,
              vals,
              nested,
              source_path,
              act,
              store,
              vm_context,
              None,
              queue,
              local_pending,
              bubble_out,
            ),
          )
        }
      }
    }
    ignore(
      apply_local_events(
        board, frame, m, vals, nested, source_path, store, vm_context, queue, local_pending,
        bubble_out,
      ),
    )
  }
  bubble_out
}

///|
/// Dispatch a semantic action (`"tap"`, `"increase"`, `"decrease"`) to a node
/// identified by a `key` returned from `semantic_nodes()`. Returns `false`
/// without side effects when the key is unknown, hidden, collapsed, absorbed,
/// or does not listen for `action`.
pub fn Player::semantic_action(
  self : Player,
  key : String,
  action : String,
) -> Bool {
  if self.in_tick {
    return false
  }
  let action_code = semantic_action_code(action)
  if action_code < 0 {
    return false
  }
  guard self.semantic_target(key) is Some(raw) else { return false }
  let root_machines : Array[(Machine, Array[Double])] = match self.machine {
    Some(m) => [(m, self.values)]
    None => []
  }
  if !can_dispatch_semantic(
      self.frame,
      root_machines,
      self.nested,
      self.nested_by_id,
      self.lists,
      self.lists_by_id,
      raw.host_path,
      0,
      raw.owner_id,
      raw.sd_id,
      action_code,
    ) {
    return false
  }
  let prev_scope = self.events.focus.active_scope
  self.events.focus.active_scope = 0
  ignore(
    dispatch_semantic_along_path(
      self.board,
      self.frame,
      root_machines,
      self.nested,
      self.nested_by_id,
      self.lists,
      self.lists_by_id,
      "",
      raw.host_path,
      0,
      raw.owner_id,
      action_code,
      self.vm_store,
      self.vm_context(),
      self.events,
    ),
  )
  self.events.focus.active_scope = prev_scope
  self.tick(0.0)
  true
}
