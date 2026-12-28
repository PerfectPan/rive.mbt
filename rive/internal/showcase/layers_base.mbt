///|
priv struct ViewBasis {
  eye : Vec3
  right : Vec3
  up : Vec3
  fwd : Vec3
  tan_half : Double
  aspect : Double
  near : Double
}

///|
fn view_basis(cam : CameraPose, aspect : Double) -> ViewBasis {
  let fwd = vnormalize(vsub(cam.target, cam.eye))
  let right = vnormalize(vcross(fwd, cam.up))
  let up = vcross(right, fwd)
  let tan_half = @math.tan(cam.fov * @math.PI / 360.0)
  { eye: cam.eye, right, up, fwd, tan_half, aspect, near: cam.near, }
}

///|
fn project_point(vb : ViewBasis, p : Vec3) -> Vec2? {
  let rel = vsub(p, vb.eye)
  let z = vdot(rel, vb.fwd)
  if z <= vb.near {
    None
  } else {
    let x = vdot(rel, vb.right) / (z * vb.tan_half * vb.aspect)
    let y = vdot(rel, vb.up) / (z * vb.tan_half)
    Some((x * 0.5 + 0.5, 0.5 - y * 0.5))
  }
}

///|
fn proj(vb : ViewBasis, p : Vec3) -> Vec2 {
  match project_point(vb, p) {
    Some(q) => q
    None => (0.5, 0.5)
  }
}

///|
fn proj_arr(vb : ViewBasis, pts : Array[Vec3]) -> Array[Vec2] {
  pts.map(p => proj(vb, p))
}

///|
fn layer_rect(
  x0 : Double,
  y0 : Double,
  x1 : Double,
  y1 : Double,
) -> Array[Vec2] {
  [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
}

///|
fn layer_ellipse(
  cx : Double,
  cy : Double,
  rx : Double,
  ry : Double,
  n : Int32,
) -> Array[Vec2] {
  let pts : Array[Vec2] = []
  for i in 0..<n {
    let a = 2.0 * @math.PI * i.to_double() / n.to_double()
    pts.push((cx + @math.cos(a) * rx, cy + @math.sin(a) * ry))
  }
  pts
}

///|
fn offset_points(pts : Array[Vec2], dx : Double, dy : Double) -> Array[Vec2] {
  pts.map(p => (p.0 + dx, p.1 + dy))
}

///|
fn line_polygon(a : Vec2, b : Vec2, width : Double) -> Array[Vec2] {
  let aspect = 16.0 / 9.0
  let ax = a.0 * aspect
  let ay = a.1
  let bx = b.0 * aspect
  let by = b.1
  let dx = bx - ax
  let dy = by - ay
  let len = (dx * dx + dy * dy).sqrt()
  if len < 1.0e-6 {
    return []
  }
  let half = width * aspect * 0.5
  let nx = -dy / len * half
  let ny = dx / len * half
  [
    ((ax + nx) / aspect, ay + ny),
    ((ax - nx) / aspect, ay - ny),
    ((bx - nx) / aspect, by - ny),
    ((bx + nx) / aspect, by + ny),
  ]
}

///|
fn tree_layer_color(
  p : Map[String, Array[Double]],
  shade : Double,
) -> Array[Double] {
  let near = pal_color(p, "treeNear")
  let mid = pal_color(p, "treeMid")
  let far = pal_color(p, "treeFar")
  if shade < 0.5 {
    blend_rgb(near, mid, clamp01(shade * 2.0))
  } else {
    blend_rgb(mid, far, clamp01((shade - 0.5) * 2.0))
  }
}

///|
priv struct LayerBuilder {
  layers : Array[Layer]
}

///|
fn LayerBuilder::new() -> LayerBuilder {
  { layers: [], }
}
