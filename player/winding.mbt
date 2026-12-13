///|
priv enum ContourEdge {
  Line(Point, Point)
  Cubic(Point, Point, Point, Point)
}

///|
fn matrix_det(m : Matrix) -> Double {
  m.a * m.d - m.b * m.c
}

///|
/// Match Rive's Skin::orientation: 1 upright, -1 mirrored, 0 degenerate.
fn matrix_orientation(m : Matrix) -> Int32 {
  let xxyy = m.a * m.d
  let xyyx = m.b * m.c
  let det = xxyy - xyyx
  if !det.is_finite() || det.abs() <= 1.0e-6 * (xxyy.abs() + xyyx.abs()) {
    0
  } else if det < 0.0 {
    -1
  } else {
    1
  }
}

///|
/// Reverse a contour's edge order and swap cubic control handles so it traces
/// the exact same geometry with opposite winding. Works for straight, cubic,
/// rounded, closed and open contours.
fn reverse_contour(c : Contour) -> Contour {
  let n = c.segments.length()
  if n < 2 || c.segments[0].length() < 2 {
    return c
  }
  let start = pt(c.segments[0][0], c.segments[0][1])
  let mut cur = start
  let edges : Array[ContourEdge] = []
  for i in 1..<n {
    let seg = c.segments[i]
    if seg.length() == 2 {
      let next = pt(seg[0], seg[1])
      edges.push(Line(cur, next))
      cur = next
    } else if seg.length() == 6 {
      let c1 = pt(seg[0], seg[1])
      let c2 = pt(seg[2], seg[3])
      let next = pt(seg[4], seg[5])
      edges.push(Cubic(cur, c1, c2, next))
      cur = next
    }
  }
  if c.closed && (cur.x != start.x || cur.y != start.y) {
    edges.push(Line(cur, start))
  }
  if edges.is_empty() {
    return c
  }
  let last_pt = match edges[edges.length() - 1] {
    Line(_, b) => b
    Cubic(_, _, _, b) => b
  }
  let segments : Array[Array[Double]] = [[last_pt.x, last_pt.y]]
  for i = edges.length() - 1; i >= 0; i = i - 1 {
    match edges[i] {
      Line(a, _) =>
        if !(i == 0 && c.closed && a.x == last_pt.x && a.y == last_pt.y) {
          segments.push([a.x, a.y])
        }
      Cubic(p0, c1, c2, _) =>
        segments.push([c2.x, c2.y, c1.x, c1.y, p0.x, p0.y])
    }
  }
  { segments, closed: c.closed, }
}

///|
fn vec_cross(a : Point, b : Point) -> Double {
  a.x * b.y - a.y * b.x
}

///|
/// Exact signed area winding of a vertex loop (straight or cubic) in y-down
/// space, matching PointsPath::measureWinding: 1 clockwise, -1 CCW, 0 collapsed.
fn measure_vertices_winding(vs : Array[Vertex], closed : Bool) -> Int32 {
  let count = vs.length()
  if count < 2 {
    return 0
  }
  let origin = vs[0].p
  let mut p0 = pt(0.0, 0.0)
  let mut area = 0.0
  let mut min_x = 0.0
  let mut min_y = 0.0
  let mut max_x = 0.0
  let mut max_y = 0.0
  let segs = if closed { count } else { count - 1 }
  for i in 0..<segs {
    let from = vs[i]
    let to = vs[(i + 1) % count]
    let p3 = origin.to(to.p)
    let p1 = origin.to(from.outgoing)
    let p2 = origin.to(to.incoming)
    area += 6.0 * vec_cross(p0, p1) +
      3.0 * vec_cross(p0, p2) +
      vec_cross(p0, p3) +
      3.0 * vec_cross(p1, p2) +
      3.0 * vec_cross(p1, p3) +
      6.0 * vec_cross(p2, p3)
    for p in [p1, p2, p3] {
      if p.x < min_x {
        min_x = p.x
      }
      if p.y < min_y {
        min_y = p.y
      }
      if p.x > max_x {
        max_x = p.x
      }
      if p.y > max_y {
        max_y = p.y
      }
    }
    p0 = p3
  }
  area = area / 20.0
  let extent = (max_x - min_x).max(max_y - min_y)
  if !area.is_finite() || area.abs() <= 1.0e-5 * extent * extent {
    0
  } else if area < 0.0 {
    -1
  } else {
    1
  }
}

///|
fn Frame::raw_points_vertices(f : Frame, path_id : Int32) -> Array[Vertex] {
  let nodes : Array[Vertex] = []
  for child in f.children[path_id] {
    match f.objects[child].kind {
      5 | 6 | 34 | 35 => nodes.push(f.path_vertex(child))
      _ => ()
    }
  }
  nodes
}

///|
fn Frame::skin_winding_sign(
  f : Frame,
  skin_id : Int32,
  overrides : Map[Int32, Matrix],
) -> Int32 {
  let bones = f.skin_bones(skin_id, overrides)
  let mut any_mirrored = false
  let mut any_upright = false
  for i in 1..<bones.length() {
    let sign = matrix_orientation(bones[i])
    if sign < 0 {
      any_mirrored = true
    } else if sign > 0 {
      any_upright = true
    }
  }
  if any_mirrored == any_upright {
    0
  } else if any_mirrored {
    -1
  } else {
    1
  }
}

///|
/// Match PointsPath::winding: 1 when the path as drawn winds clockwise, -1
/// counter-clockwise. Unskinned paths honor ShapePathFlags::isCounterClockwise
/// (key 128 bit 1); skinned paths track bind winding times bone mirroring.
fn Frame::points_path_winding(
  f : Frame,
  path_id : Int32,
  closed : Bool,
  overrides : Map[Int32, Matrix],
) -> Int32 {
  let authored = if (f.uint(path_id, 128, 0U) & 2U) == 0U { 1 } else { -1 }
  match f.path_skin(path_id) {
    None => authored
    Some(skin_id) => {
      let bind = f.matrix_props(skin_id, 104, 105, 106, 107, 108, 109)
      let bind_vs = f.raw_points_vertices(path_id)
      let winding_ref = measure_vertices_winding(bind_vs, closed) *
        matrix_orientation(bind)
      let sign = f.skin_winding_sign(skin_id, overrides)
      if sign != 0 && winding_ref != 0 {
        return winding_ref * sign
      }
      let deformed_vs = f.skinned_vertices(path_id, skin_id, overrides)
      let measured = measure_vertices_winding(deformed_vs, closed)
      if measured == 0 {
        authored
      } else {
        measured
      }
    }
  }
}

///|
/// Match PathComposer::drawsBackwardsClockwise: true when a path must be
/// emitted backwards so solids wind clockwise and holes counter-clockwise in
/// their owning shape's local space.
fn Frame::path_draws_backwards_clockwise(
  f : Frame,
  path_id : Int32,
  local_transform : Matrix,
  closed : Bool,
  overrides : Map[Int32, Matrix],
) -> Bool {
  let is_hole = f.num(path_id, 770, 0.0) != 0.0
  let is_not_cw = if f.objects[path_id].kind == 16 {
    matrix_det(local_transform) *
    f.points_path_winding(path_id, closed, overrides).to_double() <
    0.0
  } else {
    false
  }
  is_not_cw != is_hole
}
