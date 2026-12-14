///|
/// Scalar `ViewModelInstanceValue` child owned by an artboard-local `437`
/// `ViewModelInstance` under a `NestedArtboard`.
priv struct NestedVmPropSpec {
  comp_id : Int32
  prop_id : Int32
  kind : Int32
}

///|
/// Artboard-local `437` ViewModelInstance attached to a `NestedArtboard`.
/// Distinguishes standard stateful local instances from global overrides.
priv struct NestedVmSpec {
  vm_id : Int32
  props : Array[NestedVmPropSpec]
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
/// artboard's live `Frame`.
priv struct NestedVmRuntime {
  spec : NestedVmSpec
  inst_id : Int32
  synced_vals : Array[@rive.RivValue?]
}

///|
fn is_supported_nested_vm_prop_kind(kind : Int32) -> Bool {
  kind == 426 ||
  kind == 432 ||
  kind == 433 ||
  kind == 442 ||
  kind == 449 ||
  kind == 501 ||
  kind == 566
}

///|
fn is_nested_host_kind(kind : Int32) -> Bool {
  kind == 92 || kind == 451 || kind == 452
}

///|
/// Extract artboard-local `437 ViewModelInstance` children under each
/// `NestedArtboard` host. Mirrors `NestedArtboard::onAddedClean`: the first
/// non-global `437` becomes the local active binding and every global `437`
/// becomes a sparse override appended to the child data context.
fn extract_nested_vms(
  objects : Array[@rive.RivObject],
  children : Array[Array[Int32]],
  global_vm_ids : Array[Int32],
) -> Map[Int32, NestedHostVmSpec] {
  let out : Map[Int32, NestedHostVmSpec] = Map([])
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
      let props : Array[NestedVmPropSpec] = []
      for sub_id in children[child_id] {
        let sub = objects[sub_id]
        if is_supported_nested_vm_prop_kind(sub.kind) {
          let prop_id = int_field(sub, 554, -1)
          if prop_id >= 0 {
            props.push({ comp_id: sub_id, prop_id, kind: sub.kind, })
          }
        }
      }
      let spec : NestedVmSpec = { vm_id, props, }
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
  out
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
      apply_parent_vm_prop_to_cell(
        store,
        cell,
        p.kind,
        cur,
        bump_seq=!is_initial,
      )
    }
  }
}

///|
fn reset_nested_vm_sync(rt : NestedVmRuntime) -> Unit {
  for i in 0..<rt.synced_vals.length() {
    rt.synced_vals[i] = None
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
