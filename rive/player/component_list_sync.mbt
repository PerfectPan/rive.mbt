///|
/// Why: regular and virtual lists spend the same instance budget and must
/// finish all teardown callbacks before the player reclaims unused models.
priv struct ListSync {
  mounts : Mounts
  store : VmStore
  queue : EventQueue
  ancestors : Array[(Int32, (Int32, Int32)?)]
  reclaim_vm : Ref[Bool]
}

///|
fn ListSync::mount(
  self : ListSync,
  host_id : Int32,
  item : VmListItem,
  bid : Int32,
  source : (Int32, Int32)?,
  depth : Int32,
  context : Array[Int32],
  scroll? : ScrollState,
) -> ComponentListRow? {
  if bid < 0 || refuses_nested_list_row(self.ancestors, bid, source, depth) {
    return None
  }
  guard self.mounts.build_list_row_instance(host_id, bid, item.inst_id, depth)
    is Some(inst) else {
    return None
  }
  if scroll is Some(s) {
    match s.pooled_rows.get((host_id, bid)) {
      Some(stack) if !stack.is_empty() =>
        if stack.pop() is Some(snap) {
          apply_pooled_row_snapshot(inst, snap)
        }
      _ => inst.layout_ready = false
    }
  }
  init_new_instance(inst, self.store, context)
  Some({
    item_id: item.item_id,
    item_inst_id: item.inst_id,
    board_id: bid,
    inst,
  })
}

///|
fn ListSync::sync_row(
  self : ListSync,
  row : ComponentListRow,
  path : String,
  context : Array[Int32],
  source : (Int32, Int32)?,
  depth : Int32,
) -> Bool {
  let ctx = row.inst.effective_vm_context(self.store, context)
  self.ancestors.push((row.board_id, source))
  let changed = row.inst.scene.sync_lists(self, path, ctx, depth + 1)
  ignore(self.ancestors.pop())
  changed
}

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
  inst.scene.each_descendant(_ => total += 1)
  total
}

///|
fn Mounts::build_list_row_instance(
  self : Mounts,
  host_id : Int32,
  board_id : Int32,
  vm : Int32,
  depth : Int32,
) -> NestedInstance? {
  let key = self.next_row_key
  self.next_row_key += 1
  let spec : NestedSpec = {
    id: host_id,
    artboard_id: board_id,
    origin_override: -1,
    data_bind_path: [],
    animations: [],
  }
  self.try_build(spec, Row(vm~, key~), depth, [])
}

///|
/// Why: first-frame layout, text and semantics already observe the initial
/// state of a newly mounted row or bound artboard.
fn init_new_instance(
  inst : NestedInstance,
  store : VmStore,
  parent_ctx : Array[Int32],
) -> Unit {
  let child_ctx = inst.effective_vm_context(store, parent_ctx)
  inst.scene.frame.apply_bindings(inst.board, store, child_ctx)
  sync_text_inputs(inst.scene.frame, inst.scene.text_inputs)
  let scene = inst.scene
  for sm in scene.machines {
    let events = EventPass::new(inst.board, scene.frame, scene.nested, "", None)
    let step = events.machine(sm, store, child_ctx)
    if step.can_transition() {
      step.advance_hosted(0)
    }
  }
  inst.scene.frame.apply_bindings(inst.board, store, child_ctx)
  sync_text_inputs(inst.scene.frame, inst.scene.text_inputs)
}

///|
/// Collect all focus scopes owned by `inst` and its descendants.
fn collect_instance_focus_scopes(
  inst : NestedInstance,
  out : Set[Int32],
) -> Unit {
  out.insert(inst.scene.scope_id)
  inst.scene.each_descendant(child => out.insert(child.scene.scope_id))
}

///|
priv enum TeardownStage {
  FlushVm
  ExitPointers
}

///|
/// Run one teardown stage over an instance and its descendants (nested
/// children first, then realized list rows). Only VM flushing reports a
/// child's fired flag to its parent; pointer exit notifies on every bubble.
fn teardown_instance(
  stage : TeardownStage,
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
  let primary_sm = inst.scene.machines.get(0)
  let listener = primary_sm.map(sm => {
    EventPass::new(
      inst.board,
      inst.scene.frame,
      inst.scene.nested,
      my_path,
      Some(queue),
      local_pending~,
      bubble_out~,
    ).machine(sm, store, child_ctx)
  })
  let mut any_fired = false
  inst.scene.each_child_path(my_path, fn(child, path) {
    let (fired, bubble) = teardown_instance(
      stage,
      child,
      path,
      store,
      child_ctx,
      queue,
      depth + 1,
    )
    if stage is FlushVm && fired {
      any_fired = true
    }
    if !bubble.is_empty() &&
      listener is Some(ctx) &&
      ctx.notify(bubble, child.spec.id) {
      any_fired = true
    }
  })
  match stage {
    FlushVm => {
      if listener is Some(ctx) {
        let prev_scope = queue.enter_focus(inst.scene.scope_id)
        if ctx.check_vm_listeners(flush=true) {
          any_fired = true
        }
        if ctx.apply_local() {
          any_fired = true
        }
        queue.restore_focus(prev_scope)
      }
      (any_fired, bubble_out)
    }
    ExitPointers => {
      let has_hover = !inst.scene.pointer_state.hovered.is_empty()
      let has_press = !inst.scene.pointer_state.pressed.is_empty()
      // Why: this machine is discarded here and gets no frame to read what its
      // state fired last. Its own listeners run now, as `applyPendingReports`
      // does.
      if primary_sm is Some(sm) {
        release_held_events(store, sm.held_events, local_pending, flush=true)
      }
      if (has_hover || has_press) && listener is Some(ctx) {
        let prev_scope = queue.enter_focus(inst.scene.scope_id)
        for prev in inst.scene.pointer_state.hovered {
          if ctx.fire_pointer(
              prev,
              1,
              0,
              inst.scene.pointer_state.target_prev_pos.get(prev),
            ) {
            any_fired = true
          }
        }
        queue.restore_focus(prev_scope)
      }
      inst.scene.pointer_state.clear()
      if listener is Some(ctx) {
        if ctx.apply_local() {
          any_fired = true
        }
        // Deliver chained VM listeners (e.g. badge watching row's leftEvent)
        // before the departing row stops advancing.
        if any_fired {
          let mut pass = 0
          while pass < 4 {
            let seq_before = store.seq
            let mut child_mut = false
            for child in inst.scene.nested {
              let child_path = join_source_path(
                my_path,
                nested_path_label(child),
              )
              let (vm_ran, vm_bubble) = teardown_instance(
                FlushVm,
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
              if !vm_bubble.is_empty() && ctx.notify(vm_bubble, child.spec.id) {
                child_mut = true
              }
              ignore(
                child.evaluate(
                  inst.scene.frame,
                  child_path,
                  store,
                  child_ctx,
                  Some(queue),
                  Settle,
                ),
              )
            }
            let (self_vm_ran, _) = teardown_instance(
              FlushVm,
              inst,
              my_path,
              store,
              parent_ctx,
              queue,
              depth,
            )
            if self_vm_ran {
              child_mut = true
            }
            if ctx.apply_local() {
              child_mut = true
            }
            if !child_mut && store.seq == seq_before {
              break
            }
            pass += 1
          }
        }
      }
      (any_fired, bubble_out)
    }
  }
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
  focus.queued_events.append(remaining)
  for ev in departing {
    if inst.find_scope(my_path, parent_ctx, ev.scope_id, store, queue)
      is Some(scope) {
      ignore(scope.dispatch_focus(ev))
    }
  }
}

///|
/// Tear down a mounted list row cleanly before discarding it: flush pointer
/// exits and focus blurs on its instance tree, then return its instance budget.
fn ListSync::unmount(
  self : ListSync,
  list : ComponentListState,
  index : Int32,
  row : ComponentListRow,
  parent_path : String,
  parent_ctx : Array[Int32],
) -> Unit {
  let path = list_row_source_path(parent_path, list, index)
  teardown_instance_events(
    row.inst,
    path,
    self.store,
    parent_ctx,
    self.mounts.focus,
    self.queue,
  )
  self.reclaim_vm.val = true
  self.mounts.release(row.inst)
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
fn Scene::sync_list(
  self : Scene,
  sync : ListSync,
  list_state : ComponentListState,
  parent_path : String,
  parent_ctx : Array[Int32],
  depth : Int32,
) -> Bool {
  let { store, ancestors, reclaim_vm, .. } = sync
  let boards = sync.mounts.boards
  let { frame: parent_frame, scrolls: parent_scrolls, .. } = self
  let is_virtualized = find_list_virtual_scroll(
      parent_frame,
      parent_scrolls,
      list_state.spec.id,
    )
    is Some(_)
  let mode_changed = list_state.virtualized != is_virtualized
  list_state.virtualized = is_virtualized
  if !is_virtualized {
    list_state.window.clear()
  }

  let (items, list_source) = resolve_list_items_for_host(
    list_state, store, parent_ctx, reclaim_vm,
  )
  let new_len = items.length()
  let new_boards = items.map(item => {
    match store.get_inst(item.inst_id) {
      Some(vm_inst) =>
        find_list_row_board(boards, list_state.spec, vm_inst.vm_id)
      None => -1
    }
  })
  let old_items = list_state.items
  let old_boards = list_state.item_boards
  let old_sizes = list_state.item_sizes
  let old_rows = list_state.rows
  let old_len = old_items.length()

  let mut items_same = old_len == new_len && old_rows.length() == new_len
  if items_same {
    for i in 0..<new_len {
      let (item, bid) = (items[i], new_boards[i])
      if !wanted_item_matches(old_items, old_boards, i, item, bid) {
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
      let (item, bid) = (items[prefix], new_boards[prefix])
      if !wanted_item_matches(old_items, old_boards, prefix, item, bid) {
        break
      }
      prefix += 1
    }
    let mut suffix = 0
    while suffix < ends - prefix {
      let i = new_len - 1 - suffix
      let (item, bid) = (items[i], new_boards[i])
      let old_i = old_len - 1 - suffix
      if !wanted_item_matches(old_items, old_boards, old_i, item, bid) {
        break
      }
      suffix += 1
    }

    let new_sizes = new_boards.map(bid => authored_board_size(boards, bid))
    let new_rows : Array[ComponentListRow?] = Array::make(new_len, None)
    let claimed : Array[Bool] = Array::make(old_len, false)
    fn reuse(from : Int32, to : Int32) -> Unit {
      if from < old_rows.length() {
        new_rows[to] = old_rows[from]
      }
      if from < old_sizes.length() {
        new_sizes[to] = old_sizes[from]
      }
      claimed[from] = true
    }
    for i in 0..<prefix {
      reuse(i, i)
    }
    for i in 0..<suffix {
      reuse(old_len - 1 - i, new_len - 1 - i)
    }
    let old_mid_end = old_len - suffix
    let new_mid_end = new_len - suffix
    // Match middle section 1-to-1 by stable `(item_id, item_inst_id, board_id)`
    // so swaps move each row's exact state machine, pointer, cached size, and focus scope.
    let by_id : Map[UInt64, Int32] = Map([])
    for i in prefix..<old_mid_end {
      by_id[old_items[i].item_id] = i
    }
    for i in prefix..<new_mid_end {
      let item = items[i]
      let bid = new_boards[i]
      if bid >= 0 &&
        by_id.get(item.item_id) is Some(k) &&
        !claimed[k] &&
        wanted_item_matches(old_items, old_boards, k, item, bid) {
        reuse(k, i)
      }
    }

    // Tear down removed rows BEFORE creating replacements so pointer exits and
    // focus blurs fire cleanly and budget returns before new allocations.
    for k in 0..<old_len {
      if !claimed[k] && k < old_rows.length() && old_rows[k] is Some(r) {
        sync.unmount(list_state, k, r, parent_path, parent_ctx)
      }
    }

    if !is_virtualized {
      for i, item in items {
        if new_rows[i] is None {
          new_rows[i] = sync.mount(
            list_state.spec.id,
            item,
            new_boards[i],
            list_source,
            depth,
            parent_ctx,
          )
        }
      }
    }
    list_state.items = items
    list_state.item_boards = new_boards
    list_state.item_sizes = new_sizes
    list_state.rows = new_rows
  }

  for row_idx, row_opt in list_state.rows {
    guard row_opt is Some(row) else { continue }
    let row_path = list_row_source_path(parent_path, list_state, row_idx)
    if sync.sync_row(row, row_path, parent_ctx, list_source, depth) {
      structure_changed = true
    }
  }
  structure_changed
}

///|
/// Synchronize every `ArtboardComponentList (559)` under this artboard and its
/// static nested artboards. Returns `true` if any list added/removed/reordered rows.
fn Scene::sync_lists(
  self : Scene,
  sync : ListSync,
  parent_path : String,
  parent_ctx : Array[Int32],
  depth : Int32,
) -> Bool {
  let mut changed = false
  for list in self.lists {
    if self.sync_list(sync, list, parent_path, parent_ctx, depth) {
      changed = true
    }
  }
  for inst in self.nested {
    let child_ctx = inst.effective_vm_context(sync.store, parent_ctx)
    let path = join_source_path(parent_path, nested_path_label(inst))
    if inst.scene.sync_lists(sync, path, child_ctx, depth + 1) {
      changed = true
    }
  }
  changed
}

///|
priv enum ChildPass {
  SettleChildren
  AdvanceChildren(Double, HostSyncs)
  AfterInput
}

///|
/// Why: after input, direct children settle even when collapsed and only
/// row bubbles reach the parent. Rows never inherit a host duration snapshot.
fn EventPass::run_children(
  self : EventPass,
  lists : Array[ComponentListState],
  machine : MachineInstance?,
  pass : ChildPass,
  collapsed : Array[Bool],
  store : VmStore,
  context : Array[Int32],
) -> Bool {
  let { frame, nested, queue, source_path: parent_path, .. } = self
  if nested.is_empty() && lists.is_empty() {
    return false
  }
  let step = match pass {
    AdvanceChildren(dt, syncs) =>
      NestedStep::Advance(dt, settle=machine is Some(_), deferred=syncs)
    SettleChildren | AfterInput => NestedStep::Settle
  }
  fn visit(child : NestedInstance, path : String, update : NestedStep) -> Bool {
    let bubble = child.evaluate(frame, path, store, context, queue, update)
    !bubble.is_empty() &&
    machine is Some(sm) &&
    queue is Some(_) &&
    self.machine(sm, store, context).dispatch(bubble, child.spec.id)
  }
  let mut mutated = false
  for child in nested {
    if pass is AfterInput {
      ignore(child.evaluate(frame, parent_path, store, context, queue, step))
    } else if !is_collapsed(collapsed, child.spec.id) &&
      visit(child, parent_path, step) {
      mutated = true
    }
  }
  let row_step = match step {
    Advance(dt, settle~, deferred~) if !deferred.is_empty() =>
      NestedStep::Advance(dt, settle~, deferred=[])
    _ => step
  }
  for list in lists {
    if is_collapsed(collapsed, list.spec.id) {
      continue
    }
    for i, slot in list.rows {
      if slot is Some(row) &&
        visit(row.inst, list_row_source_path(parent_path, list, i), row_step) {
        mutated = true
      }
    }
  }
  mutated
}

///|
fn Scene::seek_children(
  self : Scene,
  seconds : Double,
  settle : Bool,
  collapsed : Array[Bool],
  store : VmStore,
  context : Array[Int32],
) -> Unit {
  // Why: a collapsed direct child still resets on seek. A collapsed list retains its rows.
  let step = NestedStep::Seek(seconds, settle~)
  fn position(inst : NestedInstance) -> Unit {
    inst.reset()
    if !is_collapsed(collapsed, inst.spec.id) {
      ignore(inst.evaluate(self.frame, "", store, context, None, step))
    }
  }
  self.nested.each(position)
  for list in self.lists {
    if is_collapsed(collapsed, list.spec.id) {
      continue
    }
    for slot in list.rows {
      if slot is Some(row) {
        position(row.inst)
      }
    }
  }
}

///|
fn wanted_item_matches(
  old_items : Array[VmListItem],
  old_boards : Array[Int32],
  idx : Int32,
  item : VmListItem,
  bid : Int32,
) -> Bool {
  old_items[idx].item_id == item.item_id &&
  old_items[idx].inst_id == item.inst_id &&
  old_boards[idx] == bid
}

///|
fn teardown_instance_events(
  inst : NestedInstance,
  path : String,
  store : VmStore,
  parent_ctx : Array[Int32],
  focus : FocusManager,
  queue : EventQueue,
) -> Unit {
  ignore(
    teardown_instance(ExitPointers, inst, path, store, parent_ctx, queue, 0),
  )
  blur_instance_focus_on_teardown(inst, path, focus, store, parent_ctx, queue)
}
