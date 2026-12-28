///|
fn add_shore_layers(
  lb : LayerBuilder,
  vb : ViewBasis,
  pal : Map[String, Array[Double]],
) -> Unit {
  let left_world : Array[Vec3] = [
    (-9.0, 0.05, 4.9),
    (-6.8, 0.55, 3.6),
    (-4.8, 0.62, 2.8),
    (-3.2, 0.58, 3.4),
    (-2.2, 0.35, 4.5),
    (-1.8, 0.0, 5.7),
    (-4.5, -0.05, 7.1),
    (-9.0, 0.0, 6.6),
  ]
  let right_world : Array[Vec3] = [
    (9.0, 0.05, 5.0),
    (6.9, 0.55, 3.7),
    (4.9, 0.66, 2.9),
    (3.3, 0.60, 3.5),
    (2.3, 0.38, 4.6),
    (2.0, 0.0, 5.8),
    (4.7, -0.05, 7.2),
    (9.0, 0.0, 6.7),
  ]
  let left = proj_arr(vb, left_world)
  let right = proj_arr(vb, right_world)
  let ink = pal_color(pal, "ink")
  let shore_rgb = pal_color(pal, "shore")
  add_soft_shadow(
    lb,
    "shore-left-shadow",
    offset_points(left, 0.0, 0.012),
    ink,
    0.28,
  )
  add_paper(lb, "shore-left", left, shore_rgb, 0.995)
  add_soft_shadow(
    lb,
    "shore-right-shadow",
    offset_points(right, 0.0, 0.012),
    ink,
    0.28,
  )
  add_paper(lb, "shore-right", right, shore_rgb, 0.995)
  let left_top : Array[Vec2] = [
    proj(vb, (-7.0, 0.32, 4.6)),
    proj(vb, (-4.7, 0.62, 3.4)),
    proj(vb, (-3.0, 0.55, 3.8)),
    proj(vb, (-2.5, 0.28, 4.8)),
    proj(vb, (-4.4, 0.12, 5.7)),
    proj(vb, (-7.2, 0.16, 5.5)),
  ]
  add_veil(lb, "shore-left-top", left_top, pal_color(pal, "islandTop"), 0.26)
  let right_top : Array[Vec2] = [
    proj(vb, (7.2, 0.32, 4.7)),
    proj(vb, (4.9, 0.66, 3.5)),
    proj(vb, (3.1, 0.58, 3.9)),
    proj(vb, (2.6, 0.30, 4.9)),
    proj(vb, (4.5, 0.12, 5.8)),
    proj(vb, (7.4, 0.16, 5.6)),
  ]
  add_veil(lb, "shore-right-top", right_top, pal_color(pal, "islandTop"), 0.26)
}

///|
fn add_reed_layers(
  lb : LayerBuilder,
  vb : ViewBasis,
  pal : Map[String, Array[Double]],
  id : String,
  cx : Double,
  cz : Double,
  rx : Double,
  rz : Double,
  base_y : Double,
  count : Int32,
  seed : Int32,
) -> Unit {
  for i in 0..<count {
    let t = hash01(seed + i * 29)
    let side = if i % 2 == 0 { 1.0 } else { -1.0 }
    let ang = @math.PI * (0.18 + 0.58 * t) * side
    let px = cx + @math.cos(ang) * rx * 0.42
    let pz = cz + @math.sin(ang) * rz * 0.42
    let floor_y = base_y - 0.025
    let base = proj(vb, (px, floor_y, pz))
    let edge = proj(vb, (px + 0.18, floor_y, pz))
    let w = (edge.0 - base.0).abs().max(0.003)
    add_soft_ellipse(
      lb,
      id + "-tuft-" + i.to_string(),
      base.0,
      base.1 + w * 0.18,
      w * 1.15,
      w * 0.38,
      pal_color(pal, "shore"),
      0.55,
    )
    for blade in 0..<3 {
      let b = blade.to_double()
      let ox = (hash01(seed + i * 41 + blade * 13) - 0.5) * 0.10
      let oz = (hash01(seed + i * 47 + blade * 17) - 0.5) * 0.08
      let h = 0.34 + 0.58 * hash01(seed + 53 + i * 31 + blade * 11)
      let lean = (hash01(seed + 97 + i + blade * 7) - 0.5) * 0.44
      let bb = proj(vb, (px + ox, floor_y, pz + oz))
      let tip = proj(
        vb,
        (px + ox + lean, floor_y + h, pz + oz + 0.04 + b * 0.012),
      )
      let h_screen = (bb.1 - tip.1).abs().max(0.006)
      let half = h_screen * 0.032
      add_flat(
        lb,
        id + "-" + i.to_string() + "-" + blade.to_string(),
        [
          (bb.0 - half, bb.1),
          (bb.0 + half, bb.1),
          (bb.0 + half * 0.45 + (tip.0 - bb.0) * 0.45, tip.1 + h_screen * 0.26),
          tip,
          (bb.0 - half * 0.45 + (tip.0 - bb.0) * 0.45, tip.1 + h_screen * 0.26),
        ],
        pal_color(pal, "reed"),
        0.92,
      )
    }
  }
}

///|
fn add_mist_layers(
  lb : LayerBuilder,
  pal : Map[String, Array[Double]],
  look : Look,
  horizon : Double,
  reduced : Bool,
  sec : Double,
) -> Unit {
  let t = if reduced { 0.0 } else { sec }
  let density = 0.65 + look.fog_density * 10.0
  let layers : Array[(Double, Double, Double, Double, Int32)] = [
    (horizon + 0.045, 0.045, 0.006, 0.17, 1),
    (horizon + 0.130, 0.065, 0.008, 0.11, 2),
    (0.795, 0.070, 0.010, 0.085, 3),
    (0.900, 0.075, 0.012, 0.060, 4),
  ]
  for i, spec in layers {
    let y = spec.0
    let height = spec.1
    let amp = spec.2
    let alpha = clamp01(spec.3 * density)
    let phase = t * (0.16 + i.to_double() * 0.05) + i.to_double() * 1.4
    let pts = wave_band_points(y, height, amp, 8.5 + i.to_double() * 2.0, phase)
    add_mist_band(
      lb,
      "mist-layer-" + i.to_string(),
      pts,
      pal_color(pal, "mist"),
      alpha,
    )
  }
}

///|
fn add_firefly_layers(
  lb : LayerBuilder,
  vb : ViewBasis,
  pal : Map[String, Array[Double]],
  look : Look,
  reduced : Bool,
  sec : Double,
) -> Unit {
  let t = if reduced { 0.0 } else { sec }
  let glow = pal_color(pal, "glow")
  for i, seed in firefly_seeds() {
    let x = seed.x +
      @math.sin(t * 0.55 + seed.phase) * 0.34 +
      @math.sin(t * 0.21 + seed.phase * 2.0) * 0.14
    let y = seed.y + @math.sin(t * 0.73 + seed.phase * 1.7) * 0.17
    let z = seed.z + @math.cos(t * 0.47 + seed.phase) * 0.25
    let pulse = 0.55 + 0.45 * @math.sin(t * 1.9 + seed.phase * 2.3)
    let intensity = look.firefly * pulse * (0.62 + 0.38 * seed.size)
    if intensity > 0.09 {
      let p = proj(vb, (x, y, z))
      if p.0 > -0.05 && p.0 < 1.05 && p.1 > 0.02 && p.1 < 0.98 {
        let core_r = 0.0028 + 0.0038 * seed.size
        if intensity > 0.22 {
          add_firefly_glow(
            lb,
            "firefly-glow-" + i.to_string(),
            p.0,
            p.1,
            core_r,
            intensity,
            glow,
          )
        }
        add_firefly_body(
          lb,
          "firefly-" + i.to_string(),
          p.0,
          p.1,
          core_r,
          intensity,
          glow,
        )
        if intensity > 0.55 {
          add_firefly_core(
            lb,
            "firefly-core-" + i.to_string(),
            p.0,
            p.1,
            core_r,
            intensity,
            pal_color(pal, "paper"),
          )
        }
      }
    }
  }
}

///|
fn add_bottom_vignette(
  lb : LayerBuilder,
  pal : Map[String, Array[Double]],
) -> Unit {
  add_bottom_scrim(lb, pal)
}
