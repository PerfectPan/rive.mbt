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
  f.index.participants.get(id).unwrap_or(-1)
}

///|
fn Frame::participant_display_none(f : Frame, id : Int32) -> Bool {
  let pid = f.participant_of(id)
  pid >= 0 && f.num(pid, 596, 0.0).to_int() == 1
}

///|
fn has_non_finite_prop(obj : @rive.RivObject, key : Int32) -> Bool {
  obj.props.get(key) is Some(@rive.Float32(v)) && !v.is_finite()
}

///|
fn uint_prop_exceeds(
  obj : @rive.RivObject,
  key : Int32,
  limit : UInt32,
) -> Bool {
  obj.props.get(key) is Some(@rive.Uint(v)) && v > limit
}

///|
fn Frame::read_participant_style(f : Frame, pid : Int32) -> LayoutStyle {
  {
    ..default_layout_style,
    display_none: f.num(pid, 596, 0.0).to_int() == 1,
    justify_self: f.num(pid, 1046, 6.0).to_int(),
    w_scale: f.num(pid, 655, 0.0).to_int(),
    h_scale: f.num(pid, 656, 0.0).to_int(),
    w_units: f.num(pid, 607, 1.0).to_int(),
    h_units: f.num(pid, 608, 1.0).to_int(),
    min_w: f.style_length(pid, 502, 627),
    max_w: f.style_length(pid, 500, 629),
    min_h: f.style_length(pid, 503, 628),
    max_h: f.style_length(pid, 501, 630),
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
    row: None,
    style,
    is_nested_layout: false,
    is_participant: true,
    width: {
      value: clamp_participant_dim(f.num(pid, 1066, 0)),
      units: style.w_units,
    },
    height: {
      value: clamp_participant_dim(f.num(pid, 1067, 0)),
      units: style.h_units,
    },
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
/// Compute combined local intrinsic bounds of a Shape (3), matching
/// `Shape::computeIntrinsicBounds`. Empty or inverted paths are ignored so
/// world translation never leaks +/-infinity sentinels.
fn compute_shape_intrinsic_bounds(
  f : Frame,
  shape_id : Int32,
  collapsed : Array[Bool],
) -> ShapeIntrinsicBounds {
  let acc : LocalAabb = Default::default()
  fn collect(id : Int32, parent_transform : Matrix, depth : Int32) -> Unit {
    guard depth <= MAX_PARTICIPANT_DESCEND_DEPTH else { return }
    for child in f.children[id] {
      if is_collapsed(collapsed, child) {
        continue
      }
      let kind = f.objects[child].kind
      if kind is (2 | 40 | 41 | 147) {
        // A nested shape owns its paths. Groups, bones and Solos do not.
        collect(child, parent_transform.concat(f.transform(child)), depth + 1)
        continue
      }
      guard is_path_kind(kind) && (f.uint(child, 128, 0U) & 1U) == 0U else {
        continue
      }
      let m = parent_transform.concat(f.transform(child))
      if kind is (16 | 619) {
        let vs = f.vertices(child)
        if vs.is_empty() {
          continue
        }
        let closed = f.num(child, 32, 0.0) != 0.0
        expand_contour_precise_bounds(
          contour(vs, closed, m, list_path=kind == 619),
          acc,
        )
      } else {
        let w = f.num(child, 20, 0.0)
        let h = f.num(child, 21, 0.0)
        guard w >= 0 && h >= 0 else { continue }
        let x = -f.num(child, 123, 0.5) * w
        let y = -f.num(child, 124, 0.5) * h
        acc.add_rect(m, x, y, x + w, y + h)
      }
    }
  }
  collect(shape_id, identity(), 0)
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
  match asset.data {
    [
      u32be(0x89504E47),
      u32be(0x0D0A1A0A),
      u32be(_),
      u32be(0x49484452),
      u32be(w),
      u32be(h),
      ..,
    ] =>
      (
        clamp_participant_dim(w.to_double()),
        clamp_participant_dim(h.to_double()),
      )
    _ => (0.0, 0.0)
  }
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
      self.scene.frame,
      spec.id,
      self.media,
      self.collapsed,
      avail_w=if bounded { avail_w } else { -1.0 },
      avail_h=if bounded { avail_h } else { -1.0 },
    )
  } else {
    (0.0, 0.0)
  }
  fn axis(
    horizontal : Bool,
    scale : Int32,
    length : Length,
    basis : Double,
    content : Double,
  ) -> Double {
    let raw = match scale {
      0 => length.resolve(basis)
      2 if spec.style.hug_unbounded || probing => content
      2 => content.min(basis.max(0.0))
      _ => 0.0
    }
    spec.style.clamp(clamp_participant_dim(raw), horizontal, basis)
  }
  (
    axis(true, spec.w_scale, spec.width, avail_w, iw),
    axis(false, spec.h_scale, spec.height, avail_h, ih),
  )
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
  let frame = self.scene.frame
  let id = spec.id
  let bw = clamp_participant_dim(w)
  let bh = clamp_participant_dim(h)
  self.sol.boxes[id] = (x, y, bw, bh)
  self.sol.slot_origins[id] = parent.apply(pt(x, y))
  match frame.objects[id].kind {
    3 => {
      let intrinsic = compute_shape_intrinsic_bounds(frame, id, self.collapsed)
      let sx = if intrinsic.width > 0.0 { bw / intrinsic.width } else { 1.0 }
      let sy = if intrinsic.height > 0.0 { bh / intrinsic.height } else { 1.0 }
      let bx = x - intrinsic.left * sx
      let by = y - intrinsic.top * sy
      let base = { ..identity(), x: bx, y: by, }
      let fit_scale : Matrix = { a: sx, b: 0.0, c: 0.0, d: sy, x: 0.0, y: 0.0, }
      self.sol.transforms[id] = parent
        .concat(base)
        .concat(frame.transform(id))
        .concat(fit_scale)
    }
    134 => {
      let ox = frame.num(id, 366, 0.0)
      let oy = frame.num(id, 367, 0.0)
      let base = { ..identity(), x: x + ox * bw, y: y + oy * bh, }
      self.sol.transforms[id] = parent.concat(base).concat(frame.transform(id))
      self.sol.text_slots[id] = (bw, bh, spec.w_scale, spec.h_scale)
    }
    100 => {
      let fit = frame.image_fit(id, (bw, bh), self.media, participating=true)
      let (own, scale) = frame.image_transform(id, fit)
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
  let frame = self.scene.frame
  if depth > MAX_PARTICIPANT_DESCEND_DEPTH {
    return
  }
  for child in frame.children[container_id] {
    if is_collapsed(self.collapsed, child) {
      continue
    }
    let ck = frame.objects[child].kind
    if is_layout_provider_kind(ck) ||
      ck == 2 ||
      frame.participant_of(child) >= 0 {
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
        frame.image_fit(child, (box_w, box_h), self.media, participating=false) {
        Some(fit) => {
          let (own, scale) = frame.image_transform(child, Some(fit))
          self.sol.transforms[child] = parent_world_of(
            frame,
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
      for sub in frame.children[child] {
        let sk = frame.objects[sub].kind
        if is_parametric_path(sk) {
          // Why: the first layout sizes both axes, but a later binding
          // edit of one dimension leaves the other axis under layout.
          let width = if frame.bound_dimensions.contains((sub, 20)) {
            frame.num(sub, 20, box_w)
          } else {
            box_w
          }
          let height = if frame.bound_dimensions.contains((sub, 21)) {
            frame.num(sub, 21, box_h)
          } else {
            box_h
          }
          self.sol.path_sizes[sub] = (width, height)
        }
      }
    }
  }
}
