///|
fn add_sky_layers(
  lb : LayerBuilder,
  vb : ViewBasis,
  pal : Map[String, Array[Double]],
  look : Look,
) -> Double {
  let horizon = proj(vb, (0.0, 0.0, -60.0)).1
  let mid_y = horizon * 0.55
  let bottom = horizon + 0.015
  let pts = layer_rect(0.0, 0.0, 1.0, bottom)
  let stops : Array[(Double, Array[Double])] = [
    (0.0, with_alpha(pal_color(pal, "skyTop"), 1.0)),
    (
      clamp01(mid_y / bottom.max(0.001)),
      with_alpha(pal_color(pal, "skyMid"), 1.0),
    ),
    (1.0, with_alpha(pal_color(pal, "skyHorizon"), 1.0)),
  ]
  add_linear_band(
    lb,
    "sky",
    "sky",
    pts,
    [0.0, 0.0, 0.0, bottom],
    stops,
    "normal",
  )
  add_halo(
    lb,
    "horizon-glow",
    0.5,
    horizon + 0.01,
    0.62,
    0.10,
    pal_color(pal, "horizonGlow"),
    0.24,
  )
  if look.star > 0.02 {
    for i in 0..<34 {
      let x = 0.04 + hash01(i * 3 + 1) * 0.92
      let y = 0.025 + hash01(i * 7 + 5) * (horizon - 0.09).max(0.05)
      let s = 0.0014 + hash01(i * 13 + 9) * 0.0026
      let alpha = look.star * (0.22 + 0.78 * hash01(i * 5 + 4))
      if alpha > 0.025 {
        add_star(lb, "star-\{i}", x, y, s, pal_color(pal, "star"), alpha)
      }
    }
  }
  horizon
}

///|
fn add_sun_layers(
  lb : LayerBuilder,
  vb : ViewBasis,
  pal : Map[String, Array[Double]],
  look : Look,
) -> Unit {
  let center = proj(vb, look.sun)
  let top = proj(vb, (look.sun.0, look.sun.1 + look.sun_radius, look.sun.2))
  let ry = (center.1 - top.1).abs().max(0.035)
  let rx = ry / vb.aspect
  let halo_rgb = pal_color(pal, "sunHalo")
  add_halo(
    lb,
    "sun-bloom-wide",
    center.0,
    center.1,
    rx * 11.0,
    ry * 11.0,
    halo_rgb,
    0.030,
  )
  let halo_scales : Array[Double] = [6.5, 4.5, 3.0, 1.85]
  let halo_alpha : Array[Double] = [0.055, 0.085, 0.12, 0.17]
  for i in 0..<4 {
    let s = halo_scales[i]
    add_halo(
      lb,
      "sun-halo-\{i}",
      center.0,
      center.1,
      rx * s,
      ry * s,
      halo_rgb,
      halo_alpha[i],
    )
  }
  add_orb(
    lb,
    "sun-disc",
    center.0,
    center.1,
    rx,
    ry,
    pal_color(pal, "sun"),
    0.98,
  )
  let core_rgb = blend_rgb(pal_color(pal, "sun"), pal_color(pal, "paper"), 0.45)
  let core_stops : Array[(Double, Array[Double])] = [
    (0.0, with_alpha(core_rgb, 0.32)),
    (0.55, with_alpha(core_rgb, 0.18)),
    (1.0, with_alpha(core_rgb, 0.0)),
  ]
  add_radial_ellipse(
    lb,
    "sun-core",
    "glow",
    center.0,
    center.1,
    rx * 0.74,
    ry * 0.74,
    core_stops,
    "screen",
  )
  if look.star > 0.4 {
    let shade = pal_color(pal, "cloudShade")
    add_flat(
      lb,
      "moon-crater-0",
      layer_ellipse(
        center.0 - rx * 0.24,
        center.1 - ry * 0.10,
        rx * 0.19,
        ry * 0.16,
        18,
      ),
      shade,
      0.13,
    )
    add_flat(
      lb,
      "moon-crater-1",
      layer_ellipse(
        center.0 + rx * 0.22,
        center.1 + ry * 0.20,
        rx * 0.13,
        ry * 0.12,
        16,
      ),
      shade,
      0.11,
    )
    add_flat(
      lb,
      "moon-crater-2",
      layer_ellipse(
        center.0 + rx * 0.08,
        center.1 - ry * 0.34,
        rx * 0.09,
        ry * 0.08,
        14,
      ),
      shade,
      0.10,
    )
  }
}

///|
fn cloud_outline(
  cx : Double,
  cy : Double,
  hw : Double,
  aspect : Double,
) -> Array[Vec2] {
  let unit = hw * aspect
  let lobes : Array[(Double, Double, Double)] = [
    (-0.68, -0.02, 0.20),
    (-0.38, -0.18, 0.26),
    (-0.04, -0.32, 0.33),
    (0.32, -0.22, 0.28),
    (0.66, -0.06, 0.22),
  ]
  let pts : Array[Vec2] = []
  let n = 26
  for i in 0..<n {
    let t = i.to_double() / (n - 1).to_double()
    let x = -0.86 + 1.72 * t
    let mut top = 0.05
    for lobe in lobes {
      let dx = x - lobe.0
      let r = lobe.2
      let d2 = r * r - dx * dx
      if d2 > 0.0 {
        let h = lobe.1 - d2.sqrt()
        if h < top {
          top = h
        }
      }
    }
    pts.push((cx + x * hw, cy + (top + 0.20) * unit))
  }
  let m = 7
  for i = 1; i < m; i = i + 1 {
    let t = i.to_double() / (m - 1).to_double()
    let x = 0.86 - 1.72 * t
    let base = 0.02 + 0.04 * (x * x)
    pts.push((cx + x * hw, cy + (base + 0.20) * unit))
  }
  pts
}

///|
fn add_cloud_layers(
  lb : LayerBuilder,
  vb : ViewBasis,
  pal : Map[String, Array[Double]],
  look : Look,
  reduced : Bool,
  sec : Double,
) -> Unit {
  let t = if reduced { 0.0 } else { sec }
  let mode_scale = clamp01(look.cloud_opacity / 0.82)
  let cloud_rgb = pal_color(pal, "cloud")
  let shade_rgb = pal_color(pal, "cloudShade")
  let top_rgb = blend_rgb(cloud_rgb, pal_color(pal, "paper"), 0.35)
  let bottom_rgb = blend_rgb(cloud_rgb, shade_rgb, 0.85)
  for i, c in cloud_instances() {
    let drift = @math.sin(t * (0.035 + c.speed * 0.35) + c.phase) * 1.4
    let bob = @math.sin(t * 0.11 + c.phase * 1.3) * 0.16
    let x = c.x + (if reduced { 0.0 } else { drift })
    let y = c.y + (if reduced { 0.0 } else { bob })
    let center = proj(vb, (x, y, c.z))
    let edge = proj(vb, (x + c.scale_x * 0.5, y, c.z))
    let dx = (edge.0 - center.0).abs()
    if dx > 0.001 {
      let hw = dx * 2.2
      let opacity = clamp01(c.opacity * mode_scale)
      let pts = cloud_outline(center.0, center.1, hw, vb.aspect)
      add_cloud_silhouette(
        lb,
        "cloud-\{i}",
        pts,
        top_rgb,
        cloud_rgb,
        bottom_rgb,
        opacity,
      )
    }
  }
}

///|
fn add_bird_layers(
  lb : LayerBuilder,
  vb : ViewBasis,
  pal : Map[String, Array[Double]],
  reduced : Bool,
  sec : Double,
) -> Unit {
  let base : Array[(Double, Double, Double, Double)] = [
    (-4.6, 6.5, -12.5, 0.38),
    (-3.7, 6.85, -13.0, 0.34),
    (-2.7, 6.35, -12.0, 0.36),
    (-1.4, 7.05, -14.0, 0.42),
    (0.2, 6.6, -13.0, 0.40),
    (1.5, 7.2, -15.0, 0.36),
    (2.8, 6.7, -13.5, 0.34),
    (4.0, 7.3, -16.0, 0.31),
    (1.0, 5.9, -10.5, 0.44),
  ]
  let t = if reduced { 0.0 } else { sec }
  for i, b in base {
    let phase = i.to_double() * 1.17
    let x = b.0 + @math.sin(t * 0.16 + phase) * 0.95
    let y = b.1 + @math.sin(t * 0.50 + phase * 1.4) * 0.16
    let z = b.2 + @math.cos(t * 0.11 + phase) * 0.50
    let yaw = 0.18 * @math.sin(t * 0.22 + phase * 0.7)
    let flap = @math.sin(t * 5.2 + phase * 2.2) * 0.58
    let s = b.3
    let lift = @math.sin(flap) * 0.26 * s
    let front = rotate_y((0.0, 0.0, 0.16 * s), yaw)
    let tail = rotate_y((0.0, 0.0, -0.16 * s), yaw)
    let left = rotate_y((-0.62 * s, lift, -0.06 * s), yaw)
    let right = rotate_y((0.62 * s, lift, -0.06 * s), yaw)
    let c = (x, y, z)
    let pf = proj(vb, vadd(c, front))
    let pt = proj(vb, vadd(c, tail))
    let pl = proj(vb, vadd(c, left))
    let pr = proj(vb, vadd(c, right))
    let bird_rgb = pal_color(pal, "bird")
    add_flat(lb, "bird-\{i}-l", [pf, pl, pt], bird_rgb, 0.88)
    add_flat(lb, "bird-\{i}-r", [pf, pt, pr], bird_rgb, 0.88)
  }
}
