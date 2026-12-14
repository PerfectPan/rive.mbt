///|
fn ScrollState::can_consume(
  self : ScrollState,
  f : Frame,
  sol : LayoutSolution,
  dx : Double,
  dy : Double,
) -> Bool {
  if !self.wheel_enabled(f) {
    return false
  }
  let mult = self.drag_multiplier(f)
  let sx = dx * mult
  let sy = dy * mult
  let (max_x, max_y) = self.max_offsets(f, sol)
  let cur_x = clamp_scroll_offset(self.offset_x, max_x)
  let cur_y = clamp_scroll_offset(self.offset_y, max_y)
  let moves_x = self.constrains_x(f) &&
    sx != 0.0 &&
    (self.loops_x(f) || clamp_scroll_offset(self.offset_x + sx, max_x) != cur_x)
  let moves_y = self.constrains_y(f) &&
    sy != 0.0 &&
    (self.loops_y(f) || clamp_scroll_offset(self.offset_y + sy, max_y) != cur_y)
  moves_x || moves_y
}

///|
/// Wheel detent path: clamped (except looping axes), no velocity accumulation,
/// cancels any running fling/settle so the detent is not overwritten on the next advance.
fn ScrollState::scroll_by(
  self : ScrollState,
  f : Frame,
  sol : LayoutSolution,
  dx : Double,
  dy : Double,
) -> Bool {
  let mult = self.drag_multiplier(f)
  let sx = dx * mult
  let sy = dy * mult
  let (max_x, max_y) = self.max_offsets(f, sol)
  let prev_x = self.offset_x
  let prev_y = self.offset_y
  if self.constrains_x(f) {
    self.offset_x = if self.loops_x(f) {
      self.offset_x + sx
    } else {
      clamp_scroll_offset(self.offset_x + sx, max_x)
    }
  }
  if self.constrains_y(f) {
    self.offset_y = if self.loops_y(f) {
      self.offset_y + sy
    } else {
      clamp_scroll_offset(self.offset_y + sy, max_y)
    }
  }
  self.sync_metrics_to_pose(f, sol)
  self.offset_x != prev_x || self.offset_y != prev_y
}

///|
/// Pointer drag path matching `ScrollConstraint::dragView`: when physics is
/// attached, accumulate velocity and write offset unclamped (elastic clamp
/// damps the visual pull); without physics, clamp directly.
fn ScrollState::drag_view(
  self : ScrollState,
  f : Frame,
  sol : LayoutSolution,
  dx : Double,
  dy : Double,
  now : Double,
) -> Bool {
  let mult = self.drag_multiplier(f)
  let sx = dx * mult
  let sy = dy * mult
  let prev_x = self.offset_x
  let prev_y = self.offset_y
  if self.physics.has_physics() {
    self.physics.accumulate(sx, sy, now)
    if self.constrains_x(f) {
      self.offset_x += sx
    }
    if self.constrains_y(f) {
      self.offset_y += sy
    }
    if self.physics.kind is PhysicsClamped {
      let (max_x, max_y) = self.max_offsets(f, sol)
      if self.constrains_x(f) && !self.loops_x(f) {
        self.offset_x = clamp_scroll_offset(self.offset_x, max_x)
      }
      if self.constrains_y(f) && !self.loops_y(f) {
        self.offset_y = clamp_scroll_offset(self.offset_y, max_y)
      }
    }
  } else {
    let (max_x, max_y) = self.max_offsets(f, sol)
    if self.constrains_x(f) {
      self.offset_x = if self.loops_x(f) {
        self.offset_x + sx
      } else {
        clamp_scroll_offset(self.offset_x + sx, max_x)
      }
    }
    if self.constrains_y(f) {
      self.offset_y = if self.loops_y(f) {
        self.offset_y + sy
      } else {
        clamp_scroll_offset(self.offset_y + sy, max_y)
      }
    }
  }
  self.sync_metrics_to_pose(f, sol)
  self.offset_x != prev_x || self.offset_y != prev_y
}

///|
/// Programmatic scroll-to-position used by focus reveal (`ScrollConstraint::scrollToPosition`).
/// Matches upstream: `PhysicsNone` writes offsets immediately, `PhysicsElastic`
/// starts an animated settle preserving the raw snap destination, and
/// `PhysicsClamped` inherits the base `ScrollPhysics::scrollToPosition` no-op
/// without altering live offsets. Clears any wheel idle latch when initiating
/// movement so a pending idle timer cannot cancel the reveal. Returns `true`
/// when the live offset changed immediately.
fn ScrollState::scroll_to_position(
  self : ScrollState,
  f : Frame,
  sol : LayoutSolution,
  target_x : Double,
  target_y : Double,
  now : Double,
) -> Bool {
  let (max_x, max_y) = self.max_offsets(f, sol)
  let (min_x, min_y) = self.min_offsets(f)
  let cx = self.constrains_x(f)
  let cy = self.constrains_y(f)
  let tx = if cx && target_x.is_finite() { target_x } else { self.offset_x }
  let ty = if cy && target_y.is_finite() { target_y } else { self.offset_y }
  match self.physics.kind {
    PhysicsElastic(_, _, _) => {
      self.scrolling = false
      self.idle_seconds = 0.0
      if (!cx || tx == self.offset_x) &&
        (!cy || ty == self.offset_y) &&
        !self.physics.running() {
        return false
      }
      self.physics.scroll_to_position(
        self.offset_x,
        self.offset_y,
        tx,
        ty,
        max_x,
        max_y,
        min_x,
        min_y,
        cx,
        cy,
      )
      self.sync_metrics_to_pose(f, sol)
      false
    }
    PhysicsNone => {
      self.scrolling = false
      self.idle_seconds = 0.0
      let prev_x = self.offset_x
      let prev_y = self.offset_y
      self.physics.reset(now)
      if cx {
        self.offset_x = tx
      }
      if cy {
        self.offset_y = ty
      }
      self.sync_metrics_to_pose(f, sol)
      self.offset_x != prev_x || self.offset_y != prev_y
    }
    // Why: ClampedScrollPhysics does not override ScrollPhysics::scrollToPosition,
    // so ScrollConstraint::scrollToPosition invokes the base no-op and leaves
    // offsets unchanged.
    PhysicsClamped => false
  }
}

///|
fn ScrollState::prime_physics(
  self : ScrollState,
  f : Frame,
  now : Double,
) -> Unit {
  self.last_frame_x = self.offset_x
  self.last_frame_y = self.offset_y
  self.physics.prepare(self.direction(f), now)
}

///|
fn ScrollState::start_physics(
  self : ScrollState,
  f : Frame,
  sol : LayoutSolution,
  collapsed : Array[Bool],
  lists~ : Array[ComponentListState] = [],
  lists_by_id~ : Map[Int32, Int32] = Map([]),
) -> Unit {
  let (_, _, cw, ch, max_x, max_y) = self.extents(f, sol)
  let (min_x, min_y) = self.min_offsets(f)
  let (snaps_x, snaps_y) = self.collect_snap_points(
    f,
    sol,
    collapsed,
    lists~,
    lists_by_id~,
  )
  if self.physics.has_physics() {
    self.physics.run(
      max_x,
      max_y,
      min_x,
      min_y,
      self.offset_x,
      self.offset_y,
      snaps_x,
      snaps_y,
      content_w=cw,
      content_h=ch,
    )
    if self.physics.kind is PhysicsClamped {
      if self.constrains_x(f) && !self.loops_x(f) {
        self.offset_x = clamp_scroll_offset(self.offset_x, max_x)
      }
      if self.constrains_y(f) && !self.loops_y(f) {
        self.offset_y = clamp_scroll_offset(self.offset_y, max_y)
      }
      if self.snap(f) {
        ignore(self.snap_immediately(f, sol, collapsed, lists~, lists_by_id~))
      }
      self.physics.is_running = false
    }
  } else if self.snap(f) {
    ignore(self.snap_immediately(f, sol, collapsed, lists~, lists_by_id~))
  }
  self.sync_metrics_to_pose(f, sol)
}

///|
fn invert_linear_delta(m : Matrix, delta : Point) -> Point? {
  let det = m.a * m.d - m.b * m.c
  if !det.is_finite() || det.abs() < 1.0e-12 {
    return None
  }
  let inv = 1.0 / det
  Some(
    pt(
      (m.d * delta.x - m.c * delta.y) * inv,
      (-m.b * delta.x + m.a * delta.y) * inv,
    ),
  )
}

///|
fn hit_scroll_box(
  f : Frame,
  box_id : Int32,
  bg_transform : Matrix,
  content_transform : Matrix,
  effective_masks : Array[ClipPath],
  overrides : Map[Int32, Matrix],
  layout : LayoutSolution,
  w : Double,
  h : Double,
  world_pt : Point,
) -> Bool {
  if box_id == 0 {
    if w <= 0.0 || h <= 0.0 || !point_in_masks(world_pt, effective_masks) {
      return false
    }
    let bg_p = bg_transform.invert_or_identity().apply(world_pt)
    return bg_p.x >= 0.0 && bg_p.x <= w && bg_p.y >= 0.0 && bg_p.y <= h
  }
  let masks = f.layout_masks(
    box_id, content_transform, effective_masks, overrides, layout,
  )
  f.hit_layout_box(
    box_id, content_transform, masks, overrides, layout, world_pt,
  )
}

///|
fn world_to_node_space(
  f : Frame,
  node_id : Int32,
  bg_transform : Matrix,
  content_transform : Matrix,
  overrides : Map[Int32, Matrix],
  world_pt : Point,
) -> Point? {
  let total = if node_id == 0 {
    bg_transform
  } else {
    let (cw, _) = f.world_with(node_id, identity(), overrides)
    content_transform.concat(cw)
  }
  let det = total.a * total.d - total.b * total.c
  if !det.is_finite() || det.abs() < 1.0e-12 {
    return None
  }
  Some(total.invert_or_identity().apply(world_pt))
}

///|
fn world_delta_to_content_space(
  f : Frame,
  content_id : Int32,
  content_transform : Matrix,
  overrides : Map[Int32, Matrix],
  world_delta : Point,
) -> Point? {
  let (cw, _) = f.world_with(content_id, identity(), overrides)
  invert_linear_delta(content_transform.concat(cw), world_delta)
}

///|
fn has_active_scroll_gesture_tree(
  scrolls : Array[ScrollState],
  nested : Array[NestedInstance],
  lists~ : Array[ComponentListState] = [],
) -> Bool {
  for s in scrolls {
    if s.scrolling {
      return true
    }
  }
  for inst in nested {
    if has_active_scroll_gesture_tree(
        inst.scrolls,
        inst.nested,
        lists=inst.lists,
      ) {
      return true
    }
  }
  for list_state in lists {
    for row_opt in list_state.rows {
      if row_opt is Some(row) &&
        has_active_scroll_gesture_tree(
          row.inst.scrolls,
          row.inst.nested,
          lists=row.inst.lists,
        ) {
        return true
      }
    }
  }
  false
}

///|
fn clear_scroll_gestures_except(
  scrolls : Array[ScrollState],
  nested : Array[NestedInstance],
  keep_id : Int32,
  lists~ : Array[ComponentListState] = [],
) -> Unit {
  for s in scrolls {
    if s.spec.id != keep_id {
      s.scrolling = false
      s.idle_seconds = 0.0
    }
  }
  for inst in nested {
    clear_scroll_gestures_except(
      inst.scrolls,
      inst.nested,
      -1,
      lists=inst.lists,
    )
  }
  for list_state in lists {
    for row_opt in list_state.rows {
      if row_opt is Some(row) {
        clear_scroll_gestures_except(
          row.inst.scrolls,
          row.inst.nested,
          -1,
          lists=row.inst.lists,
        )
      }
    }
  }
}

///|
fn try_wheel_on_viewport(
  frame : Frame,
  scrolls : Array[ScrollState],
  nested : Array[NestedInstance],
  viewport_id : Int32,
  bg_transform : Matrix,
  content_transform : Matrix,
  effective_masks : Array[ClipPath],
  overrides : Map[Int32, Matrix],
  layout : LayoutSolution,
  collapsed : Array[Bool],
  w : Double,
  h : Double,
  world_pt : Point,
  world_delta : Point,
  now : Double,
  lists~ : Array[ComponentListState] = [],
) -> Bool {
  let mut tested_hit = false
  let mut is_hit = false
  for s in scrolls {
    if s.spec.viewport != viewport_id {
      continue
    }
    if !s.is_active_in_frame(frame, layout, collapsed) {
      continue
    }
    if !tested_hit {
      tested_hit = true
      is_hit = hit_scroll_box(
        frame, viewport_id, bg_transform, content_transform, effective_masks, overrides,
        layout, w, h, world_pt,
      )
    }
    if !is_hit {
      return false
    }
    guard world_delta_to_content_space(
        frame,
        s.spec.content,
        content_transform,
        overrides,
        world_delta,
      )
      is Some(local_d) else {
      continue
    }
    if s.can_consume(frame, layout, local_d.x, local_d.y) {
      clear_scroll_gestures_except(scrolls, nested, s.spec.id, lists~)
      // A wheel detent cancels any running fling/settle rather than being
      // overwritten on the next advance (`ViewportDraggableProxy::scroll`).
      if s.physics.running() {
        s.physics.reset(now)
      }
      if !s.scrolling {
        s.last_frame_x = s.offset_x
        s.last_frame_y = s.offset_y
      }
      s.scrolling = true
      s.idle_seconds = 0.0
      ignore(s.scroll_by(frame, layout, local_d.x, local_d.y))
      return true
    }
  }
  false
}

///|
/// Dispatch a root-artboard wheel scroll across this board and its nested
/// artboards. Latched gestures keep ownership until idle; otherwise candidates
/// are tried in back-to-front draw order (`ordered_drawables`), matching
/// upstream hit ordering so enclosing viewports receive diagonal deltas before
/// inner views while single-axis deltas chain cleanly.
fn dispatch_scroll_artboard(
  board : Board,
  frame : Frame,
  scrolls : Array[ScrollState],
  scroll_bars : Array[ScrollBarState],
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  parent_transform : Matrix,
  parent_masks : Array[ClipPath],
  is_root : Bool,
  origin_override : (Double, Double)?,
  world_pt : Point,
  world_delta : Point,
  now : Double,
  size_override? : (Double, Double),
  lists~ : Array[ComponentListState] = [],
  lists_by_id~ : Map[Int32, Int32] = Map([]),
  parent_is_ltr~ : Bool = true,
  layout_anim~ : LayoutAnimState? = None,
) -> Bool {
  let collapsed = frame.compute_collapsed()
  let (w, h) = resolve_artboard_own_size(
    frame,
    is_root,
    size_override,
    nested,
    nested_by_id,
    collapsed,
    board.media,
    lists,
    lists_by_id,
    parent_is_ltr,
  )
  let (ox, oy) = match origin_override {
    Some(pair) => pair
    None => (frame.num(0, 11, 0), frame.num(0, 12, 0))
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
  let effective_masks = parent_masks.copy()
  if !is_root && w > 0.0 && h > 0.0 && frame.num(0, 196, 1) != 0 {
    effective_masks.push(clip_rect(w, h, bg_transform))
  }
  let layout = frame.solve_layout(
    w,
    h,
    nested,
    nested_by_id,
    collapsed~,
    media=board.media,
    scroll=scrolls,
    scroll_bars~,
    lists~,
    lists_by_id~,
    parent_is_ltr~,
    anim=layout_anim,
  )
  let overrides = frame.solve_constraints(worlds=layout.transforms, collapsed~)
  frame.solve_list_constraints(layout, overrides, collapsed, lists)

  // 1. Keep routing to a latched scroll view in this board until it goes idle.
  for s in scrolls {
    if s.scrolling {
      if s.is_active_in_frame(frame, layout, collapsed) &&
        s.wheel_enabled(frame) {
        guard world_delta_to_content_space(
            frame,
            s.spec.content,
            content_transform,
            overrides,
            world_delta,
          )
          is Some(local_d) else {
          s.scrolling = false
          s.idle_seconds = 0.0
          return false
        }
        if s.physics.running() {
          s.physics.reset(now)
        }
        s.idle_seconds = 0.0
        ignore(s.scroll_by(frame, layout, local_d.x, local_d.y))
        return true
      } else {
        s.scrolling = false
        s.idle_seconds = 0.0
      }
    }
  }

  // 2. If a nested artboard or list row holds an active latched gesture, route directly.
  for inst in nested {
    let id = inst.spec.id
    if is_collapsed(collapsed, id) ||
      layout.hidden.contains(id) ||
      frame.is_hidden_in_chain(id) {
      continue
    }
    if has_active_scroll_gesture_tree(
        inst.scrolls,
        inst.nested,
        lists=inst.lists,
      ) {
      let masks = frame.layout_masks(
        id, content_transform, effective_masks, overrides, layout,
      )
      let (nested_world, _) = frame.world_with(id, content_transform, overrides)
      let child_masks = frame.ancestor_masks(
        id, content_transform, masks, overrides,
      )
      let (child_transform, child_origin, child_size) = resolve_nested_host_transform(
        frame, id, inst, nested_world, layout,
      )
      if dispatch_scroll_artboard(
          inst.board,
          inst.frame,
          inst.scrolls,
          inst.scroll_bars,
          inst.nested,
          inst.nested_by_id,
          child_transform,
          child_masks,
          false,
          child_origin,
          world_pt,
          world_delta,
          now,
          size_override?=child_size,
          lists=inst.lists,
          lists_by_id=inst.lists_by_id,
          layout_anim=inst.active_layout_anim(),
        ) {
        return true
      }
    }
  }
  for list_state in lists {
    let id = list_state.spec.id
    if is_collapsed(collapsed, id) ||
      layout.hidden.contains(id) ||
      frame.is_hidden_in_chain(id) {
      continue
    }
    for row_idx, row_opt in list_state.rows {
      guard row_opt is Some(row) else { continue }
      let inst = row.inst
      if has_active_scroll_gesture_tree(
          inst.scrolls,
          inst.nested,
          lists=inst.lists,
        ) {
        let masks = frame.layout_masks(
          id, content_transform, effective_masks, overrides, layout,
        )
        let (list_world, _) = frame.world_with(id, content_transform, overrides)
        let list_masks = frame.ancestor_masks(
          id, content_transform, masks, overrides,
        )
        let (child_transform, child_size, row_ltr) = resolve_list_row_transform(
          id, row_idx, inst, list_world, layout,
        )
        if dispatch_scroll_artboard(
            inst.board,
            inst.frame,
            inst.scrolls,
            inst.scroll_bars,
            inst.nested,
            inst.nested_by_id,
            child_transform,
            list_masks,
            false,
            None,
            world_pt,
            world_delta,
            now,
            size_override?=child_size,
            lists=inst.lists,
            lists_by_id=inst.lists_by_id,
            parent_is_ltr=row_ltr,
            layout_anim=inst.active_layout_anim(),
          ) {
          return true
        }
      }
    }
  }

  // 3. Try hosted nested artboards and mounted list rows BEFORE enclosing
  // viewports on this board, matching upstream DrawableProxy hit ordering
  // (children are visited ahead of their enclosing LayoutComponent's proxy).
  // Visit list rows top-first (`ordered_list_row_indices` reversed) and clip
  // against ancestor layout masks so clipped or hidden rows cannot steal input.
  let drawables = frame.ordered_drawables(board.order)
  for i = drawables.length() - 1; i >= 0; i = i - 1 {
    let id = drawables[i]
    if is_collapsed(collapsed, id) ||
      layout.hidden.contains(id) ||
      frame.is_hidden_in_chain(id) {
      continue
    }
    let kind = frame.objects[id].kind
    if kind == 92 || kind == 451 || kind == 452 {
      guard nested_by_id.get(id) is Some(idx) else { continue }
      let inst = nested[idx]
      let masks = frame.layout_masks(
        id, content_transform, effective_masks, overrides, layout,
      )
      let child_masks = frame.ancestor_masks(
        id, content_transform, masks, overrides,
      )
      if !point_in_masks(world_pt, child_masks) {
        continue
      }
      let (nested_world, _) = frame.world_with(id, content_transform, overrides)
      let (child_transform, child_origin, child_size) = resolve_nested_host_transform(
        frame, id, inst, nested_world, layout,
      )
      if dispatch_scroll_artboard(
          inst.board,
          inst.frame,
          inst.scrolls,
          inst.scroll_bars,
          inst.nested,
          inst.nested_by_id,
          child_transform,
          child_masks,
          false,
          child_origin,
          world_pt,
          world_delta,
          now,
          size_override?=child_size,
          lists=inst.lists,
          lists_by_id=inst.lists_by_id,
          layout_anim=inst.active_layout_anim(),
        ) {
        return true
      }
    } else if kind == 559 {
      guard lists_by_id.get(id) is Some(lidx) else { continue }
      let list_state = lists[lidx]
      if list_state.rows.is_empty() {
        continue
      }
      let masks = frame.layout_masks(
        id, content_transform, effective_masks, overrides, layout,
      )
      let list_masks = frame.ancestor_masks(
        id, content_transform, masks, overrides,
      )
      if !point_in_masks(world_pt, list_masks) {
        continue
      }
      let (list_world, _) = frame.world_with(id, content_transform, overrides)
      let order = ordered_list_row_indices(list_state, None)
      for k = order.length() - 1; k >= 0; k = k - 1 {
        let row_idx = order[k]
        guard list_state.rows[row_idx] is Some(row) else { continue }
        if layout.list_row_hidden.contains((id, row_idx)) {
          continue
        }
        let inst = row.inst
        let (child_transform, child_size, row_ltr) = resolve_list_row_transform(
          id, row_idx, inst, list_world, layout,
        )
        if dispatch_scroll_artboard(
            inst.board,
            inst.frame,
            inst.scrolls,
            inst.scroll_bars,
            inst.nested,
            inst.nested_by_id,
            child_transform,
            list_masks,
            false,
            None,
            world_pt,
            world_delta,
            now,
            size_override?=child_size,
            lists=inst.lists,
            lists_by_id=inst.lists_by_id,
            parent_is_ltr=row_ltr,
            layout_anim=inst.active_layout_anim(),
          ) {
          return true
        }
      }
    }
  }

  // 4. Fall back to scroll viewports owned directly by this artboard (root
  // viewport 0 first, then LayoutComponent viewports in draw order so
  // same-board enclosing viewports keep upstream diagonal/chaining behavior).
  if try_wheel_on_viewport(
      frame,
      scrolls,
      nested,
      0,
      bg_transform,
      content_transform,
      effective_masks,
      overrides,
      layout,
      collapsed,
      w,
      h,
      world_pt,
      world_delta,
      now,
      lists~,
    ) {
    return true
  }
  for id in drawables {
    if is_collapsed(collapsed, id) ||
      layout.hidden.contains(id) ||
      frame.is_hidden_in_chain(id) {
      continue
    }
    if frame.objects[id].kind == 409 &&
      try_wheel_on_viewport(
        frame,
        scrolls,
        nested,
        id,
        bg_transform,
        content_transform,
        effective_masks,
        overrides,
        layout,
        collapsed,
        w,
        h,
        world_pt,
        world_delta,
        now,
        lists~,
      ) {
      return true
    }
  }
  false
}

///|
/// Clear pressed pointer state across this board and all nested artboards once
/// a scroll drag crosses its threshold so releasing never fires a click.
fn clear_pressed_tree(
  pointer_state : PointerState,
  nested : Array[NestedInstance],
  lists~ : Array[ComponentListState] = [],
) -> Unit {
  pointer_state.pressed.clear()
  for inst in nested {
    clear_pressed_tree(inst.pointer_state, inst.nested, lists=inst.lists)
  }
  for list_state in lists {
    for row_opt in list_state.rows {
      if row_opt is Some(row) {
        clear_pressed_tree(
          row.inst.pointer_state,
          row.inst.nested,
          lists=row.inst.lists,
        )
      }
    }
  }
}

///|
/// Advance wheel idle timers, running scroll physics, and paused-pointer
/// velocity clearing on one artboard, matching `ScrollConstraint::advanceComponent`.
fn advance_scroll_artboard(
  frame : Frame,
  media : Media,
  scrolls : Array[ScrollState],
  scroll_bars : Array[ScrollBarState],
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  dt : Double,
  now : Double,
  new_frame : Bool,
  size_override? : (Double, Double),
  lists~ : Array[ComponentListState] = [],
  lists_by_id~ : Map[Int32, Int32] = Map([]),
  parent_is_ltr~ : Bool = true,
  layout_anim~ : LayoutAnimState? = None,
) -> Unit {
  for s in scrolls {
    s.adopt_pose_offsets(frame)
  }
  if !new_frame || !dt.is_finite() || dt < 0.0 {
    return
  }
  let mut any_work = false
  for s in scrolls {
    if s.scrolling || s.dragging || s.scrollbar_dragging || s.physics.running() {
      any_work = true
      break
    }
  }
  if !any_work {
    return
  }
  let (w, h) = match size_override {
    Some(sz) => sz
    None => (frame.num(0, 7, 0), frame.num(0, 8, 0))
  }
  let collapsed = frame.compute_collapsed()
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
  for s in scrolls {
    let active = s.is_active_in_frame(frame, layout, collapsed)
    if !active {
      if s.scrolling {
        s.physics.reset(now)
        s.scrolling = false
        s.idle_seconds = 0.0
      }
      continue
    }
    if s.scrolling {
      s.idle_seconds += dt
      if s.idle_seconds >= SCROLL_IDLE_SECONDS {
        if s.snap(frame) || s.is_overscrolled(frame, layout) {
          s.prime_physics(frame, now)
          s.start_physics(frame, layout, collapsed, lists~, lists_by_id~)
        }
        s.scrolling = false
        s.idle_seconds = 0.0
      }
    }
    if s.physics.running() {
      let (nx, ny) = s.physics.advance(dt, now)
      if s.constrains_x(frame) && nx.is_finite() {
        s.offset_x = nx
      }
      if s.constrains_y(frame) && ny.is_finite() {
        s.offset_y = ny
      }
    }
    let has_moved = s.offset_x != s.last_frame_x || s.offset_y != s.last_frame_y
    if (s.scrollbar_dragging || s.dragging || s.scrolling) && !has_moved {
      s.physics.clear_velocity()
    }
    s.last_frame_x = s.offset_x
    s.last_frame_y = s.offset_y
    // Mirror `StateMachineInstance::advanceAndApply`'s second-pass
    // `advanceInternal(0.0f)` (without NewFrame): completes same-frame snap
    // landing when the velocity phase stops and applies overscroll braking.
    if s.physics.running() {
      let (nx, ny) = s.physics.advance(0.0, now)
      if s.constrains_x(frame) && nx.is_finite() {
        s.offset_x = nx
      }
      if s.constrains_y(frame) && ny.is_finite() {
        s.offset_y = ny
      }
    }
    s.sync_metrics_to_pose(frame, layout)
  }
}

///|
/// Advance scroll state across an artboard, its nested artboards, and list rows.
fn advance_nested_scrolls(
  parent_frame : Frame,
  parent_media : Media,
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  parent_scrolls : Array[ScrollState],
  parent_bars : Array[ScrollBarState],
  dt : Double,
  now : Double,
  new_frame : Bool,
  size_override? : (Double, Double),
  lists~ : Array[ComponentListState] = [],
  lists_by_id~ : Map[Int32, Int32] = Map([]),
  parent_is_ltr~ : Bool = true,
  layout_anim~ : LayoutAnimState? = None,
) -> Unit {
  advance_scroll_artboard(
    parent_frame,
    parent_media,
    parent_scrolls,
    parent_bars,
    nested,
    nested_by_id,
    dt,
    now,
    new_frame,
    size_override?,
    lists~,
    lists_by_id~,
    parent_is_ltr~,
    layout_anim~,
  )
  // Why: a zero-length advance still reaches running physics (see
  // ElasticAxisHelper::advance), so nested boards are visited for dt == 0 too.
  if (nested.is_empty() && lists.is_empty()) ||
    !new_frame ||
    !dt.is_finite() ||
    dt < 0.0 {
    return
  }
  let (w, h) = match size_override {
    Some(sz) => sz
    None => (parent_frame.num(0, 7, 0), parent_frame.num(0, 8, 0))
  }
  let collapsed = parent_frame.compute_collapsed()
  let layout = parent_frame.solve_layout(
    w,
    h,
    nested,
    nested_by_id,
    collapsed~,
    media=parent_media,
    scroll=parent_scrolls,
    scroll_bars=parent_bars,
    lists~,
    lists_by_id~,
    parent_is_ltr~,
    anim=layout_anim,
  )
  for inst in nested {
    if is_collapsed(collapsed, inst.spec.id) {
      continue
    }
    let child_size : (Double, Double)? = match
      parent_frame.objects[inst.spec.id].kind {
      452 => layout.nested_sizes.get(inst.spec.id)
      451 =>
        if parent_frame.num(inst.spec.id, 538, 0.0).to_int() == 7 {
          let pid = int_field(parent_frame.objects[inst.spec.id], 5, 0)
          match layout.boxes.get(pid) {
            Some((_, _, bw, bh)) => Some((bw, bh))
            None => None
          }
        } else {
          None
        }
      _ => None
    }
    advance_nested_scrolls(
      inst.frame,
      inst.board.media,
      inst.nested,
      inst.nested_by_id,
      inst.scrolls,
      inst.scroll_bars,
      dt,
      now,
      new_frame,
      size_override?=child_size,
      lists=inst.lists,
      lists_by_id=inst.lists_by_id,
      layout_anim=inst.active_layout_anim(),
    )
  }
  for list_state in lists {
    let host_id = list_state.spec.id
    if is_collapsed(collapsed, host_id) {
      continue
    }
    for row_idx, row_opt in list_state.rows {
      guard row_opt is Some(row) else { continue }
      let row_size : (Double, Double)? = match
        layout.list_row_boxes.get((host_id, row_idx)) {
        Some((_, _, bw, bh)) => Some((bw, bh))
        None => None
      }
      let row_ltr = layout.list_row_ltr.get((host_id, row_idx)).unwrap_or(true)
      advance_nested_scrolls(
        row.inst.frame,
        row.inst.board.media,
        row.inst.nested,
        row.inst.nested_by_id,
        row.inst.scrolls,
        row.inst.scroll_bars,
        dt,
        now,
        new_frame,
        size_override?=row_size,
        lists=row.inst.lists,
        lists_by_id=row.inst.lists_by_id,
        parent_is_ltr=row_ltr,
        layout_anim=row.inst.active_layout_anim(),
      )
    }
  }
}

///|
/// Handle thumb dragging and track clicks for ScrollBarConstraint (522),
/// matching `ThumbDraggableProxy`, `TrackDraggableProxy`, `dragThumb`, and
/// `hitTrack`. Returns `(handled, changed, suppress_click)`.
fn handle_scroll_bar_pointer(
  frame : Frame,
  scrolls : Array[ScrollState],
  bars : Array[ScrollBarState],
  nested : Array[NestedInstance],
  pointer_state : PointerState,
  bg_transform : Matrix,
  content_transform : Matrix,
  effective_masks : Array[ClipPath],
  overrides : Map[Int32, Matrix],
  layout : LayoutSolution,
  collapsed : Array[Bool],
  w : Double,
  h : Double,
  world_pt : Point,
  action_kind : Int32,
  button : Int32,
  now : Double,
  lists~ : Array[ComponentListState] = [],
) -> (Bool, Bool, Bool) {
  if bars.is_empty() {
    return (false, false, false)
  }
  let mut handled = false
  let mut changed = false
  let mut suppress_click = false
  match action_kind {
    2 =>
      if button == 0 {
        for bar in bars {
          bar.dragging_thumb = false
          guard scrolls.get(bar.spec.scroll_index) is Some(target) else {
            continue
          }
          if !bar.is_active_in_frame(frame, layout, collapsed) ||
            !target.is_active_in_frame(frame, layout, collapsed) {
            continue
          }
          // Prefer thumb hit over track hit so dragging the thumb starts at
          // the current offset without jumping via hitTrack.
          if hit_scroll_box(
              frame,
              bar.spec.thumb,
              bg_transform,
              content_transform,
              effective_masks,
              overrides,
              layout,
              w,
              h,
              world_pt,
            ) {
            if world_to_node_space(
                frame,
                bar.spec.track,
                bg_transform,
                content_transform,
                overrides,
                world_pt,
              )
              is Some(local_p) {
              bar.dragging_thumb = true
              bar.last_x = local_p.x
              bar.last_y = local_p.y
              target.scrolling = false
              target.idle_seconds = 0.0
              target.dragging = false
              target.drag_started = false
              target.scrollbar_dragging = true
              target.last_frame_x = target.offset_x
              target.last_frame_y = target.offset_y
              target.physics.reset(now)
              target.physics.accumulate(0.0, 0.0, now)
              target.sync_metrics_to_pose(frame, layout)
              handled = true
              break
            }
          } else if hit_scroll_box(
              frame,
              bar.spec.track,
              bg_transform,
              content_transform,
              effective_masks,
              overrides,
              layout,
              w,
              h,
              world_pt,
            ) {
            if world_to_node_space(
                frame,
                bar.spec.track,
                bg_transform,
                content_transform,
                overrides,
                world_pt,
              )
              is Some(local_p) {
              let (inner_w, inner_h, thumb_w, thumb_h, pad_l, pad_t) = bar.track_metrics(
                frame, layout, target,
              )
              let (max_x, max_y) = target.max_offsets(frame, layout)
              let prev_x = target.offset_x
              let prev_y = target.offset_y
              target.scrolling = false
              target.idle_seconds = 0.0
              target.physics.reset(now)
              if bar.constrains_x(frame) {
                let range_x = inner_w - thumb_w
                if range_x > 0.0 && max_x < 0.0 {
                  target.offset_x = clamp_scroll_offset(
                    (local_p.x - pad_l) / range_x * max_x,
                    max_x,
                  )
                }
              }
              if bar.constrains_y(frame) {
                let range_y = inner_h - thumb_h
                if range_y > 0.0 && max_y < 0.0 {
                  target.offset_y = clamp_scroll_offset(
                    (local_p.y - pad_t) / range_y * max_y,
                    max_y,
                  )
                }
              }
              target.sync_metrics_to_pose(frame, layout)
              handled = true
              if target.offset_x != prev_x || target.offset_y != prev_y {
                changed = true
              }
              break
            }
          }
        }
      }
    4 =>
      for bar in bars {
        if !bar.dragging_thumb {
          continue
        }
        guard scrolls.get(bar.spec.scroll_index) is Some(target) else {
          bar.dragging_thumb = false
          continue
        }
        if !bar.is_active_in_frame(frame, layout, collapsed) ||
          !target.is_active_in_frame(frame, layout, collapsed) {
          bar.dragging_thumb = false
          target.scrollbar_dragging = false
          continue
        }
        guard world_to_node_space(
            frame,
            bar.spec.track,
            bg_transform,
            content_transform,
            overrides,
            world_pt,
          )
          is Some(local_p) else {
          continue
        }
        let dx = local_p.x - bar.last_x
        let dy = local_p.y - bar.last_y
        bar.last_x = local_p.x
        bar.last_y = local_p.y
        let (inner_w, inner_h, thumb_w, thumb_h, _, _) = bar.track_metrics(
          frame, layout, target,
        )
        let (max_x, max_y) = target.max_offsets(frame, layout)
        let prev_x = target.offset_x
        let prev_y = target.offset_y
        if bar.constrains_x(frame) {
          let range_x = inner_w - thumb_w
          if range_x > 0.0 && max_x < 0.0 {
            let thumb_off = target.offset_x / max_x * range_x + dx
            target.offset_x = clamp_scroll_offset(
              thumb_off / range_x * max_x,
              max_x,
            )
          }
        }
        if bar.constrains_y(frame) {
          let range_y = inner_h - thumb_h
          if range_y > 0.0 && max_y < 0.0 {
            let thumb_off = target.offset_y / max_y * range_y + dy
            target.offset_y = clamp_scroll_offset(
              thumb_off / range_y * max_y,
              max_y,
            )
          }
        }
        target.physics.accumulate(
          target.offset_x - prev_x,
          target.offset_y - prev_y,
          now,
        )
        target.sync_metrics_to_pose(frame, layout)
        clear_pressed_tree(pointer_state, nested, lists~)
        handled = true
        suppress_click = true
        if target.offset_x != prev_x || target.offset_y != prev_y {
          changed = true
        }
        break
      }
    3 | 1 =>
      if action_kind == 1 || button == 0 {
        for bar in bars {
          if !bar.dragging_thumb {
            continue
          }
          bar.dragging_thumb = false
          if scrolls.get(bar.spec.scroll_index) is Some(target) {
            target.scrollbar_dragging = false
            // Scrollbar release clears velocity immediately — never flings.
            target.physics.clear_velocity()
            target.sync_metrics_to_pose(frame, layout)
          }
          handled = true
          suppress_click = true
        }
      }
    _ => ()
  }
  (handled, changed, suppress_click)
}

///|
/// Process pointer drag for scrollbars and scroll constraints on one artboard.
/// Returns `(scroll_changed, suppress_click)`.
fn handle_scroll_pointer(
  frame : Frame,
  scrolls : Array[ScrollState],
  scroll_bars : Array[ScrollBarState],
  nested : Array[NestedInstance],
  pointer_state : PointerState,
  bg_transform : Matrix,
  content_transform : Matrix,
  effective_masks : Array[ClipPath],
  overrides : Map[Int32, Matrix],
  layout : LayoutSolution,
  collapsed : Array[Bool],
  w : Double,
  h : Double,
  world_pt : Point,
  action_kind : Int32,
  button : Int32,
  now : Double,
  lists~ : Array[ComponentListState] = [],
  lists_by_id~ : Map[Int32, Int32] = Map([]),
) -> (Bool, Bool) {
  let (bar_handled, bar_changed, bar_suppressed) = handle_scroll_bar_pointer(
    frame,
    scrolls,
    scroll_bars,
    nested,
    pointer_state,
    bg_transform,
    content_transform,
    effective_masks,
    overrides,
    layout,
    collapsed,
    w,
    h,
    world_pt,
    action_kind,
    button,
    now,
    lists~,
  )
  if bar_handled {
    return (bar_changed, bar_suppressed)
  }
  if scrolls.is_empty() {
    return (false, false)
  }
  let mut changed = false
  let mut suppress_click = false
  match action_kind {
    // pointerDown (2): primary button starts drag tracking and primes physics.
    2 =>
      if button == 0 {
        for s in scrolls {
          s.dragging = false
          s.drag_started = false
          if !s.is_active_in_frame(frame, layout, collapsed) ||
            !s.interactive(frame) {
            continue
          }
          if !hit_scroll_box(
              frame,
              s.spec.viewport,
              bg_transform,
              content_transform,
              effective_masks,
              overrides,
              layout,
              w,
              h,
              world_pt,
            ) {
            continue
          }
          if world_to_node_space(
              frame,
              s.spec.content,
              bg_transform,
              content_transform,
              overrides,
              world_pt,
            )
            is Some(local_p) {
            s.scrolling = false
            s.idle_seconds = 0.0
            s.dragging = true
            s.drag_started = false
            s.last_x = local_p.x
            s.last_y = local_p.y
            s.prime_physics(frame, now)
            s.sync_metrics_to_pose(frame, layout)
          }
        }
      }
    // pointerMove (4): apply drag deltas once threshold is exceeded.
    4 =>
      for i = scrolls.length() - 1; i >= 0; i = i - 1 {
        let s = scrolls[i]
        if !s.dragging {
          continue
        }
        if !s.is_active_in_frame(frame, layout, collapsed) ||
          !s.interactive(frame) {
          s.dragging = false
          s.drag_started = false
          s.physics.reset(now)
          continue
        }
        guard world_to_node_space(
            frame,
            s.spec.content,
            bg_transform,
            content_transform,
            overrides,
            world_pt,
          )
          is Some(local_p) else {
          continue
        }
        let dx = local_p.x - s.last_x
        let dy = local_p.y - s.last_y
        if !s.drag_started {
          let th = s.threshold(frame)
          let dir = s.direction(frame)
          let crossed = match dir {
            0 => dx.abs() > th
            1 => dy.abs() > th
            _ => (dx * dx + dy * dy).sqrt() > th
          }
          if !crossed {
            continue
          }
          s.drag_started = true
          // Claim this drag exclusively on the artboard so enclosing scroll
          // views do not also drag on diagonal moves.
          for j, other in scrolls {
            if j != i {
              other.dragging = false
              other.drag_started = false
              other.physics.reset(now)
            }
          }
          clear_pressed_tree(pointer_state, nested, lists~)
        }
        s.last_x = local_p.x
        s.last_y = local_p.y
        if s.drag_view(frame, layout, dx, dy, now) {
          changed = true
        }
        suppress_click = true
        break
      }
    // pointerUp (3) or pointerExit/cancel (1): end drag and run release physics.
    3 | 1 =>
      if action_kind == 1 || button == 0 {
        for s in scrolls {
          if !s.dragging {
            continue
          }
          let was_dragged = s.drag_started
          s.dragging = false
          s.drag_started = false
          if action_kind == 1 {
            // Cancelled drag discards release velocity while letting bounds
            // and snap settle (`DraggableConstraintListenerGroup::cancelPointer`).
            s.physics.prepare(s.direction(frame), now)
          }
          if was_dragged {
            suppress_click = true
            if s.is_active_in_frame(frame, layout, collapsed) {
              let prev_x = s.offset_x
              let prev_y = s.offset_y
              s.start_physics(frame, layout, collapsed, lists~, lists_by_id~)
              if s.offset_x != prev_x || s.offset_y != prev_y {
                changed = true
              }
            }
          } else {
            s.physics.reset(now)
            s.sync_metrics_to_pose(frame, layout)
          }
        }
      }
    _ => ()
  }
  (changed, suppress_click)
}
