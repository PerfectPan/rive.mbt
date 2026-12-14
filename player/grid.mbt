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
fn measure_grid_item_min_content(
  f : Frame,
  spec : ChildSpec,
  is_col : Bool,
  avail_w : Double,
  avail_h : Double,
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  collapsed : Array[Bool],
  media : Media,
  sol : LayoutSolution,
  depth : Int32,
  lists~ : Array[ComponentListState] = [],
  lists_by_id~ : Map[Int32, Int32] = Map([]),
) -> Double {
  if depth > 32 {
    return 0.0
  }
  let scale = if is_col { spec.w_scale } else { spec.h_scale }
  let mar = if is_col {
    spec.mar_l + spec.mar_r
  } else {
    spec.mar_t + spec.mar_b
  }
  if scale != 1 {
    let (bw, bh) = resolve_child_base_size(
      f,
      spec,
      avail_w,
      avail_h,
      nested,
      nested_by_id,
      collapsed,
      media,
      sol,
      depth + 1,
      probing=true,
      lists~,
      lists_by_id~,
    )
    return (if is_col { bw } else { bh }) + mar
  }
  let min_opt = if is_col {
    resolve_optional_unit(spec.style.min_w, spec.style.min_w_units, avail_w)
  } else {
    resolve_optional_unit(spec.style.min_h, spec.style.min_h_units, avail_h)
  }
  let explicit_min = match min_opt {
    Some(v) if v > 0.0 => v
    _ => 0.0
  }
  if spec.is_nested_layout || spec.is_participant {
    return explicit_min + mar
  }
  let st = spec.style
  let is_flex_row = st.flex_direction == 2 || st.flex_direction == 3
  let wraps = st.flex_wrap == 1 || st.flex_wrap == 2
  if st.layout_type == 0 && wraps && is_col == is_flex_row {
    return explicit_min + mar
  }
  let child_items : Array[LayoutChildItem] = []
  collect_layout_child_items(
    f,
    spec.id,
    collapsed,
    lists,
    lists_by_id,
    false,
    child_items,
  )
  if child_items.is_empty() {
    return explicit_min + mar
  }
  let pad = if is_col {
    resolve_unit(st.pad_l, st.pad_l_units, avail_w) +
    resolve_unit(st.pad_r, st.pad_r_units, avail_w) +
    resolve_unit(st.bor_l, st.bor_l_units, avail_w) +
    resolve_unit(st.bor_r, st.bor_r_units, avail_w)
  } else {
    resolve_unit(st.pad_t, st.pad_t_units, avail_h) +
    resolve_unit(st.pad_b, st.pad_b_units, avail_h) +
    resolve_unit(st.bor_t, st.bor_t_units, avail_h) +
    resolve_unit(st.bor_b, st.bor_b_units, avail_h)
  }
  let gap = if is_col {
    resolve_unit(st.gap_h, st.gap_h_units, avail_w)
  } else {
    resolve_unit(st.gap_v, st.gap_v_units, avail_h)
  }
  let is_main = st.layout_type == 0 && is_col == is_flex_row
  let mut acc = 0.0
  let mut count = 0
  for item in child_items {
    let cspec = read_child_spec(
      f,
      item,
      avail_w,
      avail_h,
      spec.is_ltr,
      nested,
      nested_by_id,
      collapsed~,
      lists~,
      lists_by_id~,
    )
    if cspec.style.display_none || cspec.style.position_type == 2 {
      continue
    }
    let cm = measure_grid_item_min_content(
      f,
      cspec,
      is_col,
      avail_w,
      avail_h,
      nested,
      nested_by_id,
      collapsed,
      media,
      sol,
      depth + 1,
      lists~,
      lists_by_id~,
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
fn resolve_grid_axis_tracks(
  f : Frame,
  defs : Array[GridTrackDef],
  avail : Double,
  gap : Double,
  is_col : Bool,
  items : Array[GridPlacedItem],
  avail_w : Double,
  avail_h : Double,
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  collapsed : Array[Bool],
  media : Media,
  sol : LayoutSolution,
  depth : Int32,
  lists~ : Array[ComponentListState] = [],
  lists_by_id~ : Map[Int32, Int32] = Map([]),
) -> Array[Double] {
  let n = defs.length()
  let base : Array[Double] = Array::make(n, 0.0)
  let limit : Array[Double] = Array::make(n, 1.0e15)
  let has_finite_limit : Array[Bool] = Array::make(n, false)
  let fr_val : Array[Double] = Array::make(n, 0.0)
  let is_fr : Array[Bool] = Array::make(n, false)

  // Step 1: Initialize base sizes and growth limits.
  for i, d in defs {
    let b = match d.min {
      Points(v) => v
      Percent(p) => avail * p / 100.0
      Auto | Fr(_) => 0.0
    }
    base[i] = b.max(0.0)
    match d.max {
      Points(v) => {
        limit[i] = v.max(base[i])
        has_finite_limit[i] = true
      }
      Percent(p) => {
        limit[i] = (avail * p / 100.0).max(base[i])
        has_finite_limit[i] = true
      }
      Fr(fv) => {
        is_fr[i] = true
        fr_val[i] = fv.max(0.0)
      }
      Auto => ()
    }
  }

  // Step 2a: Intrinsic content floor for single-track items (baseSize wins over limit).
  for item in items {
    let span = if is_col { item.col_span } else { item.row_span }
    let idx = if is_col { item.col } else { item.row }
    if span != 1 || idx < 0 || idx >= n {
      continue
    }
    let d = defs[idx]
    let needs_min = match d.min {
      Auto => true
      _ => false
    }
    let needs_max = match d.max {
      Auto => true
      _ => false
    }
    if needs_min {
      let mc = measure_grid_item_min_content(
        f,
        item.spec,
        is_col,
        avail_w,
        avail_h,
        nested,
        nested_by_id,
        collapsed,
        media,
        sol,
        depth + 1,
        lists~,
        lists_by_id~,
      )
      // Why: CSS Grid §11.5 clamps an auto-sized item's content-based minimum
      // by a finite fixed track growth limit (e.g. minmax(auto, 100px)) unless
      // the item carries a fixed size or explicit min-size.
      let scale = if is_col { item.spec.w_scale } else { item.spec.h_scale }
      let eff_mc = if has_finite_limit[idx] && scale != 0 {
        let min_opt = if is_col {
          resolve_optional_unit(
            item.spec.style.min_w,
            item.spec.style.min_w_units,
            avail_w,
          )
        } else {
          resolve_optional_unit(
            item.spec.style.min_h,
            item.spec.style.min_h_units,
            avail_h,
          )
        }
        let mar = if is_col {
          item.spec.mar_l + item.spec.mar_r
        } else {
          item.spec.mar_t + item.spec.mar_b
        }
        match min_opt {
          Some(v) if v > 0.0 => mc.max(v + mar)
          _ => mc.min(limit[idx])
        }
      } else {
        mc
      }
      if eff_mc > base[idx] {
        base[idx] = eff_mc
      }
      if has_finite_limit[idx] && limit[idx] < base[idx] {
        limit[idx] = base[idx]
      }
    } else if needs_max {
      let (bw, bh) = resolve_child_base_size(
        f,
        item.spec,
        avail_w,
        avail_h,
        nested,
        nested_by_id,
        collapsed,
        media,
        sol,
        depth + 1,
        probing=true,
        lists~,
        lists_by_id~,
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
    let mc = measure_grid_item_min_content(
      f,
      item.spec,
      is_col,
      avail_w,
      avail_h,
      nested,
      nested_by_id,
      collapsed,
      media,
      sol,
      depth + 1,
      lists~,
      lists_by_id~,
    )
    let extra = mc - span_base
    if extra > 0.0 {
      let share = extra / auto_count.to_double()
      for t in start..<end {
        if defs[t].min is Auto {
          base[t] += share
          if has_finite_limit[t] && limit[t] < base[t] {
            limit[t] = base[t]
          }
        }
      }
    }
  }

  // Step 3: Maximize tracks with finite growth limits (before flexible fr tracks).
  let total_gap = gap * (n - 1).to_double().max(0.0)
  let mut free_for_max = avail - total_gap
  for i in 0..<n {
    free_for_max -= base[i]
  }
  if free_for_max > 0.0 {
    let growable : Array[Bool] = Array::makei(n, fn(i) {
      has_finite_limit[i] && base[i] < limit[i]
    })
    let mut rem = free_for_max
    let mut max_iter = 0
    while rem > 0.0001 && max_iter < n + 1 {
      max_iter += 1
      let mut active = 0
      for i in 0..<n {
        if growable[i] {
          active += 1
        }
      }
      if active == 0 {
        break
      }
      let share = rem / active.to_double()
      let mut clamped_any = false
      for i in 0..<n {
        if growable[i] {
          let room = limit[i] - base[i]
          if room <= share {
            base[i] = limit[i]
            rem -= room
            growable[i] = false
            clamped_any = true
          }
        }
      }
      if !clamped_any {
        for i in 0..<n {
          if growable[i] {
            base[i] += share
          }
        }
        rem = 0.0
      }
    }
  }

  // Step 4: Expand flexible (fr) tracks. When fr_sum < 1, CSS Grid divides by 1.
  let frozen : Array[Bool] = Array::makei(n, fn(i) { !is_fr[i] })
  let mut changed = true
  let mut iter = 0
  while changed && iter < n + 1 {
    changed = false
    iter += 1
    let mut used = total_gap
    let mut fr_sum = 0.0
    for i in 0..<n {
      if frozen[i] {
        used += base[i]
      } else {
        fr_sum += fr_val[i]
      }
    }
    if fr_sum <= 0.0 {
      break
    }
    let free = (avail - used).max(0.0)
    let unit = free / fr_sum.max(1.0)
    for i in 0..<n {
      if !frozen[i] {
        let share = fr_val[i] * unit
        if base[i] >= share {
          frozen[i] = true
          changed = true
        }
      }
    }
    if !changed {
      for i in 0..<n {
        if !frozen[i] {
          base[i] = (fr_val[i] * unit).max(base[i])
        }
      }
    }
  }
  base
}

///|
/// Content distribution for grid tracks along one axis (matches Yoga's
/// `TrackSizing::calculateContentDistribution`).
/// `dist`: 0=start, 1=center, 2=end, 3=spaceBetween.
/// Why: Rive maps `alignmentType` end to `YGJustifyFlexEnd`/`YGAlignFlexEnd`,
/// which Yoga's grid content distribution treats as start (only `YGJustifyEnd`/
/// `YGAlignEnd` shift by `freeSpace`).
fn grid_content_distribution(
  dist : Int32,
  free_space : Double,
  num_tracks : Int32,
  base_gap : Double,
) -> (Double, Double) {
  if free_space <= 0.0 {
    return (0.0, base_gap)
  }
  match dist {
    1 => (free_space / 2.0, base_gap)
    3 =>
      if num_tracks > 1 {
        (0.0, base_gap + free_space / (num_tracks - 1).to_double())
      } else {
        (0.0, base_gap)
      }
    _ => (0.0, base_gap)
  }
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
fn solve_grid_container(
  f : Frame,
  id : Int32,
  style : LayoutStyle,
  box_w : Double,
  leading_inline : Double,
  content_y : Double,
  inner_w : Double,
  inner_h : Double,
  gap_h : Double,
  gap_v : Double,
  is_ltr : Bool,
  flow_specs : Array[ChildSpec],
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  collapsed : Array[Bool],
  media : Media,
  sol : LayoutSolution,
  depth : Int32,
  lists~ : Array[ComponentListState] = [],
  lists_by_id~ : Map[Int32, Int32] = Map([]),
  parent_origin_x~ : Double = 0.0,
  parent_origin_y~ : Double = 0.0,
  scroll~ : Array[ScrollState] = [],
  anim~ : LayoutAnimState? = None,
) -> Unit {
  if flow_specs.is_empty() {
    return
  }
  let (t_cols, t_rows, a_cols, a_rows) = read_grid_tracks(f, id)
  let exp_cols = t_cols.length()
  let exp_rows = t_rows.length()
  let placements : Array[GridPlacement] = Array::makei(flow_specs.length(), fn(
    i,
  ) {
    if flow_specs[i].list_row_idx >= 0 {
      { col: None, row: None, col_span: 1, row_span: 1, }
    } else {
      read_grid_placement(f, flow_specs[i].id, exp_cols, exp_rows)
    }
  })
  let (placed, min_col, max_col, min_row, max_row) = place_grid_items(
    flow_specs, placements, exp_cols, exp_rows,
  )

  let total_cols = max_col - min_col
  let total_rows = max_row - min_row
  let auto_default : GridTrackDef = { min: Auto, max: Auto, }
  let col_defs : Array[GridTrackDef] = Array::makei(total_cols, fn(i) {
    let t = min_col + i
    if t >= 0 && t < t_cols.length() {
      t_cols[t]
    } else if !a_cols.is_empty() {
      let off = if t >= t_cols.length() { t - t_cols.length() } else { t }
      a_cols[grid_pos_mod(off, a_cols.length())]
    } else {
      auto_default
    }
  })
  let row_defs : Array[GridTrackDef] = Array::makei(total_rows, fn(i) {
    let t = min_row + i
    if t >= 0 && t < t_rows.length() {
      t_rows[t]
    } else if !a_rows.is_empty() {
      let off = if t >= t_rows.length() { t - t_rows.length() } else { t }
      a_rows[grid_pos_mod(off, a_rows.length())]
    } else {
      auto_default
    }
  })

  let col_sizes = resolve_grid_axis_tracks(
    f,
    col_defs,
    inner_w,
    gap_h,
    true,
    placed,
    inner_w,
    inner_h,
    nested,
    nested_by_id,
    collapsed,
    media,
    sol,
    depth,
    lists~,
    lists_by_id~,
  )
  let row_sizes = resolve_grid_axis_tracks(
    f,
    row_defs,
    inner_h,
    gap_v,
    false,
    placed,
    inner_w,
    inner_h,
    nested,
    nested_by_id,
    collapsed,
    media,
    sol,
    depth,
    lists~,
    lists_by_id~,
  )

  let is_row = style.flex_direction == 2 || style.flex_direction == 3
  let (justify_content, block_align) = container_alignment(
    style.alignment_type,
    is_row,
  )

  let mut total_col_size = gap_h * (total_cols - 1).to_double().max(0.0)
  for s in col_sizes {
    total_col_size += s
  }
  let mut total_row_size = gap_v * (total_rows - 1).to_double().max(0.0)
  for s in row_sizes {
    total_row_size += s
  }

  let (grid_inline_offset, eff_gap_h) = grid_content_distribution(
    justify_content,
    inner_w - total_col_size,
    total_cols,
    gap_h,
  )
  let (grid_block_offset, eff_gap_v) = grid_content_distribution(
    block_align,
    inner_h - total_row_size,
    total_rows,
    gap_v,
  )

  let col_offsets : Array[Double] = Array::make(total_cols, 0.0)
  let mut cx_acc = 0.0
  for i in 0..<total_cols {
    col_offsets[i] = cx_acc
    cx_acc += col_sizes[i] + eff_gap_h
  }
  let row_offsets : Array[Double] = Array::make(total_rows, 0.0)
  let mut cy_acc = 0.0
  for i in 0..<total_rows {
    row_offsets[i] = cy_acc
    cy_acc += row_sizes[i] + eff_gap_v
  }

  for item in placed {
    let c0 = item.col.max(0).min(total_cols - 1)
    let c1 = (c0 + item.col_span).min(total_cols)
    let r0 = item.row.max(0).min(total_rows - 1)
    let r1 = (r0 + item.row_span).min(total_rows)

    let mut cell_w = 0.0
    for c in c0..<c1 {
      cell_w += col_sizes[c]
    }
    if c1 - c0 > 1 {
      cell_w += eff_gap_h * (c1 - c0 - 1).to_double()
    }
    let mut cell_h = 0.0
    for r in r0..<r1 {
      cell_h += row_sizes[r]
    }
    if r1 - r0 > 1 {
      cell_h += eff_gap_v * (r1 - r0 - 1).to_double()
    }

    let spec = item.spec
    let (mar_inline_start, mar_inline_end) = if is_ltr {
      (spec.mar_l, spec.mar_r)
    } else {
      (spec.mar_r, spec.mar_l)
    }
    let auto_inline_start = spec.style.mar_l_units == 3
    let auto_inline_end = spec.style.mar_r_units == 3
    let auto_t = spec.style.mar_t_units == 3
    let auto_b = spec.style.mar_b_units == 3

    let (base_w, base_h) = resolve_child_base_size(
      f,
      spec,
      cell_w,
      cell_h,
      nested,
      nested_by_id,
      collapsed,
      media,
      sol,
      depth + 1,
      lists~,
      lists_by_id~,
    )
    let fill_w = spec.w_scale == 1 && !auto_inline_start && !auto_inline_end
    let fill_h = spec.h_scale == 1 && !auto_t && !auto_b
    let cw = if fill_w {
      clamp_min_max(
        (cell_w - mar_inline_start - mar_inline_end).max(0.0),
        spec.style.min_w,
        spec.style.min_w_units,
        spec.style.max_w,
        spec.style.max_w_units,
        cell_w,
      )
    } else {
      base_w
    }
    let ch = if fill_h {
      clamp_min_max(
        (cell_h - spec.mar_t - spec.mar_b).max(0.0),
        spec.style.min_h,
        spec.style.min_h_units,
        spec.style.max_h,
        spec.style.max_h_units,
        cell_h,
      )
    } else {
      base_h
    }

    let inline_align = if spec.w_scale == 1 {
      0
    } else {
      grid_item_justify_align(
        spec.style.justify_self,
        style.justify_items,
        spec.w_scale == 2,
      )
    }
    // Why: Rive maps grid cross-axis end to YGAlignFlexEnd, which Yoga's
    // GridLayout.cpp does not shift (only YGAlignCenter and YGAlignEnd shift).
    let vert_align = if spec.h_scale == 1 {
      0
    } else if block_align == 1 {
      1
    } else {
      0
    }

    let logical_x = stack_axis_pos(
      leading_inline + grid_inline_offset + col_offsets[c0],
      cell_w,
      cw,
      mar_inline_start,
      mar_inline_end,
      auto_inline_start,
      auto_inline_end,
      inline_align,
    )
    let rel_inline = stack_rel_offset(
      spec.style.pos_l,
      spec.style.pos_l_units,
      spec.style.pos_r,
      spec.style.pos_r_units,
      cell_w,
    )
    let cx = if is_ltr {
      logical_x + rel_inline
    } else {
      box_w - logical_x - cw - rel_inline
    }

    let rel_y = stack_rel_offset(
      spec.style.pos_t,
      spec.style.pos_t_units,
      spec.style.pos_b,
      spec.style.pos_b_units,
      cell_h,
    )
    let cy = stack_axis_pos(
        content_y + grid_block_offset + row_offsets[r0],
        cell_h,
        ch,
        spec.mar_t,
        spec.mar_b,
        auto_t,
        auto_b,
        vert_align,
      ) +
      rel_y

    place_layout_child(
      f,
      spec,
      cx,
      cy,
      cw,
      ch,
      is_ltr,
      nested,
      nested_by_id,
      collapsed,
      media,
      sol,
      depth + 1,
      lists~,
      lists_by_id~,
      parent_origin_x~,
      parent_origin_y~,
      scroll~,
      anim~,
    )
  }
}
