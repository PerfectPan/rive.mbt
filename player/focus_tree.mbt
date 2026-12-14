///|
const MAX_PENDING_FOCUS_REQUESTS : Int32 = 64

///|
priv struct FocusConditionSpec {
  op : Int32
  mut target_id : Int32
}

///|
priv enum ListenerInvocation {
  InvNone
  InvKey(Bool)
  InvText(String)
  InvFocus(Bool)
}

///|
priv enum PendingFocusKind {
  FocusTarget(Int32)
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
  claimed_node : Int32
}

///|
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
  mut has_bounds : Bool
  mut bounds_min_x : Double
  mut bounds_min_y : Double
  mut bounds_max_x : Double
  mut bounds_max_y : Double
  mut has_pos : Bool
  mut pos_x : Double
  mut pos_y : Double
  captures_input : Bool
}

///|
fn FocusNode::is_structural(self : FocusNode) -> Bool {
  self.fd_id < 0
}

///|
/// Per-player focus tree, primary focus, pending focus requests, and queued
/// focus/blur notifications. Never shared across players.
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
  {
    nodes: [],
    roots: [],
    node_by_target: Map([]),
    virt_row_nodes: Map([]),
    virt_row_by_node: Map([]),
    primary: -1,
    reveal_target: None,
    reveal_forward: true,
    reveal_frames: 0,
    pending: [],
    queued_events: [],
    pending_reveals: [],
    captured_presses: [],
    active_scope: 0,
    is_traversing: false,
    focus_reaffirmed: false,
  }
}

///|
fn read_focus_flag_override(
  f : Frame,
  fd_id : Int32,
  prop_key : Int32,
  fallback : Bool,
) -> Bool {
  match f.pose.get((fd_id, prop_key)) {
    Some(v) => number(Some(v), if fallback { 1.0 } else { 0.0 }) != 0.0
    None =>
      match f.objects[fd_id].props.get(prop_key) {
        Some(v) => number(Some(v), if fallback { 1.0 } else { 0.0 }) != 0.0
        None => fallback
      }
  }
}

///|
fn FocusNode::sync_flags(self : FocusNode, f : Frame) -> Unit {
  if self.fd_id < 0 || self.fd_id >= f.objects.length() {
    return
  }
  let raw_flags = f.num(self.fd_id, 1033, 7.0).to_int()
  self.can_focus = read_focus_flag_override(
    f,
    self.fd_id,
    953,
    (raw_flags & 1) != 0,
  )
  self.can_traverse = read_focus_flag_override(
    f,
    self.fd_id,
    955,
    (raw_flags & 4) != 0,
  )
  self.edge_behavior = f.num(self.fd_id, 956, 0.0).to_int()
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
  let id = self.nodes.length()
  let node : FocusNode = {
    scope_id,
    fd_id,
    target_id,
    parent,
    children: [],
    can_focus: true,
    can_traverse: true,
    edge_behavior: 0,
    tab_index: 0,
    has_focus: false,
    eligible: true,
    has_bounds: false,
    bounds_min_x: 0.0,
    bounds_min_y: 0.0,
    bounds_max_x: 0.0,
    bounds_max_y: 0.0,
    has_pos: false,
    pos_x: 0.0,
    pos_y: 0.0,
    captures_input,
  }
  node.sync_flags(f)
  self.nodes.push(node)
  self.node_by_target[(scope_id, target_id)] = id
  if parent >= 0 {
    self.nodes[parent].children.push(id)
  } else {
    self.roots.push(id)
  }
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
  let id = self.nodes.length()
  let node : FocusNode = {
    scope_id: -1,
    fd_id: -1,
    target_id: -1,
    parent,
    children: [],
    can_focus: false,
    can_traverse: false,
    edge_behavior: 0,
    tab_index: 0,
    has_focus: false,
    eligible: false,
    has_bounds: false,
    bounds_min_x: 0.0,
    bounds_min_y: 0.0,
    bounds_max_x: 0.0,
    bounds_max_y: 0.0,
    has_pos: false,
    pos_x: 0.0,
    pos_y: 0.0,
    captures_input: false,
  }
  self.nodes.push(node)
  if virt_row_index >= 0 {
    let key = (virt_list_scope, virt_list_host_id, virt_item_id)
    self.virt_row_nodes[key] = id
    self.virt_row_by_node[id] = (
      virt_list_scope, virt_list_host_id, virt_row_index, virt_item_id,
    )
  }
  if parent >= 0 {
    self.nodes[parent].children.push(id)
  } else {
    self.roots.push(id)
  }
  id
}

///|
/// Mirrors `buildFocusTreeVisit` in `src/artboard.cpp`: depth-first in container
/// child order, registering at most one direct `FocusData` child per container
/// before visiting its sibling children and nested artboards.
fn build_focus_tree_visit(
  fm : FocusManager,
  scope_id : Int32,
  frame : Frame,
  machines : Array[Machine],
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  comp_id : Int32,
  parent_focus : Int32,
  lists~ : Array[ComponentListState] = [],
  lists_by_id~ : Map[Int32, Int32] = Map([]),
) -> Unit {
  if comp_id < 0 || comp_id >= frame.objects.length() {
    return
  }
  let kind = frame.objects[comp_id].kind
  if kind == 92 || kind == 451 || kind == 452 {
    if nested_by_id.get(comp_id) is Some(idx) {
      let inst = nested[idx]
      let child_machines : Array[Machine] = []
      for anim in inst.animations {
        if anim.runtime is Machine(sm) {
          child_machines.push(sm.machine)
        }
      }
      build_focus_tree_visit(
        fm,
        inst.focus_scope_id,
        inst.frame,
        child_machines,
        inst.nested,
        inst.nested_by_id,
        0,
        parent_focus,
        lists=inst.lists,
        lists_by_id=inst.lists_by_id,
      )
    }
  } else if kind == 559 {
    if lists_by_id.get(comp_id) is Some(lidx) {
      let list_state = lists[lidx]
      if list_state.virtualized {
        let list_scope = fm.add_structural_node(parent_focus, -1, -1, -1, 0UL)
        let total = list_state.items.length()
        for row_idx in 0..<total {
          let row_node = fm.add_structural_node(
            list_scope,
            scope_id,
            comp_id,
            row_idx,
            list_state.items[row_idx].item_id,
          )
          if row_idx < list_state.rows.length() &&
            list_state.rows[row_idx] is Some(row) {
            let inst = row.inst
            let child_machines : Array[Machine] = []
            for anim in inst.animations {
              if anim.runtime is Machine(sm) {
                child_machines.push(sm.machine)
              }
            }
            build_focus_tree_visit(
              fm,
              inst.focus_scope_id,
              inst.frame,
              child_machines,
              inst.nested,
              inst.nested_by_id,
              0,
              row_node,
              lists=inst.lists,
              lists_by_id=inst.lists_by_id,
            )
          }
        }
      } else {
        for row_opt in list_state.rows {
          guard row_opt is Some(row) else { continue }
          let inst = row.inst
          let child_machines : Array[Machine] = []
          for anim in inst.animations {
            if anim.runtime is Machine(sm) {
              child_machines.push(sm.machine)
            }
          }
          build_focus_tree_visit(
            fm,
            inst.focus_scope_id,
            inst.frame,
            child_machines,
            inst.nested,
            inst.nested_by_id,
            0,
            parent_focus,
            lists=inst.lists,
            lists_by_id=inst.lists_by_id,
          )
        }
      }
    }
  }
  let mut direct_fd = -1
  for ch in frame.children[comp_id] {
    if frame.objects[ch].kind == 653 {
      direct_fd = ch
      break
    }
  }
  let recurse_parent = if direct_fd >= 0 {
    let mut captures = false
    for m in machines {
      if machine_has_capture_keyboard(m, comp_id) ||
        machine_has_capture_text(m, comp_id) {
        captures = true
        break
      }
    }
    fm.add_node(parent_focus, scope_id, direct_fd, comp_id, frame, captures)
  } else {
    parent_focus
  }
  for ch in frame.children[comp_id] {
    if frame.objects[ch].kind == 653 {
      continue
    }
    build_focus_tree_visit(
      fm,
      scope_id,
      frame,
      machines,
      nested,
      nested_by_id,
      ch,
      recurse_parent,
      lists~,
      lists_by_id~,
    )
  }
}

///|
/// Rebuild the player's focus tree after dynamic list row additions, removals,
/// or reorders while preserving primary focus, captured key presses, and
/// pending focus requests for surviving `(scope_id, target_id)` nodes.
fn Player::rebuild_focus_tree(self : Player) -> Unit {
  let fm = self.focus
  let old_primary_key : (Int32, Int32)? = if fm.primary >= 0 &&
    fm.primary < fm.nodes.length() {
    let n = fm.nodes[fm.primary]
    Some((n.scope_id, n.target_id))
  } else {
    None
  }
  let old_focused_chain : Array[(Int32, Int32)] = []
  let mut cur = fm.primary
  while cur >= 0 && cur < fm.nodes.length() {
    let n = fm.nodes[cur]
    if n.has_focus && !n.is_structural() {
      old_focused_chain.push((n.scope_id, n.target_id))
    }
    cur = n.parent
  }
  let old_captured : Array[(Int32, Int32, Int32)] = []
  for entry in fm.captured_presses {
    if entry.claimed_node >= 0 && entry.claimed_node < fm.nodes.length() {
      let n = fm.nodes[entry.claimed_node]
      old_captured.push((entry.key, n.scope_id, n.target_id))
    }
  }
  let old_pending : Array[(PendingFocusKind, (Int32, Int32)?)] = []
  for req in fm.pending {
    match req {
      FocusTarget(nid) if nid >= 0 && nid < fm.nodes.length() => {
        let n = fm.nodes[nid]
        old_pending.push((req, Some((n.scope_id, n.target_id))))
      }
      _ => old_pending.push((req, None))
    }
  }

  fm.nodes.clear()
  fm.roots.clear()
  fm.node_by_target.clear()
  fm.virt_row_nodes.clear()
  fm.virt_row_by_node.clear()
  fm.primary = -1
  fm.captured_presses.clear()
  fm.pending.clear()

  let root_machines : Array[Machine] = match self.machine {
    Some(m) => [m]
    None => []
  }
  build_focus_tree_visit(
    fm,
    0,
    self.frame,
    root_machines,
    self.nested,
    self.nested_by_id,
    0,
    -1,
    lists=self.lists,
    lists_by_id=self.lists_by_id,
  )

  for cap in old_captured {
    if fm.node_by_target.get((cap.1, cap.2)) is Some(nid) {
      fm.captured_presses.push({ key: cap.0, claimed_node: nid, })
    }
  }
  for item in old_pending {
    match item {
      (FocusTarget(_), Some(key)) =>
        if fm.node_by_target.get(key) is Some(nid) {
          fm.pending.push(FocusTarget(nid))
        }
      (ClearFocus, _) => fm.pending.push(ClearFocus)
      (Traverse(kind), _) => fm.pending.push(Traverse(kind))
      _ => ()
    }
  }

  let new_focused_set : Set[(Int32, Int32)] = Set([])
  if old_primary_key is Some(pk) {
    if fm.node_by_target.get(pk) is Some(new_nid) {
      fm.primary = new_nid
      let mut anc = new_nid
      while anc >= 0 {
        let n = fm.nodes[anc]
        n.has_focus = true
        new_focused_set.insert((n.scope_id, n.target_id))
        anc = n.parent
      }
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
  if ends_reveal {
    self.reveal_target = None
    self.reveal_frames = 0
  }
  if self.primary >= 0 {
    let old_focus = self.primary
    self.primary = -1
    self.notify_focus_change(old_focus, -1)
  }
}

///|
fn FocusManager::drop_focus_if_target_hidden(self : FocusManager) -> Bool {
  if self.primary < 0 || self.node_eligible_for_focus(self.primary) {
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
fn FocusManager::request_focus(self : FocusManager, node_id : Int32) -> Unit {
  if node_id < 0 || node_id >= self.nodes.length() {
    return
  }
  if node_id == self.primary {
    self.focus_reaffirmed = true
  }
  if self.pending.is_empty() {
    self.set_focus(node_id)
    if self.nodes[node_id].has_focus {
      return
    }
  }
  self.enqueue_pending(FocusTarget(node_id))
}

///|
fn FocusManager::request_clear_focus(self : FocusManager) -> Unit {
  if self.pending.is_empty() {
    self.clear_focus()
    return
  }
  self.enqueue_pending(ClearFocus)
}

///|
fn FocusManager::request_traversal(self : FocusManager, kind : Int32) -> Unit {
  if self.pending.is_empty() {
    let before = self.primary
    if self.apply_traversal(kind) || self.primary != before {
      return
    }
  }
  self.enqueue_pending(Traverse(kind))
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
    let applied = match req {
      FocusTarget(nid) =>
        if nid < 0 || nid >= self.nodes.length() {
          true
        } else {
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
    if !applied && keep_unapplied {
      self.enqueue_pending(req)
    }
  }
  self.primary != before
}

///|
fn sync_focus_artboard(
  fm : FocusManager,
  scope_id : Int32,
  frame : Frame,
  media : Media,
  scrolls : Array[ScrollState],
  scroll_bars : Array[ScrollBarState],
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  parent_transform : Matrix,
  parent_alpha : Double,
  parent_eligible : Bool,
  is_root : Bool,
  origin_override : (Double, Double)?,
  size_override? : (Double, Double),
  text_inputs~ : Map[Int32, TextInputState] = Map([]),
  lists~ : Array[ComponentListState] = [],
  lists_by_id~ : Map[Int32, Int32] = Map([]),
  parent_is_ltr~ : Bool = true,
  layout_anim~ : LayoutAnimState? = None,
) -> Unit {
  let board_alpha = parent_alpha * frame.num(0, 18, 1.0).clamp(min=0.0, max=1.0)
  let collapsed = frame.compute_collapsed()
  let (w, h) = resolve_artboard_own_size(
    frame,
    is_root,
    size_override,
    nested,
    nested_by_id,
    collapsed,
    empty_media(),
    lists,
    lists_by_id,
    parent_is_ltr,
  )
  let (ox, oy) = match origin_override {
    Some(pair) => pair
    None => (frame.num(0, 11, 0.0), frame.num(0, 12, 0.0))
  }
  let bg_transform = if is_root {
    parent_transform
  } else {
    parent_transform.concat({ ..identity(), x: -ox * w, y: -oy * h, })
  }
  let content_transform = if is_root {
    parent_transform.concat({ ..identity(), x: ox * w, y: oy * h, })
  } else {
    parent_transform
  }
  let layout = frame.solve_layout(
    w,
    h,
    nested,
    nested_by_id,
    collapsed~,
    media~,
    scroll=scrolls,
    scroll_bars~,
    lists~,
    lists_by_id~,
    parent_is_ltr~,
    anim=layout_anim,
  )
  let overrides = frame.solve_constraints(worlds=layout.transforms, collapsed~)
  frame.solve_list_constraints(layout, overrides, collapsed, lists)
  for tid, st in text_inputs {
    if tid >= 0 &&
      tid < frame.objects.length() &&
      frame.objects[tid].kind == 569 {
      st.wrap_width = frame.text_input_wrap_width(tid, layout)
    }
  }

  for node in fm.nodes {
    if node.is_structural() || node.scope_id != scope_id {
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
      !is_collapsed(collapsed, tid) &&
      !layout.hidden.contains(tid) &&
      !is_layout_display_none_in_chain(frame, tid) &&
      !frame.is_hidden_in_chain(tid)

    let target_kind = frame.objects[tid].kind
    if target_kind == 409 || target_kind == 1 || target_kind == 569 {
      let (bw, bh, box_m) = if target_kind == 409 {
        let (lw, lh) = match layout.boxes.get(tid) {
          Some((_, _, bw, bh)) => (bw, bh)
          None => (frame.num(tid, 7, 0.0), frame.num(tid, 8, 0.0))
        }
        (lw, lh, world_m)
      } else if target_kind == 569 {
        let (tw, th) = frame.text_input_box(tid, layout)
        (tw, th, world_m)
      } else {
        (w, h, bg_transform)
      }
      let p0 = box_m.apply(pt(0.0, 0.0))
      let p1 = box_m.apply(pt(bw, 0.0))
      let p2 = box_m.apply(pt(0.0, bh))
      let p3 = box_m.apply(pt(bw, bh))
      let min_x = p0.x.min(p1.x).min(p2.x).min(p3.x)
      let min_y = p0.y.min(p1.y).min(p2.y).min(p3.y)
      let max_x = p0.x.max(p1.x).max(p2.x).max(p3.x)
      let max_y = p0.y.max(p1.y).max(p2.y).max(p3.y)
      if min_x.is_finite() &&
        min_y.is_finite() &&
        max_x.is_finite() &&
        max_y.is_finite() {
        node.has_bounds = true
        node.bounds_min_x = min_x
        node.bounds_min_y = min_y
        node.bounds_max_x = max_x
        node.bounds_max_y = max_y
        node.has_pos = true
        node.pos_x = (min_x + max_x) * 0.5
        node.pos_y = (min_y + max_y) * 0.5
      } else {
        node.has_bounds = false
        node.has_pos = false
      }
    } else {
      node.has_bounds = false
      if world_m.x.is_finite() && world_m.y.is_finite() {
        node.has_pos = true
        node.pos_x = world_m.x
        node.pos_y = world_m.y
      } else {
        node.has_pos = false
      }
    }
  }

  for inst in nested {
    let hid = inst.spec.id
    let (nested_world, nested_alpha) = frame.world_with(
      hid, content_transform, overrides,
    )
    let combined_alpha = board_alpha * nested_alpha
    let child_eligible = parent_eligible &&
      combined_alpha > 0.0 &&
      !is_collapsed(collapsed, hid) &&
      !layout.hidden.contains(hid) &&
      !is_layout_display_none_in_chain(frame, hid) &&
      !frame.is_hidden_in_chain(hid) &&
      frame.num(hid, 895, 0.0) == 0.0
    let (child_transform, child_origin, child_size) = resolve_nested_host_transform(
      frame, hid, inst, nested_world, layout,
    )
    sync_focus_artboard(
      fm,
      inst.focus_scope_id,
      inst.frame,
      inst.board.media,
      inst.scrolls,
      inst.scroll_bars,
      inst.nested,
      inst.nested_by_id,
      child_transform,
      combined_alpha,
      child_eligible,
      false,
      child_origin,
      size_override?=child_size,
      text_inputs=inst.text_inputs,
      lists=inst.lists,
      lists_by_id=inst.lists_by_id,
      layout_anim=inst.active_layout_anim(),
    )
  }
  for list_state in lists {
    let hid = list_state.spec.id
    let (list_world, list_alpha) = frame.world_with(
      hid, content_transform, overrides,
    )
    let combined_alpha = board_alpha * list_alpha
    let child_eligible = parent_eligible &&
      combined_alpha > 0.0 &&
      !is_collapsed(collapsed, hid) &&
      !layout.hidden.contains(hid) &&
      !is_layout_display_none_in_chain(frame, hid) &&
      !frame.is_hidden_in_chain(hid)
    for row_idx, row_opt in list_state.rows {
      guard row_opt is Some(row) else { continue }
      let inst = row.inst
      let row_eligible = child_eligible &&
        !layout.list_row_hidden.contains((hid, row_idx))
      let (child_transform, child_size, row_ltr) = resolve_list_row_transform(
        hid, row_idx, inst, list_world, layout,
      )
      sync_focus_artboard(
        fm,
        inst.focus_scope_id,
        inst.frame,
        inst.board.media,
        inst.scrolls,
        inst.scroll_bars,
        inst.nested,
        inst.nested_by_id,
        child_transform,
        combined_alpha,
        row_eligible,
        false,
        None,
        size_override?=child_size,
        text_inputs=inst.text_inputs,
        lists=inst.lists,
        lists_by_id=inst.lists_by_id,
        parent_is_ltr=row_ltr,
        layout_anim=inst.active_layout_anim(),
      )
    }
  }
}

///|
fn Player::sync_focus_state(self : Player) -> Unit {
  if self.focus.nodes.is_empty() && self.text_inputs.is_empty() {
    return
  }
  sync_focus_artboard(
    self.focus,
    0,
    self.frame,
    self.board.media,
    self.scrolls,
    self.scroll_bars,
    self.nested,
    self.nested_by_id,
    identity(),
    1.0,
    true,
    true,
    None,
    text_inputs=self.text_inputs,
    lists=self.lists,
    lists_by_id=self.lists_by_id,
    layout_anim=self.active_layout_anim(),
  )
}
