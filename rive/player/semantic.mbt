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
/// Paths exist only while taking or dispatching one fresh snapshot. A
/// public key keeps the row identity or replacement scope, never its index.
priv struct SemanticMount {
  inst : NestedInstance
  row : (ComponentListState, Int32)?
}

///|
#derive(Default)
priv struct RawSemanticNode {
  key : String
  is_boundary : Bool
  hidden : Bool
  focus_scope_id : Int32
  owner_id : Int32
  host_path : Array[SemanticMount]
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
  role is (1 | 2 | 3 | 4 | 5 | 11 | 12 | 17)
}

///|
priv struct SemanticLabel {
  out : StringBuilder
  mut units : Int32
  mut truncated : Bool
}

///|
fn SemanticLabel::new() -> SemanticLabel {
  { out: StringBuilder(), units: 0, truncated: false, }
}

///|
/// Why: inferred runs concatenate verbatim. Derived labels separate fragments
/// with one space and collapse ASCII whitespace. Stop on the first scalar that
/// does not fit, counting its leading space and both UTF-16 units together.
fn SemanticLabel::append(
  self : SemanticLabel,
  input : String,
  normalize~ : Bool,
) -> Unit {
  if self.truncated || input.is_empty() {
    return
  }
  if !normalize && input.length() <= MAX_SEMANTIC_LABEL_LEN - self.units {
    self.out.write_string(input)
    self.units += input.length()
    return
  }
  let mut space = normalize && self.units > 0
  for ch in input {
    if normalize && ch.to_int() <= 32 {
      space = self.units > 0
      continue
    }
    let width = if ch.to_int() > 0xFFFF { 2 } else { 1 }
    let next = self.units + width + (if space { 1 } else { 0 })
    if next > MAX_SEMANTIC_LABEL_LEN {
      self.truncated = true
      break
    }
    if space {
      self.out.write_char(' ')
      space = false
    }
    self.out.write_char(ch)
    self.units = next
  }
}

///|
/// Trim leading/trailing ASCII control & space characters and collapse internal
/// runs to a single space, matching `normalizeLabel` in `semantic_manager.cpp`.
fn normalize_semantic_label(input : String) -> String {
  let label = SemanticLabel::new()
  label.append(input, normalize=true)
  label.out.to_string()
}

///|
fn read_pose_or_prop_bool(f : Frame, id : Int32, key : Int32) -> Bool? {
  match f.prop(id, key) {
    Some(@rive.Flag(b)) => Some(b)
    Some(@rive.Uint(u)) => Some(u != 0U)
    Some(@rive.Float32(v)) if v.is_finite() => Some(v != 0.0)
    _ => None
  }
}

///|
fn read_pose_or_prop_uint(f : Frame, id : Int32, key : Int32) -> UInt32? {
  match f.prop(id, key) {
    Some(@rive.Uint(u)) => Some(u)
    Some(@rive.Flag(b)) => Some(if b { 1U } else { 0U })
    Some(@rive.Float32(v)) if v.is_finite() && v >= 0.0 =>
      Some(v.round().to_uint())
    _ => None
  }
}

///|
fn Frame::semantic_bits(
  self : Frame,
  id : Int32,
  initial : UInt32,
  first : Int32,
  bits : Array[Int32],
) -> UInt32 {
  let mut flags = initial
  for bit in bits {
    let mask = 1U << bit
    match read_pose_or_prop_bool(self, id, first + bit) {
      Some(true) => flags = flags | mask
      Some(false) => flags = flags & mask.lnot()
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
  if f.children.get(owner_id) is Some(children) &&
    children.any(child => f.objects[child].kind == 653) {
    flags = flags | 64U
  }
  f.semantic_bits(sd_id, flags, 989, [0, 1, 2, 3, 4, 5, 6])
}

///|
fn resolve_semantic_state_flags(f : Frame, sd_id : Int32) -> UInt32 {
  // Checked occupies two bits. The other overrides follow their bit offsets.
  let flags = f.semantic_bits(sd_id, f.uint(sd_id, 988, 0U), 996, [
    0, 1, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13,
  ])
  match read_pose_or_prop_uint(f, sd_id, 998) {
    Some(checked) => (flags & 12U.lnot()) | ((checked & 3U) << 2)
    None => flags
  }
}

///|
fn infer_text_semantic_label(f : Frame, text_id : Int32) -> String {
  guard f.objects.get(text_id) is Some({ kind: 134, .. }) else { return "" }
  let label = SemanticLabel::new()
  for child in f.children[text_id] {
    if label.truncated {
      break
    }
    if f.objects[child].kind == 135 {
      label.append(f.str(child, 268, ""), normalize=false)
    }
  }
  label.out.to_string()
}

///|
fn Scene::collect_semantics(
  self : Scene,
  focus : FocusManager,
  place : Placement,
  host_path : Array[SemanticMount],
  prefix : String,
  parent_semantic_idx : Int32,
  arena : Array[RawSemanticNode],
  roots : Array[Int32],
) -> Unit {
  if host_path.length() > MAX_SEMANTIC_DEPTH ||
    arena.length() >= MAX_SEMANTIC_NODES {
    return
  }
  let { frame, is_root, machines, scope_id, .. } = self
  let setup = self.setup(place)
  let geom = SemanticGeometry::new(setup)
  fn attach(parent : Int32, idx : Int32) -> Unit {
    let siblings = if parent >= 0 { arena[parent].children } else { roots }
    siblings.push(idx)
  }
  let effective_parent = if !is_root {
    let b_idx = arena.length()
    arena.push({
      ..(Default::default() : RawSemanticNode),
      is_boundary: true,
      focus_scope_id: scope_id,
      host_path,
      bounds: geom.boundary_bounds(),
    })
    attach(parent_semantic_idx, b_idx)
    b_idx
  } else {
    parent_semantic_idx
  }

  // Pass 1: create nodes for every SemanticData so parent lookups succeed even
  // when a parent's SemanticData appears at a higher slot than its children.
  let first_sd_by_owner : Map[Int32, Int32] = Map([])
  let local_start = arena.length()
  for sd_id in 1..<frame.objects.length() {
    guard frame.objects[sd_id].kind == 668 else { continue }
    if arena.length() >= MAX_SEMANTIC_NODES {
      break
    }
    let owner_id = frame.parents[sd_id]
    let trait_flags = resolve_semantic_trait_flags(frame, sd_id, owner_id)
    let mut state_flags = resolve_semantic_state_flags(frame, sd_id)
    let first = is_first_semantic_data_of_owner(frame, owner_id, sd_id)
    if first && focus.node_by_target.get((scope_id, owner_id)) is Some(nid) {
      state_flags = if focus.nodes[nid].has_focus {
        state_flags | 128U
      } else {
        state_flags & 128U.lnot()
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
    let hidden = setup.hidden_for_focus(sd_id) ||
      setup.hidden_for_focus(owner_id) ||
      (state_flags & 256U) != 0U
    let bounds = if hidden { Default::default() } else { geom.bounds(owner_id) }
    let actions = if hidden || !first {
      []
    } else {
      collect_semantic_actions(owner_id, machines)
    }
    let idx = arena.length()
    arena.push({
      key: prefix + sd_id.to_string(),
      is_boundary: false,
      hidden,
      focus_scope_id: scope_id,
      owner_id,
      host_path,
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
  }

  // Pass 2: link each SemanticData to the closest ancestor SemanticData strictly
  // above its owner; sibling SemanticData on one component share that parent.
  fn parent_for(start : Int32, include_board : Bool) -> Int32 {
    let mut cur = start
    for _ in 0..<128 {
      if cur < 0 || (cur == 0 && !include_board) {
        break
      }
      if first_sd_by_owner.get(cur) is Some(found) {
        return found
      }
      if cur == 0 {
        break
      }
      cur = frame.parents[cur]
    }
    effective_parent
  }
  for idx in local_start..<arena.length() {
    let owner = arena[idx].owner_id
    let parent = if owner > 0 {
      parent_for(frame.parents[owner], true)
    } else {
      effective_parent
    }
    attach(parent, idx)
  }

  // Pass 3: descend into visible nested artboards, attaching each boundary under
  // the closest SemanticData at or above the host (stopping before the Artboard,
  // matching `SemanticData::findClosestSemanticNode`).
  if arena.length() >= MAX_SEMANTIC_NODES {
    return
  }
  fn parent_at(id : Int32) -> Int32? {
    if setup.hidden_for_focus(id) {
      None
    } else {
      Some(parent_for(id, false))
    }
  }
  ignore(
    setup.visit_placements(frame, parent_at, (parent, inst, child, row) => {
      let host = prefix + inst.spec.id.to_string()
      let path = if row is Some(_) {
        host + ":" + inst.list_row_key.to_string()
      } else if inst.bound {
        host + ":" + inst.scene.scope_id.to_string()
      } else {
        host
      }
      inst.scene.collect_semantics(
        focus,
        child,
        [..host_path, { inst, row, }],
        path + "/",
        parent,
        arena,
        roots,
      )
      arena.length() >= MAX_SEMANTIC_NODES
    }),
  )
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
    indices
    .mut_view()
    .stable_sort_by((a, b) => {
      let left = arena[a].bounds
      let right = arena[b].bounds
      if left.valid != right.valid {
        return if left.valid { -1 } else { 1 }
      }
      guard left.valid else { return 0 }
      if left.min_y != right.min_y {
        return left.min_y.compare(right.min_y)
      }
      left.min_x.compare(right.min_x)
    })
  }
  for idx in indices {
    if !arena[idx].hidden {
      sort_semantic_children(arena, arena[idx].children, depth + 1)
    }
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
    let text = SemanticLabel::new()
    let mut image = ""
    let absorbed : Array[Int32] = []
    fn collect(i : Int32, level : Int32) -> Unit {
      if level > MAX_SEMANTIC_DEPTH {
        return
      }
      let child = arena[i]
      if child.hidden || is_interactive_semantic_role(child.role) {
        return
      }
      absorbed.push(i)
      if child.role == 7 {
        text.append(child.label, normalize=true)
      } else if child.role == 8 && image.is_empty() {
        image = child.label
      }
      for j in child.children {
        collect(j, level + 1)
      }
    }
    for child in node.children {
      collect(child, depth + 1)
    }
    let derived = if text.out.is_empty() {
      normalize_semantic_label(image)
    } else {
      text.out.to_string()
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
fn Player::visit_semantics(
  self : Player,
  visit : (RawSemanticNode, String, String) -> Unit,
) -> Unit {
  let arena : Array[RawSemanticNode] = []
  let roots : Array[Int32] = []
  self.scene.collect_semantics(
    self.focus,
    Placement::root(),
    [],
    "",
    -1,
    arena,
    roots,
  )
  sort_semantic_children(arena, roots, 0)
  let derived_labels : Map[Int32, String] = Map([])
  let excluded : Set[Int32] = Set([])
  for r in roots {
    derive_labels_visit(arena, r, derived_labels, excluded, 0)
  }
  fn flatten(idx : Int32, parent : String, depth : Int32) -> Unit {
    if depth > MAX_SEMANTIC_DEPTH {
      return
    }
    let node = arena[idx]
    if node.hidden {
      return
    }
    let next = if node.is_boundary || excluded.contains(idx) {
      parent
    } else {
      visit(node, parent, derived_labels.get(idx).unwrap_or(node.label))
      node.key
    }
    for child in node.children {
      flatten(child, next, depth + 1)
    }
  }
  for r in roots {
    flatten(r, "", 0)
  }
}

///|
/// Enumerate currently visible semantic nodes in reading order without mutating
/// playback state, clocks or queued events.
pub fn Player::semantic_nodes(self : Player) -> Array[SemanticNode] {
  let nodes : Array[SemanticNode] = []
  self.visit_semantics((node, parent_key, label) => {
    let b = node.bounds
    let sf = node.state_flags
    nodes.push({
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
  })
  nodes
}
