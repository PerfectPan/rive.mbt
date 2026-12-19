///|
fn FocusManager::sorted_by_tab_index(
  self : FocusManager,
  ids : Array[Int32],
) -> Array[Int32] {
  let out = ids.copy()
  // Insertion sort is stable so equal tab_index preserves scene hierarchy order.
  for i in 1..<out.length() {
    let key = out[i]
    let key_tab = self.nodes[key].tab_index
    let mut j = i - 1
    while j >= 0 && self.nodes[out[j]].tab_index > key_tab {
      out[j + 1] = out[j]
      j -= 1
    }
    out[j + 1] = key
  }
  out
}

///|
fn FocusManager::first_stop_in_subtree(
  self : FocusManager,
  node_id : Int32,
) -> Int32 {
  if node_id < 0 || node_id >= self.nodes.length() {
    return -1
  }
  if self.is_focus_stop(node_id) {
    return node_id
  }
  for child in self.sorted_by_tab_index(self.nodes[node_id].children) {
    let stop = self.first_stop_in_subtree(child)
    if stop >= 0 {
      return stop
    }
  }
  -1
}

///|
fn FocusManager::last_stop_in_subtree(
  self : FocusManager,
  node_id : Int32,
) -> Int32 {
  if node_id < 0 || node_id >= self.nodes.length() {
    return -1
  }
  let children = self.sorted_by_tab_index(self.nodes[node_id].children)
  for i = children.length() - 1; i >= 0; i = i - 1 {
    let stop = self.last_stop_in_subtree(children[i])
    if stop >= 0 {
      return stop
    }
  }
  if self.is_focus_stop(node_id) {
    return node_id
  }
  -1
}

///|
fn FocusManager::first_stop_among(
  self : FocusManager,
  siblings : Array[Int32],
) -> Int32 {
  for s in siblings {
    let stop = self.first_stop_in_subtree(s)
    if stop >= 0 {
      return stop
    }
  }
  -1
}

///|
fn FocusManager::last_stop_among(
  self : FocusManager,
  siblings : Array[Int32],
) -> Int32 {
  for i = siblings.length() - 1; i >= 0; i = i - 1 {
    let stop = self.last_stop_in_subtree(siblings[i])
    if stop >= 0 {
      return stop
    }
  }
  -1
}

///|
fn FocusManager::siblings_of(
  self : FocusManager,
  node_id : Int32,
) -> Array[Int32] {
  let parent = if node_id >= 0 { self.nodes[node_id].parent } else { -1 }
  let raw = if parent >= 0 { self.nodes[parent].children } else { self.roots }
  self.sorted_by_tab_index(raw)
}

///|
/// Mirrors `FocusManager::nextFocusStop`: pre-order forward and exact reverse
/// pre-order backward, honoring `edgeBehavior` (parentScope/closedLoop/stop)
/// only on scopes (nodes with children).
fn FocusManager::next_focus_stop(
  self : FocusManager,
  current : Int32,
  forward : Bool,
) -> Int32 {
  if current < 0 || current >= self.nodes.length() {
    let roots = self.sorted_by_tab_index(self.roots)
    return if forward {
      self.first_stop_among(roots)
    } else {
      self.last_stop_among(roots)
    }
  }
  if forward {
    for child in self.sorted_by_tab_index(self.nodes[current].children) {
      let stop = self.first_stop_in_subtree(child)
      if stop >= 0 {
        return stop
      }
    }
  }
  let mut node = current
  while node >= 0 {
    let n = self.nodes[node]
    if !n.children.is_empty() {
      if n.edge_behavior == 1 {
        return if forward {
          self.first_stop_in_subtree(node)
        } else {
          self.last_stop_in_subtree(node)
        }
      } else if n.edge_behavior == 2 {
        return current
      }
    }
    let siblings = self.siblings_of(node)
    let mut idx = siblings.length()
    for i, s in siblings {
      if s == node {
        idx = i
        break
      }
    }
    if forward {
      for i in (idx + 1)..<siblings.length() {
        let stop = self.first_stop_in_subtree(siblings[i])
        if stop >= 0 {
          return stop
        }
      }
    } else {
      for i = idx - 1; i >= 0; i = i - 1 {
        let stop = self.last_stop_in_subtree(siblings[i])
        if stop >= 0 {
          return stop
        }
      }
    }
    if n.parent < 0 {
      return -1
    }
    if !forward && self.is_focus_stop(n.parent) {
      return n.parent
    }
    node = n.parent
  }
  -1
}

///|
fn FocusManager::find_next_focusable(
  self : FocusManager,
  forward : Bool,
) -> Bool {
  ignore(self.drop_focus_if_target_hidden())
  let cur = self.primary
  let next = self.next_focus_stop(cur, forward)
  if next == cur {
    return false
  }
  if next < 0 {
    self.clear_focus()
    return false
  }
  let prev_trav = self.is_traversing
  self.is_traversing = true
  self.set_focus(next)
  self.is_traversing = prev_trav
  true
}

///|
fn FocusManager::focus_next(self : FocusManager) -> Bool {
  self.find_next_focusable(true)
}

///|
fn FocusManager::focus_previous(self : FocusManager) -> Bool {
  self.find_next_focusable(false)
}

///|
fn FocusManager::collect_stops_rec(
  self : FocusManager,
  ids : Array[Int32],
  out : Array[Int32],
) -> Unit {
  for id in ids {
    if self.is_focus_stop(id) {
      out.push(id)
    }
    self.collect_stops_rec(self.nodes[id].children, out)
  }
}

///|
fn calc_overlap(
  a_min : Double,
  a_max : Double,
  b_min : Double,
  b_max : Double,
) -> Double {
  let lo = a_min.max(b_min)
  let hi = a_max.min(b_max)
  (hi - lo).max(0.0)
}

///|
/// Mirrors CSS Spatial Navigation scoring in `FocusManager::scoreCandidateBounds`.
/// `dir`: 0 = left, 1 = right, 2 = up, 3 = down.
fn score_candidate_bounds(
  cur : FocusNode,
  cand : FocusNode,
  dir : Int32,
) -> Double? {
  let horiz_w = 30.0
  let vert_w = 2.0
  match dir {
    0 => {
      let disp = cur.bounds_min_x - cand.bounds_max_x
      if disp < 0.0 {
        return None
      }
      let ortho = (cand.bounds_min_y - cur.bounds_max_y)
        .max(cur.bounds_min_y - cand.bounds_max_y)
        .max(0.0)
      let overlap = calc_overlap(
        cur.bounds_min_y,
        cur.bounds_max_y,
        cand.bounds_min_y,
        cand.bounds_max_y,
      )
      Some(disp + horiz_w * ortho - overlap.sqrt())
    }
    1 => {
      let disp = cand.bounds_min_x - cur.bounds_max_x
      if disp < 0.0 {
        return None
      }
      let ortho = (cand.bounds_min_y - cur.bounds_max_y)
        .max(cur.bounds_min_y - cand.bounds_max_y)
        .max(0.0)
      let overlap = calc_overlap(
        cur.bounds_min_y,
        cur.bounds_max_y,
        cand.bounds_min_y,
        cand.bounds_max_y,
      )
      Some(disp + horiz_w * ortho - overlap.sqrt())
    }
    2 => {
      let disp = cur.bounds_min_y - cand.bounds_max_y
      if disp < 0.0 {
        return None
      }
      let ortho = (cand.bounds_min_x - cur.bounds_max_x)
        .max(cur.bounds_min_x - cand.bounds_max_x)
        .max(0.0)
      let overlap = calc_overlap(
        cur.bounds_min_x,
        cur.bounds_max_x,
        cand.bounds_min_x,
        cand.bounds_max_x,
      )
      Some(disp + vert_w * ortho - overlap.sqrt())
    }
    _ => {
      let disp = cand.bounds_min_y - cur.bounds_max_y
      if disp < 0.0 {
        return None
      }
      let ortho = (cand.bounds_min_x - cur.bounds_max_x)
        .max(cur.bounds_min_x - cand.bounds_max_x)
        .max(0.0)
      let overlap = calc_overlap(
        cur.bounds_min_x,
        cur.bounds_max_x,
        cand.bounds_min_x,
        cand.bounds_max_x,
      )
      Some(disp + vert_w * ortho - overlap.sqrt())
    }
  }
}

///|
fn score_candidate_point(
  cx : Double,
  cy : Double,
  tx : Double,
  ty : Double,
  dir : Int32,
) -> Double? {
  let dx = tx - cx
  let dy = ty - cy
  let (primary, ortho, weight) = match dir {
    0 => (-dx, dy.abs(), 30.0)
    1 => (dx, dy.abs(), 30.0)
    2 => (-dy, dx.abs(), 2.0)
    _ => (dy, dx.abs(), 2.0)
  }
  if primary <= 0.0 {
    return None
  }
  Some(primary + weight * ortho)
}

///|
/// Spatial directional focus navigation: `dir` = 0 left, 1 right, 2 up, 3 down.
fn FocusManager::focus_direction(self : FocusManager, dir : Int32) -> Bool {
  ignore(self.drop_focus_if_target_hidden())
  if self.primary < 0 {
    return false
  }
  let cur = self.nodes[self.primary]
  if !cur.has_bounds && !cur.has_pos {
    return false
  }
  let candidates : Array[Int32] = []
  self.collect_stops_rec(self.roots, candidates)
  let mut best = -1
  let mut best_score = 1.0e308
  let cur_x = if cur.has_bounds {
    (cur.bounds_min_x + cur.bounds_max_x) * 0.5
  } else {
    cur.pos_x
  }
  let cur_y = if cur.has_bounds {
    (cur.bounds_min_y + cur.bounds_max_y) * 0.5
  } else {
    cur.pos_y
  }
  for cid in candidates {
    if cid == self.primary {
      continue
    }
    let cand = self.nodes[cid]
    let score = if cur.has_bounds && cand.has_bounds {
      score_candidate_bounds(cur, cand, dir)
    } else if cand.has_bounds || cand.has_pos {
      let tx = if cand.has_bounds {
        (cand.bounds_min_x + cand.bounds_max_x) * 0.5
      } else {
        cand.pos_x
      }
      let ty = if cand.has_bounds {
        (cand.bounds_min_y + cand.bounds_max_y) * 0.5
      } else {
        cand.pos_y
      }
      score_candidate_point(cur_x, cur_y, tx, ty, dir)
    } else {
      None
    }
    if score is Some(s) && s < best_score {
      best_score = s
      best = cid
    }
  }
  if best >= 0 {
    let prev_trav = self.is_traversing
    self.is_traversing = true
    self.set_focus(best)
    self.is_traversing = prev_trav
    true
  } else {
    false
  }
}

///|
/// Applies `FocusActionTraversal::traversalKind`:
/// 0 = next, 1 = previous, 2 = up, 3 = down, 4 = left, 5 = right (unknown -> next).
fn FocusManager::apply_traversal(self : FocusManager, kind : Int32) -> Bool {
  match kind {
    1 => self.focus_previous()
    2 => self.focus_direction(2)
    3 => self.focus_direction(3)
    4 => self.focus_direction(0)
    5 => self.focus_direction(1)
    _ => self.focus_next()
  }
}

///|
fn FocusManager::first_stop_in_subtree_latent(
  self : FocusManager,
  node_id : Int32,
  is_latent : (Int32) -> Bool,
  latent_out : Ref[Int32],
) -> Int32 {
  if node_id < 0 || node_id >= self.nodes.length() {
    return -1
  }
  if self.is_focus_stop(node_id) {
    return node_id
  }
  for child in self.sorted_by_tab_index(self.nodes[node_id].children) {
    let stop = self.first_stop_in_subtree_latent(child, is_latent, latent_out)
    if stop >= 0 || latent_out.val >= 0 {
      return stop
    }
  }
  if is_latent(node_id) {
    latent_out.val = node_id
  }
  -1
}

///|
fn FocusManager::last_stop_in_subtree_latent(
  self : FocusManager,
  node_id : Int32,
  is_latent : (Int32) -> Bool,
  latent_out : Ref[Int32],
) -> Int32 {
  if node_id < 0 || node_id >= self.nodes.length() {
    return -1
  }
  let children = self.sorted_by_tab_index(self.nodes[node_id].children)
  for i = children.length() - 1; i >= 0; i = i - 1 {
    let stop = self.last_stop_in_subtree_latent(
      children[i],
      is_latent,
      latent_out,
    )
    if stop >= 0 || latent_out.val >= 0 {
      return stop
    }
  }
  if self.is_focus_stop(node_id) {
    return node_id
  }
  if is_latent(node_id) {
    latent_out.val = node_id
  }
  -1
}

///|
fn FocusManager::first_stop_among_latent(
  self : FocusManager,
  siblings : Array[Int32],
  is_latent : (Int32) -> Bool,
  latent_out : Ref[Int32],
) -> Int32 {
  for s in siblings {
    let stop = self.first_stop_in_subtree_latent(s, is_latent, latent_out)
    if stop >= 0 || latent_out.val >= 0 {
      return stop
    }
  }
  -1
}

///|
fn FocusManager::last_stop_among_latent(
  self : FocusManager,
  siblings : Array[Int32],
  is_latent : (Int32) -> Bool,
  latent_out : Ref[Int32],
) -> Int32 {
  for i = siblings.length() - 1; i >= 0; i = i - 1 {
    let stop = self.last_stop_in_subtree_latent(
      siblings[i],
      is_latent,
      latent_out,
    )
    if stop >= 0 || latent_out.val >= 0 {
      return stop
    }
  }
  -1
}

///|
fn FocusManager::next_focus_stop_latent(
  self : FocusManager,
  current : Int32,
  forward : Bool,
  is_latent : (Int32) -> Bool,
  latent_out : Ref[Int32],
) -> Int32 {
  if current < 0 || current >= self.nodes.length() {
    let roots = self.sorted_by_tab_index(self.roots)
    return if forward {
      self.first_stop_among_latent(roots, is_latent, latent_out)
    } else {
      self.last_stop_among_latent(roots, is_latent, latent_out)
    }
  }
  if forward {
    for child in self.sorted_by_tab_index(self.nodes[current].children) {
      let stop = self.first_stop_in_subtree_latent(child, is_latent, latent_out)
      if stop >= 0 || latent_out.val >= 0 {
        return stop
      }
    }
  }
  let mut node = current
  while node >= 0 {
    let n = self.nodes[node]
    if !n.children.is_empty() {
      if n.edge_behavior == 1 {
        return if forward {
          self.first_stop_in_subtree_latent(node, is_latent, latent_out)
        } else {
          self.last_stop_in_subtree_latent(node, is_latent, latent_out)
        }
      } else if n.edge_behavior == 2 {
        return current
      }
    }
    let siblings = self.siblings_of(node)
    let mut idx = siblings.length()
    for i, s in siblings {
      if s == node {
        idx = i
        break
      }
    }
    if forward {
      for i in (idx + 1)..<siblings.length() {
        let stop = self.first_stop_in_subtree_latent(
          siblings[i],
          is_latent,
          latent_out,
        )
        if stop >= 0 || latent_out.val >= 0 {
          return stop
        }
      }
    } else {
      for i = idx - 1; i >= 0; i = i - 1 {
        let stop = self.last_stop_in_subtree_latent(
          siblings[i],
          is_latent,
          latent_out,
        )
        if stop >= 0 || latent_out.val >= 0 {
          return stop
        }
      }
    }
    if n.parent < 0 {
      return -1
    }
    if !forward && self.is_focus_stop(n.parent) {
      return n.parent
    }
    node = n.parent
  }
  -1
}

///|
fn Player::is_latent_focus_node(self : Player, node_id : Int32) -> Bool {
  guard self.focus.virt_row_by_node.get(node_id)
    is Some((scope_id, host_id, row_idx, _)) else {
    return false
  }
  self.reveal_virtual_focus_row(scope_id, host_id, row_idx, false)
}

///|
fn Player::traversal_origin(self : Player) -> Int32 {
  if self.focus.reveal_target is Some(key) {
    if self.focus.virt_row_nodes.get(key) is Some(nid) {
      return nid
    }
  }
  self.focus.primary
}

///|
fn Player::find_next_focusable_from(
  self : Player,
  origin : Int32,
  forward : Bool,
) -> Bool {
  let latent_out : Ref[Int32] = Ref(-1)
  let next = self.focus.next_focus_stop_latent(
    origin,
    forward,
    fn(nid) { self.is_latent_focus_node(nid) },
    latent_out,
  )
  if latent_out.val >= 0 {
    guard self.focus.virt_row_by_node.get(latent_out.val)
      is Some((scope_id, host_id, row_idx, item_id)) else {
      return false
    }
    if !self.reveal_virtual_focus_row(scope_id, host_id, row_idx, true) {
      return false
    }
    self.focus.reveal_target = Some((scope_id, host_id, item_id))
    self.focus.reveal_forward = forward
    self.focus.reveal_frames = 0
    return true
  }
  if next == origin && origin >= 0 && !self.focus.nodes[origin].is_structural() {
    return false
  }
  if next < 0 {
    self.focus.clear_focus()
    return false
  }
  let prev_trav = self.focus.is_traversing
  self.focus.is_traversing = true
  self.focus.set_focus(next)
  self.focus.is_traversing = prev_trav
  true
}

///|
/// Mirrors `FocusManager::resolveReveal`: once scrolling brings a latent
/// virtualized row into the window, land focus on its first/last focus stop
/// (or chain into a nested virtualized list inside that row).
fn Player::resolve_virtual_reveal(self : Player, end_of_frame : Bool) -> Bool {
  guard self.focus.reveal_target is Some(key) else { return false }
  guard self.focus.virt_row_nodes.get(key) is Some(target_nid) else {
    self.focus.reveal_target = None
    self.focus.reveal_frames = 0
    return false
  }
  let forward = self.focus.reveal_forward
  let latent_out : Ref[Int32] = Ref(-1)
  let is_lat = fn(nid : Int32) -> Bool { self.is_latent_focus_node(nid) }
  let stop = if forward {
    self.focus.first_stop_in_subtree_latent(target_nid, is_lat, latent_out)
  } else {
    self.focus.last_stop_in_subtree_latent(target_nid, is_lat, latent_out)
  }
  if latent_out.val >= 0 && latent_out.val != target_nid {
    if self.focus.virt_row_by_node.get(latent_out.val)
      is Some((scope_id, host_id, row_idx, item_id)) {
      if self.reveal_virtual_focus_row(scope_id, host_id, row_idx, true) {
        self.focus.reveal_target = Some((scope_id, host_id, item_id))
        self.focus.reveal_frames = 0
      }
    }
    return true
  }
  if stop >= 0 {
    let prev_trav = self.focus.is_traversing
    self.focus.is_traversing = true
    self.focus.set_focus(stop)
    self.focus.is_traversing = prev_trav
    return true
  }
  if !end_of_frame {
    return false
  }
  if self.is_latent_focus_node(target_nid) {
    self.focus.reveal_frames += 1
    if self.focus.reveal_frames > MAX_REVEAL_FRAMES {
      self.focus.reveal_target = None
      self.focus.reveal_frames = 0
    }
    return false
  }
  self.focus.reveal_target = None
  self.focus.reveal_frames = 0
  self.find_next_focusable_from(target_nid, forward)
}

///|
/// Move focus to the next traversable focus stop in pre-order. Returns `true`
/// when focus lands on a stop (or initiates revealing a virtualized row), or
/// `false` when traversal clears focus past the root end or stays stopped at an edge.
pub fn Player::focus_next(self : Player) -> Bool {
  if self.in_tick || self.focus.nodes.is_empty() {
    return false
  }
  self.sync_focus_state()
  ignore(self.focus.drop_focus_if_target_hidden())
  let before = self.focus.primary
  let had_reveal = self.focus.reveal_target
  let origin = self.traversal_origin()
  let moved = self.find_next_focusable_from(origin, true)
  if self.focus.primary != before ||
    self.focus.reveal_target != had_reveal ||
    !self.focus.pending_reveals.is_empty() ||
    !self.focus.queued_events.is_empty() {
    self.tick(0.0)
  }
  moved
}

///|
/// Move focus to the previous traversable focus stop in reverse pre-order.
/// Returns `true` when focus lands on a stop (or initiates revealing a
/// virtualized row), or `false` when traversal clears focus past the root start
/// or stays stopped at an edge.
pub fn Player::focus_previous(self : Player) -> Bool {
  if self.in_tick || self.focus.nodes.is_empty() {
    return false
  }
  self.sync_focus_state()
  ignore(self.focus.drop_focus_if_target_hidden())
  let before = self.focus.primary
  let had_reveal = self.focus.reveal_target
  let origin = self.traversal_origin()
  let moved = self.find_next_focusable_from(origin, false)
  if self.focus.primary != before ||
    self.focus.reveal_target != had_reveal ||
    !self.focus.pending_reveals.is_empty() ||
    !self.focus.queued_events.is_empty() {
    self.tick(0.0)
  }
  moved
}

///|
/// Clear primary focus (and any pending virtualized reveal) if active, firing
/// blur listeners on the blurred focus chain.
pub fn Player::clear_focus(self : Player) -> Unit {
  if self.in_tick {
    return
  }
  let had_primary = self.focus.primary >= 0
  let had_reveal = self.focus.reveal_target is Some(_)
  if had_primary || had_reveal {
    self.focus.clear_focus()
    if had_primary || !self.focus.queued_events.is_empty() {
      self.tick(0.0)
    }
  }
}

///|
/// Return `true` when any focusable node currently holds primary focus.
/// Read-only: never advances time or mutates playback state.
pub fn Player::has_focus(self : Player) -> Bool {
  self.focus.primary >= 0
}

///|
/// Return `true` when the selected artboard tree contains at least one
/// `FocusData` node. Read-only: never advances time or mutates playback state.
pub fn Player::has_focus_nodes(self : Player) -> Bool {
  self.focus.has_focus_nodes()
}

///|
/// Programmatically focus the `FocusData` attached to component `target` on the
/// root artboard (`path == ""`) or on a nested artboard addressed by a
/// slash-separated component name path. Respects `canFocus` and visibility;
/// returns `true` when the target holds focus after the call.
pub fn Player::focus_target(
  self : Player,
  target : Int32,
  path~ : String = "",
) -> Bool {
  if self.in_tick || target < 0 || self.focus.nodes.is_empty() {
    return false
  }
  let scope_id = if path == "" {
    0
  } else {
    match resolve_nested_path(self.frame, self.nested, path) {
      Some((_, inst)) => inst.focus_scope_id
      None => return false
    }
  }
  self.focus_in_scope(scope_id, target)
}

///|
fn Player::focus_in_scope(
  self : Player,
  scope_id : Int32,
  target : Int32,
) -> Bool {
  guard self.focus.node_by_target.get((scope_id, target)) is Some(nid) else {
    return false
  }
  self.sync_focus_state()
  let before = self.focus.primary
  self.focus.set_focus(nid)
  let ok = self.focus.nodes[nid].has_focus
  if self.focus.primary != before || !self.focus.queued_events.is_empty() {
    self.tick(0.0)
  }
  ok
}

///|
/// Return the root-space `[min_x, min_y, max_x, max_y]` bounds of the primary
/// focused element, or an empty array when nothing with layout bounds is
/// focused. Read-only: never advances time or dispatches events.
pub fn Player::focus_bounds(self : Player) -> Array[Double] {
  if self.focus.primary < 0 {
    return []
  }
  let node = self.focus.nodes[self.focus.primary]
  if !node.has_bounds {
    return []
  }
  [node.bounds_min_x, node.bounds_min_y, node.bounds_max_x, node.bounds_max_y]
}
