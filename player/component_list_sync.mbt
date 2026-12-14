///|
/// Mirrors `ArtboardComponentList::refusesNestedRow`: stop direct self-cycles
/// where the same `(board_id, list_source)` is already active on the ancestor
/// stack, and enforce `MAX_NESTED_DEPTH`.
fn refuses_nested_list_row(
  ancestors : Array[(Int32, (Int32, Int32)?)],
  target_board_id : Int32,
  list_source : (Int32, Int32)?,
  depth : Int32,
) -> Bool {
  if depth >= MAX_NESTED_DEPTH {
    return true
  }
  if list_source is Some(src) {
    for anc in ancestors {
      if anc.0 == target_board_id && anc.1 == Some(src) {
        return true
      }
    }
  }
  false
}

///|
/// Count total nested + list-row artboard instances owned by `inst` (including
/// itself) so removing a row returns its exact instance budget.
fn count_instance_tree(inst : NestedInstance) -> Int32 {
  let mut total = 1
  for child in inst.nested {
    total += count_instance_tree(child)
  }
  for list_state in inst.lists {
    for row_opt in list_state.rows {
      if row_opt is Some(row) {
        total += count_instance_tree(row.inst)
      }
    }
  }
  total
}

///|
/// Instantiate one mounted row artboard with its default state machine and
/// isolated runtime state, reusing the shared `NestedInstance` construction
/// helpers. Returns `None` if depth or total instance limits stop it.
fn build_list_row_instance(
  boards : Array[Board],
  host_id : Int32,
  board_id : Int32,
  item_inst_id : Int32,
  row_key : Int32,
  depth : Int32,
  budget : Ref[Int32],
  focus : FocusManager,
  next_scope : Ref[Int32],
) -> NestedInstance? {
  if depth >= MAX_NESTED_DEPTH || budget.val >= MAX_NESTED_INSTANCES_HARD {
    return None
  }
  guard boards.get(board_id) is Some(target_board) else { return None }
  let saved_budget = budget.val
  let saved_scope = next_scope.val
  budget.val += 1
  let focus_scope_id = next_scope.val
  next_scope.val += 1
  let (children, children_by_id) = build_nested_instances(
    boards,
    target_board,
    depth + 1,
    budget,
    focus,
    next_scope,
  ) catch {
    _ => {
      budget.val = saved_budget
      next_scope.val = saved_scope
      return None
    }
  }
  let anim_specs : Array[NestedAnimSpec] = []
  let default_idx = if target_board.info.default_machine >= 0 {
    target_board.info.default_machine
  } else {
    0
  }
  if target_board.machines.get(default_idx) is Some(m) && m.unsupported == "" {
    anim_specs.push({
      id: -1,
      kind: StateMachine,
      animation_id: default_idx,
      inputs: [],
    })
  }
  let synth_spec : NestedSpec = {
    id: host_id,
    artboard_id: board_id,
    origin_override: -1,
    data_bind_path: [],
    animations: anim_specs,
  }
  Some(
    make_nested_instance(
      synth_spec,
      target_board.info.name,
      target_board,
      children,
      children_by_id,
      focus,
      focus_scope_id,
      vm_inst_id=item_inst_id,
      list_row_key=row_key,
    ),
  )
}

///|
/// Initialize a freshly mounted row: apply its initial bindings and enter its
/// default state machine's initial state so first-frame layout/text/semantics
/// observe the active state immediately (matching `updateList`).
fn init_new_list_row(
  inst : NestedInstance,
  store : VmStore,
  parent_ctx : Array[Int32],
) -> Unit {
  let child_ctx = inst.effective_vm_context(store, parent_ctx)
  apply_board_bindings(
    inst.board,
    inst.frame,
    store,
    child_ctx,
    inst.applied_once,
    inst.bind_sync,
  )
  sync_text_inputs(inst.frame, inst.text_inputs)
  let empty_pending : Array[EventRecord] = []
  let empty_bubble : Array[EventRecord] = []
  for anim in inst.animations {
    if anim.runtime is Machine(sm) {
      if machine_can_transition(
          inst.board,
          inst.frame,
          sm.machine,
          sm.cursors,
          sm.values,
          inst.board.clips,
          store,
          child_ctx,
        ) {
        evaluate_nested_machine(
          inst.board,
          inst.frame,
          sm,
          inst.nested,
          "",
          Some(0.0),
          false,
          store,
          child_ctx,
          None,
          empty_pending,
          empty_bubble,
        )
      }
    }
  }
  apply_board_bindings(
    inst.board,
    inst.frame,
    store,
    child_ctx,
    inst.applied_once,
    inst.bind_sync,
  )
  sync_text_inputs(inst.frame, inst.text_inputs)
}

///|
fn row_matches_item(
  row_opt : ComponentListRow?,
  item : VmListItem,
  board_id : Int32,
) -> Bool {
  match row_opt {
    Some(r) =>
      r.item_id == item.item_id &&
      r.item_inst_id == item.inst_id &&
      r.board_id == board_id
    None => board_id < 0
  }
}

///|
/// Reconcile one `ComponentListState` against its current ViewModel list items.
/// Matches surviving rows by stable `VmListItem.item_id` (preserving state
/// across swaps even when two rows share the same VM instance, while giving
/// fresh insertions reusing a reclaimed VM slot a clean row instance).
fn sync_component_list_host(
  boards : Array[Board],
  list_state : ComponentListState,
  store : VmStore,
  parent_ctx : Array[Int32],
  depth : Int32,
  budget : Ref[Int32],
  focus : FocusManager,
  next_scope : Ref[Int32],
  next_row_key : Ref[Int32],
  ancestors : Array[(Int32, (Int32, Int32)?)],
  reclaim_vm : Ref[Bool],
) -> Bool {
  let (items, list_source) = resolve_list_items_for_host(
    list_state, store, parent_ctx, reclaim_vm,
  )
  let new_len = items.length()
  let desired : Array[(VmListItem, Int32)] = []
  for item in items {
    let bid = match store.get_inst(item.inst_id) {
      Some(vm_inst) =>
        find_list_row_board(boards, list_state.spec, vm_inst.vm_id)
      None => -1
    }
    desired.push((item, bid))
  }

  let old_rows = list_state.rows
  let old_len = old_rows.length()
  let mut same = old_len == new_len
  if same {
    for i in 0..<new_len {
      let (item, bid) = desired[i]
      if !row_matches_item(old_rows[i], item, bid) {
        if old_rows[i] is None &&
          bid >= 0 &&
          refuses_nested_list_row(ancestors, bid, list_source, depth) {
          continue
        }
        same = false
        break
      }
    }
  }

  let mut structure_changed = false
  if !same {
    structure_changed = true
    let ends = old_len.min(new_len)
    let mut prefix = 0
    while prefix < ends {
      let (item, bid) = desired[prefix]
      if !row_matches_item(old_rows[prefix], item, bid) {
        break
      }
      prefix += 1
    }
    let mut suffix = 0
    while suffix < ends - prefix {
      let (item, bid) = desired[new_len - 1 - suffix]
      if !row_matches_item(old_rows[old_len - 1 - suffix], item, bid) {
        break
      }
      suffix += 1
    }
    let new_rows : Array[ComponentListRow?] = Array::make(new_len, None)
    let claimed : Array[Bool] = Array::make(old_len, false)
    for i in 0..<prefix {
      new_rows[i] = old_rows[i]
      claimed[i] = true
    }
    for i in 0..<suffix {
      new_rows[new_len - 1 - i] = old_rows[old_len - 1 - i]
      claimed[old_len - 1 - i] = true
    }

    let old_mid_end = old_len - suffix
    let new_mid_end = new_len - suffix
    // Match middle section 1-to-1 by stable `(item_id, item_inst_id, board_id)`
    // so swaps move each row's exact state machine, pointer, and focus scope.
    for i in prefix..<new_mid_end {
      let (item, bid) = desired[i]
      if bid < 0 {
        continue
      }
      for k in prefix..<old_mid_end {
        if !claimed[k] && row_matches_item(old_rows[k], item, bid) {
          claimed[k] = true
          new_rows[i] = old_rows[k]
          break
        }
      }
    }

    // Release budget for removed rows BEFORE creating replacements so
    // replacing a large list stays within `MAX_NESTED_INSTANCES_HARD`, and
    // reclaim any ViewModel instances that were only pinned by dropped rows.
    for k in 0..<old_len {
      if !claimed[k] && old_rows[k] is Some(r) {
        reclaim_vm.val = true
        budget.val -= count_instance_tree(r.inst)
        if budget.val < 0 {
          budget.val = 0
        }
      }
    }

    for i in prefix..<new_mid_end {
      if new_rows[i] is Some(_) {
        continue
      }
      let (item, bid) = desired[i]
      if bid < 0 || refuses_nested_list_row(ancestors, bid, list_source, depth) {
        continue
      }
      let row_key = next_row_key.val
      next_row_key.val += 1
      if build_list_row_instance(
          boards,
          list_state.spec.id,
          bid,
          item.inst_id,
          row_key,
          depth,
          budget,
          focus,
          next_scope,
        )
        is Some(inst) {
        init_new_list_row(inst, store, parent_ctx)
        new_rows[i] = Some({
          row_key,
          item_id: item.item_id,
          item_inst_id: item.inst_id,
          board_id: bid,
          inst,
        })
      }
    }
    list_state.rows = new_rows
  }

  for row_opt in list_state.rows {
    guard row_opt is Some(row) else { continue }
    let row_ctx = row.inst.effective_vm_context(store, parent_ctx)
    ancestors.push((row.board_id, list_source))
    if sync_component_lists_tree(
        boards,
        row.inst.nested,
        row.inst.lists,
        store,
        row_ctx,
        depth + 1,
        budget,
        focus,
        next_scope,
        next_row_key,
        ancestors,
        reclaim_vm,
      ) {
      structure_changed = true
    }
    ignore(ancestors.pop())
  }
  structure_changed
}

///|
/// Synchronize every `ArtboardComponentList (559)` under this artboard and its
/// static nested artboards. Returns `true` if any list added/removed/reordered rows.
fn sync_component_lists_tree(
  boards : Array[Board],
  nested : Array[NestedInstance],
  lists : Array[ComponentListState],
  store : VmStore,
  parent_ctx : Array[Int32],
  depth : Int32,
  budget : Ref[Int32],
  focus : FocusManager,
  next_scope : Ref[Int32],
  next_row_key : Ref[Int32],
  ancestors : Array[(Int32, (Int32, Int32)?)],
  reclaim_vm : Ref[Bool],
) -> Bool {
  let mut changed = false
  for list_state in lists {
    if sync_component_list_host(
        boards, list_state, store, parent_ctx, depth, budget, focus, next_scope,
        next_row_key, ancestors, reclaim_vm,
      ) {
      changed = true
    }
  }
  for inst in nested {
    let child_ctx = inst.effective_vm_context(store, parent_ctx)
    if sync_component_lists_tree(
        boards,
        inst.nested,
        inst.lists,
        store,
        child_ctx,
        depth + 1,
        budget,
        focus,
        next_scope,
        next_row_key,
        ancestors,
        reclaim_vm,
      ) {
      changed = true
    }
  }
  changed
}

///|
fn advance_component_lists(
  parent_board : Board,
  parent_frame : Frame,
  parent_machine : Machine?,
  parent_values : Array[Double],
  parent_nested : Array[NestedInstance],
  lists : Array[ComponentListState],
  parent_path : String,
  dt : Double,
  settle : Bool,
  collapsed : Array[Bool],
  store : VmStore,
  parent_ctx : Array[Int32],
  queue : EventQueue?,
  local_pending : Array[EventRecord],
  bubble_out : Array[EventRecord],
) -> Bool {
  let mut mutated = false
  for list_state in lists {
    let host_id = list_state.spec.id
    if is_collapsed(collapsed, host_id) {
      continue
    }
    for row_idx, row_opt in list_state.rows {
      guard row_opt is Some(row) else { continue }
      let row_path = list_row_source_path(parent_path, list_state, row_idx)
      let child_bubble = row.inst.advance(
        parent_frame, row_path, dt, settle, store, parent_ctx, queue,
      )
      if !child_bubble.is_empty() {
        if parent_machine is Some(m) && queue is Some(q) {
          if notify_event_listeners(
              parent_board, parent_frame, m, parent_values, parent_nested, parent_path,
              child_bubble, host_id, store, parent_ctx, q, local_pending, bubble_out,
            ) {
            mutated = true
            ignore(
              apply_local_events(
                parent_board, parent_frame, m, parent_values, parent_nested, parent_path,
                store, parent_ctx, q, local_pending, bubble_out,
              ),
            )
          }
        }
      }
    }
  }
  mutated
}

///|
fn settle_component_lists(
  parent_board : Board,
  parent_frame : Frame,
  parent_machine : Machine?,
  parent_values : Array[Double],
  parent_nested : Array[NestedInstance],
  lists : Array[ComponentListState],
  parent_path : String,
  collapsed : Array[Bool],
  store : VmStore,
  parent_ctx : Array[Int32],
  queue : EventQueue?,
  local_pending : Array[EventRecord],
  bubble_out : Array[EventRecord],
) -> Unit {
  for list_state in lists {
    let host_id = list_state.spec.id
    if is_collapsed(collapsed, host_id) {
      continue
    }
    for row_idx, row_opt in list_state.rows {
      guard row_opt is Some(row) else { continue }
      let row_path = list_row_source_path(parent_path, list_state, row_idx)
      let child_bubble = row.inst.settle(
        parent_frame, row_path, store, parent_ctx, queue,
      )
      if !child_bubble.is_empty() {
        if parent_machine is Some(m) && queue is Some(q) {
          if notify_event_listeners(
              parent_board, parent_frame, m, parent_values, parent_nested, parent_path,
              child_bubble, host_id, store, parent_ctx, q, local_pending, bubble_out,
            ) {
            ignore(
              apply_local_events(
                parent_board, parent_frame, m, parent_values, parent_nested, parent_path,
                store, parent_ctx, q, local_pending, bubble_out,
              ),
            )
          }
        }
      }
    }
  }
}

///|
fn seek_component_lists(
  parent_frame : Frame,
  lists : Array[ComponentListState],
  seconds : Double,
  settle : Bool,
  collapsed : Array[Bool],
  store : VmStore,
  parent_ctx : Array[Int32],
) -> Unit {
  for list_state in lists {
    if is_collapsed(collapsed, list_state.spec.id) {
      continue
    }
    for row_opt in list_state.rows {
      guard row_opt is Some(row) else { continue }
      row.inst.seek(parent_frame, seconds, settle, collapsed, store, parent_ctx)
    }
  }
}

///|
fn reset_component_lists(lists : Array[ComponentListState]) -> Unit {
  for list_state in lists {
    for row_opt in list_state.rows {
      if row_opt is Some(row) {
        row.inst.reset()
      }
    }
  }
}
