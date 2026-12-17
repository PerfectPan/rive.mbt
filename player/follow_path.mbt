///|
fn is_path_kind(kind : Int32) -> Bool {
  match kind {
    4 | 7 | 8 | 16 | 51 | 52 | 619 => true
    _ => false
  }
}

///|
fn normalize_dir(dx : Double, dy : Double) -> Point {
  let len = (dx * dx + dy * dy).sqrt()
  if !len.is_finite() || len <= TRIM_EPS {
    pt(0.0, 0.0)
  } else {
    pt(dx / len, dy / len)
  }
}

///|
fn cubic_pos_tan(
  p0 : Point,
  p1 : Point,
  p2 : Point,
  p3 : Point,
  t : Double,
) -> (Point, Point) {
  let u = t.clamp(min=0.0, max=1.0)
  let pos = eval_cubic_point(p0, p1, p2, p3, u)
  let mt = 1.0 - u
  let dx = 3.0 * mt * mt * (p1.x - p0.x) +
    6.0 * mt * u * (p2.x - p1.x) +
    3.0 * u * u * (p3.x - p2.x)
  let dy = 3.0 * mt * mt * (p1.y - p0.y) +
    6.0 * mt * u * (p2.y - p1.y) +
    3.0 * u * u * (p3.y - p2.y)
  let mut tan = normalize_dir(dx, dy)
  if tan.x == 0.0 && tan.y == 0.0 {
    // Handle zero-derivative endpoints (e.g. coinciding control handle) by
    // stepping slightly along the curve or falling back to chord direction.
    if u < 0.5 {
      let probe = eval_cubic_point(p0, p1, p2, p3, (u + 1.0e-3).min(1.0))
      tan = normalize_dir(probe.x - pos.x, probe.y - pos.y)
    } else {
      let probe = eval_cubic_point(p0, p1, p2, p3, (u - 1.0e-3).max(0.0))
      tan = normalize_dir(pos.x - probe.x, pos.y - probe.y)
    }
    if tan.x == 0.0 && tan.y == 0.0 {
      tan = normalize_dir(p3.x - p0.x, p3.y - p0.y)
    }
  }
  (pos, tan)
}

///|
/// The position and unit tangent `dist` units along one measured edge.
fn edge_pos_tan(edge : TrimEdge, dist : Double) -> (Point, Point) {
  let local_d = dist.clamp(min=0.0, max=edge.len)
  match edge.kind {
    Line(a, b) => {
      let t = if edge.len > TRIM_EPS { local_d / edge.len } else { 0.0 }
      (lerp_point(a, b, t), normalize_dir(b.x - a.x, b.y - a.y))
    }
    Cubic(p0, p1, p2, p3, samples) => {
      let t = cubic_t_at_dist(samples, local_d, edge.len)
      cubic_pos_tan(p0, p1, p2, p3, t)
    }
  }
}

///|
fn contour_pos_tan(mc : MeasuredContour, raw_dist : Double) -> (Point, Point) {
  let d = raw_dist.clamp(min=0.0, max=mc.length)
  let n = mc.edges.length()
  if n == 0 {
    return (pt(0.0, 0.0), pt(0.0, 0.0))
  }
  let mut idx = n - 1
  for i in 0..<n {
    if mc.edges[i].cum_end >= d {
      idx = i
      break
    }
  }
  let edge = mc.edges[idx]
  edge_pos_tan(edge, d - (edge.cum_end - edge.len))
}

///|
/// Measure all finite contours once so multi-item callers (such as
/// `ListFollowPathConstraint`) avoid rebuilding arc-length tables per row.
fn measure_follow_contours(
  contours : Array[Contour],
  tolerance~ : Double = 0.5,
) -> (Array[MeasuredContour], Double) {
  let measured : Array[MeasuredContour] = []
  let mut total_length = 0.0
  for c in contours {
    if measure_contour_wang(c, tolerance~) is Some(mc) {
      total_length += mc.length
      measured.push(mc)
    }
  }
  (measured, total_length)
}

///|
/// Sample `(position, unit_tangent)` at normalized progress `raw_pct` on a
/// pre-measured contour list. Mirrors `PathMeasure::atPercentage`: wraps
/// negative and `> 1` values modulo 1, preserves `1.0` at the path end, and
/// returns finite fallback coordinates for empty or zero-length contours.
fn sample_measured_contours_at_pct(
  measured : Array[MeasuredContour],
  total_length : Double,
  contours : Array[Contour],
  raw_pct : Double,
) -> (Point, Point) {
  if contours.is_empty() || !raw_pct.is_finite() {
    return (pt(0.0, 0.0), pt(0.0, 0.0))
  }
  if measured.is_empty() || total_length <= TRIM_EPS {
    // Degenerate zero-length contour: land on first finite vertex if present.
    for c in contours {
      if c.segments.length() > 0 && c.segments[0].length() >= 2 {
        let sx = c.segments[0][0]
        let sy = c.segments[0][1]
        if sx.is_finite() && sy.is_finite() {
          return (pt(sx, sy), pt(0.0, 0.0))
        }
      }
    }
    return (pt(0.0, 0.0), pt(0.0, 0.0))
  }
  let pct = if raw_pct < 0.0 {
    let m = raw_pct % 1.0
    if m == 0.0 {
      0.0
    } else {
      1.0 + m
    }
  } else if raw_pct > 1.0 {
    raw_pct % 1.0
  } else {
    raw_pct
  }
  let mut rem = (total_length * pct).clamp(min=0.0, max=total_length)
  for i in 0..<measured.length() {
    let mc = measured[i]
    if rem <= mc.length || i == measured.length() - 1 {
      return contour_pos_tan(mc, rem)
    }
    rem -= mc.length
  }
  (pt(0.0, 0.0), pt(0.0, 0.0))
}

///|
fn Frame::collect_path_contour(
  f : Frame,
  path_id : Int32,
  worlds : Map[Int32, Matrix],
  out : Array[Contour],
  mode~ : PathRead = Current,
  path_sizes? : Map[Int32, (Double, Double)],
) -> Unit {
  let kind = f.objects[path_id].kind
  guard is_path_kind(kind) else { return }
  let (vertices, closed, matrix) = if kind == 16 &&
    f.path_skin(path_id) is Some(skin) {
    (
      f.skinned_vertices(path_id, skin, worlds),
      f.num(path_id, 32, 0.0) != 0.0,
      identity(),
    )
  } else {
    let (vertices, closed) = match mode {
      Deferred => {
        guard f.measured_paths.get(path_id) is Some(saved) else { return }
        saved
      }
      Current | Record => {
        let vs = f.vertices(path_id, path_sizes?)
        let closed = !(kind is (16 | 619)) || f.num(path_id, 32, 0.0) != 0.0
        if mode is Record {
          // Why: only list paths reuse the mutable array between frames.
          let saved = if kind == 619 { vs.copy() } else { vs }
          f.measured_paths[path_id] = (saved, closed)
        }
        (vs, closed)
      }
    }
    (vertices, closed, world_of(f, path_id, worlds))
  }
  guard vertices.length() > 1 else { return }
  let path = contour(vertices, closed, matrix, list_path=kind == 619)
  if f.node_slices.by_target.get(path_id) is Some(node) {
    f.slice_outline(node, [path], identity(), worlds)
  }
  out.push(path)
}

///|
fn Frame::collect_shape_follow_contours(
  f : Frame,
  container_id : Int32,
  worlds : Map[Int32, Matrix],
  collapsed : Array[Bool],
  out : Array[Contour],
  mode~ : PathRead = Current,
  path_sizes? : Map[Int32, (Double, Double)],
) -> Unit {
  for child in f.children[container_id] {
    if is_collapsed(collapsed, child) {
      continue
    }
    let kind = f.objects[child].kind
    if is_path_kind(kind) {
      f.collect_path_contour(child, worlds, out, mode~, path_sizes?)
    } else if kind is (2 | 40 | 41 | 147 | 508) {
      f.collect_shape_follow_contours(
        child,
        worlds,
        collapsed,
        out,
        mode~,
        path_sizes?,
      )
    }
  }
}

///|
/// Mirrors `FollowPathConstraint::targetTransform(distanceOffset)` using a
/// pre-measured path contour list. Shared by `FollowPathConstraint (165)` and
/// `ListFollowPathConstraint (625)`.
fn follow_path_target_transform(
  f : Frame,
  owner : Int32,
  target : Int32,
  target_kind : Int32,
  worlds : Map[Int32, Matrix],
  measured : Array[MeasuredContour],
  total_length : Double,
  contours : Array[Contour],
  dist_pct : Double,
  strength : Double,
  orient : Bool,
  use_offset : Bool,
) -> Matrix {
  let mut tb = world_of(f, target, worlds)
  if target_kind == 3 || is_path_kind(target_kind) {
    let (pos, tan) = sample_measured_contours_at_pct(
      measured, total_length, contours, dist_pct,
    )
    if orient {
      let comp_b = tb.decompose()
      let two_pi = @math.PI * 2.0
      let tan_rot = @math.atan2(tan.y, tan.x)
      let angle_b = comp_b.rotation % two_pi
      let mut diff = tan_rot - angle_b
      if diff > @math.PI {
        diff -= two_pi
      } else if diff < -@math.PI {
        diff += two_pi
      }
      let rot = if diff.is_finite() {
        angle_b + diff * strength
      } else {
        angle_b
      }
      let c = @math.cos(rot)
      let s = @math.sin(rot)
      tb = { a: c, b: s, c: -s, d: c, x: 0.0, y: 0.0, }
    }
    let off = if use_offset { f.component_xy(owner) } else { pt(0.0, 0.0) }
    tb = { ..tb, x: pos.x + off.x, y: pos.y + off.y, }
  }
  tb
}

///|
/// Mirrors `FollowPathConstraint::constrainHelper`: maps `target_m` through
/// `sourceSpace` / `destSpace` and blends translation + optional tangent
/// rotation into `comp_transform` while preserving scale and skew.
fn follow_path_constrain_transform(
  f : Frame,
  cid : Int32,
  target : Int32,
  comp_transform : Matrix,
  parent_world : Matrix,
  target_m : Matrix,
  worlds : Map[Int32, Matrix],
  strength : Double,
  orient : Bool,
) -> Matrix? {
  let mut tb = target_m
  if f.num(cid, 179, 0.0) == 1.0 {
    guard invert_matrix(parent_world_of(f, target, worlds)) is Some(inv) else {
      return None
    }
    tb = inv.concat(tb)
  }
  if f.num(cid, 180, 0.0) == 1.0 {
    tb = parent_world.concat(tb)
  }
  let comp_a = comp_transform.decompose()
  let comp_b = tb.decompose()
  let ti = 1.0 - strength
  let rot = if orient {
    comp_b.rotation
  } else {
    comp_a.rotation % (@math.PI * 2.0)
  }
  Some(
    compose_decomposed({
      x: comp_a.x * ti + comp_b.x * strength,
      y: comp_a.y * ti + comp_b.y * strength,
      scale_x: comp_a.scale_x,
      scale_y: comp_a.scale_y,
      rotation: rot,
      skew: comp_a.skew,
    }),
  )
}

///|
fn apply_follow_path_constraint(
  f : Frame,
  cid : Int32,
  owner : Int32,
  target : Int32,
  worlds : Map[Int32, Matrix],
  collapsed : Array[Bool],
) -> Unit {
  if target <= 0 || is_collapsed(collapsed, target) {
    return
  }
  let target_kind = f.objects[target].kind
  let strength = f.num(cid, 172, 1.0)
  let orient = f.num(cid, 364, 1.0) != 0.0
  let use_offset = f.num(cid, 365, 0.0) != 0.0
  let dist_pct = f.num(cid, 363, 0.0)
  let contours : Array[Contour] = []
  if target_kind == 3 {
    f.collect_shape_follow_contours(target, worlds, collapsed, contours)
  } else if is_path_kind(target_kind) {
    f.collect_path_contour(target, worlds, contours)
  }
  let (measured, total_length) = measure_follow_contours(contours)
  let tb = follow_path_target_transform(
    f, owner, target, target_kind, worlds, measured, total_length, contours, dist_pct,
    strength, orient, use_offset,
  )
  let world_a = world_of(f, owner, worlds)
  if follow_path_constrain_transform(
      f,
      cid,
      target,
      world_a,
      parent_world_of(f, owner, worlds),
      tb,
      worlds,
      strength,
      orient,
    )
    is Some(next_m) {
    worlds[owner] = next_m
  }
}

///|
/// Register dependencies from a FollowPath target's child paths and skin bones
/// to the constrained owner so target geometry updates before measurement.
fn add_follow_path_deps(
  objects : Array[@rive.RivObject],
  children : Array[Array[Int32]],
  target : Int32,
  owner : Int32,
  is_node : Array[Bool],
  dependents : Array[Array[Int32]],
  indegree : Array[Int32],
) -> Unit {
  let queue : Array[Int32] = [target]
  let mut head = 0
  while head < queue.length() {
    let cur = queue[head]
    head += 1
    let kind = objects[cur].kind
    if cur != target && is_node[cur] {
      add_dep_edge(dependents, indegree, cur, owner)
    }
    if kind == 16 {
      for sub in children[cur] {
        if objects[sub].kind == 43 {
          for t in children[sub] {
            if objects[t].kind == 44 {
              let bone_id = int_field(objects[t], 95, -1)
              if bone_id > 0 && bone_id < objects.length() && is_node[bone_id] {
                add_dep_edge(dependents, indegree, bone_id, owner)
              }
            }
          }
        }
      }
    } else if kind is (2 | 3 | 40 | 41 | 147 | 508) {
      for sub in children[cur] {
        let sk = objects[sub].kind
        if is_path_kind(sk) || sk is (2 | 40 | 41 | 147 | 508) {
          queue.push(sub)
        }
      }
    }
  }
}
