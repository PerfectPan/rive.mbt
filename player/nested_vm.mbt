///|
/// Scalar `ViewModelInstanceValue` child owned by an artboard-local `437`
/// `ViewModelInstance` under a `NestedArtboard`.
priv struct NestedVmPropSpec {
  comp_id : Int32
  prop_id : Int32
  kind : Int32
  write_back : Bool
}

///|
/// Artboard-local `437` ViewModelInstance attached to a `NestedArtboard`.
/// Distinguishes standard stateful local instances from global overrides.
priv struct NestedVmSpec {
  vm_id : Int32
  props : Array[NestedVmPropSpec]
  has_write_back : Bool
}

///|
/// All artboard-local `437` definitions attached to one `NestedArtboard` host.
priv struct NestedHostVmSpec {
  active : NestedVmSpec?
  globals : Array[NestedVmSpec]
  extra_standard : Bool
}

///|
/// Live per-player runtime handle for one artboard-local `437` override or
/// stateful ViewModel instance, tracking the last value synced from the parent
/// artboard's live `Frame` and the corresponding cell change sequence so child
/// mutations can be distinguished from parent updates.
priv struct NestedVmRuntime {
  spec : NestedVmSpec
  inst_id : Int32
  synced_vals : Array[@rive.RivValue?]
  synced_seqs : Array[UInt64]
  /// The clock step in which a sync from the parent last changed each cell,
  /// zero until one does.
  synced_steps : Array[UInt64]
  wrote_parent : Array[Bool]
}

///|
/// A cell that a sync from the host wrote into an artboard's local view model
/// in the running evaluation, with the change counter the sync left.
///
/// Why: upstream writes it in the host's update pass, after the state machines
/// the artboard hosts read their sources for the frame. They read it with the
/// value of the frame before and take the new one in the next.
priv struct HostSync {
  cell : (Int32, Int32)
  seq : UInt64
}

///|
type HostSyncs = Array[HostSync]

///|
/// `host_syncs` appends the cells that a sync from the host changed in clock
/// step `step`, each with the change counter the sync left.
fn NestedVmRuntime::host_syncs(
  self : NestedVmRuntime,
  step : UInt64,
  out : HostSyncs,
) -> Unit {
  for i, p in self.spec.props {
    if self.synced_steps[i] == step {
      out.push({ cell: (self.inst_id, p.prop_id), seq: self.synced_seqs[i], })
    }
  }
}

///|
/// A rebind of the host: the values the new host holds for this model's cells
/// count as written by it in the first evaluation after clock step `step`.
fn NestedVmRuntime::rebound(self : NestedVmRuntime, step : UInt64) -> Unit {
  for i, _ in self.spec.props {
    self.synced_steps[i] = step + 1UL
  }
}

///|
fn nested_vm_prop_key(kind : Int32) -> Int32 {
  match kind {
    442 => 575
    433 => 561
    449 => 593
    426 => 555
    432 => 560
    501 => 687
    566 => 814
    587 => 824
    _ => -1
  }
}

///|
fn is_supported_nested_vm_prop_kind(kind : Int32) -> Bool {
  nested_vm_prop_key(kind) >= 0
}

///|
fn is_nested_host_kind(kind : Int32) -> Bool {
  kind == 92 || kind == 451 || kind == 452
}

///|
/// Extract artboard-local `437 ViewModelInstance` children under each
/// `NestedArtboard` host along with the exact `(comp_id, prop_key)` set of
/// non-global scalar slots that carry a parent `ToSource` or `TwoWay` bind.
/// Mirrors `NestedArtboard::onAddedClean`: the first non-global `437` becomes
/// the local active binding and every global `437` becomes a sparse override.
fn extract_nested_vms(
  objects : Array[@rive.RivObject],
  children : Array[Array[Int32]],
  global_vm_ids : Array[Int32],
  bindings : Array[ComponentBindSpec],
) -> (Map[Int32, NestedHostVmSpec], Set[(Int32, Int32)]) {
  let to_source_targets : Set[(Int32, Int32)] = Set([])
  for bind in bindings {
    if bind.writes_source() {
      to_source_targets.insert((bind.target, bind.property))
    }
  }
  let out : Map[Int32, NestedHostVmSpec] = Map([])
  let writeback_targets : Set[(Int32, Int32)] = Set([])
  for id in 1..<objects.length() {
    let obj = objects[id]
    if !is_nested_host_kind(obj.kind) {
      continue
    }
    let mut active : NestedVmSpec? = None
    let globals : Array[NestedVmSpec] = []
    let mut extra_standard = false
    for child_id in children[id] {
      let child = objects[child_id]
      if child.kind != 437 {
        continue
      }
      let vm_id = int_field(child, 566, -1)
      if vm_id < 0 {
        continue
      }
      let is_global = global_vm_ids.contains(vm_id)
      let is_active = !is_global && active is None
      let props : Array[NestedVmPropSpec] = []
      let mut has_write_back = false
      for sub_id in children[child_id] {
        let sub = objects[sub_id]
        let prop_key = nested_vm_prop_key(sub.kind)
        if prop_key >= 0 {
          let prop_id = int_field(sub, 554, -1)
          if prop_id >= 0 {
            let write_back = is_active &&
              to_source_targets.contains((sub_id, prop_key))
            if write_back {
              has_write_back = true
              writeback_targets.insert((sub_id, prop_key))
            }
            props.push({ comp_id: sub_id, prop_id, kind: sub.kind, write_back, })
          }
        }
      }
      let spec : NestedVmSpec = { vm_id, props, has_write_back, }
      if is_global {
        globals.push(spec)
      } else if active is None {
        active = Some(spec)
      } else {
        extra_standard = true
      }
    }
    if active is Some(_) || !globals.is_empty() {
      out[id] = { active, globals, extra_standard, }
    }
  }
  (out, writeback_targets)
}

///|
fn read_cell_vm_prop_value(cell : VmCell, kind : Int32) -> @rive.RivValue? {
  match kind {
    442 =>
      if cell.number.is_finite() {
        Some(@rive.Float32(cell.number))
      } else {
        None
      }
    433 => Some(@rive.Text(cell.text))
    449 => Some(@rive.Flag(cell.boolean))
    426 => Some(@rive.Color(cell.color))
    432 => Some(@rive.Uint(cell.enum_index.reinterpret_as_uint()))
    501 => Some(@rive.Uint(cell.trigger_count))
    566 => Some(@rive.Uint(cell.symbol_index))
    587 if cell.kind == "image" => Some(@rive.Uint(asset_id(cell.image)))
    _ => None
  }
}

///|
fn read_parent_vm_prop_value(
  parent_frame : Frame,
  prop : NestedVmPropSpec,
) -> @rive.RivValue {
  match prop.kind {
    442 => @rive.Float32(parent_frame.num(prop.comp_id, 575, 0.0))
    433 => @rive.Text(parent_frame.str(prop.comp_id, 561, ""))
    449 => @rive.Flag(parent_frame.num(prop.comp_id, 593, 0.0) != 0.0)
    426 => {
      let raw = match parent_frame.pose.get((prop.comp_id, 555)) {
        Some(v) => Some(v)
        None => parent_frame.objects[prop.comp_id].props.get(555)
      }
      let argb : UInt32 = match raw {
        Some(@rive.Color(c)) => c
        Some(@rive.Uint(c)) => c
        _ => 0xFF000000U
      }
      @rive.Color(argb)
    }
    432 => @rive.Uint(parent_frame.uint(prop.comp_id, 560, 0U))
    501 => @rive.Uint(parent_frame.uint(prop.comp_id, 687, 0U))
    566 => @rive.Uint(parent_frame.uint(prop.comp_id, 814, 0U))
    587 => @rive.Uint(parent_frame.uint(prop.comp_id, 824, EMPTY_ASSET_ID))
    _ => @rive.Uint(0U)
  }
}

///|
fn apply_parent_vm_prop_to_cell(
  store : VmStore,
  cell : VmCell,
  kind : Int32,
  val : @rive.RivValue,
  bump_seq~ : Bool,
) -> Unit {
  match (kind, val) {
    (442, @rive.Float32(v)) =>
      if v.is_finite() && cell.number != v {
        cell.number = v
        if bump_seq {
          cell.changed_seq = store.next_seq()
        }
      }
    (433, @rive.Text(s)) =>
      if cell.text != s {
        cell.text = s
        if bump_seq {
          cell.changed_seq = store.next_seq()
        }
      }
    (449, @rive.Flag(b)) =>
      if cell.boolean != b {
        cell.boolean = b
        if bump_seq {
          cell.changed_seq = store.next_seq()
        }
      }
    (426, @rive.Color(c)) =>
      if cell.color != c {
        cell.color = c
        if bump_seq {
          cell.changed_seq = store.next_seq()
        }
      }
    (432, @rive.Uint(u)) => {
      let idx = u.reinterpret_as_int()
      if cell.enum_index != idx {
        cell.enum_index = idx
        if bump_seq {
          cell.changed_seq = store.next_seq()
        }
      }
    }
    (501, @rive.Uint(u)) =>
      if cell.trigger_count != u {
        cell.trigger_count = u
        if bump_seq {
          cell.changed_seq = store.next_seq()
        }
      }
    (566, @rive.Uint(u)) =>
      if cell.symbol_index != u {
        cell.symbol_index = u
        if bump_seq {
          cell.changed_seq = store.next_seq()
        }
      }
    (587, @rive.Uint(u)) =>
      store.assign_image(
        cell,
        store.image_slot(u),
        if bump_seq {
          SetSlot
        } else {
          Initialize
        },
      )
    _ => ()
  }
}

///|
fn sync_nested_vm_from_parent(
  rt : NestedVmRuntime,
  parent_frame : Frame,
  store : VmStore,
) -> Unit {
  guard store.get_inst(rt.inst_id) is Some(inst) else { return }
  for i, p in rt.spec.props {
    guard inst.cells.get(p.prop_id) is Some(cell) else { continue }
    let cur = read_parent_vm_prop_value(parent_frame, p)
    let is_initial = rt.synced_vals[i] is None
    let changed = match rt.synced_vals[i] {
      None => true
      Some(prev) => prev != cur
    }
    if changed {
      rt.synced_vals[i] = Some(cur)
      rt.wrote_parent[i] = false
      let seq_before = cell.changed_seq
      apply_parent_vm_prop_to_cell(
        store,
        cell,
        p.kind,
        cur,
        bump_seq=!is_initial,
      )
      rt.synced_seqs[i] = cell.changed_seq
      if cell.changed_seq != seq_before {
        rt.synced_steps[i] = store.ease_clock.step
      }
    }
  }
}

///|
/// Push scalar mutations originating inside a nested artboard's local `437`
/// ViewModelInstance back onto its host component slots in `parent_frame`.
/// Only properties with a parent `ToSource` or `TwoWay` binding participate,
/// and only when the cell's `changed_seq` advanced past the last synced point.
fn sync_nested_vm_to_parent(
  rt : NestedVmRuntime,
  parent_frame : Frame,
  store : VmStore,
) -> Bool {
  if !rt.spec.has_write_back {
    return false
  }
  guard store.get_inst(rt.inst_id) is Some(inst) else { return false }
  let mut wrote = false
  for i, p in rt.spec.props {
    if !p.write_back || rt.synced_vals[i] is None {
      continue
    }
    guard inst.cells.get(p.prop_id) is Some(cell) else { continue }
    if cell.changed_seq == rt.synced_seqs[i] {
      continue
    }
    let prop_key = nested_vm_prop_key(p.kind)
    if prop_key < 0 ||
      p.comp_id < 0 ||
      p.comp_id >= parent_frame.objects.length() {
      continue
    }
    guard read_cell_vm_prop_value(cell, p.kind) is Some(cur) else { continue }
    rt.synced_seqs[i] = cell.changed_seq
    rt.synced_vals[i] = Some(cur)
    if read_parent_vm_prop_value(parent_frame, p) != cur {
      parent_frame.pose[(p.comp_id, prop_key)] = cur
      rt.wrote_parent[i] = true
      wrote = true
    }
  }
  wrote
}

///|
fn clear_nested_vm_parent_writebacks(
  rt : NestedVmRuntime,
  parent_frame : Frame,
) -> Unit {
  if !rt.spec.has_write_back {
    return
  }
  for i, p in rt.spec.props {
    if rt.wrote_parent[i] {
      let prop_key = nested_vm_prop_key(p.kind)
      if prop_key >= 0 {
        parent_frame.pose.remove((p.comp_id, prop_key))
      }
      rt.wrote_parent[i] = false
    }
  }
}

///|
/// Clear animation-authored pose entries before a deterministic seek while
/// preserving live bound target values (`bind_sync`, `applied_once`, and local
/// `437` VM slots) so pose reconstruction is never mistaken for a target write.
/// Any track active at the new seek time still overwrites its animated keys.
fn clear_pose_for_seek(
  board : Board,
  frame : Frame,
  nested : Array[NestedInstance],
  applied_once : Set[Int32],
  bind_sync : Map[Int32, BindSync],
) -> Unit {
  if frame.pose.is_empty() {
    return
  }
  let kept : Array[((Int32, Int32), @rive.RivValue)] = []
  let seen : Set[(Int32, Int32)] = Set([])
  fn keep_key(key : (Int32, Int32)) -> Unit {
    if !seen.contains(key) && frame.pose.get(key) is Some(v) {
      seen.insert(key)
      kept.push((key, v))
    }
  }
  for idx, _ in bind_sync {
    if board.bindings.get(idx) is Some(bind) {
      keep_key((bind.target, bind.property))
    }
  }
  for idx in applied_once {
    if board.bindings.get(idx) is Some(bind) {
      keep_key((bind.target, bind.property))
    }
  }
  for inst in nested {
    if inst.local_active_vm is Some(rt) {
      for p in rt.spec.props {
        let prop_key = nested_vm_prop_key(p.kind)
        if prop_key >= 0 {
          keep_key((p.comp_id, prop_key))
        }
      }
    }
    for rt in inst.local_global_vms {
      for p in rt.spec.props {
        let prop_key = nested_vm_prop_key(p.kind)
        if prop_key >= 0 {
          keep_key((p.comp_id, prop_key))
        }
      }
    }
  }
  // Why: the count of a component trigger belongs to the artboard instance,
  // not to the pose a seek rebuilds.
  for id, _ in frame.triggers.latest {
    keep_key((id, 870))
  }
  frame.pose.clear()
  for item in kept {
    frame.pose[item.0] = item.1
  }
}

///|
fn alloc_nested_vm_runtime(
  spec : NestedVmSpec,
  parent_frame : Frame,
  store : VmStore,
) -> NestedVmRuntime? {
  let present_ids : Array[Int32] = []
  for p in spec.props {
    present_ids.push(p.prop_id)
  }
  let inst_id = store.instantiate_sparse_override(spec.vm_id, present_ids)
  if inst_id < 0 {
    return None
  }
  let rt : NestedVmRuntime = {
    spec,
    inst_id,
    synced_vals: Array::make(spec.props.length(), None),
    synced_seqs: Array::make(spec.props.length(), 0UL),
    synced_steps: Array::make(spec.props.length(), 0UL),
    wrote_parent: Array::make(spec.props.length(), false),
  }
  sync_nested_vm_from_parent(rt, parent_frame, store)
  Some(rt)
}

///|
/// Ensure a nested instance's artboard-local `437` overrides and stateful
/// instance are instantiated in `store` and reflect any parent animations or
/// data bindings applied to the parent `Frame`.
fn NestedInstance::sync_local_vms(
  self : NestedInstance,
  parent_frame : Frame,
  store : VmStore,
) -> Unit {
  guard self.host_vm_spec is Some(host_spec) else { return }
  if host_spec.active is Some(active_spec) {
    match self.local_active_vm {
      Some(rt) => sync_nested_vm_from_parent(rt, parent_frame, store)
      None =>
        self.local_active_vm = alloc_nested_vm_runtime(
          active_spec, parent_frame, store,
        )
    }
  }
  if !host_spec.globals.is_empty() {
    if self.local_global_vms.is_empty() {
      for g_spec in host_spec.globals {
        if alloc_nested_vm_runtime(g_spec, parent_frame, store) is Some(rt) {
          self.local_global_vms.push(rt)
        }
      }
    } else {
      for rt in self.local_global_vms {
        sync_nested_vm_from_parent(rt, parent_frame, store)
      }
    }
  }
}

///|
/// Bottom-up flush of local `437` scalar writebacks from nested instances back
/// onto `parent_frame`. Intermediate boards re-run their own bindings when a
/// grandchild writes into their frame so multi-level chains propagate cleanly.
fn flush_nested_local_vm_writebacks_tree(
  parent_frame : Frame,
  nested : Array[NestedInstance],
  lists : Array[ComponentListState],
  store : VmStore,
  parent_ctx : Array[Int32],
) -> Bool {
  let mut any_wrote = false
  for inst in nested {
    let child_ctx = inst.effective_vm_context(store, parent_ctx)
    if flush_nested_local_vm_writebacks_tree(
        inst.frame,
        inst.nested,
        inst.lists,
        store,
        child_ctx,
      ) {
      apply_board_bindings(
        inst.board,
        inst.frame,
        store,
        child_ctx,
        inst.applied_once,
        inst.bind_sync,
      )
    }
    if inst.local_active_vm is Some(rt) {
      if sync_nested_vm_to_parent(rt, parent_frame, store) {
        any_wrote = true
      }
    }
  }
  for list_state in lists {
    for row_opt in list_state.rows {
      if row_opt is Some(row) {
        let row_ctx = row.inst.effective_vm_context(store, parent_ctx)
        if flush_nested_local_vm_writebacks_tree(
            row.inst.frame,
            row.inst.nested,
            row.inst.lists,
            store,
            row_ctx,
          ) {
          apply_board_bindings(
            row.inst.board,
            row.inst.frame,
            store,
            row_ctx,
            row.inst.applied_once,
            row.inst.bind_sync,
          )
        }
      }
    }
  }
  any_wrote
}

///|
/// Recursively synchronize artboard-local `437` instances before component lists
/// or bindings evaluate their effective ViewModel contexts.
fn sync_nested_local_vms_tree(
  parent_frame : Frame,
  nested : Array[NestedInstance],
  lists : Array[ComponentListState],
  store : VmStore,
) -> Unit {
  for inst in nested {
    inst.sync_local_vms(parent_frame, store)
    sync_nested_local_vms_tree(inst.frame, inst.nested, inst.lists, store)
  }
  for list_state in lists {
    for row_opt in list_state.rows {
      if row_opt is Some(row) {
        sync_nested_local_vms_tree(
          row.inst.frame,
          row.inst.nested,
          row.inst.lists,
          store,
        )
      }
    }
  }
}
