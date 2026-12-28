///|
fn polygon_x_span_at(pts : Array[Vec2], y : Double) -> (Double, Double) {
  let xs : Array[Double] = []
  let n = pts.length()
  for i in 0..<n {
    let a = pts[i]
    let b = pts[(i + 1) % n]
    let lo_y = a.1.min(b.1)
    let hi_y = a.1.max(b.1)
    if y >= lo_y && y <= hi_y {
      let dy = b.1 - a.1
      if dy.abs() < 1.0e-6 {
        xs.push(a.0)
        xs.push(b.0)
      } else {
        let t = (y - a.1) / dy
        xs.push(a.0 + (b.0 - a.0) * t)
      }
    }
  }
  if xs.length() == 0 {
    return (0.5, 0.5)
  }
  let mut lo = xs[0]
  let mut hi = xs[0]
  for x in xs {
    lo = lo.min(x)
    hi = hi.max(x)
  }
  (lo, hi)
}

///|
fn reflection_band_points(
  left_top : Double,
  right_top : Double,
  left_bottom : Double,
  right_bottom : Double,
  y_top : Double,
  y_bottom : Double,
  phase : Double,
  amp_y : Double,
) -> Array[Vec2] {
  let pts : Array[Vec2] = []
  let samples = 4
  let shear_top = @math.sin(y_top * 90.0 + phase) * 0.0030
  let shear_bottom = @math.sin(y_bottom * 90.0 + phase + 1.1) * 0.0040
  for i in 0..<samples {
    let f = i.to_double() / (samples - 1).to_double()
    let x = left_top + (right_top - left_top) * f + shear_top
    let y = y_top + @math.sin(f * 5.4 + phase) * amp_y
    pts.push((x, y))
  }
  for i in 0..<samples {
    let j = samples - 1 - i
    let f = j.to_double() / (samples - 1).to_double()
    let x = left_bottom + (right_bottom - left_bottom) * f + shear_bottom
    let y = y_bottom + @math.sin(f * 5.4 + phase + 0.8) * amp_y
    pts.push((x, y))
  }
  pts
}

///|
fn add_wavy_reflection(
  lb : LayerBuilder,
  id : String,
  poly : Array[Vec2],
  rgb : Array[Double],
  alpha : Double,
  bands : Int32,
  seed : Double,
) -> Unit {
  let (_, y0, _, y1) = layer_bounds(poly)
  let span = y1 - y0
  if span < 0.014 || bands < 2 {
    add_reflection(lb, id, poly, rgb, alpha)
    return
  }
  for k in 0..<bands {
    let t0 = k.to_double() / bands.to_double()
    let t1 = (k + 1).to_double() / bands.to_double()
    let gap = 0.0014 + 0.0022 * t0
    let ya = clamp01(y0 + span * t0 + (if k == 0 { 0.0 } else { gap * 0.45 }))
    let yb = clamp01(y0 + span * t1 - gap)
    if yb - ya > 0.0012 {
      let (la0, ra0) = polygon_x_span_at(poly, ya + 0.0002)
      let (la1, ra1) = polygon_x_span_at(poly, yb - 0.0002)
      let taper = 1.0 - 0.08 * t0
      let mx0 = (la0 + ra0) * 0.5
      let mx1 = (la1 + ra1) * 0.5
      let lt = mx0 + (la0 - mx0) * taper
      let rt = mx0 + (ra0 - mx0) * taper
      let lbm = mx1 + (la1 - mx1) * taper
      let rbm = mx1 + (ra1 - mx1) * taper
      let amp_y = 0.0011 + 0.0020 * t0
      let pts = reflection_band_points(
        lt,
        rt,
        lbm,
        rbm,
        ya,
        yb,
        seed + k.to_double() * 1.61,
        amp_y,
      )
      let fall = 1.0 - 0.72 * t0
      let band_alpha = clamp01(alpha * fall)
      let stops : Array[(Double, Array[Double])] = [
        (0.0, with_alpha(rgb, band_alpha)),
        (1.0, with_alpha(rgb, band_alpha * 0.78)),
      ]
      push_linear(
        lb,
        id + "-" + k.to_string(),
        "reflection",
        pts,
        [0.0, ya, 0.0, yb.max(ya + 0.001)],
        stops,
        "normal",
        None,
        None,
      )
    }
  }
}

///|
fn add_boat_reflection_layers(
  lb : LayerBuilder,
  vb : ViewBasis,
  pal : Map[String, Array[Double]],
  pose : BoatPose,
  look : Look,
) -> Unit {
  let refl = clamp01(0.55 + 0.45 * look.reflection)
  let center = proj(vb, boat_local_point((0.10, 0.0, 0.0), pose))
  let edge = proj(vb, boat_local_point((1.20, 0.0, 0.0), pose))
  let w = (edge.0 - center.0).abs().max(0.012)
  add_soft_ellipse(
    lb,
    "boat-water-contact",
    center.0,
    center.1 + w * 0.10,
    w * 1.12,
    w * 0.24,
    pal_color(pal, "ink"),
    0.34,
  )
  add_soft_ellipse(
    lb,
    "boat-water-contact-warm",
    center.0,
    center.1 + w * 0.04,
    w * 0.86,
    w * 0.11,
    pal_color(pal, "waterDeep"),
    0.46,
  )
  let mirror = fn(p : Vec3) -> Vec3 { (p.0, -p.1, p.2) }
  let pA = proj(vb, mirror(boat_local_point((0.12, 2.96, 0.03), pose)))
  let pB = proj(vb, mirror(boat_local_point((0.12, 0.55, 0.03), pose)))
  let pC = proj(vb, mirror(boat_local_point((-1.14, 0.72, 0.03), pose)))
  let sA = proj(vb, mirror(boat_local_point((0.12, 2.42, 0.04), pose)))
  let sB = proj(vb, mirror(boat_local_point((0.12, 0.52, 0.04), pose)))
  let sC = proj(vb, mirror(boat_local_point((1.02, 0.56, 0.04), pose)))
  // Thin waterline light ribbons bridge the hull and the sail reflection.
  let refl_top = pB.1.min(pC.1).min(sB.1).min(sC.1)
  let gap = (refl_top - center.1).max(0.0)
  let shimmer_rgb = blend_rgb(
    pal_color(pal, "sail"),
    pal_color(pal, "waterShallow"),
    0.55,
  )
  if gap > 0.004 {
    for k in 0..<3 {
      let f = 0.24 + 0.25 * k.to_double()
      let y = center.1 + gap * f
      let rx = w * (0.94 - 0.16 * k.to_double())
      let ry = 0.0026 + 0.0012 * k.to_double() + w * 0.012
      let a = clamp01((0.17 - 0.035 * k.to_double()) * refl)
      let stops : Array[(Double, Array[Double])] = [
        (0.0, with_alpha(shimmer_rgb, a)),
        (0.5, with_alpha(shimmer_rgb, a * 0.55)),
        (1.0, with_alpha(shimmer_rgb, 0.0)),
      ]
      add_radial_ellipse(
        lb,
        "boat-shimmer-" + k.to_string(),
        "glint",
        center.0,
        y,
        rx,
        ry,
        stops,
        "screen",
      )
    }
  }
  add_wavy_reflection(
    lb,
    "boat-reflection-sail",
    [pA, pC, pB],
    pal_color(pal, "sail"),
    0.28 * refl,
    6,
    0.5,
  )
  add_wavy_reflection(
    lb,
    "boat-reflection-jib",
    [sA, sC, sB],
    pal_color(pal, "sailSmall"),
    0.23 * refl,
    5,
    1.7,
  )
  let hull_pts : Array[Vec3] = [
    (-1.10, 0.12, 0.20),
    (-0.65, 0.04, 0.38),
    (0.0, 0.02, 0.46),
    (0.55, 0.06, 0.38),
    (1.05, 0.12, 0.24),
    (1.48, 0.16, 0.02),
    (0.55, -0.06, 0.38),
    (0.0, -0.10, 0.46),
    (-0.65, -0.08, 0.38),
  ]
  let hp : Array[Vec2] = []
  for p in hull_pts {
    hp.push(proj(vb, mirror(boat_local_point(p, pose))))
  }
  add_wavy_reflection(
    lb,
    "boat-reflection-hull",
    hp,
    pal_color(pal, "hull"),
    0.34 * refl,
    4,
    2.9,
  )
}

///|
fn add_boat_layers(
  lb : LayerBuilder,
  vb : ViewBasis,
  pal : Map[String, Array[Double]],
  pose : BoatPose,
) -> Unit {
  let sections : Array[(Double, Double, Double, Double)] = [
    (-1.10, 0.20, 0.24, -0.02),
    (-0.65, 0.38, 0.24, -0.13),
    (0.00, 0.46, 0.23, -0.16),
    (0.55, 0.38, 0.26, -0.12),
    (1.05, 0.24, 0.30, -0.02),
    (1.48, 0.015, 0.34, 0.16),
  ]
  let top_l : Array[Vec2] = []
  let top_r : Array[Vec2] = []
  for s in sections {
    top_l.push(proj(vb, boat_local_point((s.0, s.2, -s.1), pose)))
    top_r.push(proj(vb, boat_local_point((s.0, s.2, s.1), pose)))
  }
  let hull_poly : Array[Vec2] = []
  for p in top_l {
    hull_poly.push(p)
  }
  for i = top_r.length() - 1; i >= 0; i = i - 1 {
    hull_poly.push(top_r[i])
  }
  // Hull side extends down to the keel, drawn as a dark paper card first.
  let keel : Array[Vec2] = []
  for s in sections {
    keel.push(proj(vb, boat_local_point((s.0, s.3, 0.0), pose)))
  }
  let side : Array[Vec2] = []
  for p in top_r {
    side.push(p)
  }
  for i = keel.length() - 1; i >= 0; i = i - 1 {
    side.push(keel[i])
  }
  add_paper(lb, "boat-hull-side", side, pal_color(pal, "hullDark"), 0.98)
  add_paper(lb, "boat-hull", hull_poly, pal_color(pal, "hull"), 0.98)
  add_veil(lb, "boat-deck", hull_poly, pal_color(pal, "deck"), 0.42)
  let cockpit : Array[Vec2] = [
    proj(vb, boat_local_point((-0.50, 0.253, -0.16), pose)),
    proj(vb, boat_local_point((0.24, 0.253, -0.18), pose)),
    proj(vb, boat_local_point((0.30, 0.253, 0.15), pose)),
    proj(vb, boat_local_point((-0.46, 0.253, 0.14), pose)),
  ]
  add_veil(lb, "boat-cockpit", cockpit, pal_color(pal, "hullDark"), 0.72)
  let aMain = proj(vb, boat_local_point((0.12, 2.96, 0.03), pose))
  let bMain = proj(vb, boat_local_point((0.12, 0.55, 0.03), pose))
  let cMain = proj(vb, boat_local_point((-1.14, 0.72, 0.03), pose))
  let m1 = proj(vb, boat_local_point((-0.28, 2.22, 0.14), pose))
  let m2 = proj(vb, boat_local_point((-0.72, 1.40, 0.22), pose))
  add_paper(
    lb,
    "boat-sail-main",
    [aMain, m1, m2, cMain, bMain],
    pal_color(pal, "sail"),
    0.98,
  )
  let shade_mid = proj(vb, boat_local_point((-0.48, 1.22, 0.20), pose))
  add_veil(
    lb,
    "boat-sail-shade",
    [bMain, cMain, shade_mid],
    pal_color(pal, "sailShade"),
    0.26,
  )
  let sA = proj(vb, boat_local_point((0.12, 2.42, 0.04), pose))
  let sB = proj(vb, boat_local_point((0.12, 0.52, 0.04), pose))
  let sC = proj(vb, boat_local_point((1.02, 0.56, 0.04), pose))
  let sM = proj(vb, boat_local_point((0.62, 1.34, 0.17), pose))
  add_paper(
    lb,
    "boat-sail-jib",
    [sA, sC, sB, sM],
    pal_color(pal, "sailSmall"),
    0.97,
  )
  let mast_base = proj(vb, boat_local_point((0.12, 0.22, 0.0), pose))
  let mast_top = proj(vb, boat_local_point((0.12, 3.18, 0.0), pose))
  add_flat(
    lb,
    "boat-mast",
    line_polygon(mast_base, mast_top, 0.0048),
    pal_color(pal, "mast"),
    0.98,
  )
  let boom_a = proj(vb, boat_local_point((-1.14, 0.69, 0.02), pose))
  let boom_b = proj(vb, boat_local_point((0.18, 0.69, 0.02), pose))
  add_flat(
    lb,
    "boat-boom",
    line_polygon(boom_a, boom_b, 0.0036),
    pal_color(pal, "mast"),
    0.94,
  )
  let flag_pts : Array[Vec3] = [
    (0.12, 3.13, 0.02),
    (-0.12, 3.11, 0.08),
    (-0.38, 3.08, 0.10),
    (-0.56, 3.04, 0.07),
    (-0.38, 2.99, 0.10),
    (-0.12, 2.99, 0.08),
    (0.12, 2.99, 0.02),
  ]
  let fp : Array[Vec2] = []
  for p in flag_pts {
    fp.push(proj(vb, boat_local_point(p, pose)))
  }
  add_paper(lb, "boat-flag", fp, pal_color(pal, "flag"), 0.92)
  let lamps : Array[Vec3] = [
    (-0.60, 0.47, 0.31),
    (0.05, 0.48, 0.40),
    (0.62, 0.45, 0.30),
  ]
  for i, lp in lamps {
    let p = proj(vb, boat_local_point(lp, pose))
    add_lantern_glow(
      lb,
      "boat-lamp-glow-" + i.to_string(),
      p.0,
      p.1,
      0.022,
      0.018,
      pal_color(pal, "lantern"),
      0.24,
    )
    add_lantern(
      lb,
      "boat-lamp-" + i.to_string(),
      p.0,
      p.1,
      0.0065,
      pal_color(pal, "lantern"),
      0.98,
    )
  }
}
