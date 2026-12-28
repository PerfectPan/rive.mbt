///|
fn wave_band_points(
  y0 : Double,
  height : Double,
  amp : Double,
  freq : Double,
  phase : Double,
) -> Array[Vec2] {
  let pts : Array[Vec2] = []
  let steps = 10
  for i in 0..<steps {
    let x = i.to_double() / steps.to_double()
    let wave = @math.sin(x * freq + phase) * amp
    pts.push((x, y0 + wave))
  }
  for i = steps - 1; i >= 0; i = i - 1 {
    let x = i.to_double() / steps.to_double()
    let wave = @math.sin(x * freq + phase + 0.8) * amp * 0.8
    pts.push((x, y0 + height + wave))
  }
  pts
}

///|
fn add_water_layers(
  lb : LayerBuilder,
  vb : ViewBasis,
  pal : Map[String, Array[Double]],
  look : Look,
  horizon : Double,
  reduced : Bool,
  sec : Double,
) -> Unit {
  let t = if reduced { 0.0 } else { sec }
  let water_top = horizon - 0.004
  let shallow = pal_color(pal, "waterShallow")
  let deep = pal_color(pal, "waterDeep")
  let lake_pts = layer_rect(0.0, water_top, 1.0, 1.008)
  let lake_stops : Array[(Double, Array[Double])] = [
    (0.0, with_alpha(shallow, 1.0)),
    (0.55, with_alpha(blend_rgb(shallow, deep, 0.55), 1.0)),
    (1.0, with_alpha(deep, 1.0)),
  ]
  add_linear_band(
    lb,
    "lake",
    "lake",
    lake_pts,
    [0.0, water_top, 0.0, 1.008],
    lake_stops,
    "normal",
  )
  let horizon_rgb = pal_color(pal, "horizonGlow")
  let glow_pts = layer_rect(0.0, water_top, 1.0, water_top + 0.022)
  let glow_stops : Array[(Double, Array[Double])] = [
    (0.0, with_alpha(horizon_rgb, 0.04)),
    (0.4, with_alpha(horizon_rgb, 0.20)),
    (1.0, with_alpha(horizon_rgb, 0.04)),
  ]
  add_linear_band(
    lb,
    "lake-horizon-glow",
    "glow",
    glow_pts,
    [0.0, water_top, 0.0, water_top + 0.022],
    glow_stops,
    "screen",
  )
  let refl_colors = ["ridgeFar", "ridgeMid", "ridgeNear"]
  for i in 0..<3 {
    let y = horizon + 0.014 + i.to_double() * 0.017
    let pts = wave_band_points(
      y,
      0.012 + i.to_double() * 0.004,
      0.0035,
      14.0 + i.to_double() * 3.0,
      t * 0.25 + i.to_double(),
    )
    add_reflection(
      lb,
      "lake-ridge-reflection-" + i.to_string(),
      pts,
      pal_color(pal, refl_colors[i]),
      0.14,
    )
  }
  let foam = blend_rgb(
    pal_color(pal, "waterShallow"),
    pal_color(pal, "paper"),
    0.58,
  )
  for i in 0..<26 {
    let tpos = hash01(i * 17 + 3)
    let y = horizon + 0.022 + tpos * tpos.max(0.15) * (1.0 - horizon - 0.03)
    let base_x = hash01(i * 29 + 7)
    let drift = @math.sin(t * 0.35 + i.to_double() * 0.9) * 0.012
    let x = base_x + (if reduced { 0.0 } else { drift })
    let rx = 0.026 + hash01(i * 11 + 5) * 0.085
    let ry = 0.0018 + hash01(i * 19 + 2) * 0.0028
    let alpha = 0.055 + hash01(i * 23 + 4) * 0.13
    add_glint(lb, "lake-wave-" + i.to_string(), x, y, rx, ry, foam, alpha)
  }
  let sun_screen = proj(vb, look.sun)
  let glitter = pal_color(pal, "sun")
  let strength = 0.20 + 0.48 * look.reflection
  for i in 0..<16 {
    let ti = i.to_double() / 15.0
    let y = horizon + 0.014 + @math.pow(ti, 1.25) * (0.955 - horizon)
    let pulse = @math.sin(t * 1.1 + i.to_double() * 1.7) * 0.010
    let jitter = (hash01(i * 31 + 9) - 0.5) * 0.020
    let x = sun_screen.0 + (if reduced { jitter } else { pulse + jitter })
    let rx = (0.018 + 0.060 * @math.sin(@math.PI * (0.12 + 0.78 * ti))) *
      (0.85 + 0.35 * look.reflection)
    let ry = 0.0022 + 0.0026 * ti
    let alpha = strength *
      (1.0 - 0.45 * ti) *
      (0.75 + 0.25 * hash01(i * 13 + 1))
    add_glint(lb, "lake-glitter-" + i.to_string(), x, y, rx, ry, glitter, alpha)
  }
}
