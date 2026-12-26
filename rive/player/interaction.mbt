///|
/// The events of a single artboard evaluation. A timeline, the layer
/// machines and callbacks all report through the same frame and path.
/// The queue is absent during a read or seek. Local delivery and delivery
/// to the parent always have distinct buffers.
priv struct EventPass {
  board : Board
  frame : Frame
  nested : Array[NestedInstance]
  source_path : String
  queue : EventQueue?
  local_pending : Array[EventRecord]
  bubble_out : Array[EventRecord]
}

///|
fn EventPass::new(
  board : Board,
  frame : Frame,
  nested : Array[NestedInstance],
  source_path : String,
  queue : EventQueue?,
  local_pending~ : Array[EventRecord] = [],
  bubble_out~ : Array[EventRecord] = [],
) -> EventPass {
  { board, frame, nested, source_path, queue, local_pending, bubble_out, }
}

///|
priv struct MachineContext {
  events : EventPass
  instance : MachineInstance
  store : VmStore
  vm_context : Array[Int32]
}

///|
fn EventPass::machine(
  self : EventPass,
  instance : MachineInstance,
  store : VmStore,
  vm_context : Array[Int32],
) -> MachineContext {
  { events: self, instance, store, vm_context, }
}

///|
priv struct InputScope {
  board : Board
  scene : Scene
  path : String
  context : Array[Int32]
  store : VmStore
  queue : EventQueue
}

///|
fn InputScope::listener(
  self : InputScope,
  sm : MachineInstance,
  frame? : Frame,
  local_pending~ : Array[EventRecord] = [],
  bubble_out~ : Array[EventRecord] = [],
) -> MachineContext {
  let events = EventPass::new(
    self.board,
    frame.unwrap_or(self.scene.frame),
    self.scene.nested,
    self.path,
    Some(self.queue),
    local_pending~,
    bubble_out~,
  )
  events.machine(sm, self.store, self.context)
}

///|
fn Player::root_scope(self : Player, context : Array[Int32]) -> InputScope {
  {
    board: self.board,
    scene: self.scene,
    path: "",
    context,
    store: self.vm_store,
    queue: self.events,
  }
}

///|
fn NestedInstance::input_scope(
  self : NestedInstance,
  path : String,
  context : Array[Int32],
  store : VmStore,
  queue : EventQueue,
) -> InputScope {
  { board: self.board, scene: self.scene, path, context, store, queue, }
}

///|
fn Player::input_scope(
  self : Player,
  scope_id : Int32,
  context : Array[Int32],
) -> InputScope? {
  if scope_id == 0 {
    Some(self.root_scope(context))
  } else {
    self.scene.find_scope("", context, scope_id, self.vm_store, self.events)
  }
}

///|
fn NestedInstance::find_scope(
  self : NestedInstance,
  path : String,
  parent_ctx : Array[Int32],
  scope_id : Int32,
  store : VmStore,
  queue : EventQueue,
) -> InputScope? {
  let ctx = self.effective_vm_context(store, parent_ctx)
  if self.scene.scope_id == scope_id {
    return Some(self.input_scope(path, ctx, store, queue))
  }
  self.scene.find_scope(path, ctx, scope_id, store, queue)
}

///|
fn Scene::find_scope(
  self : Scene,
  path : String,
  context : Array[Int32],
  scope_id : Int32,
  store : VmStore,
  queue : EventQueue,
) -> InputScope? {
  for inst in self.nested {
    let child_path = join_source_path(path, nested_path_label(inst))
    if inst.find_scope(child_path, context, scope_id, store, queue)
      is Some(found) {
      return Some(found)
    }
  }
  for list in self.lists {
    for i, slot in list.rows {
      guard slot is Some(row) else { continue }
      let child_path = list_row_source_path(path, list, i)
      if row.inst.find_scope(child_path, context, scope_id, store, queue)
        is Some(found) {
        return Some(found)
      }
    }
  }
  None
}

///|
fn InputScope::dispatch_child(
  self : InputScope,
  inst : NestedInstance,
  place : Placement,
  masks : Array[ClipPath],
  path : String,
  event : PointerDispatch,
) -> PointerResult {
  let context = inst.effective_vm_context(self.store, self.context)
  let child = inst.input_scope(path, context, self.store, self.queue)
  let previous = self.queue.enter_focus(inst.scene.scope_id)
  let result = child.dispatch_pointer(event, place, masks)
  self.queue.restore_focus(previous)
  result
}

///|
fn MachineContext::run_actions(
  self : MachineContext,
  actions : Array[ListenerAction],
  source~ : InputSource = SrcNone,
  world_overrides? : Map[Int32, Matrix],
) -> Bool {
  let mut changed = false
  for action in actions {
    if self.run(action, source, world_overrides?) {
      changed = true
    }
  }
  changed
}

///|
fn MachineContext::notify(
  self : MachineContext,
  batch : Array[EventRecord],
  source_nested_id : Int32,
) -> Bool {
  if batch.is_empty() {
    return false
  }
  let mut changed = false
  for listener in self.instance.machine.listener_defs {
    for ev in batch {
      if listener_matches_event(
          listener,
          ev.event_id,
          source_nested_id,
          self.events.board,
        ) {
        if self.run_actions(listener.actions) {
          changed = true
        }
        break
      }
    }
  }
  changed
}

///|
fn MachineContext::apply_local(self : MachineContext) -> Bool {
  let pending = self.events.local_pending
  let mut any_changed = false
  let mut iter = 0
  while !pending.is_empty() && iter < MAX_EVENT_ITERATIONS {
    let batch = pending.copy()
    pending.clear()
    if self.notify(batch, -1) {
      any_changed = true
    }
    iter += 1
  }
  pending.clear()
  any_changed
}

///|
fn MachineContext::dispatch(
  self : MachineContext,
  batch : Array[EventRecord],
  source_nested_id : Int32,
) -> Bool {
  guard self.notify(batch, source_nested_id) else { return false }
  ignore(self.apply_local())
  true
}
