///|
fn scroll_box_rect(
  f : Frame,
  sol : LayoutSolution,
  id : Int32,
) -> (Double, Double, Double, Double) {
  match sol.boxes.get(id) {
    Some(b) => b
    None => (0.0, 0.0, f.num(id, 7, 0.0).max(0.0), f.num(id, 8, 0.0).max(0.0))
  }
}

///|
fn scroll_box_size(
  f : Frame,
  sol : LayoutSolution,
  id : Int32,
) -> (Double, Double) {
  let (_, _, w, h) = scroll_box_rect(f, sol, id)
  (w, h)
}

///|
fn scroll_viewport_is_ltr(f : Frame, id : Int32) -> Bool {
  let mut at = id
  let mut depth = 0
  while at >= 0 && depth < 128 {
    let dir = f.layout_field(at, 599)
    if dir == 2 {
      return false
    } else if dir == 1 {
      return true
    }
    if at == 0 {
      break
    }
    at = f.parents[at]
    depth += 1
  }
  true
}

///|
fn scroll_layout_padding(
  f : Frame,
  id : Int32,
  w : Double,
  h : Double,
) -> (Double, Double, Double, Double) {
  let sid = f.style_id_of(id)
  if sid < 0 {
    return (0.0, 0.0, 0.0, 0.0)
  }
  f.style_edges(sid, 512, 617).resolve(w, h, scroll_viewport_is_ltr(f, id))
}

///|
fn ScrollState::min_offsets(self : ScrollState, f : Frame) -> (Double, Double) {
  let min_x = if self.loops_x(f) { 1.0 / 0.0 } else { 0.0 }
  let min_y = if self.loops_y(f) { 1.0 / 0.0 } else { 0.0 }
  (min_x, min_y)
}

///|
/// Compute `(viewport_w, viewport_h, content_w, content_h, max_x, max_y)`
/// matching `ScrollConstraint::viewportWidth/Height`, `contentWidth/Height`,
/// and `maxOffsetX/Y`.
fn ScrollState::extents(
  self : ScrollState,
  f : Frame,
  sol : LayoutSolution,
) -> (Double, Double, Double, Double, Double, Double) {
  let dir = self.direction(f)
  let (vw, vh) = scroll_box_size(f, sol, self.spec.viewport)
  let (cx, cy, raw_cw, raw_ch) = scroll_box_rect(f, sol, self.spec.content)
  let vp_w = if dir == 1 { vw } else { (vw - cx).max(0.0) }
  let vp_h = if dir == 0 { vh } else { (vh - cy).max(0.0) }
  let mut cw = raw_cw
  let mut ch = raw_ch
  if self.virtualize(f) && self.virtual_layout is Some(vl) {
    let (cp_l, cp_r, cp_t, cp_b) = scroll_layout_padding(
      f,
      self.spec.content,
      raw_cw,
      raw_ch,
    )
    let is_inf = self.infinite(f)
    if self.virtual_is_column {
      ch = if is_inf {
        vl.cycle_extent()
      } else if vl.is_grid &&
        vl.rows_laid_out() &&
        f.layout_field(self.spec.content, 656) == 2 {
        raw_ch
      } else {
        vl.extent() + cp_t + cp_b
      }
      if self.loops_x(f) {
        cw = vl.column_cycle_extent()
      }
    } else {
      cw = if is_inf { vl.cycle_extent() } else { vl.extent() + cp_l + cp_r }
    }
  }
  let (_, pad_r, _, pad_b) = scroll_layout_padding(
    f,
    self.spec.viewport,
    vw,
    vh,
  )
  let max_x = if self.loops_x(f) {
    -1.0 / 0.0
  } else {
    (vp_w - cw - pad_r).min(0.0)
  }
  let max_y = if self.loops_y(f) {
    -1.0 / 0.0
  } else {
    (vp_h - ch - pad_b).min(0.0)
  }
  (vp_w, vp_h, cw, ch, max_x, max_y)
}

///|
fn ScrollState::max_offsets(
  self : ScrollState,
  f : Frame,
  sol : LayoutSolution,
) -> (Double, Double) {
  let (_, _, _, _, max_x, max_y) = self.extents(f, sol)
  (max_x, max_y)
}

///|
fn clamp_scroll_offset(value : Double, max_offset : Double) -> Double {
  guard value.is_finite() else { return 0.0 }
  if !max_offset.is_finite() {
    return if max_offset < 0.0 { value } else { 0.0 }
  }
  if max_offset >= 0.0 {
    0.0
  } else {
    value.clamp(min=max_offset, max=0.0)
  }
}

///|
fn ScrollState::is_active_in_frame(
  self : ScrollState,
  f : Frame,
  sol : LayoutSolution,
  collapsed : Array[Bool],
) -> Bool {
  if is_collapsed(collapsed, self.spec.id) ||
    node_hidden_in_artboard(f, sol, collapsed, self.spec.content) {
    return false
  }
  if self.spec.viewport > 0 &&
    node_hidden_in_artboard(f, sol, collapsed, self.spec.viewport) {
    return false
  }
  sol.boxes.contains(self.spec.content)
}

///|
fn ScrollBarState::is_active_in_frame(
  self : ScrollBarState,
  f : Frame,
  sol : LayoutSolution,
  collapsed : Array[Bool],
) -> Bool {
  if is_collapsed(collapsed, self.spec.id) ||
    node_hidden_in_artboard(f, sol, collapsed, self.spec.thumb) {
    return false
  }
  if self.spec.track > 0 &&
    node_hidden_in_artboard(f, sol, collapsed, self.spec.track) {
    return false
  }
  sol.boxes.contains(self.spec.thumb) && sol.boxes.contains(self.spec.track)
}

///|
/// Displayed scroll offset matching `ScrollConstraint::clampedOffsetX/Y`.
/// When elastic physics is primed (during drag or running settle), overscroll
/// displays with damped elastic give; otherwise hard-clamped to `[max, 0]`.
fn ScrollState::clamped_offsets(
  self : ScrollState,
  f : Frame,
  sol : LayoutSolution,
) -> (Double, Double) {
  let (max_x, max_y) = self.max_offsets(f, sol)
  let { helper_x, helper_y, .. } = self.physics
  let primed = helper_x is Some(_) || helper_y is Some(_)
  fn axis(
    enabled : Bool,
    loops : Bool,
    pos : Double,
    limit : Double,
    helper : ElasticAxisHelper?,
  ) -> Double {
    guard enabled else { return 0.0 }
    if loops {
      return pos
    }
    guard limit < 0.0 else { return 0.0 }
    match helper {
      Some(h) => h.clamp(limit, 0.0, pos)
      None if primed => 0.0
      None => clamp_scroll_offset(pos, limit)
    }
  }
  (
    axis(self.constrains_x(f), self.loops_x(f), self.offset_x, max_x, helper_x),
    axis(self.constrains_y(f), self.loops_y(f), self.offset_y, max_y, helper_y),
  )
}

///|
fn ScrollState::is_overscrolled(
  self : ScrollState,
  f : Frame,
  sol : LayoutSolution,
) -> Bool {
  let (max_x, max_y) = self.max_offsets(f, sol)
  (
    self.constrains_x(f) &&
    !self.loops_x(f) &&
    self.offset_x != clamp_scroll_offset(self.offset_x, max_x)
  ) ||
  (
    self.constrains_y(f) &&
    !self.loops_y(f) &&
    self.offset_y != clamp_scroll_offset(self.offset_y, max_y)
  )
}

///|
fn Frame::is_scroll_child(f : Frame, id : Int32) -> Bool {
  let kind = f.objects[id].kind
  is_layout_provider_kind(kind) || f.participant_of(id) >= 0 || kind == 559
}

///|
/// Collect direct layout providers under `content_id` matching
/// `ScrollConstraint::buildDependencies`: inspects only `content()->children()`
/// via `LayoutNodeProvider::from`, never descending through plain Node groups.
fn Frame::scroll_children(
  f : Frame,
  content_id : Int32,
  collapsed : Array[Bool],
) -> Array[Int32] {
  f.children[content_id].filter(child => {
    !is_collapsed(collapsed, child) && f.is_scroll_child(child)
  })
}

///|
/// Collect visible child leading edges in content space for snap targets,
/// matching `ScrollConstraint::collectSnapPoints`.
fn ScrollState::collect_snap_points(
  self : ScrollState,
  f : Frame,
  sol : LayoutSolution,
  collapsed : Array[Bool],
  scene : Scene,
) -> (Array[Double], Array[Double]) {
  let pts_x : Array[Double] = []
  let pts_y : Array[Double] = []
  guard self.snap(f) else { return (pts_x, pts_y) }
  let cx = self.constrains_x(f)
  let cy = self.constrains_y(f)
  fn add(x : Double, y : Double, width : Double, height : Double) -> Unit {
    if (cx && width <= 0.0) || (cy && height <= 0.0) {
      return
    }
    pts_x.push(x)
    pts_y.push(y)
  }
  for id in f.scroll_children(self.spec.content, collapsed) {
    if sol.hidden.contains(id) {
      continue
    }
    if f.objects[id].kind != 559 {
      if sol.boxes.get(id) is Some((x, y, w, h)) {
        add(x, y, w, h)
      }
      continue
    }
    guard scene.lists_by_id.get(id) is Some(index) else { continue }
    let list = scene.lists[index]
    if self.virtualize(f) && self.virtual_layout is Some(_) {
      for i in 0..<list.items.length() {
        let (w, h) = list.item_size_at(i)
        let (x, y) = self.virtual_item_position(id, i)
        add(x, y, w, h)
      }
    } else {
      for i, row in list.rows {
        if row is Some(_) &&
          sol.list_row_boxes.get((id, i)) is Some((x, y, w, h)) {
          add(x, y, w, h)
        }
      }
    }
  }
  (pts_x, pts_y)
}

///|
fn ScrollState::effective_offsets(self : ScrollState) -> (Double, Double) {
  if !self.physics.running() {
    return (self.offset_x, self.offset_y)
  }
  (
    self.physics.target(horizontal=true).unwrap_or(self.offset_x),
    self.physics.target(horizontal=false).unwrap_or(self.offset_y),
  )
}

///|
/// Mirrors `nearestSnapInDirection` in `scroll_constraint.cpp`: returns the
/// nearest snap offset in the direction of travel (at least as far as `target`
/// so an element brought into view stays in view), or `target` unchanged.
fn nearest_snap_in_direction(
  current : Double,
  target : Double,
  points : Array[Double],
) -> Double {
  if current == target || points.is_empty() {
    return target
  }
  let scrolling_negative = target < current
  let mut best = target
  let mut found = false
  let mut best_dist = 0.0
  for p in points {
    let c = -p
    if (scrolling_negative && c > target) || (!scrolling_negative && c < target) {
      continue
    }
    let d = if scrolling_negative { target - c } else { c - target }
    if !found || d < best_dist {
      best_dist = d
      best = c
      found = true
    }
  }
  best
}

///|
fn ScrollState::nearest_snap_offset_in_direction(
  self : ScrollState,
  setup : ArtboardSetup,
  cur_x : Double,
  cur_y : Double,
  target_x : Double,
  target_y : Double,
) -> (Double, Double) {
  let { frame: f, layout, collapsed, scene, .. } = setup
  guard self.snap(f) else { return (target_x, target_y) }
  let (pts_x, pts_y) = self.collect_snap_points(f, layout, collapsed, scene)
  let sx = if self.constrains_x(f) {
    nearest_snap_in_direction(cur_x, target_x, pts_x)
  } else {
    target_x
  }
  let sy = if self.constrains_y(f) {
    nearest_snap_in_direction(cur_y, target_y, pts_y)
  } else {
    target_y
  }
  (sx, sy)
}

///|
fn nearest_snap_offset(
  current_offset : Double,
  max_offset : Double,
  points : Array[Double],
  content_size~ : Double = 0.0,
  loops~ : Bool = false,
) -> Double {
  if loops {
    let section = if content_size.is_finite() && content_size > 0.0 {
      content_size
    } else {
      1.0
    }
    let end_target = -current_offset
    let (best, _, _) = nearest_snap_candidate(
      end_target, section, points, true, end_target,
    )
    return -best
  }
  let max_target = -max_offset
  let end_target = -clamp_scroll_offset(current_offset, max_offset)
  let mut closest = 1.0e30
  let mut best = 0.0
  for p in points {
    let diff = (p - end_target).abs()
    if diff < closest {
      closest = diff
      best = p
    }
  }
  let end_diff = (max_target - end_target).abs()
  if end_diff < closest {
    best = max_target
  }
  -best.clamp(min=0.0, max=max_target)
}

///|
/// Shift a layout subtree's world transforms (and participant slot origins) in
/// `sol` by `(dx, dy)`. Only nodes with explicit layout overrides need updating;
/// plain descendants inherit the shifted override automatically via `world_with`.
fn shift_layout_subtree(
  f : Frame,
  id : Int32,
  dx : Double,
  dy : Double,
  sol : LayoutSolution,
  depth : Int32,
) -> Unit {
  if depth > 64 {
    return
  }
  if sol.transforms.get(id) is Some(m) {
    sol.transforms[id] = { ..m, x: m.x + dx, y: m.y + dy, }
  }
  if sol.slot_origins.get(id) is Some(p) {
    sol.slot_origins[id] = pt(p.x + dx, p.y + dy)
  }
  for child in f.children[id] {
    shift_layout_subtree(f, child, dx, dy, sol, depth + 1)
  }
}

///|
/// The same track interval maps content to a thumb and pointer motion back
/// to content. Overscroll affects the painted size, never the drag range.
#valtype
priv struct ThumbAxis {
  enabled : Bool
  auto : Bool
  pad : Double
  size : Double
  travel : Double
  limit : Double
}

///|
fn ScrollBarState::track_metrics(
  self : ScrollBarState,
  f : Frame,
  sol : LayoutSolution,
  target : ScrollState,
) -> (ThumbAxis, ThumbAxis) {
  let { id, track, thumb, direction, .. } = self.spec
  let (tw, th) = scroll_box_size(f, sol, track)
  let (left, right, top, bottom) = scroll_layout_padding(f, track, tw, th)
  let (vw, vh, cw, ch, max_x, max_y) = target.extents(f, sol)
  let (w, h) = scroll_box_size(f, sol, thumb)
  let auto = f.num(id, 734, 1.0) != 0.0
  let dir = f.num(id, 722, direction.to_double()).to_int()
  fn axis(
    enabled : Bool,
    pad : Double,
    inner : Double,
    original : Double,
    view : Double,
    content : Double,
    limit : Double,
  ) -> ThumbAxis {
    let ratio = if content <= 0.0 {
      1.0
    } else {
      (view / content).min(1.0).max(0.0)
    }
    let size = if auto && enabled { inner * ratio } else { original }
    { enabled, auto, pad, size, travel: inner - size, limit, }
  }
  (
    axis(dir is (0 | 2), left, (tw - left - right).max(0.0), w, vw, cw, max_x),
    axis(dir is (1 | 2), top, (th - top - bottom).max(0.0), h, vh, ch, max_y),
  )
}

///|
fn ThumbAxis::place(self : ThumbAxis, offset : Double) -> (Double, Double) {
  let { enabled, auto, size, travel, limit, .. } = self
  guard enabled else { return (size, 0.0) }
  let pos = if limit == 0.0 { 0.0 } else { offset / limit * travel }
  if pos < 0.0 {
    (if auto { (size + pos).max(0.0) } else { size }, 0.0)
  } else if pos > travel {
    if auto {
      ((size - (pos - travel)).max(0.0), pos)
    } else {
      (size, travel)
    }
  } else {
    (size, pos)
  }
}

///|
/// Apply ScrollBarConstraint (522) thumb sizing and translation in track space,
/// matching `ScrollBarConstraint::constrain`.
fn LayoutContext::apply_scroll_bars(self : LayoutContext) -> Unit {
  let { sol, collapsed, .. } = self
  let { frame: f, scrolls, scroll_bars: bars, .. } = self.scene
  for bar in bars {
    guard scrolls.get(bar.spec.scroll_index) is Some(target) else { continue }
    if !bar.is_active_in_frame(f, sol, collapsed) ||
      !target.is_active_in_frame(f, sol, collapsed) {
      continue
    }
    let strength = f.num(bar.spec.id, 172, 1.0).clamp(min=0.0, max=1.0)
    guard sol.boxes.get(bar.spec.thumb)
      is Some((tx, ty, orig_thumb_w, orig_thumb_h)) else {
      continue
    }
    let (x, y) = bar.track_metrics(f, sol, target)
    let (clamped_x, clamped_y) = target.clamped_offsets(f, sol)
    let (final_w, off_x) = x.place(clamped_x)
    let (final_h, off_y) = y.place(clamped_y)
    if final_w != orig_thumb_w || final_h != orig_thumb_h {
      sol.boxes[bar.spec.thumb] = (tx, ty, final_w, final_h)
      for child in f.children[bar.spec.thumb] {
        if is_collapsed(collapsed, child) {
          continue
        }
        if f.objects[child].kind == 508 {
          sol.path_sizes[child] = (final_w, final_h)
        } else if f.objects[child].kind == 3 {
          for sub in f.children[child] {
            let sk = f.objects[sub].kind
            if is_parametric_path(sk) {
              sol.path_sizes[sub] = (final_w, final_h)
            }
          }
        }
      }
    }
    if strength > 0.0 && (off_x != 0.0 || off_y != 0.0) {
      let lx = off_x * strength
      let ly = off_y * strength
      let track_world = world_of(f, bar.spec.track, sol.transforms)
      let dx = track_world.a * lx + track_world.c * ly
      let dy = track_world.b * lx + track_world.d * ly
      shift_layout_subtree(f, bar.spec.thumb, dx, dy, sol, 0)
    }
  }
}

///|
/// Apply all active ScrollConstraints (and dependent ScrollBarConstraints) to
/// `sol.transforms` in outer-to-inner order. The content box itself remains
/// stationary; only its layout children and their subtrees move, matching
/// `ScrollConstraint::constrainChild`. Virtualized list hosts place realized
/// rows directly from the current `VirtualLayout` and clamped scroll offsets.
fn LayoutContext::apply_scroll_offsets(self : LayoutContext) -> Unit {
  let { sol, collapsed, .. } = self
  let { frame: f, scrolls, .. } = self.scene
  for state in scrolls {
    guard state.is_active_in_frame(f, sol, collapsed) else { continue }
    let is_virt = state.virtualize(f) && state.virtual_layout is Some(_)
    let strength = f.num(state.spec.id, 172, 1.0).clamp(min=0.0, max=1.0)
    if strength <= 0.0 && !is_virt {
      continue
    }
    let (ox, oy) = state.clamped_offsets(f, sol)
    let lx = ox * strength
    let ly = oy * strength
    let content_world = world_of(f, state.spec.content, sol.transforms)
    let dx = content_world.a * lx + content_world.c * ly
    let dy = content_world.b * lx + content_world.d * ly
    for child in f.scroll_children(state.spec.content, collapsed) {
      if sol.hidden.contains(child) {
        continue
      }
      if is_virt && f.objects[child].kind == 559 {
        // Virtualized list rows are placed directly below from VirtualLayout
        // relative to content_world, so do not double-shift the list host.
        sol.transforms[child] = content_world
        continue
      }
      if lx != 0.0 || ly != 0.0 {
        shift_layout_subtree(f, child, dx, dy, sol, 0)
      }
    }
    if is_virt {
      self.apply_virtual_scroll_placements(state)
    }
  }
  self.apply_scroll_bars()
}
