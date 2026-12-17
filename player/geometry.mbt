///|
priv struct Point {
  x : Double
  y : Double
}

///|
fn pt(x : Double, y : Double) -> Point {
  { x, y, }
}

///|
fn Point::plus(p : Point, v : Point, scale : Double) -> Point {
  pt(p.x + v.x * scale, p.y + v.y * scale)
}

///|
fn Point::to(p : Point, end : Point) -> Point {
  pt(end.x - p.x, end.y - p.y)
}

///|
fn Point::length(p : Point) -> Double {
  (p.x * p.x + p.y * p.y).sqrt()
}

///|
fn Point::polar(p : Point, angle : Double, distance : Double) -> Point {
  p.plus(pt(@math.cos(angle), @math.sin(angle)), distance)
}

///|
fn Point::rotate(p : Point, center : Point, angle : Double) -> Point {
  let v = center.to(p)
  let c = @math.cos(angle)
  let s = @math.sin(angle)
  pt(center.x + v.x * c - v.y * s, center.y + v.x * s + v.y * c)
}

///|
priv struct Vertex {
  p : Point
  incoming : Point
  outgoing : Point
  radius : Double
}

///|
fn vertex(p : Point, radius : Double) -> Vertex {
  { p, incoming: p, outgoing: p, radius, }
}

///|
fn cubic(p : Point, incoming : Point, outgoing : Point) -> Vertex {
  { p, incoming, outgoing, radius: 0.0, }
}

///|
/// Round against adjacent handles, not just endpoints. This matters when
/// a straight vertex shares a segment with a cubic vertex.
fn rounded(source : Array[Vertex]) -> Array[Vertex] {
  if source.length() < 2 || !source.iter().any(v => v.radius != 0.0) {
    return source
  }
  let out = []
  let n = source.length()
  for i, v in source {
    if v.radius == 0.0 {
      out.push(v)
      continue
    }
    let left = v.p.to(source[(i + n - 1) % n].outgoing)
    let right = v.p.to(source[(i + 1) % n].incoming)
    let l = left.length()
    let r = right.length()
    let rad = v.radius.abs().min(l / 2.0).min(r / 2.0)
    if rad < 0.000000001 {
      out.push(v)
      continue
    }
    let dot = left.x * right.x + left.y * right.y
    let cross = left.x * right.y - left.y * right.x
    let angle = @math.atan2(cross, dot).abs()
    let factor = if angle < @math.PI / 2.0 {
      1.0 + @math.cos(angle)
    } else {
      2.0 - @math.sin(angle)
    }
    let inset = rad - rad.min(4.0 / 3.0 * @math.tan(angle / 4.0) * rad * factor)
    let enter = v.p.plus(left, rad / l)
    let exit = v.p.plus(right, rad / r)
    let c1 = v.p.plus(left, inset / l)
    let c2 = v.p.plus(right, inset / r)
    // A negative radius turns the same arc inward.
    let turn = if v.radius < 0.0 { @math.atan2(cross, -dot) } else { 0.0 }
    out.push(cubic(enter, enter, c1.rotate(enter, turn)))
    out.push(cubic(exit, c2.rotate(exit, -turn), exit))
  }
  out
}

///|
fn Frame::path_vertex(f : Frame, id : Int32) -> Vertex {
  let p = pt(f.num(id, 24, 0), f.num(id, 25, 0))
  match f.objects[id].kind {
    6 =>
      cubic(
        p,
        p.polar(f.num(id, 84, 0), f.num(id, 85, 0)),
        p.polar(f.num(id, 86, 0), f.num(id, 87, 0)),
      )
    34 => {
      let a = f.num(id, 79, 0)
      cubic(p, p.polar(a, -f.num(id, 80, 0)), p.polar(a, f.num(id, 81, 0)))
    }
    35 => {
      let a = f.num(id, 82, 0)
      let d = f.num(id, 83, 0)
      cubic(p, p.polar(a, -d), p.polar(a, d))
    }
    _ => vertex(p, f.num(id, 26, 0))
  }
}

///|
fn Frame::vertices(
  f : Frame,
  id : Int32,
  path_sizes? : Map[Int32, (Double, Double)],
) -> Array[Vertex] {
  let kind = f.objects[id].kind
  if kind == 619 {
    return match f.list_paths.get(id) {
      Some(state) => state.vertices
      None => []
    }
  }
  if kind == 16 {
    let nodes = []
    for child in f.children[id] {
      match f.objects[child].kind {
        5 | 6 | 34 | 35 => nodes.push(f.path_vertex(child))
        _ => ()
      }
    }
    return rounded(nodes)
  }
  let (w, h) = match path_sizes {
    Some(m) =>
      match m.get(id) {
        Some(sz) => sz
        None => (f.num(id, 20, 0), f.num(id, 21, 0))
      }
    None => (f.num(id, 20, 0), f.num(id, 21, 0))
  }
  let x = -w * f.num(id, 123, 0.5)
  let y = -h * f.num(id, 124, 0.5)
  let right = x + w
  let bottom = y + h
  let cx = x + w / 2.0
  let cy = y + h / 2.0
  match kind {
    4 => {
      let dx = w * 0.276142375
      let dy = h * 0.276142375
      [
        cubic(pt(cx, y), pt(cx - dx, y), pt(cx + dx, y)),
        cubic(pt(right, cy), pt(right, cy - dy), pt(right, cy + dy)),
        cubic(pt(cx, bottom), pt(cx + dx, bottom), pt(cx - dx, bottom)),
        cubic(pt(x, cy), pt(x, cy + dy), pt(x, cy - dy)),
      ]
    }
    7 => {
      let radius = f.num(id, 31, 0)
      let corner = fn(key) {
        if f.num(id, 164, 1) != 0 {
          radius
        } else {
          f.num(id, key, 0)
        }
      }
      rounded([
        vertex(pt(x, y), radius),
        vertex(pt(right, y), corner(161)),
        vertex(pt(right, bottom), corner(163)),
        vertex(pt(x, bottom), corner(162)),
      ])
    }
    8 =>
      [
        vertex(pt(cx, y), 0),
        vertex(pt(right, bottom), 0),
        vertex(pt(x, bottom), 0),
      ]
    51 | 52 => {
      let count = f.num(id, 125, 5).to_int().clamp(min=2, max=512) *
        (if kind == 52 { 2 } else { 1 })
      let radius = f.num(id, 126, 0)
      let inner = f.num(id, 127, 0.5)
      rounded(
        Array::makei(count, fn(i) {
          let a = @math.PI * (2.0 * i.to_double() / count.to_double() - 0.5)
          let k = if kind == 52 && i % 2 == 1 { inner } else { 1.0 }
          vertex(
            pt(cx + w / 2.0 * k * @math.cos(a), cy + h / 2.0 * k * @math.sin(a)),
            radius,
          )
        }),
      )
    }
    _ => []
  }
}

///|
/// Affine transform in Canvas order. A point `(u, v)` maps to `(a*u + c*v + x,
/// b*u + d*v + y)`.
#derive(ToJson)
pub struct Matrix {
  a : Double
  b : Double
  c : Double
  d : Double
  x : Double
  y : Double
}

///|
fn identity() -> Matrix {
  { a: 1, b: 0, c: 0, d: 1, x: 0, y: 0, }
}

///|
fn Matrix::concat(m : Matrix, n : Matrix) -> Matrix {
  {
    a: m.a * n.a + m.c * n.b,
    b: m.b * n.a + m.d * n.b,
    c: m.a * n.c + m.c * n.d,
    d: m.b * n.c + m.d * n.d,
    x: m.a * n.x + m.c * n.y + m.x,
    y: m.b * n.x + m.d * n.y + m.y,
  }
}

///|
fn Matrix::apply(m : Matrix, p : Point) -> Point {
  pt(m.a * p.x + m.c * p.y + m.x, m.b * p.x + m.d * p.y + m.y)
}

///|
fn Matrix::apply_dir(m : Matrix, v : Point) -> Point {
  pt(m.a * v.x + m.c * v.y, m.b * v.x + m.d * v.y)
}

///|
priv struct Decomposed {
  x : Double
  y : Double
  scale_x : Double
  scale_y : Double
  rotation : Double
  skew : Double
}

///|
fn Matrix::decompose(m : Matrix) -> Decomposed {
  let rotation = @math.atan2(m.b, m.a)
  let denom = m.a * m.a + m.b * m.b
  let scale_x = denom.sqrt()
  let scale_y = if scale_x == 0.0 {
    0.0
  } else {
    (m.a * m.d - m.c * m.b) / scale_x
  }
  let skew = @math.atan2(m.a * m.c + m.b * m.d, denom)
  { x: m.x, y: m.y, scale_x, scale_y, rotation, skew, }
}

///|
fn compose_rotation(c : Decomposed, rotation : Double) -> Matrix {
  let cos_r = @math.cos(rotation)
  let sin_r = @math.sin(rotation)
  let a = cos_r * c.scale_x
  let b = sin_r * c.scale_x
  let mut m_c = -sin_r * c.scale_y
  let mut m_d = cos_r * c.scale_y
  if c.skew != 0.0 {
    m_c = a * c.skew + m_c
    m_d = b * c.skew + m_d
  }
  { a, b, c: m_c, d: m_d, x: c.x, y: c.y, }
}

///|
fn Matrix::invert_or_identity(m : Matrix) -> Matrix {
  let det = m.a * m.d - m.b * m.c
  if !det.is_finite() || det == 0.0 {
    return identity()
  }
  let inv = 1.0 / det
  if !inv.is_finite() {
    return identity()
  }
  {
    a: m.d * inv,
    b: -m.b * inv,
    c: -m.c * inv,
    d: m.a * inv,
    x: (m.c * m.y - m.d * m.x) * inv,
    y: (m.b * m.x - m.a * m.y) * inv,
  }
}

///|
fn rotation_scale(
  angle : Double,
  sx : Double,
  sy : Double,
  x : Double,
  y : Double,
) -> Matrix {
  let c = @math.cos(angle)
  let s = @math.sin(angle)
  { a: c * sx, b: s * sx, c: -s * sy, d: c * sy, x, y, }
}

///|
fn Frame::transform(f : Frame, id : Int32) -> Matrix {
  let (x, y) = match f.objects[id].kind {
    41 => (f.num(id, 90, 0), f.num(id, 91, 0))
    40 => {
      let parent = int_field(f.objects[id], 5, 0)
      let px = if parent > 0 &&
        f.objects.get(parent) is Some(p) &&
        (p.kind == 40 || p.kind == 41) {
        f.num(parent, 89, 0)
      } else {
        0.0
      }
      (px, 0.0)
    }
    _ => (f.num(id, 13, 0), f.num(id, 14, 0))
  }
  rotation_scale(f.num(id, 15, 0), f.num(id, 16, 1), f.num(id, 17, 1), x, y)
}

///|
/// The first pair moves. Subsequent pairs and sextuples draw lines and
/// cubic curves respectively, all in the containing shape's coordinates.
#derive(ToJson)
pub struct Contour {
  segments : Array[Array[Double]]
  closed : Bool
}

///|
fn contour(
  vs : Array[Vertex],
  closed : Bool,
  matrix : Matrix,
  list_path~ : Bool = false,
) -> Contour {
  let segments : Array[Array[Double]] = []
  if vs.length() > 0 && (!list_path || vs.length() > 1) {
    let start = matrix.apply(vs[0].p)
    segments.push([start.x, start.y])
    let n = vs.length()
    let stop = if closed { n + 1 } else { n }
    for i in 1..<stop {
      let prev = vs[i - 1]
      let next = vs[i % n]
      let p = matrix.apply(next.p)
      // Why: even a straight segment of a ListPath is a cubic. The
      // reference drops a segment only when all four points coincide.
      let handles = prev.outgoing.x != prev.p.x ||
        prev.outgoing.y != prev.p.y ||
        next.incoming.x != next.p.x ||
        next.incoming.y != next.p.y
      if handles ||
        (list_path && (prev.p.x != next.p.x || prev.p.y != next.p.y)) {
        let l = matrix.apply(prev.outgoing)
        let r = matrix.apply(next.incoming)
        segments.push([l.x, l.y, r.x, r.y, p.x, p.y])
      } else if !list_path && i < n {
        segments.push([p.x, p.y])
      }
    }
  }
  { segments, closed, }
}
