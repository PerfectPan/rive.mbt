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
  min_tracks : Int32,
) -> (Array[Double], Double) {
  let count = templates.length().max(contents.length()).max(min_tracks).max(1)
  let auto_default : GridTrackDef = { min: Auto, max: Auto, }
  let defs : Array[GridTrackDef] = Array::makei(count, fn(i) {
    if i < templates.length() {
      templates[i]
    } else if !autos.is_empty() {
      autos[grid_pos_mod(i - templates.length(), autos.length())]
    } else {
      auto_default
    }
  })
  let sizes : Array[Double] = Array::make(count, 0.0)
  let mut fixed_used = gap * (count - 1).to_double().max(0.0)
  let mut total_fr = 0.0
  for i in 0..<count {
    let content_sz = if i < contents.length() { contents[i] } else { 0.0 }
    match defs[i].max {
      Points(v) => {
        let s = v.max(0.0)
        sizes[i] = s
        fixed_used += s
      }
      Percent(v) => {
        let s = (inner_avail * v / 100.0).max(0.0)
        sizes[i] = s
        fixed_used += s
      }
      Fr(fv) => {
        total_fr += fv.max(0.0)
        sizes[i] = content_sz
      }
      Auto => {
        let mut s = content_sz
        match defs[i].min {
          Points(v) => s = s.max(v.max(0.0))
          Percent(v) => s = s.max((inner_avail * v / 100.0).max(0.0))
          _ => ()
        }
        sizes[i] = s
        fixed_used += s
      }
    }
  }
  if total_fr > 0.0 {
    let rem = (inner_avail - fixed_used).max(0.0)
    for i in 0..<count {
      if defs[i].max is Fr(fv) {
        let share = rem * fv.max(0.0) / total_fr
        let min_s = match defs[i].min {
          Points(v) => v.max(0.0)
          Percent(v) => (inner_avail * v / 100.0).max(0.0)
          _ => 0.0
        }
        sizes[i] = share.max(min_s)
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
fn ScrollState::content_main_axis_is_column(
  self : ScrollState,
  f : Frame,
) -> Bool {
  let st = f.read_layout_style(self.spec.content)
  st.flex_direction == 0 || st.flex_direction == 1
}

///|
fn ScrollState::content_is_grid(self : ScrollState, f : Frame) -> Bool {
  f.read_layout_style(self.spec.content).layout_type == 1
}

///|
fn ScrollState::content_wraps_lines(self : ScrollState, f : Frame) -> Bool {
  let st = f.read_layout_style(self.spec.content)
  st.layout_type == 0 && (st.flex_wrap == 1 || st.flex_wrap == 2)
}

///|
fn ScrollState::scroll_children_are_lists(
  self : ScrollState,
  f : Frame,
  collapsed : Array[Bool],
) -> Bool {
  let children : Array[Int32] = []
  collect_direct_scroll_children(f, self.spec.content, collapsed, children)
  for cid in children {
    if f.objects[cid].kind != 559 {
      return false
    }
  }
  true
}

///|
fn ScrollState::compute_virtual_axes(
  self : ScrollState,
  f : Frame,
  collapsed : Array[Bool],
) -> (Bool, Bool, Bool) {
  if !self.virtualize(f) {
    return (self.content_main_axis_is_column(f), false, false)
  }
  let is_grid = self.content_is_grid(f) &&
    self.direction(f) != 0 &&
    self.scroll_children_are_lists(f, collapsed)
  let windows_cols = is_grid && (!self.infinite(f) || self.direction(f) == 2)
  let is_col = if is_grid {
    true
  } else {
    let main_col = self.content_main_axis_is_column(f)
    if self.content_wraps_lines(f) {
      !main_col
    } else {
      main_col
    }
  }
  (is_col, is_grid, windows_cols)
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
    self.virtual_valid = false
    self.virtual_windows_columns = false
    return
  }
  let (is_col, is_grid, windows_cols) = self.compute_virtual_axes(f, collapsed)
  self.virtual_is_column = is_col
  self.virtual_windows_columns = windows_cols
  let is_horz = !is_col

  let children : Array[Int32] = []
  collect_direct_scroll_children(f, self.spec.content, collapsed, children)
  self.virtual_segment_hosts = children.copy()

  let style = f.read_layout_style(self.spec.content)
  let (vw, vh) = scroll_box_size(f, sol, self.spec.viewport)
  let (raw_cw, raw_ch) = scroll_box_size(f, sol, self.spec.content)
  let cw = if raw_cw > 0.0 { raw_cw } else { vw }
  let ch = if raw_ch > 0.0 { raw_ch } else { vh }
  let gap_h = resolve_unit(style.gap_h, style.gap_h_units, cw)
  let gap_v = resolve_unit(style.gap_v, style.gap_v_units, ch)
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
  let wraps = !is_grid && self.content_wraps_lines(f)

  let vl = match self.virtual_layout {
    Some(existing) => existing
    None => VirtualLayout::new()
  }

  if is_grid {
    let (t_cols, t_rows, a_cols, a_rows) = read_grid_tracks(
      f,
      self.spec.content,
    )
    let col_count = t_cols.length().max(1)
    let row_count = t_rows.length()
    // First pass: collect per-row and per-column content contributions across all items.
    vl.begin_grid(gap_v, col_count, cross_align, column_gap=gap_h, row_count~)
    for cid in children {
      vl.begin_segment()
      if f.objects[cid].kind == 559 {
        if lists_by_id.get(cid) is Some(lidx) {
          let ls = lists[lidx]
          for i in 0..<ls.items.length() {
            let (iw, ih) = ls.item_size_at(i)
            vl.add_item(ih, raw_flow_extent=iw)
          }
        }
      } else {
        let (bw, bh) = scroll_box_size(f, sol, cid)
        vl.add_item(bh, raw_flow_extent=bw)
      }
    }
    vl.end()
    let inner_w = (cw - cp_l - cp_r).max(0.0)
    let inner_h = (ch - cp_t - cp_b).max(0.0)
    let (col_starts, _) = resolve_virtual_grid_axis(
      t_cols,
      a_cols,
      vl.column_contents,
      inner_w,
      gap_h,
      col_count,
    )
    let (row_starts, _) = resolve_virtual_grid_axis(
      t_rows,
      a_rows,
      vl.row_contents,
      inner_h,
      gap_v,
      row_count.max(vl.line_count),
    )
    // Second pass: rebuild with resolved grid track starts so item flow/line offsets match tracks.
    vl.begin_grid(gap_v, col_count, cross_align, column_gap=gap_h, row_count~)
    for s in col_starts {
      vl.column_starts.push(s)
    }
    for s in row_starts {
      vl.row_starts.push(s)
    }
    for cid in children {
      vl.begin_segment()
      if f.objects[cid].kind == 559 {
        if lists_by_id.get(cid) is Some(lidx) {
          let ls = lists[lidx]
          for i in 0..<ls.items.length() {
            let (iw, ih) = ls.item_size_at(i)
            vl.add_item(ih, raw_flow_extent=iw)
          }
        }
      } else {
        let (bw, bh) = scroll_box_size(f, sol, cid)
        vl.add_item(bh, raw_flow_extent=bw)
      }
    }
    vl.end()
    vl.flow_from_layout = false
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
        resolve_unit(style.mar_t, style.mar_t_units, vp_inner_w) +
        resolve_unit(style.mar_b, style.mar_b_units, vp_inner_w)
      } else {
        resolve_unit(style.mar_l, style.mar_l_units, vp_inner_w) +
        resolve_unit(style.mar_r, style.mar_r_units, vp_inner_w)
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
    vl.flow_from_layout = false
    for cid in children {
      vl.begin_segment()
      if f.objects[cid].kind == 559 {
        if lists_by_id.get(cid) is Some(lidx) {
          let ls = lists[lidx]
          for i in 0..<ls.items.length() {
            let (iw, ih) = ls.item_size_at(i)
            if is_horz {
              vl.add_item(iw, raw_flow_extent=ih)
            } else {
              vl.add_item(ih, raw_flow_extent=iw)
            }
          }
        }
      } else {
        let (bw, bh) = scroll_box_size(f, sol, cid)
        if is_horz {
          vl.add_item(bw, raw_flow_extent=bh)
        } else {
          vl.add_item(bh, raw_flow_extent=bw)
        }
      }
    }
    vl.end()
  } else {
    let line_gap = if is_horz { gap_h } else { gap_v }
    vl.begin_linear(line_gap)
    vl.flow_from_layout = true
    for cid in children {
      vl.begin_segment()
      if f.objects[cid].kind == 559 {
        if lists_by_id.get(cid) is Some(lidx) {
          let ls = lists[lidx]
          for i in 0..<ls.items.length() {
            let (iw, ih) = ls.item_size_at(i)
            if is_horz {
              vl.add_item(iw, raw_flow_extent=ih)
            } else {
              vl.add_item(ih, raw_flow_extent=iw)
            }
          }
        }
      } else {
        let (bw, bh) = scroll_box_size(f, sol, cid)
        if is_horz {
          vl.add_item(bw, raw_flow_extent=bh)
        } else {
          vl.add_item(bh, raw_flow_extent=bw)
        }
      }
    }
    vl.end()
  }

  self.virtual_layout = Some(vl)
  self.virtual_valid = true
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
  let mut seg = -1
  for i, hid in self.virtual_segment_hosts {
    if hid == host_id {
      seg = i
      break
    }
  }
  if seg < 0 || seg >= vl.segment_start.length() {
    return (0.0, 0.0)
  }
  let item = vl.segment_start[seg] + row_idx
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
fn virtual_scroll_hug_size(
  f : Frame,
  content_id : Int32,
  scrolls : Array[ScrollState],
  lists : Array[ComponentListState],
  lists_by_id : Map[Int32, Int32],
  collapsed : Array[Bool],
  pad_h : Double,
  pad_v : Double,
  avail_w : Double,
  avail_h : Double,
) -> (Double, Double)? {
  let mut found : ScrollState? = None
  for s in scrolls {
    if s.spec.content == content_id && s.virtualize(f) {
      found = Some(s)
      break
    }
  }
  guard found is Some(s) else { return None }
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
      let gh = vl.extent()
      return Some((gw + pad_h, gh + pad_v))
    }
    if vl.wraps {
      let mut widest = 0.0
      for u in vl.line_used {
        if u > widest {
          widest = u
        }
      }
      return if s.virtual_is_column {
        Some((widest + pad_h, vl.extent() + pad_v))
      } else {
        Some((vl.extent() + pad_h, widest + pad_v))
      }
    }
    let mut max_cross = 0.0
    for hid in s.virtual_segment_hosts {
      if f.objects[hid].kind == 559 {
        if lists_by_id.get(hid) is Some(lidx) {
          let ls = lists[lidx]
          for i in 0..<ls.items.length() {
            let (iw, ih) = ls.item_size_at(i)
            let c = if s.virtual_is_column { iw } else { ih }
            if c > max_cross {
              max_cross = c
            }
          }
        }
      }
    }
    return if s.virtual_is_column {
      Some((max_cross + pad_h, vl.extent() + pad_v))
    } else {
      Some((vl.extent() + pad_h, max_cross + pad_v))
    }
  }
  // Before the first VirtualLayout build, estimate directly from list item_sizes.
  let (is_col, is_grid, _) = s.compute_virtual_axes(f, collapsed)
  let style = f.read_layout_style(content_id)
  let gap_h = resolve_unit(style.gap_h, style.gap_h_units, avail_w)
  let gap_v = resolve_unit(style.gap_v, style.gap_v_units, avail_h)
  let children : Array[Int32] = []
  collect_direct_scroll_children(f, content_id, collapsed, children)
  if is_grid {
    let (t_cols, t_rows, a_cols, a_rows) = read_grid_tracks(f, content_id)
    let col_count = t_cols.length().max(1)
    let col_c : Array[Double] = Array::make(col_count, 0.0)
    let row_c : Array[Double] = []
    let mut total_items = 0
    for cid in children {
      if f.objects[cid].kind == 559 && lists_by_id.get(cid) is Some(lidx) {
        let ls = lists[lidx]
        for i in 0..<ls.items.length() {
          let (iw, ih) = ls.item_size_at(i)
          let c = total_items % col_count
          let r = total_items / col_count
          if iw > col_c[c] {
            col_c[c] = iw
          }
          while row_c.length() <= r {
            row_c.push(0.0)
          }
          if ih > row_c[r] {
            row_c[r] = ih
          }
          total_items += 1
        }
      }
    }
    if total_items == 0 {
      return None
    }
    let (_, gw) = resolve_virtual_grid_axis(
      t_cols,
      a_cols,
      col_c,
      (avail_w - pad_h).max(0.0),
      gap_h,
      col_count,
    )
    let (_, gh) = resolve_virtual_grid_axis(
      t_rows,
      a_rows,
      row_c,
      (avail_h - pad_v).max(0.0),
      gap_v,
      t_rows.length().max(row_c.length()),
    )
    return Some((gw + pad_h, gh + pad_v))
  }
  let mut sum_main = 0.0
  let mut max_cross = 0.0
  let mut count = 0
  let main_gap = if is_col { gap_v } else { gap_h }
  for cid in children {
    if f.objects[cid].kind == 559 && lists_by_id.get(cid) is Some(lidx) {
      let ls = lists[lidx]
      for i in 0..<ls.items.length() {
        let (iw, ih) = ls.item_size_at(i)
        if count > 0 {
          sum_main += main_gap
        }
        if is_col {
          sum_main += ih
          if iw > max_cross {
            max_cross = iw
          }
        } else {
          sum_main += iw
          if ih > max_cross {
            max_cross = ih
          }
        }
        count += 1
      }
    }
  }
  if count == 0 {
    return None
  }
  if is_col {
    Some((max_cross + pad_h, sum_main + pad_v))
  } else {
    Some((sum_main + pad_h, max_cross + pad_v))
  }
}

///|
/// Pure read-only virtual row placement used by `apply_scroll_offsets` during
/// `solve_layout` so `picture()`, hit-testing, focus bounds, and semantics all
/// observe exact scrolled/wrapped/looped row boxes without mutating player state.
fn apply_virtual_scroll_placements(
  f : Frame,
  sol : LayoutSolution,
  collapsed : Array[Bool],
  state : ScrollState,
  lists : Array[ComponentListState],
  lists_by_id : Map[Int32, Int32],
) -> Unit {
  guard state.virtual_layout is Some(vl) else { return }
  if vl.item_count <= 0 || vl.line_count <= 0 {
    return
  }
  let is_col = state.virtual_is_column
  let is_horz = !is_col
  let is_inf = state.infinite(f)
  let (vp_w, vp_h, cw, ch, _, _) = state.extents(f, sol)
  let content_size = if is_horz { cw } else { ch }
  if content_size <= 0.0 {
    return
  }
  let (ox, oy) = state.clamped_offsets(f, sol)
  let scroll_offset = if is_col { oy } else { ox }
  let norm_offset = normalize_virtual_offset(
    scroll_offset, content_size, is_inf,
  )
  let vp_size = if is_horz { vp_w } else { vp_h }
  let buf = state.virtualize_buffer(f).min(vl.item_count)
  let win = vl.window(norm_offset, vp_size, is_inf, buf)
  if win.is_empty() {
    return
  }

  let (content_x_in_vp, _, _, _) = match sol.boxes.get(state.spec.content) {
    Some(b) => b
    None => (0.0, 0.0, cw, ch)
  }
  let (cp_l, cp_r, cp_t, cp_b) = scroll_layout_padding(
    f,
    state.spec.content,
    cw,
    ch,
  )
  let scrolls_flow = if is_col {
    state.constrains_x(f)
  } else {
    state.constrains_y(f)
  }
  let mut flow_offset = if scrolls_flow {
    -(if is_col { ox } else { oy })
  } else {
    0.0
  }
  let windows_cols = state.virtual_windows_columns && vl.is_grid
  let loops_cols = windows_cols && is_inf
  let mut col_start = flow_offset - content_x_in_vp
  let col_cycle = vl.column_cycle_extent()
  if loops_cols && col_cycle > 0.0 {
    let cycles = (col_start / col_cycle).floor() * col_cycle
    flow_offset -= cycles
    col_start -= cycles
  }
  let (vp_full_w, _) = scroll_box_size(f, sol, state.spec.viewport)
  let cols_win = if windows_cols {
    vl.column_window(col_start, vp_full_w, buf, loops_cols)
  } else {
    VirtualWindow::empty()
  }
  let window_col = fn(line : Int32, item : Int32) -> Int32 {
    let col = item - vl.line_first_item(line)
    if loops_cols {
      cols_win.start + vl.wrap_column(col - cols_win.start)
    } else {
      col
    }
  }
  let in_cols = fn(line : Int32, item : Int32) -> Bool {
    if !windows_cols {
      return true
    }
    let col = window_col(line, item)
    col >= cols_win.start && col <= cols_win.end
  }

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
    let first = vl.line_first_item(line)
    let last = vl.line_last_item(line)
    if first > last {
      continue
    }
    let line_items : Array[Int32] = []
    if loops_cols {
      for c in cols_win.start..<=cols_win.end {
        let item = first + vl.wrap_column(c)
        if item <= last {
          line_items.push(item)
        }
      }
    } else {
      for item in first..<=last {
        if in_cols(line, item) {
          line_items.push(item)
        }
      }
    }
    for item in line_items {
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
      let mut flow = if vl.flow_from_layout {
        layout_flow
      } else {
        vl.item_flow_offset(item) + (if vl.is_grid { cp_l } else { 0.0 })
      }
      flow -= flow_offset
      if loops_cols {
        let col = item - vl.line_first_item(line)
        flow += vl.column_start(window_col(line, item)) - vl.column_start(col)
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
  if !vl.line_laid_out(line) {
    return
  }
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
fn has_any_virtual_scrolls(
  frame : Frame,
  scrolls : Array[ScrollState],
  nested : Array[NestedInstance],
  lists : Array[ComponentListState],
) -> Bool {
  for s in scrolls {
    if s.virtualize(frame) {
      return true
    }
  }
  for inst in nested {
    if has_any_virtual_scrolls(
        inst.frame,
        inst.scrolls,
        inst.nested,
        inst.lists,
      ) {
      return true
    }
  }
  for list_state in lists {
    for row_opt in list_state.rows {
      if row_opt is Some(row) &&
        has_any_virtual_scrolls(
          row.inst.frame,
          row.inst.scrolls,
          row.inst.nested,
          row.inst.lists,
        ) {
        return true
      }
    }
  }
  false
}

///|
/// Mark all mounted list rows as layout-ready after their first frame settles.
fn mark_virtual_rows_layout_ready(
  nested : Array[NestedInstance],
  lists : Array[ComponentListState],
) -> Unit {
  for inst in nested {
    inst.layout_ready = true
    mark_virtual_rows_layout_ready(inst.nested, inst.lists)
  }
  for list_state in lists {
    for row_opt in list_state.rows {
      if row_opt is Some(row) {
        row.inst.layout_ready = true
        mark_virtual_rows_layout_ready(row.inst.nested, row.inst.lists)
      }
    }
  }
}

///|
fn capture_pooled_row_snapshot(inst : NestedInstance) -> PooledRowSnapshot {
  let scroll_offsets : Array[(Double, Double)] = []
  let inner_pools : Array[Map[(Int32, Int32), Array[PooledRowSnapshot]]] = []
  for sc in inst.scrolls {
    scroll_offsets.push((sc.offset_x, sc.offset_y))
    let copied : Map[(Int32, Int32), Array[PooledRowSnapshot]] = Map([])
    for k, v in sc.pooled_rows {
      copied[k] = v.copy()
    }
    inner_pools.push(copied)
  }
  { scroll_offsets, inner_pools, }
}

///|
fn apply_pooled_row_snapshot(
  inst : NestedInstance,
  snap : PooledRowSnapshot,
) -> Unit {
  inst.layout_ready = true
  let n = inst.scrolls.length().min(snap.scroll_offsets.length())
  for i in 0..<n {
    let sc = inst.scrolls[i]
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
    sc.sync_to_pose(inst.frame)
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
fn sync_virtual_scrolls_artboard(
  boards : Array[Board],
  frame : Frame,
  media : Media,
  scrolls : Array[ScrollState],
  scroll_bars : Array[ScrollBarState],
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  lists : Array[ComponentListState],
  lists_by_id : Map[Int32, Int32],
  parent_path : String,
  store : VmStore,
  parent_ctx : Array[Int32],
  depth : Int32,
  budget : Ref[Int32],
  focus : FocusManager,
  queue : EventQueue,
  next_scope : Ref[Int32],
  next_row_key : Ref[Int32],
  ancestors : Array[(Int32, (Int32, Int32)?)],
  reclaim_vm : Ref[Bool],
  size_override? : (Double, Double),
  parent_is_ltr~ : Bool = true,
) -> Bool {
  if depth > MAX_NESTED_DEPTH {
    return false
  }
  if !has_any_virtual_scrolls(frame, scrolls, nested, lists) {
    return false
  }
  let (w, h) = match size_override {
    Some(sz) => sz
    None => (frame.num(0, 7, 0.0), frame.num(0, 8, 0.0))
  }
  let collapsed = frame.compute_collapsed()
  let mut any_changed = false

  let mut has_virt = false
  for s in scrolls {
    if s.virtualize(frame) {
      has_virt = true
      break
    }
  }

  let mut layout = frame.solve_layout(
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

  if has_virt {
    let mut pass = 0
    while pass < 2 {
      let mut pass_changed = false
      let mut size_changed = false
      for s in scrolls {
        if !s.virtualize(frame) {
          continue
        }
        if !s.is_active_in_frame(frame, layout, collapsed) {
          continue
        }
        s.refresh_virtual_layout(frame, layout, collapsed, lists, lists_by_id)
        s.anchor_scroll_if_moved(frame, lists, lists_by_id)
        guard s.virtual_layout is Some(vl) else { continue }
        let is_col = s.virtual_is_column
        let is_horz = !is_col
        let is_inf = s.infinite(frame)
        let (vp_w, vp_h, cw, ch, _, _) = s.extents(frame, layout)
        let content_size = if is_horz { cw } else { ch }

        let used_by_host : Map[Int32, Set[Int32]] = Map([])
        let order_by_host : Map[Int32, Array[Int32]] = Map([])
        let visible_by_host : Map[Int32, Set[Int32]] = Map([])
        for hid in s.virtual_segment_hosts {
          if frame.objects[hid].kind == 559 {
            used_by_host[hid] = Set([])
            order_by_host[hid] = []
            visible_by_host[hid] = Set([])
          }
        }

        let mut win = VirtualWindow::empty()
        let mut cols_win = VirtualWindow::empty()
        let windows_cols = s.virtual_windows_columns && vl.is_grid
        let loops_cols = windows_cols && is_inf

        if content_size > 0.0 && vl.item_count > 0 && vl.line_count > 0 {
          let (ox, oy) = s.clamped_offsets(frame, layout)
          let scroll_offset = if is_col { oy } else { ox }
          let norm_off = normalize_virtual_offset(
            scroll_offset, content_size, is_inf,
          )
          let vp_size = if is_horz { vp_w } else { vp_h }
          let buf = s.virtualize_buffer(frame).min(vl.item_count)
          win = vl.window(norm_off, vp_size, is_inf, buf)

          let (content_x_in_vp, _, _, _) = match
            layout.boxes.get(s.spec.content) {
            Some(b) => b
            None => (0.0, 0.0, cw, ch)
          }
          let scrolls_flow = if is_col {
            s.constrains_x(frame)
          } else {
            s.constrains_y(frame)
          }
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
          let (vp_full_w, _) = scroll_box_size(frame, layout, s.spec.viewport)
          if windows_cols {
            cols_win = vl.column_window(col_start, vp_full_w, buf, loops_cols)
          }
          let window_col = fn(line : Int32, item : Int32) -> Int32 {
            let col = item - vl.line_first_item(line)
            if loops_cols {
              cols_win.start + vl.wrap_column(col - cols_win.start)
            } else {
              col
            }
          }
          let in_cols = fn(line : Int32, item : Int32) -> Bool {
            if !windows_cols {
              return true
            }
            let col = window_col(line, item)
            col >= cols_win.start && col <= cols_win.end
          }

          if !win.is_empty() {
            for line in win.start..<=win.end {
              let line_vis = win.is_visible(line)
              let first = vl.line_first_item(line)
              let last = vl.line_last_item(line)
              if first > last {
                continue
              }
              let line_items : Array[Int32] = []
              if loops_cols {
                for c in cols_win.start..<=cols_win.end {
                  let item = first + vl.wrap_column(c)
                  if item <= last {
                    line_items.push(item)
                  }
                }
              } else {
                for item in first..<=last {
                  if in_cols(line, item) {
                    line_items.push(item)
                  }
                }
              }
              for item in line_items {
                let seg = vl.segment_of(item)
                if seg < 0 || seg >= s.virtual_segment_hosts.length() {
                  continue
                }
                let hid = s.virtual_segment_hosts[seg]
                if frame.objects[hid].kind != 559 {
                  continue
                }
                let child_idx = item - vl.segment_start[seg]
                let item_vis = line_vis &&
                  (!windows_cols || cols_win.is_visible(window_col(line, item)))
                if used_by_host.get(hid) is Some(uset) {
                  if !uset.contains(child_idx) {
                    uset.insert(child_idx)
                    if order_by_host.get(hid) is Some(ord) {
                      ord.push(child_idx)
                    }
                  }
                }
                if item_vis && visible_by_host.get(hid) is Some(vset) {
                  vset.insert(child_idx)
                }
              }
            }
          }
        }

        // 1. Recycle realized rows that left the window (flushing pointer exits & blur).
        for hid in s.virtual_segment_hosts {
          if frame.objects[hid].kind != 559 {
            continue
          }
          guard lists_by_id.get(hid) is Some(lidx) else { continue }
          let ls = lists[lidx]
          let uset = used_by_host.get(hid).unwrap_or(Set([]))
          for r_idx in 0..<ls.rows.length() {
            if !uset.contains(r_idx) && ls.rows[r_idx] is Some(row) {
              let pool_key = (hid, row.board_id)
              let snap = capture_pooled_row_snapshot(row.inst)
              match s.pooled_rows.get(pool_key) {
                Some(stack) =>
                  if stack.length() < MAX_POOLED_ROW_SNAPSHOTS {
                    stack.push(snap)
                  }
                None => s.pooled_rows[pool_key] = [snap]
              }
              teardown_list_row(
                ls, r_idx, row, parent_path, store, parent_ctx, budget, focus, queue,
                reclaim_vm,
              )
              ls.rows[r_idx] = None
              pass_changed = true
            }
          }
        }

        // 2. Realize items that entered the window in screen order.
        for hid in s.virtual_segment_hosts {
          if frame.objects[hid].kind != 559 {
            continue
          }
          guard lists_by_id.get(hid) is Some(lidx) else { continue }
          let ls = lists[lidx]
          let ord = order_by_host.get(hid).unwrap_or([])
          let vset = visible_by_host.get(hid).unwrap_or(Set([]))
          ls.window_order.clear()
          ls.window_visible.clear()
          for idx in ord {
            ls.window_order.push(idx)
          }
          for idx in vset {
            ls.window_visible.insert(idx)
          }
          let (_, list_source) = resolve_list_items_for_host(
            ls, store, parent_ctx, reclaim_vm,
          )
          for r_idx in ord {
            if r_idx < 0 ||
              r_idx >= ls.rows.length() ||
              r_idx >= ls.items.length() ||
              r_idx >= ls.item_boards.length() {
              continue
            }
            if ls.rows[r_idx] is Some(_) {
              continue
            }
            let bid = ls.item_boards[r_idx]
            if bid < 0 ||
              refuses_nested_list_row(ancestors, bid, list_source, depth) {
              continue
            }
            let item = ls.items[r_idx]
            let row_key = next_row_key.val
            next_row_key.val += 1
            if build_list_row_instance(
                boards,
                ls.spec.id,
                bid,
                item.inst_id,
                row_key,
                depth,
                budget,
                focus,
                next_scope,
              )
              is Some(inst) {
              let pool_key = (hid, bid)
              match s.pooled_rows.get(pool_key) {
                Some(stack) if !stack.is_empty() =>
                  if stack.pop() is Some(snap) {
                    apply_pooled_row_snapshot(inst, snap)
                  }
                _ => inst.layout_ready = false
              }
              init_new_instance(inst, store, parent_ctx)
              let row_ctx = inst.effective_vm_context(store, parent_ctx)
              let row_path = list_row_source_path(parent_path, ls, r_idx)
              ancestors.push((bid, list_source))
              ignore(
                sync_component_lists_tree(
                  boards,
                  inst.frame,
                  inst.scrolls,
                  inst.nested,
                  inst.lists,
                  row_path,
                  store,
                  row_ctx,
                  depth + 1,
                  budget,
                  focus,
                  queue,
                  next_scope,
                  next_row_key,
                  ancestors,
                  reclaim_vm,
                ),
              )
              ignore(ancestors.pop())
              ls.rows[r_idx] = Some({
                row_key,
                item_id: item.item_id,
                item_inst_id: item.inst_id,
                board_id: bid,
                inst,
              })
              pass_changed = true
            }
          }
        }

        // 3. Record scroll anchor on the first visible laid-out item.
        s.anchor_item = -1
        s.anchor_host_id = -1
        s.anchor_item_id = 0UL
        if !is_inf && !win.is_empty() {
          for line in win.visible_start..<=win.visible_end {
            if !vl.line_laid_out(line) {
              break
            }
            let first = vl.line_first_item(line)
            let last = vl.line_last_item(line)
            let cols_shown = if windows_cols {
              cols_win.visible_end - cols_win.visible_start + 1
            } else {
              1
            }
            let mut picked = -1
            for sh in 0..<cols_shown {
              let col = if windows_cols {
                let raw_c = cols_win.visible_start + sh
                if loops_cols {
                  vl.wrap_column(raw_c)
                } else {
                  raw_c
                }
              } else {
                0
              }
              if first + col <= last {
                picked = first + col
                break
              }
            }
            if picked >= 0 {
              s.anchor_item = picked
              s.anchor_start = vl.line_start(line)
              s.anchor_count = vl.item_count
              let seg = vl.segment_of(picked)
              if seg >= 0 && seg < s.virtual_segment_hosts.length() {
                let hid = s.virtual_segment_hosts[seg]
                if frame.objects[hid].kind == 559 &&
                  lists_by_id.get(hid) is Some(lidx) {
                  let ls = lists[lidx]
                  let local_i = picked - vl.segment_start[seg]
                  if local_i >= 0 && local_i < ls.items.length() {
                    s.anchor_host_id = hid
                    s.anchor_item_id = ls.items[local_i].item_id
                  }
                }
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
      layout = frame.solve_layout(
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
          let has_vis = !ls.window_visible.is_empty()
          for r_idx, row_opt in ls.rows {
            if row_opt is Some(_) &&
              (!has_vis || ls.window_visible.contains(r_idx)) {
              if layout.list_row_boxes.get((hid, r_idx)) is Some((_, _, bw, bh)) {
                if ls.set_item_size_at(r_idx, bw, bh) {
                  size_changed = true
                }
              }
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
      pass += 1
    }
  }

  // Recurse into static nested artboards and mounted list rows.
  for inst in nested {
    let hid = inst.spec.id
    if is_collapsed(collapsed, hid) {
      continue
    }
    let child_size : (Double, Double)? = match frame.objects[hid].kind {
      452 => layout.nested_sizes.get(hid)
      451 =>
        if frame.num(hid, 538, 0.0).to_int() == 7 {
          let pid = int_field(frame.objects[hid], 5, 0)
          match layout.boxes.get(pid) {
            Some((_, _, bw, bh)) => Some((bw, bh))
            None => None
          }
        } else {
          None
        }
      _ => None
    }
    let child_ctx = inst.effective_vm_context(store, parent_ctx)
    let child_path = join_source_path(parent_path, nested_path_label(inst))
    if sync_virtual_scrolls_artboard(
        boards,
        inst.frame,
        inst.board.media,
        inst.scrolls,
        inst.scroll_bars,
        inst.nested,
        inst.nested_by_id,
        inst.lists,
        inst.lists_by_id,
        child_path,
        store,
        child_ctx,
        depth + 1,
        budget,
        focus,
        queue,
        next_scope,
        next_row_key,
        ancestors,
        reclaim_vm,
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
      let row_size : (Double, Double)? = match
        layout.list_row_boxes.get((hid, row_idx)) {
        Some((_, _, bw, bh)) => Some((bw, bh))
        None => None
      }
      let row_ltr = layout.list_row_ltr.get((hid, row_idx)).unwrap_or(true)
      let row_ctx = row.inst.effective_vm_context(store, parent_ctx)
      let row_path = list_row_source_path(parent_path, list_state, row_idx)
      ancestors.push((row.board_id, list_source))
      if sync_virtual_scrolls_artboard(
          boards,
          row.inst.frame,
          row.inst.board.media,
          row.inst.scrolls,
          row.inst.scroll_bars,
          row.inst.nested,
          row.inst.nested_by_id,
          row.inst.lists,
          row.inst.lists_by_id,
          row_path,
          store,
          row_ctx,
          depth + 1,
          budget,
          focus,
          queue,
          next_scope,
          next_row_key,
          ancestors,
          reclaim_vm,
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
