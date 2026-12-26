///|
const EMPTY_ARTBOARD : UInt32 = 0xFFFF_FFFFU

///|
priv enum SwappedArtboard {
  Empty
  Unresolved
  Named(Int32)
}

///|
fn swapped_artboard(
  frame : Frame,
  host_id : Int32,
  boards : Array[Board],
  ancestors : Array[Int32],
) -> SwappedArtboard {
  // Why: before the binding writes, the static board and its authored
  // animations still own the slot. Only an explicit empty value clears it.
  guard frame.pose.get((host_id, 197)) is Some(@rive.Uint(raw)) else {
    return Unresolved
  }
  if raw == EMPTY_ARTBOARD {
    return Empty
  }
  if raw > 2147483647U {
    return Unresolved
  }
  let index = raw.reinterpret_as_int()
  match boards.get(index) {
    Some(_) if !ancestors.contains(index) => Named(index)
    _ => Unresolved
  }
}

///|
/// Why: the host owns its 437 child and global overrides even when a
/// different board (or no board) is using the slot.
priv struct HeldVms {
  mut child : NestedVmRuntime?
  globals : Array[NestedVmRuntime]
}

///|
fn NestedInstance::borrows_child(self : NestedInstance) -> Bool {
  match self.host_vm_spec {
    Some(hs) => hs.active is Some(_)
    None => false
  }
}

///|
fn collect_held_vm_roots(
  held : Map[Int32, HeldVms],
  roots : Array[Int32],
) -> Unit {
  for entry in held.values() {
    if entry.child is Some(runtime) && runtime.inst_id >= 0 {
      roots.push(runtime.inst_id)
    }
    for runtime in entry.globals {
      if runtime.inst_id >= 0 {
        roots.push(runtime.inst_id)
      }
    }
  }
}

///|
fn NestedInstance::take_local_vms(
  self : NestedInstance,
  kept : HeldVms,
) -> Unit {
  if self.borrows_child() && kept.child is Some(runtime) {
    self.local_active_vm = Some(runtime)
    kept.child = None
  }
  self.local_global_vms.append(kept.globals)
  kept.globals.clear()
}

///|
fn Player::sync_swapped_host(
  self : Player,
  host_board : Board,
  spec : NestedSpec,
  scene : Scene,
  path : String,
  parent_ctx : Array[Int32],
  ancestors : Array[Int32],
) -> Bool {
  let { frame, nested, nested_by_id, held_vms: held, .. } = scene
  let shown = nested_by_id.get(spec.id).map(i => (i, nested[i]))
  let named = swapped_artboard(frame, spec.id, self.mounts.boards, ancestors)
  match (named, shown) {
    (Unresolved, _) => return false
    (Empty, None) => return false
    (Named(index), Some((_, current))) if current.bound &&
      current.spec.artboard_id == index => return false
    _ => ()
  }
  let released = match shown {
    Some((_, outgoing)) => count_instance_tree(outgoing)
    None => 0
  }
  // Why: a full tree can still shrink. Credit the outgoing subtree before
  // building its replacement, and keep it live until that succeeds.
  self.mounts.used -= released
  let mounted : NestedInstance? = match named {
    Named(index) =>
      self.mounts.try_build(
        { ..spec, artboard_id: index, },
        Slot(host_board, bound=true),
        ancestors.length() - 1,
        ancestors,
      )
    _ => None
  }
  if mounted is None && named is Named(_) {
    self.mounts.used += released
    return false
  }
  let kept = held.get_or_init(spec.id, () => { child: None, globals: [], })
  if shown is Some((_, outgoing)) {
    let outgoing_path = join_source_path(path, nested_path_label(outgoing))
    teardown_instance_events(
      outgoing,
      outgoing_path,
      self.vm_store,
      parent_ctx,
      self.focus,
      self.events,
    )
    if outgoing.local_active_vm is Some(runtime) {
      kept.child = Some(runtime)
    }
    kept.globals.append(outgoing.local_global_vms)
    // Why: two consecutive sources may share an owned default. Clearing
    // the slot or switching model type ends that instance's lifetime.
    if mounted is Some(inst) &&
      !inst.borrows_child() &&
      outgoing.vm_inst_id >= 0 &&
      self.vm_store.get_inst(outgoing.vm_inst_id) is Some(owned) &&
      owned.vm_id == inst.board.view_model_id {
      inst.vm_inst_id = outgoing.vm_inst_id
    }
  }
  if mounted is Some(inst) {
    inst.take_local_vms(kept)
  }
  if kept.child is None && kept.globals.is_empty() {
    held.remove(spec.id)
  }
  // Why: component order also determines lookup of duplicate names.
  let reindex_from = match (shown, mounted) {
    (Some((at, _)), Some(inst)) => {
      nested[at] = inst
      nested.length()
    }
    (Some((at, _)), None) => {
      ignore(nested.remove(at))
      nested_by_id.remove(spec.id)
      at
    }
    (None, Some(inst)) => {
      let at = match
        nested.binary_search_by(sibling => sibling.spec.id.compare(spec.id)) {
        Ok(i) | Err(i) => i
      }
      nested.insert(at, inst)
      at
    }
    (None, None) => return false
  }
  for i in reindex_from..<nested.length() {
    nested_by_id[nested[i].spec.id] = i
  }
  if shown is Some(_) {
    // Why: release unreachable models before binding into a full store.
    self.vm_store.reclaim_unreachable(self.vm_gc_roots())
  }
  if mounted is Some(inst) {
    init_new_instance(inst, self.vm_store, parent_ctx)
  }
  true
}

///|
fn Player::sync_swapped_hosts(
  self : Player,
  board : Board,
  scene : Scene,
  path : String,
  parent_ctx : Array[Int32],
  ancestors : Array[Int32],
) -> Bool {
  let frame = scene.frame
  let mut changed = false
  // Why: a hidden local model still receives updates from its parent.
  for entry in scene.held_vms.values() {
    if entry.child is Some(runtime) {
      sync_nested_vm_from_parent(runtime, frame, self.vm_store)
    }
    for runtime in entry.globals {
      sync_nested_vm_from_parent(runtime, frame, self.vm_store)
    }
  }
  for spec in board.swaps {
    if self.sync_swapped_host(board, spec, scene, path, parent_ctx, ancestors) {
      changed = true
    }
  }
  fn visit(inst : NestedInstance, child_path : String) -> Unit {
    if inst.board.swaps.is_empty() &&
      inst.scene.nested.is_empty() &&
      inst.scene.lists.is_empty() {
      return
    }
    ancestors.push(inst.spec.artboard_id)
    if self.sync_swapped_hosts(
        inst.board,
        inst.scene,
        child_path,
        inst.effective_vm_context(self.vm_store, parent_ctx),
        ancestors,
      ) {
      changed = true
    }
    ignore(ancestors.pop())
  }
  scene.each_child_path(path, visit)
  changed
}

///|
fn Player::sync_swaps(self : Player) -> Bool {
  guard self.has_swaps else { return false }
  self.sync_swapped_hosts(self.board, self.scene, "", self.vm_context(), [
    self.board_index,
  ])
}
