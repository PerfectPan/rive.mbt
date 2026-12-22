///|
priv struct ListenerContext {
  board : Board
  frame : Frame
  machine : Machine
  values : Array[Double]
  nested : Array[NestedInstance]
  source_path : String
  store : VmStore
  vm_context : Array[Int32]
  queue : EventQueue
  local_pending : Array[EventRecord]
  bubble_out : Array[EventRecord]
}

///|
fn instance_machines(inst : NestedInstance) -> Array[Machine] {
  let out : Array[Machine] = []
  for anim in inst.animations {
    if anim.runtime is Machine(sm) {
      out.push(sm.machine)
    }
  }
  out
}

///|
fn instance_machine_runtime(inst : NestedInstance) -> (Machine, Array[Double])? {
  for anim in inst.animations {
    if anim.runtime is Machine(sm) {
      return Some((sm.machine, sm.values))
    }
  }
  None
}

///|
fn find_scope_in_instance(
  inst : NestedInstance,
  source_path : String,
  parent_ctx : Array[Int32],
  scope_id : Int32,
  store : VmStore,
) -> (NestedInstance, String, Array[Int32])? {
  let child_ctx = inst.effective_vm_context(store, parent_ctx)
  if inst.focus_scope_id == scope_id {
    return Some((inst, source_path, child_ctx))
  }
  find_scope_instance(
    inst.nested,
    source_path,
    child_ctx,
    scope_id,
    store,
    lists=inst.lists,
  )
}

///|
fn find_scope_instance(
  nested : Array[NestedInstance],
  parent_path : String,
  parent_ctx : Array[Int32],
  scope_id : Int32,
  store : VmStore,
  lists~ : Array[ComponentListState] = [],
) -> (NestedInstance, String, Array[Int32])? {
  for inst in nested {
    let my_path = join_source_path(parent_path, nested_path_label(inst))
    if find_scope_in_instance(inst, my_path, parent_ctx, scope_id, store)
      is Some(found) {
      return Some(found)
    }
  }
  for list_state in lists {
    for row_idx, row_opt in list_state.rows {
      guard row_opt is Some(row) else { continue }
      let my_path = list_row_source_path(parent_path, list_state, row_idx)
      if find_scope_in_instance(row.inst, my_path, parent_ctx, scope_id, store)
        is Some(found) {
        return Some(found)
      }
    }
  }
  None
}

///|
fn dispatch_scroll_instance(
  inst : NestedInstance,
  transform : Matrix,
  masks : Array[ClipPath],
  origin : (Double, Double)?,
  size : (Double, Double)?,
  pointer : Point,
  delta : Point,
  now : Double,
  parent_is_ltr~ : Bool = true,
) -> Bool {
  dispatch_scroll_artboard(
    inst.board,
    inst.frame,
    inst.scrolls,
    inst.scroll_bars,
    inst.nested,
    inst.nested_by_id,
    transform,
    masks,
    false,
    origin,
    pointer,
    delta,
    now,
    size_override?=size,
    lists=inst.lists,
    lists_by_id=inst.lists_by_id,
    parent_is_ltr~,
    layout_anim=inst.active_layout_anim(),
  )
}

///|
fn dispatch_pointer_instance(
  inst : NestedInstance,
  store : VmStore,
  parent_ctx : Array[Int32],
  queue : EventQueue,
  transform : Matrix,
  masks : Array[ClipPath],
  origin : (Double, Double)?,
  source_path : String,
  world_pt : Point,
  action_kind : Int32,
  button : Int32,
  size : (Double, Double)?,
  scroll_clock : Double,
  hit_text_input_node : Ref[Int32],
  parent_is_ltr~ : Bool = true,
  missing~ : Bool = false,
) -> (Bool, Bool, Array[EventRecord], Bool) {
  let (machine, values) = match instance_machine_runtime(inst) {
    Some(pair) => (Some(pair.0), pair.1)
    None => (None, [])
  }
  let child_ctx = inst.effective_vm_context(store, parent_ctx)
  let prev_scope = queue.focus.active_scope
  queue.focus.active_scope = inst.focus_scope_id
  let result = dispatch_pointer_artboard(
    inst.board,
    inst.frame,
    machine,
    values,
    inst.pointer_state,
    inst.nested,
    inst.nested_by_id,
    transform,
    masks,
    false,
    origin,
    source_path,
    world_pt,
    action_kind,
    button,
    store,
    child_ctx,
    queue,
    size_override?=size,
    scrolls=inst.scrolls,
    scroll_bars=inst.scroll_bars,
    scroll_clock~,
    text_inputs=inst.text_inputs,
    hit_text_input_node~,
    lists=inst.lists,
    lists_by_id=inst.lists_by_id,
    parent_is_ltr~,
    layout_anim=inst.active_layout_anim(),
    text_styles=Some(inst.text_styles),
    missing~,
  )
  queue.focus.active_scope = prev_scope
  result
}

///|
fn ListenerContext::new(
  board : Board,
  frame : Frame,
  machine : Machine,
  values : Array[Double],
  nested : Array[NestedInstance],
  source_path : String,
  store : VmStore,
  vm_context : Array[Int32],
  queue : EventQueue,
  local_pending~ : Array[EventRecord] = [],
  bubble_out~ : Array[EventRecord] = [],
) -> ListenerContext {
  {
    board,
    frame,
    machine,
    values,
    nested,
    source_path,
    store,
    vm_context,
    queue,
    local_pending,
    bubble_out,
  }
}

///|
fn ListenerContext::run(
  self : ListenerContext,
  action : ListenerActionSpec,
  pointer_pos : Point?,
  invocation~ : ListenerInvocation = InvNone,
  input_source~ : InputSource = SrcNone,
  world_overrides? : Map[Int32, Matrix],
) -> Bool {
  execute_listener_action(
    self.board,
    self.frame,
    self.machine,
    self.values,
    self.nested,
    self.source_path,
    action,
    self.store,
    self.vm_context,
    pointer_pos,
    self.queue,
    self.local_pending,
    self.bubble_out,
    invocation~,
    input_source~,
    world_overrides?,
  )
}

///|
fn ListenerContext::run_actions(
  self : ListenerContext,
  actions : Array[ListenerActionSpec],
  pointer_pos : Point?,
  invocation~ : ListenerInvocation = InvNone,
  input_source~ : InputSource = SrcNone,
  world_overrides? : Map[Int32, Matrix],
) -> Bool {
  let mut changed = false
  for action in actions {
    if self.run(
        action,
        pointer_pos,
        invocation~,
        input_source~,
        world_overrides?,
      ) {
      changed = true
    }
  }
  changed
}

///|
fn ListenerContext::notify(
  self : ListenerContext,
  batch : Array[EventRecord],
  source_nested_id : Int32,
) -> Bool {
  if batch.is_empty() {
    return false
  }
  let mut changed = false
  for listener in self.machine.listener_defs {
    for ev in batch {
      if listener_matches_event(
          listener,
          ev.event_id,
          source_nested_id,
          self.board,
        ) {
        if self.run_actions(listener.actions, None) {
          changed = true
        }
        break
      }
    }
  }
  changed
}

///|
fn ListenerContext::apply_local(self : ListenerContext) -> Bool {
  let mut any_changed = false
  let mut iter = 0
  while !self.local_pending.is_empty() && iter < MAX_EVENT_ITERATIONS {
    let batch = self.local_pending.copy()
    self.local_pending.clear()
    if self.notify(batch, -1) {
      any_changed = true
    }
    iter += 1
  }
  self.local_pending.clear()
  any_changed
}

///|
fn ListenerContext::dispatch(
  self : ListenerContext,
  batch : Array[EventRecord],
  source_nested_id : Int32,
) -> Bool {
  guard self.notify(batch, source_nested_id) else { return false }
  ignore(self.apply_local())
  true
}
