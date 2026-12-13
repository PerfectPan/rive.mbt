///|
fn is_path_kind(kind : Int32) -> Bool {
  match kind {
    4 | 7 | 8 | 16 | 51 | 52 => true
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
fn cubic_eval_pos(
  p0 : Point,
  p1 : Point,
  p2 : Point,
  p3 : Point,
  t : Double,
) -> Point {
  let (_, _, _, mid, _, _, _) = split_cubic(p0, p1, p2, p3, t)
  mid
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
  let pos = cubic_eval_pos(p0, p1, p2, p3, u)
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
      let probe = cubic_eval_pos(p0, p1, p2, p3, (u + 1.0e-3).min(1.0))
      tan = normalize_dir(probe.x - pos.x, probe.y - pos.y)
    } else {
      let probe = cubic_eval_pos(p0, p1, p2, p3, (u - 1.0e-3).max(0.0))
      tan = normalize_dir(pos.x - probe.x, pos.y - probe.y)
    }
    if tan.x == 0.0 && tan.y == 0.0 {
      tan = normalize_dir(p3.x - p0.x, p3.y - p0.y)
    }
  }
  (pos, tan)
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
  let start_d = edge.cum_end - edge.len
  let local_d = (d - start_d).clamp(min=0.0, max=edge.len)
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
/// Match Rive's PathMeasure::atPercentage: wrap negative and >1 values modulo 1,
/// preserve 1.0 at the end of the path, and return zero pos/tan for degenerate
/// or empty paths.
fn sample_contours_at_pct(
  contours : Array[Contour],
  raw_pct : Double,
) -> (Point, Point) {
  if contours.is_empty() || !raw_pct.is_finite() {
    return (pt(0.0, 0.0), pt(0.0, 0.0))
  }
  let measured : Array[MeasuredContour] = []
  let mut total_length = 0.0
  for c in contours {
    if measure_contour(c) is Some(mc) {
      total_length += mc.length
      measured.push(mc)
    }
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
) -> Unit {
  let kind = f.objects[path_id].kind
  if kind == 16 {
    let closed = f.num(path_id, 32, 0.0) != 0.0
    match f.path_skin(path_id) {
      Some(skin_id) => {
        let vs = f.skinned_vertices(path_id, skin_id, worlds)
        if vs.length() > 1 {
          out.push(contour(vs, closed, identity()))
        }
      }
      None => {
        let vs = f.vertices(path_id)
        if vs.length() > 1 {
          out.push(contour(vs, closed, world_of(f, path_id, worlds)))
        }
      }
    }
  } else if is_path_kind(kind) {
    let vs = f.vertices(path_id)
    if vs.length() > 1 {
      out.push(contour(vs, true, world_of(f, path_id, worlds)))
    }
  }
}

///|
fn Frame::collect_shape_follow_contours(
  f : Frame,
  container_id : Int32,
  worlds : Map[Int32, Matrix],
  collapsed : Array[Bool],
  out : Array[Contour],
) -> Unit {
  for child in f.children[container_id] {
    if is_collapsed(collapsed, child) {
      continue
    }
    let kind = f.objects[child].kind
    if is_path_kind(kind) {
      f.collect_path_contour(child, worlds, out)
    } else if kind == 2 || kind == 40 || kind == 41 || kind == 147 {
      f.collect_shape_follow_contours(child, worlds, collapsed, out)
    }
  }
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
  let mut tb = world_of(f, target, worlds)
  if target_kind == 3 || is_path_kind(target_kind) {
    let contours : Array[Contour] = []
    if target_kind == 3 {
      f.collect_shape_follow_contours(target, worlds, collapsed, contours)
    } else {
      f.collect_path_contour(target, worlds, contours)
    }
    let (pos, tan) = sample_contours_at_pct(contours, dist_pct)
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
  if f.num(cid, 179, 0.0) == 1.0 {
    guard invert_matrix(parent_world_of(f, target, worlds)) is Some(inv) else {
      return
    }
    tb = inv.concat(tb)
  }
  if f.num(cid, 180, 0.0) == 1.0 {
    tb = parent_world_of(f, owner, worlds).concat(tb)
  }
  let world_a = world_of(f, owner, worlds)
  let comp_a = world_a.decompose()
  let comp_b = tb.decompose()
  let ti = 1.0 - strength
  let rot = if orient {
    comp_b.rotation
  } else {
    comp_a.rotation % (@math.PI * 2.0)
  }
  worlds[owner] = compose_decomposed({
    x: comp_a.x * ti + comp_b.x * strength,
    y: comp_a.y * ti + comp_b.y * strength,
    scale_x: comp_a.scale_x,
    scale_y: comp_a.scale_y,
    rotation: rot,
    skew: comp_a.skew,
  })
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
    } else if kind == 3 || kind == 2 || kind == 40 || kind == 41 || kind == 147 {
      for sub in children[cur] {
        let sk = objects[sub].kind
        if is_path_kind(sk) || sk == 2 || sk == 40 || sk == 41 || sk == 147 {
          queue.push(sub)
        }
      }
    }
  }
}
