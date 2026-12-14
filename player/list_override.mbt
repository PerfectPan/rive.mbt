///|
/// Immutable reference to one validated `ArtboardComponentListOverride (606)`
/// child of an `ArtboardComponentList (559)` host. Dynamic properties
/// (`858/859/860/856/861/862/863`) are read live from the host `Frame` pose on
/// each layout pass so keyframed or data-bound updates take effect immediately
/// without storing mutable state on the shared `Board`.
priv struct ComponentListOverrideSpec {
  id : Int32
  artboard_id : Int32
}

///|
/// Parse and validate one `ArtboardComponentListOverride (606)` record attached
/// to a `559` list host. Invalid units, scale types, or non-finite dimensions
/// keep an honest `"ArtboardComponentListOverride"` warning and are skipped.
fn validate_and_extract_list_override(
  id : Int32,
  obj : @rive.RivObject,
  warnings : Set[String],
) -> ComponentListOverrideSpec? {
  let artboard_id : Int32 = match obj.props.get(858) {
    None | Some(@rive.Uint(0xFFFF_FFFFU)) => -1
    Some(@rive.Uint(v)) if v <= 2147483647U => v.reinterpret_as_int()
    _ => {
      warnings.insert("ArtboardComponentListOverride")
      return None
    }
  }
  let mut invalid = false
  for key in [856, 861] {
    match obj.props.get(key) {
      None => ()
      Some(@rive.Uint(u)) if u <= 3U => ()
      _ => invalid = true
    }
  }
  for key in [862, 863] {
    match obj.props.get(key) {
      None => ()
      Some(@rive.Uint(u)) if u <= 2U => ()
      _ => invalid = true
    }
  }
  for key in [859, 860] {
    match obj.props.get(key) {
      None => ()
      Some(@rive.Float32(v)) if v.is_finite() => ()
      _ => invalid = true
    }
  }
  if invalid {
    warnings.insert("ArtboardComponentListOverride")
    return None
  }
  Some({ id, artboard_id, })
}

///|
/// Reject `ArtboardComponentListOverride (606)` entries whose static
/// `artboardId (858)` lies outside the file's artboard table, recording an
/// honest warning and pruning the out-of-range rule before playback.
fn validate_list_override_boards(
  boards : Array[Board],
  extra_warnings : Array[Array[String]],
) -> Unit {
  let count = boards.length()
  for i in 0..<count {
    let lists = boards[i].lists
    if lists.is_empty() {
      continue
    }
    let mut changed = false
    let next_lists : Array[ComponentListSpec] = []
    for spec in lists {
      if spec.overrides.is_empty() {
        next_lists.push(spec)
        continue
      }
      let kept : Array[ComponentListOverrideSpec] = []
      let mut list_pruned = false
      for ov in spec.overrides {
        if ov.artboard_id >= 0 && ov.artboard_id >= count {
          list_pruned = true
          extra_warnings[i].push("ArtboardComponentListOverride")
        } else {
          kept.push(ov)
        }
      }
      if list_pruned {
        changed = true
        next_lists.push({ ..spec, overrides: kept, })
      } else {
        next_lists.push(spec)
      }
    }
    if changed {
      boards[i] = { ..boards[i], lists: next_lists, }
    }
  }
}

///|
fn read_override_artboard_id(f : Frame, ov_id : Int32) -> Int32 {
  let raw = f.uint(ov_id, 858, 0xFFFF_FFFFU)
  if raw == 0xFFFF_FFFFU {
    -1
  } else if raw <= 2147483647U {
    raw.reinterpret_as_int()
  } else {
    -2
  }
}

///|
/// Mirrors `ArtboardComponentList::attachArtboardOverride`: select the matching
/// `606` override for `row_board_id` (the instantiated artboard index, including
/// any `ArtboardListMapRule (648)` remap). An exact `artboardId == row_board_id`
/// match wins immediately; otherwise the last wildcard (`artboardId == -1`) applies.
fn find_matching_list_override(
  f : Frame,
  spec : ComponentListSpec,
  row_board_id : Int32,
  collapsed : Array[Bool],
) -> Int32 {
  let mut matched = -1
  for ov in spec.overrides {
    if is_collapsed(collapsed, ov.id) {
      continue
    }
    let target_ab = read_override_artboard_id(f, ov.id)
    if target_ab == -1 {
      matched = ov.id
    } else if target_ab == row_board_id {
      matched = ov.id
      break
    }
  }
  matched
}

///|
/// Resolve one axis of `StyleOverrider` + `LayoutComponent::effective*ScaleType`
/// for a matched `606` override.
/// Why: `StyleOverrider` applies `-1.0` as sentinel for the row artboard's
/// original authored dimension, maps `fixed` (0) through the override's unit
/// (`Point`/`Percent` -> fixed, `Auto` -> fill, `Undefined` -> base scale),
/// maps `fill` (1) to `Auto`+`fill`, and maps `hug` (2) to `Auto`+`hug`.
fn resolve_override_axis(
  scale_in : Int32,
  units_in : Int32,
  raw_val : Double,
  orig_val : Double,
  row_val : Double,
  base_units : Int32,
  base_scale : Int32,
) -> (Double, Int32, Int32) {
  let actual = if !raw_val.is_finite() || raw_val == -1.0 {
    orig_val
  } else {
    raw_val.max(0.0)
  }
  match scale_in {
    0 => {
      let u = if units_in >= 0 && units_in <= 3 { units_in } else { 1 }
      let s = match u {
        1 | 2 => 0
        3 => 1
        _ => base_scale
      }
      (actual, u, s)
    }
    1 => (actual, 3, 1)
    2 => (row_val, 3, 2)
    _ => (row_val, base_units, base_scale)
  }
}

///|
/// Compute overridden `(w_val, h_val, w_units, h_units, w_scale, h_scale)` for
/// a list row matched to `ov_id`.
fn resolve_list_row_override_sizing(
  f : Frame,
  ov_id : Int32,
  row_inst : NestedInstance,
  base_style : LayoutStyle,
) -> (Double, Double, Int32, Int32, Int32, Int32) {
  let orig_w = number(row_inst.frame.objects[0].props.get(7), 0.0).max(0.0)
  let orig_h = number(row_inst.frame.objects[0].props.get(8), 0.0).max(0.0)
  let row_w = row_inst.frame.num(0, 7, 0.0).max(0.0)
  let row_h = row_inst.frame.num(0, 8, 0.0).max(0.0)
  let w_scale_in = f.num(ov_id, 862, 0.0).to_int()
  let h_scale_in = f.num(ov_id, 863, 0.0).to_int()
  let w_units_in = f.num(ov_id, 856, 1.0).to_int()
  let h_units_in = f.num(ov_id, 861, 1.0).to_int()
  let iw_raw = f.num(ov_id, 859, -1.0)
  let ih_raw = f.num(ov_id, 860, -1.0)
  let (w_val, w_units, w_scale) = resolve_override_axis(
    w_scale_in,
    w_units_in,
    iw_raw,
    orig_w,
    row_w,
    base_style.w_units,
    base_style.w_scale,
  )
  // Why: Mirrors `StyleOverrider::updateHeightOverride` in
  // `include/rive/layout/style_overrider.hpp`: its `hug` branch checks
  // `instanceWidthScaleType() == 2`, so `h_scale == 2` with `w_scale != 2`
  // leaves the row artboard's own height style untouched.
  let eff_h_scale_in = if h_scale_in == 2 && w_scale_in != 2 {
    -1
  } else {
    h_scale_in
  }
  let (h_val, h_units, h_scale) = resolve_override_axis(
    eff_h_scale_in,
    h_units_in,
    ih_raw,
    orig_h,
    row_h,
    base_style.h_units,
    base_style.h_scale,
  )
  (w_val, h_val, w_units, h_units, w_scale, h_scale)
}

///|
/// Resolve a standalone (non-layout-hosted) list row's size override when a
/// `606` override sets fixed point or hug sizing on a free-form `559` list.
fn resolve_non_layout_list_row_override_size(
  f : Frame,
  list_state : ComponentListState,
  row : ComponentListRow,
  collapsed : Array[Bool],
) -> (Double, Double)? {
  let ov_id = find_matching_list_override(
    f,
    list_state.spec,
    row.board_id,
    collapsed,
  )
  if ov_id < 0 {
    return None
  }
  let base_style = row.inst.frame.read_layout_style(0)
  let (w_val, h_val, w_units, h_units, w_scale, h_scale) = resolve_list_row_override_sizing(
    f,
    ov_id,
    row.inst,
    base_style,
  )
  let raw_w = row.inst.frame.num(0, 7, 0.0).max(0.0)
  let raw_h = row.inst.frame.num(0, 8, 0.0).max(0.0)
  let mut eff_w = if w_scale == 0 && w_units == 1 { w_val } else { raw_w }
  let mut eff_h = if h_scale == 0 && h_units == 1 { h_val } else { raw_h }
  if w_scale == 2 || h_scale == 2 {
    let row_collapsed = row.inst.frame.compute_collapsed()
    let row_sol = empty_layout_solution()
    let (hw, hh) = measure_container_hug(
      row.inst.frame,
      0,
      eff_w,
      eff_h,
      base_style.direction != 2,
      row.inst.nested,
      row.inst.nested_by_id,
      row_collapsed,
      row.inst.board.media,
      row_sol,
      0,
      probing=true,
      lists=row.inst.lists,
      lists_by_id=row.inst.lists_by_id,
      force_hug_w=w_scale == 2,
      force_hug_h=h_scale == 2,
    )
    if w_scale == 2 {
      eff_w = hw
    }
    if h_scale == 2 {
      eff_h = hh
    }
  }
  Some((eff_w.max(0.0), eff_h.max(0.0)))
}
