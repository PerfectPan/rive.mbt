///|
/// Per-artboard geometry snapshot along the ancestor chain from the root board
/// down to a focused target, used by `scroll_focus_into_view`.
priv struct RevealBoardFrame {
  frame : Frame
  scrolls : Array[ScrollState]
  lists : Array[ComponentListState]
  lists_by_id : Map[Int32, Int32]
  w : Double
  h : Double
  local_bg : Matrix
  local_content : Matrix
  rel_to_parent : Matrix
  host_id_in_parent : Int32
  collapsed : Array[Bool]
  layout : LayoutSolution
  overrides : Map[Int32, Matrix]
}

///|
fn has_any_scrolls(
  scrolls : Array[ScrollState],
  nested : Array[NestedInstance],
  lists~ : Array[ComponentListState] = [],
) -> Bool {
  if !scrolls.is_empty() {
    return true
  }
  for inst in nested {
    if has_any_scrolls(inst.scrolls, inst.nested, lists=inst.lists) {
      return true
    }
  }
  for list_state in lists {
    for row_opt in list_state.rows {
      if row_opt is Some(row) &&
        has_any_scrolls(row.inst.scrolls, row.inst.nested, lists=row.inst.lists) {
        return true
      }
    }
  }
  false
}

///|
fn find_reveal_chain(
  scope_id : Int32,
  target_scope_id : Int32,
  frame : Frame,
  media : Media,
  scrolls : Array[ScrollState],
  scroll_bars : Array[ScrollBarState],
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  is_root : Bool,
  origin_override : (Double, Double)?,
  size_override : (Double, Double)?,
  rel_to_parent : Matrix,
  host_id_in_parent : Int32,
  depth : Int32,
  out : Array[RevealBoardFrame],
  lists~ : Array[ComponentListState] = [],
  lists_by_id~ : Map[Int32, Int32] = Map([]),
  parent_is_ltr~ : Bool = true,
) -> Bool {
  if depth > MAX_NESTED_DEPTH + 1 {
    return false
  }
  let collapsed = frame.compute_collapsed()
  let (w, h) = resolve_artboard_own_size(
    frame, is_root, size_override, nested, nested_by_id, collapsed, media, lists,
    lists_by_id, parent_is_ltr,
  )
  let (ox, oy) = match origin_override {
    Some(pair) => pair
    None => (frame.num(0, 11, 0.0), frame.num(0, 12, 0.0))
  }
  let local_bg = if is_root {
    identity()
  } else {
    { ..identity(), x: -ox * w, y: -oy * h, }
  }
  let local_content = if is_root {
    { ..identity(), x: ox * w, y: oy * h, }
  } else {
    identity()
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
  )
  let overrides = frame.solve_constraints(worlds=layout.transforms, collapsed~)
  frame.solve_list_constraints(layout, overrides, collapsed, lists)
  let entry : RevealBoardFrame = {
    frame,
    scrolls,
    lists,
    lists_by_id,
    w,
    h,
    local_bg,
    local_content,
    rel_to_parent,
    host_id_in_parent,
    collapsed,
    layout,
    overrides,
  }
  out.push(entry)
  if scope_id == target_scope_id {
    return true
  }
  for inst in nested {
    let hid = inst.spec.id
    if is_collapsed(collapsed, hid) ||
      layout.hidden.contains(hid) ||
      frame.is_hidden_in_chain(hid) {
      continue
    }
    let (nested_world, _) = frame.world_with(hid, local_content, overrides)
    let (child_transform, child_origin, child_size) = resolve_nested_host_transform(
      frame, hid, inst, nested_world, layout,
    )
    if find_reveal_chain(
        inst.focus_scope_id,
        target_scope_id,
        inst.frame,
        inst.board.media,
        inst.scrolls,
        inst.scroll_bars,
        inst.nested,
        inst.nested_by_id,
        false,
        child_origin,
        child_size,
        child_transform,
        hid,
        depth + 1,
        out,
        lists=inst.lists,
        lists_by_id=inst.lists_by_id,
      ) {
      return true
    }
  }
  for list_state in lists {
    let hid = list_state.spec.id
    if is_collapsed(collapsed, hid) ||
      layout.hidden.contains(hid) ||
      frame.is_hidden_in_chain(hid) {
      continue
    }
    let (list_world, _) = frame.world_with(hid, local_content, overrides)
    for row_idx, row_opt in list_state.rows {
      guard row_opt is Some(row) else { continue }
      if layout.list_row_hidden.contains((hid, row_idx)) {
        continue
      }
      let inst = row.inst
      let (child_transform, child_size, row_ltr) = resolve_list_row_transform(
        hid, row_idx, inst, list_world, layout,
      )
      if find_reveal_chain(
          inst.focus_scope_id,
          target_scope_id,
          inst.frame,
          inst.board.media,
          inst.scrolls,
          inst.scroll_bars,
          inst.nested,
          inst.nested_by_id,
          false,
          None,
          child_size,
          child_transform,
          hid,
          depth + 1,
          out,
          lists=inst.lists,
          lists_by_id=inst.lists_by_id,
          parent_is_ltr=row_ltr,
        ) {
        return true
      }
    }
  }
  ignore(out.pop())
  false
}

///|
/// Find the closest `LayoutComponent (409)` or `Artboard (1)` ancestor at or
/// above `start_id`, matching `FocusData::scrollIntoView`.
fn find_closest_layout_ancestor(frame : Frame, start_id : Int32) -> Int32 {
  if start_id < 0 || start_id >= frame.objects.length() {
    return -1
  }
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
    cur = int_field(frame.objects[cur], 5, 0)
    hops += 1
  }
  -1
}

///|
fn reveal_layout_bounds(
  level : RevealBoardFrame,
  layout_id : Int32,
) -> SemanticBounds {
  let k = level.frame.objects[layout_id].kind
  if k == 1 {
    return mapped_rect(level.local_bg, 0.0, 0.0, level.w, level.h)
  }
  if k != 409 {
    return empty_semantic_bounds()
  }
  let (bw, bh) = match level.layout.boxes.get(layout_id) {
    Some((_, _, w, h)) => (w, h)
    None =>
      (level.frame.num(layout_id, 7, 0.0), level.frame.num(layout_id, 8, 0.0))
  }
  let (m, _) = level.frame.world_with(
    layout_id,
    level.local_content,
    level.overrides,
  )
  mapped_rect(m, 0.0, 0.0, bw, bh)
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
  if !scroll.is_active_in_frame(level.frame, level.layout, level.collapsed) {
    return (false, 0.0, 0.0)
  }
  let strength = level.frame
    .num(scroll.spec.id, 172, 1.0)
    .clamp(min=0.0, max=1.0)
  if strength <= 0.0 {
    return (false, 0.0, 0.0)
  }
  let (vp_world_x, vp_world_y) = if scroll.spec.viewport == 0 {
    (level.local_bg.x, level.local_bg.y)
  } else {
    let (vp_m, _) = level.frame.world_with(
      scroll.spec.viewport,
      level.local_content,
      level.overrides,
    )
    (vp_m.x, vp_m.y)
  }
  if !vp_world_x.is_finite() || !vp_world_y.is_finite() {
    return (false, 0.0, 0.0)
  }
  let (vp_w, vp_h, _, _, max_x, max_y) = scroll.extents(
    level.frame,
    level.layout,
  )
  let cx = scroll.constrains_x(level.frame)
  let cy = scroll.constrains_y(level.frame)
  let eff_x = scroll.effective_offset_x()
  let eff_y = scroll.effective_offset_y()
  let (clamped_x, clamped_y) = scroll.clamped_offsets(level.frame, level.layout)

  let mut vp_left = elem.min_x - vp_world_x
  let mut vp_top = elem.min_y - vp_world_y
  let mut vp_right = elem.max_x - vp_world_x
  let mut vp_bottom = elem.max_y - vp_world_y
  if cx {
    let pending_x = eff_x - clamped_x
    vp_left += pending_x
    vp_right += pending_x
  }
  if cy {
    let pending_y = eff_y - clamped_y
    vp_top += pending_y
    vp_bottom += pending_y
  }

  let mut delta_x = 0.0
  let mut delta_y = 0.0
  if cx && max_x < 0.0 {
    let elem_w = vp_right - vp_left
    if elem_w > vp_w {
      delta_x = -vp_left
    } else if vp_left < 0.0 {
      delta_x = -vp_left
    } else if vp_right > vp_w {
      delta_x = -(vp_right - vp_w)
    }
  }
  if cy && max_y < 0.0 {
    let elem_h = vp_bottom - vp_top
    if elem_h > vp_h {
      delta_y = -vp_top
    } else if vp_top < 0.0 {
      delta_y = -vp_top
    } else if vp_bottom > vp_h {
      delta_y = -(vp_bottom - vp_h)
    }
  }
  if (delta_x == 0.0 && delta_y == 0.0) ||
    !delta_x.is_finite() ||
    !delta_y.is_finite() {
    return (false, 0.0, 0.0)
  }
  let (snapped_x, snapped_y) = scroll.nearest_snap_offset_in_direction(
    level.frame,
    level.layout,
    level.collapsed,
    eff_x,
    eff_y,
    eff_x + delta_x,
    eff_y + delta_y,
    lists=level.lists,
    lists_by_id=level.lists_by_id,
  )
  let moved = scroll.scroll_to_position(
    level.frame,
    level.layout,
    snapped_x,
    snapped_y,
    now,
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
/// Walk from the focused element up through all enclosing `ScrollConstraint`s
/// across nested artboard boundaries, scrolling each so the element is visible.
fn Player::scroll_focus_into_view(
  self : Player,
  scope_id : Int32,
  target_id : Int32,
) -> Bool {
  if !has_any_scrolls(self.scrolls, self.nested, lists=self.lists) {
    return false
  }
  let chain : Array[RevealBoardFrame] = []
  if !find_reveal_chain(
      0,
      scope_id,
      self.frame,
      self.board.media,
      self.scrolls,
      self.scroll_bars,
      self.nested,
      self.nested_by_id,
      true,
      None,
      None,
      identity(),
      -1,
      0,
      chain,
      lists=self.lists,
      lists_by_id=self.lists_by_id,
    ) ||
    chain.is_empty() {
    return false
  }
  let inner_idx = chain.length() - 1
  let inner = chain[inner_idx]
  let layout_id = find_closest_layout_ancestor(inner.frame, target_id)
  if layout_id < 0 {
    return false
  }
  let mut elem_bounds = reveal_layout_bounds(inner, layout_id)
  if !elem_bounds.valid {
    return false
  }
  let mut moved_immediately = false
  for level_idx = inner_idx; level_idx >= 0; level_idx = level_idx - 1 {
    let level = chain[level_idx]
    let start_comp = if level_idx == inner_idx {
      target_id
    } else {
      let child_host = chain[level_idx + 1].host_id_in_parent
      if child_host > 0 && child_host < level.frame.objects.length() {
        child_host
      } else {
        -1
      }
    }
    if !level.scrolls.is_empty() && start_comp >= 0 {
      let mut prev_comp = -1
      let mut cur = start_comp
      let mut hops = 0
      while cur >= 0 && cur < level.frame.objects.length() && hops < 128 {
        if prev_comp > 0 && prev_comp < level.frame.objects.length() {
          let prev_kind = level.frame.objects[prev_comp].kind
          let is_direct_scroll_child = is_layout_provider_kind(prev_kind) ||
            level.frame.participant_of(prev_comp) >= 0 ||
            prev_kind == 559
          if is_direct_scroll_child {
            for s in level.scrolls {
              // ScrollConstraint only constrains direct layout-provider children
              // of its content (`buildDependencies`), never content itself or
              // nodes separated by a plain Node group.
              if s.spec.content == cur &&
                !(level_idx == inner_idx && cur == layout_id) {
                let (moved, sx, sy) = scroll_constraint_to_show_bounds(
                  level,
                  s,
                  elem_bounds,
                  self.scroll_clock,
                )
                if moved {
                  moved_immediately = true
                }
                if sx != 0.0 || sy != 0.0 {
                  let content_world = world_of(
                    level.frame,
                    s.spec.content,
                    level.layout.transforms,
                  )
                  let dx = content_world.a * sx + content_world.c * sy
                  let dy = content_world.b * sx + content_world.d * sy
                  if dx.is_finite() && dy.is_finite() {
                    elem_bounds = {
                      valid: elem_bounds.valid,
                      min_x: elem_bounds.min_x + dx,
                      min_y: elem_bounds.min_y + dy,
                      max_x: elem_bounds.max_x + dx,
                      max_y: elem_bounds.max_y + dy,
                    }
                  }
                }
              }
            }
          }
        }
        if cur == 0 {
          break
        }
        prev_comp = cur
        cur = int_field(level.frame.objects[cur], 5, 0)
        hops += 1
      }
    }
    if level_idx > 0 {
      elem_bounds = mapped_rect(
        level.rel_to_parent,
        elem_bounds.min_x,
        elem_bounds.min_y,
        elem_bounds.max_x,
        elem_bounds.max_y,
      )
      if !elem_bounds.valid {
        break
      }
    }
  }
  moved_immediately
}

///|
/// Drain newly focused targets queued by `FocusManager::notify_focus_change`
/// and trigger `scroll_focus_into_view` for each, matching `FocusData::focused`.
fn Player::process_focus_reveals(self : Player) -> Bool {
  if self.focus.pending_reveals.is_empty() {
    return false
  }
  let batch = self.focus.pending_reveals.copy()
  self.focus.pending_reveals.clear()
  if !has_any_scrolls(self.scrolls, self.nested, lists=self.lists) {
    return false
  }
  let mut moved = false
  for item in batch {
    let (scope_id, target_id) = item
    if self.scroll_focus_into_view(scope_id, target_id) {
      moved = true
    }
  }
  moved
}
