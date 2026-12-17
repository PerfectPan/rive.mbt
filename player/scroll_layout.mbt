///|
fn scroll_box_size(
  f : Frame,
  sol : LayoutSolution,
  id : Int32,
) -> (Double, Double) {
  match sol.boxes.get(id) {
    Some((_, _, w, h)) => (w, h)
    None => (f.num(id, 7, 0.0).max(0.0), f.num(id, 8, 0.0).max(0.0))
  }
}

///|
fn scroll_viewport_is_ltr(f : Frame, id : Int32) -> Bool {
  let mut at = id
  let mut depth = 0
  while at >= 0 && depth < 128 {
    let dir = f.read_layout_style(at).direction
    if dir == 2 {
      return false
    } else if dir == 1 {
      return true
    }
    if at == 0 {
      break
    }
    at = int_field(f.objects[at], 5, 0)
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
  let style = f.read_layout_style(id)
  let pad_start = resolve_unit(style.pad_l, style.pad_l_units, w)
  let pad_end = resolve_unit(style.pad_r, style.pad_r_units, w)
  let (pad_l, pad_r) = if scroll_viewport_is_ltr(f, id) {
    (pad_start, pad_end)
  } else {
    (pad_end, pad_start)
  }
  let pad_t = resolve_unit(style.pad_t, style.pad_t_units, h)
  let pad_b = resolve_unit(style.pad_b, style.pad_b_units, h)
  (pad_l, pad_r, pad_t, pad_b)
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
  let (cx, cy, raw_cw, raw_ch) = match sol.boxes.get(self.spec.content) {
    Some(b) => b
    None =>
      (
        0.0,
        0.0,
        f.num(self.spec.content, 7, 0.0).max(0.0),
        f.num(self.spec.content, 8, 0.0).max(0.0),
      )
  }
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
        f.read_layout_style(self.spec.content).h_scale == 2 {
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
fn ScrollState::visible_ratios(
  self : ScrollState,
  f : Frame,
  sol : LayoutSolution,
) -> (Double, Double) {
  let (vp_w, vp_h, cw, ch, _, _) = self.extents(f, sol)
  let rx = if cw <= 0.0 { 1.0 } else { (vp_w / cw).min(1.0).max(0.0) }
  let ry = if ch <= 0.0 { 1.0 } else { (vp_h / ch).min(1.0).max(0.0) }
  (rx, ry)
}

///|
fn clamp_scroll_offset(value : Double, max_offset : Double) -> Double {
  if !value.is_finite() {
    return 0.0
  }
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
    is_collapsed(collapsed, self.spec.content) ||
    sol.hidden.contains(self.spec.content) ||
    f.is_hidden_in_chain(self.spec.content) {
    return false
  }
  if self.spec.viewport > 0 &&
    (
      is_collapsed(collapsed, self.spec.viewport) ||
      sol.hidden.contains(self.spec.viewport) ||
      f.is_hidden_in_chain(self.spec.viewport)
    ) {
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
    is_collapsed(collapsed, self.spec.thumb) ||
    sol.hidden.contains(self.spec.thumb) ||
    f.is_hidden_in_chain(self.spec.thumb) {
    return false
  }
  if self.spec.track > 0 &&
    (
      is_collapsed(collapsed, self.spec.track) ||
      sol.hidden.contains(self.spec.track) ||
      f.is_hidden_in_chain(self.spec.track)
    ) {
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
  let (min_x, min_y) = self.min_offsets(f)
  let lx = self.loops_x(f)
  let ly = self.loops_y(f)
  let (cx, cy) = if self.physics.enabled() {
    self.physics.clamp(max_x, max_y, min_x, min_y, self.offset_x, self.offset_y)
  } else {
    (
      if lx {
        self.offset_x
      } else {
        clamp_scroll_offset(self.offset_x, max_x)
      },
      if ly {
        self.offset_y
      } else {
        clamp_scroll_offset(self.offset_y, max_y)
      },
    )
  }
  let ox = if self.constrains_x(f) && (lx || max_x < 0.0) {
    if lx {
      self.offset_x
    } else {
      cx
    }
  } else {
    0.0
  }
  let oy = if self.constrains_y(f) && (ly || max_y < 0.0) {
    if ly {
      self.offset_y
    } else {
      cy
    }
  } else {
    0.0
  }
  (ox, oy)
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
/// Collect direct layout providers under `content_id` matching
/// `ScrollConstraint::buildDependencies`: inspects only `content()->children()`
/// via `LayoutNodeProvider::from`, never descending through plain Node groups.
fn collect_direct_scroll_children(
  f : Frame,
  content_id : Int32,
  collapsed : Array[Bool],
  out : Array[Int32],
) -> Unit {
  for child in f.children[content_id] {
    if is_collapsed(collapsed, child) {
      continue
    }
    let k = f.objects[child].kind
    if is_layout_provider_kind(k) || f.participant_of(child) >= 0 || k == 559 {
      out.push(child)
    }
  }
}

///|
/// Collect visible child leading edges in content space for snap targets,
/// matching `ScrollConstraint::collectSnapPoints`.
fn ScrollState::collect_snap_points(
  self : ScrollState,
  f : Frame,
  sol : LayoutSolution,
  collapsed : Array[Bool],
  lists~ : Array[ComponentListState] = [],
  lists_by_id~ : Map[Int32, Int32] = Map([]),
) -> (Array[Double], Array[Double]) {
  let pts_x : Array[Double] = []
  let pts_y : Array[Double] = []
  if !self.snap(f) {
    return (pts_x, pts_y)
  }
  let children : Array[Int32] = []
  collect_direct_scroll_children(f, self.spec.content, collapsed, children)
  let cx = self.constrains_x(f)
  let cy = self.constrains_y(f)
  for cid in children {
    if sol.hidden.contains(cid) || is_collapsed(collapsed, cid) {
      continue
    }
    if f.objects[cid].kind == 559 {
      if lists_by_id.get(cid) is Some(lidx) {
        let list_state = lists[lidx]
        if self.virtualize(f) && self.virtual_layout is Some(_) {
          let count = list_state.items.length()
          for row_idx in 0..<count {
            let (iw, ih) = list_state.item_size_at(row_idx)
            if (cx && iw <= 0.0) || (cy && ih <= 0.0) {
              continue
            }
            let (vx, vy) = self.virtual_item_position(cid, row_idx)
            pts_x.push(vx)
            pts_y.push(vy)
          }
        } else {
          for row_idx, row_opt in list_state.rows {
            if row_opt is Some(_) &&
              sol.list_row_boxes.get((cid, row_idx)) is Some((bx, by, bw, bh)) {
              if (cx && bw <= 0.0) || (cy && bh <= 0.0) {
                continue
              }
              pts_x.push(bx)
              pts_y.push(by)
            }
          }
        }
      }
      continue
    }
    guard sol.boxes.get(cid) is Some((bx, by, bw, bh)) else { continue }
    if (cx && bw <= 0.0) || (cy && bh <= 0.0) {
      continue
    }
    pts_x.push(bx)
    pts_y.push(by)
  }
  (pts_x, pts_y)
}

///|
fn ScrollState::effective_offset_x(self : ScrollState) -> Double {
  if self.physics.running() && self.physics.has_target_x() {
    self.physics.target_x()
  } else {
    self.offset_x
  }
}

///|
fn ScrollState::effective_offset_y(self : ScrollState) -> Double {
  if self.physics.running() && self.physics.has_target_y() {
    self.physics.target_y()
  } else {
    self.offset_y
  }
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
  if found {
    best
  } else {
    target
  }
}

///|
fn ScrollState::nearest_snap_offset_in_direction(
  self : ScrollState,
  f : Frame,
  sol : LayoutSolution,
  collapsed : Array[Bool],
  cur_x : Double,
  cur_y : Double,
  target_x : Double,
  target_y : Double,
  lists~ : Array[ComponentListState] = [],
  lists_by_id~ : Map[Int32, Int32] = Map([]),
) -> (Double, Double) {
  if !self.snap(f) {
    return (target_x, target_y)
  }
  let (pts_x, pts_y) = self.collect_snap_points(
    f,
    sol,
    collapsed,
    lists~,
    lists_by_id~,
  )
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
    let multiple = (end_target / section).floor()
    let rem = end_target - multiple * section
    let mod_end = if rem < 0.0 {
      rem + section
    } else if rem >= section {
      rem - section
    } else {
      rem
    }
    let mut closest = 1.0e30
    let mut best = end_target
    for p in points {
      let diff = (p - mod_end).abs()
      if diff < closest {
        closest = diff
        best = p + multiple * section
      }
      let next_diff = (p + section - mod_end).abs()
      if next_diff < closest {
        closest = next_diff
        best = p + (multiple + 1.0) * section
      }
    }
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
fn ScrollState::snap_immediately(
  self : ScrollState,
  f : Frame,
  sol : LayoutSolution,
  collapsed : Array[Bool],
  lists~ : Array[ComponentListState] = [],
  lists_by_id~ : Map[Int32, Int32] = Map([]),
) -> Bool {
  if !self.snap(f) {
    return false
  }
  let (pts_x, pts_y) = self.collect_snap_points(
    f,
    sol,
    collapsed,
    lists~,
    lists_by_id~,
  )
  let (_, _, cw, ch, max_x, max_y) = self.extents(f, sol)
  let lx = self.loops_x(f)
  let ly = self.loops_y(f)
  let prev_x = self.offset_x
  let prev_y = self.offset_y
  if self.constrains_x(f) && (lx || max_x < 0.0) && !pts_x.is_empty() {
    self.offset_x = nearest_snap_offset(
      self.offset_x,
      max_x,
      pts_x,
      content_size=cw,
      loops=lx,
    )
  }
  if self.constrains_y(f) && (ly || max_y < 0.0) && !pts_y.is_empty() {
    self.offset_y = nearest_snap_offset(
      self.offset_y,
      max_y,
      pts_y,
      content_size=ch,
      loops=ly,
    )
  }
  self.sync_metrics_to_pose(f, sol)
  self.offset_x != prev_x || self.offset_y != prev_y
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
fn ScrollBarState::track_metrics(
  self : ScrollBarState,
  f : Frame,
  sol : LayoutSolution,
  target : ScrollState,
) -> (Double, Double, Double, Double, Double, Double) {
  let (tw, th) = scroll_box_size(f, sol, self.spec.track)
  let (pad_l, pad_r, pad_t, pad_b) = scroll_layout_padding(
    f,
    self.spec.track,
    tw,
    th,
  )
  let inner_w = (tw - pad_l - pad_r).max(0.0)
  let inner_h = (th - pad_t - pad_b).max(0.0)
  let (vis_x, vis_y) = target.visible_ratios(f, sol)
  let (_, _, raw_thumb_w, raw_thumb_h) = match sol.boxes.get(self.spec.thumb) {
    Some(b) => b
    None =>
      (
        0.0,
        0.0,
        f.num(self.spec.thumb, 7, 0.0).max(0.0),
        f.num(self.spec.thumb, 8, 0.0).max(0.0),
      )
  }
  let auto = self.auto_size(f)
  let thumb_w = if auto { inner_w * vis_x } else { raw_thumb_w }
  let thumb_h = if auto { inner_h * vis_y } else { raw_thumb_h }
  (inner_w, inner_h, thumb_w, thumb_h, pad_l, pad_t)
}

///|
/// Apply ScrollBarConstraint (522) thumb sizing and translation in track space,
/// matching `ScrollBarConstraint::constrain`.
fn apply_scroll_bars(
  f : Frame,
  sol : LayoutSolution,
  collapsed : Array[Bool],
  scrolls : Array[ScrollState],
  bars : Array[ScrollBarState],
) -> Unit {
  if bars.is_empty() {
    return
  }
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
    let (inner_w, inner_h, base_thumb_w, base_thumb_h, _, _) = bar.track_metrics(
      f, sol, target,
    )
    let (max_x, max_y) = target.max_offsets(f, sol)
    let (clamped_x, clamped_y) = target.clamped_offsets(f, sol)
    let auto = bar.auto_size(f)
    let mut final_w = orig_thumb_w
    let mut final_h = orig_thumb_h
    let mut off_x = 0.0
    let mut off_y = 0.0
    if bar.constrains_x(f) {
      let mut tw = base_thumb_w
      let max_thumb_off = inner_w - tw
      off_x = if max_x == 0.0 { 0.0 } else { clamped_x / max_x * max_thumb_off }
      if off_x < 0.0 {
        tw = (tw + off_x).max(0.0)
        off_x = 0.0
      } else if off_x > max_thumb_off {
        tw = (tw - (off_x - max_thumb_off)).max(0.0)
        if !auto {
          off_x = max_thumb_off
        }
      }
      if auto {
        final_w = tw
      }
    }
    if bar.constrains_y(f) {
      let mut th = base_thumb_h
      let max_thumb_off = inner_h - th
      off_y = if max_y == 0.0 { 0.0 } else { clamped_y / max_y * max_thumb_off }
      if off_y < 0.0 {
        th = (th + off_y).max(0.0)
        off_y = 0.0
      } else if off_y > max_thumb_off {
        th = (th - (off_y - max_thumb_off)).max(0.0)
        if !auto {
          off_y = max_thumb_off
        }
      }
      if auto {
        final_h = th
      }
    }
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
            if sk == 4 || sk == 7 || sk == 8 || sk == 51 || sk == 52 {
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
fn apply_scroll_offsets(
  f : Frame,
  sol : LayoutSolution,
  collapsed : Array[Bool],
  scrolls : Array[ScrollState],
  scroll_bars : Array[ScrollBarState],
  lists~ : Array[ComponentListState] = [],
  lists_by_id~ : Map[Int32, Int32] = Map([]),
) -> Unit {
  if !scrolls.is_empty() {
    for state in scrolls {
      if !state.is_active_in_frame(f, sol, collapsed) {
        continue
      }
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
      let children : Array[Int32] = []
      collect_direct_scroll_children(f, state.spec.content, collapsed, children)
      for child in children {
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
        apply_virtual_scroll_placements(
          f, sol, collapsed, state, lists, lists_by_id,
        )
      }
    }
  }
  apply_scroll_bars(f, sol, collapsed, scrolls, scroll_bars)
}
