///|
const MAX_PENDING_FOCUS_REQUESTS : Int32 = 64

///|
priv struct FocusConditionSpec {
  op : Int32
  mut target_id : Int32
}

///|
/// A queued request or captured key can outlive the current focus tree.
/// Only a mounted scope and its component id survive a row reorder.
priv enum PendingFocusKind {
  FocusTarget((Int32, Int32))
  ClearFocus
  Traverse(Int32)
}

///|
priv struct FocusEventItem {
  scope_id : Int32
  target_id : Int32
  is_focus : Bool
  by_traversal : Bool
}

///|
priv struct CapturedKeyPress {
  key : Int32
  target : (Int32, Int32)
}

///|
priv enum FocusLocation {
  FocusBox(SemanticBounds)
  FocusPoint(Point)
}

///|
fn FocusLocation::center(self : FocusLocation) -> Point {
  match self {
    FocusBox(b) => pt((b.min_x + b.max_x) * 0.5, (b.min_y + b.max_y) * 0.5)
    FocusPoint(p) => p
  }
}

///|
#derive(Default)
priv struct FocusNode {
  scope_id : Int32
  fd_id : Int32
  target_id : Int32
  parent : Int32
  children : Array[Int32]
  mut can_focus : Bool
  mut can_traverse : Bool
  mut edge_behavior : Int32
  tab_index : Int32
  mut has_focus : Bool
  mut eligible : Bool
  mut location : FocusLocation?
  captures_input : Bool
}

///|
fn FocusNode::is_structural(self : FocusNode) -> Bool {
  self.fd_id < 0
}

///|
/// Per-player focus tree, primary focus, pending focus requests, and queued
/// focus/blur notifications. Never shared across players.
#derive(Default)
priv struct FocusManager {
  nodes : Array[FocusNode]
  roots : Array[Int32]
  node_by_target : Map[(Int32, Int32), Int32]
  virt_row_nodes : Map[(Int32, Int32, UInt64), Int32]
  virt_row_by_node : Map[Int32, (Int32, Int32, Int32, UInt64)]
  mut primary : Int32
  mut reveal_target : (Int32, Int32, UInt64)?
  mut reveal_forward : Bool
  mut reveal_frames : Int32
  pending : Array[PendingFocusKind]
  queued_events : Array[FocusEventItem]
  pending_reveals : Array[(Int32, Int32)]
  captured_presses : Array[CapturedKeyPress]
  mut active_scope : Int32
  mut is_traversing : Bool
  mut focus_reaffirmed : Bool
}

///|
fn FocusManager::new() -> FocusManager {
  { ..(Default::default() : FocusManager), primary: -1, reveal_forward: true, }
}

///|
fn FocusNode::sync_flags(self : FocusNode, f : Frame) -> Unit {
  guard self.fd_id >= 0 && self.fd_id < f.objects.length() else { return }
  let raw_flags = f.num(self.fd_id, 1033, 7.0).to_int()
  fn flag(key : Int32, bit : Int32) -> Bool {
    let fallback = if (raw_flags & bit) != 0 { 1.0 } else { 0.0 }
    f.num(self.fd_id, key, fallback) != 0.0
  }
  self.can_focus = flag(953, 1)
  self.can_traverse = flag(955, 4)
  self.edge_behavior = f.num(self.fd_id, 956, 0.0).to_int()
}

///|
fn FocusNode::new(
  parent : Int32,
  scope_id : Int32,
  fd_id : Int32,
  target_id : Int32,
  captures_input : Bool,
) -> FocusNode {
  {
    ..(Default::default() : FocusNode),
    scope_id,
    fd_id,
    target_id,
    parent,
    can_focus: true,
    can_traverse: true,
    eligible: true,
    captures_input,
  }
}

///|
fn FocusManager::append_node(self : FocusManager, node : FocusNode) -> Int32 {
  let id = self.nodes.length()
  let parent = node.parent
  self.nodes.push(node)
  if parent >= 0 {
    self.nodes[parent].children.push(id)
  } else {
    self.roots.push(id)
  }
  id
}

///|
fn FocusManager::add_node(
  self : FocusManager,
  parent : Int32,
  scope_id : Int32,
  fd_id : Int32,
  target_id : Int32,
  f : Frame,
  captures_input : Bool,
) -> Int32 {
  let node = FocusNode::new(parent, scope_id, fd_id, target_id, captures_input)
  node.sync_flags(f)
  let id = self.append_node(node)
  self.node_by_target[(scope_id, target_id)] = id
  id
}

///|
/// Add a structural scope or virtualized list-row placeholder node to the focus
/// tree (matching `ArtboardComponentList::listScopeFocusNode` / `m_listRowFocusNodes`).
fn FocusManager::add_structural_node(
  self : FocusManager,
  parent : Int32,
  virt_list_scope : Int32,
  virt_list_host_id : Int32,
  virt_row_index : Int32,
  virt_item_id : UInt64,
) -> Int32 {
  let node = FocusNode::new(parent, -1, -1, -1, false)
  node.can_focus = false
  node.can_traverse = false
  node.eligible = false
  let id = self.append_node(node)
  if virt_row_index >= 0 {
    let key = (virt_list_scope, virt_list_host_id, virt_item_id)
    self.virt_row_nodes[key] = id
    self.virt_row_by_node[id] = (
      virt_list_scope, virt_list_host_id, virt_row_index, virt_item_id,
    )
  }
  id
}

///|
/// Mirrors `buildFocusTreeVisit` in `src/artboard.cpp`: depth-first in container
/// child order, registering at most one direct `FocusData` child per container
/// before visiting its sibling children and nested artboards.
fn Scene::build_focus_tree(
  self : Scene,
  fm : FocusManager,
  comp_id : Int32,
  parent_focus : Int32,
) -> Unit {
  let {
    frame,
    nested,
    nested_by_id,
    lists,
    lists_by_id,
    machines,
    scope_id,
    ..
  } = self
  guard frame.objects.get(comp_id) is Some(obj) else { return }
  let kind = obj.kind
  if is_nested_host_kind(kind) {
    if nested_by_id.get(comp_id) is Some(idx) {
      nested[idx].scene.build_focus_tree(fm, 0, parent_focus)
    }
  } else if kind == 559 {
    if lists_by_id.get(comp_id) is Some(lidx) {
      let list_state = lists[lidx]
      if list_state.virtualized {
        let list_scope = fm.add_structural_node(parent_focus, -1, -1, -1, 0UL)
        for row_idx in 0..<list_state.items.length() {
          let row_node = fm.add_structural_node(
            list_scope,
            scope_id,
            comp_id,
            row_idx,
            list_state.items[row_idx].item_id,
          )
          if list_state.rows.get(row_idx) is Some(Some(row)) {
            row.inst.scene.build_focus_tree(fm, 0, row_node)
          }
        }
      } else {
        for row_opt in list_state.rows {
          guard row_opt is Some(row) else { continue }
          row.inst.scene.build_focus_tree(fm, 0, parent_focus)
        }
      }
    }
  }
  let recurse_parent = match
    frame.children[comp_id].search_by(ch => frame.objects[ch].kind == 653) {
    Some(fd) => {
      let captures = machines.any(m => {
        machine_has_capture_keyboard(m.machine, comp_id) ||
        machine_has_capture_text(m.machine, comp_id)
      })
      fm.add_node(
        parent_focus,
        scope_id,
        frame.children[comp_id][fd],
        comp_id,
        frame,
        captures,
      )
    }
    None => parent_focus
  }
  for ch in frame.children[comp_id] {
    if frame.objects[ch].kind == 653 {
      continue
    }
    self.build_focus_tree(fm, ch, recurse_parent)
  }
}

///|
/// Rebuild the player's focus tree after dynamic list row additions, removals,
/// or reorders while preserving primary focus, captured key presses, and
/// pending focus requests for surviving `(scope_id, target_id)` nodes.
fn Player::rebuild_focus_tree(self : Player) -> Unit {
  let fm = self.focus
  let old_primary_key = fm.nodes
    .get(fm.primary)
    .map(n => (n.scope_id, n.target_id))
  let old_focused_chain : Array[(Int32, Int32)] = []
  let mut cur = fm.primary
  while cur >= 0 && cur < fm.nodes.length() {
    let n = fm.nodes[cur]
    if n.has_focus && !n.is_structural() {
      old_focused_chain.push((n.scope_id, n.target_id))
    }
    cur = n.parent
  }
  fm.nodes.clear()
  fm.roots.clear()
  fm.node_by_target.clear()
  fm.virt_row_nodes.clear()
  fm.virt_row_by_node.clear()
  fm.primary = -1
  self.scene.build_focus_tree(fm, 0, -1)
  fm.captured_presses.retain(press => fm.node_by_target.contains(press.target))
  fm.pending.retain(req => {
    match req {
      FocusTarget(target) => fm.node_by_target.contains(target)
      ClearFocus | Traverse(_) => true
    }
  })

  let new_focused_set : Set[(Int32, Int32)] = Set([])
  if old_primary_key is Some(pk) && fm.node_by_target.get(pk) is Some(id) {
    fm.primary = id
    let mut ancestor = id
    while ancestor >= 0 {
      let node = fm.nodes[ancestor]
      node.has_focus = true
      new_focused_set.insert((node.scope_id, node.target_id))
      ancestor = node.parent
    }
  }
  // Blur any previously focused node that survived in the tree but is no longer
  // on the primary focus chain (e.g. a focused list row was removed).
  for old_key in old_focused_chain {
    if !new_focused_set.contains(old_key) && fm.node_by_target.contains(old_key) {
      fm.queued_events.push({
        scope_id: old_key.0,
        target_id: old_key.1,
        is_focus: false,
        by_traversal: false,
      })
    }
  }
}

///|
fn FocusManager::node_eligible_for_focus(
  self : FocusManager,
  node_id : Int32,
) -> Bool {
  guard self.nodes.get(node_id) is Some(n) else { return false }
  n.can_focus && n.eligible
}

///|
fn FocusManager::is_focus_stop(self : FocusManager, node_id : Int32) -> Bool {
  guard self.nodes.get(node_id) is Some(n) else { return false }
  n.can_traverse && n.can_focus && n.eligible
}

///|
fn FocusManager::has_focus_at(
  self : FocusManager,
  scope_id : Int32,
  target_id : Int32,
) -> Bool {
  match self.node_by_target.get((scope_id, target_id)) {
    Some(nid) => self.nodes[nid].has_focus
    None => false
  }
}

///|
fn FocusManager::has_focus_nodes(self : FocusManager) -> Bool {
  !self.node_by_target.is_empty()
}

///|
fn FocusManager::notify_focus_change(
  self : FocusManager,
  old_focus : Int32,
  new_focus : Int32,
) -> Unit {
  let mut common_ancestor = -1
  if old_focus >= 0 && new_focus >= 0 {
    let old_ancestors : Set[Int32] = Set([])
    let mut cur = old_focus
    while cur >= 0 {
      old_ancestors.insert(cur)
      cur = self.nodes[cur].parent
    }
    let mut scan = new_focus
    while scan >= 0 {
      if old_ancestors.contains(scan) {
        common_ancestor = scan
        break
      }
      scan = self.nodes[scan].parent
    }
  }
  let mut cur = old_focus
  while cur >= 0 && cur != common_ancestor && self.nodes[cur].has_focus {
    let n = self.nodes[cur]
    n.has_focus = false
    if !n.is_structural() {
      self.queued_events.push({
        scope_id: n.scope_id,
        target_id: n.target_id,
        is_focus: false,
        by_traversal: false,
      })
    }
    cur = n.parent
  }
  cur = new_focus
  while cur >= 0 && cur != common_ancestor && !self.nodes[cur].has_focus {
    let n = self.nodes[cur]
    n.has_focus = true
    if !n.is_structural() {
      self.pending_reveals.push((n.scope_id, n.target_id))
      self.queued_events.push({
        scope_id: n.scope_id,
        target_id: n.target_id,
        is_focus: true,
        by_traversal: self.is_traversing,
      })
    }
    cur = n.parent
  }
}

///|
fn FocusManager::set_focus(
  self : FocusManager,
  node_id : Int32,
  ends_reveal~ : Bool = true,
) -> Unit {
  if node_id >= 0 && !self.node_eligible_for_focus(node_id) {
    return
  }
  if ends_reveal {
    self.reveal_target = None
    self.reveal_frames = 0
  }
  if node_id == self.primary {
    return
  }
  let old_focus = self.primary
  self.primary = if node_id >= 0 { node_id } else { -1 }
  self.notify_focus_change(old_focus, self.primary)
}

///|
fn FocusManager::clear_focus(
  self : FocusManager,
  ends_reveal~ : Bool = true,
) -> Unit {
  self.set_focus(-1, ends_reveal~)
}

///|
fn FocusManager::drop_focus_if_target_hidden(self : FocusManager) -> Bool {
  guard self.primary >= 0 && !self.node_eligible_for_focus(self.primary) else {
    return false
  }
  let mut anc = self.nodes[self.primary].parent
  while anc >= 0 {
    let mut stop = self.first_stop_among(
      self.sorted_by_tab_index(self.nodes[anc].children),
    )
    if stop < 0 && self.is_focus_stop(anc) {
      stop = anc
    }
    if stop >= 0 {
      self.set_focus(stop, ends_reveal=false)
      return true
    }
    anc = self.nodes[anc].parent
  }
  self.clear_focus(ends_reveal=false)
  true
}

///|
fn FocusManager::enqueue_pending(
  self : FocusManager,
  req : PendingFocusKind,
) -> Unit {
  if self.pending.length() >= MAX_PENDING_FOCUS_REQUESTS {
    ignore(self.pending.remove(0))
  }
  self.pending.push(req)
}

///|
fn FocusManager::apply_pending(
  self : FocusManager,
  req : PendingFocusKind,
) -> Bool {
  match req {
    FocusTarget(target) => {
      guard self.node_by_target.get(target) is Some(nid) else { return true }
      self.set_focus(nid)
      self.nodes[nid].has_focus
    }
    ClearFocus => {
      self.clear_focus()
      true
    }
    Traverse(kind) => {
      let prev = self.primary
      self.apply_traversal(kind) || self.primary != prev
    }
  }
}

///|
fn FocusManager::request_pending(
  self : FocusManager,
  req : PendingFocusKind,
) -> Unit {
  if self.pending.is_empty() && self.apply_pending(req) {
    return
  }
  self.enqueue_pending(req)
}

///|
fn FocusManager::request_focus(self : FocusManager, node_id : Int32) -> Unit {
  guard self.nodes.get(node_id) is Some(node) else { return }
  if node_id == self.primary {
    self.focus_reaffirmed = true
  }
  self.request_pending(FocusTarget((node.scope_id, node.target_id)))
}

///|
fn FocusManager::drain_pending(
  self : FocusManager,
  keep_unapplied : Bool,
) -> Bool {
  if self.pending.is_empty() {
    return false
  }
  let before = self.primary
  let batch = self.pending.copy()
  self.pending.clear()
  for req in batch {
    if !self.apply_pending(req) && keep_unapplied {
      self.enqueue_pending(req)
    }
  }
  self.primary != before
}

///|
fn ArtboardSetup::focus_location(
  self : ArtboardSetup,
  id : Int32,
  world : Matrix,
) -> FocusLocation? {
  let ((w, h), transform) = match self.frame.objects[id].kind {
    1 => ((self.w, self.h), self.bg_transform)
    409 => (self.frame.layout_size(id, self.layout), world)
    569 => (self.frame.text_input_box(id, self.layout), world)
    _ =>
      return if world.x.is_finite() && world.y.is_finite() {
        Some(FocusPoint(pt(world.x, world.y)))
      } else {
        None
      }
  }
  let b = transform.focus_rect(0.0, 0.0, w, h)
  if b.valid {
    Some(FocusBox(b))
  } else {
    None
  }
}

///|
fn Scene::sync_focus(
  self : Scene,
  fm : FocusManager,
  place : Placement,
  parent_alpha : Double,
  parent_eligible : Bool,
) -> Unit {
  let { nested, lists, text_inputs, .. } = self
  let board_alpha = parent_alpha *
    self.frame.num(0, 18, 1.0).clamp(min=0.0, max=1.0)
  // Why: focus estimates the host size without media, then lays out its contents with media.
  let setup = self.setup(place, size_media=Default::default())
  let { frame, layout, overrides, collapsed, content_transform, .. } = setup
  for tid, st in text_inputs {
    if frame.objects.get(tid) is Some({ kind: 569, .. }) {
      st.wrap_width = frame.text_input_wrap_width(tid, layout)
    }
  }

  for node in fm.nodes {
    if node.is_structural() || node.scope_id != self.scope_id {
      continue
    }
    node.sync_flags(frame)
    let tid = node.target_id
    let (world_m, target_alpha) = frame.world_with(
      tid, content_transform, overrides,
    )
    let combined_alpha = board_alpha * target_alpha
    node.eligible = parent_eligible &&
      combined_alpha > 0.0 &&
      !is_collapsed(collapsed, node.fd_id) &&
      !setup.hidden_for_focus(tid)

    node.location = setup.focus_location(tid, world_m)
  }

  for inst in nested {
    let hid = inst.spec.id
    let (nested_world, nested_alpha) = frame.world_with(
      hid, content_transform, overrides,
    )
    let combined_alpha = board_alpha * nested_alpha
    let child_eligible = parent_eligible &&
      combined_alpha > 0.0 &&
      !setup.hidden_for_focus(hid) &&
      frame.num(hid, 895, 0.0) == 0.0
    let child = resolve_nested_host_transform(
      frame, hid, inst, nested_world, layout,
    )
    inst.scene.sync_focus(fm, child, combined_alpha, child_eligible)
  }
  for list_state in lists {
    let hid = list_state.spec.id
    let (list_world, list_alpha) = frame.world_with(
      hid, content_transform, overrides,
    )
    let combined_alpha = board_alpha * list_alpha
    let child_eligible = parent_eligible &&
      combined_alpha > 0.0 &&
      !setup.hidden_for_focus(hid)
    for row_idx, row_opt in list_state.rows {
      guard row_opt is Some(row) else { continue }
      let inst = row.inst
      let row_eligible = child_eligible &&
        !layout.list_row_hidden.contains((hid, row_idx))
      let child = resolve_list_row_transform(
        hid, row_idx, inst, list_world, layout,
      )
      inst.scene.sync_focus(fm, child, combined_alpha, row_eligible)
    }
  }
}

///|
fn Player::sync_focus_state(self : Player) -> Unit {
  guard !self.focus.nodes.is_empty() || !self.scene.text_inputs.is_empty() else {
    return
  }
  self.scene.sync_focus(self.focus, Placement::root(), 1.0, true)
}
