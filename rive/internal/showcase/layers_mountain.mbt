///|
fn ridge_polygon(
  vb : ViewBasis,
  ridge : Array[Vec3],
  bottom_y : Double,
  bottom_z : Double,
) -> Array[Vec2] {
  let pts : Array[Vec2] = []
  for p in ridge {
    pts.push(proj(vb, p))
  }
  for i = ridge.length() - 1; i >= 0; i = i - 1 {
    let p = ridge[i]
    pts.push(proj(vb, (p.0, bottom_y, bottom_z)))
  }
  pts
}

///|
fn add_ridge_layers(
  lb : LayerBuilder,
  id : String,
  vb : ViewBasis,
  pal : Map[String, Array[Double]],
  ridge : Array[Vec3],
  bottom_y : Double,
  bottom_z : Double,
  color_key : String,
) -> Unit {
  let poly = ridge_polygon(vb, ridge, bottom_y, bottom_z)
  let base = pal_color(pal, color_key)
  let ink = pal_color(pal, "ink")
  add_soft_shadow(
    lb,
    id + "-shadow",
    offset_points(poly, 0.010, 0.020),
    ink,
    0.20,
  )
  add_flat(
    lb,
    id + "-edge",
    offset_points(poly, 0.0045, 0.0095),
    blend_rgb(base, ink, 0.58),
    0.92,
  )
  add_paper(lb, id + "-face", poly, base, 0.99)
  let step = 3
  let mut facet = 0
  let mut i = 0
  let n = ridge.length()
  while i + step < n {
    let pts : Array[Vec2] = []
    for k in i..<=(i + step) {
      let p = ridge[k]
      pts.push(proj(vb, (p.0, p.1, p.2 + 0.01)))
    }
    for k = i + step; k >= i; k = k - 1 {
      let p = ridge[k]
      let mid_y = bottom_y + (p.1 - bottom_y) * 0.52
      pts.push(proj(vb, (p.0, mid_y, p.2 - 0.04)))
    }
    if facet % 2 == 0 {
      add_veil(
        lb,
        id + "-facet-" + facet.to_string(),
        pts,
        blend_rgb(base, ink, 0.28),
        0.20,
      )
    } else {
      let light = blend_rgb(base, pal_color(pal, "paper"), 0.32)
      add_veil(lb, id + "-facet-" + facet.to_string(), pts, light, 0.18)
    }
    facet += 1
    i += step
  }
  let lower : Array[Vec2] = []
  for p in ridge {
    let q = (p.0, p.1 * 0.42 - 0.34, p.2)
    lower.push(proj(vb, q))
  }
  for i = ridge.length() - 1; i >= 0; i = i - 1 {
    let p = ridge[i]
    lower.push(proj(vb, (p.0, bottom_y, bottom_z)))
  }
  add_veil(lb, id + "-depth", lower, blend_rgb(ink, base, 0.35), 0.24)
}

///|
fn add_snow_layers(
  lb : LayerBuilder,
  id : String,
  vb : ViewBasis,
  pal : Map[String, Array[Double]],
  ridge : Array[Vec3],
  threshold : Double,
  drop : Double,
) -> Unit {
  let n = ridge.length()
  let mut i = 0
  let mut cap_index = 0
  while i < n {
    if ridge[i].1 <= threshold {
      i += 1
      continue
    }
    let start = if i > 0 { i - 1 } else { 0 }
    let mut end = i
    while end + 1 < n && ridge[end + 1].1 > threshold {
      end += 1
    }
    let stop = if end + 1 < n { end + 1 } else { end }
    let mut peak = threshold
    for k in start..<=stop {
      peak = peak.max(ridge[k].1)
    }
    let depth_scale = clamp01((peak - threshold) / 2.4)
    let cap_depth = drop * (0.62 + 0.52 * depth_scale)
    let mid_x = (ridge[start].0 + ridge[stop].0) * 0.5
    let pts : Array[Vec2] = []
    for k in start..<=stop {
      let p = ridge[k]
      pts.push(proj(vb, (p.0, p.1, p.2 + 0.05)))
    }
    for k = stop; k >= start; k = k - 1 {
      let p = ridge[k]
      let local_ratio = clamp01(
        (p.1 - (threshold - 0.7)) / (peak - (threshold - 0.7)).max(0.2),
      )
      let jag = 0.20 *
        @math.sin(k.to_double() * 2.3 + cap_index.to_double() * 1.7)
      let snow_y = (threshold -
      0.34 -
      cap_depth * (0.32 + 0.68 * local_ratio) +
      jag).min(p.1 - 0.10)
      let inset = if k == start || k == stop { 0.55 } else { 0.08 }
      let x = p.0 + (if p.0 < mid_x { inset } else { -inset })
      pts.push(proj(vb, (x, snow_y, p.2 + 0.05)))
    }
    add_paper(
      lb,
      id + "-cap-" + cap_index.to_string(),
      pts,
      pal_color(pal, "snow"),
      0.94,
    )
    cap_index += 1
    i = end + 1
  }
}

///|
fn fir_screen_points(
  bx : Double,
  by : Double,
  h : Double,
  wr : Double,
) -> Array[Vec2] {
  let shape : Array[Vec2] = [
    (-0.06, 0.0),
    (-0.45, -0.06),
    (-0.11, -0.36),
    (-0.38, -0.24),
    (-0.09, -0.54),
    (-0.30, -0.40),
    (-0.07, -0.69),
    (-0.20, -0.57),
    (0.0, -1.0),
    (0.20, -0.57),
    (0.07, -0.69),
    (0.30, -0.40),
    (0.09, -0.54),
    (0.38, -0.24),
    (0.11, -0.36),
    (0.45, -0.06),
    (0.06, 0.0),
  ]
  let out : Array[Vec2] = []
  for p in shape {
    out.push((bx + p.0 * h * wr, by + p.1 * h))
  }
  out
}

///|
fn add_fir_layers_filtered(
  lb : LayerBuilder,
  vb : ViewBasis,
  pal : Map[String, Array[Double]],
  prefix : String,
  min_shade : Double,
  max_shade : Double,
) -> Unit {
  for i, f in fir_instances() {
    if f.shade >= min_shade && f.shade < max_shade {
      let base = proj(vb, (f.x, f.y, f.z))
      let top = proj(vb, (f.x, f.y + f.height, f.z))
      let h = base.1 - top.1
      if h > 0.02 {
        let is_fore = prefix.has_prefix("fir-fore")
        let by = base.1 + (if is_fore { h * 0.025 } else { 0.0 })
        let wr = 0.95 * f.width / f.height
        if is_fore {
          add_soft_ellipse(
            lb,
            prefix + "-root-" + i.to_string(),
            base.0,
            by,
            h * 0.15,
            h * 0.036,
            pal_color(pal, "shore"),
            0.62,
          )
        }
        let pts = fir_screen_points(base.0, by, h, wr)
        add_paper(
          lb,
          prefix + "-" + i.to_string(),
          pts,
          tree_layer_color(pal, f.shade),
          1.0,
        )
      }
    }
  }
}
