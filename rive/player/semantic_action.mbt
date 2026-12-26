///|
/// Hard cap on a semantic action or focus key.
const MAX_SEMANTIC_KEY_LEN : Int32 = 256

///|
fn Player::semantic_target(self : Player, key : String) -> RawSemanticNode? {
  if key.is_empty() || key.length() > MAX_SEMANTIC_KEY_LEN {
    return None
  }
  let mut target = None
  self.visit_semantics((node, _, _) => {
    if node.key == key {
      target = Some(node)
    }
  })
  target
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
let semantic_actions : Array[String] = ["tap", "increase", "decrease"]

///|
fn listener_matches_semantic(
  listener : ListenerDef,
  action_code : Int32,
) -> Bool {
  guard action_code is (0 | 1 | 2) else { return false }
  listener.triggers.any(tr => {
    tr.kind == 16 &&
    (
      tr.semantic_actions.is_empty() ||
      tr.semantic_actions.contains(action_code)
    )
  })
}

///|
fn machine_listens_semantic(
  m : Machine,
  owner_id : Int32,
  action_code : Int32,
) -> Bool {
  m.listener_defs.any(listener => {
    listener.target == owner_id &&
    listener_matches_semantic(listener, action_code)
  })
}

///|
/// Matches `StateMachineInstance` semantic listener registration: a listener
/// targeting a component binds to its first `SemanticData` child only.
fn is_first_semantic_data_of_owner(
  f : Frame,
  owner_id : Int32,
  sd_id : Int32,
) -> Bool {
  guard f.children.get(owner_id) is Some(children) else { return false }
  children.iter().find_first(child => f.objects[child].kind == 668) ==
  Some(sd_id)
}

///|
fn collect_semantic_actions(
  owner_id : Int32,
  machines : Array[MachineInstance],
) -> Array[String] {
  let actions : Array[String] = []
  for code, name in semantic_actions {
    if machines.any(m => machine_listens_semantic(m.machine, owner_id, code)) {
      actions.push(name)
    }
  }
  actions
}

///|
/// Walk down `host_path` to run matching semantic listeners. Listener actions
/// append events to `local_pending` and `bubble_out`; `apply_local` drains local
/// events through this machine's listeners before each parent machine's
/// `dispatch` notifies on the bubble batch.
fn InputScope::dispatch_semantic(
  self : InputScope,
  raw : RawSemanticNode,
  step : Int32,
  action : Int32,
) -> Array[EventRecord] {
  let { store, context, queue, path: source_path, .. } = self
  let local_pending : Array[EventRecord] = []
  let bubble_out : Array[EventRecord] = []
  let child = if raw.host_path.get(step) is Some({ inst, row, }) {
    let host = inst.spec.id
    let path = match row {
      Some((list, index)) => list_row_source_path(source_path, list, index)
      None => join_source_path(source_path, nested_path_label(inst))
    }
    let child_ctx = inst.effective_vm_context(store, context)
    let prev = queue.enter_focus(inst.scene.scope_id)
    let scope = inst.input_scope(path, child_ctx, store, queue)
    let batch = scope.dispatch_semantic(raw, step + 1, action)
    queue.restore_focus(prev)
    if batch.is_empty() {
      return bubble_out
    }
    Some((host, batch))
  } else {
    None
  }
  for sm in self.scene.machines {
    let ctx = self.listener(sm, local_pending~, bubble_out~)
    match child {
      Some((host, batch)) => ignore(ctx.dispatch(batch, host))
      None => {
        for listener in sm.machine.listener_defs {
          if listener.target == raw.owner_id &&
            listener_matches_semantic(listener, action) {
            ignore(ctx.run_actions(listener.actions))
          }
        }
        ignore(ctx.apply_local())
      }
    }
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
  // Why: this fresh snapshot already matched the first semantic child and
  // the mounted machines. Reject misses before creating any VM context.
  guard semantic_actions.search(action) is Some(action_code) &&
    self.semantic_target(key) is Some(raw) &&
    raw.actions.contains(action) else {
    return false
  }
  let prev = self.events.enter_focus(0)
  ignore(
    self.root_scope(self.vm_context()).dispatch_semantic(raw, 0, action_code),
  )
  self.events.restore_focus(prev)
  self.tick(0.0)
  true
}
