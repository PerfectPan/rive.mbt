///|
/// Per-artboard geometry snapshot along the ancestor chain from the root board
/// down to a focused target, used by `scroll_focus_into_view`.
priv struct RevealBoardFrame {
  setup : ArtboardSetup
  rel_to_parent : Matrix
  host_id_in_parent : Int32
  layout_ready : Bool
}

///|
fn Scene::has_scrolls(self : Scene) -> Bool {
  !self.scrolls.is_empty() || self.any_child(inst => inst.scene.has_scrolls())
}

///|
fn Scene::find_reveal_chain(
  self : Scene,
  target_scope_id : Int32,
  place : Placement,
  host_id_in_parent : Int32,
  out : Array[RevealBoardFrame],
  layout_ready~ : Bool = true,
) -> Bool {
  if out.length() > MAX_NESTED_DEPTH + 1 {
    return false
  }
  let setup = self.setup({ ..place, transform: identity(), })
  out.push({
    setup,
    rel_to_parent: place.transform,
    host_id_in_parent,
    layout_ready,
  })
  if self.scope_id == target_scope_id {
    return true
  }
  fn visible(id : Int32) -> Int32? {
    if node_hidden_in_artboard(setup.frame, setup.layout, setup.collapsed, id) {
      None
    } else {
      Some(id)
    }
  }
  if setup.visit_placements(setup.frame, visible, (id, inst, child, row) => {
      inst.scene.find_reveal_chain(
        target_scope_id,
        child,
        id,
        out,
        layout_ready=row is None || inst.layout_ready,
      )
    }) {
    return true
  }
  ignore(out.pop())
  false
}

///|
/// Find the closest `LayoutComponent (409)` or `Artboard (1)` ancestor at or
/// above `start_id`, matching `FocusData::scrollIntoView`.
fn find_closest_layout_ancestor(frame : Frame, start_id : Int32) -> Int32 {
  guard start_id >= 0 && start_id < frame.objects.length() else { return -1 }
  let mut cur = start_id
  let mut hops = 0
  while cur >= 0 && cur < frame.objects.length() && hops < 128 {
    let k = frame.objects[cur].kind
    if k == 409 || k == 1 {
      return cur
    }
    if cur == 0 {
      break
    }
    cur = frame.parents[cur]
    hops += 1
  }
  -1
}

///|
/// Why: focus and reveal accept finite zero-area boxes. A newly mounted
/// row may still need to reach its enclosing scroll views before layout.
fn Matrix::focus_rect(
  m : Matrix,
  x0 : Double,
  y0 : Double,
  x1 : Double,
  y1 : Double,
) -> SemanticBounds {
  let p0 = m.apply(pt(x0, y0))
  let p1 = m.apply(pt(x1, y0))
  let p2 = m.apply(pt(x0, y1))
  let p3 = m.apply(pt(x1, y1))
  let min_x = p0.x.min(p1.x).min(p2.x).min(p3.x)
  let min_y = p0.y.min(p1.y).min(p2.y).min(p3.y)
  let max_x = p0.x.max(p1.x).max(p2.x).max(p3.x)
  let max_y = p0.y.max(p1.y).max(p2.y).max(p3.y)
  guard min_x.is_finite() &&
    min_y.is_finite() &&
    max_x.is_finite() &&
    max_y.is_finite() else {
    return Default::default()
  }
  { valid: true, min_x, min_y, max_x, max_y, }
}

///|
fn reveal_layout_bounds(
  level : RevealBoardFrame,
  layout_id : Int32,
) -> SemanticBounds {
  if !level.layout_ready {
    // Why: matches upstream `LayoutComponent::worldBounds()` returning an empty
    // box before a freshly created virtualized row runs its first layout pass,
    // so an enclosing scroll waits rather than shifting prematurely.
    return { valid: true, min_x: 0.0, min_y: 0.0, max_x: 0.0, max_y: 0.0, }
  }
  let setup = level.setup
  match setup.frame.objects[layout_id].kind {
    1 => mapped_rect(setup.bg_transform, 0.0, 0.0, setup.w, setup.h)
    409 => {
      let (w, h) = setup.frame.layout_size(layout_id, setup.layout)
      let (m, _) = setup.frame.world_with(
        layout_id,
        setup.content_transform,
        setup.overrides,
      )
      mapped_rect(m, 0.0, 0.0, w, h)
    }
    _ => Default::default()
  }
}

///|
/// Mirrors `FocusData::scrollConstraintToShowBounds`: compares the target's
/// projected viewport-relative bounds (accounting for any in-flight reveal
/// target via `effective - clamped`) against the viewport, snaps in the travel
/// direction when `snap` is enabled, and initiates `scroll_to_position`.
/// Returns `(moved_immediately, projected_shift_x, projected_shift_y)` where
/// the shift is the clamped change applied to the child's position so enclosing
/// same-axis scroll views do not double-scroll.
fn scroll_constraint_to_show_bounds(
  level : RevealBoardFrame,
  scroll : ScrollState,
  elem : SemanticBounds,
  now : Double,
) -> (Bool, Double, Double) {
  let setup = level.setup
  let { frame, layout, collapsed, .. } = setup
  if !scroll.is_active_in_frame(frame, layout, collapsed) {
    return (false, 0.0, 0.0)
  }
  let strength = frame.num(scroll.spec.id, 172, 1.0).clamp(min=0.0, max=1.0)
  if strength <= 0.0 {
    return (false, 0.0, 0.0)
  }
  let (vp_world_x, vp_world_y) = if scroll.spec.viewport == 0 {
    (setup.bg_transform.x, setup.bg_transform.y)
  } else {
    let (vp_m, _) = frame.world_with(
      scroll.spec.viewport,
      setup.content_transform,
      setup.overrides,
    )
    (vp_m.x, vp_m.y)
  }
  if !vp_world_x.is_finite() || !vp_world_y.is_finite() {
    return (false, 0.0, 0.0)
  }
  let (vp_w, vp_h, _, _, max_x, max_y) = scroll.extents(frame, layout)
  let cx = scroll.constrains_x(frame)
  let cy = scroll.constrains_y(frame)
  let (eff_x, eff_y) = scroll.effective_offsets()
  let (clamped_x, clamped_y) = scroll.clamped_offsets(frame, layout)

  fn reveal_delta(
    start : Double,
    end : Double,
    length : Double,
    pending : Double,
  ) -> Double {
    let near = start + pending
    let far = end + pending
    if far - near > length || near < 0.0 {
      -near
    } else if far > length {
      -(far - length)
    } else {
      0.0
    }
  }
  let delta_x = if cx && max_x < 0.0 {
    reveal_delta(
      elem.min_x - vp_world_x,
      elem.max_x - vp_world_x,
      vp_w,
      eff_x - clamped_x,
    )
  } else {
    0.0
  }
  let delta_y = if cy && max_y < 0.0 {
    reveal_delta(
      elem.min_y - vp_world_y,
      elem.max_y - vp_world_y,
      vp_h,
      eff_y - clamped_y,
    )
  } else {
    0.0
  }
  if (delta_x == 0.0 && delta_y == 0.0) ||
    !delta_x.is_finite() ||
    !delta_y.is_finite() {
    return (false, 0.0, 0.0)
  }
  let (snapped_x, snapped_y) = scroll.nearest_snap_offset_in_direction(
    setup,
    eff_x,
    eff_y,
    eff_x + delta_x,
    eff_y + delta_y,
  )
  let moved = scroll.scroll_to_position(
    frame, layout, snapped_x, snapped_y, now,
  )
  // Why: ClampedScrollPhysics inherits the no-op ScrollPhysics::scrollToPosition,
  // so no shift occurs and enclosing scroll views keep the unshifted bounds.
  if scroll.physics.kind is PhysicsClamped {
    return (false, 0.0, 0.0)
  }
  let shift_x = if cx && max_x < 0.0 {
    (clamp_scroll_offset(snapped_x, max_x) - clamped_x) * strength
  } else {
    0.0
  }
  let shift_y = if cy && max_y < 0.0 {
    (clamp_scroll_offset(snapped_y, max_y) - clamped_y) * strength
  } else {
    0.0
  }
  (moved, shift_x, shift_y)
}

///|
fn Player::reveal_chain_for(
  self : Player,
  scope_id : Int32,
) -> Array[RevealBoardFrame]? {
  guard self.scene.has_scrolls() else { return None }
  let chain : Array[RevealBoardFrame] = []
  if !self.scene.find_reveal_chain(scope_id, Placement::root(), -1, chain) ||
    chain.is_empty() {
    return None
  }
  Some(chain)
}

///|
/// Walk from the focused element up through all enclosing `ScrollConstraint`s
/// across nested artboard boundaries, scrolling each so the element is visible.
fn Player::scroll_focus_into_view(
  self : Player,
  scope_id : Int32,
  target_id : Int32,
) -> Bool {
  guard self.reveal_chain_for(scope_id) is Some(chain) else { return false }
  let inner_idx = chain.length() - 1
  let inner = chain[inner_idx]
  let layout_id = find_closest_layout_ancestor(inner.setup.frame, target_id)
  guard layout_id >= 0 else { return false }
  let mut elem_bounds = reveal_layout_bounds(inner, layout_id)
  guard elem_bounds.valid else { return false }
  let mut moved_immediately = false
  for level_idx = inner_idx; level_idx >= 0; level_idx = level_idx - 1 {
    let level = chain[level_idx]
    let { frame, scene, layout, .. } = level.setup
    let mut cur = if level_idx == inner_idx {
      target_id
    } else {
      chain[level_idx + 1].host_id_in_parent
    }
    // Only a direct layout provider can move. A plain group interrupts
    // that relationship, even when a deeper descendant participates.
    if !scene.scrolls.is_empty() {
      for _ in 1..<128 {
        guard cur > 0 && frame.objects.get(cur) is Some(obj) else { break }
        let child = cur
        cur = int_field(obj, 5, 0)
        if cur < 0 || cur >= frame.objects.length() {
          break
        }
        if !frame.is_scroll_child(child) ||
          (level_idx == inner_idx && cur == layout_id) {
          continue
        }
        for s in scene.scrolls {
          guard s.spec.content == cur else { continue }
          let (moved, sx, sy) = scroll_constraint_to_show_bounds(
            level,
            s,
            elem_bounds,
            self.scroll_clock,
          )
          if moved {
            moved_immediately = true
          }
          if sx == 0.0 && sy == 0.0 {
            continue
          }
          let shift = world_of(frame, cur, layout.transforms).apply_dir(
            pt(sx, sy),
          )
          if shift.x.is_finite() && shift.y.is_finite() {
            elem_bounds = {
              ..elem_bounds,
              min_x: elem_bounds.min_x + shift.x,
              min_y: elem_bounds.min_y + shift.y,
              max_x: elem_bounds.max_x + shift.x,
              max_y: elem_bounds.max_y + shift.y,
            }
          }
        }
      }
    }
    if level_idx > 0 {
      let { min_x, min_y, max_x, max_y, .. } = elem_bounds
      elem_bounds = level.rel_to_parent.focus_rect(min_x, min_y, max_x, max_y)
      guard elem_bounds.valid else { break }
    }
  }
  moved_immediately
}

///|
/// Drain newly focused targets queued by `FocusManager::notify_focus_change`
/// and trigger `scroll_focus_into_view` for each, matching `FocusData::focused`.
fn Player::process_focus_reveals(self : Player) -> Bool {
  guard !self.focus.pending_reveals.is_empty() else { return false }
  let batch = self.focus.pending_reveals.copy()
  self.focus.pending_reveals.clear()
  guard self.scene.has_scrolls() else { return false }
  let mut moved = false
  for item in batch {
    let (scope_id, target_id) = item
    if self.scroll_focus_into_view(scope_id, target_id) {
      moved = true
    }
  }
  moved
}

///|
/// Mirrors `sourceArtboardMayHoldFocus` in `artboard_component_list.cpp`:
/// returns `true` when `board_id` contains any `FocusData (653)`, any
/// `ArtboardComponentList (559)`, or any static nested artboard that may hold focus.
fn board_may_hold_focus(
  boards : Array[Board],
  board_id : Int32,
  visited : Set[Int32],
) -> Bool {
  guard board_id >= 0 &&
    board_id < boards.length() &&
    !visited.contains(board_id) else {
    return false
  }
  visited.insert(board_id)
  let b = boards[board_id]
  for obj in b.frame.objects {
    if obj.kind == 653 || obj.kind == 559 {
      return true
    }
  }
  for ns in b.nested {
    if board_may_hold_focus(boards, ns.artboard_id, visited) {
      return true
    }
  }
  false
}

///|
/// Check whether every component from `comp_id` up to root `0` in `level` is
/// visible and eligible for focus traversal (non-collapsed, not display:none,
/// not hidden, positive render opacity).
fn component_shown_in_level(level : RevealBoardFrame, comp_id : Int32) -> Bool {
  guard comp_id >= 0 && comp_id < level.setup.frame.objects.length() else {
    return false
  }
  if level.setup.frame.num(0, 18, 1.0) <= 0.0 {
    return false
  }
  if level.setup.hidden_for_focus(comp_id) {
    return false
  }
  let (_, alpha) = level.setup.frame.world_with(
    comp_id,
    level.setup.content_transform,
    level.setup.overrides,
  )
  alpha > 0.0
}

///|
/// Mirrors `ArtboardComponentList::revealFocusRow(row, begin)`: checks whether
/// an unrealized virtualized row `(scope_id, host_id, row_idx)` is worth
/// waiting for during focus traversal, and when `begin == true`, initiates a
/// scroll to bring it into the viewport so it will be realized.
fn Player::reveal_virtual_focus_row(
  self : Player,
  scope_id : Int32,
  host_id : Int32,
  row_idx : Int32,
  begin : Bool,
) -> Bool {
  guard self.reveal_chain_for(scope_id) is Some(chain) else { return false }
  for i in 0..<chain.length() {
    let lv = chain[i]
    let check_id = if i + 1 < chain.length() {
      chain[i + 1].host_id_in_parent
    } else {
      host_id
    }
    guard component_shown_in_level(lv, check_id) else { return false }
  }
  let inner = chain[chain.length() - 1].setup
  guard inner.scene.lists_by_id.get(host_id) is Some(lidx) else { return false }
  let ls = inner.scene.lists[lidx]
  guard ls.virtualized && row_idx >= 0 && row_idx < ls.items.length() else {
    return false
  }
  if row_idx < ls.rows.length() && ls.rows[row_idx] is Some(_) {
    return false
  }
  guard row_idx < ls.item_boards.length() else { return false }
  let bid = ls.item_boards[row_idx]
  guard bid >= 0 && board_may_hold_focus(self.mounts.boards, bid, Set([])) else {
    return false
  }
  guard find_list_virtual_scroll(inner.frame, inner.scene.scrolls, host_id)
    is Some(scroll) else {
    return false
  }
  if !scroll.is_active_in_frame(inner.frame, inner.layout, inner.collapsed) {
    return false
  }
  if scroll.virtual_layout is None {
    scroll.refresh_virtual_layout(
      inner.frame,
      inner.layout,
      inner.collapsed,
      inner.scene.lists,
      inner.scene.lists_by_id,
    )
  }
  let (raw_sx, raw_sy) = scroll.virtual_item_position(host_id, row_idx)
  let (content_x, content_y, _, _) = match
    inner.layout.boxes.get(scroll.spec.content) {
    Some(b) => b
    None => (0.0, 0.0, 0.0, 0.0)
  }
  let sx = if scroll.virtual_is_column { raw_sx + content_x } else { raw_sx }
  let sy = if scroll.virtual_is_column { raw_sy } else { raw_sy + content_y }
  let (sw, sh) = ls.item_size_at(row_idx)
  let (vp_w, vp_h, _, _, _, _) = scroll.extents(inner.frame, inner.layout)
  let scrolls_x = scroll.constrains_x(inner.frame)
  let scrolls_y = scroll.constrains_y(inner.frame)
  if (!scrolls_x && (sx >= vp_w || sx + sw <= 0.0)) ||
    (!scrolls_y && (sy >= vp_h || sy + sh <= 0.0)) {
    return false
  }
  guard begin else { return true }
  let (cur_x, cur_y) = scroll.effective_offsets()
  fn reveal_position(
    enabled : Bool,
    current : Double,
    start : Double,
    size : Double,
    length : Double,
  ) -> Double {
    guard enabled else { return current }
    if start + current < 0.0 || size > length {
      -start
    } else if start + size + current > length {
      length - start - size
    } else {
      current
    }
  }
  let target_x = reveal_position(scrolls_x, cur_x, sx, sw, vp_w)
  let target_y = reveal_position(scrolls_y, cur_y, sy, sh, vp_h)
  if target_x != cur_x || target_y != cur_y {
    let (snapped_x, snapped_y) = scroll.nearest_snap_offset_in_direction(
      inner, cur_x, cur_y, target_x, target_y,
    )
    ignore(
      scroll.scroll_to_position(
        inner.frame,
        inner.layout,
        snapped_x,
        snapped_y,
        self.scroll_clock,
      ),
    )
  }
  true
}
