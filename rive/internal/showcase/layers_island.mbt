///|
fn island_ring_points(
  vb : ViewBasis,
  cx : Double,
  cz : Double,
  rx : Double,
  rz : Double,
  y : Double,
  scale : Double,
  seed : Int32,
  sides : Int32,
) -> Array[Vec2] {
  let pts : Array[Vec2] = []
  for i in 0..<sides {
    let a = 2.0 * @math.PI * i.to_double() / sides.to_double()
    let jitter = 0.80 + 0.34 * hash01(seed + i * 13 + (scale * 100.0).to_int())
    pts.push(
      proj(
        vb,
        (
          cx + @math.cos(a) * rx * scale * jitter,
          y,
          cz + @math.sin(a) * rz * scale * jitter,
        ),
      ),
    )
  }
  pts
}

///|
fn add_island_band(
  lb : LayerBuilder,
  id : String,
  pal : Map[String, Array[Double]],
  low : Array[Vec2],
  high : Array[Vec2],
  dark_alpha : Double,
  light_alpha : Double,
) -> Unit {
  let n = low.length()
  let mut idx = 0
  for i in 0..<n {
    let j = (i + 1) % n
    let a = 2.0 * @math.PI * (i.to_double() + 0.5) / n.to_double()
    if @math.sin(a) > 0.05 {
      let quad = [low[i], low[j], high[j], high[i]]
      if idx % 2 == 0 {
        add_veil(
          lb,
          id + "-facet-" + i.to_string(),
          quad,
          pal_color(pal, "ink"),
          dark_alpha,
        )
      } else {
        add_veil(
          lb,
          id + "-facet-" + i.to_string(),
          quad,
          pal_color(pal, "islandTop"),
          light_alpha,
        )
      }
      idx += 1
    }
  }
}

///|
fn add_island_layers(
  lb : LayerBuilder,
  vb : ViewBasis,
  pal : Map[String, Array[Double]],
  id : String,
  cx : Double,
  cz : Double,
  rx : Double,
  rz : Double,
  top_y : Double,
  seed : Int32,
) -> Unit {
  let center = proj(vb, (cx, 0.0, cz))
  let edge = proj(vb, (cx + rx, 0.0, cz))
  let w = (edge.0 - center.0).abs().max(0.015)
  let island_rgb = pal_color(pal, "island")
  add_soft_ellipse(
    lb,
    id + "-reflection",
    center.0,
    center.1 + 0.034,
    w * 1.16,
    0.026 + w * 0.11,
    island_rgb,
    0.32,
  )
  add_soft_ellipse(
    lb,
    id + "-reflection-soft",
    center.0,
    center.1 + 0.068,
    w * 0.86,
    0.014 + w * 0.05,
    island_rgb,
    0.15,
  )
  let sides = 12
  let skirt = island_ring_points(
    vb,
    cx,
    cz,
    rx,
    rz,
    -0.20,
    1.14,
    seed + 11,
    sides,
  )
  let ring0 = island_ring_points(
    vb,
    cx,
    cz,
    rx,
    rz,
    -0.02,
    0.98,
    seed + 37,
    sides,
  )
  let ring1 = island_ring_points(
    vb,
    cx,
    cz,
    rx,
    rz,
    top_y * 0.36,
    0.80,
    seed + 73,
    sides,
  )
  let ring2 = island_ring_points(
    vb,
    cx,
    cz,
    rx,
    rz,
    top_y * 0.70,
    0.62,
    seed + 107,
    sides,
  )
  let ring3 = island_ring_points(
    vb,
    cx,
    cz,
    rx,
    rz,
    top_y + 0.02,
    0.44,
    seed + 151,
    sides,
  )
  // Submerged apron and wet shoreline anchor the rock in the lake.
  add_paper(lb, id + "-apron", skirt, island_rgb, 0.82)
  add_soft_ellipse(
    lb,
    id + "-waterline",
    center.0,
    center.1 + 0.006,
    w * 1.22,
    0.020 + w * 0.05,
    pal_color(pal, "waterDeep"),
    0.34,
  )
  add_paper(lb, id + "-cliff", ring0, island_rgb, 0.99)
  add_island_band(lb, id + "-band0", pal, ring0, ring1, 0.20, 0.16)
  add_paper(lb, id + "-terrace", ring1, island_rgb, 0.99)
  add_island_band(lb, id + "-band1", pal, ring1, ring2, 0.18, 0.20)
  add_paper(lb, id + "-cliff-top", ring2, island_rgb, 0.99)
  add_island_band(lb, id + "-band2", pal, ring2, ring3, 0.14, 0.22)
  add_paper(lb, id + "-top", ring3, pal_color(pal, "islandTop"), 0.99)
  let light = blend_rgb(
    pal_color(pal, "islandTop"),
    pal_color(pal, "paper"),
    0.20,
  )
  add_soft_ellipse(
    lb,
    id + "-top-light",
    center.0,
    center.1 - 0.012,
    w * 0.36,
    w * 0.12,
    light,
    0.42,
  )
  add_soft_ellipse(
    lb,
    id + "-shore-foam",
    center.0,
    center.1 + 0.022,
    w * 0.94,
    0.011,
    pal_color(pal, "mist"),
    0.22,
  )
}

///|
fn add_tree_reflection_layers(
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
      if h > 0.02 && base.1 < 0.82 {
        let w = h * 0.12
        let len = h * 0.34
        let wave = @math.sin(f.phase + f.x * 0.7) * w * 0.35
        let pts : Array[Vec2] = [
          (base.0 - w, base.1),
          (base.0 + w, base.1),
          (base.0 + w * 0.82 + wave, base.1 + len * 0.45),
          (base.0 + wave, base.1 + len),
          (base.0 - w * 0.82 - wave, base.1 + len * 0.45),
        ]
        add_reflection(
          lb,
          prefix + "-" + i.to_string(),
          pts,
          tree_layer_color(pal, f.shade),
          0.14,
        )
      }
    }
  }
}
