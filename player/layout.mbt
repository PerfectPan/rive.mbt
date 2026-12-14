///|
/// Publicly observable resolved layout box for a LayoutComponent (409) in root
/// artboard space. Coordinates match `worldTransform().decompose()` (top-left).
#derive(ToJson)
pub struct LayoutBox {
  id : Int32
  name : String
  x : Double
  y : Double
  width : Double
  height : Double
}

///|
/// Per-frame solved layout state for one artboard frame. Computed cleanly from
/// the current pose so repeated `picture()` reads never accumulate state.
priv struct LayoutSolution {
  /// Local slot (x, y, width, height) relative to parent content space.
  boxes : Map[Int32, (Double, Double, Double, Double)]
  /// Artboard transform overrides for layout-controlled components (409 / 452).
  /// Merged with IK overrides so world transforms are shared consistently.
  transforms : Map[Int32, Matrix]
  /// Artboard-space slot top-left origins for LayoutParticipant (1066) hosts,
  /// shifted alongside `transforms` by `shift_layout_subtree`.
  slot_origins : Map[Int32, Point]
  /// Components collapsed by `display: none` (including their subtrees).
  hidden : Set[Int32]
  /// Resolved box size (width, height) passed down to NestedArtboardLayout (452).
  nested_sizes : Map[Int32, (Double, Double)]
  /// Resolved local slot `(x, y, width, height)` for each mounted `559` list row `(host_id, row_idx)`.
  list_row_boxes : Map[(Int32, Int32), (Double, Double, Double, Double)]
  /// Inherited horizontal layout direction (`true` = LTR) for each mounted `559` list row.
  list_row_ltr : Map[(Int32, Int32), Bool]
  /// Mounted `559` list rows collapsed by `display: none` on the row artboard.
  list_row_hidden : Set[(Int32, Int32)]
  /// Per-row transform in list space from `ListFollowPathConstraint (625)`.
  list_row_transforms : Map[(Int32, Int32), Matrix]
  /// Standalone size override for non-layout `559` list rows with `606` overrides.
  list_row_sizes : Map[(Int32, Int32), (Double, Double)]
  /// Resolved inner content size (w, h, w_scale, h_scale) for Text inside LayoutComponent.
  text_slots : Map[Int32, (Double, Double, Int32, Int32)]
  /// Propagated (width, height) for ParametricPath children (4/7/8/51/52) inside LayoutComponent.
  path_sizes : Map[Int32, (Double, Double)]
  /// Per-frame memo for `measure_container_hug` keyed by
  /// `((id << 2) | exact_flags, avail_w, avail_h)` so wrapping or bounded
  /// containers re-measure accurately under changed constraints while repeated
  /// queries under identical constraints stay O(1).
  hug_memo : Map[(Int32, Int64, Int64), (Double, Double)]
}

///|
fn empty_layout_solution() -> LayoutSolution {
  {
    boxes: Map([]),
    transforms: Map([]),
    slot_origins: Map([]),
    hidden: Set([]),
    nested_sizes: Map([]),
    list_row_boxes: Map([]),
    list_row_ltr: Map([]),
    list_row_hidden: Set([]),
    list_row_transforms: Map([]),
    list_row_sizes: Map([]),
    text_slots: Map([]),
    path_sizes: Map([]),
    hug_memo: Map([]),
  }
}

///|
priv struct LayoutStyle {
  display_none : Bool
  layout_type : Int32 // 0=flex, 1=grid, 2=stack
  position_type : Int32 // 0=static, 1=relative, 2=absolute
  flex_direction : Int32 // 0=col, 1=col-rev, 2=row, 3=row-rev
  direction : Int32 // 0=inherit, 1=ltr, 2=rtl
  flex_wrap : Int32 // 0=nowrap, 1=wrap, 2=wrap-rev
  alignment_type : Int32 // 0..11 LayoutAlignmentType
  justify_items : Int32 // YGJustify: 7=Stretch, 1=Center, 8=Start, 9=End
  justify_self : Int32 // YGJustify: 6=Auto, 1=Center, 8=Start, 9=End
  w_scale : Int32 // 0=fixed, 1=fill, 2=hug
  h_scale : Int32
  w_units : Int32 // 0=undef, 1=point, 2=percent, 3=auto
  h_units : Int32
  min_w : Double
  max_w : Double
  min_h : Double
  max_h : Double
  min_w_units : Int32
  max_w_units : Int32
  min_h_units : Int32
  max_h_units : Int32
  gap_h : Double
  gap_v : Double
  gap_h_units : Int32
  gap_v_units : Int32
  pad_l : Double
  pad_r : Double
  pad_t : Double
  pad_b : Double
  pad_l_units : Int32
  pad_r_units : Int32
  pad_t_units : Int32
  pad_b_units : Int32
  mar_l : Double
  mar_r : Double
  mar_t : Double
  mar_b : Double
  mar_l_units : Int32
  mar_r_units : Int32
  mar_t_units : Int32
  mar_b_units : Int32
  bor_l : Double
  bor_r : Double
  bor_t : Double
  bor_b : Double
  bor_l_units : Int32
  bor_r_units : Int32
  bor_t_units : Int32
  bor_b_units : Int32
  pos_l : Double
  pos_r : Double
  pos_t : Double
  pos_b : Double
  pos_l_units : Int32
  pos_r_units : Int32
  pos_t_units : Int32
  pos_b_units : Int32
  flex_basis : Double
  flex_basis_units : Int32
  aspect_ratio : Double
  intrinsically_sized : Bool
  hug_unbounded : Bool
  link_corner_radius : Bool
  radius_tl : Double
  radius_tr : Double
  radius_bl : Double
  radius_br : Double
}

///|
fn default_layout_style() -> LayoutStyle {
  {
    display_none: false,
    layout_type: 0,
    position_type: 1,
    flex_direction: 2,
    direction: 0,
    flex_wrap: 0,
    alignment_type: 0,
    justify_items: 7,
    justify_self: 6,
    w_scale: 0,
    h_scale: 0,
    w_units: 1,
    h_units: 1,
    min_w: 0.0,
    max_w: 0.0,
    min_h: 0.0,
    max_h: 0.0,
    min_w_units: 0,
    max_w_units: 0,
    min_h_units: 0,
    max_h_units: 0,
    gap_h: 0.0,
    gap_v: 0.0,
    gap_h_units: 0,
    gap_v_units: 0,
    pad_l: 0.0,
    pad_r: 0.0,
    pad_t: 0.0,
    pad_b: 0.0,
    pad_l_units: 0,
    pad_r_units: 0,
    pad_t_units: 0,
    pad_b_units: 0,
    mar_l: 0.0,
    mar_r: 0.0,
    mar_t: 0.0,
    mar_b: 0.0,
    mar_l_units: 0,
    mar_r_units: 0,
    mar_t_units: 0,
    mar_b_units: 0,
    bor_l: 0.0,
    bor_r: 0.0,
    bor_t: 0.0,
    bor_b: 0.0,
    bor_l_units: 0,
    bor_r_units: 0,
    bor_t_units: 0,
    bor_b_units: 0,
    pos_l: 0.0,
    pos_r: 0.0,
    pos_t: 0.0,
    pos_b: 0.0,
    pos_l_units: 0,
    pos_r_units: 0,
    pos_t_units: 0,
    pos_b_units: 0,
    flex_basis: 0.0,
    flex_basis_units: 3,
    aspect_ratio: 0.0,
    intrinsically_sized: false,
    hug_unbounded: false,
    link_corner_radius: true,
    radius_tl: 0.0,
    radius_tr: 0.0,
    radius_bl: 0.0,
    radius_br: 0.0,
  }
}

///|
fn Frame::style_id_of(f : Frame, id : Int32) -> Int32 {
  let sid = int_field(f.objects[id], 494, -1)
  if f.objects.get(sid) is Some(obj) && obj.kind == 420 {
    return sid
  }
  for child in f.children[id] {
    if f.objects[child].kind == 420 {
      return child
    }
  }
  -1
}

///|
fn Frame::read_layout_style(f : Frame, id : Int32) -> LayoutStyle {
  let sid = f.style_id_of(id)
  if sid < 0 {
    return default_layout_style()
  }
  {
    display_none: f.num(sid, 596, 0.0).to_int() == 1,
    layout_type: f.num(sid, 1059, 0.0).to_int(),
    position_type: f.num(sid, 597, 1.0).to_int(),
    flex_direction: f.num(sid, 598, 2.0).to_int(),
    direction: f.num(sid, 599, 0.0).to_int(),
    flex_wrap: f.num(sid, 604, 0.0).to_int(),
    alignment_type: f.num(sid, 632, 0.0).to_int(),
    justify_items: f.num(sid, 1045, 7.0).to_int(),
    justify_self: f.num(sid, 1046, 6.0).to_int(),
    w_scale: f.num(sid, 655, 0.0).to_int(),
    h_scale: f.num(sid, 656, 0.0).to_int(),
    w_units: f.num(sid, 607, 1.0).to_int(),
    h_units: f.num(sid, 608, 1.0).to_int(),
    min_w: f.num(sid, 502, 0.0),
    max_w: f.num(sid, 500, 0.0),
    min_h: f.num(sid, 503, 0.0),
    max_h: f.num(sid, 501, 0.0),
    min_w_units: f.num(sid, 627, 0.0).to_int(),
    max_w_units: f.num(sid, 629, 0.0).to_int(),
    min_h_units: f.num(sid, 628, 0.0).to_int(),
    max_h_units: f.num(sid, 630, 0.0).to_int(),
    gap_h: f.num(sid, 498, 0.0),
    gap_v: f.num(sid, 499, 0.0),
    gap_h_units: f.num(sid, 625, 0.0).to_int(),
    gap_v_units: f.num(sid, 626, 0.0).to_int(),
    pad_l: f.num(sid, 512, 0.0),
    pad_r: f.num(sid, 513, 0.0),
    pad_t: f.num(sid, 514, 0.0),
    pad_b: f.num(sid, 515, 0.0),
    pad_l_units: f.num(sid, 617, 0.0).to_int(),
    pad_r_units: f.num(sid, 618, 0.0).to_int(),
    pad_t_units: f.num(sid, 619, 0.0).to_int(),
    pad_b_units: f.num(sid, 620, 0.0).to_int(),
    mar_l: f.num(sid, 508, 0.0),
    mar_r: f.num(sid, 509, 0.0),
    mar_t: f.num(sid, 510, 0.0),
    mar_b: f.num(sid, 511, 0.0),
    mar_l_units: f.num(sid, 613, 0.0).to_int(),
    mar_r_units: f.num(sid, 614, 0.0).to_int(),
    mar_t_units: f.num(sid, 615, 0.0).to_int(),
    mar_b_units: f.num(sid, 616, 0.0).to_int(),
    bor_l: f.num(sid, 504, 0.0),
    bor_r: f.num(sid, 505, 0.0),
    bor_t: f.num(sid, 506, 0.0),
    bor_b: f.num(sid, 507, 0.0),
    bor_l_units: f.num(sid, 609, 0.0).to_int(),
    bor_r_units: f.num(sid, 610, 0.0).to_int(),
    bor_t_units: f.num(sid, 611, 0.0).to_int(),
    bor_b_units: f.num(sid, 612, 0.0).to_int(),
    pos_l: f.num(sid, 516, 0.0),
    pos_r: f.num(sid, 517, 0.0),
    pos_t: f.num(sid, 518, 0.0),
    pos_b: f.num(sid, 519, 0.0),
    pos_l_units: f.num(sid, 621, 0.0).to_int(),
    pos_r_units: f.num(sid, 622, 0.0).to_int(),
    pos_t_units: f.num(sid, 623, 0.0).to_int(),
    pos_b_units: f.num(sid, 624, 0.0).to_int(),
    flex_basis: f.num(sid, 523, 0.0),
    flex_basis_units: f.num(sid, 705, 3.0).to_int(),
    aspect_ratio: f.num(sid, 524, 0.0),
    intrinsically_sized: f.num(sid, 606, 0.0) != 0.0,
    hug_unbounded: f.num(sid, 451, 0.0) != 0.0,
    link_corner_radius: f.num(sid, 639, 1.0) != 0.0,
    radius_tl: f.num(sid, 640, 0.0),
    radius_tr: f.num(sid, 641, 0.0),
    radius_bl: f.num(sid, 642, 0.0),
    radius_br: f.num(sid, 643, 0.0),
  }
}

///|
fn is_layout_provider_kind(kind : Int32) -> Bool {
  kind == 409 || kind == 452
}

///|
fn has_layout_nodes(objects : Array[@rive.RivObject]) -> Bool {
  for i in 1..<objects.length() {
    let k = objects[i].kind
    if k == 409 ||
      k == 451 ||
      k == 452 ||
      k == 1066 ||
      (
        k == 559 &&
        (
          int_field(objects[i], 5, 0) == 0 ||
          (int_field(objects[i], 129, 0) & 256) != 0
        )
      ) {
      return true
    }
  }
  false
}

///|
/// Emit honest warnings for unsupported layout features (empty/invalid Grid, Scroll).
fn validate_layout_warnings(
  objects : Array[@rive.RivObject],
  warnings : Set[String],
) -> Unit {
  let grid_track_owners : Set[Int32] = Set([])
  let grid_track_counts : Map[(Int32, Int32), Int32] = Map([])
  for obj in objects {
    if obj.kind == 1058 {
      let coll_u = match obj.props.get(1061) {
        Some(@rive.Uint(u)) => u
        _ => 0U
      }
      let t_type_u = match obj.props.get(1062) {
        Some(@rive.Uint(u)) => u
        _ => 0U
      }
      let max_type_u = match obj.props.get(1064) {
        Some(@rive.Uint(u)) => u
        _ => 0U
      }
      let val_bad = match obj.props.get(1063) {
        Some(@rive.Float32(v)) => !v.is_finite()
        _ => false
      }
      let max_val_bad = match obj.props.get(1065) {
        Some(@rive.Float32(v)) => !v.is_finite()
        _ => false
      }
      let owner = int_field(obj, 5, -1)
      let coll = if coll_u <= 3U { coll_u.reinterpret_as_int() } else { -1 }
      let count = grid_track_counts.get((owner, coll)).unwrap_or(0) + 1
      grid_track_counts[(owner, coll)] = count
      if coll_u > 3U ||
        t_type_u > 3U ||
        max_type_u > 4U ||
        val_bad ||
        max_val_bad ||
        count > MAX_GRID_TRACKS {
        warnings.insert("LayoutGrid")
      } else {
        grid_track_owners.insert(owner)
      }
    } else if obj.kind == 1068 {
      let col = match obj.props.get(1047) {
        Some(@rive.Uint(u)) => zigzag_decode_u32(u)
        _ => 0
      }
      let row = match obj.props.get(1048) {
        Some(@rive.Uint(u)) => zigzag_decode_u32(u)
        _ => 0
      }
      let cspan_bad = match obj.props.get(1049) {
        Some(@rive.Uint(u)) => u > MAX_GRID_SPAN.reinterpret_as_uint()
        _ => false
      }
      let rspan_bad = match obj.props.get(1050) {
        Some(@rive.Uint(u)) => u > MAX_GRID_SPAN.reinterpret_as_uint()
        _ => false
      }
      if col > MAX_GRID_LINE ||
        col < -MAX_GRID_LINE ||
        row > MAX_GRID_LINE ||
        row < -MAX_GRID_LINE ||
        cspan_bad ||
        rspan_bad {
        warnings.insert("LayoutGrid")
      }
    }
  }
  for obj in objects {
    if obj.kind == 420 {
      let ltype = int_field(obj, 1059, 0)
      if ltype == 1 {
        let owner = int_field(obj, 5, -1)
        if !grid_track_owners.contains(owner) {
          warnings.insert("LayoutGrid")
        }
      } else if ltype > 2 {
        warnings.insert("LayoutType")
      }
      if int_field(obj, 605, 0) == 2 {
        warnings.insert("LayoutScroll")
      }
    }
  }
  validate_layout_anim_warnings(objects, warnings)
}

///|
fn mark_subtree_hidden(f : Frame, id : Int32, hidden : Set[Int32]) -> Unit {
  hidden.insert(id)
  for child in f.children[id] {
    mark_subtree_hidden(f, child, hidden)
  }
}

///|
priv struct LayoutChildItem {
  id : Int32
  list_host_id : Int32
  list_row_idx : Int32
  list_row_board_id : Int32
  list_row_inst : NestedInstance?
}

///|
/// Collect layout child entries under `container_id`, descending through
/// transparent `Node (2)` and active `Solo (147)` wrappers while expanding
/// mounted `ArtboardComponentList (559)` rows in place when the list joins
/// this layout.
fn collect_layout_child_items(
  f : Frame,
  container_id : Int32,
  collapsed : Array[Bool],
  lists : Array[ComponentListState],
  lists_by_id : Map[Int32, Int32],
  through_group : Bool,
  out : Array[LayoutChildItem],
  depth~ : Int32 = 0,
) -> Unit {
  if depth > MAX_PARTICIPANT_DESCEND_DEPTH {
    return
  }
  for child in f.children[container_id] {
    if is_collapsed(collapsed, child) {
      continue
    }
    let k = f.objects[child].kind
    if is_layout_provider_kind(k) || f.participant_of(child) >= 0 {
      out.push({
        id: child,
        list_host_id: -1,
        list_row_idx: -1,
        list_row_board_id: -1,
        list_row_inst: None,
      })
    } else if k == 559 && list_joins_layout(f, child, through_group) {
      if lists_by_id.get(child) is Some(lidx) {
        let list_state = lists[lidx]
        for row_idx, row_opt in list_state.rows {
          if row_opt is Some(row) {
            out.push({
              id: child,
              list_host_id: child,
              list_row_idx: row_idx,
              list_row_board_id: row.board_id,
              list_row_inst: Some(row.inst),
            })
          }
        }
      }
    } else if k == 2 || k == 147 {
      collect_layout_child_items(
        f,
        child,
        collapsed,
        lists,
        lists_by_id,
        true,
        out,
        depth=depth + 1,
      )
    }
  }
}

///|
fn resolve_unit(val : Double, units : Int32, basis : Double) -> Double {
  match units {
    1 => val
    2 => basis * val / 100.0
    _ => 0.0
  }
}

///|
fn resolve_optional_unit(
  val : Double,
  units : Int32,
  basis : Double,
) -> Double? {
  match units {
    1 => Some(val)
    2 => Some(basis * val / 100.0)
    _ => None
  }
}

///|
/// Map Rive LayoutAlignmentType (0..11) + main-axis orientation to
/// `(main_distribute, cross_align)` where:
/// main: 0=start, 1=center, 2=end, 3=spaceBetween
/// cross: 0=start, 1=center, 2=end
fn container_alignment(align_type : Int32, is_row : Bool) -> (Int32, Int32) {
  match align_type {
    9 => (3, 0)
    10 => (3, 1)
    11 => (3, 2)
    _ => {
      let horiz = match align_type {
        0 | 3 | 6 => 0
        1 | 4 | 7 => 1
        _ => 2
      }
      let vert = match align_type {
        0 | 1 | 2 => 0
        3 | 4 | 5 => 1
        _ => 2
      }
      if is_row {
        (horiz, vert)
      } else {
        (vert, horiz)
      }
    }
  }
}

///|
/// Map Rive LayoutAlignmentType (0..11) to `(horiz, vert)` for Stack containers,
/// where 0=start, 1=center, 2=end. Space-between collapses vertically to start.
fn stack_alignment(align_type : Int32) -> (Int32, Int32) {
  let horiz = match align_type {
    0 | 3 | 6 | 9 => 0
    1 | 4 | 7 | 10 => 1
    _ => 2
  }
  let vert = match align_type {
    3 | 4 | 5 => 1
    6 | 7 | 8 => 2
    _ => 0
  }
  (horiz, vert)
}

///|
/// Resolve a Stack child's inline alignment from YGJustify (6=Auto inherits
/// container alignment; 1=Center; 9=End; others collapse to Start).
fn stack_item_horiz(justify_self : Int32, container_horiz : Int32) -> Int32 {
  match justify_self {
    6 => container_horiz
    1 => 1
    9 => 2
    _ => 0
  }
}

///|
fn stack_axis_pos(
  origin : Double,
  inner : Double,
  size : Double,
  mar_start : Double,
  mar_end : Double,
  auto_start : Bool,
  auto_end : Bool,
  align : Int32,
) -> Double {
  let free = inner - size - mar_start - mar_end
  if free > 0.0 && (auto_start || auto_end) {
    if auto_start && auto_end {
      origin + mar_start + free / 2.0
    } else if auto_start {
      origin + mar_start + free
    } else {
      origin + mar_start
    }
  } else {
    match align {
      1 => origin + free / 2.0 + mar_start
      2 => origin + inner - size - mar_end
      _ => origin + mar_start
    }
  }
}

///|
fn stack_rel_offset(
  start_val : Double,
  start_units : Int32,
  end_val : Double,
  end_units : Int32,
  basis : Double,
) -> Double {
  match
    (
      resolve_optional_unit(start_val, start_units, basis),
      resolve_optional_unit(end_val, end_units, basis),
    ) {
    (Some(s), _) => s
    (None, Some(e)) => -e
    (None, None) => 0.0
  }
}

///|
fn clamp_min_max(
  val : Double,
  min_v : Double,
  min_u : Int32,
  max_v : Double,
  max_u : Int32,
  basis : Double,
) -> Double {
  let mut out = val
  if resolve_optional_unit(max_v, max_u, basis) is Some(hi) && hi >= 0.0 {
    if out > hi {
      out = hi
    }
  }
  if resolve_optional_unit(min_v, min_u, basis) is Some(lo) && lo > 0.0 {
    if out < lo {
      out = lo
    }
  }
  out.max(0.0)
}

///|
/// Sizing of a container, nested board, list row or participating host.
priv struct ChildSpec {
  id : Int32
  list_host_id : Int32
  list_row_idx : Int32
  list_row_inst : NestedInstance?
  style : LayoutStyle
  is_nested_layout : Bool
  is_participant : Bool
  w_val : Double
  h_val : Double
  w_units : Int32
  h_units : Int32
  w_scale : Int32
  h_scale : Int32
  frac_w : Double
  frac_h : Double
  mar_l : Double
  mar_r : Double
  mar_t : Double
  mar_b : Double
  is_ltr : Bool
}

///|
fn read_child_spec(
  f : Frame,
  item : LayoutChildItem,
  parent_w : Double,
  parent_h : Double,
  parent_is_ltr : Bool,
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  collapsed~ : Array[Bool] = [],
  lists~ : Array[ComponentListState] = [],
  lists_by_id~ : Map[Int32, Int32] = Map([]),
) -> ChildSpec {
  if item.list_row_inst is Some(row_inst) {
    let base_style = row_inst.frame.read_layout_style(0)
    let mut w_val = row_inst.frame.num(0, 7, 0.0).max(0.0)
    let mut h_val = row_inst.frame.num(0, 8, 0.0).max(0.0)
    let mut w_units = base_style.w_units
    let mut h_units = base_style.h_units
    let mut w_scale = base_style.w_scale
    let mut h_scale = base_style.h_scale
    if lists_by_id.get(item.list_host_id) is Some(lidx) {
      let ov_id = find_matching_list_override(
        f,
        lists[lidx].spec,
        item.list_row_board_id,
        collapsed,
      )
      if ov_id >= 0 {
        let (ow, oh, owu, ohu, ows, ohs) = resolve_list_row_override_sizing(
          f, ov_id, row_inst, base_style,
        )
        w_val = ow
        h_val = oh
        w_units = owu
        h_units = ohu
        w_scale = ows
        h_scale = ohs
      }
    }
    let mar_start = resolve_unit(
      base_style.mar_l,
      base_style.mar_l_units,
      parent_w,
    )
    let mar_end = resolve_unit(
      base_style.mar_r,
      base_style.mar_r_units,
      parent_w,
    )
    let (mar_l, mar_r) = if parent_is_ltr {
      (mar_start, mar_end)
    } else {
      (mar_end, mar_start)
    }
    let mar_t = resolve_unit(base_style.mar_t, base_style.mar_t_units, parent_h)
    let mar_b = resolve_unit(base_style.mar_b, base_style.mar_b_units, parent_h)
    return {
      id: item.id,
      list_host_id: item.list_host_id,
      list_row_idx: item.list_row_idx,
      list_row_inst: Some(row_inst),
      style: base_style,
      is_nested_layout: true,
      is_participant: false,
      w_val,
      h_val,
      w_units,
      h_units,
      w_scale,
      h_scale,
      frac_w: row_inst.frame.num(0, 706, 1.0).max(0.0),
      frac_h: row_inst.frame.num(0, 707, 1.0).max(0.0),
      mar_l,
      mar_r,
      mar_t,
      mar_b,
      is_ltr: match base_style.direction {
        2 => false
        1 => true
        _ => parent_is_ltr
      },
    }
  }
  let id = item.id
  let pid = f.participant_of(id)
  if pid >= 0 {
    return read_participant_spec(f, id, pid, parent_is_ltr)
  }
  let obj = f.objects[id]
  let is_nested_layout = obj.kind == 452
  if is_nested_layout {
    let base_style = match nested_by_id.get(id) {
      Some(idx) => nested[idx].frame.read_layout_style(0)
      None => default_layout_style()
    }
    let child_w_default = match nested_by_id.get(id) {
      Some(idx) => nested[idx].frame.num(0, 7, 0.0)
      None => 0.0
    }
    let child_h_default = match nested_by_id.get(id) {
      Some(idx) => nested[idx].frame.num(0, 8, 0.0)
      None => 0.0
    }
    let iw = f.num(id, 663, -1.0)
    let ih = f.num(id, 664, -1.0)
    let w_val = if iw >= 0.0 { iw } else { child_w_default }
    let h_val = if ih >= 0.0 { ih } else { child_h_default }
    // Why: NestedArtboardLayout (452) defaults are fixed (scale=0) and point
    // (unit=1) per NestedArtboardLayoutBase, unconditionally applied through
    // StyleOverrider::updateWidthOverride/updateHeightOverride rather than
    // inheriting the referenced artboard's style when omitted from the wire.
    // Note upstream updateHeightOverride checks instanceWidthScaleType() == 2
    // for the hug branch, leaving height overrides unset otherwise.
    let inst_w_units = f.num(id, 665, 1.0).to_int()
    let inst_h_units = f.num(id, 666, 1.0).to_int()
    let inst_w_scale = f.num(id, 667, 0.0).to_int()
    let inst_h_scale = f.num(id, 668, 0.0).to_int()
    let (w_scale, w_units) = match inst_w_scale {
      0 => (0, inst_w_units)
      1 => (1, 3)
      2 => (2, 3)
      _ => (base_style.w_scale, base_style.w_units)
    }
    let (h_scale, h_units) = match inst_h_scale {
      0 => (0, inst_h_units)
      1 => (1, 3)
      _ =>
        if inst_w_scale == 2 {
          (2, 3)
        } else {
          (base_style.h_scale, base_style.h_units)
        }
    }
    let frac_w = match nested_by_id.get(id) {
      Some(idx) => nested[idx].frame.num(0, 706, 1.0).max(0.0)
      None => 1.0
    }
    let frac_h = match nested_by_id.get(id) {
      Some(idx) => nested[idx].frame.num(0, 707, 1.0).max(0.0)
      None => 1.0
    }
    let mar_start = resolve_unit(
      base_style.mar_l,
      base_style.mar_l_units,
      parent_w,
    )
    let mar_end = resolve_unit(
      base_style.mar_r,
      base_style.mar_r_units,
      parent_w,
    )
    let (mar_l, mar_r) = if parent_is_ltr {
      (mar_start, mar_end)
    } else {
      (mar_end, mar_start)
    }
    let mar_t = resolve_unit(base_style.mar_t, base_style.mar_t_units, parent_h)
    let mar_b = resolve_unit(base_style.mar_b, base_style.mar_b_units, parent_h)
    return {
      id,
      list_host_id: -1,
      list_row_idx: -1,
      list_row_inst: None,
      style: base_style,
      is_nested_layout: true,
      is_participant: false,
      w_val,
      h_val,
      w_units,
      h_units,
      w_scale,
      h_scale,
      frac_w,
      frac_h,
      mar_l,
      mar_r,
      mar_t,
      mar_b,
      is_ltr: match base_style.direction {
        2 => false
        1 => true
        _ => parent_is_ltr
      },
    }
  }
  let style = f.read_layout_style(id)
  let mar_start = resolve_unit(style.mar_l, style.mar_l_units, parent_w)
  let mar_end = resolve_unit(style.mar_r, style.mar_r_units, parent_w)
  let (mar_l, mar_r) = if parent_is_ltr {
    (mar_start, mar_end)
  } else {
    (mar_end, mar_start)
  }
  let mar_t = resolve_unit(style.mar_t, style.mar_t_units, parent_h)
  let mar_b = resolve_unit(style.mar_b, style.mar_b_units, parent_h)
  let is_ltr = match style.direction {
    2 => false
    1 => true
    _ => parent_is_ltr
  }
  {
    id,
    list_host_id: -1,
    list_row_idx: -1,
    list_row_inst: None,
    style,
    is_nested_layout: false,
    is_participant: false,
    w_val: f.num(id, 7, 0.0).max(0.0),
    h_val: f.num(id, 8, 0.0).max(0.0),
    w_units: style.w_units,
    h_units: style.h_units,
    w_scale: style.w_scale,
    h_scale: style.h_scale,
    frac_w: f.num(id, 706, 1.0).max(0.0),
    frac_h: f.num(id, 707, 1.0).max(0.0),
    mar_l,
    mar_r,
    mar_t,
    mar_b,
    is_ltr,
  }
}

///|
fn effective_axis_unit(
  scale : Int32,
  stored_units : Int32,
  is_absolute : Bool,
  is_legacy_hug : Bool,
) -> Int32 {
  if is_absolute && scale != 2 {
    return stored_units
  }
  if scale != 0 {
    return 3 // Auto
  }
  if stored_units == 1 || stored_units == 2 {
    return stored_units
  }
  if is_legacy_hug {
    3
  } else {
    1
  }
}

///|
fn estimate_text_intrinsic(f : Frame, text_id : Int32) -> (Double, Double) {
  let sizing = f.num(text_id, 284, 0.0).to_int()
  let authored_w = f.num(text_id, 285, 0.0).max(0.0)
  let authored_h = f.num(text_id, 286, 0.0).max(0.0)
  if sizing == 2 && authored_w > 0.0 && authored_h > 0.0 {
    return (authored_w, authored_h)
  }
  let mut first_style = -1
  for child in f.children[text_id] {
    if is_text_style_kind(f.objects[child].kind) {
      first_style = child
      break
    }
  }
  let para_spacing = f.num(text_id, 371, 0.0).max(0.0)
  let mut max_line_w = 0.0
  let mut cur_line_w = 0.0
  let mut cur_line_h = 0.0
  let mut total_h = 0.0
  let mut has_text = false

  fn char_advance(
    ch : Char,
    font_size : Double,
    letter_spacing : Double,
  ) -> Double {
    let cp = ch.to_int()
    let ratio = if cp == 0x20 {
      0.32
    } else if (cp >= 0x2E80 && cp <= 0x9FFF) ||
      (cp >= 0xAC00 && cp <= 0xD7AF) ||
      (cp >= 0xFF00 && cp <= 0xFFEF) {
      1.0
    } else {
      0.58
    }
    font_size * ratio + letter_spacing
  }

  for child in f.children[text_id] {
    if f.objects[child].kind != 135 {
      continue
    }
    let content = f.str(child, 268, "")
    if content.is_empty() {
      continue
    }
    has_text = true
    let raw_style = f.uint(child, 272, 0xFFFF_FFFFU)
    let sid = if raw_style <= 2147483647U {
      let cand = raw_style.reinterpret_as_int()
      if f.objects.get(cand) is Some(sobj) && is_text_style_kind(sobj.kind) {
        cand
      } else {
        first_style
      }
    } else {
      first_style
    }
    let font_size = if sid >= 0 { f.num(sid, 274, 12.0).max(1.0) } else { 12.0 }
    let raw_lh = if sid >= 0 { f.num(sid, 370, -1.0) } else { -1.0 }
    let line_h = if raw_lh >= 0.0 { raw_lh } else { font_size * 1.2 }
    let letter_spacing = if sid >= 0 { f.num(sid, 390, 0.0) } else { 0.0 }
    if line_h > cur_line_h {
      cur_line_h = line_h
    }
    let chars = content.to_array()
    let len = chars.length()
    let mut i = 0
    while i < len {
      let ch = chars[i]
      if ch == '\r' || ch == '\n' {
        if cur_line_w > max_line_w {
          max_line_w = cur_line_w
        }
        total_h += cur_line_h + para_spacing
        cur_line_w = 0.0
        cur_line_h = line_h
        if ch == '\r' && i + 1 < len && chars[i + 1] == '\n' {
          i += 2
        } else {
          i += 1
        }
      } else if ch == '\u{2028}' {
        if cur_line_w > max_line_w {
          max_line_w = cur_line_w
        }
        total_h += cur_line_h
        cur_line_w = 0.0
        cur_line_h = line_h
        i += 1
      } else {
        cur_line_w += char_advance(ch, font_size, letter_spacing)
        i += 1
      }
    }
  }
  if !has_text {
    return (authored_w, authored_h)
  }
  if cur_line_w > max_line_w {
    max_line_w = cur_line_w
  }
  total_h += cur_line_h
  if sizing == 1 && authored_w > 0.0 {
    let wrapped_lines = (max_line_w / authored_w).ceil().max(1.0)
    let est_h = (total_h * wrapped_lines).max(authored_h)
    return (authored_w, est_h)
  }
  (max_line_w.max(authored_w), total_h.max(authored_h))
}

///|
fn measure_leaf_intrinsic(f : Frame, id : Int32) -> (Double, Double) {
  let mut max_w = 0.0
  let mut max_h = 0.0
  for child in f.children[id] {
    let k = f.objects[child].kind
    if k == 134 {
      let (tw, th) = estimate_text_intrinsic(f, child)
      if tw > max_w {
        max_w = tw
      }
      if th > max_h {
        max_h = th
      }
    } else if k == 569 {
      let (tw, th) = estimate_text_input_intrinsic(f, child)
      if tw > max_w {
        max_w = tw
      }
      if th > max_h {
        max_h = th
      }
    } else if k == 3 {
      for sub in f.children[child] {
        let sk = f.objects[sub].kind
        if sk == 4 || sk == 7 || sk == 8 || sk == 51 || sk == 52 {
          let sw = f.num(sub, 20, 0.0).max(0.0)
          let sh = f.num(sub, 21, 0.0).max(0.0)
          if sw > max_w {
            max_w = sw
          }
          if sh > max_h {
            max_h = sh
          }
        }
      }
    }
  }
  (max_w, max_h)
}

///|
fn hug_size_key(v : Double) -> Int64 {
  let norm = if v == 0.0 { 0.0 } else { v }
  norm.reinterpret_as_int64()
}

///|
/// Resolve a Flex child's main-axis basis before flex grow/shrink, applying its
/// explicit flex-basis (when filling the main axis) and min/max constraints.
fn resolve_flex_item_main_size(
  spec : ChildSpec,
  base_w : Double,
  base_h : Double,
  is_row : Bool,
  avail_main : Double,
) -> (Double, Double, Double) {
  let fill_main = if is_row { spec.w_scale == 1 } else { spec.h_scale == 1 }
  let basis_opt = if fill_main {
    resolve_optional_unit(
      spec.style.flex_basis,
      spec.style.flex_basis_units,
      avail_main,
    )
  } else {
    None
  }
  // Why: LayoutComponent::applyBaseStyle keeps flexBasis=Auto (default 3) for
  // fill items (both 409 and hosted 452 artboards) so containers with
  // children start from their content basis, whereas
  // LayoutParticipant::applyBaseStyle forces flexBasis=0pt.
  let raw_main = match basis_opt {
    Some(b) => b.max(0.0)
    None =>
      if fill_main {
        if spec.is_participant || spec.style.flex_basis_units != 3 {
          0.0
        } else if is_row {
          base_w
        } else {
          base_h
        }
      } else if is_row {
        base_w
      } else {
        base_h
      }
  }
  let min_main = match
    resolve_optional_unit(
      if is_row {
        spec.style.min_w
      } else {
        spec.style.min_h
      },
      if is_row {
        spec.style.min_w_units
      } else {
        spec.style.min_h_units
      },
      avail_main,
    ) {
    Some(v) => v.max(0.0)
    None => 0.0
  }
  let max_main = match
    resolve_optional_unit(
      if is_row {
        spec.style.max_w
      } else {
        spec.style.max_h
      },
      if is_row {
        spec.style.max_w_units
      } else {
        spec.style.max_h_units
      },
      avail_main,
    ) {
    Some(v) if v >= 0.0 => v
    _ => 1.0e15
  }
  (raw_main.max(min_main).min(max_main), min_main, max_main)
}

///|
fn is_flex_cross_auto(
  spec : ChildSpec,
  is_row : Bool,
  fill_cross : Bool,
) -> Bool {
  if spec.is_participant || fill_cross {
    return false
  }
  let is_legacy_hug = !spec.is_nested_layout &&
    spec.w_scale == 0 &&
    spec.h_scale == 0 &&
    spec.style.intrinsically_sized
  let cross_unit = effective_axis_unit(
    if is_row {
      spec.h_scale
    } else {
      spec.w_scale
    },
    if is_row {
      spec.h_units
    } else {
      spec.w_units
    },
    false,
    is_legacy_hug,
  )
  cross_unit == 3 &&
  (
    spec.list_row_inst is None ||
    (if is_row { spec.h_scale == 2 } else { spec.w_scale == 2 })
  )
}

///|
/// Cap nested multi-flex cross-axis re-measurement along a single call chain so
/// deep alternating flex trees cannot branch exponentially while independent
/// sibling branches stay unconstrained.
const MAX_FLEX_REMEASURE_DEPTH : Int32 = 4

///|
fn make_flex_item(
  spec : ChildSpec,
  base_w : Double,
  base_h : Double,
  is_row : Bool,
  avail_main : Double,
  avail_cross : Double,
) -> FlexItem {
  let fill_main = if is_row { spec.w_scale == 1 } else { spec.h_scale == 1 }
  let fill_cross = if is_row { spec.h_scale == 1 } else { spec.w_scale == 1 }
  let frac_main = if is_row { spec.frac_w } else { spec.frac_h }
  let grow = if fill_main { frac_main } else { 0.0 }
  let shrink = if fill_main { frac_main } else { 0.0 }
  let (main_size, min_main, max_main) = resolve_flex_item_main_size(
    spec, base_w, base_h, is_row, avail_main,
  )
  let raw_cross = if is_row { base_h } else { base_w }
  let min_cross = match
    resolve_optional_unit(
      if is_row {
        spec.style.min_h
      } else {
        spec.style.min_w
      },
      if is_row {
        spec.style.min_h_units
      } else {
        spec.style.min_w_units
      },
      avail_cross,
    ) {
    Some(v) => v.max(0.0)
    None => 0.0
  }
  let max_cross = match
    resolve_optional_unit(
      if is_row {
        spec.style.max_h
      } else {
        spec.style.max_w
      },
      if is_row {
        spec.style.max_h_units
      } else {
        spec.style.max_w_units
      },
      avail_cross,
    ) {
    Some(v) if v >= 0.0 => v
    _ => 1.0e15
  }
  let cross_size = raw_cross.max(min_cross).min(max_cross)
  let cross_auto = is_flex_cross_auto(spec, is_row, fill_cross)
  let (main_mar_start, main_mar_end, cross_mar_start, cross_mar_end) = if is_row {
    (spec.mar_l, spec.mar_r, spec.mar_t, spec.mar_b)
  } else {
    (spec.mar_t, spec.mar_b, spec.mar_l, spec.mar_r)
  }
  {
    spec,
    main_size,
    cross_size,
    main_mar_start,
    main_mar_end,
    cross_mar_start,
    cross_mar_end,
    grow,
    shrink,
    fill_cross,
    cross_auto,
    min_main,
    max_main,
    min_cross,
    max_cross,
  }
}

///|
/// Distribute remaining main-axis space across one Flex line and re-measure
/// auto cross sizes for children whose main size changed.
fn distribute_flex_line(
  f : Frame,
  items : Array[FlexItem],
  is_row : Bool,
  avail_main : Double,
  main_gap : Double,
  inner_w : Double,
  inner_h : Double,
  exact_cross : Bool,
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  collapsed : Array[Bool],
  media : Media,
  sol : LayoutSolution,
  depth : Int32,
  probing~ : Bool = false,
  remeasure_depth~ : Int32 = 0,
  lists~ : Array[ComponentListState] = [],
  lists_by_id~ : Map[Int32, Int32] = Map([]),
  scroll~ : Array[ScrollState] = [],
) -> Unit {
  let n = items.length()
  let mut used_main = main_gap * (n - 1).to_double().max(0.0)
  let mut total_grow = 0.0
  let mut total_scaled_shrink = 0.0
  for item in items {
    used_main += item.main_size + item.main_mar_start + item.main_mar_end
    total_grow += item.grow
    total_scaled_shrink += item.shrink * item.main_size
  }
  let free_main = avail_main - used_main
  let growing = free_main > 0.0 && total_grow > 0.0
  let shrinking = free_main < 0.0 && total_scaled_shrink > 0.0
  if !growing && !shrinking {
    return
  }
  let total_weight = if growing { total_grow } else { total_scaled_shrink }
  for item in items {
    let weight = if growing { item.grow } else { item.shrink * item.main_size }
    if weight > 0.0 {
      let prev_main = item.main_size
      let next = item.main_size + free_main * (weight / total_weight)
      item.main_size = next.min(item.max_main).max(item.min_main).max(0.0)
      if item.cross_auto &&
        (item.main_size - prev_main).abs() > 0.0001 &&
        remeasure_depth < MAX_FLEX_REMEASURE_DEPTH {
        let next_cross = measure_flex_child_cross_at_main(
          f,
          item.spec,
          item.main_size,
          is_row,
          inner_w,
          inner_h,
          exact_cross,
          nested,
          nested_by_id,
          collapsed,
          media,
          sol,
          depth,
          probing~,
          remeasure_depth=remeasure_depth + 1,
          lists~,
          lists_by_id~,
          scroll~,
        )
        item.cross_size = next_cross.max(item.min_cross).min(item.max_cross)
      }
    }
  }
}

///|
/// Measure a Flex child's cross-axis size given a resolved exact main-axis size.
fn measure_flex_child_cross_at_main(
  f : Frame,
  spec : ChildSpec,
  alloc_main : Double,
  is_row : Bool,
  inner_w : Double,
  inner_h : Double,
  exact_cross : Bool,
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  collapsed : Array[Bool],
  media : Media,
  sol : LayoutSolution,
  depth : Int32,
  probing~ : Bool = false,
  remeasure_depth~ : Int32 = 0,
  lists~ : Array[ComponentListState] = [],
  lists_by_id~ : Map[Int32, Int32] = Map([]),
  scroll~ : Array[ScrollState] = [],
) -> Double {
  if spec.is_participant {
    let (pw, ph) = resolve_participant_base_size(
      f,
      spec,
      if is_row {
        alloc_main
      } else {
        inner_w
      },
      if is_row {
        inner_h
      } else {
        alloc_main
      },
      media,
      collapsed,
      probing,
    )
    return if is_row { ph } else { pw }
  }
  let is_abs = spec.style.position_type == 2
  let is_legacy_hug = !spec.is_nested_layout &&
    spec.w_scale == 0 &&
    spec.h_scale == 0 &&
    spec.style.intrinsically_sized
  let cross_scale = if is_row { spec.h_scale } else { spec.w_scale }
  let cross_units = if is_row { spec.h_units } else { spec.w_units }
  let cross_val = if is_row { spec.h_val } else { spec.w_val }
  let cross_parent = if is_row { inner_h } else { inner_w }
  let cross_mar = if is_row {
    spec.mar_t + spec.mar_b
  } else {
    spec.mar_l + spec.mar_r
  }
  let min_cross_v = if is_row { spec.style.min_h } else { spec.style.min_w }
  let min_cross_u = if is_row {
    spec.style.min_h_units
  } else {
    spec.style.min_w_units
  }
  let max_cross_v = if is_row { spec.style.max_h } else { spec.style.max_w }
  let max_cross_u = if is_row {
    spec.style.max_h_units
  } else {
    spec.style.max_w_units
  }
  let cross_u = effective_axis_unit(
    cross_scale, cross_units, is_abs, is_legacy_hug,
  )
  let mut cross_opt = resolve_optional_unit(cross_val, cross_u, cross_parent)
  if cross_opt is None && (spec.list_row_inst is None || cross_scale == 2) {
    let meas_cross = clamp_min_max(
      (cross_parent - cross_mar).max(0.0),
      min_cross_v,
      min_cross_u,
      max_cross_v,
      max_cross_u,
      cross_parent,
    )
    let (meas_w, meas_h, ew, eh) = if is_row {
      (alloc_main, meas_cross, true, exact_cross && cross_scale == 1)
    } else {
      (meas_cross, alloc_main, exact_cross && cross_scale == 1, true)
    }
    if measure_spec_content(
        f,
        spec,
        meas_w,
        meas_h,
        nested,
        nested_by_id,
        collapsed,
        media,
        sol,
        depth,
        probing~,
        exact_w=ew,
        exact_h=eh,
        remeasure_depth~,
        lists~,
        lists_by_id~,
        scroll~,
      )
      is Some((hw, hh)) {
      cross_opt = Some(if is_row { hh } else { hw })
    }
  }
  let mut cross = match cross_opt {
    Some(v) => v
    None =>
      if spec.is_nested_layout && cross_scale != 0 {
        0.0
      } else {
        cross_val
      }
  }
  if spec.style.aspect_ratio > 0.0 && cross == 0.0 && alloc_main > 0.0 {
    cross = if is_row {
      alloc_main / spec.style.aspect_ratio
    } else {
      alloc_main * spec.style.aspect_ratio
    }
  }
  clamp_min_max(
    cross, min_cross_v, min_cross_u, max_cross_v, max_cross_u, cross_parent,
  )
}

///|
/// Measure a non-wrapping Flex container with a definite main axis when it
/// contains flexible children alongside siblings. Returns `None` if no flexible
/// child is present so the caller can use its regular single-pass loop.
fn measure_exact_main_flex(
  f : Frame,
  child_items : Array[LayoutChildItem],
  is_row : Bool,
  is_ltr : Bool,
  inner_w : Double,
  inner_h : Double,
  main_gap : Double,
  pad_h : Double,
  pad_v : Double,
  exact_w : Bool,
  exact_h : Bool,
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  collapsed : Array[Bool],
  media : Media,
  sol : LayoutSolution,
  depth : Int32,
  remeasure_depth : Int32,
  lists : Array[ComponentListState],
  lists_by_id : Map[Int32, Int32],
  scroll~ : Array[ScrollState] = [],
) -> (Double, Double)? {
  let avail_main = if is_row { inner_w } else { inner_h }
  let avail_cross = if is_row { inner_h } else { inner_w }
  let exact_cross = if is_row { exact_h } else { exact_w }
  let flow_specs : Array[ChildSpec] = []
  let mut flex_count = 0
  let mut single_flex_idx = -1
  for item in child_items {
    let spec = read_child_spec(
      f,
      item,
      inner_w,
      inner_h,
      is_ltr,
      nested,
      nested_by_id,
      collapsed~,
      lists~,
      lists_by_id~,
    )
    if spec.style.display_none || spec.style.position_type == 2 {
      continue
    }
    let fill_main = if is_row { spec.w_scale == 1 } else { spec.h_scale == 1 }
    let frac_main = if is_row { spec.frac_w } else { spec.frac_h }
    if fill_main && frac_main > 0.0 {
      single_flex_idx = flow_specs.length()
      flex_count += 1
    }
    flow_specs.push(spec)
  }
  if flex_count == 0 {
    return None
  }
  let gaps = main_gap * (flow_specs.length() - 1).to_double().max(0.0)
  let items : Array[FlexItem] = []
  let mut fixed_main = 0.0
  for idx, spec in flow_specs {
    if flex_count == 1 && idx == single_flex_idx {
      // Why: Matches Yoga's singleFlexChild fast path: skip initial basis
      // measurement and measure the lone flexible child once at its allocated
      // remaining main size.
      items.push(
        make_flex_item(spec, 0.0, 0.0, is_row, avail_main, avail_cross),
      )
      continue
    }
    let child_ew = !is_row && exact_w && spec.w_scale == 1
    let child_eh = is_row && exact_h && spec.h_scale == 1
    let (cw, ch) = resolve_child_base_size(
      f,
      spec,
      inner_w,
      inner_h,
      nested,
      nested_by_id,
      collapsed,
      media,
      sol,
      depth + 1,
      exact_w=child_ew,
      exact_h=child_eh,
      remeasure_depth~,
      lists~,
      lists_by_id~,
      scroll~,
    )
    let item = make_flex_item(spec, cw, ch, is_row, avail_main, avail_cross)
    fixed_main += item.main_size + item.main_mar_start + item.main_mar_end
    items.push(item)
  }
  if flex_count == 1 {
    let flex_item = items[single_flex_idx]
    let flex_mar = flex_item.main_mar_start + flex_item.main_mar_end
    flex_item.main_size = (avail_main - fixed_main - gaps - flex_mar)
      .min(flex_item.max_main)
      .max(flex_item.min_main)
      .max(0.0)
    let flex_cross = measure_flex_child_cross_at_main(
      f,
      flex_item.spec,
      flex_item.main_size,
      is_row,
      inner_w,
      inner_h,
      exact_cross,
      nested,
      nested_by_id,
      collapsed,
      media,
      sol,
      depth,
      remeasure_depth~,
      lists~,
      lists_by_id~,
      scroll~,
    )
    flex_item.cross_size = flex_cross
      .max(flex_item.min_cross)
      .min(flex_item.max_cross)
  } else {
    distribute_flex_line(
      f,
      items,
      is_row,
      avail_main,
      main_gap,
      inner_w,
      inner_h,
      exact_cross,
      nested,
      nested_by_id,
      collapsed,
      media,
      sol,
      depth,
      remeasure_depth~,
      lists~,
      lists_by_id~,
      scroll~,
    )
  }
  let mut measured_main = gaps
  let mut max_cross = 0.0
  for item in items {
    measured_main += item.main_size + item.main_mar_start + item.main_mar_end
    let outer_cross = item.cross_size +
      item.cross_mar_start +
      item.cross_mar_end
    if outer_cross > max_cross {
      max_cross = outer_cross
    }
  }
  Some(
    if is_row {
      (measured_main + pad_h, max_cross + pad_v)
    } else {
      (max_cross + pad_h, measured_main + pad_v)
    },
  )
}

///|
/// Measure intrinsic (hug) size of a layout container when one or both axes are
/// auto/hug. Returns `(width, height)` including container padding and border.
fn measure_container_hug(
  f : Frame,
  id : Int32,
  avail_w : Double,
  avail_h : Double,
  parent_is_ltr : Bool,
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  collapsed : Array[Bool],
  media : Media,
  sol : LayoutSolution,
  depth : Int32,
  probing~ : Bool = false,
  exact_w~ : Bool = false,
  exact_h~ : Bool = false,
  remeasure_depth~ : Int32 = 0,
  lists~ : Array[ComponentListState] = [],
  lists_by_id~ : Map[Int32, Int32] = Map([]),
  force_hug_w~ : Bool = false,
  force_hug_h~ : Bool = false,
  scroll~ : Array[ScrollState] = [],
) -> (Double, Double) {
  let exact_flags = (if exact_w { 1 } else { 0 }) |
    (if exact_h { 2 } else { 0 })
  let memo_key = (
    (id << 2) | exact_flags,
    hug_size_key(avail_w),
    hug_size_key(avail_h),
  )
  if !probing &&
    !force_hug_w &&
    !force_hug_h &&
    sol.hug_memo.get(memo_key) is Some(cached) {
    return cached
  }
  if depth > 48 {
    return (0.0, 0.0)
  }
  let style = f.read_layout_style(id)
  if style.display_none {
    if !probing && !force_hug_w && !force_hug_h {
      sol.hug_memo[memo_key] = (0.0, 0.0)
    }
    return (0.0, 0.0)
  }
  let is_ltr = match style.direction {
    2 => false
    1 => true
    _ => parent_is_ltr
  }
  let pad_h = resolve_unit(style.pad_l, style.pad_l_units, avail_w) +
    resolve_unit(style.pad_r, style.pad_r_units, avail_w) +
    resolve_unit(style.bor_l, style.bor_l_units, avail_w) +
    resolve_unit(style.bor_r, style.bor_r_units, avail_w)
  let pad_v = resolve_unit(style.pad_t, style.pad_t_units, avail_h) +
    resolve_unit(style.pad_b, style.pad_b_units, avail_h) +
    resolve_unit(style.bor_t, style.bor_t_units, avail_h) +
    resolve_unit(style.bor_b, style.bor_b_units, avail_h)
  if !scroll.is_empty() &&
    virtual_scroll_hug_size(
      f, id, scroll, lists, lists_by_id, collapsed, pad_h, pad_v, avail_w, avail_h,
    )
    is Some(vsz) {
    if !probing && !force_hug_w && !force_hug_h {
      sol.hug_memo[memo_key] = vsz
    }
    return vsz
  }
  let inner_w = (avail_w - pad_h).max(0.0)
  let inner_h = (avail_h - pad_v).max(0.0)
  let child_items : Array[LayoutChildItem] = []
  collect_layout_child_items(
    f, id, collapsed, lists, lists_by_id, false, child_items,
  )
  if child_items.is_empty() {
    // Why: LayoutComponent::syncStyle only attaches a measure function to a
    // leaf when it hugs or is flagged intrinsicallySized; a plain fill leaf
    // with free child shapes keeps 0 content basis (padding/border only).
    let measure_w = style.w_scale == 2 ||
      style.intrinsically_sized ||
      force_hug_w
    let measure_h = style.h_scale == 2 ||
      style.intrinsically_sized ||
      force_hug_h
    let (lw, lh) = if measure_w || measure_h {
      measure_leaf_intrinsic(f, id)
    } else {
      (0.0, 0.0)
    }
    let clamped_w = if !measure_w {
      0.0
    } else if style.hug_unbounded || probing {
      lw
    } else {
      lw.min(inner_w)
    }
    let clamped_h = if !measure_h {
      0.0
    } else if style.hug_unbounded || probing {
      lh
    } else {
      lh.min(inner_h)
    }
    let res = (clamped_w + pad_h, clamped_h + pad_v)
    if !probing && !force_hug_w && !force_hug_h {
      sol.hug_memo[memo_key] = res
    }
    return res
  }
  let is_stack = style.layout_type == 2
  let is_row = style.flex_direction == 2 || style.flex_direction == 3
  let hugs_main = if is_row { style.w_scale == 2 } else { style.h_scale == 2 }
  let can_wrap = !is_stack &&
    style.layout_type != 1 &&
    !probing &&
    (style.flex_wrap == 1 || style.flex_wrap == 2) &&
    !(hugs_main && style.hug_unbounded)
  let exact_main = if is_row { exact_w } else { exact_h }
  let gap_h = resolve_unit(style.gap_h, style.gap_h_units, avail_w)
  let gap_v = resolve_unit(style.gap_v, style.gap_v_units, avail_h)
  let main_gap = if is_row { gap_h } else { gap_v }
  let cross_gap = if is_row { gap_v } else { gap_h }
  let avail_main = if is_row { inner_w } else { inner_h }

  if !is_stack &&
    style.layout_type != 1 &&
    !can_wrap &&
    !probing &&
    exact_main &&
    measure_exact_main_flex(
      f,
      child_items,
      is_row,
      is_ltr,
      inner_w,
      inner_h,
      main_gap,
      pad_h,
      pad_v,
      exact_w,
      exact_h,
      nested,
      nested_by_id,
      collapsed,
      media,
      sol,
      depth,
      remeasure_depth,
      lists,
      lists_by_id,
      scroll~,
    )
    is Some(res) {
    if remeasure_depth < MAX_FLEX_REMEASURE_DEPTH {
      sol.hug_memo[memo_key] = res
    }
    return res
  }

  let mut max_w = 0.0
  let mut max_h = 0.0
  let mut unwrapped_main = 0.0
  let mut cur_main = 0.0
  let mut cur_cross = 0.0
  let mut max_line_main = 0.0
  let mut total_cross = 0.0
  let mut line_items = 0
  let mut line_count = 0
  let mut count = 0
  for item in child_items {
    let spec = read_child_spec(
      f,
      item,
      inner_w,
      inner_h,
      is_ltr,
      nested,
      nested_by_id,
      collapsed~,
      lists~,
      lists_by_id~,
    )
    if spec.style.display_none || spec.style.position_type == 2 {
      continue
    }
    let child_ew = if is_stack {
      exact_w && spec.w_scale == 1
    } else {
      !is_row && exact_w && spec.w_scale == 1
    }
    let child_eh = if is_stack {
      exact_h && spec.h_scale == 1
    } else {
      is_row && exact_h && spec.h_scale == 1
    }
    let (cw, ch) = resolve_child_base_size(
      f,
      spec,
      inner_w,
      inner_h,
      nested,
      nested_by_id,
      collapsed,
      media,
      sol,
      depth + 1,
      probing~,
      exact_w=child_ew,
      exact_h=child_eh,
      remeasure_depth~,
      lists~,
      lists_by_id~,
      scroll~,
    )
    if is_stack {
      let outer_w = cw + spec.mar_l + spec.mar_r
      let outer_h = ch + spec.mar_t + spec.mar_b
      if outer_w > max_w {
        max_w = outer_w
      }
      if outer_h > max_h {
        max_h = outer_h
      }
    } else {
      let (item_main, _, _) = resolve_flex_item_main_size(
        spec, cw, ch, is_row, avail_main,
      )
      let outer_main = item_main +
        (if is_row { spec.mar_l + spec.mar_r } else { spec.mar_t + spec.mar_b })
      let outer_cross = (if is_row { ch } else { cw }) +
        (if is_row { spec.mar_t + spec.mar_b } else { spec.mar_l + spec.mar_r })
      if count > 0 {
        unwrapped_main += main_gap
      }
      unwrapped_main += outer_main
      let add_gap = if line_items == 0 { 0.0 } else { main_gap }
      if can_wrap &&
        line_items > 0 &&
        cur_main + add_gap + outer_main > avail_main + 0.0001 {
        if line_count > 0 {
          total_cross += cross_gap
        }
        total_cross += cur_cross
        if cur_main > max_line_main {
          max_line_main = cur_main
        }
        line_count += 1
        line_items = 1
        cur_main = outer_main
        cur_cross = outer_cross
      } else {
        cur_main += add_gap + outer_main
        if outer_cross > cur_cross {
          cur_cross = outer_cross
        }
        line_items += 1
      }
    }
    count += 1
  }
  if !is_stack && line_items > 0 {
    if line_count > 0 {
      total_cross += cross_gap
    }
    total_cross += cur_cross
    if cur_main > max_line_main {
      max_line_main = cur_main
    }
    line_count += 1
  }
  let res = if is_stack {
    (max_w + pad_h, max_h + pad_v)
  } else {
    // Why: Yoga upgrades an AtMost main axis to Exactly once a wrapping flex
    // container overflows its available inner main size, so the measured main
    // size fills the offered bound while the cross axis sums every line plus
    // inter-line gaps.
    let main_overflows = can_wrap &&
      count > 0 &&
      unwrapped_main > avail_main + 0.0001
    let measured_main = if main_overflows { avail_main } else { max_line_main }
    if is_row {
      (measured_main + pad_h, total_cross + pad_v)
    } else {
      (total_cross + pad_h, measured_main + pad_v)
    }
  }
  if !probing &&
    !force_hug_w &&
    !force_hug_h &&
    remeasure_depth < MAX_FLEX_REMEASURE_DEPTH {
    sol.hug_memo[memo_key] = res
  }
  res
}

///|
fn measure_spec_content(
  f : Frame,
  spec : ChildSpec,
  meas_w : Double,
  meas_h : Double,
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  collapsed : Array[Bool],
  media : Media,
  sol : LayoutSolution,
  depth : Int32,
  probing~ : Bool = false,
  exact_w~ : Bool = false,
  exact_h~ : Bool = false,
  remeasure_depth~ : Int32 = 0,
  lists~ : Array[ComponentListState] = [],
  lists_by_id~ : Map[Int32, Int32] = Map([]),
  scroll~ : Array[ScrollState] = [],
) -> (Double, Double)? {
  if spec.list_row_inst is Some(row_inst) {
    let row_collapsed = row_inst.frame.compute_collapsed()
    let row_sol = empty_layout_solution()
    return Some(
      measure_container_hug(
        row_inst.frame,
        0,
        meas_w,
        meas_h,
        spec.is_ltr,
        row_inst.nested,
        row_inst.nested_by_id,
        row_collapsed,
        row_inst.board.media,
        row_sol,
        depth + 1,
        probing~,
        exact_w~,
        exact_h~,
        remeasure_depth~,
        lists=row_inst.lists,
        lists_by_id=row_inst.lists_by_id,
        force_hug_w=spec.w_scale == 2,
        force_hug_h=spec.h_scale == 2,
        scroll=row_inst.scrolls,
      ),
    )
  }
  if spec.is_nested_layout {
    // Why: NestedArtboardLayout mounts the child artboard's root YGNode into
    // the parent container. When an axis maps to YGUnitAuto (fill or hug),
    // its content size comes from measuring the child artboard's own layout
    // tree rather than its authored width/height.
    if nested_by_id.get(spec.id) is Some(idx) {
      let inst = nested[idx]
      let child_collapsed = inst.frame.compute_collapsed()
      let child_sol = empty_layout_solution()
      return Some(
        measure_container_hug(
          inst.frame,
          0,
          meas_w,
          meas_h,
          spec.is_ltr,
          inst.nested,
          inst.nested_by_id,
          child_collapsed,
          inst.board.media,
          child_sol,
          depth + 1,
          probing~,
          exact_w~,
          exact_h~,
          remeasure_depth~,
          lists=inst.lists,
          lists_by_id=inst.lists_by_id,
          scroll=inst.scrolls,
        ),
      )
    }
    return None
  }
  Some(
    measure_container_hug(
      f,
      spec.id,
      meas_w,
      meas_h,
      spec.is_ltr,
      nested,
      nested_by_id,
      collapsed,
      media,
      sol,
      depth + 1,
      probing~,
      exact_w~,
      exact_h~,
      remeasure_depth~,
      lists~,
      lists_by_id~,
      scroll~,
    ),
  )
}

///|
fn resolve_child_base_size(
  f : Frame,
  spec : ChildSpec,
  parent_inner_w : Double,
  parent_inner_h : Double,
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  collapsed : Array[Bool],
  media : Media,
  sol : LayoutSolution,
  depth : Int32,
  probing~ : Bool = false,
  exact_w~ : Bool = false,
  exact_h~ : Bool = false,
  remeasure_depth~ : Int32 = 0,
  lists~ : Array[ComponentListState] = [],
  lists_by_id~ : Map[Int32, Int32] = Map([]),
  scroll~ : Array[ScrollState] = [],
) -> (Double, Double) {
  if spec.is_participant {
    return resolve_participant_base_size(
      f, spec, parent_inner_w, parent_inner_h, media, collapsed, probing,
    )
  }
  let is_abs = spec.style.position_type == 2
  let is_legacy_hug = !spec.is_nested_layout &&
    spec.w_scale == 0 &&
    spec.h_scale == 0 &&
    spec.style.intrinsically_sized
  let wu = effective_axis_unit(
    spec.w_scale,
    spec.w_units,
    is_abs,
    is_legacy_hug,
  )
  let hu = effective_axis_unit(
    spec.h_scale,
    spec.h_units,
    is_abs,
    is_legacy_hug,
  )
  let mut w_opt = resolve_optional_unit(spec.w_val, wu, parent_inner_w)
  let mut h_opt = resolve_optional_unit(spec.h_val, hu, parent_inner_h)
  let needs_measure = (w_opt is None || h_opt is None) &&
    (spec.list_row_inst is None || spec.w_scale == 2 || spec.h_scale == 2)
  if needs_measure {
    let raw_meas_w = match w_opt {
      Some(v) => v
      None => (parent_inner_w - spec.mar_l - spec.mar_r).max(0.0)
    }
    let raw_meas_h = match h_opt {
      Some(v) => v
      None => (parent_inner_h - spec.mar_t - spec.mar_b).max(0.0)
    }
    let meas_w = clamp_min_max(
      raw_meas_w,
      spec.style.min_w,
      spec.style.min_w_units,
      spec.style.max_w,
      spec.style.max_w_units,
      parent_inner_w,
    )
    let meas_h = clamp_min_max(
      raw_meas_h,
      spec.style.min_h,
      spec.style.min_h_units,
      spec.style.max_h,
      spec.style.max_h_units,
      parent_inner_h,
    )
    if measure_spec_content(
        f,
        spec,
        meas_w,
        meas_h,
        nested,
        nested_by_id,
        collapsed,
        media,
        sol,
        depth,
        probing~,
        exact_w=w_opt is Some(_) || exact_w,
        exact_h=h_opt is Some(_) || exact_h,
        remeasure_depth~,
        lists~,
        lists_by_id~,
        scroll~,
      )
      is Some((hw, hh)) {
      if spec.list_row_inst is Some(_) {
        if w_opt is None && spec.w_scale == 2 {
          w_opt = Some(hw)
        }
        if h_opt is None && spec.h_scale == 2 {
          h_opt = Some(hh)
        }
      } else {
        if w_opt is None {
          w_opt = Some(hw)
        }
        if h_opt is None {
          h_opt = Some(hh)
        }
      }
    }
  }
  let mut w = match w_opt {
    Some(v) => v
    None =>
      if spec.is_nested_layout && spec.w_scale != 0 {
        0.0
      } else {
        spec.w_val
      }
  }
  let mut h = match h_opt {
    Some(v) => v
    None =>
      if spec.is_nested_layout && spec.h_scale != 0 {
        0.0
      } else {
        spec.h_val
      }
  }
  if spec.style.aspect_ratio > 0.0 {
    if w > 0.0 && h == 0.0 {
      h = w / spec.style.aspect_ratio
    } else if h > 0.0 && w == 0.0 {
      w = h * spec.style.aspect_ratio
    }
  }
  w = clamp_min_max(
    w,
    spec.style.min_w,
    spec.style.min_w_units,
    spec.style.max_w,
    spec.style.max_w_units,
    parent_inner_w,
  )
  h = clamp_min_max(
    h,
    spec.style.min_h,
    spec.style.min_h_units,
    spec.style.max_h,
    spec.style.max_h_units,
    parent_inner_h,
  )
  (w, h)
}

///|
priv struct FlexItem {
  spec : ChildSpec
  mut main_size : Double
  mut cross_size : Double
  main_mar_start : Double
  main_mar_end : Double
  cross_mar_start : Double
  cross_mar_end : Double
  grow : Double
  shrink : Double
  fill_cross : Bool
  cross_auto : Bool
  min_main : Double
  max_main : Double
  min_cross : Double
  max_cross : Double
}

///|
priv struct FlexLine {
  items : Array[FlexItem]
  mut cross_size : Double
}

///|
fn solve_container_layout(
  f : Frame,
  id : Int32,
  box_w : Double,
  box_h : Double,
  parent_is_ltr : Bool,
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  collapsed : Array[Bool],
  media : Media,
  sol : LayoutSolution,
  depth : Int32,
  lists~ : Array[ComponentListState] = [],
  lists_by_id~ : Map[Int32, Int32] = Map([]),
  scroll~ : Array[ScrollState] = [],
  disp_size~ : (Double, Double)? = None,
  anim~ : LayoutAnimState? = None,
) -> Unit {
  if depth > 48 {
    return
  }
  let style = f.read_layout_style(id)
  let is_ltr = match style.direction {
    2 => false
    1 => true
    _ => parent_is_ltr
  }
  let pad_start = resolve_unit(style.pad_l, style.pad_l_units, box_w)
  let pad_end = resolve_unit(style.pad_r, style.pad_r_units, box_w)
  let (pad_l, pad_r) = if is_ltr {
    (pad_start, pad_end)
  } else {
    (pad_end, pad_start)
  }
  let pad_t = resolve_unit(style.pad_t, style.pad_t_units, box_h)
  let pad_b = resolve_unit(style.pad_b, style.pad_b_units, box_h)

  let bor_start = resolve_unit(style.bor_l, style.bor_l_units, box_w)
  let bor_end = resolve_unit(style.bor_r, style.bor_r_units, box_w)
  let (bor_l, bor_r) = if is_ltr {
    (bor_start, bor_end)
  } else {
    (bor_end, bor_start)
  }
  let bor_t = resolve_unit(style.bor_t, style.bor_t_units, box_h)
  let bor_b = resolve_unit(style.bor_b, style.bor_b_units, box_h)

  let content_x = bor_l + pad_l
  let content_y = bor_t + pad_t
  let inner_w = (box_w - pad_l - pad_r - bor_l - bor_r).max(0.0)
  let inner_h = (box_h - pad_t - pad_b - bor_t - bor_b).max(0.0)

  if id != 0 {
    let (eff_w, eff_h, eff_inner_w, eff_inner_h) = match disp_size {
      Some((dw, dh)) => {
        let cw = dw.max(0.0)
        let ch = dh.max(0.0)
        let dp_l = resolve_unit(style.pad_l, style.pad_l_units, cw)
        let dp_r = resolve_unit(style.pad_r, style.pad_r_units, cw)
        let db_l = resolve_unit(style.bor_l, style.bor_l_units, cw)
        let db_r = resolve_unit(style.bor_r, style.bor_r_units, cw)
        let dp_t = resolve_unit(style.pad_t, style.pad_t_units, ch)
        let dp_b = resolve_unit(style.pad_b, style.pad_b_units, ch)
        let db_t = resolve_unit(style.bor_t, style.bor_t_units, ch)
        let db_b = resolve_unit(style.bor_b, style.bor_b_units, ch)
        (
          cw,
          ch,
          (cw - dp_l - dp_r - db_l - db_r).max(0.0),
          (ch - dp_t - dp_b - db_t - db_b).max(0.0),
        )
      }
      None => (box_w, box_h, inner_w, inner_h)
    }
    propagate_content_size(
      f, id, eff_w, eff_h, eff_inner_w, eff_inner_h, style, collapsed, sol, 0,
    )
  }

  let child_items : Array[LayoutChildItem] = []
  collect_layout_child_items(
    f, id, collapsed, lists, lists_by_id, false, child_items,
  )
  if child_items.is_empty() {
    return
  }

  let is_grid = style.layout_type == 1
  let is_stack = style.layout_type == 2
  let (stack_horiz, stack_vert) = stack_alignment(style.alignment_type)
  let is_row = style.flex_direction == 2 || style.flex_direction == 3
  let is_reverse = style.flex_direction == 1 || style.flex_direction == 3
  // In a horizontal container, RTL reverses the visual main axis direction.
  let main_reversed = if is_row { is_reverse != !is_ltr } else { is_reverse }
  let gap_h = resolve_unit(style.gap_h, style.gap_h_units, box_w)
  let gap_v = resolve_unit(style.gap_v, style.gap_v_units, box_h)
  let main_gap = if is_row { gap_h } else { gap_v }
  let cross_gap = if is_row { gap_v } else { gap_h }
  let avail_main = if is_row { inner_w } else { inner_h }
  let avail_cross = if is_row { inner_h } else { inner_w }
  let (main_dist, cross_align) = container_alignment(
    style.alignment_type,
    is_row,
  )

  // Why: Mirrors `LayoutComponent::layoutTranslation`: direct layout children
  // of Artboard (0) step back by the artboard's origin (`-ox*w, -oy*h`) in
  // artboard-origin space so nested artboards with non-zero origin center
  // their layout box on the artboard anchor (and root artboards cancel
  // `content_transform`'s `+ox*w, +oy*h`).
  let (origin_dx, origin_dy) = if id == 0 {
    (-f.num(0, 11, 0.0) * box_w, -f.num(0, 12, 0.0) * box_h)
  } else {
    (0.0, 0.0)
  }

  let flow_items : Array[FlexItem] = []
  let grid_flow_specs : Array[ChildSpec] = []
  let abs_specs : Array[ChildSpec] = []

  for item in child_items {
    let spec = read_child_spec(
      f,
      item,
      inner_w,
      inner_h,
      is_ltr,
      nested,
      nested_by_id,
      collapsed~,
      lists~,
      lists_by_id~,
    )
    if spec.style.display_none {
      if spec.list_row_idx < 0 {
        mark_subtree_hidden(f, item.id, sol.hidden)
      } else {
        sol.list_row_hidden.insert((spec.list_host_id, spec.list_row_idx))
      }
      continue
    }
    if spec.style.position_type == 2 {
      abs_specs.push(spec)
      continue
    }
    if is_grid {
      grid_flow_specs.push(spec)
      continue
    }
    let child_exact_w = if is_stack {
      spec.w_scale == 1
    } else {
      !is_row && spec.w_scale == 1
    }
    let child_exact_h = if is_stack {
      spec.h_scale == 1
    } else {
      is_row && spec.h_scale == 1
    }
    let (base_w, base_h) = resolve_child_base_size(
      f,
      spec,
      inner_w,
      inner_h,
      nested,
      nested_by_id,
      collapsed,
      media,
      sol,
      depth + 1,
      exact_w=child_exact_w,
      exact_h=child_exact_h,
      lists~,
      lists_by_id~,
      scroll~,
    )
    if is_stack {
      let auto_mar_start = spec.style.mar_l_units == 3
      let auto_mar_end = spec.style.mar_r_units == 3
      let (auto_l, auto_r) = if is_ltr {
        (auto_mar_start, auto_mar_end)
      } else {
        (auto_mar_end, auto_mar_start)
      }
      let auto_t = spec.style.mar_t_units == 3
      let auto_b = spec.style.mar_b_units == 3
      let fill_w = spec.w_scale == 1 && !auto_l && !auto_r
      let fill_h = spec.h_scale == 1 && !auto_t && !auto_b
      let cw = if fill_w {
        clamp_min_max(
          (inner_w - spec.mar_l - spec.mar_r).max(0.0),
          spec.style.min_w,
          spec.style.min_w_units,
          spec.style.max_w,
          spec.style.max_w_units,
          inner_w,
        )
      } else {
        base_w
      }
      let ch = if fill_h {
        clamp_min_max(
          (inner_h - spec.mar_t - spec.mar_b).max(0.0),
          spec.style.min_h,
          spec.style.min_h_units,
          spec.style.max_h,
          spec.style.max_h_units,
          inner_h,
        )
      } else {
        base_h
      }
      let logical_h = if spec.w_scale == 1 {
        0
      } else {
        stack_item_horiz(spec.style.justify_self, stack_horiz)
      }
      let phys_h = if is_ltr { logical_h } else { 2 - logical_h }
      let eff_vert = if spec.h_scale == 1 { 0 } else { stack_vert }
      let rel_inline = stack_rel_offset(
        spec.style.pos_l,
        spec.style.pos_l_units,
        spec.style.pos_r,
        spec.style.pos_r_units,
        inner_w,
      )
      let rel_x = if is_ltr { rel_inline } else { -rel_inline }
      let rel_y = stack_rel_offset(
        spec.style.pos_t,
        spec.style.pos_t_units,
        spec.style.pos_b,
        spec.style.pos_b_units,
        inner_h,
      )
      let cx = stack_axis_pos(
          content_x,
          inner_w,
          cw,
          spec.mar_l,
          spec.mar_r,
          auto_l,
          auto_r,
          phys_h,
        ) +
        rel_x
      let cy = stack_axis_pos(
          content_y,
          inner_h,
          ch,
          spec.mar_t,
          spec.mar_b,
          auto_t,
          auto_b,
          eff_vert,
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
        parent_origin_x=origin_dx,
        parent_origin_y=origin_dy,
        scroll~,
        anim~,
      )
      continue
    }
    flow_items.push(
      make_flex_item(spec, base_w, base_h, is_row, avail_main, avail_cross),
    )
  }

  if is_grid {
    solve_grid_container(
      f,
      id,
      style,
      box_w,
      bor_start + pad_start,
      content_y,
      inner_w,
      inner_h,
      gap_h,
      gap_v,
      is_ltr,
      grid_flow_specs,
      nested,
      nested_by_id,
      collapsed,
      media,
      sol,
      depth,
      lists~,
      lists_by_id~,
      parent_origin_x=origin_dx,
      parent_origin_y=origin_dy,
      scroll~,
      anim~,
    )
  }

  // Partition flow items into lines.
  let lines : Array[FlexLine] = []
  let can_wrap = style.flex_wrap == 1 || style.flex_wrap == 2
  if !flow_items.is_empty() {
    let mut cur : Array[FlexItem] = []
    let mut cur_main = 0.0
    for item in flow_items {
      let outer_main = item.main_size + item.main_mar_start + item.main_mar_end
      let add_gap = if cur.is_empty() { 0.0 } else { main_gap }
      if can_wrap &&
        !cur.is_empty() &&
        cur_main + add_gap + outer_main > avail_main + 0.0001 {
        lines.push({ items: cur, cross_size: 0.0, })
        cur = [item]
        cur_main = outer_main
      } else {
        cur.push(item)
        cur_main += add_gap + outer_main
      }
    }
    if !cur.is_empty() {
      lines.push({ items: cur, cross_size: 0.0, })
    }
  }

  // Resolve flex grow / shrink per line and compute line cross sizes.
  let single_line = lines.length() == 1
  for line in lines {
    distribute_flex_line(
      f,
      line.items,
      is_row,
      avail_main,
      main_gap,
      inner_w,
      inner_h,
      false,
      nested,
      nested_by_id,
      collapsed,
      media,
      sol,
      depth,
      lists~,
      lists_by_id~,
      scroll~,
    )
    let mut max_cross = 0.0
    let mut has_fill_cross = false
    for item in line.items {
      if item.fill_cross {
        has_fill_cross = true
      }
      let outer_cross = item.cross_size +
        item.cross_mar_start +
        item.cross_mar_end
      if outer_cross > max_cross {
        max_cross = outer_cross
      }
    }
    line.cross_size = if single_line && !can_wrap {
      avail_cross
    } else if single_line &&
      max_cross < avail_cross &&
      (cross_align != 0 || has_fill_cross) {
      avail_cross
    } else {
      max_cross
    }
  }

  // Compute total cross span of all lines for multi-line cross alignment.
  let mut total_lines_cross = cross_gap *
    (lines.length() - 1).to_double().max(0.0)
  for line in lines {
    total_lines_cross += line.cross_size
  }
  let eff_cross_align = if !is_row && !is_ltr {
    2 - cross_align
  } else {
    cross_align
  }
  let mut cross_cursor = match eff_cross_align {
    1 => (avail_cross - total_lines_cross) / 2.0
    2 => avail_cross - total_lines_cross
    _ => 0.0
  }
  let wrap_reverse = style.flex_wrap == 2
  for li_pos, line in lines {
    let n = line.items.length()
    let mut items_main_total = 0.0
    for item in line.items {
      items_main_total += item.main_size +
        item.main_mar_start +
        item.main_mar_end
    }
    let gap_total = main_gap * (n - 1).to_double().max(0.0)
    let free_main = avail_main - items_main_total - gap_total
    let (start_main, step_gap) = match main_dist {
      1 => (free_main / 2.0, main_gap)
      2 => (free_main, main_gap)
      3 =>
        if n > 1 && free_main > 0.0 {
          (0.0, main_gap + free_main / (n - 1).to_double())
        } else {
          (0.0, main_gap)
        }
      _ => (0.0, main_gap)
    }

    let mut main_cursor = if main_reversed {
      avail_main - start_main
    } else {
      start_main
    }

    for item in line.items {
      let item_cross = if item.fill_cross {
        (line.cross_size - item.cross_mar_start - item.cross_mar_end)
        .max(item.min_cross)
        .min(item.max_cross)
      } else {
        item.cross_size
      }
      // Why: Yoga's multi-line alignment pass (STEP 8) centers wrapping items
      // as `currentLead + (lineHeight - childCross) / 2` without adding
      // leading margin, unlike single-line NoWrap alignment (STEP 7).
      let cross_offset = if item.fill_cross {
        cross_cursor + item.cross_mar_start
      } else {
        match eff_cross_align {
          1 =>
            if can_wrap {
              cross_cursor + (line.cross_size - item_cross) / 2.0
            } else {
              cross_cursor +
              (
                line.cross_size -
                item_cross -
                item.cross_mar_start -
                item.cross_mar_end
              ) /
              2.0 +
              item.cross_mar_start
            }
          2 => cross_cursor + line.cross_size - item_cross - item.cross_mar_end
          _ => cross_cursor + item.cross_mar_start
        }
      }
      let main_pos = if main_reversed {
        main_cursor -= item.main_mar_end + item.main_size
        let p = main_cursor
        main_cursor -= item.main_mar_start + step_gap
        p
      } else {
        let p = main_cursor + item.main_mar_start
        main_cursor += item.main_mar_start +
          item.main_size +
          item.main_mar_end +
          step_gap
        p
      }
      // Why: Yoga handles YGWrapWrapReverse by mirroring each flow child's
      // final cross-axis coordinate across the container's outer cross box.
      let raw_cross_pos = (if is_row { content_y } else { content_x }) +
        cross_offset
      let cross_pos = if wrap_reverse {
        (if is_row { box_h } else { box_w }) - raw_cross_pos - item_cross
      } else {
        raw_cross_pos
      }
      let (cx, cy, cw, ch) = if is_row {
        (content_x + main_pos, cross_pos, item.main_size, item_cross)
      } else {
        (cross_pos, content_y + main_pos, item_cross, item.main_size)
      }
      place_layout_child(
        f,
        item.spec,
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
        parent_origin_x=origin_dx,
        parent_origin_y=origin_dy,
        scroll~,
        anim~,
      )
    }
    cross_cursor += line.cross_size
    if li_pos + 1 < lines.length() {
      cross_cursor += cross_gap
    }
  }

  // Place absolute children relative to container padding box.
  let pad_box_w = (box_w - bor_l - bor_r).max(0.0)
  let pad_box_h = (box_h - bor_t - bor_b).max(0.0)
  for spec in abs_specs {
    let (base_w, base_h) = resolve_child_base_size(
      f,
      spec,
      pad_box_w,
      pad_box_h,
      nested,
      nested_by_id,
      collapsed,
      media,
      sol,
      depth + 1,
      lists~,
      lists_by_id~,
      scroll~,
    )
    let pos_start = resolve_optional_unit(
      spec.style.pos_l,
      spec.style.pos_l_units,
      pad_box_w,
    )
    let pos_end = resolve_optional_unit(
      spec.style.pos_r,
      spec.style.pos_r_units,
      pad_box_w,
    )
    let (pos_l, pos_r) = if is_ltr {
      (pos_start, pos_end)
    } else {
      (pos_end, pos_start)
    }
    let pos_t = resolve_optional_unit(
      spec.style.pos_t,
      spec.style.pos_t_units,
      pad_box_h,
    )
    let pos_b = resolve_optional_unit(
      spec.style.pos_b,
      spec.style.pos_b_units,
      pad_box_h,
    )

    let cw = match (pos_l, pos_r) {
      (Some(l), Some(r)) if spec.w_units == 3 || spec.w_scale == 1 =>
        (pad_box_w - l - r - spec.mar_l - spec.mar_r).max(0.0)
      _ => base_w
    }
    let ch = match (pos_t, pos_b) {
      (Some(t), Some(b)) if spec.h_units == 3 || spec.h_scale == 1 =>
        (pad_box_h - t - b - spec.mar_t - spec.mar_b).max(0.0)
      _ => base_h
    }
    let cx = match (pos_l, pos_r) {
      (Some(l), _) => bor_l + l + spec.mar_l
      (None, Some(r)) => box_w - bor_r - r - cw - spec.mar_r
      (None, None) => content_x + spec.mar_l
    }
    let cy = match (pos_t, pos_b) {
      (Some(t), _) => bor_t + t + spec.mar_t
      (None, Some(b)) => box_h - bor_b - b - ch - spec.mar_b
      (None, None) => content_y + spec.mar_t
    }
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
      parent_origin_x=origin_dx,
      parent_origin_y=origin_dy,
      scroll~,
      anim~,
    )
  }
}

///|
fn place_layout_child(
  f : Frame,
  spec : ChildSpec,
  x : Double,
  y : Double,
  w : Double,
  h : Double,
  parent_is_ltr : Bool,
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
  if spec.list_row_idx >= 0 {
    let row_box = if anim is Some(_) &&
      spec.list_row_inst is Some(row_inst) &&
      row_inst.layout_anim.displayed_host_slot() is Some(disp) {
      disp
    } else {
      (x + parent_origin_x, y + parent_origin_y, w, h)
    }
    sol.list_row_boxes[(spec.list_host_id, spec.list_row_idx)] = row_box
    sol.list_row_ltr[(spec.list_host_id, spec.list_row_idx)] = parent_is_ltr
    if !sol.transforms.contains(spec.list_host_id) {
      sol.transforms[spec.list_host_id] = world_of(
        f,
        spec.list_host_id,
        sol.transforms,
      )
    }
    return
  }
  let id = spec.id
  // Layout resolves containers before their descendants. Keep the overrides in
  // artboard space, matching the transforms computed by the constraint solver.
  let parent = parent_world_of(f, id, sol.transforms)
  if spec.is_participant {
    let (dx, dy, dw, dh) = match anim {
      Some(st) => st.displayed_box(id).unwrap_or((x, y, w, h))
      None => (x, y, w, h)
    }
    place_participant(f, spec, dx, dy, dw, dh, parent, media, collapsed, sol)
    return
  }
  if spec.is_nested_layout {
    let (dx, dy, dw, dh) = if anim is Some(_) &&
      nested_by_id.get(id) is Some(nidx) &&
      nested[nidx].layout_anim.displayed_host_slot() is Some(disp) {
      disp
    } else {
      (x, y, w, h)
    }
    sol.boxes[id] = (dx, dy, dw, dh)
    sol.nested_sizes[id] = (dw, dh)
    // Compose translation slot on top of any local rotation/scale.
    let local_m = f.transform(id)
    sol.transforms[id] = parent.concat({
      ..local_m,
      x: local_m.x + dx + parent_origin_x,
      y: local_m.y + dy + parent_origin_y,
    })
  } else {
    let (dx, dy, dw, dh) = match anim {
      Some(st) => st.displayed_box(id).unwrap_or((x, y, w, h))
      None => (x, y, w, h)
    }
    sol.boxes[id] = (dx, dy, dw, dh)
    // LayoutComponent (409): position comes from the solved layout slot.
    // Compose rotation/scale when non-identity around the solved slot.
    let a = f.num(id, 15, 0.0)
    let sx = f.num(id, 16, 1.0)
    let sy = f.num(id, 17, 1.0)
    let cos_a = @math.cos(a)
    let sin_a = @math.sin(a)
    sol.transforms[id] = parent.concat({
      a: cos_a * sx,
      b: sin_a * sx,
      c: -sin_a * sy,
      d: cos_a * sy,
      x: dx + parent_origin_x,
      y: dy + parent_origin_y,
    })
    let disp_size : (Double, Double)? = if anim is Some(_) &&
      (dw != w || dh != h) {
      Some((dw, dh))
    } else {
      None
    }
    solve_container_layout(
      f,
      id,
      w,
      h,
      parent_is_ltr,
      nested,
      nested_by_id,
      collapsed,
      media,
      sol,
      depth,
      lists~,
      lists_by_id~,
      scroll~,
      disp_size~,
      anim~,
    )
  }
}

///|
/// Resolve the effective `(width, height)` of an artboard before solving its
/// layout. A standalone nested/list-row artboard without an external layout
/// size override hugs its own layout children when its root style requests hug.
fn resolve_artboard_own_size(
  f : Frame,
  is_root : Bool,
  size_override : (Double, Double)?,
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  collapsed : Array[Bool],
  media : Media,
  lists : Array[ComponentListState],
  lists_by_id : Map[Int32, Int32],
  parent_is_ltr : Bool,
) -> (Double, Double) {
  match size_override {
    Some(sz) => sz
    None => {
      let raw_w = f.num(0, 7, 0.0)
      let raw_h = f.num(0, 8, 0.0)
      if is_root || !has_layout_nodes(f.objects) {
        return (raw_w, raw_h)
      }
      let st = f.read_layout_style(0)
      let legacy_hug = st.w_scale == 0 &&
        st.h_scale == 0 &&
        st.intrinsically_sized
      let hug_w = st.w_scale == 2 || (legacy_hug && st.w_units == 3)
      let hug_h = st.h_scale == 2 || (legacy_hug && st.h_units == 3)
      if !hug_w && !hug_h {
        return (raw_w, raw_h)
      }
      let (hw, hh) = measure_container_hug(
        f,
        0,
        raw_w,
        raw_h,
        parent_is_ltr,
        nested,
        nested_by_id,
        collapsed,
        media,
        empty_layout_solution(),
        0,
        probing=true,
        lists~,
        lists_by_id~,
        force_hug_w=hug_w,
        force_hug_h=hug_h,
      )
      let eff_w = if hug_w {
        clamp_min_max(
          hw,
          st.min_w,
          st.min_w_units,
          st.max_w,
          st.max_w_units,
          raw_w,
        )
      } else {
        raw_w
      }
      let eff_h = if hug_h {
        clamp_min_max(
          hh,
          st.min_h,
          st.min_h_units,
          st.max_h,
          st.max_h_units,
          raw_h,
        )
      } else {
        raw_h
      }
      (eff_w, eff_h)
    }
  }
}

///|
/// Solve layout for an artboard frame. Returns an empty solution for
/// legacy artboards without LayoutComponent / NestedArtboardLayout / Leaf / Participant.
/// `scroll` maps a scrolling content LayoutComponent to the displacement of
/// its direct layout children, in viewport space. The content itself and its
/// solved boxes never move; only the children's transforms do, so hit testing
/// and drawing share the scrolled coordinates.
fn Frame::solve_layout(
  f : Frame,
  board_w : Double,
  board_h : Double,
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  collapsed~ : Array[Bool] = [],
  scroll~ : Array[ScrollState] = [],
  scroll_bars~ : Array[ScrollBarState] = [],
  media~ : Media = empty_media(),
  lists~ : Array[ComponentListState] = [],
  lists_by_id~ : Map[Int32, Int32] = Map([]),
  parent_is_ltr~ : Bool = true,
  anim~ : LayoutAnimState? = None,
  apply_scroll~ : Bool = true,
) -> LayoutSolution {
  if !has_layout_nodes(f.objects) {
    return empty_layout_solution()
  }
  let sol = empty_layout_solution()
  // Any display:none participant collapses its host subtree unconditionally.
  for pid in 1..<f.objects.length() {
    if f.objects[pid].kind == 1066 && f.num(pid, 596, 0.0).to_int() == 1 {
      let host = int_field(f.objects[pid], 5, 0)
      if host > 0 && host < f.objects.length() && f.participant_of(host) == pid {
        mark_subtree_hidden(f, host, sol.hidden)
      }
    }
  }
  sol.boxes[0] = (0.0, 0.0, board_w, board_h)
  let (solve_w, solve_h) = match anim {
    Some(st) =>
      match st.target_size {
        Some((tw, th)) => (tw, th)
        None => (board_w, board_h)
      }
    None => (board_w, board_h)
  }
  solve_container_layout(
    f,
    0,
    solve_w,
    solve_h,
    parent_is_ltr,
    nested,
    nested_by_id,
    collapsed,
    media,
    sol,
    0,
    lists~,
    lists_by_id~,
    scroll~,
    anim~,
  )
  if apply_scroll {
    apply_scroll_offsets(
      f,
      sol,
      collapsed,
      scroll,
      scroll_bars,
      lists~,
      lists_by_id~,
    )
  }
  sol
}

///|
/// Build rounded-rectangle contour for a LayoutComponent (409) box [0, 0, w, h].
fn layout_box_contour(
  f : Frame,
  id : Int32,
  w : Double,
  h : Double,
  matrix : Matrix,
) -> Contour {
  let style = f.read_layout_style(id)
  let is_ltr = style.direction != 2
  let (tl, tr, br, bl) = if style.link_corner_radius {
    let r = style.radius_tl.max(0.0)
    (r, r, r, r)
  } else if is_ltr {
    (
      style.radius_tl.max(0.0),
      style.radius_tr.max(0.0),
      style.radius_br.max(0.0),
      style.radius_bl.max(0.0),
    )
  } else {
    (
      style.radius_tr.max(0.0),
      style.radius_tl.max(0.0),
      style.radius_bl.max(0.0),
      style.radius_br.max(0.0),
    )
  }
  let verts = rounded([
    vertex(pt(0.0, 0.0), tl),
    vertex(pt(w, 0.0), tr),
    vertex(pt(w, h), br),
    vertex(pt(0.0, h), bl),
  ])
  contour(verts, true, matrix)
}

///|
/// Build Draw command for a LayoutComponent (409) background/stroke or its
/// ForegroundLayoutDrawable (513) child (`paint_source >= 0`).
/// Why: Matches `LayoutComponent::drawProxy` and `ForegroundLayoutDrawable::draw`:
/// direct paints on 409 share its own `clip` (196), while 513 inherits the
/// parent 409's outline, transform, opacity and blend mode without its own clip.
fn Frame::layout_draw_with(
  f : Frame,
  id : Int32,
  w : Double,
  h : Double,
  offset : Matrix,
  parent_alpha : Double,
  inherited_masks : Array[ClipPath],
  is_root : Bool,
  overrides : Map[Int32, Matrix],
  paint_source~ : Int32 = -1,
) -> Draw? {
  let (local_world, own_alpha) = f.world_with(id, identity(), overrides)
  let opacity = own_alpha * parent_alpha
  if opacity <= 0.0 {
    return None
  }
  let box_path = layout_box_contour(f, id, w, h, identity())
  let paths = [box_path]
  let paints : Array[Paint] = []
  let no_area = w <= 0.0 || h <= 0.0
  let source = if paint_source >= 0 { paint_source } else { id }
  for child in f.children[source] {
    match f.objects[child].kind {
      20 | 24 =>
        if f.paint(child, id, paths) is Some(paint) {
          if no_area && paint.width == 0.0 {
            continue
          }
          paints.push(paint)
        }
      _ => ()
    }
  }
  if paints.is_empty() {
    return None
  }
  let transform = offset.concat(local_world)
  let masks = f.ancestor_masks(source, offset, inherited_masks, overrides)
  if paint_source < 0 &&
    id != 0 &&
    f.objects[id].kind == 409 &&
    f.num(id, 196, 0.0) != 0.0 &&
    !no_area {
    masks.push({
      paths: [layout_box_contour(f, id, w, h, transform)],
      evenodd: false,
    })
  }
  let out_id = if is_root { source } else { -1 }
  Some({
    id: out_id,
    transform,
    opacity,
    paths,
    paints,
    masks,
    text: None,
    image: None,
  })
}

///|
/// Compute Rive `computeAlignment` matrix for NestedArtboardLeaf (451).
/// fit: 0=fill, 1=contain, 2=cover, 3=fitWidth, 4=fitHeight, 5=none, 6=scaleDown, 7=layout
fn compute_leaf_alignment(
  fit : Int32,
  align_x : Double,
  align_y : Double,
  frame_w : Double,
  frame_h : Double,
  content_w : Double,
  content_h : Double,
) -> Matrix {
  if content_w <= 0.0 || content_h <= 0.0 || frame_w <= 0.0 || frame_h <= 0.0 {
    return identity()
  }
  let sx_raw = frame_w / content_w
  let sy_raw = frame_h / content_h
  let (sx, sy) = match fit {
    0 => (sx_raw, sy_raw) // fill
    1 => {
      let s = sx_raw.min(sy_raw)
      (s, s)
    }
    2 => {
      let s = sx_raw.max(sy_raw)
      (s, s)
    }
    3 => (sx_raw, sx_raw) // fitWidth
    4 => (sy_raw, sy_raw) // fitHeight
    5 => (1.0, 1.0) // none
    6 => {
      let s = sx_raw.min(sy_raw).min(1.0)
      (s, s)
    }
    _ => (1.0, 1.0) // layout (artboard resized to frame)
  }
  let tx = (frame_w - content_w * sx) * (align_x + 1.0) * 0.5
  let ty = (frame_h - content_h * sy) * (align_y + 1.0) * 0.5
  { a: sx, b: 0.0, c: 0.0, d: sy, x: tx, y: ty, }
}

///|
fn Frame::layout_masks(
  f : Frame,
  id : Int32,
  offset : Matrix,
  inherited : Array[ClipPath],
  overrides : Map[Int32, Matrix],
  layout : LayoutSolution,
) -> Array[ClipPath] {
  if layout.boxes.is_empty() {
    return inherited
  }
  let masks = inherited.copy()
  let mut at = int_field(f.objects[id], 5, 0)
  while at > 0 {
    if f.objects[at].kind == 409 &&
      f.num(at, 196, 0.0) != 0.0 &&
      layout.boxes.get(at) is Some((_, _, bw, bh)) &&
      bw > 0 &&
      bh > 0 {
      let (m, _) = f.world_with(at, offset, overrides)
      masks.push({
        paths: [layout_box_contour(f, at, bw, bh, m)],
        evenodd: false,
      })
    }
    at = int_field(f.objects[at], 5, 0)
  }
  masks
}
