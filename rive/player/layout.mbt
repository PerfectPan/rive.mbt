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
#derive(Default)
priv struct LayoutSolution {
  /// Local slot (x, y, width, height) relative to parent content space.
  boxes : Map[Int32, (Double, Double, Double, Double)]
  /// Artboard transform overrides for layout-controlled components (409 / 452).
  /// Merged with IK overrides so world transforms are shared consistently.
  transforms : Map[Int32, Matrix]
  /// Artboard-space slot top-left origins for LayoutParticipant (1066) hosts,
  /// shifted alongside `transforms` by `shift_layout_subtree`.
  slot_origins : Map[Int32, Point]
  /// Why: a slice needs the image's own scale, before ancestor transforms.
  image_scales : Map[Int32, (Double, Double)]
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
  /// Layout-controlled sizes for parametric paths and NSlicedNode.
  path_sizes : Map[Int32, (Double, Double)]
  /// Per-frame memo for `measure_container_hug` keyed by
  /// `((id << 2) | exact_flags, avail_w, avail_h)` so wrapping or bounded
  /// containers re-measure accurately under changed constraints while repeated
  /// queries under identical constraints stay O(1).
  hug_memo : Map[(Int32, Int64, Int64), (Double, Double)]
  /// Embedded fonts read while measuring text, by file asset index, so one
  /// solve parses each font once.
  font_tables : Map[Int32, SfntFont?]
}

///|
#valtype
#derive(Default)
priv struct Length {
  value : Double
  units : Int32
}

///|
fn Length::resolve(self : Length, basis : Double) -> Double {
  self.optional(basis).unwrap_or(0.0)
}

///|
fn Length::optional(self : Length, basis : Double) -> Double? {
  match self.units {
    1 => Some(self.value)
    2 => Some(basis * self.value / 100.0)
    _ => None
  }
}

///|
fn Frame::style_length(
  self : Frame,
  id : Int32,
  value : Int32,
  units : Int32,
  fallback~ : Double = 0.0,
) -> Length {
  {
    value: self.num(id, value, 0),
    units: self.num(id, units, fallback).to_int(),
  }
}

///|
#valtype
#derive(Default)
priv struct Edges {
  start : Length
  end : Length
  top : Length
  bottom : Length
}

///|
/// Why: layout edge values and units use two separate blocks, each ordered
/// inline start, inline end, top, bottom.
fn Frame::style_edges(
  self : Frame,
  id : Int32,
  value : Int32,
  units : Int32,
) -> Edges {
  {
    start: self.style_length(id, value, units),
    end: self.style_length(id, value + 1, units + 1),
    top: self.style_length(id, value + 2, units + 2),
    bottom: self.style_length(id, value + 3, units + 3),
  }
}

///|
fn Edges::axis(self : Edges, horizontal : Bool) -> (Length, Length) {
  if horizontal {
    (self.start, self.end)
  } else {
    (self.top, self.bottom)
  }
}

///|
fn Edges::resolve(
  self : Edges,
  w : Double,
  h : Double,
  ltr : Bool,
) -> (Double, Double, Double, Double) {
  let start = self.start.resolve(w)
  let end = self.end.resolve(w)
  let (left, right) = if ltr { (start, end) } else { (end, start) }
  (left, right, self.top.resolve(h), self.bottom.resolve(h))
}

///|
#derive(Default)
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
  min_w : Length
  max_w : Length
  min_h : Length
  max_h : Length
  gap_h : Length
  gap_v : Length
  padding : Edges
  margin : Edges
  border : Edges
  position : Edges
  flex_basis : Length
  aspect_ratio : Double
  intrinsically_sized : Bool
  hug_unbounded : Bool
}

///|
let default_layout_style : LayoutStyle = {
  ..(Default::default() : LayoutStyle),
  position_type: 1,
  flex_direction: 2,
  justify_items: 7,
  justify_self: 6,
  w_units: 1,
  h_units: 1,
  flex_basis: { value: 0, units: 3, },
}

///|
fn LayoutStyle::is_ltr(self : LayoutStyle, parent_is_ltr : Bool) -> Bool {
  resolve_ltr(self.direction, parent_is_ltr)
}

///|
fn resolve_ltr(direction : Int32, parent_is_ltr : Bool) -> Bool {
  match direction {
    2 => false
    1 => true
    _ => parent_is_ltr
  }
}

///|
fn LayoutStyle::clamp(
  self : LayoutStyle,
  val : Double,
  horizontal : Bool,
  basis : Double,
) -> Double {
  let hi = if horizontal { self.max_w } else { self.max_h }
  let lo = if horizontal { self.min_w } else { self.min_h }
  let mut out = val
  if hi.optional(basis) is Some(limit) && limit >= 0 && out > limit {
    out = limit
  }
  if lo.optional(basis) is Some(limit) && limit > 0 && out < limit {
    out = limit
  }
  out.max(0)
}

///|
/// The resolved min of the style's inline or block axis, 0 when it has none.
fn LayoutStyle::min_length(
  self : LayoutStyle,
  horizontal : Bool,
  basis : Double,
) -> Double {
  let min = if horizontal { self.min_w } else { self.min_h }
  min.resolve(basis).max(0)
}

///|
/// The resolved max of the style's inline or block axis, `1.0e15` when it has
/// none or it is negative.
fn LayoutStyle::max_length(
  self : LayoutStyle,
  horizontal : Bool,
  basis : Double,
) -> Double {
  let max = if horizontal { self.max_w } else { self.max_h }
  match max.optional(basis) {
    Some(v) if v >= 0.0 => v
    _ => 1.0e15
  }
}

///|
/// Padding plus border on the style's inline or block axis.
fn LayoutStyle::inset(
  self : LayoutStyle,
  horizontal : Bool,
  basis : Double,
) -> Double {
  let (a, b) = self.padding.axis(horizontal)
  let (c, d) = self.border.axis(horizontal)
  a.resolve(basis) + b.resolve(basis) + c.resolve(basis) + d.resolve(basis)
}

///|
fn Frame::layout_size(
  self : Frame,
  id : Int32,
  layout : LayoutSolution,
) -> (Double, Double) {
  match layout.boxes.get(id) {
    Some((_, _, w, h)) => (w, h)
    None => (self.num(id, 7, 0), self.num(id, 8, 0))
  }
}

///|
fn Frame::style_id_of(f : Frame, id : Int32) -> Int32 {
  f.index.styles[id]
}

///|
/// Small queries during scrolling and interpolation only need one field.
fn Frame::layout_field(f : Frame, id : Int32, key : Int32) -> Int32 {
  let sid = f.style_id_of(id)
  if sid >= 0 {
    f.num(sid, key, 0).to_int()
  } else {
    0
  }
}

///|
fn Frame::read_layout_style(f : Frame, id : Int32) -> LayoutStyle {
  let sid = f.style_id_of(id)
  if sid < 0 {
    return default_layout_style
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
    min_w: f.style_length(sid, 502, 627),
    max_w: f.style_length(sid, 500, 629),
    min_h: f.style_length(sid, 503, 628),
    max_h: f.style_length(sid, 501, 630),
    gap_h: f.style_length(sid, 498, 625),
    gap_v: f.style_length(sid, 499, 626),
    padding: f.style_edges(sid, 512, 617),
    margin: f.style_edges(sid, 508, 613),
    border: f.style_edges(sid, 504, 609),
    position: f.style_edges(sid, 516, 621),
    flex_basis: f.style_length(sid, 523, 705, fallback=3),
    aspect_ratio: f.num(sid, 524, 0.0),
    intrinsically_sized: f.num(sid, 606, 0.0) != 0.0,
    hug_unbounded: f.num(sid, 451, 0.0) != 0.0,
  }
}

///|
fn is_layout_provider_kind(kind : Int32) -> Bool {
  kind == 409 || kind == 452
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
      let coll_u = uint_field(obj, 1061, 0U)
      let t_type_u = uint_field(obj, 1062, 0U)
      let max_type_u = uint_field(obj, 1064, 0U)
      let val_bad = has_non_finite_prop(obj, 1063)
      let max_val_bad = has_non_finite_prop(obj, 1065)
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
      let cspan_bad = uint_prop_exceeds(
        obj,
        1049,
        MAX_GRID_SPAN.reinterpret_as_uint(),
      )
      let rspan_bad = uint_prop_exceeds(
        obj,
        1050,
        MAX_GRID_SPAN.reinterpret_as_uint(),
      )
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
  row : (Int32, ComponentListRow)?
}

///|
/// Collect layout child entries under `container_id`, descending through
/// transparent `Node (2)` and active `Solo (147)` wrappers while expanding
/// mounted `ArtboardComponentList (559)` rows in place when the list joins
/// this layout.
fn Scene::layout_items(
  self : Scene,
  container_id : Int32,
  collapsed : Array[Bool],
) -> Array[LayoutChildItem] {
  let f = self.frame
  let out : Array[LayoutChildItem] = []
  fn collect(id : Int32, depth : Int32) -> Unit {
    guard depth <= MAX_PARTICIPANT_DESCEND_DEPTH else { return }
    for child in f.children[id] {
      if is_collapsed(collapsed, child) {
        continue
      }
      let kind = f.objects[child].kind
      if is_layout_provider_kind(kind) || f.participant_of(child) >= 0 {
        out.push({ id: child, row: None, })
      } else if kind == 559 && list_joins_layout(f, child, depth > 0) {
        guard self.lists_by_id.get(child) is Some(index) else { continue }
        for i, slot in self.lists[index].rows {
          if slot is Some(row) {
            out.push({ id: child, row: Some((i, row)), })
          }
        }
      } else if kind is (2 | 147) {
        collect(child, depth + 1)
      }
    }
  }
  collect(container_id, 0)
  out
}

///|
/// One artboard frame's layout solve: the frame, what it reads for it and the
/// solution it writes. A nested artboard measured on its own gets one of its
/// own, with a fresh solution.
priv struct LayoutContext {
  scene : Scene
  /// Only this pose during this solve. Child boards have separate contexts
  /// even when their component numbers coincide with the host's.
  styles : Map[Int32, LayoutStyle]
  collapsed : Array[Bool]
  media : Media
  /// A standalone hug probe runs before the scroll windows are available.
  measure_scroll : Bool
  sol : LayoutSolution
  /// The running layout animation, whose displayed boxes the solve places.
  anim : LayoutAnimState?
}

///|
fn Scene::measure_context(
  self : Scene,
  collapsed : Array[Bool],
  sol~ : LayoutSolution = Default::default(),
  media? : Media,
  measure_scroll~ : Bool = false,
  anim~ : LayoutAnimState? = None,
) -> LayoutContext {
  {
    scene: self,
    styles: Map([]),
    collapsed,
    media: media.unwrap_or(self.media),
    measure_scroll,
    sol,
    anim,
  }
}

///|
fn NestedInstance::measure_context(self : NestedInstance) -> LayoutContext {
  self.scene.measure_context(
    self.scene.frame.compute_collapsed(),
    measure_scroll=true,
  )
}

///|
fn LayoutContext::style(self : LayoutContext, id : Int32) -> LayoutStyle {
  self.styles.get_or_init(id, () => self.scene.frame.read_layout_style(id))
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
fn LayoutStyle::offset(
  self : LayoutStyle,
  horizontal : Bool,
  start : Bool,
  basis : Double,
) -> Double? {
  let (a, b) = self.position.axis(horizontal)
  if start {
    a.optional(basis)
  } else {
    b.optional(basis)
  }
}

///|
fn LayoutStyle::rel_offset(
  self : LayoutStyle,
  horizontal : Bool,
  basis : Double,
) -> Double {
  match
    (
      self.offset(horizontal, true, basis),
      self.offset(horizontal, false, basis),
    ) {
    (Some(s), _) => s
    (None, Some(e)) => -e
    (None, None) => 0.0
  }
}

///|
/// Stack uses physical edges. Grid places a cell in inline coordinates
/// and mirrors its final position for RTL, including the relative offset.
fn ChildSpec::align_in(
  self : ChildSpec,
  cell : LayoutRect,
  base : (Double, Double),
  align : (Int32, Int32),
  ltr : Bool,
  grid_width? : Double,
) -> (Double, Double, Double, Double) {
  let style = self.style
  let mirror = !ltr && grid_width is Some(_)
  let (left, right) = if mirror {
    (self.mar_r, self.mar_l)
  } else {
    (self.mar_l, self.mar_r)
  }
  let start = style.margin.start.units == 3
  let end = style.margin.end.units == 3
  let (auto_l, auto_r) = if ltr || mirror { (start, end) } else { (end, start) }
  let auto_t = style.margin.top.units == 3
  let auto_b = style.margin.bottom.units == 3
  let w = if self.w_scale == 1 && !auto_l && !auto_r {
    style.clamp((cell.w - left - right).max(0), true, cell.w)
  } else {
    base.0
  }
  let h = if self.h_scale == 1 && !auto_t && !auto_b {
    style.clamp((cell.h - self.mar_t - self.mar_b).max(0), false, cell.h)
  } else {
    base.1
  }
  let inline = if self.w_scale == 1 { 0 } else { align.0 }
  let horizontal = if ltr || mirror { inline } else { 2 - inline }
  let vertical = if self.h_scale == 1 { 0 } else { align.1 }
  let x = stack_axis_pos(
    cell.x,
    cell.w,
    w,
    left,
    right,
    auto_l,
    auto_r,
    horizontal,
  )
  let shift = style.rel_offset(true, cell.w)
  let cx = match grid_width {
    Some(width) if !ltr => width - x - w - shift
    _ => x + (if ltr { shift } else { -shift })
  }
  let cy = stack_axis_pos(
      cell.y,
      cell.h,
      h,
      self.mar_t,
      self.mar_b,
      auto_t,
      auto_b,
      vertical,
    ) +
    style.rel_offset(false, cell.h)
  (cx, cy, w, h)
}

///|
fn ChildSpec::margin_sum(self : ChildSpec, horizontal : Bool) -> Double {
  if horizontal {
    self.mar_l + self.mar_r
  } else {
    self.mar_t + self.mar_b
  }
}

///|
fn ChildSpec::legacy_hug(self : ChildSpec) -> Bool {
  !self.is_nested_layout &&
  self.w_scale == 0 &&
  self.h_scale == 0 &&
  self.style.intrinsically_sized
}

///|
priv struct ChildSpec {
  id : Int32
  row : (Int32, ComponentListRow)?
  style : LayoutStyle
  is_nested_layout : Bool
  is_participant : Bool
  width : Length
  height : Length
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
/// Why: 452 defaults to fixed points. The upstream height override checks
/// the width scale for hug, leaving the base height in place otherwise.
fn Frame::nested_dimensions(
  self : Frame,
  id : Int32,
  style : LayoutStyle,
  width : Double,
  height : Double,
) -> (Double, Double, Int32, Int32, Int32, Int32) {
  let w = self.num(id, 663, -1)
  let h = self.num(id, 664, -1)
  let scale = self.num(id, 667, 0).to_int()
  let (ws, wu) = match scale {
    0 => (0, self.num(id, 665, 1).to_int())
    1 | 2 => (scale, 3)
    _ => (style.w_scale, style.w_units)
  }
  let (hs, hu) = match self.num(id, 668, 0).to_int() {
    0 => (0, self.num(id, 666, 1).to_int())
    1 => (1, 3)
    _ if scale == 2 => (2, 3)
    _ => (style.h_scale, style.h_units)
  }
  (
    if w >= 0 {
      w
    } else {
      width
    },
    if h >= 0 {
      h
    } else {
      height
    },
    wu,
    hu,
    ws,
    hs,
  )
}

///|
fn LayoutContext::read_child_spec(
  self : LayoutContext,
  item : LayoutChildItem,
  parent_w : Double,
  parent_h : Double,
  parent_is_ltr : Bool,
) -> ChildSpec {
  let frame = self.scene.frame
  let { id, row, } = item
  if row is None {
    let pid = frame.participant_of(id)
    if pid >= 0 {
      return read_participant_spec(frame, id, pid, parent_is_ltr)
    }
  }
  let hosted = frame.objects[id].kind == 452
  let source = match row {
    Some((_, r)) => Some((r.inst.scene.frame, 0))
    None if hosted =>
      self.scene.nested_by_id
      .get(id)
      .map(i => (self.scene.nested[i].scene.frame, 0))
    None => Some((frame, id))
  }
  let (style, raw_w, raw_h, frac_w, frac_h) = match source {
    Some((frame, slot)) =>
      (
        if !hosted && row is None {
          self.style(slot)
        } else {
          frame.read_layout_style(slot)
        },
        frame.num(slot, 7, 0),
        frame.num(slot, 8, 0),
        frame.num(slot, 706, 1).max(0),
        frame.num(slot, 707, 1).max(0),
      )
    None => (default_layout_style, 0.0, 0.0, 1.0, 1.0)
  }
  let (w_val, h_val, w_units, h_units, w_scale, h_scale) = if hosted {
    frame.nested_dimensions(id, style, raw_w, raw_h)
  } else if row is Some((_, r)) &&
    self.scene.lists_by_id.get(id) is Some(index) &&
    find_matching_list_override(
      frame,
      self.scene.lists[index].spec,
      r.board_id,
      self.collapsed,
    )
    is ov &&
    ov >= 0 {
    resolve_list_row_override_sizing(frame, ov, r.inst, style)
  } else {
    (
      raw_w.max(0),
      raw_h.max(0),
      style.w_units,
      style.h_units,
      style.w_scale,
      style.h_scale,
    )
  }
  let (mar_l, mar_r, mar_t, mar_b) = style.margin.resolve(
    parent_w, parent_h, parent_is_ltr,
  )
  {
    id,
    row,
    style,
    is_nested_layout: hosted || row is Some(_),
    is_participant: false,
    width: { value: w_val, units: w_units, },
    height: { value: h_val, units: h_units, },
    w_scale,
    h_scale,
    frac_w,
    frac_h,
    mar_l,
    mar_r,
    mar_t,
    mar_b,
    is_ltr: style.is_ltr(parent_is_ltr),
  }
}

///|
fn ChildSpec::fallback(
  spec : ChildSpec,
  resolved : Double?,
  horizontal : Bool,
) -> Double {
  if resolved is Some(value) {
    return value
  }
  let (raw, scale) = if horizontal {
    (spec.width, spec.w_scale)
  } else {
    (spec.height, spec.h_scale)
  }
  if spec.is_nested_layout && scale != 0 {
    0.0
  } else {
    raw.value
  }
}

///|
fn ChildSpec::length(self : ChildSpec, horizontal : Bool) -> Length {
  let (raw, scale) = if horizontal {
    (self.width, self.w_scale)
  } else {
    (self.height, self.h_scale)
  }
  if self.style.position_type == 2 && scale != 2 {
    return raw
  }
  if scale != 0 {
    return { ..raw, units: 3, }
  }
  if raw.units is (1 | 2) {
    return raw
  }
  { ..raw, units: if self.legacy_hug() { 3 } else { 1 }, }
}

///|
fn LayoutContext::measure_leaf_intrinsic(
  self : LayoutContext,
  id : Int32,
  fonts~ : Map[Int32, SfntFont?] = Map([]),
  avail_w~ : Double = -1.0,
  avail_h~ : Double = -1.0,
) -> (Double, Double) {
  let frame = self.scene.frame
  let mut max_w = 0.0
  let mut max_h = 0.0
  for child in frame.children[id] {
    let (tw, th) = match frame.objects[child].kind {
      134 =>
        estimate_text_intrinsic(
          frame,
          child,
          media=self.media,
          fonts~,
          avail_w~,
          avail_h~,
        )
      569 => estimate_text_input_intrinsic(frame, child)
      3 => {
        let mut w = 0.0
        let mut h = 0.0
        for sub in frame.children[child] {
          let sk = frame.objects[sub].kind
          if is_parametric_path(sk) {
            let sw = frame.num(sub, 20, 0.0).max(0.0)
            let sh = frame.num(sub, 21, 0.0).max(0.0)
            if sw > w {
              w = sw
            }
            if sh > h {
              h = sh
            }
          }
        }
        (w, h)
      }
      _ => continue
    }
    if tw > max_w {
      max_w = tw
    }
    if th > max_h {
      max_h = th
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
    spec.style.flex_basis.optional(avail_main)
  } else {
    None
  }
  // Why: LayoutComponent::applyBaseStyle keeps flexBasis=Auto (default 3) for
  // fill items (both 409 and hosted 452 artboards) so containers with
  // children start from their content basis, whereas
  // LayoutParticipant::applyBaseStyle forces flexBasis=0pt.
  let raw_main = match basis_opt {
    Some(b) => b.max(0)
    None if fill_main &&
      (spec.is_participant || spec.style.flex_basis.units != 3) => 0.0
    None => if is_row { base_w } else { base_h }
  }
  let min_main = spec.style.min_length(is_row, avail_main)
  let max_main = spec.style.max_length(is_row, avail_main)
  (raw_main.max(min_main).min(max_main), min_main, max_main)
}

///|
fn ChildSpec::flex_fraction(spec : ChildSpec, is_row : Bool) -> Double {
  if is_row {
    if spec.w_scale == 1 {
      spec.frac_w
    } else {
      0.0
    }
  } else if spec.h_scale == 1 {
    spec.frac_h
  } else {
    0.0
  }
}

///|
/// Both measurement and placement distribute a line in main/cross coordinates.
#valtype
priv struct FlexSpace {
  is_row : Bool
  avail_main : Double
  avail_cross : Double
  main_gap : Double
  exact_cross : Bool
}

///|
/// Cap nested multi-flex cross-axis re-measurement along a single call chain so
/// deep alternating flex trees cannot branch exponentially while independent
/// sibling branches stay unconstrained.
const MAX_FLEX_REMEASURE_DEPTH : Int32 = 4

///|
fn FlexSpace::item(
  self : FlexSpace,
  spec : ChildSpec,
  base : (Double, Double),
) -> FlexItem {
  let { is_row, avail_main, avail_cross, .. } = self
  let (base_w, base_h) = base
  let cross_scale = if is_row { spec.h_scale } else { spec.w_scale }
  let fill_cross = cross_scale == 1
  let (main_size, min_main, max_main) = resolve_flex_item_main_size(
    spec, base_w, base_h, is_row, avail_main,
  )
  let raw_cross = if is_row { base_h } else { base_w }
  let min_cross = spec.style.min_length(!is_row, avail_cross)
  let max_cross = spec.style.max_length(!is_row, avail_cross)
  let cross_size = raw_cross.max(min_cross).min(max_cross)
  let cross_auto = !spec.is_participant &&
    !fill_cross &&
    spec.length(!is_row).units == 3 &&
    (spec.row is None || cross_scale == 2)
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
    fraction: spec.flex_fraction(is_row),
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
fn LayoutContext::distribute_flex_line(
  self : LayoutContext,
  items : Array[FlexItem],
  space : FlexSpace,
  depth : Int32,
  remeasure_depth~ : Int32 = 0,
) -> Unit {
  let { avail_main, main_gap, .. } = space
  let n = items.length()
  let mut used_main = main_gap * (n - 1).to_double().max(0.0)
  let mut total_grow = 0.0
  let mut total_scaled_shrink = 0.0
  for item in items {
    used_main += item.outer_main()
    total_grow += item.fraction
    total_scaled_shrink += item.fraction * item.main_size
  }
  let free_main = avail_main - used_main
  let growing = free_main > 0.0 && total_grow > 0.0
  let shrinking = free_main < 0.0 && total_scaled_shrink > 0.0
  if !growing && !shrinking {
    return
  }
  let total_weight = if growing { total_grow } else { total_scaled_shrink }
  for item in items {
    let weight = if growing {
      item.fraction
    } else {
      item.fraction * item.main_size
    }
    if weight > 0.0 {
      let prev_main = item.main_size
      let next = item.main_size + free_main * (weight / total_weight)
      item.main_size = next.min(item.max_main).max(item.min_main).max(0.0)
      if item.cross_auto &&
        (item.main_size - prev_main).abs() > 0.0001 &&
        remeasure_depth < MAX_FLEX_REMEASURE_DEPTH {
        let next_cross = self.measure_flex_cross(
          item,
          space,
          depth,
          remeasure_depth + 1,
        )
        item.cross_size = next_cross.max(item.min_cross).min(item.max_cross)
      }
    }
  }
}

///|
/// Measure a Flex child's cross-axis size given a resolved exact main-axis size.
fn LayoutContext::measure_flex_cross(
  self : LayoutContext,
  item : FlexItem,
  space : FlexSpace,
  depth : Int32,
  remeasure_depth : Int32,
) -> Double {
  let { spec, main_size: alloc_main, .. } = item
  let { is_row, avail_cross: cross_parent, exact_cross, .. } = space
  if spec.is_participant {
    let (w, h) = if is_row {
      (alloc_main, cross_parent)
    } else {
      (cross_parent, alloc_main)
    }
    let (pw, ph) = self.resolve_participant_base_size(spec, w, h, false)
    return if is_row { ph } else { pw }
  }
  let horizontal = !is_row
  let length = spec.length(horizontal)
  let cross_scale = if is_row { spec.h_scale } else { spec.w_scale }
  let mut cross_opt = length.optional(cross_parent)
  if cross_opt is None && (spec.row is None || cross_scale == 2) {
    let meas_cross = spec.style.clamp(
      (cross_parent - spec.margin_sum(horizontal)).max(0.0),
      horizontal,
      cross_parent,
    )
    let (meas_w, meas_h, ew, eh) = if is_row {
      (alloc_main, meas_cross, true, exact_cross && cross_scale == 1)
    } else {
      (meas_cross, alloc_main, exact_cross && cross_scale == 1, true)
    }
    if self.measure_spec_content(
        spec,
        meas_w,
        meas_h,
        depth,
        exact_w=ew,
        exact_h=eh,
        remeasure_depth~,
      )
      is Some((hw, hh)) {
      cross_opt = Some(if is_row { hh } else { hw })
    }
  }
  let mut cross = spec.fallback(cross_opt, horizontal)
  if spec.style.aspect_ratio > 0.0 && cross == 0.0 && alloc_main > 0.0 {
    cross = if is_row {
      alloc_main / spec.style.aspect_ratio
    } else {
      alloc_main * spec.style.aspect_ratio
    }
  }
  spec.style.clamp(cross, horizontal, cross_parent)
}

///|
/// Measure a non-wrapping Flex container with a definite main axis when it
/// contains flexible children alongside siblings. Returns `None` if no flexible
/// child is present so the caller can use its regular single-pass loop.
fn LayoutContext::measure_exact_main_flex(
  self : LayoutContext,
  child_items : Array[LayoutChildItem],
  space : FlexSpace,
  is_ltr : Bool,
  pad_h : Double,
  pad_v : Double,
  depth : Int32,
  remeasure_depth : Int32,
) -> (Double, Double)? {
  let { is_row, avail_main, avail_cross, main_gap, exact_cross, } = space
  let (inner_w, inner_h) = if is_row {
    (avail_main, avail_cross)
  } else {
    (avail_cross, avail_main)
  }
  let flow_specs : Array[ChildSpec] = []
  let mut flex_count = 0
  let mut single_flex_idx = -1
  for item in child_items {
    let spec = self.read_child_spec(item, inner_w, inner_h, is_ltr)
    if spec.style.display_none || spec.style.position_type == 2 {
      continue
    }
    if spec.flex_fraction(is_row) > 0.0 {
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
      items.push(space.item(spec, (0.0, 0.0)))
      continue
    }
    let base = self.resolve_child_base_size(
      spec,
      inner_w,
      inner_h,
      depth + 1,
      exact_w=!is_row && exact_cross && spec.w_scale == 1,
      exact_h=is_row && exact_cross && spec.h_scale == 1,
      remeasure_depth~,
    )
    let item = space.item(spec, base)
    fixed_main += item.outer_main()
    items.push(item)
  }
  if flex_count == 1 {
    let flex_item = items[single_flex_idx]
    let flex_mar = flex_item.main_mar_start + flex_item.main_mar_end
    flex_item.main_size = (avail_main - fixed_main - gaps - flex_mar)
      .min(flex_item.max_main)
      .max(flex_item.min_main)
      .max(0.0)
    let flex_cross = self.measure_flex_cross(
      flex_item, space, depth, remeasure_depth,
    )
    flex_item.cross_size = flex_cross
      .max(flex_item.min_cross)
      .min(flex_item.max_cross)
  } else {
    self.distribute_flex_line(items, space, depth, remeasure_depth~)
  }
  let mut measured_main = gaps
  let mut max_cross = 0.0
  for item in items {
    measured_main += item.outer_main()
    let outer_cross = item.outer_cross()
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
fn LayoutContext::measure_container_hug(
  self : LayoutContext,
  id : Int32,
  avail_w : Double,
  avail_h : Double,
  parent_is_ltr : Bool,
  depth : Int32,
  probing~ : Bool = false,
  exact_w~ : Bool = false,
  exact_h~ : Bool = false,
  remeasure_depth~ : Int32 = 0,
  force_hug_w~ : Bool = false,
  force_hug_h~ : Bool = false,
) -> (Double, Double) {
  let exact_flags = (if exact_w { 1 } else { 0 }) |
    (if exact_h { 2 } else { 0 })
  let memo_key = (
    (id << 2) | exact_flags,
    hug_size_key(avail_w),
    hug_size_key(avail_h),
  )
  let memo = !probing && !force_hug_w && !force_hug_h
  if memo && self.sol.hug_memo.get(memo_key) is Some(cached) {
    return cached
  }
  if depth > 48 {
    return (0.0, 0.0)
  }
  let style = self.style(id)
  if style.display_none {
    if memo {
      self.sol.hug_memo[memo_key] = (0.0, 0.0)
    }
    return (0.0, 0.0)
  }
  let is_ltr = style.is_ltr(parent_is_ltr)
  let pad_h = style.inset(true, avail_w)
  let pad_v = style.inset(false, avail_h)
  if self.measure_scroll &&
    !self.scene.scrolls.is_empty() &&
    self.virtual_scroll_hug_size(id, pad_h, pad_v, avail_w, avail_h)
    is Some(vsz) {
    if memo {
      self.sol.hug_memo[memo_key] = vsz
    }
    return vsz
  }
  let inner_w = (avail_w - pad_h).max(0.0)
  let inner_h = (avail_h - pad_v).max(0.0)
  let child_items = self.scene.layout_items(id, self.collapsed)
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
      // Why: a fitFontSize text fits the space this hug is bounded by. An
      // unbounded hug or a probe offers none, so there the text keeps its
      // authored size, as upstream's undefined measure mode does.
      let bounded = !(style.hug_unbounded || probing)
      self.measure_leaf_intrinsic(
        id,
        fonts=self.sol.font_tables,
        avail_w=if bounded { inner_w } else { -1.0 },
        avail_h=if bounded { inner_h } else { -1.0 },
      )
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
    if memo {
      self.sol.hug_memo[memo_key] = res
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
  let (exact_main, exact_cross) = if is_row {
    (exact_w, exact_h)
  } else {
    (exact_h, exact_w)
  }
  let gap_h = style.gap_h.resolve(avail_w)
  let gap_v = style.gap_v.resolve(avail_h)
  let main_gap = if is_row { gap_h } else { gap_v }
  let cross_gap = if is_row { gap_v } else { gap_h }
  let avail_main = if is_row { inner_w } else { inner_h }
  let avail_cross = if is_row { inner_h } else { inner_w }
  let space : FlexSpace = {
    is_row,
    avail_main,
    avail_cross,
    main_gap,
    exact_cross,
  }

  if !is_stack &&
    style.layout_type != 1 &&
    !can_wrap &&
    !probing &&
    exact_main &&
    self.measure_exact_main_flex(
      child_items, space, is_ltr, pad_h, pad_v, depth, remeasure_depth,
    )
    is Some(res) {
    if remeasure_depth < MAX_FLEX_REMEASURE_DEPTH {
      self.sol.hug_memo[memo_key] = res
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
  fn finish_line() -> Unit {
    if line_count > 0 {
      total_cross += cross_gap
    }
    total_cross += cur_cross
    if cur_main > max_line_main {
      max_line_main = cur_main
    }
    line_count += 1
  }
  for item in child_items {
    let spec = self.read_child_spec(item, inner_w, inner_h, is_ltr)
    if spec.style.display_none || spec.style.position_type == 2 {
      continue
    }
    let child_ew = (is_stack || !is_row) && exact_w && spec.w_scale == 1
    let child_eh = (is_stack || is_row) && exact_h && spec.h_scale == 1
    let (cw, ch) = self.resolve_child_base_size(
      spec,
      inner_w,
      inner_h,
      depth + 1,
      probing~,
      exact_w=child_ew,
      exact_h=child_eh,
      remeasure_depth~,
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
      let outer_main = item_main + spec.margin_sum(is_row)
      let outer_cross = (if is_row { ch } else { cw }) +
        spec.margin_sum(!is_row)
      if count > 0 {
        unwrapped_main += main_gap
      }
      unwrapped_main += outer_main
      let add_gap = if line_items == 0 { 0.0 } else { main_gap }
      if can_wrap &&
        line_items > 0 &&
        cur_main + add_gap + outer_main > avail_main + 0.0001 {
        finish_line()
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
    finish_line()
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
  if memo && remeasure_depth < MAX_FLEX_REMEASURE_DEPTH {
    self.sol.hug_memo[memo_key] = res
  }
  res
}

///|
fn LayoutContext::measure_spec_content(
  self : LayoutContext,
  spec : ChildSpec,
  meas_w : Double,
  meas_h : Double,
  depth : Int32,
  probing~ : Bool = false,
  exact_w~ : Bool = false,
  exact_h~ : Bool = false,
  remeasure_depth~ : Int32 = 0,
) -> (Double, Double)? {
  let (ctx, id) = match spec.row {
    Some((_, row)) => (row.inst.measure_context(), 0)
    None if spec.is_nested_layout => {
      guard self.scene.nested_by_id.get(spec.id) is Some(index) else {
        return None
      }
      (self.scene.nested[index].measure_context(), 0)
    }
    None => (self, spec.id)
  }
  let row = spec.row is Some(_)
  Some(
    ctx.measure_container_hug(
      id,
      meas_w,
      meas_h,
      spec.is_ltr,
      depth + 1,
      probing~,
      exact_w~,
      exact_h~,
      remeasure_depth~,
      force_hug_w=row && spec.w_scale == 2,
      force_hug_h=row && spec.h_scale == 2,
    ),
  )
}

///|
fn LayoutContext::resolve_child_base_size(
  self : LayoutContext,
  spec : ChildSpec,
  parent_inner_w : Double,
  parent_inner_h : Double,
  depth : Int32,
  probing~ : Bool = false,
  exact_w~ : Bool = false,
  exact_h~ : Bool = false,
  remeasure_depth~ : Int32 = 0,
) -> (Double, Double) {
  if spec.is_participant {
    return self.resolve_participant_base_size(
      spec, parent_inner_w, parent_inner_h, probing,
    )
  }
  let mut w_opt = spec.length(true).optional(parent_inner_w)
  let mut h_opt = spec.length(false).optional(parent_inner_h)
  let needs_measure = (w_opt is None || h_opt is None) &&
    (spec.row is None || spec.w_scale == 2 || spec.h_scale == 2)
  if needs_measure {
    let raw_meas_w = match w_opt {
      Some(v) => v
      None => (parent_inner_w - spec.mar_l - spec.mar_r).max(0.0)
    }
    let raw_meas_h = match h_opt {
      Some(v) => v
      None => (parent_inner_h - spec.mar_t - spec.mar_b).max(0.0)
    }
    let meas_w = spec.style.clamp(raw_meas_w, true, parent_inner_w)
    let meas_h = spec.style.clamp(raw_meas_h, false, parent_inner_h)
    if self.measure_spec_content(
        spec,
        meas_w,
        meas_h,
        depth,
        probing~,
        exact_w=w_opt is Some(_) || exact_w,
        exact_h=h_opt is Some(_) || exact_h,
        remeasure_depth~,
      )
      is Some((hw, hh)) {
      if w_opt is None && (spec.row is None || spec.w_scale == 2) {
        w_opt = Some(hw)
      }
      if h_opt is None && (spec.row is None || spec.h_scale == 2) {
        h_opt = Some(hh)
      }
    }
  }
  let mut w = spec.fallback(w_opt, true)
  let mut h = spec.fallback(h_opt, false)
  if spec.style.aspect_ratio > 0.0 {
    if w > 0.0 && h == 0.0 {
      h = w / spec.style.aspect_ratio
    } else if h > 0.0 && w == 0.0 {
      w = h * spec.style.aspect_ratio
    }
  }
  w = spec.style.clamp(w, true, parent_inner_w)
  h = spec.style.clamp(h, false, parent_inner_h)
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
  fraction : Double
  fill_cross : Bool
  cross_auto : Bool
  min_main : Double
  max_main : Double
  min_cross : Double
  max_cross : Double
}

///|
fn FlexItem::outer_main(self : FlexItem) -> Double {
  self.main_size + self.main_mar_start + self.main_mar_end
}

///|
fn FlexItem::outer_cross(self : FlexItem) -> Double {
  self.cross_size + self.cross_mar_start + self.cross_mar_end
}

///|
priv struct FlexLine {
  items : Array[FlexItem]
  mut cross_size : Double
}

///|
fn LayoutContext::solve_container_layout(
  self : LayoutContext,
  id : Int32,
  box_w : Double,
  box_h : Double,
  parent_is_ltr : Bool,
  depth : Int32,
  disp_size~ : (Double, Double)? = None,
) -> Unit {
  let frame = self.scene.frame
  if depth > 48 {
    return
  }
  let style = self.style(id)
  let is_ltr = style.is_ltr(parent_is_ltr)
  let (pad_l, pad_r, pad_t, pad_b) = style.padding.resolve(box_w, box_h, is_ltr)
  let (bor_l, bor_r, bor_t, bor_b) = style.border.resolve(box_w, box_h, is_ltr)
  let content_x = bor_l + pad_l
  let content_y = bor_t + pad_t
  let inner_w = (box_w - pad_l - pad_r - bor_l - bor_r).max(0)
  let inner_h = (box_h - pad_t - pad_b - bor_t - bor_b).max(0)

  if id != 0 {
    let (eff_w, eff_h, eff_inner_w, eff_inner_h) = match disp_size {
      Some((dw, dh)) => {
        let cw = dw.max(0.0)
        let ch = dh.max(0.0)
        let (pl, pr, pt, pb) = style.padding.resolve(cw, ch, true)
        let (bl, br, bt, bb) = style.border.resolve(cw, ch, true)
        (
          cw,
          ch,
          (cw - pl - pr - bl - br).max(0),
          (ch - pt - pb - bt - bb).max(0),
        )
      }
      None => (box_w, box_h, inner_w, inner_h)
    }
    self.propagate_content_size(
      id, eff_w, eff_h, eff_inner_w, eff_inner_h, style, 0,
    )
  }

  let child_items = self.scene.layout_items(id, self.collapsed)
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
  let gap_h = style.gap_h.resolve(box_w)
  let gap_v = style.gap_v.resolve(box_h)
  let main_gap = if is_row { gap_h } else { gap_v }
  let cross_gap = if is_row { gap_v } else { gap_h }
  let avail_main = if is_row { inner_w } else { inner_h }
  let avail_cross = if is_row { inner_h } else { inner_w }
  let space : FlexSpace = {
    is_row,
    avail_main,
    avail_cross,
    main_gap,
    exact_cross: false,
  }
  let (main_dist, cross_align) = container_alignment(
    style.alignment_type,
    is_row,
  )

  // Why: Mirrors `LayoutComponent::layoutTranslation`: direct layout children
  // of Artboard (0) step back by the artboard's origin (`-ox*w, -oy*h`) in
  // artboard-origin space so nested artboards with non-zero origin center
  // their layout box on the artboard anchor (and root artboards cancel
  // `content_transform`'s `+ox*w, +oy*h`).
  let origin = if id == 0 {
    pt(-frame.num(0, 11, 0) * box_w, -frame.num(0, 12, 0) * box_h)
  } else {
    pt(0, 0)
  }
  let content : LayoutRect = {
    x: content_x,
    y: content_y,
    w: inner_w,
    h: inner_h,
  }
  let child_depth = depth + 1

  let flow_items : Array[FlexItem] = []
  let grid_flow_specs : Array[ChildSpec] = []
  let abs_specs : Array[ChildSpec] = []

  for item in child_items {
    let spec = self.read_child_spec(item, inner_w, inner_h, is_ltr)
    if spec.style.display_none {
      match spec.row {
        Some((i, _)) => self.sol.list_row_hidden.insert((spec.id, i))
        None => mark_subtree_hidden(frame, item.id, self.sol.hidden)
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
    let base = self.resolve_child_base_size(
      spec,
      inner_w,
      inner_h,
      child_depth,
      exact_w=(is_stack || !is_row) && spec.w_scale == 1,
      exact_h=(is_stack || is_row) && spec.h_scale == 1,
    )
    if is_stack {
      let inline = stack_item_horiz(spec.style.justify_self, stack_horiz)
      let slot = spec.align_in(content, base, (inline, stack_vert), is_ltr)
      self.place_layout_child(spec, slot, is_ltr, child_depth, origin)
    } else {
      flow_items.push(space.item(spec, base))
    }
  }

  if is_grid {
    self.solve_grid_container(
      id,
      style,
      box_w,
      { ..content, x: if is_ltr { content_x } else { bor_r + pad_r }, },
      (gap_h, gap_v),
      is_ltr,
      grid_flow_specs,
      depth,
      origin,
    )
  }

  let lines : Array[FlexLine] = []
  let can_wrap = style.flex_wrap is (1 | 2)
  let mut cur : Array[FlexItem] = []
  let mut cur_main = 0.0
  for item in flow_items {
    let outer_main = item.outer_main()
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

  // Resolve flex grow / shrink per line and compute line cross sizes.
  let single_line = lines.length() == 1
  for line in lines {
    self.distribute_flex_line(line.items, space, depth)
    let mut max_cross = 0.0
    let mut has_fill_cross = false
    for item in line.items {
      if item.fill_cross {
        has_fill_cross = true
      }
      let outer_cross = item.outer_cross()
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
      items_main_total += item.outer_main()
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
      let slot = if is_row {
        (content_x + main_pos, cross_pos, item.main_size, item_cross)
      } else {
        (cross_pos, content_y + main_pos, item_cross, item.main_size)
      }
      self.place_layout_child(item.spec, slot, is_ltr, child_depth, origin)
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
    let (base_w, base_h) = self.resolve_child_base_size(
      spec, pad_box_w, pad_box_h, child_depth,
    )
    let pos_start = spec.style.offset(true, true, pad_box_w)
    let pos_end = spec.style.offset(true, false, pad_box_w)
    let (pos_l, pos_r) = if is_ltr {
      (pos_start, pos_end)
    } else {
      (pos_end, pos_start)
    }
    let pos_t = spec.style.offset(false, true, pad_box_h)
    let pos_b = spec.style.offset(false, false, pad_box_h)

    let cw = match (pos_l, pos_r) {
      (Some(l), Some(r)) if spec.width.units == 3 || spec.w_scale == 1 =>
        (pad_box_w - l - r - spec.mar_l - spec.mar_r).max(0.0)
      _ => base_w
    }
    let ch = match (pos_t, pos_b) {
      (Some(t), Some(b)) if spec.height.units == 3 || spec.h_scale == 1 =>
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
    self.place_layout_child(spec, (cx, cy, cw, ch), is_ltr, child_depth, origin)
  }
}

///|
fn LayoutContext::place_layout_child(
  self : LayoutContext,
  spec : ChildSpec,
  slot : (Double, Double, Double, Double),
  parent_is_ltr : Bool,
  depth : Int32,
  origin : Point,
) -> Unit {
  let frame = self.scene.frame
  let (x, y, w, h) = slot
  if spec.row is Some((i, row)) {
    let row_box = if self.anim is Some(_) &&
      row.inst.scene.layout_anim.displayed_host_slot() is Some(disp) {
      disp
    } else {
      (x + origin.x, y + origin.y, w, h)
    }
    self.sol.list_row_boxes[(spec.id, i)] = row_box
    self.sol.list_row_ltr[(spec.id, i)] = parent_is_ltr
    if !self.sol.transforms.contains(spec.id) {
      self.sol.transforms[spec.id] = world_of(
        frame,
        spec.id,
        self.sol.transforms,
      )
    }
    return
  }
  let id = spec.id
  // Layout resolves containers before their descendants. Keep the overrides in
  // artboard space, matching the transforms computed by the constraint solver.
  let parent = parent_world_of(frame, id, self.sol.transforms)
  let (dx, dy, dw, dh) = match self.anim {
    None => slot
    Some(_) if spec.is_nested_layout =>
      if self.scene.nested_by_id.get(id) is Some(i) &&
        self.scene.nested[i].scene.layout_anim.displayed_host_slot()
        is Some(current) {
        current
      } else {
        slot
      }
    Some(st) => st.displayed_box(id).unwrap_or(slot)
  }
  if spec.is_participant {
    self.place_participant(spec, dx, dy, dw, dh, parent)
    return
  }
  self.sol.boxes[id] = (dx, dy, dw, dh)
  if spec.is_nested_layout {
    self.sol.nested_sizes[id] = (dw, dh)
    // A nested artboard keeps its own translation relative to its slot.
    let m = frame.transform(id)
    self.sol.transforms[id] = parent.concat({
      ..m,
      x: m.x + dx + origin.x,
      y: m.y + dy + origin.y,
    })
  } else {
    self.sol.transforms[id] = parent.concat(
      rotation_scale(
        frame.num(id, 15, 0),
        frame.num(id, 16, 1),
        frame.num(id, 17, 1),
        dx + origin.x,
        dy + origin.y,
      ),
    )
    let disp_size = if self.anim is Some(_) && (dw != w || dh != h) {
      Some((dw, dh))
    } else {
      None
    }
    self.solve_container_layout(id, w, h, parent_is_ltr, depth, disp_size~)
  }
}

///|
/// Resolve the effective `(width, height)` of an artboard before solving its
/// layout. A standalone nested/list-row artboard without an external layout
/// size override hugs its own layout children when its root style requests hug.
fn Scene::own_size(
  self : Scene,
  size_override : (Double, Double)?,
  collapsed : Array[Bool],
  parent_is_ltr : Bool,
  size_media? : Media,
) -> (Double, Double) {
  let { frame: f, is_root, .. } = self
  match size_override {
    Some(sz) => sz
    None => {
      let raw_w = f.num(0, 7, 0.0)
      let raw_h = f.num(0, 8, 0.0)
      if is_root || !f.index.has_layout {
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
      let (hw, hh) = self
        .measure_context(collapsed, media?=size_media)
        .measure_container_hug(
          0,
          raw_w,
          raw_h,
          parent_is_ltr,
          0,
          probing=true,
          force_hug_w=hug_w,
          force_hug_h=hug_h,
        )
      let eff_w = if hug_w { st.clamp(hw, true, raw_w) } else { raw_w }
      let eff_h = if hug_h { st.clamp(hh, false, raw_h) } else { raw_h }
      (eff_w, eff_h)
    }
  }
}

///|
/// Layout resolves the target size before scrolling shifts the transforms.
/// The content box itself stays fixed, so drawing and hit testing see the
/// same scrolled children.
fn Scene::layout(
  self : Scene,
  size : (Double, Double),
  collapsed : Array[Bool],
  ltr : Bool,
  anim~ : LayoutAnimState? = None,
  apply_scroll~ : Bool = true,
) -> LayoutSolution {
  let f = self.frame
  guard f.index.has_layout else { return Default::default() }
  let ctx = self.measure_context(collapsed, measure_scroll=true, anim~)
  let sol = ctx.sol
  for host, pid in f.index.participants {
    if f.num(pid, 596, 0.0).to_int() == 1 {
      mark_subtree_hidden(f, host, sol.hidden)
    }
  }
  sol.boxes[0] = (0.0, 0.0, size.0, size.1)
  let (w, h) = match anim {
    Some({ target_size: Some(target), .. }) => target
    _ => size
  }
  ctx.solve_container_layout(0, w, h, ltr, 0)
  if apply_scroll {
    ctx.apply_scroll_offsets()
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
  let sid = f.style_id_of(id)
  let (tl, tr, br, bl) = if sid < 0 {
    (0.0, 0.0, 0.0, 0.0)
  } else {
    let tl = f.num(sid, 640, 0).max(0)
    if f.num(sid, 639, 1) != 0 {
      (tl, tl, tl, tl)
    } else {
      let tr = f.num(sid, 641, 0).max(0)
      let bl = f.num(sid, 642, 0).max(0)
      let br = f.num(sid, 643, 0).max(0)
      if f.num(sid, 599, 0).to_int() == 2 {
        (tr, tl, bl, br)
      } else {
        (tl, tr, br, bl)
      }
    }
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
/// ForegroundLayoutDrawable (513) child (`source != id`).
/// Why: Matches `LayoutComponent::drawProxy` and `ForegroundLayoutDrawable::draw`:
/// direct paints on 409 share its own `clip` (196), while 513 inherits the
/// parent 409's outline, transform, opacity and blend mode without its own clip.
fn DrawContext::layout_draw(
  self : DrawContext,
  w : Double,
  h : Double,
) -> Draw? {
  let { setup, id, source, local_world, offset, .. } = self
  let f = setup.frame
  let box_path = layout_box_contour(f, id, w, h, identity())
  let paths = [box_path]
  let paints : Array[Paint] = []
  let no_area = w <= 0.0 || h <= 0.0
  for child in f.children[source] {
    match f.objects[child].kind {
      20 | 24 =>
        if f.paint(child, id, paths, stroke_space=(local_world, offset))
          is Some(paint) {
          if no_area && paint.width == 0.0 {
            continue
          }
          paints.push(paint.project_feather(offset))
        }
      _ => ()
    }
  }
  if paints.is_empty() {
    return None
  }
  let masks = self.masks()
  if source == id &&
    id != 0 &&
    f.objects[id].kind == 409 &&
    f.num(id, 196, 0.0) != 0.0 &&
    !no_area {
    masks.push({
      paths: [layout_box_contour(f, id, w, h, self.transform)],
      evenodd: false,
    })
  }
  Some(self.command(masks, paths~, paints~))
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
  // Why: fit 7 (layout) resizes the artboard to its frame, so it keeps scale 1.
  let (sx, sy) = if fit >= 0 && fit <= 6 {
    fit_scale(fit, frame_w, frame_h, content_w, content_h)
  } else {
    (1.0, 1.0)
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
  let mut at = f.parents[id]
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
    at = f.parents[at]
  }
  masks
}

///|
/// Why: constraints, masks and direct drawing can all request the same path.
/// Keep the solved sizes local to this pass so another layout of the same
/// artboard cannot overwrite them.
fn Frame::solve_geometry(
  f : Frame,
  layout : LayoutSolution,
  collapsed : Array[Bool],
  lists~ : Array[ComponentListState] = [],
) -> (Frame, Map[Int32, Matrix]) {
  let placed = if f.node_slices.by_target.is_empty() ||
    layout.path_sizes.is_empty() {
    f
  } else {
    { ..f, node_slices: { ..f.node_slices, sizes: Some(layout.path_sizes), }, }
  }
  let overrides = placed.solve_constraints(worlds=layout.transforms, collapsed~)
  placed.solve_list_constraints(layout, overrides, collapsed, lists)
  (placed, overrides)
}
