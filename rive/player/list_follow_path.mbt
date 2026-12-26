///|
/// Immutable description of one validated `ListFollowPathConstraint (625)`
/// child attached to an `ArtboardComponentList (559)` host.
priv struct ListFollowPathSpec {
  id : Int32
  target : Int32
}

///|
/// Validate one `ListFollowPathConstraint (625)` attached to a `559` host.
/// Invalid/missing targets, self-subtree targets, unsupported transform spaces,
/// or non-finite static parameters emit `"ListFollowPathConstraint"` and are
/// skipped safely.
fn validate_and_extract_list_follow_path(
  id : Int32,
  obj : @rive.RivObject,
  host_id : Int32,
  objects : Array[@rive.RivObject],
  warnings : Set[String],
) -> ListFollowPathSpec? {
  let target : Int32 = match obj.props.get(173) {
    Some(@rive.Uint(v)) if v <= 2147483647U => {
      let tid = v.reinterpret_as_int()
      if tid > 0 &&
        objects.get(tid) is Some(t_obj) &&
        is_transform_target(t_obj.kind) {
        tid
      } else {
        warnings.insert("ListFollowPathConstraint")
        return None
      }
    }
    _ => {
      warnings.insert("ListFollowPathConstraint")
      return None
    }
  }
  if is_in_subtree(objects, target, [host_id]) {
    warnings.insert("ListFollowPathConstraint")
    return None
  }
  for key in [172, 363, 888, 889] {
    match obj.props.get(key) {
      None => ()
      Some(@rive.Float32(v)) if v.is_finite() => ()
      _ => {
        warnings.insert("ListFollowPathConstraint")
        return None
      }
    }
  }
  for key in [179, 180] {
    match obj.props.get(key) {
      None => ()
      Some(@rive.Uint(u)) if u <= 1U => ()
      _ => {
        warnings.insert("ListFollowPathConstraint")
        return None
      }
    }
  }
  Some({ id, target, })
}

///|
/// Evaluate all `ListFollowPathConstraint (625)` children of mounted `559`
/// lists in this artboard, storing each constrained row's local transform
/// (`m_artboardTransforms[artboard]`) into `layout.list_row_transforms`.
/// Why: Measures the target path's contours once per constraint and reuses
/// the measured arc-length table across all rows. Skips path constraints while
/// `list_state.virtualized` is active (matching `ArtboardComponentList::updateConstraints`
/// checking `!virtualizationEnabled()`) so the virtualized viewport places rows.
/// Drawing composes the full rotated matrix (`list_world * row_m`), while pointer
/// hit-testing and host queries use only `(row_m.x, row_m.y)`, matching
/// `ArtboardComponentList`.
fn Frame::solve_list_constraints(
  f : Frame,
  layout : LayoutSolution,
  overrides : Map[Int32, Matrix],
  collapsed : Array[Bool],
  lists : Array[ComponentListState],
) -> Unit {
  for list_state in lists {
    let spec = list_state.spec
    let host_id = spec.id
    if is_collapsed(collapsed, host_id) || layout.hidden.contains(host_id) {
      continue
    }
    // Populate standalone 606 override sizes for non-layout lists.
    if !spec.overrides.is_empty() {
      for row_idx, row_opt in list_state.rows {
        guard row_opt is Some(row) else { continue }
        if !layout.list_row_boxes.contains((host_id, row_idx)) &&
          !layout.list_row_hidden.contains((host_id, row_idx)) {
          if resolve_non_layout_list_row_override_size(
              f, list_state, row, collapsed,
            )
            is Some(sz) {
            layout.list_row_sizes[(host_id, row_idx)] = sz
          }
        }
      }
    }
    if spec.follow_constraints.is_empty() || list_state.virtualized {
      continue
    }
    let realized_indices : Array[Int32] = []
    let row_transforms : Array[Matrix] = []
    for row_idx, row_opt in list_state.rows {
      guard row_opt is Some(row) else { continue }
      if layout.list_row_hidden.contains((host_id, row_idx)) {
        continue
      }
      realized_indices.push(row_idx)
      let init_m = match layout.list_row_boxes.get((host_id, row_idx)) {
        Some((bx, by, bw, bh)) => {
          let ox = row.inst.scene.frame.num(0, 11, 0.0)
          let oy = row.inst.scene.frame.num(0, 12, 0.0)
          { ..identity(), x: bx + ox * bw, y: by + oy * bh, }
        }
        None =>
          {
            ..identity(),
            x: row.inst.scene.frame.num(0, 13, 0.0),
            y: row.inst.scene.frame.num(0, 14, 0.0),
          }
      }
      row_transforms.push(init_m)
    }
    let count = realized_indices.length()
    if count == 0 {
      continue
    }
    let list_world = world_of(f, host_id, overrides)
    let mut applied_any = false
    for cspec in spec.follow_constraints {
      let cid = cspec.id
      let target = cspec.target
      if is_collapsed(collapsed, cid) ||
        target <= 0 ||
        is_collapsed(collapsed, target) {
        continue
      }
      let strength = f.num(cid, 172, 1.0)
      let distance = f.num(cid, 363, 0.0)
      let distance_end = f.num(cid, 888, 1.0)
      let distance_offset = f.num(cid, 889, 0.0)
      if !strength.is_finite() ||
        !distance.is_finite() ||
        !distance_end.is_finite() ||
        !distance_offset.is_finite() {
        continue
      }
      let orient = f.num(cid, 364, 1.0) != 0.0
      let use_offset = f.num(cid, 365, 0.0) != 0.0
      let target_kind = f.objects[target].kind
      let contours : Array[Contour] = []
      if target_kind == 3 {
        f.collect_shape_follow_contours(target, overrides, collapsed, contours)
      } else if is_path_kind(target_kind) {
        f.collect_path_contour(target, overrides, contours)
      }
      let (measured, total_length) = measure_contour_list(
        contours,
        wang=FOLLOW_TOLERANCE,
      )
      let start_offset = distance_offset + distance
      let start_to_end = distance_end - distance
      let offset_step = if count <= 1 {
        0.0
      } else {
        start_to_end / (count - 1).to_double()
      }
      for i in 0..<count {
        let pct = start_offset + i.to_double() * offset_step
        let tb = follow_path_target_transform(
          f, host_id, target, target_kind, overrides, measured, total_length, contours,
          pct, strength, orient, use_offset,
        )
        if follow_path_constrain_transform(
            f,
            cid,
            target,
            row_transforms[i],
            list_world,
            tb,
            overrides,
            strength,
            orient,
          )
          is Some(next_m) {
          row_transforms[i] = next_m
        }
      }
      applied_any = true
    }
    if applied_any {
      for i in 0..<count {
        layout.list_row_transforms[(host_id, realized_indices[i])] = row_transforms[i]
      }
    }
  }
}
