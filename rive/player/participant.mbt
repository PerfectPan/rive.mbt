///|
/// LayoutParticipant (1066) host lookup, sizing, intrinsic measurement,
/// placement and import validation for Shape (3), Image (100) and Text (134).

///|
const MAX_PARTICIPANT_DESCEND_DEPTH : Int32 = 64

///|
const MAX_PARTICIPANT_SIZE : Double = 1.0e7

///|
fn is_participant_host_kind(kind : Int32) -> Bool {
  kind == 3 || kind == 100 || kind == 134
}

///|
fn clamp_participant_dim(v : Double) -> Double {
  if !v.is_finite() || v <= 0.0 {
    0.0
  } else if v > MAX_PARTICIPANT_SIZE {
    MAX_PARTICIPANT_SIZE
  } else {
    v
  }
}

///|
/// Return the first direct LayoutParticipant (1066) child of a valid host
/// (Shape 3, Image 100, Text 134), or -1 when the component does not participate.
fn Frame::participant_of(f : Frame, id : Int32) -> Int32 {
  if id <= 0 || id >= f.objects.length() {
    return -1
  }
  if !is_participant_host_kind(f.objects[id].kind) {
    return -1
  }
  for child in f.children[id] {
    if f.objects[child].kind == 1066 {
      return child
    }
  }
  -1
}

///|
fn Frame::participant_display_none(f : Frame, id : Int32) -> Bool {
  let pid = f.participant_of(id)
  pid >= 0 && f.num(pid, 596, 0.0).to_int() == 1
}

///|
fn has_non_finite_prop(obj : @rive.RivObject, key : Int32) -> Bool {
  match obj.props.get(key) {
    Some(@rive.Float32(v)) => !v.is_finite()
    _ => false
  }
}

///|
fn uint_prop_exceeds(
  obj : @rive.RivObject,
  key : Int32,
  limit : UInt32,
) -> Bool {
  match obj.props.get(key) {
    Some(@rive.Uint(v)) => v > limit
    _ => false
  }
}

///|
/// Validate LayoutParticipant (1066) host attachments, property ranges, and
/// GridItemPlacement (1068) attachments once full parent->children links exist.
fn validate_participant_warnings(
  objects : Array[@rive.RivObject],
  warnings : Set[String],
) -> Unit {
  let hosts_with_participant : Set[Int32] = Set([])
  for i in 1..<objects.length() {
    let obj = objects[i]
    if obj.kind != 1066 {
      continue
    }
    let parent = int_field(obj, 5, 0)
    let valid_host = parent > 0 &&
      parent < objects.length() &&
      is_participant_host_kind(objects[parent].kind)
    let duplicate = valid_host && hosts_with_participant.contains(parent)
    if valid_host {
      hosts_with_participant.insert(parent)
    }
    let bad_props = uint_prop_exceeds(obj, 596, 1U) ||
      uint_prop_exceeds(obj, 655, 2U) ||
      uint_prop_exceeds(obj, 656, 2U) ||
      uint_prop_exceeds(obj, 607, 3U) ||
      uint_prop_exceeds(obj, 608, 3U) ||
      uint_prop_exceeds(obj, 627, 3U) ||
      uint_prop_exceeds(obj, 628, 3U) ||
      uint_prop_exceeds(obj, 629, 3U) ||
      uint_prop_exceeds(obj, 630, 3U) ||
      uint_prop_exceeds(obj, 1046, 9U) ||
      has_non_finite_prop(obj, 500) ||
      has_non_finite_prop(obj, 501) ||
      has_non_finite_prop(obj, 502) ||
      has_non_finite_prop(obj, 503) ||
      has_non_finite_prop(obj, 1057) ||
      has_non_finite_prop(obj, 1058) ||
      has_non_finite_prop(obj, 1066) ||
      has_non_finite_prop(obj, 1067)
    if !valid_host || duplicate || bad_props {
      warnings.insert("LayoutParticipant")
    }
  }
  for i in 1..<objects.length() {
    if objects[i].kind != 1068 {
      continue
    }
    let parent = int_field(objects[i], 5, 0)
    let ok = parent > 0 &&
      parent < objects.length() &&
      (
        objects[parent].kind == 409 ||
        objects[parent].kind == 452 ||
        hosts_with_participant.contains(parent)
      )
    if !ok {
      warnings.insert("GridItemPlacement")
    }
  }
}

///|
fn Frame::read_participant_style(f : Frame, pid : Int32) -> LayoutStyle {
  let base = default_layout_style()
  {
    ..base,
    display_none: f.num(pid, 596, 0.0).to_int() == 1,
    justify_self: f.num(pid, 1046, 6.0).to_int(),
    w_scale: f.num(pid, 655, 0.0).to_int(),
    h_scale: f.num(pid, 656, 0.0).to_int(),
    w_units: f.num(pid, 607, 1.0).to_int(),
    h_units: f.num(pid, 608, 1.0).to_int(),
    min_w: f.num(pid, 502, 0.0),
    max_w: f.num(pid, 500, 0.0),
    min_h: f.num(pid, 503, 0.0),
    max_h: f.num(pid, 501, 0.0),
    min_w_units: f.num(pid, 627, 0.0).to_int(),
    max_w_units: f.num(pid, 629, 0.0).to_int(),
    min_h_units: f.num(pid, 628, 0.0).to_int(),
    max_h_units: f.num(pid, 630, 0.0).to_int(),
    hug_unbounded: f.num(pid, 451, 0.0) != 0.0,
  }
}

///|
fn read_participant_spec(
  f : Frame,
  host_id : Int32,
  pid : Int32,
  parent_is_ltr : Bool,
) -> ChildSpec {
  let style = f.read_participant_style(pid)
  {
    id: host_id,
    list_host_id: -1,
    list_row_idx: -1,
    list_row_inst: None,
    style,
    is_nested_layout: false,
    is_participant: true,
    w_val: clamp_participant_dim(f.num(pid, 1066, 0.0)),
    h_val: clamp_participant_dim(f.num(pid, 1067, 0.0)),
    w_units: style.w_units,
    h_units: style.h_units,
    w_scale: style.w_scale,
    h_scale: style.h_scale,
    frac_w: clamp_participant_dim(f.num(pid, 1057, 1.0)),
    frac_h: clamp_participant_dim(f.num(pid, 1058, 1.0)),
    mar_l: 0.0,
    mar_r: 0.0,
    mar_t: 0.0,
    mar_b: 0.0,
    is_ltr: parent_is_ltr,
  }
}

///|
priv struct ShapeIntrinsicBounds {
  left : Double
  top : Double
  width : Double
  height : Double
}

///|
priv struct LocalAabb {
  mut has : Bool
  mut min_x : Double
  mut min_y : Double
  mut max_x : Double
  mut max_y : Double
}

///|
fn LocalAabb::new() -> LocalAabb {
  { has: false, min_x: 0.0, min_y: 0.0, max_x: 0.0, max_y: 0.0, }
}

///|
fn LocalAabb::add(self : LocalAabb, x : Double, y : Double) -> Unit {
  if !x.is_finite() || !y.is_finite() {
    return
  }
  if self.has {
    if x < self.min_x {
      self.min_x = x
    }
    if y < self.min_y {
      self.min_y = y
    }
    if x > self.max_x {
      self.max_x = x
    }
    if y > self.max_y {
      self.max_y = y
    }
  } else {
    self.has = true
    self.min_x = x
    self.min_y = y
    self.max_x = x
    self.max_y = y
  }
}

///|
fn LocalAabb::expand(self : LocalAabb, other : LocalAabb) -> Unit {
  if other.has && other.max_x >= other.min_x && other.max_y >= other.min_y {
    self.add(other.min_x, other.min_y)
    self.add(other.max_x, other.max_y)
  }
}

///|
fn cubic_eval_1d(
  p0 : Double,
  p1 : Double,
  p2 : Double,
  p3 : Double,
  t : Double,
) -> Double {
  let mt = 1.0 - t
  mt * mt * mt * p0 +
  3.0 * mt * mt * t * p1 +
  3.0 * mt * t * t * p2 +
  t * t * t * p3
}

///|
fn cubic_axis_extrema(
  p0 : Double,
  p1 : Double,
  p2 : Double,
  p3 : Double,
) -> (Double, Double) {
  let mut lo = p0.min(p3)
  let mut hi = p0.max(p3)
  let a = -p0 + 3.0 * p1 - 3.0 * p2 + p3
  let b = p0 - 2.0 * p1 + p2
  let c = p1 - p0
  if a.abs() < 1.0e-9 {
    if b.abs() > 1.0e-9 {
      let t = -c / (2.0 * b)
      if t > 0.0 && t < 1.0 {
        let v = cubic_eval_1d(p0, p1, p2, p3, t)
        if v < lo {
          lo = v
        }
        if v > hi {
          hi = v
        }
      }
    }
  } else {
    let disc = b * b - a * c
    if disc >= 0.0 {
      let sq = disc.sqrt()
      for t in [(-b + sq) / a, (-b - sq) / a] {
        if t > 0.0 && t < 1.0 {
          let v = cubic_eval_1d(p0, p1, p2, p3, t)
          if v < lo {
            lo = v
          }
          if v > hi {
            hi = v
          }
        }
      }
    }
  }
  (lo, hi)
}

///|
fn expand_contour_precise_bounds(c : Contour, box : LocalAabb) -> Unit {
  if c.segments.is_empty() {
    return
  }
  let first = c.segments[0]
  if first.length() < 2 {
    return
  }
  let mut cur_x = first[0]
  let mut cur_y = first[1]
  box.add(cur_x, cur_y)
  for i in 1..<c.segments.length() {
    let seg = c.segments[i]
    if seg.length() == 2 {
      cur_x = seg[0]
      cur_y = seg[1]
      box.add(cur_x, cur_y)
    } else if seg.length() == 6 {
      let (x_lo, x_hi) = cubic_axis_extrema(cur_x, seg[0], seg[2], seg[4])
      let (y_lo, y_hi) = cubic_axis_extrema(cur_y, seg[1], seg[3], seg[5])
      box.add(x_lo, y_lo)
      box.add(x_hi, y_hi)
      cur_x = seg[4]
      cur_y = seg[5]
    }
  }
}

///|
fn collect_shape_intrinsic_bounds(
  f : Frame,
  id : Int32,
  cur_local : Matrix,
  collapsed : Array[Bool],
  acc : LocalAabb,
  depth : Int32,
) -> Unit {
  if depth > MAX_PARTICIPANT_DESCEND_DEPTH {
    return
  }
  for child in f.children[id] {
    if is_collapsed(collapsed, child) {
      continue
    }
    let kind = f.objects[child].kind
    match kind {
      4 | 7 | 8 | 51 | 52 => {
        if (f.uint(child, 128, 0U) & 1U) != 0U {
          continue
        }
        let w = f.num(child, 20, 0.0)
        let h = f.num(child, 21, 0.0)
        if !w.is_finite() || !h.is_finite() || w < 0.0 || h < 0.0 {
          continue
        }
        let ox = f.num(child, 123, 0.5)
        let oy = f.num(child, 124, 0.5)
        let x0 = -ox * w
        let y0 = -oy * h
        let x1 = x0 + w
        let y1 = y0 + h
        let m = cur_local.concat(f.transform(child))
        let path_box = LocalAabb::new()
        for corner in [pt(x0, y0), pt(x1, y0), pt(x1, y1), pt(x0, y1)] {
          let p = m.apply(corner)
          path_box.add(p.x, p.y)
        }
        acc.expand(path_box)
      }
      16 | 619 => {
        if (f.uint(child, 128, 0U) & 1U) != 0U {
          continue
        }
        let vs = f.vertices(child)
        if vs.is_empty() {
          continue
        }
        let m = cur_local.concat(f.transform(child))
        let closed = f.num(child, 32, 0.0) != 0.0
        let c = contour(vs, closed, m, list_path=kind == 619)
        let path_box = LocalAabb::new()
        expand_contour_precise_bounds(c, path_box)
        acc.expand(path_box)
      }
      // Match Shape::m_Paths collection: descend through groups/bones/Solos
      // inside a Shape, never crossing into a nested Shape.
      2 | 40 | 41 | 147 =>
        collect_shape_intrinsic_bounds(
          f,
          child,
          cur_local.concat(f.transform(child)),
          collapsed,
          acc,
          depth + 1,
        )
      _ => ()
    }
  }
}

///|
/// Compute combined local intrinsic bounds of a Shape (3), matching
/// `Shape::computeIntrinsicBounds`. Empty or inverted paths are ignored so
/// world translation never leaks +/-infinity sentinels.
fn compute_shape_intrinsic_bounds(
  f : Frame,
  shape_id : Int32,
  collapsed : Array[Bool],
) -> ShapeIntrinsicBounds {
  let acc = LocalAabb::new()
  collect_shape_intrinsic_bounds(f, shape_id, identity(), collapsed, acc, 0)
  if !acc.has {
    return { left: 0.0, top: 0.0, width: 0.0, height: 0.0, }
  }
  {
    left: acc.min_x,
    top: acc.min_y,
    width: (acc.max_x - acc.min_x).max(0.0),
    height: (acc.max_y - acc.min_y).max(0.0),
  }
}

///|
fn read_be_u32(data : Bytes, offset : Int32) -> UInt32 {
  (data[offset].to_uint() << 24) |
  (data[offset + 1].to_uint() << 16) |
  (data[offset + 2].to_uint() << 8) |
  data[offset + 3].to_uint()
}

///|
/// Resolve an ImageAsset's pixel dimensions from its recorded metadata (208/207)
/// or, when omitted on an embedded PNG, directly from the PNG IHDR header.
fn image_asset_dimensions(asset : FileAsset) -> (Double, Double) {
  if asset.info.width.is_finite() &&
    asset.info.height.is_finite() &&
    asset.info.width > 0.0 &&
    asset.info.height > 0.0 {
    return (
      clamp_participant_dim(asset.info.width),
      clamp_participant_dim(asset.info.height),
    )
  }
  let data = asset.data
  if data.length() >= 24 &&
    data[0] == b'\x89' &&
    data[1] == b'\x50' &&
    data[2] == b'\x4E' &&
    data[3] == b'\x47' &&
    data[4] == b'\x0D' &&
    data[5] == b'\x0A' &&
    data[6] == b'\x1A' &&
    data[7] == b'\x0A' &&
    data[12] == b'\x49' &&
    data[13] == b'\x48' &&
    data[14] == b'\x44' &&
    data[15] == b'\x52' {
    let w = read_be_u32(data, 16).to_double()
    let h = read_be_u32(data, 20).to_double()
    return (clamp_participant_dim(w), clamp_participant_dim(h))
  }
  (0.0, 0.0)
}

///|
fn measure_participant_intrinsic(
  f : Frame,
  host_id : Int32,
  media : Media,
  collapsed : Array[Bool],
  avail_w~ : Double = -1.0,
  avail_h~ : Double = -1.0,
) -> (Double, Double) {
  match f.objects[host_id].kind {
    3 => {
      let b = compute_shape_intrinsic_bounds(f, host_id, collapsed)
      (b.width, b.height)
    }
    134 => estimate_text_intrinsic(f, host_id, media~, avail_w~, avail_h~)
    100 =>
      match media.assets.get(f.int_prop(host_id, 206, -1)) {
        Some(asset) if asset.info.image => image_asset_dimensions(asset)
        _ => (0.0, 0.0)
      }
    _ => (0.0, 0.0)
  }
}

///|
/// Resolve a participant's base size along both axes.
/// Why: Yoga's grid min-content probe passes AtMost(0) with probing enabled,
/// which `measureModeForContent` widens to undefined so intrinsic tracks
/// (`auto`, `fr`) see the item's full content (still bounded by min/max)
/// instead of clamping to the container size before tracks are solved.
fn LayoutContext::resolve_participant_base_size(
  self : LayoutContext,
  spec : ChildSpec,
  avail_w : Double,
  avail_h : Double,
  probing : Bool,
) -> (Double, Double) {
  let need_w = spec.w_scale == 2
  let need_h = spec.h_scale == 2
  let (iw, ih) = if need_w || need_h {
    // Why: a fitFontSize text fits the space on offer. A hug without a bound
    // or a probe offers none, so there the text keeps its authored size.
    let bounded = !(spec.style.hug_unbounded || probing)
    measure_participant_intrinsic(
      self.f,
      spec.id,
      self.media,
      self.collapsed,
      avail_w=if bounded { avail_w } else { -1.0 },
      avail_h=if bounded { avail_h } else { -1.0 },
    )
  } else {
    (0.0, 0.0)
  }
  let raw_w = match spec.w_scale {
    0 => resolve_unit(spec.w_val, spec.w_units, avail_w)
    1 => 0.0
    2 =>
      if spec.style.hug_unbounded || probing {
        iw
      } else {
        iw.min(avail_w.max(0.0))
      }
    _ => 0.0
  }
  let raw_h = match spec.h_scale {
    0 => resolve_unit(spec.h_val, spec.h_units, avail_h)
    1 => 0.0
    2 =>
      if spec.style.hug_unbounded || probing {
        ih
      } else {
        ih.min(avail_h.max(0.0))
      }
    _ => 0.0
  }
  let w = spec.style.clamp(clamp_participant_dim(raw_w), true, avail_w)
  let h = spec.style.clamp(clamp_participant_dim(raw_h), false, avail_h)
  (w, h)
}

///|
priv struct ImageFit {
  scale_x : Double
  scale_y : Double
  offset_x : Double
  offset_y : Double
}

///|
/// Scale of content fit into a frame: 0 fill, 1 contain, 2 cover, 3 fitWidth,
/// 4 fitHeight, 5 none, 6 scaleDown and any other value fill.
fn fit_scale(
  fit : Int32,
  frame_w : Double,
  frame_h : Double,
  content_w : Double,
  content_h : Double,
) -> (Double, Double) {
  let sx = frame_w / content_w
  let sy = frame_h / content_h
  match fit {
    1 => {
      let s = sx.min(sy)
      (s, s)
    }
    2 => {
      let s = sx.max(sy)
      (s, s)
    }
    3 => (sx, sx)
    4 => (sy, sy)
    5 => (1.0, 1.0)
    6 => {
      let s = sx.min(sy).min(1.0)
      (s, s)
    }
    _ => (sx, sy)
  }
}

///|
fn Frame::image_fit(
  f : Frame,
  id : Int32,
  size : (Double, Double),
  media : Media,
  participating~ : Bool,
) -> ImageFit? {
  let asset = media.assets.get(f.int_prop(id, 206, -1))
  guard asset is Some(a) && a.info.image else { return None }
  guard image_asset_size(a) is Some(image) else { return None }
  let (layout_w, layout_h) = size
  let (img_w, img_h) = image
  let fit = f.num(id, 974, 0.0).to_int()
  let (scale_x, scale_y) = fit_scale(fit, layout_w, layout_h, img_w, img_h)
  // Why: resize on a directly sized image leaves its authored position
  // intact. A participating image also needs the origin offset in its slot.
  if fit == 0 && !participating {
    return Some({ scale_x, scale_y, offset_x: 0.0, offset_y: 0.0, })
  }
  // Why: only a vertex mesh overrides the image origin with its center.
  let centered = media.meshes.get(id) is Some(Vertices(_))
  let left = -img_w * (if centered { 0.5 } else { f.num(id, 380, 0.5) })
  let top = -img_h * (if centered { 0.5 } else { f.num(id, 381, 0.5) })
  let x_align = (f.num(id, 975, 0.0) + 1.0) * 0.5
  let y_align = (f.num(id, 976, 0.0) + 1.0) * 0.5
  Some({
    scale_x,
    scale_y,
    offset_x: -left * scale_x + (layout_w - img_w * scale_x) * x_align,
    offset_y: -top * scale_y + (layout_h - img_h * scale_y) * y_align,
  })
}

///|
/// Why: Image::import applies the user scale on top of the layout fit from
/// version 7.2 onward. Earlier exports use the fit scale alone.
fn Frame::image_transform(
  f : Frame,
  id : Int32,
  fit : ImageFit?,
) -> (Matrix, (Double, Double)) {
  let (sx, sy) = f.authored_image_scale(id)
  guard fit is Some(fit) else { return (f.transform(id), (sx, sy)) }
  let (scale_x, scale_y) = if f.file_minor >= 2 {
    (sx * fit.scale_x, sy * fit.scale_y)
  } else {
    (fit.scale_x, fit.scale_y)
  }
  let own = rotation_scale(
    f.num(id, 15, 0.0),
    scale_x,
    scale_y,
    f.num(id, 13, 0.0) + fit.offset_x,
    f.num(id, 14, 0.0) + fit.offset_y,
  )
  (own, (scale_x, scale_y))
}

///|
/// Place a participating Shape (3), Text (134) or Image (100) into its solved
/// layout slot `(x, y, w, h)` using the same world transform composition as
/// upstream `{Shape,Text,Image}::composeWorldTransform`.
fn LayoutContext::place_participant(
  self : LayoutContext,
  spec : ChildSpec,
  x : Double,
  y : Double,
  w : Double,
  h : Double,
  parent : Matrix,
) -> Unit {
  let id = spec.id
  let bw = clamp_participant_dim(w)
  let bh = clamp_participant_dim(h)
  self.sol.boxes[id] = (x, y, bw, bh)
  self.sol.slot_origins[id] = parent.apply(pt(x, y))
  match self.f.objects[id].kind {
    3 => {
      let intrinsic = compute_shape_intrinsic_bounds(self.f, id, self.collapsed)
      let sx = if intrinsic.width > 0.0 { bw / intrinsic.width } else { 1.0 }
      let sy = if intrinsic.height > 0.0 { bh / intrinsic.height } else { 1.0 }
      let bx = x - intrinsic.left * sx
      let by = y - intrinsic.top * sy
      let base : Matrix = { a: 1.0, b: 0.0, c: 0.0, d: 1.0, x: bx, y: by, }
      let fit_scale : Matrix = { a: sx, b: 0.0, c: 0.0, d: sy, x: 0.0, y: 0.0, }
      self.sol.transforms[id] = parent
        .concat(base)
        .concat(self.f.transform(id))
        .concat(fit_scale)
    }
    134 => {
      let ox = self.f.num(id, 366, 0.0)
      let oy = self.f.num(id, 367, 0.0)
      let base : Matrix = {
        a: 1.0,
        b: 0.0,
        c: 0.0,
        d: 1.0,
        x: x + ox * bw,
        y: y + oy * bh,
      }
      self.sol.transforms[id] = parent.concat(base).concat(self.f.transform(id))
      self.sol.text_slots[id] = (bw, bh, spec.w_scale, spec.h_scale)
    }
    100 => {
      let fit = self.f.image_fit(id, (bw, bh), self.media, participating=true)
      let (own, scale) = self.f.image_transform(id, fit)
      self.sol.transforms[id] = parent
        .concat({ ..identity(), x, y, })
        .concat(own)
      self.sol.image_scales[id] = scale
    }
    _ => ()
  }
}

///|
/// Propagate size to Text (134), TextInput (569), Image (100) and Shape
/// ParametricPath (4/7/8/51/52) children inside a LayoutComponent (409).
/// Plain Node (2) groups act as barriers, while Solo (147) passes content
/// sizing to its active child. Participating children own their own layout slot
/// and must never be content-sized here (which would double-scale their paths).
/// An Image takes the size as its fit, which moves and scales it in place.
fn LayoutContext::propagate_content_size(
  self : LayoutContext,
  container_id : Int32,
  box_w : Double,
  box_h : Double,
  inner_w : Double,
  inner_h : Double,
  style : LayoutStyle,
  depth : Int32,
) -> Unit {
  if depth > MAX_PARTICIPANT_DESCEND_DEPTH {
    return
  }
  for child in self.f.children[container_id] {
    if is_collapsed(self.collapsed, child) {
      continue
    }
    let ck = self.f.objects[child].kind
    if is_layout_provider_kind(ck) ||
      ck == 2 ||
      self.f.participant_of(child) >= 0 {
      continue
    }
    if ck == 147 {
      self.propagate_content_size(
        child,
        box_w,
        box_h,
        inner_w,
        inner_h,
        style,
        depth + 1,
      )
    } else if ck == 134 || ck == 569 {
      self.sol.text_slots[child] = (
        inner_w,
        inner_h,
        style.w_scale,
        style.h_scale,
      )
    } else if ck == 100 {
      match
        self.f.image_fit(child, (box_w, box_h), self.media, participating=false) {
        Some(fit) => {
          let (own, scale) = self.f.image_transform(child, Some(fit))
          self.sol.transforms[child] = parent_world_of(
            self.f,
            child,
            self.sol.transforms,
          ).concat(own)
          self.sol.image_scales[child] = scale
        }
        None => ()
      }
    } else if ck == 508 {
      self.sol.path_sizes[child] = (box_w, box_h)
    } else if ck == 3 {
      for sub in self.f.children[child] {
        let sk = self.f.objects[sub].kind
        if sk == 4 || sk == 7 || sk == 8 || sk == 51 || sk == 52 {
          // Why: the first layout sizes both axes, but a later binding
          // edit of one dimension leaves the other axis under layout.
          let width = if self.f.bound_dimensions.contains((sub, 20)) {
            self.f.num(sub, 20, box_w)
          } else {
            box_w
          }
          let height = if self.f.bound_dimensions.contains((sub, 21)) {
            self.f.num(sub, 21, box_h)
          } else {
            box_h
          }
          self.sol.path_sizes[sub] = (width, height)
        }
      }
    }
  }
}
