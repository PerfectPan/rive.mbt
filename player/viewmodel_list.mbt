///|
/// Maximum number of rows retained in a single ViewModelInstanceList.
const MAX_VM_LIST_ITEMS : Int32 = 1024

///|
/// Why: two rows can point to the same model instance. Each list entry gets a
/// per-store monotonic `item_id` so swaps and removals distinguish duplicate VM
/// references and fresh insertions reusing a reclaimed slot. An unresolved or
/// cyclic reference keeps its position with `inst_id == -1`.
priv struct VmListItem {
  item_id : UInt64
  inst_id : Int32
}

///|
/// Parse a strict non-negative base-10 Int32 segment (`"0"` or `[1-9][0-9]*`).
fn parse_list_index_segment(seg : String) -> Int32? {
  let len = seg.length()
  if len == 0 {
    return None
  }
  if len > 1 && seg[0] == '0' {
    return None
  }
  let mut val : Int64 = 0L
  for i in 0..<len {
    let ch = seg[i]
    if ch < '0' || ch > '9' {
      return None
    }
    val = val * 10L + (ch.to_int() - 48).to_int64()
    if val > 2147483647L {
      return None
    }
  }
  Some(val.to_int())
}

///|
/// Report whether any template reachable from `vm_id` had a preset list
/// truncated at `MAX_VM_LIST_ITEMS`.
fn VmCatalog::has_truncated_list(self : VmCatalog, vm_id : Int32) -> Bool {
  if vm_id < 0 || vm_id >= self.models.length() {
    return false
  }
  let visited = Array::make(self.models.length(), false)
  let stack : Array[Int32] = [vm_id]
  visited[vm_id] = true
  while stack.pop() is Some(cur) {
    let model = self.models[cur]
    for prop in model.properties {
      if prop.ref_vm >= 0 &&
        prop.ref_vm < self.models.length() &&
        !visited[prop.ref_vm] {
        visited[prop.ref_vm] = true
        stack.push(prop.ref_vm)
      }
    }
    for inst in model.instances {
      for tv in inst.values {
        if tv.kind == 441 {
          if tv.truncated {
            return true
          }
          for item in tv.list_items {
            if item.vm_id >= 0 &&
              item.vm_id < self.models.length() &&
              !visited[item.vm_id] {
              visited[item.vm_id] = true
              stack.push(item.vm_id)
            }
          }
        }
      }
    }
  }
  false
}

///|
/// Update the `ViewModelPropertySymbolListIndex (564)` cell on `inst_id`, if
/// declared by its model. Bumps `changed_seq` only when `bump_seq` is set and
/// the numeric index actually changed.
fn VmStore::assign_item_list_index(
  self : VmStore,
  inst_id : Int32,
  index : UInt32,
  bump_seq : Bool,
) -> Unit {
  guard self.get_inst(inst_id) is Some(inst) else { return }
  for cell in inst.cells {
    if cell.prop_kind == 564 {
      if cell.symbol_index != index {
        cell.symbol_index = index
        if bump_seq {
          cell.changed_seq = self.next_seq()
        }
      }
      return
    }
  }
}

///|
/// Synchronize `List Index` symbols for rows from `start` through the end of
/// the list. Scanning forward leaves an instance referenced by multiple rows at
/// its last occurrence, matching upstream `ViewModelInstanceList::writeListIndices`.
fn VmStore::sync_list_indices(
  self : VmStore,
  inst_id : Int32,
  prop_idx : Int32,
  start : Int32,
  bump_seq : Bool,
) -> Unit {
  guard self.get_inst(inst_id) is Some(inst) &&
    inst.cells.get(prop_idx) is Some(cell) &&
    cell.kind == "list" else {
    return
  }
  let from = if start < 0 { 0 } else { start }
  let len = cell.list_items.length()
  for i in from..<len {
    let item_inst = cell.list_items[i].inst_id
    if item_inst >= 0 {
      self.assign_item_list_index(item_inst, i.reinterpret_as_uint(), bump_seq)
    }
  }
}

///|
/// After removing a row pointing to `removed_inst`, restore the index of its
/// last surviving occurrence when the same instance appears earlier in the list
/// (matching upstream `ViewModelInstanceList::writeLastIndexOf`).
fn VmStore::sync_removed_instance_last_index(
  self : VmStore,
  inst_id : Int32,
  prop_idx : Int32,
  removed_inst : Int32,
) -> Unit {
  if removed_inst < 0 {
    return
  }
  guard self.get_inst(inst_id) is Some(inst) &&
    inst.cells.get(prop_idx) is Some(cell) &&
    cell.kind == "list" else {
    return
  }
  let mut i = cell.list_items.length() - 1
  while i >= 0 {
    if cell.list_items[i].inst_id == removed_inst {
      self.assign_item_list_index(removed_inst, i.reinterpret_as_uint(), true)
      return
    }
    i -= 1
  }
}

///|
/// Reclaim every VM instance slot not reachable from `roots` (active board root
/// and nested artboard VM roots) so list removals and aborted insertions do not
/// accumulate dead slots against `MAX_VM_INSTANCES`.
fn VmStore::reclaim_unreachable(self : VmStore, roots : Array[Int32]) -> Unit {
  let count = self.instances.length()
  if count == 0 {
    return
  }
  let reachable = Array::make(count, false)
  let stack : Array[Int32] = []
  for root in roots {
    if root >= 0 &&
      root < count &&
      self.instances[root].live &&
      !reachable[root] {
      reachable[root] = true
      stack.push(root)
    }
  }
  while stack.pop() is Some(id) {
    let inst = self.instances[id]
    for cell in inst.cells {
      if cell.kind == "viewModel" && cell.ref_inst >= 0 && cell.ref_inst < count {
        let target = cell.ref_inst
        if self.instances[target].live && !reachable[target] {
          reachable[target] = true
          stack.push(target)
        }
      } else if cell.kind == "list" {
        for item in cell.list_items {
          let target = item.inst_id
          if target >= 0 &&
            target < count &&
            self.instances[target].live &&
            !reachable[target] {
            reachable[target] = true
            stack.push(target)
          }
        }
      }
    }
  }
  for id in 0..<count {
    if self.instances[id].live && !reachable[id] {
      // Why: clear vm_id to -1 and cells to [] so even callers that inspect
      // instances by index without checking `live` cannot match a dead slot.
      self.instances[id] = {
        vm_id: -1,
        cells: [],
        live: false,
        vertex_symbols: None,
      }
      self.free_slots.push(id)
      self.live_count -= 1
    }
  }
}

///|
fn VmStore::find_model_id(self : VmStore, name : String) -> Int32 {
  for i, model in self.catalog.models {
    if model.name == name {
      return i
    }
  }
  -1
}

///|
fn VmStore::resolve_list_cell(
  self : VmStore,
  root_inst_id : Int32,
  path : String,
) -> (Int32, Int32, Int32, VmCell) raise {
  guard self.resolve_name_path_with_depth(root_inst_id, path)
    is Some((inst_id, prop_idx, depth)) else {
    fail("unknown view model property: " + path)
  }
  let cell = self.instances[inst_id].cells[prop_idx]
  guard cell.kind == "list" else {
    fail("view model property is not a list: " + path)
  }
  (inst_id, prop_idx, depth, cell)
}

///|
/// Return a snapshot of the ordered list items for a resolved `(inst_id, prop_idx)`
/// cell, or an empty array when the cell is not a live list.
fn VmStore::list_items_at(
  self : VmStore,
  inst_id : Int32,
  prop_idx : Int32,
) -> Array[VmListItem] {
  match self.get_inst(inst_id) {
    Some(inst) =>
      match inst.cells.get(prop_idx) {
        Some(cell) if cell.kind == "list" => cell.list_items.copy()
        _ => []
      }
    None => []
  }
}

///|
fn VmStore::list_length(
  self : VmStore,
  root_inst_id : Int32,
  path : String,
) -> Int32? {
  guard self.resolve_name_path(root_inst_id, path) is Some((inst_id, prop_idx)) else {
    return None
  }
  let cell = self.instances[inst_id].cells[prop_idx]
  if cell.kind == "list" {
    Some(cell.list_items.length())
  } else {
    None
  }
}

///|
fn VmStore::list_insert(
  self : VmStore,
  root_inst_id : Int32,
  roots : Array[Int32],
  path : String,
  index : Int32,
  model_name : String,
  instance_name : String,
) -> Bool raise {
  let (inst_id, prop_idx, list_depth, cell) = self.resolve_list_cell(
    root_inst_id, path,
  )
  let vm_id = self.find_model_id(model_name)
  guard vm_id >= 0 else { fail("unknown view model: " + model_name) }
  let model = self.catalog.models[vm_id]
  let mut tmpl_idx = -1
  if instance_name != "" {
    for i, tmpl in model.instances {
      if tmpl.name == instance_name {
        tmpl_idx = i
        break
      }
    }
    guard tmpl_idx >= 0 else {
      fail("unknown view model instance: " + instance_name)
    }
  }
  if index < 0 || index > cell.list_items.length() {
    return false
  }
  guard cell.list_items.length() < MAX_VM_LIST_ITEMS else {
    fail("view model list item limit exceeded")
  }
  let start_depth = list_depth + 1
  guard start_depth <= MAX_VM_DEPTH else {
    fail("view model nesting depth exceeded")
  }
  if self.live_count >= MAX_VM_INSTANCES {
    self.reclaim_unreachable(roots)
  }
  // Why: enforce depth, instance and list caps strictly so a failed insertion
  // never publishes a half-built instance, bumps change_seq or leaks slots.
  let limits : InstLimits = { strict: true, error: "", }
  let heights : Map[Int32, Int32] = Map([])
  let new_inst = if instance_name != "" {
    let memo : Map[(Int32, Int32), Int32] = Map([])
    self.instantiate_template_inner(
      vm_id, tmpl_idx, start_depth, memo, heights, limits,
    )
  } else if !model.instances.is_empty() {
    let memo : Map[(Int32, Int32), Int32] = Map([])
    self.instantiate_template_inner(
      vm_id, 0, start_depth, memo, heights, limits,
    )
  } else {
    self.instantiate_blank_inner(vm_id, start_depth, [], heights, limits)
  }
  if new_inst < 0 || limits.error != "" {
    self.reclaim_unreachable(roots)
    fail(
      if limits.error != "" {
        limits.error
      } else {
        "view model instance limit exceeded"
      },
    )
  }
  cell.list_items.insert(index, {
    item_id: self.alloc_list_item_id(),
    inst_id: new_inst,
  })
  self.sync_list_indices(inst_id, prop_idx, index, true)
  cell.changed_seq = self.next_seq()
  true
}

///|
fn VmStore::list_remove(
  self : VmStore,
  root_inst_id : Int32,
  roots : Array[Int32],
  path : String,
  index : Int32,
) -> Bool raise {
  let (inst_id, prop_idx, _, cell) = self.resolve_list_cell(root_inst_id, path)
  if index < 0 || index >= cell.list_items.length() {
    return false
  }
  let removed = cell.list_items.remove(index)
  self.sync_list_indices(inst_id, prop_idx, index, true)
  self.sync_removed_instance_last_index(inst_id, prop_idx, removed.inst_id)
  cell.changed_seq = self.next_seq()
  self.reclaim_unreachable(roots)
  true
}

///|
fn VmStore::list_swap(
  self : VmStore,
  root_inst_id : Int32,
  path : String,
  first : Int32,
  second : Int32,
) -> Bool raise {
  let (inst_id, prop_idx, _, cell) = self.resolve_list_cell(root_inst_id, path)
  let len = cell.list_items.length()
  if first < 0 || first >= len || second < 0 || second >= len {
    return false
  }
  if first != second {
    let tmp = cell.list_items[first]
    cell.list_items[first] = cell.list_items[second]
    cell.list_items[second] = tmp
    let start = if first < second { first } else { second }
    self.sync_list_indices(inst_id, prop_idx, start, true)
  }
  // Why: upstream ViewModelInstanceList::swap always signals propertyValueChanged
  // for any in-bounds pair, including swap(i, i).
  cell.changed_seq = self.next_seq()
  true
}
