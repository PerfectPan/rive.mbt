///|
/// Immutable description of one `ArtboardComponentList (559)` host parsed from
/// a board. Shared read-only across all players of a `Movie`.
priv struct ComponentListSpec {
  id : Int32
  name : String
  bind_source_path : Array[Int32]
  bind_converter_id : Int32
  bind_flags : Int32
  map_rules : Map[Int32, Int32]
  overrides : Array[ComponentListOverrideSpec]
  follow_constraints : Array[ListFollowPathSpec]
  has_valid_bind : Bool
}

///|
/// One mounted row instance inside an `ArtboardComponentList (559)`.
/// Matched by stable `item_id` (from `VmListItem`) so duplicate VM references
/// and freshly inserted items reusing a reclaimed slot keep distinct row state.
priv struct ComponentListRow {
  row_key : Int32
  item_id : UInt64
  item_inst_id : Int32
  board_id : Int32
  inst : NestedInstance
}

///|
/// Per-player mutable runtime state for one `ArtboardComponentList (559)` host.
priv struct ComponentListState {
  spec : ComponentListSpec
  mut items : Array[VmListItem]
  mut item_boards : Array[Int32]
  mut item_sizes : Array[(Double, Double)]
  mut rows : Array[ComponentListRow?]
  mut virtualized : Bool
  window_order : Array[Int32]
  window_visible : Set[Int32]
  mut num_to_list_vm_id : Int32
  num_to_list_items : Array[VmListItem]
}

///|
fn is_supported_list_converter(
  catalog : VmCatalog,
  conv_id : Int32,
  depth : Int32,
) -> Bool {
  if conv_id < 0 || depth > MAX_CONVERTER_DEPTH {
    return false
  }
  guard catalog.converters.get(conv_id) is Some(conv) else { return false }
  if conv.kind == 568 {
    return conv.view_model_id >= 0 &&
      conv.view_model_id < catalog.models.length()
  }
  if conv.kind == 499 {
    for item_id in conv.group_items {
      if !is_supported_list_converter(catalog, item_id, depth + 1) {
        return false
      }
    }
    return true
  }
  // An interpolator has no binding of its own on a list source and passes the
  // value through, so the list keeps reporting it.
  conv.kind != 534 && is_supported_converter_kind(conv.kind)
}

///|
/// Check whether a `559` host sits under an unsupported `ScrollConstraint (521)`
/// (such as non-virtualized infinite scroll) so unsupported modes retain diagnostics.
fn list_has_unsupported_scroll_parent(
  objects : Array[@rive.RivObject],
  children : Array[Array[Int32]],
  list_id : Int32,
) -> Bool {
  let parent_id = int_field(objects[list_id], 5, 0)
  if parent_id <= 0 || parent_id >= objects.length() {
    return false
  }
  if objects[parent_id].kind != 409 {
    return false
  }
  for sibling in children[parent_id] {
    if objects[sibling].kind == 521 {
      let virtualize = number(objects[sibling].props.get(850), 0.0) != 0.0
      let infinite = number(objects[sibling].props.get(851), 0.0) != 0.0
      if infinite && !virtualize {
        return true
      }
    }
  }
  false
}

///|
/// Extract `ArtboardComponentList (559)` specifications, `ArtboardListMapRule (648)`
/// mappings, `ArtboardComponentListOverride (606)` sizing overrides, and
/// `ListFollowPathConstraint (625)` list constraints while preserving explicit
/// warnings for unverified modes (non-virtualized infinite scroll, orphan/invalid
/// overrides or constraints, invalid bindings).
fn extract_component_lists(
  objects : Array[@rive.RivObject],
  children : Array[Array[Int32]],
  bindings : Array[ComponentBindSpec],
  vm_catalog : VmCatalog,
  warnings : Set[String],
) -> Array[ComponentListSpec] {
  let specs : Array[ComponentListSpec] = []
  for id in 1..<objects.length() {
    let obj = objects[id]
    if obj.kind == 648 {
      let parent_id = int_field(obj, 5, 0)
      if parent_id <= 0 ||
        parent_id >= objects.length() ||
        objects[parent_id].kind != 559 {
        warnings.insert("ArtboardListMapRule")
      }
      continue
    }
    if obj.kind == 606 {
      let parent_id = int_field(obj, 5, 0)
      if parent_id <= 0 ||
        parent_id >= objects.length() ||
        objects[parent_id].kind != 559 {
        warnings.insert("ArtboardComponentListOverride")
      }
      continue
    }
    if obj.kind == 625 {
      let parent_id = int_field(obj, 5, 0)
      if parent_id <= 0 ||
        parent_id >= objects.length() ||
        objects[parent_id].kind != 559 {
        warnings.insert("ListFollowPathConstraint")
      }
      continue
    }
    if obj.kind != 559 {
      continue
    }
    let mut keep_warning = false
    if int_field(obj, 23, 3) != 3 {
      keep_warning = true
    }
    let unsupported_scroll = list_has_unsupported_scroll_parent(
      objects, children, id,
    )
    if unsupported_scroll {
      keep_warning = true
    }
    let map_rules : Map[Int32, Int32] = Map([])
    let overrides : Array[ComponentListOverrideSpec] = []
    let follow_constraints : Array[ListFollowPathSpec] = []
    for child_id in children[id] {
      let child = objects[child_id]
      if child.kind == 648 {
        let vm_id = int_field(child, 935, -1)
        let ab_id = int_field(child, 934, -1)
        if vm_id >= 0 && ab_id >= 0 {
          map_rules[vm_id] = ab_id
        }
      } else if child.kind == 606 {
        if validate_and_extract_list_override(child_id, child, warnings)
          is Some(ov) {
          overrides.push(ov)
        }
      } else if child.kind == 625 {
        if unsupported_scroll {
          warnings.insert("ListFollowPathConstraint")
        } else if validate_and_extract_list_follow_path(
            child_id, child, id, objects, warnings,
          )
          is Some(fc) {
          follow_constraints.push(fc)
        }
      }
    }
    let mut bind_source_path : Array[Int32] = []
    let mut bind_converter_id : Int32 = -1
    let mut bind_flags : Int32 = 0
    let mut has_valid_bind = false
    for bind in bindings {
      if bind.target == id && bind.property == 800 {
        let to_target = bind.writes_target()
        if to_target && !bind.source_path.is_empty() {
          bind_source_path = bind.source_path
          bind_converter_id = bind.converter_id
          bind_flags = bind.flags
          has_valid_bind = true
          if bind.converter_id >= 0 &&
            !is_supported_list_converter(vm_catalog, bind.converter_id, 0) {
            keep_warning = true
          }
          break
        }
      }
    }
    if !has_valid_bind {
      keep_warning = true
    }
    if keep_warning {
      warnings.insert("ArtboardComponentList")
    }
    specs.push({
      id,
      name: text(obj, 4),
      bind_source_path,
      bind_converter_id,
      bind_flags,
      map_rules,
      overrides,
      follow_constraints,
      has_valid_bind,
    })
  }
  specs
}

///|
fn build_component_list_states(
  board : Board,
) -> (Array[ComponentListState], Map[Int32, Int32]) {
  let states : Array[ComponentListState] = []
  let by_id : Map[Int32, Int32] = Map([])
  for spec in board.lists {
    let idx = states.length()
    states.push({
      spec,
      items: [],
      item_boards: [],
      item_sizes: [],
      rows: [],
      virtualized: false,
      window_order: [],
      window_visible: Set([]),
      num_to_list_vm_id: -1,
      num_to_list_items: [],
    })
    by_id[spec.id] = idx
  }
  (states, by_id)
}

///|
fn ComponentListState::item_size_at(
  self : ComponentListState,
  index : Int32,
) -> (Double, Double) {
  if index >= 0 && index < self.item_sizes.length() {
    self.item_sizes[index]
  } else {
    (0.0, 0.0)
  }
}

///|
fn ComponentListState::set_item_size_at(
  self : ComponentListState,
  index : Int32,
  w : Double,
  h : Double,
) -> Bool {
  if index < 0 || index >= self.item_sizes.length() {
    return false
  }
  let nw = sanitize_virtual_dim(w)
  let nh = sanitize_virtual_dim(h)
  let (ow, oh) = self.item_sizes[index]
  if (ow - nw).abs() > 1.0e-4 || (oh - nh).abs() > 1.0e-4 {
    self.item_sizes[index] = (nw, nh)
    true
  } else {
    false
  }
}

///|
/// Find the `ScrollState` whose `content` directly hosts this `559` list
/// component and has `virtualize` active, matching `ScrollConstraint::buildDependencies`.
fn find_list_virtual_scroll(
  f : Frame,
  scrolls : Array[ScrollState],
  list_id : Int32,
) -> ScrollState? {
  if scrolls.is_empty() || list_id <= 0 || list_id >= f.objects.length() {
    return None
  }
  let parent_id = int_field(f.objects[list_id], 5, 0)
  if parent_id <= 0 ||
    parent_id >= f.objects.length() ||
    f.objects[parent_id].kind != 409 {
    return None
  }
  for s in scrolls {
    if s.spec.content == parent_id && s.virtualize(f) {
      return Some(s)
    }
  }
  None
}

///|
/// Reconcile a `DataConverterNumberToList (568)` converter's per-host synthetic
/// VM instances for `raw_count`. Clamps in `Double` before converting to `Int32`
/// and marks `reclaim_vm` whenever dropped items should be reclaimed.
fn eval_number_to_list_items(
  list_state : ComponentListState,
  store : VmStore,
  vm_id : Int32,
  raw_count : Double,
  reclaim_vm : Ref[Bool],
) -> Array[VmListItem] {
  if !raw_count.is_finite() ||
    vm_id < 0 ||
    vm_id >= store.catalog.models.length() {
    if !list_state.num_to_list_items.is_empty() {
      list_state.num_to_list_items.clear()
      reclaim_vm.val = true
    }
    list_state.num_to_list_vm_id = -1
    return []
  }
  let count = raw_count
    .floor()
    .clamp(min=0.0, max=MAX_VM_LIST_ITEMS.to_double())
    .to_int()
  if list_state.num_to_list_vm_id != vm_id {
    if !list_state.num_to_list_items.is_empty() {
      list_state.num_to_list_items.clear()
      reclaim_vm.val = true
    }
    list_state.num_to_list_vm_id = vm_id
  }
  while list_state.num_to_list_items.length() > count {
    ignore(list_state.num_to_list_items.pop())
    reclaim_vm.val = true
  }
  while list_state.num_to_list_items.length() < count {
    let id = store.instantiate_default(vm_id)
    if id < 0 {
      break
    }
    list_state.num_to_list_items.push({
      item_id: store.alloc_list_item_id(),
      inst_id: id,
    })
  }
  for i, item in list_state.num_to_list_items {
    store.assign_item_list_index(item.inst_id, i.reinterpret_as_uint(), false)
  }
  list_state.num_to_list_items.copy()
}

///|
/// Evaluate a converter chain for `ArtboardComponentList::listSource (800)`,
/// handling `DataConverterNumberToList (568)` and `DataConverterGroup (499)`
/// while keeping synthetic VM instances isolated per host.
fn eval_list_converter(
  list_state : ComponentListState,
  store : VmStore,
  context : Array[Int32],
  conv_id : Int32,
  input : DataVal,
  bind_flags : Int32,
  depth : Int32,
  reclaim_vm : Ref[Bool],
) -> (DataVal, Array[VmListItem]?) {
  if conv_id < 0 || depth > MAX_CONVERTER_DEPTH {
    return (input, None)
  }
  guard store.catalog.converters.get(conv_id) is Some(conv) else {
    return (input, None)
  }
  match conv.kind {
    499 => {
      let mut cur = input
      let mut produced : Array[VmListItem]? = None
      for item_id in conv.group_items {
        let (next_val, next_list) = eval_list_converter(
          list_state,
          store,
          context,
          item_id,
          cur,
          bind_flags,
          depth + 1,
          reclaim_vm,
        )
        cur = next_val
        if next_list is Some(_) {
          produced = next_list
        } else if cur is ListVal(_, _) {
          produced = None
        }
      }
      (cur, produced)
    }
    568 =>
      match input {
        ListVal(_, _) => (input, None)
        Number(v) =>
          (
            Empty,
            Some(
              eval_number_to_list_items(
                list_state,
                store,
                conv.view_model_id,
                v,
                reclaim_vm,
              ),
            ),
          )
        UintVal(u) =>
          (
            Empty,
            Some(
              eval_number_to_list_items(
                list_state,
                store,
                conv.view_model_id,
                u.to_double(),
                reclaim_vm,
              ),
            ),
          )
        _ => {
          if !list_state.num_to_list_items.is_empty() {
            list_state.num_to_list_items.clear()
            reclaim_vm.val = true
          }
          (Empty, Some([]))
        }
      }
    _ =>
      (apply_converter(store, context, conv_id, input, bind_flags, depth), None)
  }
}

///|
/// Resolve the ordered `VmListItem` entries and optional direct list source
/// `(inst_id, prop_idx)` for a `559` host in `parent_ctx`.
fn resolve_list_items_for_host(
  list_state : ComponentListState,
  store : VmStore,
  parent_ctx : Array[Int32],
  reclaim_vm : Ref[Bool],
) -> (Array[VmListItem], (Int32, Int32)?) {
  let spec = list_state.spec
  if !spec.has_valid_bind || parent_ctx.is_empty() {
    if !list_state.num_to_list_items.is_empty() {
      list_state.num_to_list_items.clear()
      reclaim_vm.val = true
    }
    return ([], None)
  }
  guard store.resolve_bind_path(
      parent_ctx,
      spec.bind_source_path,
      spec.bind_flags,
    )
    is Some((src_inst_id, src_prop_idx)) else {
    if !list_state.num_to_list_items.is_empty() {
      list_state.num_to_list_items.clear()
      reclaim_vm.val = true
    }
    return ([], None)
  }
  guard store.get_inst(src_inst_id) is Some(src_inst) &&
    src_inst.cells.get(src_prop_idx) is Some(cell) else {
    if !list_state.num_to_list_items.is_empty() {
      list_state.num_to_list_items.clear()
      reclaim_vm.val = true
    }
    return ([], None)
  }
  if spec.bind_converter_id < 0 {
    if cell.kind != "list" {
      return ([], None)
    }
    return (
      store.list_items_at(src_inst_id, src_prop_idx),
      Some((src_inst_id, src_prop_idx)),
    )
  }
  let raw = read_cell_data_val(cell, src_inst_id, src_prop_idx)
  let (val, produced) = eval_list_converter(
    list_state,
    store,
    parent_ctx,
    spec.bind_converter_id,
    raw,
    spec.bind_flags,
    0,
    reclaim_vm,
  )
  match produced {
    Some(items) => (items, None)
    None =>
      match val {
        ListVal(iid, pid) => (store.list_items_at(iid, pid), None)
        _ => ([], None)
      }
  }
}

///|
/// Resolve which artboard index a list item ViewModel maps to: explicit
/// `ArtboardListMapRule (648)` first, then first artboard bound to `vm_id`.
fn find_list_row_board(
  boards : Array[Board],
  spec : ComponentListSpec,
  vm_id : Int32,
) -> Int32 {
  if vm_id < 0 {
    return -1
  }
  if spec.map_rules.get(vm_id) is Some(mapped) {
    if mapped >= 0 && mapped < boards.length() {
      return mapped
    }
  }
  for i, b in boards {
    if b.view_model_id == vm_id {
      return i
    }
  }
  -1
}

///|
/// Release all ViewModel handles held by component lists during `reset_view_model`.
fn release_component_lists_view_models(
  lists : Array[ComponentListState],
  budget : Ref[Int32],
) -> Unit {
  for list_state in lists {
    for row_opt in list_state.rows {
      if row_opt is Some(r) {
        budget.val -= count_instance_tree(r.inst)
        if budget.val < 0 {
          budget.val = 0
        }
      }
    }
    list_state.items = []
    list_state.item_boards = []
    list_state.item_sizes = []
    list_state.rows = []
    list_state.virtualized = false
    list_state.window_order.clear()
    list_state.window_visible.clear()
    list_state.num_to_list_items.clear()
    list_state.num_to_list_vm_id = -1
  }
}

///|
/// Collect live ViewModel instance roots owned by component lists and their rows
/// so `VmStore::reclaim_unreachable` never collects active row/converter instances.
fn collect_list_vm_roots(
  lists : Array[ComponentListState],
  roots : Array[Int32],
) -> Unit {
  for list_state in lists {
    for item in list_state.num_to_list_items {
      if item.inst_id >= 0 {
        roots.push(item.inst_id)
      }
    }
    for row_opt in list_state.rows {
      if row_opt is Some(row) {
        if row.inst.vm_inst_id >= 0 {
          roots.push(row.inst.vm_inst_id)
        }
        collect_held_vm_roots(row.inst.held_vms, roots)
        collect_nested_vm_roots(row.inst.nested, roots)
        collect_list_vm_roots(row.inst.lists, roots)
      }
    }
  }
}

///|
/// Return paint/scroll order indices for a list host. Uses ascending `drawIndex`
/// (SymbolType 16) when any row's ViewModel declares one, preserving logical
/// order on ties; reverse this array for top-first pointer hit testing.
fn ordered_list_row_indices(
  list_state : ComponentListState,
  store : VmStore?,
) -> Array[Int32] {
  let n = list_state.rows.length()
  let base_indices : Array[Int32] = if list_state.virtualized &&
    !list_state.window_order.is_empty() {
    let out : Array[Int32] = []
    for idx in list_state.window_order {
      if idx >= 0 && idx < n && list_state.rows[idx] is Some(_) {
        out.push(idx)
      }
    }
    out
  } else {
    Array::makei(n, fn(i) { i })
  }
  guard store is Some(vm_store) else { return base_indices }
  let mut uses_draw_index = false
  for idx in base_indices {
    if list_state.rows[idx] is Some(row) &&
      vm_store.get_inst(row.item_inst_id) is Some(vm_inst) {
      for cell in vm_inst.cells {
        if cell.symbol_type == 16 && cell.kind == "number" {
          uses_draw_index = true
          break
        }
      }
      if uses_draw_index {
        break
      }
    }
  }
  if !uses_draw_index {
    return base_indices
  }
  let keys : Array[(Double, Int32, Int32)] = Array::makei(
    base_indices.length(),
    fn(pos) {
      let i = base_indices[pos]
      let mut dv = 0.0
      if list_state.rows[i] is Some(row) &&
        vm_store.get_inst(row.item_inst_id) is Some(vm_inst) {
        for cell in vm_inst.cells {
          if cell.symbol_type == 16 && cell.kind == "number" {
            if cell.number.is_finite() {
              dv = cell.number
            }
            break
          }
        }
      }
      (dv, pos, i)
    },
  )
  keys.sort_by(fn(a, b) {
    if a.0 < b.0 {
      -1
    } else if a.0 > b.0 {
      1
    } else {
      a.1.compare(b.1)
    }
  })
  keys.map(k => k.2)
}

///|
/// Resolve the child transform, optional layout size override, and inherited
/// horizontal direction for one mounted list row. Shared across drawing,
/// pointer hit testing, scroll, focus, and semantics.
/// Why: `ArtboardComponentList::draw` applies the full `m_artboardTransforms`
/// matrix (including tangent rotation from `ListFollowPathConstraint`), while
/// `listToLocal` / `worldTransformForArtboard` only use its translation
/// `(tx, ty)` and keep pointer hit-testing unrotated in the row's frame.
fn resolve_list_row_transform(
  host_id : Int32,
  row_idx : Int32,
  row_inst : NestedInstance,
  list_world : Matrix,
  layout : LayoutSolution,
  apply_row_rotation~ : Bool = false,
) -> (Matrix, (Double, Double)?, Bool) {
  let key = (host_id, row_idx)
  let parent_ltr = layout.list_row_ltr.get(key).unwrap_or(true)
  let size_override : (Double, Double)? = match layout.list_row_boxes.get(key) {
    Some((_, _, bw, bh)) => Some((bw, bh))
    None => layout.list_row_sizes.get(key)
  }
  if layout.list_row_transforms.get(key) is Some(row_m) {
    let local_m = if apply_row_rotation {
      row_m
    } else {
      { ..identity(), x: row_m.x, y: row_m.y, }
    }
    return (list_world.concat(local_m), size_override, parent_ltr)
  }
  match layout.list_row_boxes.get(key) {
    Some((bx, by, bw, bh)) => {
      let ox = row_inst.frame.num(0, 11, 0.0)
      let oy = row_inst.frame.num(0, 12, 0.0)
      let child_transform = list_world.concat({
        ..identity(),
        x: bx + ox * bw,
        y: by + oy * bh,
      })
      (child_transform, Some((bw, bh)), parent_ltr)
    }
    None => {
      let rx = row_inst.frame.num(0, 13, 0.0)
      let ry = row_inst.frame.num(0, 14, 0.0)
      let child_transform = list_world.concat({ ..identity(), x: rx, y: ry, })
      (child_transform, size_override, parent_ltr)
    }
  }
}

///|
/// Format the source-path prefix for one mounted list row (`"<listName>[i]"`).
fn list_row_source_path(
  parent_path : String,
  list_state : ComponentListState,
  row_idx : Int32,
) -> String {
  let list_label = if list_state.spec.name != "" {
    list_state.spec.name
  } else {
    "list#" + list_state.spec.id.to_string()
  }
  join_source_path(parent_path, list_label + "[" + row_idx.to_string() + "]")
}

///|
/// Whether a `559` list joins its enclosing layout container. Direct children of
/// a layout container always join; lists inside a `Node (2)` or `Solo (147)`
/// join only when `DrawableFlag::ParticipatesInLayout` (bit 8 = 256) is set.
fn list_joins_layout(f : Frame, list_id : Int32, through_group : Bool) -> Bool {
  !through_group || (f.int_prop(list_id, 129, 0) & 256) != 0
}
