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
          self.cell_changed(cell)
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
  fn mark(id : Int32) -> Unit {
    if id >= 0 && id < count && self.instances[id].live && !reachable[id] {
      reachable[id] = true
      stack.push(id)
    }
  }
  for root in roots {
    mark(root)
  }
  while stack.pop() is Some(id) {
    let inst = self.instances[id]
    for cell in inst.cells {
      match cell.kind {
        "viewModel" => mark(cell.ref_inst)
        "list" =>
          for item in cell.list_items {
            mark(item.inst_id)
          }
        _ => ()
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
fn Player::resolve_list_cell(
  self : Player,
  path : String,
) -> (Int32, Int32, Int32, VmCell) raise {
  guard self.vm_store.resolve_name_path_with_depth(self.vm_root, path)
    is Some((inst_id, prop_idx, depth)) else {
    fail("unknown view model property: " + path)
  }
  let cell = self.vm_store.instances[inst_id].cells[prop_idx]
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
  guard self.get_inst(inst_id) is Some(inst) &&
    inst.cells.get(prop_idx) is Some(cell) &&
    cell.kind == "list" else {
    return []
  }
  cell.list_items.copy()
}

///|
/// Return the number of items in a ViewModel list property addressed by a
/// slash-separated path (e.g. `"menu"` or `"child/items"`), or `None` when the
/// path does not resolve to a list property. Read-only: never mutates playback
/// state or triggers transitions.
pub fn Player::vm_list_length(self : Player, path : String) -> Int32? {
  guard self.vm_store.resolve_name_path(self.vm_root, path)
    is Some((inst_id, prop_idx)) else {
    return None
  }
  let cell = self.vm_store.instances[inst_id].cells[prop_idx]
  if cell.kind == "list" {
    Some(cell.list_items.length())
  } else {
    None
  }
}

///|
/// Instantiate a file-declared ViewModel (`model`) and insert it into the list
/// at `path` at zero-based position `index` (`0 <= index <= length`). When
/// `instance` is empty, uses the model's default template or a blank instance
/// if the model declares no templates; otherwise instantiates the named
/// template. Returns `false` for out-of-range `index` without modifying the
/// list or advancing its change sequence; raises for an unknown/non-list `path`,
/// unknown `model` or `instance`, or when the list row limit (1024) or active
/// ViewModel instance limit (512) is exceeded. Call `advance(0.0)` to evaluate
/// pending transitions and bindings.
pub fn Player::vm_list_insert(
  self : Player,
  path : String,
  index : Int32,
  model : String,
  instance~ : String = "",
) -> Bool raise {
  let store = self.vm_store
  let (inst_id, prop_idx, list_depth, cell) = self.resolve_list_cell(path)
  guard store.catalog.models.search_by(m => m.name == model) is Some(vm_id) else {
    fail("unknown view model: " + model)
  }
  let templates = store.catalog.models[vm_id].instances
  let template = if instance != "" {
    guard templates.search_by(inst => inst.name == instance) is Some(index) else {
      fail("unknown view model instance: " + instance)
    }
    Some(index)
  } else if templates.is_empty() {
    None
  } else {
    Some(0)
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
  if store.live_count >= MAX_VM_INSTANCES {
    store.reclaim_unreachable(self.vm_gc_roots())
  }
  // Why: enforce depth, instance and list caps strictly so a failed insertion
  // never publishes a half-built instance, bumps change_seq or leaks slots.
  let build = { ..(Default::default() : InstanceBuild), strict: true, }
  let new_inst = store.build_instance(
    vm_id,
    template,
    depth=start_depth,
    build~,
  )
  if new_inst < 0 {
    store.reclaim_unreachable(self.vm_gc_roots())
    fail(
      if build.error == "" {
        "view model instance limit exceeded"
      } else {
        build.error
      },
    )
  }
  cell.list_items.insert(index, {
    item_id: store.alloc_list_item_id(),
    inst_id: new_inst,
  })
  store.sync_list_indices(inst_id, prop_idx, index, true)
  store.cell_changed(cell)
  true
}

///|
/// Remove the item at zero-based `index` from the ViewModel list at `path` and
/// reclaim ViewModel instances that become unreachable from active roots.
/// Returns `false` for out-of-range `index` without modifying the list or
/// advancing its change sequence; raises if `path` does not resolve to a list
/// property. Call `advance(0.0)` to evaluate pending transitions and bindings.
pub fn Player::vm_list_remove(
  self : Player,
  path : String,
  index : Int32,
) -> Bool raise {
  let store = self.vm_store
  let (inst_id, prop_idx, _, cell) = self.resolve_list_cell(path)
  if index < 0 || index >= cell.list_items.length() {
    return false
  }
  let roots = self.vm_gc_roots()
  let removed = cell.list_items.remove(index)
  store.sync_list_indices(inst_id, prop_idx, index, true)
  store.sync_removed_instance_last_index(inst_id, prop_idx, removed.inst_id)
  store.cell_changed(cell)
  store.reclaim_unreachable(roots)
  true
}

///|
/// Swap the items at zero-based indices `first` and `second` in the ViewModel
/// list at `path`, preserving row identities and updating `List Index` symbols.
/// Returns `false` when either index is out of range without modifying the list
/// or advancing its change sequence; raises if `path` does not resolve to a list
/// property. Call `advance(0.0)` to evaluate pending transitions and bindings.
pub fn Player::vm_list_swap(
  self : Player,
  path : String,
  first : Int32,
  second : Int32,
) -> Bool raise {
  let store = self.vm_store
  let (inst_id, prop_idx, _, cell) = self.resolve_list_cell(path)
  let len = cell.list_items.length()
  if first < 0 || first >= len || second < 0 || second >= len {
    return false
  }
  if first != second {
    cell.list_items.swap(first, second)
    store.sync_list_indices(inst_id, prop_idx, first.min(second), true)
  }
  // Why: upstream ViewModelInstanceList::swap always signals propertyValueChanged
  // for any in-bounds pair, including swap(i, i).
  store.cell_changed(cell)
  true
}
