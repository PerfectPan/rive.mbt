///|
priv struct Mesh {
  id : String
  material : String
  positions : Array[Double]
  normals : Array[Double]
  indices : Array[Int32]
}

///|
priv struct MeshBuilder {
  positions : Array[Double]
  normals : Array[Double]
  indices : Array[Int32]
}

///|
fn MeshBuilder::new() -> MeshBuilder {
  { positions: [], normals: [], indices: [], }
}

///|
fn MeshBuilder::vertex_count(self : MeshBuilder) -> Int32 {
  self.positions.length() / 3
}

///|
fn MeshBuilder::vertex(self : MeshBuilder, p : Vec3, n : Vec3) -> Int32 {
  let index = self.vertex_count()
  self.positions.push(p.0)
  self.positions.push(p.1)
  self.positions.push(p.2)
  self.normals.push(n.0)
  self.normals.push(n.1)
  self.normals.push(n.2)
  index
}

///|
fn MeshBuilder::tri(self : MeshBuilder, a : Vec3, b : Vec3, c : Vec3) -> Unit {
  let cross = vcross(vsub(b, a), vsub(c, a))
  if vdot(cross, cross) < 1.0e-12 {
    return
  }
  let n = vnormalize(cross)
  let i0 = self.vertex(a, n)
  let i1 = self.vertex(b, n)
  let i2 = self.vertex(c, n)
  self.indices.push(i0)
  self.indices.push(i1)
  self.indices.push(i2)
}

///|
fn MeshBuilder::tri_n(
  self : MeshBuilder,
  a : Vec3,
  b : Vec3,
  c : Vec3,
  na : Vec3,
  nb : Vec3,
  nc : Vec3,
) -> Unit {
  let i0 = self.vertex(a, na)
  let i1 = self.vertex(b, nb)
  let i2 = self.vertex(c, nc)
  self.indices.push(i0)
  self.indices.push(i1)
  self.indices.push(i2)
}

///|
fn MeshBuilder::quad(
  self : MeshBuilder,
  a : Vec3,
  b : Vec3,
  c : Vec3,
  d : Vec3,
) -> Unit {
  self.tri(a, b, c)
  self.tri(a, c, d)
}

///|
fn to_mesh(mb : MeshBuilder, id : String, material : String) -> Mesh {
  {
    id,
    material,
    positions: mb.positions,
    normals: mb.normals,
    indices: mb.indices,
  }
}

///|
fn add_fan_polygon(mb : MeshBuilder, pts : Array[Vec2], z : Double) -> Unit {
  if pts.length() < 3 {
    return
  }
  let mut cx = 0.0
  let mut cy = 0.0
  for p in pts {
    cx += p.0
    cy += p.1
  }
  let n = pts.length().to_double()
  cx = cx / n
  cy = cy / n
  let center = (cx, cy, z)
  for i in 0..<pts.length() {
    let a = pts[i]
    let b = pts[(i + 1) % pts.length()]
    mb.tri(center, (a.0, a.1, z), (b.0, b.1, z))
  }
}

///|
fn add_extruded_polygon(
  mb : MeshBuilder,
  pts : Array[Vec2],
  z_front : Double,
  z_back : Double,
) -> Unit {
  if pts.length() < 3 {
    return
  }
  add_fan_polygon(mb, pts, z_front)
  add_fan_polygon(mb, pts, z_back)
  for i in 0..<pts.length() {
    let a = pts[i]
    let b = pts[(i + 1) % pts.length()]
    mb.quad(
      (a.0, a.1, z_front),
      (b.0, b.1, z_front),
      (b.0, b.1, z_back),
      (a.0, a.1, z_back),
    )
  }
}

///|
fn grid_normal(grid : Array[Array[Vec3]], r : Int32, c : Int32) -> Vec3 {
  let rows = grid.length()
  let cols = grid[0].length()
  let r0 = if r > 0 { r - 1 } else { r }
  let r1 = if r + 1 < rows { r + 1 } else { r }
  let c0 = if c > 0 { c - 1 } else { c }
  let c1 = if c + 1 < cols { c + 1 } else { c }
  let du = vsub(grid[r][c1], grid[r][c0])
  let dv = vsub(grid[r1][c], grid[r0][c])
  let n = vcross(du, dv)
  if vdot(n, n) < 1.0e-12 {
    (0.0, 0.0, 1.0)
  } else {
    vnormalize(n)
  }
}

///|
fn add_thick_grid(
  mb : MeshBuilder,
  grid : Array[Array[Vec3]],
  thickness : Double,
) -> Unit {
  if grid.length() < 2 {
    return
  }
  let rows = grid.length()
  let cols = grid[0].length()
  if cols < 2 {
    return
  }
  let normals : Array[Array[Vec3]] = []
  for r in 0..<rows {
    let row : Array[Vec3] = []
    for c in 0..<cols {
      row.push(grid_normal(grid, r, c))
    }
    normals.push(row)
  }
  let shift = fn(p : Vec3) -> Vec3 { (p.0, p.1, p.2 - thickness) }
  let neg = fn(n : Vec3) -> Vec3 { (-n.0, -n.1, -n.2) }
  for r in 0..<(rows - 1) {
    for c in 0..<(cols - 1) {
      let a = grid[r][c]
      let b = grid[r][c + 1]
      let d = grid[r + 1][c + 1]
      let e = grid[r + 1][c]
      let na = normals[r][c]
      let nb = normals[r][c + 1]
      let nd = normals[r + 1][c + 1]
      let ne = normals[r + 1][c]
      mb.tri_n(a, b, d, na, nb, nd)
      mb.tri_n(a, d, e, na, nd, ne)
      let sa = shift(a)
      let sb = shift(b)
      let sd = shift(d)
      let se = shift(e)
      let sna = neg(na)
      let snb = neg(nb)
      let snd = neg(nd)
      let sne = neg(ne)
      mb.tri_n(sa, se, sd, sna, sne, snd)
      mb.tri_n(sa, sd, sb, sna, snd, snb)
    }
  }
  for c in 0..<(cols - 1) {
    let p = grid[rows - 1][c]
    let q = grid[rows - 1][c + 1]
    mb.quad(p, q, shift(q), shift(p))
    let p0 = grid[0][c]
    let q0 = grid[0][c + 1]
    mb.quad(p0, shift(p0), shift(q0), q0)
  }
  for r in 0..<(rows - 1) {
    let p = grid[r][0]
    let q = grid[r + 1][0]
    mb.quad(p, q, shift(q), shift(p))
    let p1 = grid[r][cols - 1]
    let q1 = grid[r + 1][cols - 1]
    mb.quad(p1, shift(p1), shift(q1), q1)
  }
}

///|
fn add_segment_prism(
  mb : MeshBuilder,
  a : Vec3,
  b : Vec3,
  radius : Double,
  sides : Int32,
) -> Unit {
  let axis = vnormalize(vsub(b, a))
  let reference = if axis.1.abs() < 0.88 {
    (0.0, 1.0, 0.0)
  } else {
    (1.0, 0.0, 0.0)
  }
  let u = vnormalize(vcross(axis, reference))
  let v = vcross(axis, u)
  let ring_a : Array[Vec3] = []
  let ring_b : Array[Vec3] = []
  for i in 0..<sides {
    let ang = 2.0 * @math.PI * i.to_double() / sides.to_double()
    let c = @math.cos(ang) * radius
    let s = @math.sin(ang) * radius
    let off = vadd(vscale(u, c), vscale(v, s))
    ring_a.push(vadd(a, off))
    ring_b.push(vadd(b, off))
  }
  for i in 0..<sides {
    let j = (i + 1) % sides
    mb.quad(ring_a[i], ring_a[j], ring_b[j], ring_b[i])
  }
}

///|
fn add_octahedron(mb : MeshBuilder, center : Vec3, radius : Double) -> Unit {
  let top = (center.0, center.1 + radius, center.2)
  let bottom = (center.0, center.1 - radius, center.2)
  let east = (center.0 + radius, center.1, center.2)
  let west = (center.0 - radius, center.1, center.2)
  let south = (center.0, center.1, center.2 + radius)
  let north = (center.0, center.1, center.2 - radius)
  let ring = [east, south, west, north]
  for i in 0..<4 {
    let j = (i + 1) % 4
    mb.tri(top, ring[i], ring[j])
    mb.tri(bottom, ring[j], ring[i])
  }
}

///|
fn add_cone_tier(
  mb : MeshBuilder,
  base_y : Double,
  top_y : Double,
  radius : Double,
  sides : Int32,
  phase : Double,
  seed : Int32,
) -> Unit {
  let apex = (0.0, top_y, 0.0)
  let ring : Array[Vec3] = []
  for i in 0..<sides {
    let ang = 2.0 * @math.PI * i.to_double() / sides.to_double() + phase
    let jag = 0.86 + 0.26 * hash01(seed + i * 17)
    let r = radius * jag
    let droop = if i % 2 == 0 { 0.0 } else { -0.035 }
    ring.push((@math.cos(ang) * r, base_y + droop, @math.sin(ang) * r))
  }
  for i in 0..<sides {
    let j = (i + 1) % sides
    mb.tri(apex, ring[i], ring[j])
  }
  let under = (0.0, base_y + 0.08, 0.0)
  for i in 0..<sides {
    let j = (i + 1) % sides
    mb.tri(under, ring[j], ring[i])
  }
}

///|
fn ridge_point(x : Double, y : Double, z_base : Double) -> Vec3 {
  (x, y, z_base + y * 0.16)
}

///|
fn ridge_far_data() -> Array[Vec3] {
  let pts : Array[Vec2] = [
    (-26.0, 2.4),
    (-23.0, 4.3),
    (-20.0, 3.5),
    (-18.2, 5.9),
    (-16.0, 4.6),
    (-14.0, 6.4),
    (-12.2, 5.4),
    (-10.4, 7.4),
    (-8.6, 6.4),
    (-7.1, 9.3),
    (-5.8, 7.8),
    (-4.2, 8.4),
    (-2.8, 6.9),
    (-1.0, 5.9),
    (0.8, 5.0),
    (2.4, 6.3),
    (4.0, 7.2),
    (5.4, 8.9),
    (6.8, 7.4),
    (8.6, 9.8),
    (10.2, 8.0),
    (12.0, 7.2),
    (14.0, 8.0),
    (16.0, 6.0),
    (18.2, 6.6),
    (20.4, 4.5),
    (23.0, 4.0),
    (26.0, 2.6),
  ]
  pts.map(p => ridge_point(p.0, p.1, -24.6))
}

///|
fn ridge_mid_data() -> Array[Vec3] {
  let pts : Array[Vec2] = [
    (-26.0, 4.2),
    (-23.0, 5.2),
    (-20.0, 4.2),
    (-18.0, 5.0),
    (-15.5, 4.4),
    (-13.5, 5.5),
    (-11.5, 4.9),
    (-9.5, 5.7),
    (-7.8, 4.4),
    (-6.2, 4.9),
    (-4.8, 3.2),
    (-3.4, 2.1),
    (-2.0, 1.2),
    (-0.6, 0.6),
    (0.8, 0.55),
    (2.0, 1.0),
    (3.2, 2.2),
    (4.6, 3.0),
    (6.2, 4.2),
    (8.0, 5.0),
    (9.8, 5.9),
    (11.4, 5.2),
    (13.2, 6.0),
    (15.2, 4.8),
    (17.4, 5.4),
    (19.8, 4.0),
    (22.4, 4.8),
    (26.0, 3.6),
  ]
  pts.map(p => ridge_point(p.0, p.1, -15.4))
}

///|
fn ridge_near_left_data() -> Array[Vec3] {
  let pts : Array[Vec2] = [
    (-26.0, 2.4),
    (-23.0, 2.8),
    (-20.0, 2.3),
    (-18.0, 3.0),
    (-16.0, 2.4),
    (-14.0, 3.2),
    (-12.0, 2.6),
    (-10.0, 3.4),
    (-8.5, 2.6),
    (-7.2, 2.9),
    (-6.4, 1.4),
    (-5.8, 0.2),
  ]
  pts.map(p => ridge_point(p.0, p.1, -7.8))
}

///|
fn ridge_near_right_data() -> Array[Vec3] {
  let pts : Array[Vec2] = [
    (5.2, 0.2),
    (5.8, 1.0),
    (6.8, 2.2),
    (8.2, 2.7),
    (10.0, 2.2),
    (12.0, 3.0),
    (14.0, 2.5),
    (16.0, 3.1),
    (18.0, 2.4),
    (20.0, 2.9),
    (23.0, 2.2),
    (26.0, 2.6),
  ]
  pts.map(p => ridge_point(p.0, p.1, -7.4))
}

///|
fn build_ridge_mesh(
  id : String,
  material : String,
  ridge : Array[Vec3],
  bottom_y : Double,
  bottom_z : Double,
  thickness : Double,
) -> Mesh {
  let mb = MeshBuilder::new()
  let bottom_row : Array[Vec3] = []
  let mid_row : Array[Vec3] = []
  for p in ridge {
    bottom_row.push((p.0, bottom_y, bottom_z))
    mid_row.push(
      (p.0, lerp(bottom_y, p.1, 0.46) + 0.08, lerp(bottom_z, p.2, 0.52)),
    )
  }
  add_thick_grid(mb, [bottom_row, mid_row, ridge], thickness)
  to_mesh(mb, id, material)
}

///|
fn build_snow_mesh(
  id : String,
  ridge : Array[Vec3],
  threshold : Double,
  drop : Double,
  z_offset : Double,
) -> Mesh {
  let mb = MeshBuilder::new()
  let n = ridge.length()
  let mut i = 0
  let mut cap = 0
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
    let tops : Array[Vec3] = []
    let bots : Array[Vec3] = []
    for k in start..<=stop {
      let p = ridge[k]
      tops.push((p.0, p.1, p.2 + z_offset))
      let local_ratio = clamp01(
        (p.1 - (threshold - 0.7)) / (peak - (threshold - 0.7)).max(0.2),
      )
      let jag = 0.10 * @math.sin(k.to_double() * 2.3 + cap.to_double() * 1.7)
      let snow_y = (threshold -
      0.16 -
      cap_depth * (0.35 + 0.65 * local_ratio) +
      jag).min(p.1 - 0.06)
      let inset = if k == start || k == stop { 0.28 } else { 0.05 }
      let x = p.0 + (if p.0 < mid_x { inset } else { -inset })
      bots.push((x, snow_y, p.2 + z_offset))
    }
    add_thick_grid(mb, [bots, tops], 0.022)
    cap += 1
    i = end + 1
  }
  to_mesh(mb, id, "snow")
}

///|
fn add_rock_rings(
  mb : MeshBuilder,
  cx : Double,
  cz : Double,
  rx : Double,
  rz : Double,
  top_y : Double,
  seed : Int32,
  sides : Int32,
) -> Unit {
  let ring0 : Array[Vec3] = []
  let ring1 : Array[Vec3] = []
  let ring2 : Array[Vec3] = []
  let ring3 : Array[Vec3] = []
  for i in 0..<sides {
    let ang = 2.0 * @math.PI * i.to_double() / sides.to_double()
    let j0 = 0.84 + 0.30 * hash01(seed + i * 11)
    let j1 = 0.82 + 0.34 * hash01(seed + 37 + i * 13)
    let j2 = 0.82 + 0.30 * hash01(seed + 71 + i * 17)
    let j3 = 0.82 + 0.30 * hash01(seed + 121 + i * 19)
    let c = @math.cos(ang)
    let s = @math.sin(ang)
    ring0.push((cx + c * rx * 1.13 * j0, -0.34, cz + s * rz * 1.13 * j0))
    ring1.push(
      (
        cx + c * rx * 0.97 * j1,
        0.06 + top_y * 0.06 * hash01(seed + 55 + i),
        cz + s * rz * 0.97 * j1,
      ),
    )
    ring2.push(
      (
        cx + c * rx * 0.72 * j2,
        top_y * (0.48 + 0.10 * hash01(seed + 90 + i)),
        cz + s * rz * 0.72 * j2,
      ),
    )
    ring3.push(
      (
        cx + c * rx * 0.44 * j3,
        top_y * (0.92 + 0.08 * hash01(seed + 130 + i)),
        cz + s * rz * 0.44 * j3,
      ),
    )
  }
  for i in 0..<sides {
    let j = (i + 1) % sides
    mb.quad(ring0[i], ring0[j], ring1[j], ring1[i])
    mb.quad(ring1[i], ring1[j], ring2[j], ring2[i])
    mb.quad(ring2[i], ring2[j], ring3[j], ring3[i])
    mb.tri((cx, top_y, cz), ring3[j], ring3[i])
  }
}

///|
fn build_rock_mesh(
  id : String,
  material : String,
  cx : Double,
  cz : Double,
  rx : Double,
  rz : Double,
  top_y : Double,
  seed : Int32,
) -> Mesh {
  let mb = MeshBuilder::new()
  add_rock_rings(mb, cx, cz, rx, rz, top_y, seed, 16)
  to_mesh(mb, id, material)
}

///|
fn build_cap_mesh(
  id : String,
  cx : Double,
  cz : Double,
  rx : Double,
  rz : Double,
  top_y : Double,
  seed : Int32,
) -> Mesh {
  let mb = MeshBuilder::new()
  let sides = 16
  let ring : Array[Vec3] = []
  for i in 0..<sides {
    let ang = 2.0 * @math.PI * i.to_double() / sides.to_double()
    let jitter = 0.82 + 0.30 * hash01(seed + 201 + i * 19)
    ring.push(
      (
        cx + @math.cos(ang) * rx * 0.45 * jitter,
        top_y + 0.012 + 0.010 * hash01(seed + 233 + i),
        cz + @math.sin(ang) * rz * 0.45 * jitter,
      ),
    )
  }
  let center = (cx, top_y + 0.032, cz)
  for i in 0..<sides {
    let j = (i + 1) % sides
    mb.tri(center, ring[i], ring[j])
  }
  to_mesh(mb, id, "islandTop")
}

///|
fn build_reed_mesh(
  id : String,
  cx : Double,
  cz : Double,
  rx : Double,
  rz : Double,
  base_y : Double,
  count : Int32,
  seed : Int32,
) -> Mesh {
  let mb = MeshBuilder::new()
  for i in 0..<count {
    let t = hash01(seed + i * 29)
    let side = if i % 2 == 0 { 1.0 } else { -1.0 }
    let ang = @math.PI * (0.18 + 0.58 * t) * side
    let px = cx + @math.cos(ang) * rx * 1.06
    let pz = cz + @math.sin(ang) * rz * 1.06
    let floor_y = base_y - 0.02
    for blade in 0..<3 {
      let b = blade.to_double()
      let ox = (hash01(seed + i * 41 + blade * 13) - 0.5) * 0.10
      let oz = (hash01(seed + i * 47 + blade * 17) - 0.5) * 0.08
      let h = 0.34 + 0.58 * hash01(seed + 53 + i * 31 + blade * 11)
      let lean = (hash01(seed + 97 + i + blade * 7) - 0.5) * 0.44
      let w = 0.028 + 0.022 * hash01(seed + 121 + i + blade * 5)
      let bx = px + ox
      let bz = pz + oz
      let base_l = (bx - w, floor_y, bz)
      let base_r = (bx + w, floor_y, bz)
      let mid_l = (
        bx - w * 0.74 + lean * 0.32,
        floor_y + h * 0.48,
        bz + 0.02 + b * 0.01,
      )
      let mid_r = (
        bx + w * 0.74 + lean * 0.32,
        floor_y + h * 0.48,
        bz + 0.02 + b * 0.01,
      )
      let tip = (bx + lean, floor_y + h, bz + 0.05)
      mb.quad(base_l, base_r, mid_r, mid_l)
      mb.tri(mid_l, mid_r, tip)
    }
  }
  to_mesh(mb, id, "reed")
}

///|
fn build_fir_mesh() -> Mesh {
  let mb = MeshBuilder::new()
  add_segment_prism(mb, (0.0, 0.0, 0.0), (0.0, 0.24, 0.0), 0.038, 4)
  add_cone_tier(mb, 0.14, 0.47, 0.420, 7, 0.15, 3)
  add_cone_tier(mb, 0.33, 0.66, 0.335, 7, 0.55, 19)
  add_cone_tier(mb, 0.53, 0.83, 0.250, 6, 0.85, 41)
  add_cone_tier(mb, 0.72, 1.0, 0.165, 5, 1.10, 67)
  to_mesh(mb, "fir", "fir")
}

///|
fn chaikin_closed(pts : Array[Vec2]) -> Array[Vec2] {
  let out : Array[Vec2] = []
  let n = pts.length()
  for i in 0..<n {
    let a = pts[i]
    let b = pts[(i + 1) % n]
    out.push((a.0 * 0.75 + b.0 * 0.25, a.1 * 0.75 + b.1 * 0.25))
    out.push((a.0 * 0.25 + b.0 * 0.75, a.1 * 0.25 + b.1 * 0.75))
  }
  out
}

///|
fn build_cloud_mesh(id : String, variant : Int32) -> Mesh {
  let mb = MeshBuilder::new()
  let pts : Array[Vec2] = if variant == 0 {
    [
      (-1.15, -0.12),
      (-1.18, 0.02),
      (-0.95, 0.18),
      (-0.82, 0.42),
      (-0.50, 0.48),
      (-0.34, 0.72),
      (-0.02, 0.78),
      (0.16, 0.58),
      (0.38, 0.68),
      (0.66, 0.56),
      (0.80, 0.32),
      (1.06, 0.22),
      (1.18, 0.00),
      (1.12, -0.12),
    ]
  } else {
    [
      (-0.95, -0.10),
      (-1.02, 0.05),
      (-0.78, 0.20),
      (-0.66, 0.46),
      (-0.38, 0.40),
      (-0.20, 0.66),
      (0.04, 0.72),
      (0.22, 0.52),
      (0.48, 0.58),
      (0.72, 0.42),
      (0.86, 0.18),
      (1.0, 0.0),
      (0.92, -0.10),
    ]
  }
  let rounded = chaikin_closed(pts)
  add_extruded_polygon(mb, rounded, 0.06, -0.06)
  to_mesh(mb, id, "cloud")
}

///|
fn add_boat_sail(
  mb : MeshBuilder,
  corners : (Vec3, Vec3, Vec3),
  cols : Int32,
  rows : Int32,
  bulge : Double,
  thickness : Double,
) -> Unit {
  let a = corners.0
  let b = corners.1
  let c = corners.2
  let grid : Array[Array[Vec3]] = []
  for r in 0..<rows {
    let t = r.to_double() / (rows - 1).to_double() * 0.93
    let left = vlerp(b, a, t)
    let right = vlerp(c, a, t)
    let row : Array[Vec3] = []
    for i in 0..<cols {
      let u = i.to_double() / (cols - 1).to_double()
      let p = vlerp(left, right, u)
      let z = p.2 +
        bulge *
        @math.sin(@math.PI * u) *
        @math.sin(@math.PI * (t * 0.86 + 0.10))
      row.push((p.0, p.1, z))
    }
    grid.push(row)
  }
  add_thick_grid(mb, grid, thickness)
}

///|
fn build_boat_meshes() -> Array[Mesh] {
  let out : Array[Mesh] = []
  let hull_mb = MeshBuilder::new()
  let deck_mb = MeshBuilder::new()
  let sections : Array[(Double, Double, Double, Double)] = [
    (-1.10, 0.20, 0.24, -0.02),
    (-0.65, 0.38, 0.24, -0.13),
    (0.00, 0.46, 0.23, -0.16),
    (0.55, 0.38, 0.26, -0.12),
    (1.05, 0.24, 0.30, -0.02),
    (1.48, 0.015, 0.34, 0.16),
  ]
  let top_l : Array[Vec3] = []
  let top_r : Array[Vec3] = []
  let keel : Array[Vec3] = []
  for s in sections {
    top_l.push((s.0, s.2, -s.1))
    top_r.push((s.0, s.2, s.1))
    keel.push((s.0, s.3, 0.0))
  }
  for i in 0..<(sections.length() - 1) {
    hull_mb.quad(top_l[i], top_l[i + 1], keel[i + 1], keel[i])
    hull_mb.quad(top_r[i], keel[i], keel[i + 1], top_r[i + 1])
    deck_mb.quad(top_l[i], top_l[i + 1], top_r[i + 1], top_r[i])
  }
  let cockpit_mb = MeshBuilder::new()
  let cockpit_quad : Array[Vec3] = [
    (-0.50, 0.252, -0.16),
    (0.24, 0.252, -0.18),
    (0.30, 0.252, 0.15),
    (-0.46, 0.252, 0.14),
  ]
  cockpit_mb.quad(
    cockpit_quad[0],
    cockpit_quad[1],
    cockpit_quad[2],
    cockpit_quad[3],
  )
  out.push(to_mesh(hull_mb, "boat_hull", "hull"))
  out.push(to_mesh(deck_mb, "boat_deck", "deck"))
  out.push(to_mesh(cockpit_mb, "boat_cockpit", "hullDark"))
  let mast_mb = MeshBuilder::new()
  add_segment_prism(mast_mb, (0.12, 0.22, 0.0), (0.12, 3.18, 0.0), 0.036, 6)
  add_segment_prism(mast_mb, (-1.14, 0.69, 0.02), (0.18, 0.69, 0.02), 0.026, 5)
  out.push(to_mesh(mast_mb, "boat_mast", "mast"))
  let main_mb = MeshBuilder::new()
  add_boat_sail(
    main_mb,
    ((0.12, 2.96, 0.03), (0.12, 0.55, 0.03), (-1.14, 0.72, 0.03)),
    6,
    6,
    0.32,
    0.022,
  )
  out.push(to_mesh(main_mb, "boat_sail_main", "sail"))
  let small_mb = MeshBuilder::new()
  add_boat_sail(
    small_mb,
    ((0.12, 2.42, 0.04), (0.12, 0.52, 0.04), (1.02, 0.56, 0.04)),
    5,
    5,
    0.19,
    0.018,
  )
  out.push(to_mesh(small_mb, "boat_sail_small", "sailSmall"))
  let flag_mb = MeshBuilder::new()
  let flag_grid : Array[Array[Vec3]] = []
  let top_row : Array[Vec3] = []
  let bot_row : Array[Vec3] = []
  for i in 0..<6 {
    let u = i.to_double() / 5.0
    let x = 0.12 - 0.68 * u
    let taper = 1.0 - 0.78 * u
    let wave = 0.09 * @math.sin(@math.PI * u * 1.4)
    top_row.push((x, 3.13 + 0.045 * @math.sin(u * 5.0), 0.02 + wave))
    bot_row.push(
      (x, 3.13 - 0.14 * taper + 0.045 * @math.sin(u * 5.0), 0.02 + wave),
    )
  }
  flag_grid.push(bot_row)
  flag_grid.push(top_row)
  add_thick_grid(flag_mb, flag_grid, 0.014)
  out.push(to_mesh(flag_mb, "boat_flag", "flag"))
  let lamp_mb = MeshBuilder::new()
  add_octahedron(lamp_mb, (-0.60, 0.47, 0.31), 0.055)
  add_octahedron(lamp_mb, (0.05, 0.48, 0.40), 0.052)
  add_octahedron(lamp_mb, (0.62, 0.45, 0.30), 0.050)
  out.push(to_mesh(lamp_mb, "boat_lamp", "lantern"))
  out
}

///|
fn build_sun_mesh() -> Mesh {
  let mb = MeshBuilder::new()
  let sides = 44
  let front : Array[Vec3] = []
  let back : Array[Vec3] = []
  for i in 0..<sides {
    let a = 2.0 * @math.PI * i.to_double() / sides.to_double()
    let c = @math.cos(a)
    let s = @math.sin(a)
    front.push((c, s, 0.05))
    back.push((c, s, -0.05))
  }
  let cf = (0.0, 0.0, 0.05)
  let cb = (0.0, 0.0, -0.05)
  for i in 0..<sides {
    let j = (i + 1) % sides
    mb.tri(cf, front[i], front[j])
    mb.tri(cb, back[j], back[i])
    mb.quad(front[i], back[i], back[j], front[j])
  }
  let inner : Array[Vec3] = []
  for i in 0..<sides {
    let a = 2.0 * @math.PI * i.to_double() / sides.to_double()
    inner.push((@math.cos(a) * 0.78, @math.sin(a) * 0.78, 0.09))
  }
  let ci = (0.0, 0.0, 0.09)
  for i in 0..<sides {
    let j = (i + 1) % sides
    mb.tri(ci, inner[i], inner[j])
    mb.quad(inner[i], front[i], front[j], inner[j])
  }
  to_mesh(mb, "sun_disc", "sun")
}

///|
fn build_bird_mesh() -> Mesh {
  let mb = MeshBuilder::new()
  let nose = (0.0, 0.0, 0.16)
  let tail = (0.0, 0.0, -0.16)
  let left_tip = (-0.62, 0.0, -0.06)
  let left_back = (-0.26, 0.0, -0.13)
  let right_tip = (0.62, 0.0, -0.06)
  let right_back = (0.26, 0.0, -0.13)
  mb.tri(nose, left_tip, tail)
  mb.tri(tail, left_tip, left_back)
  mb.tri(nose, tail, right_tip)
  mb.tri(tail, right_back, right_tip)
  to_mesh(mb, "bird", "bird")
}

///|
fn build_water_mesh() -> Mesh {
  let mb = MeshBuilder::new()
  let nx = 64
  let nz = 44
  let x0 = -28.0
  let x1 = 28.0
  let z0 = -38.0
  let z1 = 14.0
  for iz in 0..<nz {
    let tz = iz.to_double() / (nz - 1).to_double()
    let z = lerp(z0, z1, tz)
    for ix in 0..<nx {
      let tx = ix.to_double() / (nx - 1).to_double()
      let x = lerp(x0, x1, tx)
      ignore(mb.vertex((x, 0.0, z), (0.0, 1.0, 0.0)))
    }
  }
  for iz in 0..<(nz - 1) {
    for ix in 0..<(nx - 1) {
      let i0 = iz * nx + ix
      let i1 = i0 + 1
      let i2 = i0 + nx
      let i3 = i2 + 1
      mb.indices.push(i0)
      mb.indices.push(i2)
      mb.indices.push(i1)
      mb.indices.push(i1)
      mb.indices.push(i2)
      mb.indices.push(i3)
    }
  }
  to_mesh(mb, "water", "water")
}

///|
fn build_mist_mesh(
  id : String,
  y0 : Double,
  y1 : Double,
  z_base : Double,
  phase : Double,
) -> Mesh {
  let mb = MeshBuilder::new()
  let nx = 28
  let rows = 3
  for r in 0..<rows {
    let ty = r.to_double() / (rows - 1).to_double()
    let y = lerp(y0, y1, ty)
    for i in 0..<nx {
      let tx = i.to_double() / (nx - 1).to_double()
      let x = lerp(-26.0, 26.0, tx)
      let z = z_base +
        @math.sin(x * 0.15 + phase) * 1.15 +
        0.35 * @math.sin(ty * @math.PI)
      ignore(mb.vertex((x, y, z), (0.0, 0.0, 1.0)))
    }
  }
  for r in 0..<(rows - 1) {
    for i in 0..<(nx - 1) {
      let a = r * nx + i
      let b = a + 1
      let c = a + nx
      let d = c + 1
      mb.indices.push(a)
      mb.indices.push(c)
      mb.indices.push(b)
      mb.indices.push(b)
      mb.indices.push(c)
      mb.indices.push(d)
    }
  }
  to_mesh(mb, id, "mist")
}

///|
priv struct FirInst {
  x : Double
  y : Double
  z : Double
  height : Double
  width : Double
  rot : Double
  shade : Double
  phase : Double
}

///|
fn ridge_anchor(ridge : Array[Vec3], x : Double, sink : Double) -> Vec3 {
  let n = ridge.length()
  let mut y = ridge[0].1
  let mut z = ridge[0].2
  let mut found = false
  for i in 0..<(n - 1) {
    let a = ridge[i]
    let b = ridge[i + 1]
    if !found && x >= a.0 && x <= b.0 {
      let t = if b.0 == a.0 { 0.0 } else { (x - a.0) / (b.0 - a.0) }
      y = lerp(a.1, b.1, t)
      z = lerp(a.2, b.2, t)
      found = true
    }
  }
  (x, y - sink, z - 0.055)
}

///|
fn fir_instances() -> Array[FirInst] {
  let raw : Array[(Double, Double, Double, Double, Double, Double, Double)] = [
    (-4.45, 0.53, 2.75, 2.25, 1.15, 0.20, 0.00),
    (-3.65, 0.60, 3.35, 2.55, 1.20, 1.10, 0.00),
    (-5.25, 0.60, 3.75, 2.65, 1.30, 2.00, 0.00),
    (-3.05, 0.43, 4.35, 1.75, 1.00, 0.70, 0.05),
    (4.30, 0.56, 2.95, 2.35, 1.18, 0.50, 0.00),
    (3.55, 0.58, 3.65, 2.45, 1.22, 1.80, 0.00),
    (5.15, 0.66, 3.95, 2.75, 1.32, 0.20, 0.00),
    (2.95, 0.35, 4.40, 1.65, 0.96, 2.40, 0.05),
    (3.20, 0.79, -4.20, 2.05, 1.05, 0.10, 0.15),
    (2.64, 0.79, -4.02, 1.65, 0.92, 0.90, 0.20),
    (3.78, 0.79, -4.05, 1.55, 0.88, 1.60, 0.20),
    (3.05, 0.79, -4.58, 1.35, 0.78, 2.20, 0.25),
    (3.62, 0.79, -4.55, 1.25, 0.74, 0.40, 0.25),
    (-4.90, 0.54, -5.40, 2.00, 1.02, 0.30, 0.30),
    (-4.30, 0.50, -5.22, 1.65, 0.90, 1.20, 0.35),
    (-5.50, 0.50, -5.30, 1.55, 0.86, 2.00, 0.35),
    (-4.72, 0.51, -5.78, 1.25, 0.76, 0.80, 0.40),
  ]
  let near_l = ridge_near_left_data()
  let near_r = ridge_near_right_data()
  let mid = ridge_mid_data()
  for
    spec in [
      (near_l, -11.40, 1.42, 0.82, 0.75, 0.60),
      (near_l, -10.20, 1.90, 1.02, 0.35, 0.55),
      (near_l, -9.40, 1.50, 0.86, 1.35, 0.58),
      (near_l, -8.60, 1.20, 0.74, 2.10, 0.62),
      (near_r, 9.10, 1.22, 0.74, 0.85, 0.62),
      (near_r, 10.00, 2.00, 1.04, 0.40, 0.55),
      (near_r, 10.90, 1.62, 0.90, 1.25, 0.58),
      (near_r, 12.00, 1.30, 0.78, 2.05, 0.62),
    ] {
    let root = ridge_anchor(spec.0, spec.1, 0.05)
    raw.push((root.0, root.1, root.2, spec.2, spec.3, spec.4, spec.5))
  }
  for
    spec in [
      (mid, -15.20, 1.42, 0.80, 0.50, 0.72),
      (mid, -14.30, 1.20, 0.72, 1.40, 0.74),
      (mid, 14.60, 1.45, 0.82, 0.30, 0.72),
      (mid, 15.70, 1.18, 0.70, 1.55, 0.74),
    ] {
    let root = ridge_anchor(spec.0, spec.1, 0.05)
    raw.push((root.0, root.1, root.2, spec.2, spec.3, spec.4, spec.5))
  }
  let out : Array[FirInst] = []
  for i, r in raw {
    out.push({
      x: r.0,
      y: r.1,
      z: r.2,
      height: r.3,
      width: r.4,
      rot: r.5,
      shade: r.6,
      phase: hash01(900 + i * 7) * 6.28,
    })
  }
  out
}

///|
priv struct CloudInst {
  variant : Int32
  x : Double
  y : Double
  z : Double
  scale_x : Double
  scale_y : Double
  rot : Double
  phase : Double
  speed : Double
  opacity : Double
}

///|
fn cloud_instances() -> Array[CloudInst] {
  [
    {
      variant: 0,
      x: -17.5,
      y: 10.8,
      z: -25.0,
      scale_x: 2.4,
      scale_y: 1.25,
      rot: -0.06,
      phase: 0.2,
      speed: 0.12,
      opacity: 0.68,
    },
    {
      variant: 1,
      x: -8.2,
      y: 12.6,
      z: -27.0,
      scale_x: 1.7,
      scale_y: 0.92,
      rot: 0.04,
      phase: 1.3,
      speed: 0.09,
      opacity: 0.52,
    },
    {
      variant: 0,
      x: 8.8,
      y: 11.8,
      z: -26.0,
      scale_x: 2.3,
      scale_y: 1.15,
      rot: 0.03,
      phase: 2.1,
      speed: 0.11,
      opacity: 0.64,
    },
    {
      variant: 1,
      x: 16.5,
      y: 10.2,
      z: -23.0,
      scale_x: 1.9,
      scale_y: 1.0,
      rot: -0.04,
      phase: 3.0,
      speed: 0.10,
      opacity: 0.50,
    },
    {
      variant: 1,
      x: 22.5,
      y: 8.4,
      z: -26.0,
      scale_x: 1.5,
      scale_y: 0.78,
      rot: 0.02,
      phase: 4.2,
      speed: 0.13,
      opacity: 0.40,
    },
    {
      variant: 0,
      x: -23.0,
      y: 8.6,
      z: -26.0,
      scale_x: 1.5,
      scale_y: 0.76,
      rot: -0.03,
      phase: 5.1,
      speed: 0.14,
      opacity: 0.40,
    },
    {
      variant: 0,
      x: -15.5,
      y: 12.8,
      z: -28.5,
      scale_x: 1.6,
      scale_y: 0.88,
      rot: -0.02,
      phase: 2.6,
      speed: 0.10,
      opacity: 0.46,
    },
  ]
}

///|
priv struct FireflySeed {
  x : Double
  y : Double
  z : Double
  phase : Double
  size : Double
}

///|
fn firefly_seeds() -> Array[FireflySeed] {
  let raw : Array[(Double, Double, Double, Double)] = [
    (-6.0, 0.85, -2.2, 0.2),
    (-5.2, 1.35, -1.5, 1.4),
    (-4.0, 0.72, -3.6, 2.1),
    (-3.1, 1.15, -4.8, 0.8),
    (-4.8, 0.55, 0.6, 3.0),
    (-3.8, 0.95, 1.8, 1.9),
    (4.9, 0.72, -2.8, 2.7),
    (5.8, 1.20, -3.4, 0.5),
    (4.0, 0.95, -5.6, 1.1),
    (2.6, 0.66, -3.2, 3.6),
    (3.4, 1.05, -1.6, 2.4),
    (6.4, 0.82, -0.6, 4.0),
    (-2.6, 1.15, 0.4, 1.7),
    (-1.4, 0.95, -2.1, 3.2),
    (1.5, 0.85, -0.8, 0.1),
    (2.2, 0.70, 1.3, 2.8),
    (-4.7, 1.65, 2.6, 4.5),
    (4.6, 1.55, 2.2, 5.0),
    (-7.2, 1.45, -5.0, 1.2),
    (7.6, 1.60, -5.4, 2.0),
    (-1.0, 0.58, 1.6, 3.9),
    (0.8, 0.62, -4.4, 4.8),
    (-6.8, 0.75, 1.1, 2.5),
    (6.8, 1.05, 1.5, 0.9),
    (-0.2, 1.35, -6.2, 5.6),
    (1.2, 1.20, 3.0, 1.0),
  ]
  let out : Array[FireflySeed] = []
  for i, r in raw {
    out.push({
      x: r.0,
      y: r.1,
      z: r.2,
      phase: r.3,
      size: 0.55 + 0.45 * hash01(300 + i * 13),
    })
  }
  out
}

///|
fn build_scene_meshes() -> Array[Mesh] {
  let meshes : Array[Mesh] = []
  meshes.push(build_water_mesh())
  meshes.push(
    build_ridge_mesh(
      "ridge_far",
      "ridgeFar",
      ridge_far_data(),
      -1.2,
      -26.0,
      0.20,
    ),
  )
  meshes.push(build_snow_mesh("snow_far", ridge_far_data(), 8.25, 0.38, 0.055))
  meshes.push(
    build_ridge_mesh(
      "ridge_mid",
      "ridgeMid",
      ridge_mid_data(),
      -1.0,
      -16.8,
      0.17,
    ),
  )
  meshes.push(build_snow_mesh("snow_mid", ridge_mid_data(), 5.42, 0.30, 0.045))
  meshes.push(
    build_ridge_mesh(
      "ridge_near_l",
      "ridgeNear",
      ridge_near_left_data(),
      -0.6,
      -8.8,
      0.15,
    ),
  )
  meshes.push(
    build_ridge_mesh(
      "ridge_near_r",
      "ridgeNear",
      ridge_near_right_data(),
      -0.6,
      -8.8,
      0.15,
    ),
  )
  meshes.push(
    build_rock_mesh("island", "island", 3.20, -4.20, 2.10, 1.45, 0.78, 701),
  )
  meshes.push(build_cap_mesh("island_top", 3.20, -4.20, 2.10, 1.45, 0.78, 701))
  meshes.push(
    build_rock_mesh("islet_left", "island", -4.90, -5.40, 1.50, 1.00, 0.55, 733),
  )
  meshes.push(
    build_rock_mesh("shore_left", "shore", -4.70, 3.90, 3.00, 2.40, 0.62, 811),
  )
  meshes.push(
    build_rock_mesh("shore_right", "shore", 4.80, 4.10, 2.90, 2.50, 0.68, 853),
  )
  meshes.push(
    build_reed_mesh("reeds_left", -4.70, 3.90, 3.00, 2.40, 0.02, 16, 911),
  )
  meshes.push(
    build_reed_mesh("reeds_right", 4.80, 4.10, 2.90, 2.50, 0.02, 16, 953),
  )
  meshes.push(build_fir_mesh())
  for m in build_boat_meshes() {
    meshes.push(m)
  }
  meshes.push(build_cloud_mesh("cloud_a", 0))
  meshes.push(build_cloud_mesh("cloud_b", 1))
  meshes.push(build_sun_mesh())
  meshes.push(build_bird_mesh())
  meshes.push(build_mist_mesh("mist_far", 0.18, 2.35, -15.5, 0.4))
  meshes.push(build_mist_mesh("mist_mid", 0.08, 1.55, -5.8, 1.9))
  meshes.push(build_mist_mesh("mist_near", 0.03, 0.72, 2.8, 3.3))
  meshes
}
