///|
/// Resolve a single grid axis' track sizes from template/auto track definitions
/// and virtualized content contributions (max item size per track), returning
/// `(track_starts_with_end, total_extent)`.
fn resolve_virtual_grid_axis(
  templates : Array[GridTrackDef],
  autos : Array[GridTrackDef],
  contents : Array[Double],
  inner_avail : Double,
  gap : Double,
) -> (Array[Double], Double) {
  let count = templates.length().max(contents.length()).max(1)
  let defs = grid_track_defs(templates, autos, 0, count)
  let sizes : Array[Double] = Array::make(count, 0.0)
  let mut fixed_used = gap * (count - 1).to_double().max(0.0)
  let mut total_fr = 0.0
  for i in 0..<count {
    let def = defs[i]
    let content = contents.get(i).unwrap_or(0.0)
    if def.max is Fr(fraction) {
      total_fr += fraction.max(0)
      sizes[i] = content
    } else {
      sizes[i] = match def.max.fixed(inner_avail) {
        Some(size) => size.max(0)
        None =>
          match def.min.fixed(inner_avail) {
            Some(minimum) => content.max(minimum.max(0))
            None => content
          }
      }
      fixed_used += sizes[i]
    }
  }
  if total_fr > 0.0 {
    let rem = (inner_avail - fixed_used).max(0)
    for i, def in defs {
      if def.max is Fr(fraction) {
        let share = rem * fraction.max(0) / total_fr
        sizes[i] = share.max(def.min.fixed(inner_avail).unwrap_or(0).max(0))
      }
    }
  }
  let starts : Array[Double] = Array::make(count + 1, 0.0)
  let mut cursor = 0.0
  for i in 0..<count {
    starts[i] = cursor
    cursor += sizes[i]
    if i + 1 < count {
      cursor += gap
    }
  }
  starts[count] = cursor
  (starts, cursor)
}

///|
fn add_virtual_item(
  vl : VirtualLayout,
  w : Double,
  h : Double,
  is_horz : Bool,
) -> Unit {
  if is_horz {
    vl.add_item(w, raw_flow_extent=h)
  } else {
    vl.add_item(h, raw_flow_extent=w)
  }
}

///|
fn collect_virtual_items(
  f : Frame,
  sol : LayoutSolution,
  vl : VirtualLayout,
  children : Array[Int32],
  lists : Array[ComponentListState],
  lists_by_id : Map[Int32, Int32],
  is_horz : Bool,
) -> Unit {
  for cid in children {
    vl.begin_segment()
    if f.objects[cid].kind == 559 {
      if lists_by_id.get(cid) is Some(lidx) {
        let ls = lists[lidx]
        for i in 0..<ls.items.length() {
          let (iw, ih) = ls.item_size_at(i)
          add_virtual_item(vl, iw, ih, is_horz)
        }
      }
    } else {
      let (bw, bh) = scroll_box_size(f, sol, cid)
      add_virtual_item(vl, bw, bh, is_horz)
    }
  }
}

///|
fn ScrollState::virtual_axes(
  self : ScrollState,
  f : Frame,
  children : Array[Int32],
  style : LayoutStyle,
) -> (Bool, Bool, Bool) {
  let grid = style.layout_type == 1 &&
    self.direction(f) != 0 &&
    children.all(cid => f.objects[cid].kind == 559)
  let wraps = style.layout_type == 0 && style.flex_wrap is (1 | 2)
  let column = style.flex_direction is (0 | 1)
  (grid || column != wraps, grid, wraps)
}

///|
/// Rebuild `self.virtual_layout` from the current content style, scroll
/// children, and cached list item sizes. Mirrors `ScrollConstraint::refreshVirtualLayout`.
fn ScrollState::refresh_virtual_layout(
  self : ScrollState,
  f : Frame,
  sol : LayoutSolution,
  collapsed : Array[Bool],
  lists : Array[ComponentListState],
  lists_by_id : Map[Int32, Int32],
) -> Unit {
  if !self.virtualize(f) {
    self.virtual_layout = None
    self.virtual_segment_hosts = []
    self.virtual_windows_columns = false
    return
  }
  let children = f.scroll_children(self.spec.content, collapsed)
  let style = f.read_layout_style(self.spec.content)
  let (is_col, is_grid, wraps) = self.virtual_axes(f, children, style)
  self.virtual_is_column = is_col
  self.virtual_windows_columns = is_grid &&
    (!self.infinite(f) || self.direction(f) == 2)
  self.virtual_segment_hosts = children
  let is_horz = !is_col
  let (vw, vh) = scroll_box_size(f, sol, self.spec.viewport)
  let (raw_cw, raw_ch) = scroll_box_size(f, sol, self.spec.content)
  let cw = if raw_cw > 0.0 { raw_cw } else { vw }
  let ch = if raw_ch > 0.0 { raw_ch } else { vh }
  let gap_h = style.gap_h.resolve(cw)
  let gap_v = style.gap_v.resolve(ch)
  let (cp_l, cp_r, cp_t, cp_b) = scroll_layout_padding(
    f,
    self.spec.content,
    cw,
    ch,
  )
  let (vp_l, vp_r, vp_t, vp_b) = scroll_layout_padding(
    f,
    self.spec.viewport,
    vw,
    vh,
  )
  let is_row_dir = style.flex_direction == 2 || style.flex_direction == 3
  let (main_dist, cross_align) = container_alignment(
    style.alignment_type,
    is_row_dir,
  )

  let vl = match self.virtual_layout {
    Some(existing) => existing
    None => VirtualLayout::new()
  }

  let tracks = if is_grid {
    Some(read_grid_tracks(f, self.spec.content))
  } else {
    None
  }
  if tracks is Some((cols, rows, _, _)) {
    vl.begin_grid(
      gap_v,
      cols.length(),
      cross_align,
      column_gap=gap_h,
      row_count=rows.length(),
    )
  } else if wraps {
    let hugs = if is_horz { style.h_scale == 2 } else { style.w_scale == 2 }
    let flow_start = if is_horz { cp_t } else { cp_l }
    let mut flow_extent = if hugs {
      if is_horz {
        (vh - vp_t - vp_b - cp_t - cp_b).max(0.0)
      } else {
        (vw - vp_l - vp_r - cp_l - cp_r).max(0.0)
      }
    } else if is_horz {
      (ch - cp_t - cp_b).max(0.0)
    } else {
      (cw - cp_l - cp_r).max(0.0)
    }
    if hugs {
      let vp_inner_w = (vw - vp_l - vp_r).max(0.0)
      let flow_mar = if is_horz {
        style.margin.top.resolve(vp_inner_w) +
        style.margin.bottom.resolve(vp_inner_w)
      } else {
        style.margin.start.resolve(vp_inner_w) +
        style.margin.end.resolve(vp_inner_w)
      }
      flow_extent = (flow_extent - flow_mar).max(0.0)
    }
    let line_gap = if is_horz { gap_h } else { gap_v }
    let flow_gap = if is_horz { gap_v } else { gap_h }
    vl.begin_wrap(
      line_gap,
      flow_gap,
      flow_start,
      flow_extent,
      main_dist,
      cross_align,
      hugs_lines=hugs,
    )
  } else {
    vl.begin_linear(if is_horz { gap_h } else { gap_v })
  }
  collect_virtual_items(f, sol, vl, children, lists, lists_by_id, is_horz)
  if tracks is Some((cols, rows, auto_cols, auto_rows)) {
    let (col_starts, _) = resolve_virtual_grid_axis(
      cols,
      auto_cols,
      vl.column_contents,
      (cw - cp_l - cp_r).max(0.0),
      gap_h,
    )
    let (row_starts, _) = resolve_virtual_grid_axis(
      rows,
      auto_rows,
      vl.line_extent_arr,
      (ch - cp_t - cp_b).max(0.0),
      gap_v,
    )
    vl.column_starts.append(col_starts)
    vl.row_starts.append(row_starts)
  }
  vl.end()
  self.virtual_layout = Some(vl)
}

///|
/// Return the content-space `(x, y)` of item `row_idx` inside `host_id`
/// according to this scroll constraint's `VirtualLayout`.
fn ScrollState::virtual_item_position(
  self : ScrollState,
  host_id : Int32,
  row_idx : Int32,
) -> (Double, Double) {
  guard self.virtual_layout is Some(vl) else { return (0.0, 0.0) }
  guard self.virtual_segment_hosts.search(host_id) is Some(seg) &&
    vl.segment_start.get(seg) is Some(start) else {
    return (0.0, 0.0)
  }
  let item = start + row_idx
  if item < 0 || item >= vl.item_count {
    return (0.0, 0.0)
  }
  let line = vl.line_of_item(item)
  let scroll_pos = vl.line_start(line) + vl.item_line_offset(item)
  let flow_pos = vl.item_flow_offset(item)
  if self.virtual_is_column {
    (flow_pos, scroll_pos)
  } else {
    (scroll_pos, flow_pos)
  }
}

///|
/// Estimate virtualized content `(width, height)` for a Hugging container so
/// `measure_container_hug` reflects the full virtual list rather than only the
/// currently realized window.
fn LayoutContext::virtual_scroll_hug_size(
  self : LayoutContext,
  content_id : Int32,
  pad_h : Double,
  pad_v : Double,
  avail_w : Double,
  avail_h : Double,
) -> (Double, Double)? {
  let { frame: f, scrolls, lists, lists_by_id, .. } = self.scene
  guard scrolls
    .iter()
    .find_first(s => s.spec.content == content_id && s.virtualize(f))
    is Some(s) else {
    return None
  }
  fn list_sizes(
    hosts : Array[Int32],
    visit : (Double, Double) -> Unit,
  ) -> Unit {
    for id in hosts {
      guard f.objects[id].kind == 559 && lists_by_id.get(id) is Some(index) else {
        continue
      }
      let list = lists[index]
      for i in 0..<list.items.length() {
        let (w, h) = list.item_size_at(i)
        visit(w, h)
      }
    }
  }
  fn padded(
    vertical : Bool,
    main : Double,
    cross : Double,
  ) -> (Double, Double) {
    if vertical {
      (cross + pad_h, main + pad_v)
    } else {
      (main + pad_h, cross + pad_v)
    }
  }
  if s.virtual_layout is Some(vl) && vl.item_count > 0 {
    if vl.is_grid {
      let gw = if vl.column_starts.length() > vl.column_count {
        vl.column_starts[vl.column_count] - vl.column_starts[0]
      } else {
        let mut acc = vl.column_gap * (vl.column_count - 1).to_double().max(0.0)
        for c in vl.column_contents {
          acc += c
        }
        acc
      }
      return Some((gw + pad_h, vl.extent() + pad_v))
    }
    let mut cross = vl.widest
    if !vl.wraps {
      list_sizes(s.virtual_segment_hosts, (w, h) => {
        let size = if s.virtual_is_column { w } else { h }
        if size > cross {
          cross = size
        }
      })
    }
    return Some(padded(s.virtual_is_column, vl.extent(), cross))
  }
  // Before the first VirtualLayout build, estimate directly from list item_sizes.
  let children = f.scroll_children(content_id, self.collapsed)
  let style = f.read_layout_style(content_id)
  let (is_col, is_grid, _) = s.virtual_axes(f, children, style)
  let gap_h = style.gap_h.resolve(avail_w)
  let gap_v = style.gap_v.resolve(avail_h)
  if is_grid {
    let (t_cols, t_rows, a_cols, a_rows) = read_grid_tracks(f, content_id)
    let col_count = t_cols.length().max(1)
    let col_c : Array[Double] = Array::make(col_count, 0.0)
    let row_c : Array[Double] = []
    let mut col = 0
    list_sizes(children, (w, h) => {
      if col == 0 {
        row_c.push(0.0)
      }
      let row = row_c.length() - 1
      if w > col_c[col] {
        col_c[col] = w
      }
      if h > row_c[row] {
        row_c[row] = h
      }
      col = (col + 1) % col_count
    })
    guard !row_c.is_empty() else { return None }
    let (_, gw) = resolve_virtual_grid_axis(
      t_cols,
      a_cols,
      col_c,
      (avail_w - pad_h).max(0.0),
      gap_h,
    )
    let (_, gh) = resolve_virtual_grid_axis(
      t_rows,
      a_rows,
      row_c,
      (avail_h - pad_v).max(0.0),
      gap_v,
    )
    return Some((gw + pad_h, gh + pad_v))
  }
  let mut sum_main = 0.0
  let mut max_cross = 0.0
  let mut empty = true
  let main_gap = if is_col { gap_v } else { gap_h }
  list_sizes(children, (w, h) => {
    if !empty {
      sum_main += main_gap
    }
    let (main, cross) = if is_col { (h, w) } else { (w, h) }
    sum_main += main
    if cross > max_cross {
      max_cross = cross
    }
    empty = false
  })
  if empty {
    None
  } else {
    Some(padded(is_col, sum_main, max_cross))
  }
}

///|
priv struct VirtualColumnWindow {
  windows_cols : Bool
  loops_cols : Bool
  win : VirtualWindow
}

///|
fn VirtualColumnWindow::window_col(
  self : VirtualColumnWindow,
  vl : VirtualLayout,
  line : Int32,
  item : Int32,
) -> Int32 {
  let col = item - vl.line_first_item(line)
  if self.loops_cols {
    self.win.start + vl.wrap_column(col - self.win.start)
  } else {
    col
  }
}

///|
fn VirtualColumnWindow::first_visible_item(
  self : VirtualColumnWindow,
  vl : VirtualLayout,
  line : Int32,
) -> Int32 {
  let first = vl.line_first_item(line)
  let last = vl.line_last_item(line)
  if !self.windows_cols {
    return if first <= last { first } else { -1 }
  }
  for raw in self.win.visible_start..<=self.win.visible_end {
    let col = if self.loops_cols { vl.wrap_column(raw) } else { raw }
    if first + col <= last {
      return first + col
    }
  }
  -1
}

///|
fn VirtualColumnWindow::line_items(
  self : VirtualColumnWindow,
  vl : VirtualLayout,
  line : Int32,
) -> Array[Int32] {
  let items : Array[Int32] = []
  let first = vl.line_first_item(line)
  let last = vl.line_last_item(line)
  if first > last {
    return items
  }
  if self.loops_cols {
    for c in self.win.start..<=self.win.end {
      let item = first + vl.wrap_column(c)
      if item <= last {
        items.push(item)
      }
    }
  } else {
    for item in first..<=last {
      let col = self.window_col(vl, line, item)
      if !self.windows_cols || (col >= self.win.start && col <= self.win.end) {
        items.push(item)
      }
    }
  }
  items
}

///|
fn ScrollState::virtual_window(
  s : ScrollState,
  f : Frame,
  sol : LayoutSolution,
  vl : VirtualLayout,
  vp_w : Double,
  vp_h : Double,
  cw : Double,
  ch : Double,
) -> (VirtualWindow, Double, Double, VirtualColumnWindow) {
  let is_col = s.virtual_is_column
  let is_inf = s.infinite(f)
  let content_size = if is_col { ch } else { cw }
  let (ox, oy) = s.clamped_offsets(f, sol)
  let scroll_offset = if is_col { oy } else { ox }
  let norm_off = normalize_virtual_offset(scroll_offset, content_size, is_inf)
  let vp_size = if is_col { vp_h } else { vp_w }
  let buf = s.virtualize_buffer(f).min(vl.item_count)
  let win = if content_size > 0.0 && vl.item_count > 0 && vl.line_count > 0 {
    vl.window(norm_off, vp_size, is_inf, buf)
  } else {
    VirtualWindow::empty()
  }
  let windows_cols = s.virtual_windows_columns && vl.is_grid
  let loops_cols = windows_cols && is_inf
  if win.is_empty() {
    return (
      win,
      norm_off,
      0.0,
      { windows_cols, loops_cols, win: VirtualWindow::empty(), },
    )
  }
  let (content_x_in_vp, _, _, _) = match sol.boxes.get(s.spec.content) {
    Some(b) => b
    None => (0.0, 0.0, cw, ch)
  }
  let scrolls_flow = if is_col { s.constrains_x(f) } else { s.constrains_y(f) }
  let mut flow_offset = if scrolls_flow {
    -(if is_col { ox } else { oy })
  } else {
    0.0
  }
  let mut col_start = flow_offset - content_x_in_vp
  let col_cycle = vl.column_cycle_extent()
  if loops_cols && col_cycle > 0.0 {
    let cycles = (col_start / col_cycle).floor() * col_cycle
    flow_offset -= cycles
    col_start -= cycles
  }
  let (vp_full_w, _) = scroll_box_size(f, sol, s.spec.viewport)
  let cols_win = if windows_cols {
    vl.column_window(col_start, vp_full_w, buf, loops_cols)
  } else {
    VirtualWindow::empty()
  }
  (win, norm_off, flow_offset, { windows_cols, loops_cols, win: cols_win, })
}

///|
/// Pure read-only virtual row placement used by `apply_scroll_offsets` during
/// `solve_layout` so `picture()`, hit-testing, focus bounds, and semantics all
/// observe exact scrolled/wrapped/looped row boxes without mutating player state.
fn LayoutContext::apply_virtual_scroll_placements(
  self : LayoutContext,
  state : ScrollState,
) -> Unit {
  let { sol, collapsed, .. } = self
  let { frame: f, lists, lists_by_id, .. } = self.scene
  guard state.virtual_layout is Some(vl) else { return }
  let is_horz = !state.virtual_is_column
  let is_inf = state.infinite(f)
  let (vp_w, vp_h, cw, ch, _, _) = state.extents(f, sol)
  let (win, norm_offset, flow_offset, cols) = state.virtual_window(
    f, sol, vl, vp_w, vp_h, cw, ch,
  )
  if win.is_empty() {
    return
  }

  let (cp_l, cp_r, cp_t, cp_b) = scroll_layout_padding(
    f,
    state.spec.content,
    cw,
    ch,
  )
  let style = f.read_layout_style(state.spec.content)
  let is_ltr = scroll_viewport_is_ltr(f, state.spec.content)
  let is_row_dir = style.flex_direction == 2 || style.flex_direction == 3
  let (_, cross_align) = container_alignment(style.alignment_type, is_row_dir)
  let eff_cross_align = if !is_row_dir && !is_ltr {
    2 - cross_align
  } else {
    cross_align
  }
  let (_, _, raw_cw, raw_ch) = match sol.boxes.get(state.spec.content) {
    Some(b) => b
    None => (0.0, 0.0, cw, ch)
  }
  let inner_w = (raw_cw - cp_l - cp_r).max(0.0)
  let inner_h = (raw_ch - cp_t - cp_b).max(0.0)
  let scroll_pad = if is_inf { 0.0 } else if is_horz { cp_l } else { cp_t }

  for line in win.start..<=win.end {
    let pos = vl.line_start(line) - norm_offset + scroll_pad
    for item in cols.line_items(vl, line) {
      let seg = vl.segment_of(item)
      if seg < 0 || seg >= state.virtual_segment_hosts.length() {
        continue
      }
      let hid = state.virtual_segment_hosts[seg]
      if is_collapsed(collapsed, hid) || f.objects[hid].kind != 559 {
        continue
      }
      guard lists_by_id.get(hid) is Some(lidx) else { continue }
      let ls = lists[lidx]
      let child_idx = item - vl.segment_start[seg]
      if child_idx < 0 || child_idx >= ls.rows.length() {
        continue
      }
      guard ls.rows[child_idx] is Some(_) else { continue }
      let (cached_w, cached_h) = ls.item_size_at(child_idx)
      let (bw, bh, layout_flow) = match
        sol.list_row_boxes.get((hid, child_idx)) {
        Some((lx, ly, lw, lh)) => (lw, lh, if is_horz { ly } else { lx })
        None => {
          let fallback_flow = if vl.wraps {
            vl.item_flow_offset(item)
          } else {
            let avail_cross = if is_horz { inner_h } else { inner_w }
            let item_cross = if is_horz { cached_h } else { cached_w }
            let pad_cross = if is_horz { cp_t } else { cp_l }
            let slack = avail_cross - item_cross
            pad_cross +
            (match eff_cross_align {
              1 => slack / 2.0
              2 => slack
              _ => 0.0
            })
          }
          (cached_w, cached_h, fallback_flow)
        }
      }
      let mut flow = if !vl.wraps {
        layout_flow
      } else {
        vl.item_flow_offset(item) + (if vl.is_grid { cp_l } else { 0.0 })
      }
      flow -= flow_offset
      if cols.loops_cols {
        let col = item - vl.line_first_item(line)
        flow += vl.column_start(cols.window_col(vl, line, item)) -
          vl.column_start(col)
      }
      let scroll_p = pos + vl.item_line_offset(item)
      let (fx, fy) = if is_horz { (scroll_p, flow) } else { (flow, scroll_p) }
      sol.list_row_boxes[(hid, child_idx)] = (fx, fy, bw, bh)
      sol.list_row_ltr[(hid, child_idx)] = is_ltr
    }
  }
}

///|
/// Shift scroll offset and running physics when content above the first visible
/// anchor item changes size, preventing jumps while scrolled away from 0.
fn ScrollState::anchor_scroll_if_moved(
  self : ScrollState,
  f : Frame,
  lists : Array[ComponentListState],
  lists_by_id : Map[Int32, Int32],
) -> Unit {
  if self.anchor_item < 0 || self.infinite(f) {
    return
  }
  guard self.virtual_layout is Some(vl) else { return }
  let mut item = self.anchor_item
  if self.anchor_host_id < 0 {
    if vl.item_count != self.anchor_count {
      return
    }
  } else {
    item = -1
    for seg, hid in self.virtual_segment_hosts {
      if hid != self.anchor_host_id || f.objects[hid].kind != 559 {
        continue
      }
      guard lists_by_id.get(hid) is Some(lidx) else { continue }
      let ls = lists[lidx]
      let first = vl.segment_start[seg]
      let local_i = self.anchor_item - first
      if local_i >= 0 &&
        local_i < ls.items.length() &&
        ls.items[local_i].item_id == self.anchor_item_id {
        item = self.anchor_item
        break
      }
      for r_idx, row_opt in ls.rows {
        if row_opt is Some(r) && r.item_id == self.anchor_item_id {
          item = first + r_idx
          break
        }
      }
      if item >= 0 {
        break
      }
    }
    if item < 0 || item >= vl.item_count {
      return
    }
  }
  let line = vl.line_of_item(item)
  guard vl.line_laid_out(line) else { return }
  let moved = vl.line_start(line) - self.anchor_start
  if moved == 0.0 || !moved.is_finite() {
    return
  }
  let offset = if self.virtual_is_column {
    self.offset_y
  } else {
    self.offset_x
  }
  if offset >= 0.0 {
    return
  }
  if self.virtual_is_column {
    self.offset_y -= moved
    self.last_frame_y -= moved
    self.physics.shift(0.0, -moved)
  } else {
    self.offset_x -= moved
    self.last_frame_x -= moved
    self.physics.shift(-moved, 0.0)
  }
  self.sync_to_pose(f)
}

///|
/// Fast read-only check for whether any board in this subtree has an active
/// virtualized `ScrollConstraint (521)`. Lets static and non-virtualized
/// players skip extra layout solves during `sync_lists`.
fn Scene::has_virtual_scrolls(self : Scene) -> Bool {
  self.scrolls.any(s => s.virtualize(self.frame)) ||
  self.any_child(inst => inst.scene.has_virtual_scrolls())
}

///|
fn capture_pooled_row_snapshot(inst : NestedInstance) -> PooledRowSnapshot {
  let scrolls = inst.scene.scrolls
  {
    scroll_offsets: scrolls.map(sc => (sc.offset_x, sc.offset_y)),
    inner_pools: scrolls.map(sc => {
      sc.pooled_rows.map((_, stack) => stack.copy())
    }),
  }
}

///|
fn apply_pooled_row_snapshot(
  inst : NestedInstance,
  snap : PooledRowSnapshot,
) -> Unit {
  inst.layout_ready = true
  let n = inst.scene.scrolls.length().min(snap.scroll_offsets.length())
  for i in 0..<n {
    let sc = inst.scene.scrolls[i]
    let (ox, oy) = snap.scroll_offsets[i]
    if ox.is_finite() {
      sc.offset_x = ox
      sc.last_frame_x = ox
      sc.synced_x = ox
    }
    if oy.is_finite() {
      sc.offset_y = oy
      sc.last_frame_y = oy
      sc.synced_y = oy
    }
    sc.sync_to_pose(inst.scene.frame)
    if i < snap.inner_pools.length() {
      sc.pooled_rows.clear()
      for k, v in snap.inner_pools[i] {
        sc.pooled_rows[k] = v.copy()
      }
    }
  }
}

///|
/// Reconcile mounted row windows for all virtualized `ScrollConstraint (521)`
/// instances on one artboard, then recurse into nested artboards and mounted
/// list rows. Never called from `picture()`.
fn Scene::sync_virtual_scrolls(
  self : Scene,
  sync : ListSync,
  parent_path : String,
  parent_ctx : Array[Int32],
  depth : Int32,
  size_override? : (Double, Double),
  parent_is_ltr~ : Bool = true,
) -> Bool {
  if depth > MAX_NESTED_DEPTH {
    return false
  }
  guard self.has_virtual_scrolls() else { return false }
  let { store, ancestors, reclaim_vm, .. } = sync
  let { frame, scrolls, nested, lists, lists_by_id, .. } = self
  let (w, h) = frame.dimensions(size_override)
  let collapsed = frame.compute_collapsed()
  let mut any_changed = false
  let has_virt = scrolls.any(s => s.virtualize(frame))
  let solve = fn() { self.layout((w, h), collapsed, parent_is_ltr) }
  let mut layout = solve()

  if has_virt {
    for _ in 0..<2 {
      let mut pass_changed = false
      let mut size_changed = false
      for s in scrolls {
        guard s.virtualize(frame) else { continue }
        if !s.is_active_in_frame(frame, layout, collapsed) {
          continue
        }
        s.refresh_virtual_layout(frame, layout, collapsed, lists, lists_by_id)
        s.anchor_scroll_if_moved(frame, lists, lists_by_id)
        guard s.virtual_layout is Some(vl) else { continue }
        let (vp_w, vp_h, cw, ch, _, _) = s.extents(frame, layout)
        let (win, _, _, cols) = s.virtual_window(
          frame, layout, vl, vp_w, vp_h, cw, ch,
        )
        let windows : Map[Int32, (ComponentListState, Map[Int32, Bool])] = Map([])
        for hid in s.virtual_segment_hosts {
          if frame.objects[hid].kind == 559 && lists_by_id.get(hid) is Some(i) {
            windows[hid] = (lists[i], Map([]))
          }
        }
        for line in win.start..<=win.end {
          for item in cols.line_items(vl, line) {
            let seg = vl.segment_of(item)
            guard s.virtual_segment_hosts.get(seg) is Some(hid) &&
              windows.get(hid) is Some((_, window)) else {
              continue
            }
            let idx = item - vl.segment_start[seg]
            let visible = win.is_visible(line) &&
              (
                !cols.windows_cols ||
                cols.win.is_visible(cols.window_col(vl, line, item))
              )
            window.update_or_default(idx, visible, before => before || visible)
          }
        }

        // 1. Recycle realized rows that left the window (flushing pointer exits & blur).
        for hid, entry in windows {
          let (ls, window) = entry
          for r_idx, slot in ls.rows {
            if !window.contains(r_idx) && slot is Some(row) {
              let stack = s.pooled_rows.get_or_init((hid, row.board_id), () => {
                []
              })
              if stack.length() < MAX_POOLED_ROW_SNAPSHOTS {
                stack.push(capture_pooled_row_snapshot(row.inst))
              }
              sync.unmount(ls, r_idx, row, parent_path, parent_ctx)
              ls.rows[r_idx] = None
              pass_changed = true
            }
          }
        }

        // 2. Realize items that entered the window in screen order.
        for (ls, window) in windows.values() {
          ls.window = window
          let (_, list_source) = resolve_list_items_for_host(
            ls, store, parent_ctx, reclaim_vm,
          )
          for r_idx in window.keys() {
            guard ls.rows.get(r_idx) is Some(None) &&
              ls.items.get(r_idx) is Some(item) &&
              ls.item_boards.get(r_idx) is Some(bid) else {
              continue
            }
            if sync.mount(
                ls.spec.id,
                item,
                bid,
                list_source,
                depth,
                parent_ctx,
                scroll=s,
              )
              is Some(row) {
              let path = list_row_source_path(parent_path, ls, r_idx)
              ignore(sync.sync_row(row, path, parent_ctx, list_source, depth))
              ls.rows[r_idx] = Some(row)
              pass_changed = true
            }
          }
        }

        // 3. Record scroll anchor on the first visible laid-out item.
        s.anchor_item = -1
        s.anchor_host_id = -1
        s.anchor_item_id = 0UL
        if !s.infinite(frame) && !win.is_empty() {
          for line in win.visible_start..<=win.visible_end {
            guard vl.line_laid_out(line) else { break }
            let picked = cols.first_visible_item(vl, line)
            if picked >= 0 {
              s.anchor_item = picked
              s.anchor_start = vl.line_start(line)
              s.anchor_count = vl.item_count
              let seg = vl.segment_of(picked)
              if s.virtual_segment_hosts.get(seg) is Some(hid) &&
                windows.get(hid) is Some((list, _)) &&
                list.items.get(picked - vl.segment_start[seg]) is Some(item) {
                s.anchor_host_id = hid
                s.anchor_item_id = item.item_id
              }
              break
            }
          }
        }
      }

      if pass_changed {
        any_changed = true
      }

      // Re-solve layout with the newly mounted window and report measured sizes
      // back ONLY for uncollapsed, visible items (never while collapsed under
      // display:none, matching `ArtboardComponentList::updateLayoutBounds`).
      layout = solve()
      for s in scrolls {
        if !s.virtualize(frame) ||
          !s.is_active_in_frame(frame, layout, collapsed) {
          continue
        }
        for hid in s.virtual_segment_hosts {
          if frame.objects[hid].kind != 559 ||
            is_collapsed(collapsed, hid) ||
            layout.hidden.contains(hid) {
            continue
          }
          guard lists_by_id.get(hid) is Some(lidx) else { continue }
          let ls = lists[lidx]
          let has_visible = ls.window.values().any(visible => visible)
          for i, slot in ls.rows {
            if slot is Some(_) &&
              (!has_visible || ls.window.get(i) is Some(true)) &&
              layout.list_row_boxes.get((hid, i)) is Some((_, _, w, h)) &&
              ls.set_item_size_at(i, w, h) {
              size_changed = true
            }
          }
        }
        if size_changed {
          s.refresh_virtual_layout(frame, layout, collapsed, lists, lists_by_id)
        }
      }
      if !pass_changed && !size_changed {
        break
      }
    }
  }

  // Recurse into static nested artboards and mounted list rows.
  for inst in nested {
    let hid = inst.spec.id
    if is_collapsed(collapsed, hid) {
      continue
    }
    let child_size = frame.nested_size(hid, layout)
    let child_ctx = inst.effective_vm_context(store, parent_ctx)
    let child_path = join_source_path(parent_path, nested_path_label(inst))
    if inst.scene.sync_virtual_scrolls(
        sync,
        child_path,
        child_ctx,
        depth + 1,
        size_override?=child_size,
      ) {
      any_changed = true
    }
  }
  for list_state in lists {
    let hid = list_state.spec.id
    if is_collapsed(collapsed, hid) {
      continue
    }
    let (_, list_source) = resolve_list_items_for_host(
      list_state, store, parent_ctx, reclaim_vm,
    )
    for row_idx, row_opt in list_state.rows {
      guard row_opt is Some(row) else { continue }
      let (row_size, row_ltr) = layout.row_slot((hid, row_idx))
      let row_ctx = row.inst.effective_vm_context(store, parent_ctx)
      let row_path = list_row_source_path(parent_path, list_state, row_idx)
      ancestors.push((row.board_id, list_source))
      if row.inst.scene.sync_virtual_scrolls(
          sync,
          row_path,
          row_ctx,
          depth + 1,
          size_override?=row_size,
          parent_is_ltr=row_ltr,
        ) {
        any_changed = true
      }
      ignore(ancestors.pop())
    }
  }
  any_changed
}
