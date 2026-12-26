///|
/// Grid track sizing, content distribution and item placement.
/// Track/placement parsing and 4-step auto-placement live in `grid_tracks.mbt`.
/// Why: Implements CSS Grid §11.5 (intrinsic sizing -> maximize finite limits
/// -> expand flexible tracks with `max(1.0, fr_sum)`) and matches Yoga's
/// `GridLayout.cpp` alignment/RTL semantics.

///|
/// Compute an item's min-content contribution along the horizontal or vertical
/// axis for intrinsic grid tracks (`auto` or `Nfr = minmax(auto, Nfr)`).
/// Wrapping flex containers have 0 min-content width because they can reflow.
fn LayoutContext::measure_grid_item_min_content(
  self : LayoutContext,
  spec : ChildSpec,
  is_col : Bool,
  avail_w : Double,
  avail_h : Double,
  depth : Int32,
) -> Double {
  if depth > 32 {
    return 0.0
  }
  let scale = if is_col { spec.w_scale } else { spec.h_scale }
  let mar = spec.margin_sum(is_col)
  if scale != 1 {
    let (bw, bh) = self.resolve_child_base_size(
      spec,
      avail_w,
      avail_h,
      depth + 1,
      probing=true,
    )
    return (if is_col { bw } else { bh }) + mar
  }
  let basis = if is_col { avail_w } else { avail_h }
  let explicit_min = spec.style.min_length(is_col, basis)
  if spec.is_nested_layout || spec.is_participant {
    return explicit_min + mar
  }
  let st = spec.style
  let is_flex_row = st.flex_direction == 2 || st.flex_direction == 3
  let wraps = st.flex_wrap == 1 || st.flex_wrap == 2
  if st.layout_type == 0 && wraps && is_col == is_flex_row {
    return explicit_min + mar
  }
  let child_items = self.scene.layout_items(spec.id, self.collapsed)
  if child_items.is_empty() {
    return explicit_min + mar
  }
  let pad = if is_col {
    st.inset(true, avail_w)
  } else {
    st.inset(false, avail_h)
  }
  let gap = if is_col {
    st.gap_h.resolve(avail_w)
  } else {
    st.gap_v.resolve(avail_h)
  }
  let is_main = st.layout_type == 0 && is_col == is_flex_row
  let mut acc = 0.0
  let mut count = 0
  for item in child_items {
    let cspec = self.read_child_spec(item, avail_w, avail_h, spec.is_ltr)
    if cspec.style.display_none || cspec.style.position_type == 2 {
      continue
    }
    let cm = self.measure_grid_item_min_content(
      cspec,
      is_col,
      avail_w,
      avail_h,
      depth + 1,
    )
    if is_main {
      if count > 0 {
        acc += gap
      }
      acc += cm
    } else if cm > acc {
      acc = cm
    }
    count += 1
  }
  (acc + pad).max(explicit_min) + mar
}

///|
fn LayoutContext::resolve_grid_axis_tracks(
  self : LayoutContext,
  defs : Array[GridTrackDef],
  avail : Double,
  gap : Double,
  is_col : Bool,
  items : Array[GridPlacedItem],
  avail_w : Double,
  avail_h : Double,
  depth : Int32,
) -> Array[Double] {
  let n = defs.length()
  let base = defs.map(d => d.min.fixed(avail).unwrap_or(0.0).max(0.0))
  let limits = defs.mapi((i, d) => d.max.fixed(avail).map(v => v.max(base[i])))
  fn min_content(spec : ChildSpec) -> Double {
    self.measure_grid_item_min_content(
      spec,
      is_col,
      avail_w,
      avail_h,
      depth + 1,
    )
  }

  // Step 2a: Intrinsic content floor for single-track items (baseSize wins over limit).
  for item in items {
    let span = if is_col { item.col_span } else { item.row_span }
    let idx = if is_col { item.col } else { item.row }
    if span != 1 || idx < 0 || idx >= n {
      continue
    }
    let d = defs[idx]
    let needs_min = d.min is Auto
    let needs_max = d.max is Auto
    if needs_min {
      let mc = min_content(item.spec)
      // Why: CSS Grid §11.5 clamps an auto-sized item's content-based minimum
      // by a finite fixed track growth limit (e.g. minmax(auto, 100px)) unless
      // the item carries a fixed size or explicit min-size.
      let scale = if is_col { item.spec.w_scale } else { item.spec.h_scale }
      let eff_mc = if limits[idx] is Some(limit) && scale != 0 {
        let basis = if is_col { avail_w } else { avail_h }
        let min = item.spec.style.min_length(is_col, basis)
        if min > 0 {
          mc.max(min + item.spec.margin_sum(is_col))
        } else {
          mc.min(limit)
        }
      } else {
        mc
      }
      if eff_mc > base[idx] {
        base[idx] = eff_mc
      }
    } else if needs_max {
      let (bw, bh) = self.resolve_child_base_size(
        item.spec,
        avail_w,
        avail_h,
        depth + 1,
        probing=true,
      )
      let sz = if is_col {
        bw + item.spec.mar_l + item.spec.mar_r
      } else {
        bh + item.spec.mar_t + item.spec.mar_b
      }
      if sz > base[idx] {
        base[idx] = sz
      }
    }
  }

  // Step 2b: Distribute intrinsic min-content of spanning items across crossed Auto tracks.
  for item in items {
    let span = if is_col { item.col_span } else { item.row_span }
    let start = if is_col { item.col } else { item.row }
    if span <= 1 || start < 0 || start >= n {
      continue
    }
    let end = (start + span).min(n)
    let mut auto_count = 0
    let mut span_base = gap * (end - start - 1).to_double().max(0.0)
    for t in start..<end {
      span_base += base[t]
      if defs[t].min is Auto {
        auto_count += 1
      }
    }
    if auto_count == 0 {
      continue
    }
    let mc = min_content(item.spec)
    let extra = mc - span_base
    if extra > 0.0 {
      let share = extra / auto_count.to_double()
      for t in start..<end {
        if defs[t].min is Auto {
          base[t] += share
        }
      }
    }
  }

  // Step 3: Maximize tracks with finite growth limits (before flexible fr tracks).
  let total_gap = gap * (n - 1).to_double().max(0.0)
  let mut remaining = avail - total_gap
  let growing : Array[(Int32, Double)] = []
  for i, value in base {
    remaining -= value
    // A track already at or above its fixed limit keeps its content floor.
    if limits[i] is Some(maximum) && value < maximum {
      growing.push((i, maximum))
    }
  }
  for _ in 0..<=n {
    guard remaining > 0.0001 && !growing.is_empty() else { break }
    let active = growing.length()
    let share = remaining / active.to_double()
    growing.retain(entry => {
      let (i, maximum) = entry
      let room = maximum - base[i]
      if room <= share {
        base[i] = maximum
        remaining -= room
        false
      } else {
        true
      }
    })
    if growing.length() == active {
      for (i, _) in growing {
        base[i] += share
      }
      break
    }
  }

  // Step 4: Freeze fr tracks that have already reached their share. Every
  // retry freezes at least one more track. A total below 1 still divides by 1.
  let flexible = defs.map(d => {
    match d.max {
      Fr(fraction) => Some(fraction.max(0.0))
      _ => None
    }
  })
  for _ in 0..<=n {
    let mut used = total_gap
    let mut fr_sum = 0.0
    for i, weight in flexible {
      match weight {
        Some(fraction) => fr_sum += fraction
        None => used += base[i]
      }
    }
    if fr_sum <= 0.0 {
      break
    }
    let unit = (avail - used).max(0.0) / fr_sum.max(1.0)
    let mut changed = false
    for i, weight in flexible {
      if weight is Some(fraction) && base[i] >= fraction * unit {
        flexible[i] = None
        changed = true
      }
    }
    if !changed {
      for i, weight in flexible {
        if weight is Some(fraction) {
          base[i] = (fraction * unit).max(base[i])
        }
      }
      break
    }
  }
  base
}

///|
/// Resolve a grid item's effective inline alignment from YGJustify values.
/// Returns 0=start, 1=center, 2=end.
fn grid_item_justify_align(
  justify_self : Int32,
  justify_items : Int32,
  inline_hugs : Bool,
) -> Int32 {
  let eff = if justify_self == 6 { justify_items } else { justify_self }
  let resolved = if inline_hugs && eff == 7 { 0 } else { eff }
  match resolved {
    1 => 1
    2 | 9 => 2
    _ => 0
  }
}

///|
fn grid_track_defs(
  explicit : Array[GridTrackDef],
  auto : Array[GridTrackDef],
  first : Int32,
  count : Int32,
) -> Array[GridTrackDef] {
  Array::makei(count, fn(i) {
    let t = first + i
    if t >= 0 && t < explicit.length() {
      explicit[t]
    } else if !auto.is_empty() {
      let off = if t >= explicit.length() { t - explicit.length() } else { t }
      auto[wrap_index(off, auto.length())]
    } else {
      { min: Auto, max: Auto, }
    }
  })
}

///|
/// Content distribution for grid tracks along one axis (matches Yoga's
/// `TrackSizing::calculateContentDistribution`).
/// `distribution`: 0=start, 1=center, 2=end, 3=spaceBetween.
/// Why: Rive maps `alignmentType` end to `YGJustifyFlexEnd`/`YGAlignFlexEnd`,
/// which Yoga's grid content distribution treats as start (only `YGJustifyEnd`/
/// `YGAlignEnd` shift by `freeSpace`).
fn grid_axis_offsets(
  sizes : Array[Double],
  gap : Double,
  available : Double,
  distribution : Int32,
) -> (Double, Double, Array[Double]) {
  let count = sizes.length()
  let mut total = gap * (count - 1).to_double().max(0.0)
  for size in sizes {
    total += size
  }
  let free_space = available - total
  let mut offset = 0.0
  let mut eff_gap = gap
  if !(free_space <= 0.0) {
    match distribution {
      1 => offset = free_space / 2.0
      3 => if count > 1 { eff_gap = gap + free_space / (count - 1).to_double() }
      _ => ()
    }
  }
  let offsets : Array[Double] = Array::make(count, 0.0)
  let mut acc = 0.0
  for i in 0..<count {
    offsets[i] = acc
    acc += sizes[i] + eff_gap
  }
  (offset, eff_gap, offsets)
}

///|
fn grid_cell_extent(
  sizes : Array[Double],
  gap : Double,
  start : Int32,
  end : Int32,
) -> Double {
  let mut total = 0.0
  for i in start..<end {
    total += sizes[i]
  }
  if end - start > 1 {
    total += gap * (end - start - 1).to_double()
  }
  total
}

///|
fn LayoutContext::solve_grid_container(
  self : LayoutContext,
  id : Int32,
  style : LayoutStyle,
  box_w : Double,
  content : LayoutRect,
  gap : (Double, Double),
  is_ltr : Bool,
  flow_specs : Array[ChildSpec],
  depth : Int32,
  origin : Point,
) -> Unit {
  let { x: leading_inline, y: content_y, w: inner_w, h: inner_h, } = content
  let (gap_h, gap_v) = gap
  if flow_specs.is_empty() {
    return
  }
  let (t_cols, t_rows, a_cols, a_rows) = read_grid_tracks(self.scene.frame, id)
  let exp_cols = t_cols.length()
  let exp_rows = t_rows.length()
  let placements : Array[GridPlacement] = flow_specs.map(spec => {
    if spec.row is Some(_) {
      { col: None, row: None, col_span: 1, row_span: 1, }
    } else {
      read_grid_placement(self.scene.frame, spec.id, exp_cols, exp_rows)
    }
  })
  let (placed, min_col, max_col, min_row, max_row) = place_grid_items(
    flow_specs, placements, exp_cols, exp_rows,
  )

  let total_cols = max_col - min_col
  let total_rows = max_row - min_row
  let col_defs = grid_track_defs(t_cols, a_cols, min_col, total_cols)
  let row_defs = grid_track_defs(t_rows, a_rows, min_row, total_rows)

  let col_sizes = self.resolve_grid_axis_tracks(
    col_defs, inner_w, gap_h, true, placed, inner_w, inner_h, depth,
  )
  let row_sizes = self.resolve_grid_axis_tracks(
    row_defs, inner_h, gap_v, false, placed, inner_w, inner_h, depth,
  )

  let is_row = style.flex_direction == 2 || style.flex_direction == 3
  let (justify_content, block_align) = container_alignment(
    style.alignment_type,
    is_row,
  )

  let (grid_inline_offset, eff_gap_h, col_offsets) = grid_axis_offsets(
    col_sizes, gap_h, inner_w, justify_content,
  )
  let (grid_block_offset, eff_gap_v, row_offsets) = grid_axis_offsets(
    row_sizes, gap_v, inner_h, block_align,
  )

  for item in placed {
    let c0 = item.col.max(0).min(total_cols - 1)
    let c1 = (c0 + item.col_span).min(total_cols)
    let r0 = item.row.max(0).min(total_rows - 1)
    let r1 = (r0 + item.row_span).min(total_rows)

    let cell_w = grid_cell_extent(col_sizes, eff_gap_h, c0, c1)
    let cell_h = grid_cell_extent(row_sizes, eff_gap_v, r0, r1)

    let spec = item.spec
    let cell : LayoutRect = {
      x: leading_inline + grid_inline_offset + col_offsets[c0],
      y: content_y + grid_block_offset + row_offsets[r0],
      w: cell_w,
      h: cell_h,
    }
    let base = self.resolve_child_base_size(spec, cell_w, cell_h, depth + 1)
    let inline = grid_item_justify_align(
      spec.style.justify_self,
      style.justify_items,
      spec.w_scale == 2,
    )
    // Why: Rive maps grid cross-axis end to YGAlignFlexEnd, which Yoga's
    // GridLayout.cpp does not shift (only YGAlignCenter and YGAlignEnd shift).
    let vertical = if block_align == 1 { 1 } else { 0 }
    let slot = spec.align_in(
      cell,
      base,
      (inline, vertical),
      is_ltr,
      grid_width=box_w,
    )
    self.place_layout_child(spec, slot, is_ltr, depth + 1, origin)
  }
}
