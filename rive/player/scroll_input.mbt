///|
fn ScrollState::can_consume(
  self : ScrollState,
  f : Frame,
  sol : LayoutSolution,
  dx : Double,
  dy : Double,
) -> Bool {
  guard self.wheel_enabled(f) else { return false }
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
/// Why: only a pointer drag accumulates velocity, and only an elastic drag
/// can pull beyond a finite content edge. Wheel deltas always clamp.
fn ScrollState::scroll_by(
  self : ScrollState,
  f : Frame,
  sol : LayoutSolution,
  dx : Double,
  dy : Double,
  drag_time? : Double,
) -> Bool {
  let mult = self.drag_multiplier(f)
  let sx = dx * mult
  let sy = dy * mult
  let prev_x = self.offset_x
  let prev_y = self.offset_y
  if drag_time is Some(now) {
    self.physics.accumulate(sx, sy, now)
  }
  if self.constrains_x(f) {
    self.offset_x += sx
  }
  if self.constrains_y(f) {
    self.offset_y += sy
  }
  if drag_time is None || !(self.physics.kind is PhysicsElastic(_, _, _)) {
    let (max_x, max_y) = self.max_offsets(f, sol)
    self.clamp_offsets(f, max_x, max_y)
  }
  self.sync_metrics_to_pose(f, sol)
  self.offset_x != prev_x || self.offset_y != prev_y
}

///|
fn ScrollState::clamp_offsets(
  self : ScrollState,
  f : Frame,
  max_x : Double,
  max_y : Double,
) -> Unit {
  if self.constrains_x(f) && !self.loops_x(f) {
    self.offset_x = clamp_scroll_offset(self.offset_x, max_x)
  }
  if self.constrains_y(f) && !self.loops_y(f) {
    self.offset_y = clamp_scroll_offset(self.offset_y, max_y)
  }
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
      self.stop_wheel()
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
      self.stop_wheel()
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
  scene : Scene,
) -> Unit {
  let (_, _, cw, ch, max_x, max_y) = self.extents(f, sol)
  let (points_x, points_y) = self.collect_snap_points(f, sol, collapsed, scene)
  // Why: only an elastic axis has work left for a later frame. A clamped
  // release settles immediately, before snapping to its nearest child.
  if self.physics.kind is PhysicsElastic(_, _, _) {
    let (min_x, min_y) = self.min_offsets(f)
    if self.physics.helper_x is Some(x) {
      x.run(
        self.physics.accel_x,
        max_x,
        min_x,
        self.offset_x,
        points_x,
        content_size=cw,
      )
    }
    if self.physics.helper_y is Some(y) {
      y.run(
        self.physics.accel_y,
        max_y,
        min_y,
        self.offset_y,
        points_y,
        content_size=ch,
      )
    }
  } else {
    if self.physics.kind is PhysicsClamped {
      self.clamp_offsets(f, max_x, max_y)
    }
    let lx = self.loops_x(f)
    let ly = self.loops_y(f)
    if self.constrains_x(f) && (lx || max_x < 0.0) && !points_x.is_empty() {
      self.offset_x = nearest_snap_offset(
        self.offset_x,
        max_x,
        points_x,
        content_size=cw,
        loops=lx,
      )
    }
    if self.constrains_y(f) && (ly || max_y < 0.0) && !points_y.is_empty() {
      self.offset_y = nearest_snap_offset(
        self.offset_y,
        max_y,
        points_y,
        content_size=ch,
        loops=ly,
      )
    }
  }
  self.sync_metrics_to_pose(f, sol)
}

///|
fn invert_linear_delta(m : Matrix, delta : Point) -> Point? {
  let det = matrix_det(m)
  guard pointer_invertible(det) else { return None }
  let inv = 1.0 / det
  Some(
    pt(
      (m.d * delta.x - m.c * delta.y) * inv,
      (-m.b * delta.x + m.a * delta.y) * inv,
    ),
  )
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
fn Scene::has_active_gesture(self : Scene) -> Bool {
  self.scrolls.any(s => s.scrolling) ||
  self.any_child(inst => inst.scene.has_active_gesture())
}

///|
fn Scene::clear_scroll_gestures(self : Scene, keep_id~ : Int32 = -1) -> Unit {
  for s in self.scrolls {
    if s.spec.id != keep_id {
      s.stop_wheel()
    }
  }
  self.each_child((inst, _) => inst.scene.clear_scroll_gestures())
}

///|
fn HitTest::try_wheel(
  hit : HitTest,
  viewport_id : Int32,
  world_delta : Point,
  now : Double,
) -> Bool {
  let { frame, scene, layout, collapsed, content_transform, overrides, .. } = hit.setup
  let mut tested_hit = false
  for s in scene.scrolls {
    guard s.spec.viewport == viewport_id &&
      s.is_active_in_frame(frame, layout, collapsed) else {
      continue
    }
    if !tested_hit {
      guard hit.box_hit(viewport_id) else { return false }
      tested_hit = true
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
      scene.clear_scroll_gestures(keep_id=s.spec.id)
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
fn Scene::dispatch_scroll(
  self : Scene,
  place : Placement,
  parent_masks : Array[ClipPath],
  world_pt : Point,
  world_delta : Point,
  now : Double,
) -> Bool {
  let { scrolls, nested, nested_by_id, lists, lists_by_id, .. } = self
  let setup = self.setup(place)
  let hit = setup.hit_test(parent_masks, world_pt)
  let { frame, layout, overrides, collapsed, content_transform, .. } = setup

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
          s.stop_wheel()
          return false
        }
        if s.physics.running() {
          s.physics.reset(now)
        }
        s.idle_seconds = 0.0
        ignore(s.scroll_by(frame, layout, local_d.x, local_d.y))
        return true
      } else {
        s.stop_wheel()
      }
    }
  }

  fn scroll_child(inst : NestedInstance, latched : Bool) -> Bool {
    let id = inst.spec.id
    let child_masks = hit.masks(id)
    // Why: a latched wheel gesture keeps its destination beyond the mesh
    // and parent clip. Only a new gesture needs a visible patch.
    if !latched && !point_in_masks(world_pt, child_masks) {
      return false
    }
    let (world, _) = frame.world_with(id, content_transform, overrides)
    let child = resolve_nested_host_transform(frame, id, inst, world, layout)
    let (pointer, delta, inner_masks) = match
      frame.nested_pointer(
        id,
        inst,
        self.media,
        content_transform,
        overrides,
        child.size,
        child.origin,
        world_pt,
        delta=world_delta,
      ) {
      Direct => (world_pt, world_delta, child_masks)
      ThroughMesh(position~, delta~, inside~) if inside || latched =>
        (child.transform.apply(position), child.transform.apply_dir(delta), [])
      ThroughMesh(..) | Undrawn => return false
    }
    inst.scene.dispatch_scroll(child, inner_masks, pointer, delta, now)
  }

  fn scroll_row(
    id : Int32,
    row_idx : Int32,
    inst : NestedInstance,
    list_masks : Array[ClipPath],
    list_world : Matrix,
  ) -> Bool {
    let child = resolve_list_row_transform(
      id, row_idx, inst, list_world, layout,
    )
    inst.scene.dispatch_scroll(child, list_masks, world_pt, world_delta, now)
  }

  // 2. If a nested artboard or list row holds an active latched gesture, route directly.
  for inst in nested {
    let id = inst.spec.id
    if node_hidden_in_artboard(frame, layout, collapsed, id) {
      continue
    }
    if inst.scene.has_active_gesture() && scroll_child(inst, true) {
      return true
    }
  }
  for list_state in lists {
    let id = list_state.spec.id
    if node_hidden_in_artboard(frame, layout, collapsed, id) {
      continue
    }
    for row_idx, row_opt in list_state.rows {
      guard row_opt is Some(row) else { continue }
      let inst = row.inst
      if inst.scene.has_active_gesture() {
        let (list_world, _) = frame.world_with(id, content_transform, overrides)
        let list_masks = hit.masks(id)
        if scroll_row(id, row_idx, inst, list_masks, list_world) {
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
  let drawables = frame.ordered_drawables(self.order)
  for i = drawables.length() - 1; i >= 0; i = i - 1 {
    let id = drawables[i]
    if node_hidden_in_artboard(frame, layout, collapsed, id) {
      continue
    }
    let kind = frame.objects[id].kind
    if is_nested_host_kind(kind) {
      if nested_by_id.get(id) is Some(idx) && scroll_child(nested[idx], false) {
        return true
      }
    } else if kind == 559 {
      guard lists_by_id.get(id) is Some(lidx) else { continue }
      let list_state = lists[lidx]
      if list_state.rows.is_empty() {
        continue
      }
      let list_masks = hit.masks(id)
      guard point_in_masks(world_pt, list_masks) else { continue }
      let (list_world, _) = frame.world_with(id, content_transform, overrides)
      let order = ordered_list_row_indices(list_state, None)
      for k = order.length() - 1; k >= 0; k = k - 1 {
        let row_idx = order[k]
        guard list_state.rows[row_idx] is Some(row) else { continue }
        if layout.list_row_hidden.contains((id, row_idx)) {
          continue
        }
        if scroll_row(id, row_idx, row.inst, list_masks, list_world) {
          return true
        }
      }
    }
  }

  // 4. Fall back to scroll viewports owned directly by this artboard (root
  // viewport 0 first, then LayoutComponent viewports in draw order so
  // same-board enclosing viewports keep upstream diagonal/chaining behavior).
  if hit.try_wheel(0, world_delta, now) {
    return true
  }
  for id in drawables {
    if node_hidden_in_artboard(frame, layout, collapsed, id) {
      continue
    }
    if frame.objects[id].kind == 409 && hit.try_wheel(id, world_delta, now) {
      return true
    }
  }
  false
}

///|
/// Clear pressed pointer state across this board and all nested artboards once
/// a scroll drag crosses its threshold so releasing never fires a click.
fn Scene::clear_pressed(self : Scene) -> Unit {
  self.pointer_state.pressed.clear()
  self.each_child((inst, _) => inst.scene.clear_pressed())
}

///|
/// Advance wheel idle timers, running scroll physics, and paused-pointer
/// velocity clearing on one artboard, matching `ScrollConstraint::advanceComponent`.
fn Scene::advance_scroll(
  self : Scene,
  dt : Double,
  now : Double,
  new_frame : Bool,
  size : (Double, Double)?,
  ltr : Bool,
) -> Unit {
  let { frame, scrolls, .. } = self
  for s in scrolls {
    s.adopt_pose_offsets(frame)
  }
  if !new_frame || !dt.is_finite() || dt < 0.0 {
    return
  }
  guard scrolls.any(s => s.scroll_active()) else { return }
  let collapsed = frame.compute_collapsed()
  let layout = self.layout(
    frame.dimensions(size),
    collapsed,
    ltr,
    anim=self.active_layout_anim(),
  )
  for s in scrolls {
    let active = s.is_active_in_frame(frame, layout, collapsed)
    if !active {
      if s.scrolling {
        s.physics.reset(now)
        s.stop_wheel()
      }
      continue
    }
    if s.scrolling {
      s.idle_seconds += dt
      if s.idle_seconds >= SCROLL_IDLE_SECONDS {
        if s.snap(frame) || s.is_overscrolled(frame, layout) {
          s.prime_physics(frame, now)
          s.start_physics(frame, layout, collapsed, self)
        }
        s.stop_wheel()
      }
    }
    s.advance_physics(frame, dt, now)
    let has_moved = s.offset_x != s.last_frame_x || s.offset_y != s.last_frame_y
    if (s.scrollbar_dragging || !(s.drag is Idle) || s.scrolling) && !has_moved {
      s.physics.clear_velocity()
    }
    s.last_frame_x = s.offset_x
    s.last_frame_y = s.offset_y
    // Mirror `StateMachineInstance::advanceAndApply`'s second-pass
    // `advanceInternal(0.0f)` (without NewFrame): completes same-frame snap
    // landing when the velocity phase stops and applies overscroll braking.
    s.advance_physics(frame, 0.0, now)
    s.sync_metrics_to_pose(frame, layout)
  }
}

///|
/// Advance scroll state across an artboard, its nested artboards, and list rows.
fn Scene::advance_scrolls(
  self : Scene,
  dt : Double,
  now : Double,
  new_frame : Bool,
  size~ : (Double, Double)? = None,
  ltr~ : Bool = true,
) -> Unit {
  self.advance_scroll(dt, now, new_frame, size, ltr)
  // Why: a zero-length advance still reaches running physics. Solve again
  // after advancing this board so children see the new offsets.
  if (self.nested.is_empty() && self.lists.is_empty()) ||
    !new_frame ||
    !dt.is_finite() ||
    dt < 0 {
    return
  }
  let frame = self.frame
  let collapsed = frame.compute_collapsed()
  let layout = self.layout(
    frame.dimensions(size),
    collapsed,
    ltr,
    anim=self.active_layout_anim(),
  )
  for inst in self.nested {
    let id = inst.spec.id
    if !is_collapsed(collapsed, id) {
      inst.scene.advance_scrolls(
        dt,
        now,
        new_frame,
        size=frame.nested_size(id, layout),
      )
    }
  }
  for list in self.lists {
    let id = list.spec.id
    if is_collapsed(collapsed, id) {
      continue
    }
    for i, slot in list.rows {
      guard slot is Some(row) else { continue }
      let (size, ltr) = layout.row_slot((id, i))
      row.inst.scene.advance_scrolls(dt, now, new_frame, size~, ltr~)
    }
  }
}

///|
fn ScrollState::advance_physics(
  self : ScrollState,
  frame : Frame,
  dt : Double,
  now : Double,
) -> Unit {
  if self.physics.running() {
    let (x, y) = self.physics.advance(dt, now)
    if self.constrains_x(frame) && x.is_finite() {
      self.offset_x = x
    }
    if self.constrains_y(frame) && y.is_finite() {
      self.offset_y = y
    }
  }
}

///|
fn ThumbAxis::offset_at(
  self : ThumbAxis,
  current : Double,
  position : Double,
  last : Double?,
) -> Double {
  let { travel, limit, .. } = self
  guard self.enabled && travel > 0.0 && limit < 0.0 else { return current }
  let thumb = match last {
    Some(previous) => current / limit * travel + (position - previous)
    None => position - self.pad
  }
  clamp_scroll_offset(thumb / travel * limit, limit)
}

///|
/// A thumb drag keeps its grab offset. A track click jumps to the pointer.
/// Return (changed, suppress_click) only when a scrollbar owns this event.
fn HitTest::handle_scroll_bar_pointer(
  hit : HitTest,
  action_kind : Int32,
  button : Int32,
  now : Double,
  missing : Bool,
) -> (Bool, Bool)? {
  let { scene, frame, layout, collapsed, .. } = hit.setup
  let { scrolls, scroll_bars: bars, .. } = scene
  if action_kind == 1 || (action_kind == 3 && button == 0) {
    let mut released = false
    for bar in bars {
      guard bar.thumb_press is Some(_) else { continue }
      bar.clear_gesture()
      if scrolls.get(bar.spec.scroll_index) is Some(target) {
        target.scrollbar_dragging = false
        // Scrollbar release clears velocity immediately and never flings.
        target.physics.clear_velocity()
        target.sync_metrics_to_pose(frame, layout)
      }
      released = true
    }
    return if released { Some((false, true)) } else { None }
  }
  let dragging = action_kind == 4
  guard dragging || (action_kind == 2 && button == 0) else { return None }
  for bar in bars {
    if dragging {
      guard bar.thumb_press is Some(_) else { continue }
    } else {
      bar.clear_gesture()
      if missing {
        continue
      }
    }
    guard scrolls.get(bar.spec.scroll_index) is Some(target) else {
      bar.clear_gesture()
      continue
    }
    if !bar.is_active_in_frame(frame, layout, collapsed) ||
      !target.is_active_in_frame(frame, layout, collapsed) {
      if dragging {
        bar.clear_gesture()
        target.scrollbar_dragging = false
      }
      continue
    }
    let thumb_hit = !dragging && hit.box_hit(bar.spec.thumb)
    guard dragging || thumb_hit || hit.box_hit(bar.spec.track) else { continue }
    guard hit.node_space(bar.spec.track) is Some(track_point) else { continue }
    if thumb_hit {
      bar.thumb_press = Some(track_point)
      target.stop_wheel()
      target.drag = Idle
      target.scrollbar_dragging = true
      target.last_frame_x = target.offset_x
      target.last_frame_y = target.offset_y
      target.physics.reset(now)
      target.physics.accumulate(0.0, 0.0, now)
      target.sync_metrics_to_pose(frame, layout)
      return Some((false, false))
    }
    let (x, y) = bar.track_metrics(frame, layout, target)
    let prev_x = target.offset_x
    let prev_y = target.offset_y
    if !dragging {
      target.stop_wheel()
      target.physics.reset(now)
    }
    target.offset_x = x.offset_at(
      prev_x,
      track_point.x,
      bar.thumb_press.map(p => p.x),
    )
    target.offset_y = y.offset_at(
      prev_y,
      track_point.y,
      bar.thumb_press.map(p => p.y),
    )
    if dragging {
      bar.thumb_press = Some(track_point)
      target.physics.accumulate(
        target.offset_x - prev_x,
        target.offset_y - prev_y,
        now,
      )
    }
    target.sync_metrics_to_pose(frame, layout)
    if dragging {
      scene.clear_pressed()
    }
    return Some(
      (target.offset_x != prev_x || target.offset_y != prev_y, dragging),
    )
  }
  None
}

///|
/// Process pointer drag for scrollbars and scroll constraints on one artboard.
/// Returns `(scroll_changed, suppress_click)`.
fn HitTest::handle_scroll_pointer(
  hit : HitTest,
  action_kind : Int32,
  button : Int32,
  now : Double,
  missing~ : Bool = false,
) -> (Bool, Bool) {
  let { scene, frame, layout, collapsed, .. } = hit.setup
  let scrolls = scene.scrolls
  if hit.handle_scroll_bar_pointer(action_kind, button, now, missing)
    is Some(result) {
    return result
  }
  guard !scrolls.is_empty() else { return (false, false) }
  let mut changed = false
  let mut suppress_click = false
  match action_kind {
    // pointerDown (2): primary button starts drag tracking and primes physics.
    2 =>
      if button == 0 {
        for s in scrolls {
          s.drag = Idle
          guard !missing &&
            s.is_active_in_frame(frame, layout, collapsed) &&
            s.interactive(frame) else {
            continue
          }
          guard hit.box_hit(s.spec.viewport) else { continue }
          guard hit.node_space(s.spec.content) is Some(local_p) else {
            continue
          }
          s.stop_wheel()
          s.drag = Tracking(local_p)
          s.prime_physics(frame, now)
          s.sync_metrics_to_pose(frame, layout)
        }
      }
    // pointerMove (4): apply drag deltas once threshold is exceeded.
    4 =>
      for i = scrolls.length() - 1; i >= 0; i = i - 1 {
        let s = scrolls[i]
        let previous = match s.drag {
          Idle => continue
          Tracking(p) | Dragging(p) => p
        }
        if !s.is_active_in_frame(frame, layout, collapsed) ||
          !s.interactive(frame) {
          s.drag = Idle
          s.physics.reset(now)
          continue
        }
        guard hit.node_space(s.spec.content) is Some(local_p) else { continue }
        let dx = local_p.x - previous.x
        let dy = local_p.y - previous.y
        if s.drag is Tracking(_) {
          let th = s.threshold(frame)
          let dir = s.direction(frame)
          let crossed = match dir {
            0 => dx.abs() > th
            1 => dy.abs() > th
            _ => (dx * dx + dy * dy).sqrt() > th
          }
          guard crossed else { continue }
          // Claim this drag exclusively on the artboard so enclosing scroll
          // views do not also drag on diagonal moves.
          for j, other in scrolls {
            if j != i {
              other.drag = Idle
              other.physics.reset(now)
            }
          }
          scene.clear_pressed()
        }
        s.drag = Dragging(local_p)
        return (s.scroll_by(frame, layout, dx, dy, drag_time=now), true)
      }
    // pointerUp (3) or pointerExit/cancel (1): end drag and run release physics.
    3 | 1 =>
      if action_kind == 1 || button == 0 {
        for s in scrolls {
          if s.drag is Idle {
            continue
          }
          let was_dragged = s.drag is Dragging(_)
          s.drag = Idle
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
              s.start_physics(frame, layout, collapsed, scene)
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
