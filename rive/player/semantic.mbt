///|
/// Hard cap on collected semantic nodes across root and nested artboards.
const MAX_SEMANTIC_NODES : Int32 = 4096

///|
/// Hard cap on semantic tree recursion depth.
const MAX_SEMANTIC_DEPTH : Int32 = 64

///|
/// Hard cap on inferred/derived semantic label length in code units.
const MAX_SEMANTIC_LABEL_LEN : Int32 = 4096

///|
/// An exposed node in the current semantic tree, flattened in visual reading
/// order. Keys stay stable for the active selection across hide/show cycles
/// and distinguish nested instances and multiple nodes on the same component.
#derive(ToJson)
pub struct SemanticNode {
  key : String
  parent_key : String
  label : String
  role : Int32
  selected : Bool
  expanded : Bool
  state_flags : UInt32
  trait_flags : UInt32
  value : String
  hint : String
  heading_level : UInt32
  x : Double
  y : Double
  width : Double
  height : Double
  actions : Array[String]
}

///|
priv enum SemanticPathSeg {
  NestedHost(Int32)
  /// Include the focus scope to invalidate old keys on replacement.
  SwappedHost(Int32, Int32)
  ListRow(Int32, Int32)
}

///|
priv struct RawSemanticNode {
  key : String
  is_boundary : Bool
  hidden : Bool
  focus_scope_id : Int32
  owner_id : Int32
  sd_id : Int32
  host_path : Array[SemanticPathSeg]
  role : Int32
  label : String
  state_flags : UInt32
  trait_flags : UInt32
  value : String
  hint : String
  heading_level : UInt32
  bounds : SemanticBounds
  actions : Array[String]
  children : Array[Int32]
}

///|
/// Mirrors `rive::isInteractiveRole`. `textField (6)` requires an explicit label.
fn is_interactive_semantic_role(role : Int32) -> Bool {
  match role {
    1 | 2 | 3 | 4 | 5 | 11 | 12 | 17 => true
    _ => false
  }
}

///|
fn char_utf16_len(ch : Char) -> Int32 {
  if ch.to_int() > 0xFFFF {
    2
  } else {
    1
  }
}

///|
/// Append full Unicode scalar values without exceeding `MAX_SEMANTIC_LABEL_LEN`
/// UTF-16 code units. Sets `truncated` on the first code point that does not
/// fit so later segments cannot skip past it or scan huge tails.
fn append_bounded_codepoints(
  out : StringBuilder,
  wrote : Ref[Int32],
  truncated : Ref[Bool],
  input : String,
) -> Unit {
  if truncated.val || input.is_empty() {
    return
  }
  if wrote.val + input.length() <= MAX_SEMANTIC_LABEL_LEN {
    out.write_string(input)
    wrote.val += input.length()
    return
  }
  for ch in input {
    let u = char_utf16_len(ch)
    if wrote.val + u > MAX_SEMANTIC_LABEL_LEN {
      truncated.val = true
      break
    }
    out.write_char(ch)
    wrote.val += u
  }
}

///|
/// Append whitespace-normalized full Unicode scalar values in a single pass,
/// stopping at the first code point that would exceed `MAX_SEMANTIC_LABEL_LEN`.
fn append_normalized_label(
  out : StringBuilder,
  wrote : Ref[Int32],
  pending_space : Ref[Bool],
  truncated : Ref[Bool],
  input : String,
) -> Unit {
  if truncated.val || input.is_empty() {
    return
  }
  for ch in input {
    let cp = ch.to_int()
    if cp <= 32 {
      if wrote.val > 0 {
        pending_space.val = true
      }
      continue
    }
    let need_space = if pending_space.val { 1 } else { 0 }
    let u = char_utf16_len(ch)
    if wrote.val + need_space + u > MAX_SEMANTIC_LABEL_LEN {
      truncated.val = true
      break
    }
    if pending_space.val {
      out.write_char(' ')
      wrote.val += 1
      pending_space.val = false
    }
    out.write_char(ch)
    wrote.val += u
  }
}

///|
/// Trim leading/trailing ASCII control & space characters and collapse internal
/// runs to a single space, matching `normalizeLabel` in `semantic_manager.cpp`.
fn normalize_semantic_label(input : String) -> String {
  let out = StringBuilder()
  let wrote : Ref[Int32] = Ref(0)
  let pending_space : Ref[Bool] = Ref(false)
  let truncated : Ref[Bool] = Ref(false)
  append_normalized_label(out, wrote, pending_space, truncated, input)
  out.to_string()
}

///|
fn read_pose_or_prop_bool(f : Frame, id : Int32, key : Int32) -> Bool? {
  let raw = match f.pose.get((id, key)) {
    Some(v) => Some(v)
    None => f.objects[id].props.get(key)
  }
  match raw {
    Some(@rive.Flag(b)) => Some(b)
    Some(@rive.Uint(u)) => Some(u != 0U)
    Some(@rive.Float32(v)) if v.is_finite() => Some(v != 0.0)
    _ => None
  }
}

///|
fn read_pose_or_prop_uint(f : Frame, id : Int32, key : Int32) -> UInt32? {
  let raw = match f.pose.get((id, key)) {
    Some(v) => Some(v)
    None => f.objects[id].props.get(key)
  }
  match raw {
    Some(@rive.Uint(u)) => Some(u)
    Some(@rive.Flag(b)) => Some(if b { 1U } else { 0U })
    Some(@rive.Float32(v)) if v.is_finite() && v >= 0.0 =>
      Some(v.round().to_uint())
    _ => None
  }
}

///|
fn apply_bit_overrides(
  f : Frame,
  id : Int32,
  initial : UInt32,
  bits : Array[(Int32, UInt32)],
) -> UInt32 {
  let mut flags = initial
  for entry in bits {
    match read_pose_or_prop_bool(f, id, entry.0) {
      Some(true) => flags = flags | entry.1
      Some(false) => flags = flags & entry.1.lnot()
      None => ()
    }
  }
  flags
}

///|
fn resolve_semantic_trait_flags(
  f : Frame,
  sd_id : Int32,
  owner_id : Int32,
) -> UInt32 {
  let mut flags = f.uint(sd_id, 987, 0U)
  if owner_id >= 0 && owner_id < f.children.length() {
    for child in f.children[owner_id] {
      if f.objects[child].kind == 653 {
        flags = flags | 64U
        break
      }
    }
  }
  apply_bit_overrides(f, sd_id, flags, [
    (989, 1U),
    (990, 2U),
    (991, 4U),
    (992, 8U),
    (993, 16U),
    (994, 32U),
    (995, 64U),
  ])
}

///|
fn resolve_semantic_state_flags(f : Frame, sd_id : Int32) -> UInt32 {
  let mut flags = apply_bit_overrides(f, sd_id, f.uint(sd_id, 988, 0U), [
    (996, 1U),
    (997, 2U),
    (1000, 16U),
    (1001, 32U),
    (1002, 64U),
    (1003, 128U),
    (1004, 256U),
    (1005, 512U),
    (1006, 1024U),
    (1007, 2048U),
    (1008, 4096U),
    (1009, 8192U),
  ])
  if read_pose_or_prop_uint(f, sd_id, 998) is Some(checked) {
    flags = (flags & 12U.lnot()) | ((checked & 3U) << 2)
  }
  flags
}

///|
fn infer_text_semantic_label(f : Frame, text_id : Int32) -> String {
  if text_id < 0 ||
    text_id >= f.objects.length() ||
    f.objects[text_id].kind != 134 {
    return ""
  }
  let buf = StringBuilder()
  let wrote : Ref[Int32] = Ref(0)
  let truncated : Ref[Bool] = Ref(false)
  for child in f.children[text_id] {
    if truncated.val {
      break
    }
    if f.objects[child].kind == 135 {
      append_bounded_codepoints(buf, wrote, truncated, f.str(child, 268, ""))
    }
  }
  buf.to_string()
}

///|
fn format_semantic_key(
  host_path : Array[SemanticPathSeg],
  sd_id : Int32,
) -> String {
  if host_path.is_empty() {
    return sd_id.to_string()
  }
  let buf = StringBuilder()
  for seg in host_path {
    match seg {
      NestedHost(hid) => buf.write_string(hid.to_string())
      SwappedHost(hid, scope) | ListRow(hid, scope) => {
        buf.write_string(hid.to_string())
        buf.write_char(':')
        buf.write_string(scope.to_string())
      }
    }
    buf.write_char('/')
  }
  buf.write_string(sd_id.to_string())
  buf.to_string()
}

///|
fn attach_semantic_child(
  arena : Array[RawSemanticNode],
  roots : Array[Int32],
  parent_idx : Int32,
  child_idx : Int32,
) -> Unit {
  if parent_idx >= 0 {
    arena[parent_idx].children.push(child_idx)
  } else {
    roots.push(child_idx)
  }
}

///|
fn collect_semantic_artboard(
  board : Board,
  frame : Frame,
  machines : Array[Machine],
  scrolls : Array[ScrollState],
  scroll_bars : Array[ScrollBarState],
  focus : FocusManager,
  scope_id : Int32,
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  parent_transform : Matrix,
  is_root : Bool,
  origin_override : (Double, Double)?,
  size_override : (Double, Double)?,
  host_path : Array[SemanticPathSeg],
  parent_semantic_idx : Int32,
  depth : Int32,
  arena : Array[RawSemanticNode],
  roots : Array[Int32],
  lists~ : Array[ComponentListState] = [],
  lists_by_id~ : Map[Int32, Int32] = Map([]),
  parent_is_ltr~ : Bool = true,
  layout_anim~ : LayoutAnimState? = None,
) -> Unit {
  if depth > MAX_SEMANTIC_DEPTH || arena.length() >= MAX_SEMANTIC_NODES {
    return
  }
  let geom = SemanticGeometry::new(
    board,
    frame,
    scrolls,
    scroll_bars,
    nested,
    nested_by_id,
    parent_transform,
    is_root,
    origin_override,
    size_override,
    lists~,
    lists_by_id~,
    parent_is_ltr~,
    layout_anim~,
  )
  let effective_parent = if !is_root {
    let b_idx = arena.length()
    arena.push({
      key: "",
      is_boundary: true,
      hidden: false,
      focus_scope_id: scope_id,
      owner_id: 0,
      sd_id: -1,
      host_path: host_path.copy(),
      role: 0,
      label: "",
      state_flags: 0U,
      trait_flags: 0U,
      value: "",
      hint: "",
      heading_level: 0U,
      bounds: geom.boundary_bounds(),
      actions: [],
      children: [],
    })
    attach_semantic_child(arena, roots, parent_semantic_idx, b_idx)
    b_idx
  } else {
    parent_semantic_idx
  }

  // Pass 1: create nodes for every SemanticData so parent lookups succeed even
  // when a parent's SemanticData appears at a higher slot than its children.
  let first_sd_by_owner : Map[Int32, Int32] = Map([])
  let local_nodes : Array[(Int32, Int32)] = []
  for sd_id in 1..<frame.objects.length() {
    if frame.objects[sd_id].kind != 668 {
      continue
    }
    if arena.length() >= MAX_SEMANTIC_NODES {
      break
    }
    let owner_id = int_field(frame.objects[sd_id], 5, 0)
    let trait_flags = resolve_semantic_trait_flags(frame, sd_id, owner_id)
    let mut state_flags = resolve_semantic_state_flags(frame, sd_id)
    if is_first_semantic_data_of_owner(frame, owner_id, sd_id) {
      if focus.node_by_target.get((scope_id, owner_id)) is Some(nid) {
        state_flags = if focus.nodes[nid].has_focus {
          state_flags | 128U
        } else {
          state_flags & 128U.lnot()
        }
      }
    }
    let mut role = frame.uint(sd_id, 982, 0U).reinterpret_as_int()
    let mut label = frame.str(sd_id, 983, "")
    // Why: value and hint are only what the file, a binding or a timeline
    // supplies. They are never derived from labels or read from text buffers,
    // which may hold passwords, and keep their whitespace and Unicode intact.
    let value = frame.str(sd_id, 984, "")
    let hint = frame.str(sd_id, 985, "")
    let heading_level = frame.uint(sd_id, 986, 0U)
    if role == 0 && label == "" {
      let inferred = infer_text_semantic_label(frame, owner_id)
      if inferred != "" {
        role = 7
        label = inferred
      }
    }
    let hidden = geom.is_hidden(sd_id) ||
      geom.is_hidden(owner_id) ||
      (state_flags & 256U) != 0U
    let bounds = if hidden {
      empty_semantic_bounds()
    } else {
      geom.bounds(owner_id)
    }
    let actions = if hidden {
      []
    } else {
      collect_semantic_actions(frame, owner_id, sd_id, machines)
    }
    let idx = arena.length()
    arena.push({
      key: format_semantic_key(host_path, sd_id),
      is_boundary: false,
      hidden,
      focus_scope_id: scope_id,
      owner_id,
      sd_id,
      host_path: host_path.copy(),
      role,
      label,
      state_flags,
      trait_flags,
      value,
      hint,
      heading_level,
      bounds,
      actions,
      children: [],
    })
    if !first_sd_by_owner.contains(owner_id) {
      first_sd_by_owner[owner_id] = idx
    }
    local_nodes.push((idx, owner_id))
  }

  // Pass 2: link each SemanticData to the closest ancestor SemanticData strictly
  // above its owner; sibling SemanticData on one component share that parent.
  for pair in local_nodes {
    let (idx, owner_id) = pair
    let mut parent_idx = effective_parent
    if owner_id > 0 {
      let mut cur = int_field(frame.objects[owner_id], 5, 0)
      let mut hops = 0
      while cur >= 0 && hops < 128 {
        if first_sd_by_owner.get(cur) is Some(found) {
          parent_idx = found
          break
        }
        if cur == 0 {
          break
        }
        cur = int_field(frame.objects[cur], 5, 0)
        hops += 1
      }
    }
    attach_semantic_child(arena, roots, parent_idx, idx)
  }

  // Pass 3: descend into visible nested artboards, attaching each boundary under
  // the closest SemanticData at or above the host (stopping before the Artboard,
  // matching `SemanticData::findClosestSemanticNode`).
  for inst in nested {
    if arena.length() >= MAX_SEMANTIC_NODES {
      break
    }
    let host_id = inst.spec.id
    if geom.is_hidden(host_id) {
      continue
    }
    let mut host_parent = effective_parent
    let mut cur = host_id
    let mut hops = 0
    while cur > 0 && hops < 128 {
      if first_sd_by_owner.get(cur) is Some(found) {
        host_parent = found
        break
      }
      cur = int_field(frame.objects[cur], 5, 0)
      hops += 1
    }
    let (nested_world, _) = frame.world_with(
      host_id,
      geom.content_transform,
      geom.overrides,
    )
    let (child_transform, child_origin, child_size) = resolve_nested_host_transform(
      frame,
      host_id,
      inst,
      nested_world,
      geom.layout,
    )
    let child_machines : Array[Machine] = []
    for anim in inst.animations {
      if anim.runtime is Machine(sm) {
        child_machines.push(sm.machine)
      }
    }
    host_path.push(
      if inst.bound {
        SwappedHost(host_id, inst.focus_scope_id)
      } else {
        NestedHost(host_id)
      },
    )
    collect_semantic_artboard(
      inst.board,
      inst.frame,
      child_machines,
      inst.scrolls,
      inst.scroll_bars,
      focus,
      inst.focus_scope_id,
      inst.nested,
      inst.nested_by_id,
      child_transform,
      false,
      child_origin,
      child_size,
      host_path,
      host_parent,
      depth + 1,
      arena,
      roots,
      lists=inst.lists,
      lists_by_id=inst.lists_by_id,
      layout_anim=inst.active_layout_anim(),
    )
    ignore(host_path.pop())
  }
  for list_state in lists {
    if arena.length() >= MAX_SEMANTIC_NODES {
      break
    }
    let host_id = list_state.spec.id
    if geom.is_hidden(host_id) {
      continue
    }
    let mut host_parent = effective_parent
    let mut cur = host_id
    let mut hops = 0
    while cur > 0 && hops < 128 {
      if first_sd_by_owner.get(cur) is Some(found) {
        host_parent = found
        break
      }
      cur = int_field(frame.objects[cur], 5, 0)
      hops += 1
    }
    let (list_world, _) = frame.world_with(
      host_id,
      geom.content_transform,
      geom.overrides,
    )
    for row_idx, row_opt in list_state.rows {
      if arena.length() >= MAX_SEMANTIC_NODES {
        break
      }
      guard row_opt is Some(row) else { continue }
      if geom.layout.list_row_hidden.contains((host_id, row_idx)) {
        continue
      }
      let inst = row.inst
      let (child_transform, child_size, row_ltr) = resolve_list_row_transform(
        host_id,
        row_idx,
        inst,
        list_world,
        geom.layout,
      )
      let child_machines : Array[Machine] = []
      for anim in inst.animations {
        if anim.runtime is Machine(sm) {
          child_machines.push(sm.machine)
        }
      }
      host_path.push(ListRow(host_id, row.row_key))
      collect_semantic_artboard(
        inst.board,
        inst.frame,
        child_machines,
        inst.scrolls,
        inst.scroll_bars,
        focus,
        inst.focus_scope_id,
        inst.nested,
        inst.nested_by_id,
        child_transform,
        false,
        None,
        child_size,
        host_path,
        host_parent,
        depth + 1,
        arena,
        roots,
        lists=inst.lists,
        lists_by_id=inst.lists_by_id,
        parent_is_ltr=row_ltr,
        layout_anim=inst.active_layout_anim(),
      )
      ignore(host_path.pop())
    }
  }
}

///|
/// Sort siblings top-to-bottom, left-to-right with empty-bounds nodes last and
/// original insertion index tie-breaking for cross-target stability.
fn sort_semantic_children(
  arena : Array[RawSemanticNode],
  indices : Array[Int32],
  depth : Int32,
) -> Unit {
  if depth > MAX_SEMANTIC_DEPTH {
    return
  }
  if indices.length() > 1 {
    let keyed : Array[(Int32, Int32)] = []
    for pos, idx in indices {
      keyed.push((idx, pos))
    }
    keyed.sort_by(fn(a, b) {
      let ba = arena[a.0].bounds
      let bb = arena[b.0].bounds
      if ba.valid != bb.valid {
        return if ba.valid { -1 } else { 1 }
      }
      if ba.valid {
        if ba.min_y < bb.min_y {
          return -1
        }
        if ba.min_y > bb.min_y {
          return 1
        }
        if ba.min_x < bb.min_x {
          return -1
        }
        if ba.min_x > bb.min_x {
          return 1
        }
      }
      a.1.compare(b.1)
    })
    for i, item in keyed {
      indices[i] = item.0
    }
  }
  for idx in indices {
    if !arena[idx].hidden {
      sort_semantic_children(arena, arena[idx].children, depth + 1)
    }
  }
}

///|
fn collect_labels_from_subtree(
  arena : Array[RawSemanticNode],
  idx : Int32,
  text_buf : StringBuilder,
  text_len : Ref[Int32],
  pending_space : Ref[Bool],
  text_truncated : Ref[Bool],
  image_out : Ref[String],
  absorbed : Array[Int32],
  depth : Int32,
) -> Unit {
  if depth > MAX_SEMANTIC_DEPTH {
    return
  }
  let node = arena[idx]
  if node.hidden || is_interactive_semantic_role(node.role) {
    return
  }
  absorbed.push(idx)
  if node.role == 7 && node.label != "" {
    if !text_truncated.val {
      if text_len.val > 0 {
        pending_space.val = true
      }
      append_normalized_label(
        text_buf,
        text_len,
        pending_space,
        text_truncated,
        node.label,
      )
    }
  } else if node.role == 8 && node.label != "" && image_out.val == "" {
    image_out.val = node.label
  }
  for child in node.children {
    collect_labels_from_subtree(
      arena,
      child,
      text_buf,
      text_len,
      pending_space,
      text_truncated,
      image_out,
      absorbed,
      depth + 1,
    )
  }
}

///|
fn derive_labels_visit(
  arena : Array[RawSemanticNode],
  idx : Int32,
  derived_labels : Map[Int32, String],
  excluded : Set[Int32],
  depth : Int32,
) -> Unit {
  if depth > MAX_SEMANTIC_DEPTH {
    return
  }
  let node = arena[idx]
  if node.hidden {
    return
  }
  if is_interactive_semantic_role(node.role) && node.label == "" {
    let text_buf = StringBuilder()
    let text_len : Ref[Int32] = Ref(0)
    let pending_space : Ref[Bool] = Ref(false)
    let text_truncated : Ref[Bool] = Ref(false)
    let image_out : Ref[String] = Ref("")
    let absorbed : Array[Int32] = []
    for child in node.children {
      collect_labels_from_subtree(
        arena,
        child,
        text_buf,
        text_len,
        pending_space,
        text_truncated,
        image_out,
        absorbed,
        depth + 1,
      )
    }
    let mut derived = text_buf.to_string()
    if derived == "" && image_out.val != "" {
      derived = normalize_semantic_label(image_out.val)
    }
    if derived != "" {
      derived_labels[idx] = derived
      for a in absorbed {
        excluded.insert(a)
      }
    }
  }
  for child in node.children {
    if !excluded.contains(child) {
      derive_labels_visit(arena, child, derived_labels, excluded, depth + 1)
    }
  }
}

///|
fn flatten_semantic_node(
  arena : Array[RawSemanticNode],
  idx : Int32,
  parent_key : String,
  derived_labels : Map[Int32, String],
  excluded : Set[Int32],
  out : Array[SemanticNode],
  by_key : Map[String, Int32],
  depth : Int32,
) -> Unit {
  if depth > MAX_SEMANTIC_DEPTH {
    return
  }
  let node = arena[idx]
  if node.hidden {
    return
  }
  if excluded.contains(idx) || node.is_boundary {
    for child in node.children {
      flatten_semantic_node(
        arena,
        child,
        parent_key,
        derived_labels,
        excluded,
        out,
        by_key,
        depth + 1,
      )
    }
    return
  }
  let label = match derived_labels.get(idx) {
    Some(s) => s
    None => node.label
  }
  let b = node.bounds
  let sf = node.state_flags
  by_key[node.key] = idx
  out.push({
    key: node.key,
    parent_key,
    label,
    role: node.role,
    selected: (sf & 2U) != 0U,
    expanded: (sf & 1U) != 0U,
    state_flags: sf,
    trait_flags: node.trait_flags,
    value: node.value,
    hint: node.hint,
    heading_level: node.heading_level,
    x: b.min_x,
    y: b.min_y,
    width: if b.valid {
      b.max_x - b.min_x
    } else {
      0.0
    },
    height: if b.valid {
      b.max_y - b.min_y
    } else {
      0.0
    },
    actions: node.actions.copy(),
  })
  for child in node.children {
    flatten_semantic_node(
      arena,
      child,
      node.key,
      derived_labels,
      excluded,
      out,
      by_key,
      depth + 1,
    )
  }
}

///|
fn Player::build_semantic_snapshot(
  self : Player,
) -> (Array[RawSemanticNode], Array[SemanticNode], Map[String, Int32]) {
  let arena : Array[RawSemanticNode] = []
  let roots : Array[Int32] = []
  let root_machines : Array[Machine] = match self.machine {
    Some(m) => [m]
    None => []
  }
  let host_path : Array[SemanticPathSeg] = []
  collect_semantic_artboard(
    self.board,
    self.frame,
    root_machines,
    self.scrolls,
    self.scroll_bars,
    self.focus,
    0,
    self.nested,
    self.nested_by_id,
    identity(),
    true,
    None,
    None,
    host_path,
    -1,
    0,
    arena,
    roots,
    lists=self.lists,
    lists_by_id=self.lists_by_id,
    layout_anim=self.active_layout_anim(),
  )
  sort_semantic_children(arena, roots, 0)
  let derived_labels : Map[Int32, String] = Map([])
  let excluded : Set[Int32] = Set([])
  for r in roots {
    derive_labels_visit(arena, r, derived_labels, excluded, 0)
  }
  let flat : Array[SemanticNode] = []
  let by_key : Map[String, Int32] = Map([])
  for r in roots {
    flatten_semantic_node(
      arena, r, "", derived_labels, excluded, flat, by_key, 0,
    )
  }
  (arena, flat, by_key)
}

///|
/// Enumerate currently visible semantic nodes in reading order without mutating
/// playback state, clocks or queued events.
pub fn Player::semantic_nodes(self : Player) -> Array[SemanticNode] {
  let (_, flat, _) = self.build_semantic_snapshot()
  flat
}
