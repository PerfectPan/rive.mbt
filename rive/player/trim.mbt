///|
const TRIM_EPS : Double = 1.0e-9

///|
const CUBIC_FLAT_TOL_ABS : Double = 1.0e-6

///|
const CUBIC_FLAT_TOL_REL : Double = 1.0e-4

///|
const MAX_CUBIC_DEPTH : Int32 = 7

///|
const MAX_CUBIC_SAMPLES : Int32 = 128

///|
priv struct ArcSample {
  t : Double
  dist : Double
}

///|
priv enum TrimEdgeKind {
  Line(Point, Point)
  Cubic(Point, Point, Point, Point, Array[ArcSample])
}

///|
priv struct TrimEdge {
  kind : TrimEdgeKind
  len : Double
  cum_end : Double
}

///|
priv struct MeasuredContour {
  edges : Array[TrimEdge]
  length : Double
  closed : Bool
}

///|
priv struct PathBuilder {
  out : Array[Contour]
  mut cur : Array[Array[Double]]
  mut closed : Bool
  fill : Bool
}

///|
fn wrap_mod(v : Double, modulus : Double) -> Double {
  let w = v - @math.floor(v / modulus) * modulus
  if w >= modulus || w < 0.0 {
    0.0
  } else {
    w
  }
}

///|
fn wrap_unit(v : Double) -> Double {
  wrap_mod(v, 1.0)
}

///|
fn point_dist(a : Point, b : Point) -> Double {
  a.to(b).length()
}

///|
fn lerp_point(a : Point, b : Point, t : Double) -> Point {
  pt(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t)
}

///|
fn split_cubic(
  p0 : Point,
  p1 : Point,
  p2 : Point,
  p3 : Point,
  t : Double,
) -> (Point, Point, Point, Point, Point, Point, Point) {
  let a = lerp_point(p0, p1, t)
  let b = lerp_point(p1, p2, t)
  let c = lerp_point(p2, p3, t)
  let d = lerp_point(a, b, t)
  let e = lerp_point(b, c, t)
  let m = lerp_point(d, e, t)
  (p0, a, d, m, e, c, p3)
}

///|
fn sub_cubic(
  p0 : Point,
  p1 : Point,
  p2 : Point,
  p3 : Point,
  t0 : Double,
  t1 : Double,
) -> (Point, Point, Point, Point) {
  let a0 = t0.clamp(min=0.0, max=1.0)
  let a1 = t1.clamp(min=0.0, max=1.0)
  if a0 <= TRIM_EPS && a1 >= 1.0 - TRIM_EPS {
    return (p0, p1, p2, p3)
  }
  if a0 <= TRIM_EPS {
    let (l0, l1, l2, l3, _, _, _) = split_cubic(p0, p1, p2, p3, a1)
    return (l0, l1, l2, l3)
  }
  if a1 >= 1.0 - TRIM_EPS {
    let (_, _, _, r0, r1, r2, r3) = split_cubic(p0, p1, p2, p3, a0)
    return (r0, r1, r2, r3)
  }
  let (l0, l1, l2, l3, _, _, _) = split_cubic(p0, p1, p2, p3, a1)
  let u = (a0 / a1).clamp(min=0.0, max=1.0)
  let (_, _, _, r0, r1, r2, r3) = split_cubic(l0, l1, l2, l3, u)
  (r0, r1, r2, r3)
}

///|
fn sample_cubic_recursive(
  p0 : Point,
  p1 : Point,
  p2 : Point,
  p3 : Point,
  t0 : Double,
  t1 : Double,
  depth : Int32,
  tol : Double,
  samples : Array[ArcSample],
  acc : Double,
) -> Double {
  let q1 = lerp_point(p0, p3, 1.0 / 3.0)
  let q2 = lerp_point(p0, p3, 2.0 / 3.0)
  let dev = point_dist(p1, q1).max(point_dist(p2, q2))
  let (l0, l1, l2, mid, r1, r2, r3) = split_cubic(p0, p1, p2, p3, 0.5)
  if dev <= tol ||
    depth >= MAX_CUBIC_DEPTH ||
    samples.length() >= MAX_CUBIC_SAMPLES {
    let seg_len = point_dist(p0, mid) + point_dist(mid, p3)
    let next_acc = acc + seg_len
    samples.push({ t: t1, dist: next_acc, })
    return next_acc
  }
  let tm = 0.5 * (t0 + t1)
  let mid_acc = sample_cubic_recursive(
    l0,
    l1,
    l2,
    mid,
    t0,
    tm,
    depth + 1,
    tol,
    samples,
    acc,
  )
  sample_cubic_recursive(
    mid,
    r1,
    r2,
    r3,
    tm,
    t1,
    depth + 1,
    tol,
    samples,
    mid_acc,
  )
}

///|
fn cubic_t_at_dist(
  samples : Array[ArcSample],
  d : Double,
  total_len : Double,
) -> Double {
  if d <= 0.0 || samples.length() == 0 {
    return 0.0
  }
  if d >= total_len {
    return 1.0
  }
  let mut lo = 0
  let mut hi = samples.length() - 1
  while lo < hi {
    let mid = (lo + hi) / 2
    if samples[mid].dist < d {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  let prev_t = if lo == 0 { 0.0 } else { samples[lo - 1].t }
  let prev_d = if lo == 0 { 0.0 } else { samples[lo - 1].dist }
  let cur = samples[lo]
  let span = cur.dist - prev_d
  if span <= TRIM_EPS {
    return cur.t
  }
  let frac = ((d - prev_d) / span).clamp(min=0.0, max=1.0)
  prev_t + (cur.t - prev_t) * frac
}

///|
fn push_line_edge(
  edges : Array[TrimEdge],
  acc : Double,
  a : Point,
  b : Point,
) -> Double {
  let len = point_dist(a, b)
  if len <= TRIM_EPS {
    return acc
  }
  let next_acc = acc + len
  edges.push({ kind: Line(a, b), len, cum_end: next_acc, })
  next_acc
}

///|
fn push_cubic_edge(
  edges : Array[TrimEdge],
  acc : Double,
  p0 : Point,
  p1 : Point,
  p2 : Point,
  p3 : Point,
) -> Double {
  let poly = point_dist(p0, p1) + point_dist(p1, p2) + point_dist(p2, p3)
  if poly <= TRIM_EPS {
    return acc
  }
  let tol = CUBIC_FLAT_TOL_ABS.max(poly * CUBIC_FLAT_TOL_REL)
  let samples : Array[ArcSample] = []
  let len = sample_cubic_recursive(
    p0, p1, p2, p3, 0.0, 1.0, 0, tol, samples, 0.0,
  )
  if len <= TRIM_EPS {
    return acc
  }
  let next_acc = acc + len
  edges.push({ kind: Cubic(p0, p1, p2, p3, samples), len, cum_end: next_acc, })
  next_acc
}

///|
const WANG_MAX_CUBIC_SEGMENTS : Int32 = 100

///|
/// Wang's upper bound on the number of line segments needed at this tolerance.
fn cubic_segments(
  p0 : Point,
  p1 : Point,
  p2 : Point,
  p3 : Point,
  tolerance~ : Double,
) -> Int32 {
  let v0x = p0.x - 2.0 * p1.x + p2.x
  let v0y = p0.y - 2.0 * p1.y + p2.y
  let v1x = p1.x - 2.0 * p2.x + p3.x
  let v1y = p1.y - 2.0 * p2.y + p3.y
  let max_d2_sq = (v0x * v0x + v0y * v0y).max(v1x * v1x + v1y * v1y)
  (max_d2_sq.sqrt() * (0.75 / tolerance))
  .sqrt()
  .ceil()
  .clamp(min=0.0, max=WANG_MAX_CUBIC_SEGMENTS.to_double())
  .to_int()
}

///|
fn eval_cubic_point(
  p0 : Point,
  p1 : Point,
  p2 : Point,
  p3 : Point,
  t : Double,
) -> Point {
  let mt = 1.0 - t
  let mt2 = mt * mt
  let t2 = t * t
  let a = mt2 * mt
  let b = 3.0 * mt2 * t
  let c = 3.0 * mt * t2
  let d = t2 * t
  pt(
    a * p0.x + b * p1.x + c * p2.x + d * p3.x,
    a * p0.y + b * p1.y + c * p2.y + d * p3.y,
  )
}

///|
// Why: FollowPath/ListFollowPath match `ContourMeasureIter::addCubicSegs`
// (Wang's formula at default tolerance 0.5 -> term 1.5, cap 100), while
// TrimPath/DashPath keep adaptive subdivision via `measure_contour`.
fn push_cubic_edge_wang(
  edges : Array[TrimEdge],
  acc : Double,
  p0 : Point,
  p1 : Point,
  p2 : Point,
  p3 : Point,
  tolerance~ : Double = 0.5,
) -> Double {
  let poly = point_dist(p0, p1) + point_dist(p1, p2) + point_dist(p2, p3)
  if poly <= TRIM_EPS {
    return acc
  }
  let raw_n = cubic_segments(p0, p1, p2, p3, tolerance~)
  let n = if raw_n <= 0 {
    if point_dist(p0, p3) > TRIM_EPS {
      1
    } else {
      0
    }
  } else {
    raw_n
  }
  if n == 0 {
    return acc
  }
  let samples : Array[ArcSample] = []
  let dt = 1.0 / n.to_double()
  let mut prev = p0
  let mut len = 0.0
  for i in 1..<n {
    let t = i.to_double() * dt
    let next = eval_cubic_point(p0, p1, p2, p3, t)
    len += point_dist(prev, next)
    samples.push({ t, dist: len, })
    prev = next
  }
  len += point_dist(prev, p3)
  samples.push({ t: 1.0, dist: len, })
  if len <= TRIM_EPS {
    return acc
  }
  let next_acc = acc + len
  edges.push({ kind: Cubic(p0, p1, p2, p3, samples), len, cum_end: next_acc, })
  next_acc
}

///|
fn measure_contour_with(
  src : Contour,
  use_wang : Bool,
  tolerance~ : Double = 0.5,
) -> MeasuredContour? {
  if src.segments.length() < 1 || src.segments[0].length() < 2 {
    return None
  }
  let start = pt(src.segments[0][0], src.segments[0][1])
  if !start.x.is_finite() || !start.y.is_finite() {
    return None
  }
  let edges : Array[TrimEdge] = []
  let mut cur = start
  let mut acc = 0.0
  for i in 1..<src.segments.length() {
    let seg = src.segments[i]
    if seg.length() == 2 {
      let next = pt(seg[0], seg[1])
      if !next.x.is_finite() || !next.y.is_finite() {
        return None
      }
      acc = push_line_edge(edges, acc, cur, next)
      cur = next
    } else if seg.length() == 6 {
      let c1 = pt(seg[0], seg[1])
      let c2 = pt(seg[2], seg[3])
      let next = pt(seg[4], seg[5])
      if !c1.x.is_finite() ||
        !c1.y.is_finite() ||
        !c2.x.is_finite() ||
        !c2.y.is_finite() ||
        !next.x.is_finite() ||
        !next.y.is_finite() {
        return None
      }
      acc = if use_wang {
        push_cubic_edge_wang(edges, acc, cur, c1, c2, next, tolerance~)
      } else {
        push_cubic_edge(edges, acc, cur, c1, c2, next)
      }
      cur = next
    }
  }
  if src.closed && point_dist(cur, start) > TRIM_EPS {
    acc = push_line_edge(edges, acc, cur, start)
  }
  if edges.length() == 0 || acc <= TRIM_EPS {
    return None
  }
  Some({ edges, length: acc, closed: src.closed, })
}

///|
fn measure_contour(src : Contour) -> MeasuredContour? {
  measure_contour_with(src, false)
}

///|
/// Measured by Wang's formula at `tolerance`: the follow-path constraints read
/// their path at the default, a text's follow-path modifier at 0.1.
fn measure_contour_wang(
  src : Contour,
  tolerance~ : Double = 0.5,
) -> MeasuredContour? {
  measure_contour_with(src, true, tolerance~)
}

///|
fn PathBuilder::new(fill : Bool) -> PathBuilder {
  { out: [], cur: [], closed: false, fill, }
}

///|
fn PathBuilder::flush(self : PathBuilder) -> Unit {
  if self.cur.length() < 2 {
    self.cur = []
    self.closed = false
    return
  }
  let is_closed = self.closed || self.fill
  if is_closed && self.cur.length() > 2 {
    let first = self.cur[0]
    let last = self.cur[self.cur.length() - 1]
    if last.length() == 2 &&
      point_dist(pt(first[0], first[1]), pt(last[0], last[1])) <= TRIM_EPS {
      ignore(self.cur.pop())
    }
  }
  if self.cur.length() >= 2 {
    self.out.push({ segments: self.cur, closed: is_closed, })
  }
  self.cur = []
  self.closed = false
}

///|
fn PathBuilder::move_to(self : PathBuilder, p : Point) -> Unit {
  self.flush()
  self.cur.push([p.x, p.y])
}

///|
fn PathBuilder::line_to(self : PathBuilder, p : Point) -> Unit {
  if self.cur.length() == 0 {
    self.cur.push([p.x, p.y])
    return
  }
  let last = self.cur[self.cur.length() - 1]
  let lx = last[last.length() - 2]
  let ly = last[last.length() - 1]
  if point_dist(pt(lx, ly), p) > TRIM_EPS {
    self.cur.push([p.x, p.y])
  }
}

///|
fn PathBuilder::cubic_to(
  self : PathBuilder,
  c1 : Point,
  c2 : Point,
  p : Point,
) -> Unit {
  if self.cur.length() == 0 {
    self.cur.push([p.x, p.y])
    return
  }
  let last = self.cur[self.cur.length() - 1]
  let p0 = pt(last[last.length() - 2], last[last.length() - 1])
  let poly = point_dist(p0, c1) + point_dist(c1, c2) + point_dist(c2, p)
  if poly > TRIM_EPS {
    self.cur.push([c1.x, c1.y, c2.x, c2.y, p.x, p.y])
  }
}

///|
fn PathBuilder::close(self : PathBuilder) -> Unit {
  if self.cur.length() >= 2 {
    self.closed = true
  }
}

///|
fn emit_segment(
  contour : MeasuredContour,
  raw_start : Double,
  raw_end : Double,
  builder : PathBuilder,
  start_with_move : Bool,
) -> Double {
  let s = raw_start.clamp(min=0.0, max=contour.length)
  let e = raw_end.clamp(min=0.0, max=contour.length)
  if e - s <= TRIM_EPS {
    return 0.0
  }
  let mut started = false
  for edge in contour.edges {
    let edge_start = edge.cum_end - edge.len
    if edge.cum_end <= s + TRIM_EPS {
      continue
    }
    if edge_start >= e - TRIM_EPS {
      break
    }
    let a_dist = if s > edge_start { s - edge_start } else { 0.0 }
    let b_dist = if e < edge.cum_end { e - edge_start } else { edge.len }
    if b_dist - a_dist <= TRIM_EPS {
      continue
    }
    match edge.kind {
      Line(p0, p1) => {
        let p_start = if a_dist <= TRIM_EPS {
          p0
        } else {
          lerp_point(p0, p1, a_dist / edge.len)
        }
        let p_end = if b_dist >= edge.len - TRIM_EPS {
          p1
        } else {
          lerp_point(p0, p1, b_dist / edge.len)
        }
        if !started {
          if start_with_move || builder.cur.length() == 0 {
            builder.move_to(p_start)
          } else {
            builder.line_to(p_start)
          }
          started = true
        }
        builder.line_to(p_end)
      }
      Cubic(p0, p1, p2, p3, samples) => {
        let t0 = if a_dist <= TRIM_EPS {
          0.0
        } else {
          cubic_t_at_dist(samples, a_dist, edge.len)
        }
        let t1 = if b_dist >= edge.len - TRIM_EPS {
          1.0
        } else {
          cubic_t_at_dist(samples, b_dist, edge.len)
        }
        if t1 - t0 <= TRIM_EPS {
          continue
        }
        let (sp0, sp1, sp2, sp3) = sub_cubic(p0, p1, p2, p3, t0, t1)
        if !started {
          if start_with_move || builder.cur.length() == 0 {
            builder.move_to(sp0)
          } else {
            builder.line_to(sp0)
          }
          started = true
        }
        builder.cubic_to(sp1, sp2, sp3)
      }
    }
  }
  if started {
    e - s
  } else {
    0.0
  }
}

///|
fn is_full_closed_coverage(contour : MeasuredContour, drawn : Double) -> Bool {
  if !contour.closed {
    return false
  }
  let tol = TRIM_EPS.max(contour.length * 1.0e-7)
  drawn >= contour.length - tol
}

///|
fn trim_contours(
  paths : Array[Contour],
  start : Double,
  end : Double,
  offset : Double,
  mode : Int32,
  fill : Bool,
) -> Array[Contour] {
  if paths.length() == 0 ||
    !start.is_finite() ||
    !end.is_finite() ||
    !offset.is_finite() ||
    (mode != 1 && mode != 2) {
    return []
  }
  let measured : Array[MeasuredContour] = []
  for path in paths {
    match measure_contour(path) {
      Some(c) => measured.push(c)
      None => ()
    }
  }
  if measured.length() == 0 {
    return []
  }
  let render_offset = wrap_unit(offset)
  let builder = PathBuilder::new(fill)
  if mode == 1 {
    let mut total_length = 0.0
    for c in measured {
      total_length += c.length
    }
    if total_length <= TRIM_EPS {
      return []
    }
    let mut start_length = total_length * (start + render_offset)
    let mut end_length = total_length * (end + render_offset)
    if end_length < start_length {
      let tmp = start_length
      start_length = end_length
      end_length = tmp
    }
    if start_length >= total_length {
      let wrapped = wrap_mod(start_length, total_length)
      end_length -= start_length - wrapped
      start_length = wrapped
    }
    let clamp_start = if start_length > 0.0 { start_length } else { 0.0 }
    if end_length > clamp_start + total_length {
      end_length = clamp_start + total_length
    }
    if end_length <= TRIM_EPS {
      return []
    }
    let sub_count = measured.length()
    let indices : Array[Int32] = []
    let seg_starts : Array[Double] = []
    let seg_ends : Array[Double] = []
    let max_steps = sub_count * 2 + 2
    let mut step = 0
    let mut first_start = 0.0
    let mut max_segments = sub_count + 1
    while end_length > TRIM_EPS &&
          step < max_steps &&
          indices.length() < max_segments {
      let idx = step % sub_count
      let c_len = measured[idx].length
      if start_length < c_len {
        if indices.length() == 0 {
          first_start = if start_length > 0.0 { start_length } else { 0.0 }
          max_segments = if first_start > TRIM_EPS {
            sub_count + 1
          } else {
            sub_count
          }
        }
        let seg_end = if indices.length() == sub_count {
          end_length.min(first_start)
        } else {
          end_length
        }
        if seg_end - start_length > TRIM_EPS {
          indices.push(idx)
          seg_starts.push(start_length)
          seg_ends.push(seg_end)
        }
        end_length -= c_len
        start_length = 0.0
      } else {
        start_length -= c_len
        end_length -= c_len
      }
      step += 1
    }
    let count = indices.length()
    let mut starting_index = 0
    let mut prev_contour = -1
    let mut cur_drawn = 0.0
    for _ in 0..<count {
      let index = (if starting_index < 0 {
          starting_index + count
        } else {
          starting_index
        }) %
        count
      let contour_idx = indices[index]
      let contour = measured[contour_idx]
      let s_len = seg_starts[index]
      let e_len = seg_ends[index]
      let move_first = prev_contour != contour_idx || !contour.closed
      let drawn = emit_segment(contour, s_len, e_len, builder, move_first)
      if drawn > 0.0 {
        if move_first {
          cur_drawn = drawn
        } else {
          cur_drawn += drawn
        }
        if is_full_closed_coverage(contour, cur_drawn) {
          builder.close()
        }
        prev_contour = contour_idx
      }
      starting_index -= 1
    }
  } else {
    for contour in measured {
      let c_len = contour.length
      let mut start_length = c_len * (start + render_offset)
      let mut end_length = c_len * (end + render_offset)
      if end_length < start_length {
        let tmp = start_length
        start_length = end_length
        end_length = tmp
      }
      if start_length >= c_len {
        let wrapped = wrap_mod(start_length, c_len)
        end_length -= start_length - wrapped
        start_length = wrapped
      }
      let clamp_start = if start_length > 0.0 { start_length } else { 0.0 }
      if end_length > clamp_start + c_len {
        end_length = clamp_start + c_len
      }
      if end_length <= TRIM_EPS {
        continue
      }
      let d1 = emit_segment(contour, start_length, end_length, builder, true)
      let mut drawn = d1
      if end_length > c_len + TRIM_EPS {
        let tail_end = end_length - c_len
        let move_tail = !contour.closed || d1 <= TRIM_EPS
        let d2 = emit_segment(contour, 0.0, tail_end, builder, move_tail)
        if move_tail {
          drawn = d2
        } else {
          drawn += d2
        }
      }
      if is_full_closed_coverage(contour, drawn) {
        builder.close()
      }
    }
  }
  builder.flush()
  builder.out
}
