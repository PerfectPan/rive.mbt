///|
const EMPTY_ARTBOARD : UInt32 = 0xFFFF_FFFFU

///|
priv enum SwappedArtboard {
  Empty
  Unresolved
  Named(Int32, Board)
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
    Some(board) if !ancestors.contains(index) => Named(index, board)
    _ => Unresolved
  }
}

///|
fn Player::build_swapped_instance(
  self : Player,
  host_board : Board,
  spec : NestedSpec,
  index : Int32,
  target : Board,
  ancestors : Array[Int32],
) -> NestedInstance? {
  let chain = ancestors.copy()
  chain.push(index)
  guard mount_subtree(
      self.boards,
      target,
      ancestors.length() - 1,
      self.nested_budget,
      self.focus,
      self.next_scope,
      ancestors=chain,
    )
    is Some((focus_scope_id, children, children_by_id)) else {
    return None
  }
  let animations : Array[NestedAnimSpec] = []
  if target.machines.get(0) is Some(m) && m.unsupported == "" {
    animations.push({ id: -1, kind: StateMachine, animation_id: 0, inputs: [], })
  }
  // Why: only matching artboards borrow the local child. A different
  // model must take its own defaults while retaining global overrides.
  let host_vm_spec = match host_board.nested_vms.get(spec.id) {
    Some(hs) =>
      if hs.active is Some(child) && child.vm_id == target.view_model_id {
        Some(hs)
      } else {
        Some({ ..hs, active: None, })
      }
    None => None
  }
  Some(
    make_nested_instance(
      { ..spec, artboard_id: index, animations, },
      text(host_board.frame.objects[spec.id], 4),
      target,
      children,
      children_by_id,
      self.focus,
      focus_scope_id,
      host_vm_spec~,
      data_bind_path_relative=host_board.nested_path_relative.contains(spec.id),
      bound=true,
      text_styles=TextStyles::new(self.boards, ancestors=chain, board=target),
    ),
  )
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
  frame : Frame,
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  path : String,
  parent_ctx : Array[Int32],
  ancestors : Array[Int32],
  held : Map[Int32, HeldVms],
) -> Bool {
  let shown = nested_by_id.get(spec.id).map(i => (i, nested[i]))
  let named = swapped_artboard(frame, spec.id, self.boards, ancestors)
  match (named, shown) {
    (Unresolved, _) => return false
    (Empty, None) => return false
    (Named(index, _), Some((_, current))) if current.bound &&
      current.spec.artboard_id == index => return false
    _ => ()
  }
  let released = match shown {
    Some((_, outgoing)) => count_instance_tree(outgoing)
    None => 0
  }
  // Why: a full tree can still shrink. Credit the outgoing subtree before
  // building its replacement, and keep it live until that succeeds.
  self.nested_budget.val -= released
  let mounted : NestedInstance? = match named {
    Named(index, target) =>
      self.build_swapped_instance(host_board, spec, index, target, ancestors)
    _ => None
  }
  if mounted is None && named is Named(_, _) {
    self.nested_budget.val += released
    return false
  }
  let kept = held.get_or_init(spec.id, () => { child: None, globals: [], })
  if shown is Some((_, outgoing)) {
    let outgoing_path = join_source_path(path, nested_path_label(outgoing))
    ignore(
      exit_instance_pointers_on_teardown(
        outgoing,
        outgoing_path,
        self.vm_store,
        parent_ctx,
        self.events,
        0,
      ),
    )
    blur_instance_focus_on_teardown(
      outgoing,
      outgoing_path,
      self.focus,
      self.vm_store,
      parent_ctx,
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
  frame : Frame,
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  lists : Array[ComponentListState],
  path : String,
  parent_ctx : Array[Int32],
  ancestors : Array[Int32],
  held : Map[Int32, HeldVms],
) -> Bool {
  let mut changed = false
  // Why: a hidden local model still receives updates from its parent.
  for entry in held.values() {
    if entry.child is Some(runtime) {
      sync_nested_vm_from_parent(runtime, frame, self.vm_store)
    }
    for runtime in entry.globals {
      sync_nested_vm_from_parent(runtime, frame, self.vm_store)
    }
  }
  for spec in board.swaps {
    if self.sync_swapped_host(
        board, spec, frame, nested, nested_by_id, path, parent_ctx, ancestors, held,
      ) {
      changed = true
    }
  }
  fn visit(inst : NestedInstance, child_path : String) -> Unit {
    if inst.board.swaps.is_empty() &&
      inst.nested.is_empty() &&
      inst.lists.is_empty() {
      return
    }
    ancestors.push(inst.spec.artboard_id)
    if self.sync_swapped_hosts(
        inst.board,
        inst.frame,
        inst.nested,
        inst.nested_by_id,
        inst.lists,
        child_path,
        inst.effective_vm_context(self.vm_store, parent_ctx),
        ancestors,
        inst.held_vms,
      ) {
      changed = true
    }
    ignore(ancestors.pop())
  }
  for inst in nested {
    visit(inst, join_source_path(path, nested_path_label(inst)))
  }
  for list in lists {
    for row_idx, row in list.rows {
      if row is Some(listed) {
        visit(listed.inst, list_row_source_path(path, list, row_idx))
      }
    }
  }
  changed
}

///|
fn Player::sync_swaps(self : Player) -> Bool {
  if !self.has_swaps {
    return false
  }
  self.sync_swapped_hosts(
    self.board,
    self.frame,
    self.nested,
    self.nested_by_id,
    self.lists,
    "",
    self.vm_context(),
    [self.board_index],
    self.held_vms,
  )
}
