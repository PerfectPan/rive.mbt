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
      text_styles=TextStyles::new(
        boards,
        ancestors=[board_id],
        board=target_board,
      ),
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
/// Collect all `focus_scope_id` values owned by `inst` and its descendants.
fn collect_instance_focus_scopes(
  inst : NestedInstance,
  out : Set[Int32],
) -> Unit {
  out.insert(inst.focus_scope_id)
  for child in inst.nested {
    collect_instance_focus_scopes(child, out)
  }
  for list_state in inst.lists {
    for row_opt in list_state.rows {
      if row_opt is Some(row) {
        collect_instance_focus_scopes(row.inst, out)
      }
    }
  }
}

///|
/// Evaluate pending VM listeners (`ListenerInputTypeViewModel`) on a departing
/// row instance tree so descendants (such as a Badge watching its parent row's
/// `leftEvent`) react to changes written during pointer exit before teardown.
fn flush_teardown_vm_listeners(
  inst : NestedInstance,
  my_path : String,
  store : VmStore,
  parent_ctx : Array[Int32],
  queue : EventQueue,
  depth : Int32,
) -> (Bool, Array[EventRecord]) {
  if depth > MAX_NESTED_DEPTH + 1 {
    return (false, [])
  }
  let child_ctx = inst.effective_vm_context(store, parent_ctx)
  let local_pending : Array[EventRecord] = []
  let bubble_out : Array[EventRecord] = []
  let mut any_fired = false
  let mut primary_sm : NestedMachineState? = None
  for anim in inst.animations {
    if anim.runtime is Machine(sm) {
      primary_sm = Some(sm)
      break
    }
  }
  for child in inst.nested {
    let child_path = join_source_path(my_path, nested_path_label(child))
    let (cf, cb) = flush_teardown_vm_listeners(
      child,
      child_path,
      store,
      child_ctx,
      queue,
      depth + 1,
    )
    if cf {
      any_fired = true
    }
    if !cb.is_empty() && primary_sm is Some(sm) {
      if notify_event_listeners(
          inst.board,
          inst.frame,
          sm.machine,
          sm.values,
          inst.nested,
          my_path,
          cb,
          child.spec.id,
          store,
          child_ctx,
          queue,
          local_pending,
          bubble_out,
        ) {
        any_fired = true
      }
    }
  }
  for list_state in inst.lists {
    for r_idx, r_opt in list_state.rows {
      guard r_opt is Some(sub_row) else { continue }
      let sub_path = list_row_source_path(my_path, list_state, r_idx)
      let (cf, cb) = flush_teardown_vm_listeners(
        sub_row.inst,
        sub_path,
        store,
        child_ctx,
        queue,
        depth + 1,
      )
      if cf {
        any_fired = true
      }
      if !cb.is_empty() && primary_sm is Some(sm) {
        if notify_event_listeners(
            inst.board,
            inst.frame,
            sm.machine,
            sm.values,
            inst.nested,
            my_path,
            cb,
            list_state.spec.id,
            store,
            child_ctx,
            queue,
            local_pending,
            bubble_out,
          ) {
          any_fired = true
        }
      }
    }
  }
  if primary_sm is Some(sm) {
    let prev_scope = queue.focus.active_scope
    queue.focus.active_scope = inst.focus_scope_id
    if check_vm_listeners(
        inst.board,
        inst.frame,
        sm.machine,
        sm.values,
        inst.nested,
        my_path,
        store,
        child_ctx,
        sm.vm_listener_consumed,
        queue,
        local_pending,
        bubble_out,
      ) {
      any_fired = true
    }
    if apply_local_events(
        inst.board,
        inst.frame,
        sm.machine,
        sm.values,
        inst.nested,
        my_path,
        store,
        child_ctx,
        queue,
        local_pending,
        bubble_out,
      ) {
      any_fired = true
    }
    queue.focus.active_scope = prev_scope
  }
  (any_fired, bubble_out)
}

///|
/// Flush pointer exit listeners on a departing row instance tree (children
/// first, then parent, matching `ArtboardComponentList::exitNotedPointers`)
/// so hovered/pressed rows leaving a virtualized window or removed from a list
/// run their exit listeners, settle triggered events, and clear pointer state.
fn exit_instance_pointers_on_teardown(
  inst : NestedInstance,
  my_path : String,
  store : VmStore,
  parent_ctx : Array[Int32],
  queue : EventQueue,
  depth : Int32,
) -> Array[EventRecord] {
  if depth > MAX_NESTED_DEPTH + 1 {
    return []
  }
  let child_ctx = inst.effective_vm_context(store, parent_ctx)
  let local_pending : Array[EventRecord] = []
  let bubble_out : Array[EventRecord] = []
  let mut primary_sm : Machine? = None
  let mut primary_vals : Array[Double] = []
  for anim in inst.animations {
    if anim.runtime is Machine(sm) {
      primary_sm = Some(sm.machine)
      primary_vals = sm.values
      break
    }
  }

  // Exit nested artboards and nested list rows first so their events reach
  // this row's state machine before the row itself is torn down.
  let mut any_fired = false
  for child in inst.nested {
    let child_path = join_source_path(my_path, nested_path_label(child))
    let child_bubble = exit_instance_pointers_on_teardown(
      child,
      child_path,
      store,
      child_ctx,
      queue,
      depth + 1,
    )
    if !child_bubble.is_empty() && primary_sm is Some(m) {
      if notify_event_listeners(
          inst.board,
          inst.frame,
          m,
          primary_vals,
          inst.nested,
          my_path,
          child_bubble,
          child.spec.id,
          store,
          child_ctx,
          queue,
          local_pending,
          bubble_out,
        ) {
        any_fired = true
      }
    }
  }
  for list_state in inst.lists {
    for r_idx, r_opt in list_state.rows {
      guard r_opt is Some(sub_row) else { continue }
      let sub_path = list_row_source_path(my_path, list_state, r_idx)
      let child_bubble = exit_instance_pointers_on_teardown(
        sub_row.inst,
        sub_path,
        store,
        child_ctx,
        queue,
        depth + 1,
      )
      if !child_bubble.is_empty() && primary_sm is Some(m) {
        if notify_event_listeners(
            inst.board,
            inst.frame,
            m,
            primary_vals,
            inst.nested,
            my_path,
            child_bubble,
            list_state.spec.id,
            store,
            child_ctx,
            queue,
            local_pending,
            bubble_out,
          ) {
          any_fired = true
        }
      }
    }
  }

  let has_hover = !inst.pointer_state.hovered.is_empty()
  let has_press = !inst.pointer_state.pressed.is_empty()
  if (has_hover || has_press) && primary_sm is Some(m) {
    let prev_scope = queue.focus.active_scope
    queue.focus.active_scope = inst.focus_scope_id
    for prev in inst.pointer_state.hovered {
      if fire_pointer_listeners(
          inst.board,
          inst.frame,
          m,
          primary_vals,
          inst.nested,
          my_path,
          prev,
          1,
          0,
          store,
          child_ctx,
          inst.pointer_state.target_prev_pos.get(prev),
          queue,
          local_pending,
          bubble_out,
        ) {
        any_fired = true
      }
    }
    queue.focus.active_scope = prev_scope
  }
  inst.pointer_state.clear()

  if primary_sm is Some(m) {
    if apply_local_events(
        inst.board,
        inst.frame,
        m,
        primary_vals,
        inst.nested,
        my_path,
        store,
        child_ctx,
        queue,
        local_pending,
        bubble_out,
      ) {
      any_fired = true
    }
    // Deliver chained VM listeners (e.g. badge watching row's leftEvent)
    // before the departing row stops advancing.
    if any_fired {
      let mut pass = 0
      while pass < 4 {
        let seq_before = store.seq
        let mut child_mut = false
        for child in inst.nested {
          let child_path = join_source_path(my_path, nested_path_label(child))
          let (vm_ran, vm_bubble) = flush_teardown_vm_listeners(
            child,
            child_path,
            store,
            child_ctx,
            queue,
            depth + 1,
          )
          if vm_ran {
            child_mut = true
          }
          if !vm_bubble.is_empty() {
            if notify_event_listeners(
                inst.board,
                inst.frame,
                m,
                primary_vals,
                inst.nested,
                my_path,
                vm_bubble,
                child.spec.id,
                store,
                child_ctx,
                queue,
                local_pending,
                bubble_out,
              ) {
              child_mut = true
            }
          }
          ignore(
            child.settle(inst.frame, child_path, store, child_ctx, Some(queue)),
          )
        }
        let (self_vm_ran, _) = flush_teardown_vm_listeners(
          inst, my_path, store, parent_ctx, queue, depth,
        )
        if self_vm_ran {
          child_mut = true
        }
        if apply_local_events(
            inst.board,
            inst.frame,
            m,
            primary_vals,
            inst.nested,
            my_path,
            store,
            child_ctx,
            queue,
            local_pending,
            bubble_out,
          ) {
          child_mut = true
        }
        if !child_mut && store.seq == seq_before {
          break
        }
        pass += 1
      }
    }
  }
  bubble_out
}

///|
/// Clear primary focus if it resides inside `inst` (or any descendant) and
/// immediately dispatch queued blur listeners on those departing scopes before
/// the row is discarded so row-bound focus state (e.g. `focused = false`)
/// updates reliably.
fn blur_instance_focus_on_teardown(
  inst : NestedInstance,
  my_path : String,
  focus : FocusManager,
  store : VmStore,
  parent_ctx : Array[Int32],
  queue : EventQueue,
) -> Unit {
  let scopes : Set[Int32] = Set([])
  collect_instance_focus_scopes(inst, scopes)
  if focus.primary >= 0 && focus.primary < focus.nodes.length() {
    let p_scope = focus.nodes[focus.primary].scope_id
    if scopes.contains(p_scope) {
      focus.clear_focus(ends_reveal=false)
    }
  }
  if focus.queued_events.is_empty() {
    return
  }
  let remaining : Array[FocusEventItem] = []
  let departing : Array[FocusEventItem] = []
  for ev in focus.queued_events {
    if scopes.contains(ev.scope_id) {
      departing.push(ev)
    } else {
      remaining.push(ev)
    }
  }
  if departing.is_empty() {
    return
  }
  focus.queued_events.clear()
  for ev in remaining {
    focus.queued_events.push(ev)
  }
  for ev in departing {
    ignore(
      dispatch_instance_focus_event(
        inst,
        my_path,
        parent_ctx,
        ev.scope_id,
        ev.target_id,
        ev.is_focus,
        ev.by_traversal,
        store,
        queue,
      ),
    )
  }
}

///|
/// Tear down a mounted list row cleanly before discarding it: flush pointer
/// exits and focus blurs on its instance tree, then return its instance budget.
fn teardown_list_row(
  list_state : ComponentListState,
  row_idx : Int32,
  row : ComponentListRow,
  parent_path : String,
  store : VmStore,
  parent_ctx : Array[Int32],
  budget : Ref[Int32],
  focus : FocusManager,
  queue : EventQueue,
  reclaim_vm : Ref[Bool],
) -> Unit {
  let row_path = list_row_source_path(parent_path, list_state, row_idx)
  ignore(
    exit_instance_pointers_on_teardown(
      row.inst,
      row_path,
      store,
      parent_ctx,
      queue,
      0,
    ),
  )
  blur_instance_focus_on_teardown(
    row.inst,
    row_path,
    focus,
    store,
    parent_ctx,
    queue,
  )
  reclaim_vm.val = true
  budget.val -= count_instance_tree(row.inst)
  if budget.val < 0 {
    budget.val = 0
  }
}

///|
fn authored_board_size(
  boards : Array[Board],
  board_id : Int32,
) -> (Double, Double) {
  match boards.get(board_id) {
    Some(b) =>
      (
        sanitize_virtual_dim(b.frame.num(0, 7, 0.0)),
        sanitize_virtual_dim(b.frame.num(0, 8, 0.0)),
      )
    None => (0.0, 0.0)
  }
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
/// When the host sits under a virtualized `ScrollConstraint (521)`, items and
/// cached sizes are updated without eagerly mounting rows outside the window.
fn sync_component_list_host(
  boards : Array[Board],
  parent_frame : Frame,
  parent_scrolls : Array[ScrollState],
  list_state : ComponentListState,
  parent_path : String,
  store : VmStore,
  parent_ctx : Array[Int32],
  depth : Int32,
  budget : Ref[Int32],
  focus : FocusManager,
  queue : EventQueue,
  next_scope : Ref[Int32],
  next_row_key : Ref[Int32],
  ancestors : Array[(Int32, (Int32, Int32)?)],
  reclaim_vm : Ref[Bool],
) -> Bool {
  let is_virtualized = find_list_virtual_scroll(
      parent_frame,
      parent_scrolls,
      list_state.spec.id,
    )
    is Some(_)
  let mode_changed = list_state.virtualized != is_virtualized
  list_state.virtualized = is_virtualized
  if !is_virtualized {
    list_state.window_order.clear()
    list_state.window_visible.clear()
  }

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

  let old_items = list_state.items
  let old_boards = list_state.item_boards
  let old_sizes = list_state.item_sizes
  let old_rows = list_state.rows
  let old_len = old_items.length()

  let mut items_same = old_len == new_len && old_rows.length() == new_len
  if items_same {
    for i in 0..<new_len {
      let (item, bid) = desired[i]
      if old_items[i].item_id != item.item_id ||
        old_items[i].inst_id != item.inst_id ||
        old_boards[i] != bid {
        items_same = false
        break
      }
      if !is_virtualized && !row_matches_item(old_rows[i], item, bid) {
        if old_rows[i] is None &&
          bid >= 0 &&
          refuses_nested_list_row(ancestors, bid, list_source, depth) {
          continue
        }
        items_same = false
        break
      }
    }
  }

  let mut structure_changed = mode_changed
  if !items_same || mode_changed {
    structure_changed = true
    let ends = old_len.min(new_len)
    let mut prefix = 0
    while prefix < ends {
      let (item, bid) = desired[prefix]
      if old_items[prefix].item_id != item.item_id ||
        old_items[prefix].inst_id != item.inst_id ||
        old_boards[prefix] != bid {
        break
      }
      prefix += 1
    }
    let mut suffix = 0
    while suffix < ends - prefix {
      let (item, bid) = desired[new_len - 1 - suffix]
      let old_i = old_len - 1 - suffix
      if old_items[old_i].item_id != item.item_id ||
        old_items[old_i].inst_id != item.inst_id ||
        old_boards[old_i] != bid {
        break
      }
      suffix += 1
    }

    let new_items : Array[VmListItem] = Array::makei(new_len, fn(i) {
      desired[i].0
    })
    let new_boards : Array[Int32] = Array::makei(new_len, fn(i) { desired[i].1 })
    let new_sizes : Array[(Double, Double)] = Array::makei(new_len, fn(i) {
      authored_board_size(boards, desired[i].1)
    })
    let new_rows : Array[ComponentListRow?] = Array::make(new_len, None)
    let claimed : Array[Bool] = Array::make(old_len, false)

    for i in 0..<prefix {
      if i < old_rows.length() {
        new_rows[i] = old_rows[i]
      }
      if i < old_sizes.length() {
        new_sizes[i] = old_sizes[i]
      }
      claimed[i] = true
    }
    for i in 0..<suffix {
      let ni = new_len - 1 - i
      let oi = old_len - 1 - i
      if oi < old_rows.length() {
        new_rows[ni] = old_rows[oi]
      }
      if oi < old_sizes.length() {
        new_sizes[ni] = old_sizes[oi]
      }
      claimed[oi] = true
    }

    let old_mid_end = old_len - suffix
    let new_mid_end = new_len - suffix
    // Match middle section 1-to-1 by stable `(item_id, item_inst_id, board_id)`
    // so swaps move each row's exact state machine, pointer, cached size, and focus scope.
    for i in prefix..<new_mid_end {
      let (item, bid) = desired[i]
      if bid < 0 {
        continue
      }
      for k in prefix..<old_mid_end {
        if !claimed[k] &&
          old_items[k].item_id == item.item_id &&
          old_items[k].inst_id == item.inst_id &&
          old_boards[k] == bid {
          claimed[k] = true
          if k < old_rows.length() {
            new_rows[i] = old_rows[k]
          }
          if k < old_sizes.length() {
            new_sizes[i] = old_sizes[k]
          }
          break
        }
      }
    }

    // Tear down removed rows BEFORE creating replacements so pointer exits and
    // focus blurs fire cleanly and budget returns before new allocations.
    for k in 0..<old_len {
      if !claimed[k] && k < old_rows.length() && old_rows[k] is Some(r) {
        teardown_list_row(
          list_state, k, r, parent_path, store, parent_ctx, budget, focus, queue,
          reclaim_vm,
        )
      }
    }

    if !is_virtualized {
      for i in 0..<new_len {
        if new_rows[i] is Some(_) {
          continue
        }
        let (item, bid) = desired[i]
        if bid < 0 ||
          refuses_nested_list_row(ancestors, bid, list_source, depth) {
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
    }
    list_state.items = new_items
    list_state.item_boards = new_boards
    list_state.item_sizes = new_sizes
    list_state.rows = new_rows
  }

  for row_idx, row_opt in list_state.rows {
    guard row_opt is Some(row) else { continue }
    let row_ctx = row.inst.effective_vm_context(store, parent_ctx)
    let row_path = list_row_source_path(parent_path, list_state, row_idx)
    ancestors.push((row.board_id, list_source))
    if sync_component_lists_tree(
        boards,
        row.inst.frame,
        row.inst.scrolls,
        row.inst.nested,
        row.inst.lists,
        row_path,
        store,
        row_ctx,
        depth + 1,
        budget,
        focus,
        queue,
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
  parent_frame : Frame,
  parent_scrolls : Array[ScrollState],
  nested : Array[NestedInstance],
  lists : Array[ComponentListState],
  parent_path : String,
  store : VmStore,
  parent_ctx : Array[Int32],
  depth : Int32,
  budget : Ref[Int32],
  focus : FocusManager,
  queue : EventQueue,
  next_scope : Ref[Int32],
  next_row_key : Ref[Int32],
  ancestors : Array[(Int32, (Int32, Int32)?)],
  reclaim_vm : Ref[Bool],
) -> Bool {
  let mut changed = false
  for list_state in lists {
    if sync_component_list_host(
        boards, parent_frame, parent_scrolls, list_state, parent_path, store, parent_ctx,
        depth, budget, focus, queue, next_scope, next_row_key, ancestors, reclaim_vm,
      ) {
      changed = true
    }
  }
  for inst in nested {
    let child_ctx = inst.effective_vm_context(store, parent_ctx)
    let child_path = join_source_path(parent_path, nested_path_label(inst))
    if sync_component_lists_tree(
        boards,
        inst.frame,
        inst.scrolls,
        inst.nested,
        inst.lists,
        child_path,
        store,
        child_ctx,
        depth + 1,
        budget,
        focus,
        queue,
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
