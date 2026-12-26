///|
/// Immutable description of one `ArtboardComponentList (559)` host parsed from
/// a board. Shared read-only across all players of a `Movie`.
priv struct ComponentListSpec {
  id : Int32
  name : String
  binding : ComponentBindSpec?
  map_rules : Map[Int32, Int32]
  overrides : Array[ComponentListOverrideSpec]
  follow_constraints : Array[ListFollowPathSpec]
}

///|
/// One mounted row instance inside an `ArtboardComponentList (559)`.
/// Matched by stable `item_id` (from `VmListItem`) so duplicate VM references
/// and freshly inserted items reusing a reclaimed slot keep distinct row state.
priv struct ComponentListRow {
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
  /// Insertion order is screen order, including the buffer. True if any
  /// occurrence of this row is visible in the current looping window.
  mut window : Map[Int32, Bool]
  mut num_to_list_vm_id : Int32
  num_to_list_items : Array[VmListItem]
}

///|
fn is_supported_list_converter(
  catalog : VmCatalog,
  conv_id : Int32,
  depth : Int32,
) -> Bool {
  guard depth <= MAX_CONVERTER_DEPTH &&
    catalog.converters.get(conv_id) is Some(conv) else {
    return false
  }
  if conv.kind == 568 {
    return catalog.models.get(conv.view_model_id) is Some(_)
  }
  if conv.kind == 499 {
    return conv.group_items.all(id => {
      is_supported_list_converter(catalog, id, depth + 1)
    })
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
  guard parent_id > 0 && objects.get(parent_id) is Some({ kind: 409, .. }) else {
    return false
  }
  children[parent_id].any(id => {
    let sibling = objects[id]
    sibling.kind == 521 &&
    number(sibling.props.get(851), 0) != 0 &&
    number(sibling.props.get(850), 0) == 0
  })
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
    if obj.kind is (648 | 606 | 625) {
      let parent_id = int_field(obj, 5, 0)
      if parent_id <= 0 ||
        parent_id >= objects.length() ||
        objects[parent_id].kind != 559 {
        let warning = match obj.kind {
          648 => "ArtboardListMapRule"
          606 => "ArtboardComponentListOverride"
          _ => "ListFollowPathConstraint"
        }
        warnings.insert(warning)
      }
      continue
    }
    guard obj.kind == 559 else { continue }
    let unsupported_scroll = list_has_unsupported_scroll_parent(
      objects, children, id,
    )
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
    let binding = bindings
      .iter()
      .find_first(bind => {
        bind.target == id &&
        bind.property == 800 &&
        bind.source.writes_target() &&
        !bind.source.path.is_empty()
      })
    let supported = binding is Some(bind) &&
      (
        bind.source.converter_id < 0 ||
        is_supported_list_converter(vm_catalog, bind.source.converter_id, 0)
      )
    if !supported || unsupported_scroll || int_field(obj, 23, 3) != 3 {
      warnings.insert("ArtboardComponentList")
    }
    specs.push({
      id,
      name: text(obj, 4),
      binding,
      map_rules,
      overrides,
      follow_constraints,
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
      window: Map([]),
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
  self.item_sizes.get(index).unwrap_or((0.0, 0.0))
}

///|
fn ComponentListState::set_item_size_at(
  self : ComponentListState,
  index : Int32,
  w : Double,
  h : Double,
) -> Bool {
  guard self.item_sizes.get(index) is Some((ow, oh)) else { return false }
  let nw = sanitize_virtual_dim(w)
  let nh = sanitize_virtual_dim(h)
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
  guard !scrolls.is_empty() &&
    list_id > 0 &&
    f.parents.get(list_id) is Some(parent) &&
    parent > 0 &&
    f.objects.get(parent) is Some({ kind: 409, .. }) else {
    return None
  }
  scrolls.iter().find_first(s => s.spec.content == parent && s.virtualize(f))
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
    clear_num_to_list_items(list_state, reclaim_vm)
    list_state.num_to_list_vm_id = -1
    return []
  }
  let count = raw_count
    .floor()
    .clamp(min=0.0, max=MAX_VM_LIST_ITEMS.to_double())
    .to_int()
  if list_state.num_to_list_vm_id != vm_id {
    clear_num_to_list_items(list_state, reclaim_vm)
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
  guard converter_at(store, conv_id, depth) is Some(conv) else {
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
          clear_num_to_list_items(list_state, reclaim_vm)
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
  guard list_state.spec.binding is Some(bind) &&
    !parent_ctx.is_empty() &&
    bind.source.resolve(store, parent_ctx)
    is Some((src_inst_id, src_prop_idx, cell)) else {
    clear_num_to_list_items(list_state, reclaim_vm)
    return ([], None)
  }
  let source = (src_inst_id, src_prop_idx)
  if bind.source.converter_id < 0 {
    if cell.kind != "list" {
      return ([], None)
    }
    return (store.list_items_at(src_inst_id, src_prop_idx), Some(source))
  }
  let raw = read_cell_data_val(cell, src_inst_id, src_prop_idx)
  let (val, produced) = eval_list_converter(
    list_state,
    store,
    parent_ctx,
    bind.source.converter_id,
    raw,
    bind.source.flags,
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
  guard vm_id >= 0 else { return -1 }
  if spec.map_rules.get(vm_id) is Some(mapped) && boards.get(mapped) is Some(_) {
    return mapped
  }
  boards.search_by(b => b.view_model_id == vm_id).unwrap_or(-1)
}

///|
fn release_component_lists_view_models(
  lists : Array[ComponentListState],
  mounts : Mounts,
) -> Unit {
  for list_state in lists {
    for row_opt in list_state.rows {
      if row_opt is Some(r) {
        mounts.release(r.inst)
      }
    }
    list_state.items = []
    list_state.item_boards = []
    list_state.item_sizes = []
    list_state.rows = []
    list_state.virtualized = false
    list_state.window.clear()
    list_state.num_to_list_items.clear()
    list_state.num_to_list_vm_id = -1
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
  let indices : Array[Int32] = if list_state.virtualized &&
    !list_state.window.is_empty() {
    list_state.window
    .keys()
    .filter(i => list_state.rows.get(i) is Some(Some(_)))
    .collect()
  } else {
    Array::makei(n, i => i)
  }
  guard store is Some(store) else { return indices }
  fn draw_index(i : Int32) -> Double {
    guard list_state.rows[i] is Some(row) &&
      store.get_inst(row.item_inst_id) is Some(instance) else {
      return 0.0
    }
    for cell in instance.cells {
      if cell.symbol_type == 16 && cell.kind == "number" {
        return if cell.number.is_finite() { cell.number } else { 0.0 }
      }
    }
    0.0
  }
  // Most lists have no drawIndex. Only allocate sort keys once a row
  // actually differs from the implicit zero.
  let keys : Array[(Double, Int32)] = []
  for pos, i in indices {
    let value = draw_index(i)
    if keys.is_empty() {
      if value == 0.0 {
        continue
      }
      for earlier in indices[:pos] {
        keys.push((0.0, earlier))
      }
    }
    keys.push((value, i))
  }
  if keys.is_empty() {
    return indices
  }
  keys.mut_view().stable_sort_by((a, b) => a.0.compare(b.0))
  keys.map(pair => pair.1)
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
) -> Placement {
  let key = (host_id, row_idx)
  let ltr = layout.list_row_ltr.get(key).unwrap_or(true)
  let frame = row_inst.scene.frame
  let box = layout.list_row_boxes.get(key)
  let size = match box {
    Some((_, _, w, h)) => Some((w, h))
    None => layout.list_row_sizes.get(key)
  }
  let row_transform = match layout.list_row_transforms.get(key) {
    Some(m) =>
      if apply_row_rotation {
        m
      } else {
        { ..identity(), x: m.x, y: m.y, }
      }
    None => {
      let (x, y) = match box {
        Some((bx, by, w, h)) =>
          (bx + frame.num(0, 11, 0) * w, by + frame.num(0, 12, 0) * h)
        None => (frame.num(0, 13, 0), frame.num(0, 14, 0))
      }
      { ..identity(), x, y, }
    }
  }
  { transform: list_world.concat(row_transform), origin: None, size, ltr, }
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

///|
fn clear_num_to_list_items(
  list_state : ComponentListState,
  reclaim_vm : Ref[Bool],
) -> Unit {
  if !list_state.num_to_list_items.is_empty() {
    list_state.num_to_list_items.clear()
    reclaim_vm.val = true
  }
}
