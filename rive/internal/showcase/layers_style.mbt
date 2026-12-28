// Paint model for the 2D Paper Lake display list.
//
// Every layer carries its concrete drawable semantics: an explicit kind,
// color stops, gradient geometry, blend mode, soft shadow and optional
// stroke. Canvas and the build-time SVG both consume the same definitions,
// so neither renderer inspects layer ids or reconstructs style.

///|
priv enum Paint {
  PSolid(Array[Double])
  PLinear(Array[Double], Array[(Double, Array[Double])])
  PRadial(Array[Double], Array[(Double, Array[Double])])
}

///|
priv struct PaintShadow {
  color : Array[Double]
  dx : Double
  dy : Double
  blur : Double
}

///|
priv struct PaintStroke {
  color : Array[Double]
  width : Double
}

///|
priv struct Layer {
  id : String
  kind : String
  blend : String
  points : Array[Vec2]
  fill : Paint
  shadow : PaintShadow?
  stroke : PaintStroke?
}

///|
fn scene_background_rgb() -> Array[Double] {
  [14.0 / 255.0, 26.0 / 255.0, 43.0 / 255.0]
}

///|
fn light_tone() -> Array[Double] {
  [1.0, 0.945, 0.816]
}

///|
fn ink_tone() -> Array[Double] {
  [7.0 / 255.0, 18.0 / 255.0, 34.0 / 255.0]
}

///|
fn lighten_color(c : Array[Double], t : Double) -> Array[Double] {
  blend_rgb(c, light_tone(), clamp01(t))
}

///|
fn darken_color(c : Array[Double], t : Double) -> Array[Double] {
  blend_rgb(c, ink_tone(), clamp01(t))
}

///|
fn with_alpha(c : Array[Double], a : Double) -> Array[Double] {
  rgba([clamp01(c[0]), clamp01(c[1]), clamp01(c[2])], clamp01(a))
}

///|
fn clamped_rgba(c : Array[Double]) -> Array[Double] {
  let a = if c.length() > 3 { c[3] } else { 1.0 }
  [clamp01(c[0]), clamp01(c[1]), clamp01(c[2]), clamp01(a)]
}

///|
fn layer_bounds(pts : Array[Vec2]) -> (Double, Double, Double, Double) {
  let mut x0 = 1.0e9
  let mut y0 = 1.0e9
  let mut x1 = -1.0e9
  let mut y1 = -1.0e9
  for p in pts {
    x0 = x0.min(p.0)
    y0 = y0.min(p.1)
    x1 = x1.max(p.0)
    y1 = y1.max(p.1)
  }
  (x0, y0, x1, y1)
}

///|
fn mk_shadow(
  c : Array[Double],
  dx : Double,
  dy : Double,
  blur : Double,
) -> PaintShadow {
  { color: clamped_rgba(c), dx, dy, blur, }
}

///|
fn push_solid(
  lb : LayerBuilder,
  id : String,
  kind : String,
  pts : Array[Vec2],
  color : Array[Double],
  blend : String,
  shadow : PaintShadow?,
) -> Unit {
  if pts.length() < 3 {
    return
  }
  lb.layers.push({
    id,
    kind,
    blend,
    points: pts,
    fill: PSolid(clamped_rgba(color)),
    shadow,
    stroke: None,
  })
}

///|
fn push_linear(
  lb : LayerBuilder,
  id : String,
  kind : String,
  pts : Array[Vec2],
  p : Array[Double],
  stops : Array[(Double, Array[Double])],
  blend : String,
  shadow : PaintShadow?,
  stroke : PaintStroke?,
) -> Unit {
  if pts.length() < 3 {
    return
  }
  lb.layers.push({
    id,
    kind,
    blend,
    points: pts,
    fill: PLinear(p, stops),
    shadow,
    stroke,
  })
}

///|
fn push_radial(
  lb : LayerBuilder,
  id : String,
  kind : String,
  e : Array[Double],
  stops : Array[(Double, Array[Double])],
  blend : String,
) -> Unit {
  let pts = layer_ellipse(e[0], e[1], e[2], e[3], 20)
  lb.layers.push({
    id,
    kind,
    blend,
    points: pts,
    fill: PRadial(e, stops),
    shadow: None,
    stroke: None,
  })
}

///|
fn add_paper(
  lb : LayerBuilder,
  id : String,
  pts : Array[Vec2],
  rgb : Array[Double],
  alpha : Double,
) -> Unit {
  let (x0, y0, x1, y1) = layer_bounds(pts)
  let p = [0.0, clamp01(y0), 0.0, clamp01(y1.max(y0 + 0.001))]
  let stops : Array[(Double, Array[Double])] = [
    (0.0, with_alpha(lighten_color(rgb, 0.14), alpha)),
    (0.48, with_alpha(rgb, alpha)),
    (1.0, with_alpha(darken_color(rgb, 0.18), alpha)),
  ]
  let area = (x1 - x0).max(0.0) * (y1 - y0).max(0.0)
  let shadow = if area < 0.0006 {
    Some(mk_shadow(with_alpha(ink_tone(), 0.24), 0.0008, 0.002, 0.003))
  } else {
    Some(mk_shadow(with_alpha(ink_tone(), 0.34), 0.0012, 0.007, 0.008))
  }
  let stroke = Some({
    color: with_alpha([1.0, 0.949, 0.831], 0.12),
    width: 0.0016,
  })
  push_linear(lb, id, "paper", pts, p, stops, "normal", shadow, stroke)
}

///|
fn add_flat(
  lb : LayerBuilder,
  id : String,
  pts : Array[Vec2],
  rgb : Array[Double],
  alpha : Double,
) -> Unit {
  push_solid(lb, id, "flat", pts, with_alpha(rgb, alpha), "normal", None)
}

///|
fn add_veil(
  lb : LayerBuilder,
  id : String,
  pts : Array[Vec2],
  rgb : Array[Double],
  alpha : Double,
) -> Unit {
  let (_, y0, _, y1) = layer_bounds(pts)
  let p = [0.0, clamp01(y0), 0.0, clamp01(y1.max(y0 + 0.001))]
  let stops : Array[(Double, Array[Double])] = [
    (0.0, with_alpha(lighten_color(rgb, 0.04), alpha)),
    (1.0, with_alpha(darken_color(rgb, 0.05), alpha)),
  ]
  push_linear(lb, id, "veil", pts, p, stops, "normal", None, None)
}

///|
fn add_soft_shadow(
  lb : LayerBuilder,
  id : String,
  pts : Array[Vec2],
  rgb : Array[Double],
  alpha : Double,
) -> Unit {
  let shadow = Some(mk_shadow(with_alpha(rgb, alpha), 0.0, 0.0, 0.004))
  push_solid(lb, id, "shadow", pts, with_alpha(rgb, alpha), "normal", shadow)
}

///|
fn add_reflection(
  lb : LayerBuilder,
  id : String,
  pts : Array[Vec2],
  rgb : Array[Double],
  alpha : Double,
) -> Unit {
  let (_, y0, _, y1) = layer_bounds(pts)
  let p = [0.0, clamp01(y0), 0.0, clamp01(y1.max(y0 + 0.001))]
  let stops : Array[(Double, Array[Double])] = [
    (0.0, with_alpha(rgb, alpha)),
    (0.55, with_alpha(rgb, alpha * 0.9)),
    (1.0, with_alpha(rgb, alpha * 0.55)),
  ]
  let shadow = Some(mk_shadow(with_alpha(rgb, alpha * 0.8), 0.0, 0.0, 0.006))
  push_linear(lb, id, "reflection", pts, p, stops, "normal", shadow, None)
}

///|
fn add_radial_ellipse(
  lb : LayerBuilder,
  id : String,
  kind : String,
  cx : Double,
  cy : Double,
  rx : Double,
  ry : Double,
  stops : Array[(Double, Array[Double])],
  blend : String,
) -> Unit {
  push_radial(lb, id, kind, [cx, cy, rx, ry], stops, blend)
}

///|
fn add_soft_ellipse(
  lb : LayerBuilder,
  id : String,
  cx : Double,
  cy : Double,
  rx : Double,
  ry : Double,
  rgb : Array[Double],
  alpha : Double,
) -> Unit {
  let stops : Array[(Double, Array[Double])] = [
    (0.0, with_alpha(rgb, alpha)),
    (0.55, with_alpha(rgb, alpha * 0.72)),
    (1.0, with_alpha(rgb, 0.0)),
  ]
  add_radial_ellipse(lb, id, "contact", cx, cy, rx, ry, stops, "normal")
}

///|
fn add_halo(
  lb : LayerBuilder,
  id : String,
  cx : Double,
  cy : Double,
  rx : Double,
  ry : Double,
  rgb : Array[Double],
  alpha : Double,
) -> Unit {
  let stops : Array[(Double, Array[Double])] = [
    (0.0, with_alpha(rgb, alpha)),
    (0.5, with_alpha(rgb, alpha * 0.58)),
    (1.0, with_alpha(rgb, 0.0)),
  ]
  add_radial_ellipse(lb, id, "halo", cx, cy, rx, ry, stops, "screen")
}

///|
fn add_glint(
  lb : LayerBuilder,
  id : String,
  cx : Double,
  cy : Double,
  rx : Double,
  ry : Double,
  rgb : Array[Double],
  alpha : Double,
) -> Unit {
  let stops : Array[(Double, Array[Double])] = [
    (0.0, with_alpha(lighten_color(rgb, 0.16), alpha * 1.05)),
    (0.45, with_alpha(rgb, alpha * 0.5)),
    (1.0, with_alpha(rgb, 0.0)),
  ]
  add_radial_ellipse(lb, id, "glint", cx, cy, rx, ry, stops, "screen")
}

///|
fn add_orb(
  lb : LayerBuilder,
  id : String,
  cx : Double,
  cy : Double,
  rx : Double,
  ry : Double,
  rgb : Array[Double],
  alpha : Double,
) -> Unit {
  let stops : Array[(Double, Array[Double])] = [
    (0.0, with_alpha(lighten_color(rgb, 0.55), alpha)),
    (0.52, with_alpha(lighten_color(rgb, 0.18), alpha)),
    (0.9, with_alpha(rgb, alpha)),
    (1.0, with_alpha(darken_color(rgb, 0.08), alpha)),
  ]
  add_radial_ellipse(lb, id, "orb", cx, cy, rx, ry, stops, "normal")
}

///|
fn circle_radii(radius_h : Double) -> (Double, Double) {
  let r = radius_h.max(0.0006)
  (r * 900.0 / 1600.0, r)
}

///|
fn add_star(
  lb : LayerBuilder,
  id : String,
  cx : Double,
  cy : Double,
  size : Double,
  rgb : Array[Double],
  alpha : Double,
) -> Unit {
  let (rx, ry) = circle_radii(size * 1.15)
  let stops : Array[(Double, Array[Double])] = [
    (0.0, with_alpha(lighten_color(rgb, 0.35), clamp01(alpha))),
    (0.35, with_alpha(rgb, alpha * 0.55)),
    (1.0, with_alpha(rgb, 0.0)),
  ]
  add_radial_ellipse(lb, id, "star", cx, cy, rx, ry, stops, "screen")
}

///|
fn add_firefly_glow(
  lb : LayerBuilder,
  id : String,
  cx : Double,
  cy : Double,
  core_r : Double,
  intensity : Double,
  rgb : Array[Double],
) -> Unit {
  let (rx, ry) = circle_radii(core_r * 4.4)
  let a = clamp01(intensity * 0.16)
  let stops : Array[(Double, Array[Double])] = [
    (0.0, with_alpha(rgb, a * 0.85)),
    (0.42, with_alpha(rgb, a * 0.4)),
    (1.0, with_alpha(rgb, 0.0)),
  ]
  add_radial_ellipse(lb, id, "glow", cx, cy, rx, ry, stops, "screen")
}

///|
fn add_firefly_body(
  lb : LayerBuilder,
  id : String,
  cx : Double,
  cy : Double,
  core_r : Double,
  intensity : Double,
  rgb : Array[Double],
) -> Unit {
  let (rx, ry) = circle_radii(core_r * 1.1)
  let a = clamp01(intensity * 0.95)
  let stops : Array[(Double, Array[Double])] = [
    (0.0, with_alpha(lighten_color(rgb, 0.22), a * 0.85)),
    (0.35, with_alpha(rgb, a * 0.5)),
    (1.0, with_alpha(rgb, 0.0)),
  ]
  add_radial_ellipse(lb, id, "glow", cx, cy, rx, ry, stops, "screen")
}

///|
fn add_firefly_core(
  lb : LayerBuilder,
  id : String,
  cx : Double,
  cy : Double,
  core_r : Double,
  intensity : Double,
  rgb : Array[Double],
) -> Unit {
  let (rx, ry) = circle_radii(core_r * 0.4)
  let a = clamp01(intensity * 0.55)
  let stops : Array[(Double, Array[Double])] = [
    (0.0, with_alpha(lighten_color(rgb, 0.5), clamp01(a + 0.2))),
    (0.55, with_alpha(lighten_color(rgb, 0.25), a)),
    (1.0, with_alpha(rgb, 0.0)),
  ]
  add_radial_ellipse(lb, id, "glow", cx, cy, rx, ry, stops, "screen")
}

///|
fn add_lantern_glow(
  lb : LayerBuilder,
  id : String,
  cx : Double,
  cy : Double,
  rx : Double,
  ry : Double,
  rgb : Array[Double],
  alpha : Double,
) -> Unit {
  let stops : Array[(Double, Array[Double])] = [
    (0.0, with_alpha(rgb, alpha)),
    (0.45, with_alpha(rgb, alpha * 0.5)),
    (1.0, with_alpha(rgb, 0.0)),
  ]
  add_radial_ellipse(lb, id, "glow", cx, cy, rx, ry, stops, "screen")
}

///|
fn add_lantern(
  lb : LayerBuilder,
  id : String,
  cx : Double,
  cy : Double,
  radius_h : Double,
  rgb : Array[Double],
  alpha : Double,
) -> Unit {
  let (rx, ry) = circle_radii(radius_h)
  let stops : Array[(Double, Array[Double])] = [
    (0.0, with_alpha(lighten_color(rgb, 0.35), clamp01(alpha))),
    (0.3, with_alpha(rgb, alpha * 0.75)),
    (0.62, with_alpha(rgb, alpha * 0.22)),
    (1.0, with_alpha(rgb, 0.0)),
  ]
  add_radial_ellipse(lb, id, "lantern", cx, cy, rx, ry, stops, "screen")
}

///|
fn add_cloud_silhouette(
  lb : LayerBuilder,
  id : String,
  pts : Array[Vec2],
  top_rgb : Array[Double],
  mid_rgb : Array[Double],
  bottom_rgb : Array[Double],
  alpha : Double,
) -> Unit {
  let (_, y0, _, y1) = layer_bounds(pts)
  let p = [0.0, clamp01(y0), 0.0, clamp01(y1.max(y0 + 0.001))]
  let stops : Array[(Double, Array[Double])] = [
    (0.0, with_alpha(top_rgb, alpha * 0.94)),
    (0.55, with_alpha(mid_rgb, alpha)),
    (1.0, with_alpha(bottom_rgb, alpha * 0.9)),
  ]
  push_linear(lb, id, "cloud", pts, p, stops, "normal", None, None)
}

///|
fn add_mist_band(
  lb : LayerBuilder,
  id : String,
  pts : Array[Vec2],
  rgb : Array[Double],
  alpha : Double,
) -> Unit {
  let (_, y0, _, y1) = layer_bounds(pts)
  let p = [0.0, clamp01(y0), 0.0, clamp01(y1.max(y0 + 0.001))]
  let stops : Array[(Double, Array[Double])] = [
    (0.0, with_alpha(rgb, alpha * 0.2)),
    (0.34, with_alpha(rgb, alpha * 0.85)),
    (0.68, with_alpha(rgb, alpha)),
    (1.0, with_alpha(rgb, alpha * 0.18)),
  ]
  let shadow = Some(mk_shadow(with_alpha(rgb, alpha * 0.5), 0.0, 0.002, 0.008))
  push_linear(lb, id, "mist", pts, p, stops, "normal", shadow, None)
}

///|
fn add_linear_band(
  lb : LayerBuilder,
  id : String,
  kind : String,
  pts : Array[Vec2],
  p : Array[Double],
  stops : Array[(Double, Array[Double])],
  blend : String,
) -> Unit {
  push_linear(lb, id, kind, pts, p, stops, blend, None, None)
}

///|
fn add_bottom_scrim(
  lb : LayerBuilder,
  pal : Map[String, Array[Double]],
) -> Unit {
  let ink = pal_color(pal, "ink")
  let pts = layer_rect(0.0, 0.87, 1.0, 1.01)
  let stops : Array[(Double, Array[Double])] = [
    (0.0, with_alpha(ink, 0.0)),
    (0.35, with_alpha(ink, 0.035)),
    (0.7, with_alpha(ink, 0.09)),
    (1.0, with_alpha(ink, 0.16)),
  ]
  add_linear_band(
    lb,
    "bottom-scrim",
    "scrim",
    pts,
    [0.0, 0.87, 0.0, 1.01],
    stops,
    "normal",
  )
}

///|
fn add_atmosphere_layers(
  lb : LayerBuilder,
  pal : Map[String, Array[Double]],
) -> Unit {
  let warm = [1.0, 0.941, 0.824]
  let veil_pts = layer_rect(0.0, 0.0, 1.0, 0.58)
  let veil_stops : Array[(Double, Array[Double])] = [
    (0.0, with_alpha(warm, 0.05)),
    (0.55, with_alpha(warm, 0.014)),
    (1.0, with_alpha(warm, 0.0)),
  ]
  add_linear_band(
    lb,
    "warm-veil",
    "veil",
    veil_pts,
    [0.0, 0.0, 0.0, 0.58],
    veil_stops,
    "normal",
  )
  let dark = blend_rgb(pal_color(pal, "ink"), [0.0, 0.0, 0.0], 0.25)
  let vignette_stops : Array[(Double, Array[Double])] = [
    (0.0, with_alpha(dark, 0.0)),
    (0.58, with_alpha(dark, 0.09)),
    (1.0, with_alpha(dark, 0.42)),
  ]
  add_radial_ellipse(
    lb, "vignette", "vignette", 0.5, 0.45, 0.82, 0.82, vignette_stops, "normal",
  )
}

// ---------------------------------------------------------------------------
// JSON encoding for the Canvas host
// ---------------------------------------------------------------------------

///|
fn stops_to_json(stops : Array[(Double, Array[Double])]) -> Json {
  let out : Array[Json] = []
  for stop in stops {
    let entry : Array[Json] = [
      Json::number(stop.0),
      @json.to_json(clamped_rgba(stop.1)),
    ]
    out.push(Json::array(entry))
  }
  Json::array(out)
}

///|
fn paint_to_json(p : Paint) -> Json {
  match p {
    PSolid(c) =>
      Json::object({
        "t": Json::string("solid"),
        "c": @json.to_json(clamped_rgba(c)),
      })
    PLinear(v, s) =>
      Json::object({
        "t": Json::string("linear"),
        "p": @json.to_json(v),
        "s": stops_to_json(s),
      })
    PRadial(e, s) =>
      Json::object({
        "t": Json::string("radial"),
        "e": @json.to_json(e),
        "s": stops_to_json(s),
      })
  }
}

///|
fn paint_base_rgba(p : Paint) -> Array[Double] {
  let color = match p {
    PSolid(c) => c
    PLinear(_, s) =>
      if s.length() > 0 {
        s[s.length() / 2].1
      } else {
        [0.0, 0.0, 0.0, 0.0]
      }
    PRadial(_, s) =>
      if s.length() > 0 {
        s[s.length() / 2].1
      } else {
        [0.0, 0.0, 0.0, 0.0]
      }
  }
  clamped_rgba(color)
}

///|
fn layer_to_json(layer : Layer) -> Json {
  let points : Array[Json] = []
  for p in layer.points {
    let pair : Array[Json] = [
      Json::number(clamp01(p.0)),
      Json::number(clamp01(p.1)),
    ]
    points.push(Json::array(pair))
  }
  let fields : Map[String, Json] = {
    "id": Json::string(layer.id),
    "kind": Json::string(layer.kind),
    "blend": Json::string(layer.blend),
    "points": Json::array(points),
    "fill": @json.to_json(paint_base_rgba(layer.fill)),
    "paint": paint_to_json(layer.fill),
  }
  match layer.shadow {
    Some(sh) =>
      fields["shadow"] = Json::object({
        "c": @json.to_json(clamped_rgba(sh.color)),
        "dx": Json::number(sh.dx),
        "dy": Json::number(sh.dy),
        "blur": Json::number(sh.blur),
      })
    None => ()
  }
  match layer.stroke {
    Some(st) =>
      fields["stroke"] = Json::object({
        "c": @json.to_json(clamped_rgba(st.color)),
        "w": Json::number(st.width),
      })
    None => ()
  }
  Json::object(fields)
}

///|
fn layer_is_subject(layer : Layer) -> Bool {
  layer.id == "sun-disc" ||
  layer.id == "boat-hull" ||
  layer.id == "boat-hull-side" ||
  layer.id == "boat-sail-main" ||
  layer.id == "boat-sail-jib" ||
  layer.id == "boat-mast" ||
  layer.id == "boat-flag"
}

///|
fn layers_focus(layers : Array[Layer]) -> Array[Double] {
  let mut x0 = 1.0
  let mut y0 = 1.0
  let mut x1 = 0.0
  let mut y1 = 0.0
  let mut any = false
  for layer in layers {
    if layer_is_subject(layer) {
      any = true
      for p in layer.points {
        x0 = x0.min(clamp01(p.0))
        y0 = y0.min(clamp01(p.1))
        x1 = x1.max(clamp01(p.0))
        y1 = y1.max(clamp01(p.1))
      }
    }
  }
  if any {
    [x0, y0, x1, y1]
  } else {
    [0.0, 0.0, 1.0, 1.0]
  }
}
