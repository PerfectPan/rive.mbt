///|
/// One piece of a path a text follows, in the space of the text. The samples
/// lie at even distances from the start of the piece to its end.
#derive(ToJson)
pub struct TextPathSpanDraw {
  /// Distance of the piece's end from the start of the path. A piece begins
  /// where the previous one ends, the first at 0.
  end_distance : Double
  /// Each triple gives x, y and a tangent angle in radians. Consecutive
  /// angles differ by at most half a turn so the host can interpolate.
  samples : Array[(Double, Double, Double)]
}

///|
/// One TextFollowPathModifier (547) of a text's modifier group, with the path
/// it follows in the current frame. The path is the target's as drawn, in the
/// space of the text, which is the space its lines are laid out in.
#derive(ToJson)
pub struct TextFollowPathDraw {
  id : Int32
  radial : Bool
  orient : Bool
  strength : Double
  /// Fractions of total length after applying the offset. The range is
  /// ordered and may extend past 1.
  from : Double
  to : Double
  /// The path closes and the range is its whole length, so a character past
  /// the end continues at the start.
  wrap : Bool
  /// Zero length leaves the glyphs at their original positions.
  length : Double
  /// The pieces of the path in order, never more than 256 samples in all. A
  /// path of at most 128 edges keeps a sample at every vertex; one with more
  /// edges takes even samples along each contour. No piece leaves its contour.
  spans : Array[TextPathSpanDraw]
}

///|
/// Why: repeated modifiers can serialize the same samples many times.
/// Bound both the data of one path and the total for a board instance.
const TEXT_PATH_SAMPLE_BUDGET : Int32 = 256

///|
const MAX_TEXT_PATH_MODIFIERS : Int32 = 256

///|
priv struct TextPathTargets {
  by_modifier : Map[Int32, Int32]
  direct : Set[Int32]
}

///|
fn TextPathTargets::new() -> TextPathTargets {
  { by_modifier: Map([]), direct: Set([]), }
}

///|
priv struct DirectTextPath {
  world : Matrix
  contours : Array[Contour]
}

///|
/// Why: a shape notifies its text when a vertex changes. A directly
/// referenced path publishes its outline on a world transform change,
/// even when that outline is empty. Reading a picture cannot refresh it.
fn Frame::update_text_paths(f : Frame, media : Media) -> Unit {
  if f.text_targets.direct.is_empty() {
    return
  }
  let solved = f.shape_measures(media~)
  for id in f.text_targets.direct {
    let world = world_of(f, id, solved.worlds)
    if f.text_paths.get(id) is Some({ world: old, .. }) &&
      old.a == world.a &&
      old.b == world.b &&
      old.c == world.c &&
      old.d == world.d &&
      old.x == world.x &&
      old.y == world.y {
      continue
    }
    let contours : Array[Contour] = []
    solved.frame.collect_path_contour(
      id,
      solved.worlds,
      contours,
      path_sizes=solved.sizes,
    )
    f.text_paths[id] = { world, contours, }
  }
}

///|
priv struct TextFollowGeometry {
  length : Double
  closed : Bool
  spans : Array[TextPathSpanDraw]
}

///|
/// One edge or an entire contour. The view shares the measured arc tables
/// and can be walked forward because the sample distances increase.
fn text_path_span(
  edges : ArrayView[TrimEdge],
  base : Double,
  step : Double,
) -> TextPathSpanDraw {
  let last = edges.length() - 1
  let start = edges[0].cum_end - edges[0].len
  let end = edges[last].cum_end
  let intervals = if edges is [{ kind: Line(_, _), .. }] {
    1
  } else {
    ((end - start) / step).ceil().to_int().max(1)
  }
  let samples : Array[(Double, Double, Double)] = []
  let mut index = 0
  let mut previous = 0.0
  for i in 0..<=intervals {
    let distance = start +
      (end - start) * (i.to_double() / intervals.to_double())
    while index < last && edges[index].cum_end < distance {
      index += 1
    }
    let edge = edges[index]
    let (pos, tangent) = edge_pos_tan(
      edge,
      distance - (edge.cum_end - edge.len),
    )
    // Why: interpolating wrapped angles would turn almost a full circle
    // when the tangent crosses the negative x axis.
    let mut angle = @math.atan2(tangent.y, tangent.x)
    while angle - previous > @math.PI {
      angle -= 2.0 * @math.PI
    }
    while angle - previous < -@math.PI {
      angle += 2.0 * @math.PI
    }
    samples.push((pos.x, pos.y, angle))
    previous = angle
  }
  { end_distance: base + end, samples, }
}

///|
/// Keep corners exact while two samples fit per edge. Denser paths
/// share the remaining samples by arc length, never across a move.
fn text_path_spans(
  measured : Array[MeasuredContour],
  total : Double,
) -> Array[TextPathSpanDraw] {
  let edges = measured.fold(init=0, (count, c) => count + c.edges.length())
  let per_edge = edges <= TEXT_PATH_SAMPLE_BUDGET / 2
  let pieces = if per_edge { edges } else { measured.length() }
  let spare = (TEXT_PATH_SAMPLE_BUDGET - 2 * pieces).max(1)
  let step = (total / spare.to_double()).max(1.0)
  let spans : Array[TextPathSpanDraw] = []
  let mut base = 0.0
  for mc in measured {
    if per_edge {
      for i in 0..<mc.edges.length() {
        spans.push(text_path_span(mc.edges[i:i + 1], base, step))
      }
    } else {
      spans.push(text_path_span(mc.edges[:], base, step))
    }
    base += mc.length
  }
  spans
}

///|
/// Measure in text space so nonuniform transforms affect distances as
/// well as directions.
fn Frame::text_follow_geometry(
  f : Frame,
  target : Int32,
  text_world : Matrix,
  overrides : Map[Int32, Matrix],
  path_sizes? : Map[Int32, (Double, Double)],
) -> TextFollowGeometry? {
  guard invert_matrix(text_world) is Some(to_text) else { return None }
  let contours : Array[Contour] = []
  if f.objects[target].kind == 3 {
    f.collect_shape_follow_contours(
      target,
      overrides,
      [],
      contours,
      path_sizes?,
    )
  } else if f.text_paths.get(target) is Some(snapshot) {
    contours.append(snapshot.contours)
  } else {
    f.collect_path_contour(target, overrides, contours, path_sizes?)
  }
  guard contours.last() is Some(last) else { return None }
  let closed = last.closed
  let own = contours.map(c => transform_contour(c, to_text))
  let (measured, total) = measure_follow_contours(own, tolerance=0.1)
  // A move between contours cannot be represented by a single sample.
  if !total.is_finite() ||
    total <= TRIM_EPS ||
    measured.length() > TEXT_PATH_SAMPLE_BUDGET / 2 {
    return None
  }
  Some({ length: total, closed, spans: text_path_spans(measured, total), })
}

///|
/// Modifiers of the same text share the geometry for a target. A
/// missing target preserves the group with an inert modifier.
fn Frame::text_follow_path(
  f : Frame,
  id : Int32,
  text_world : Matrix,
  overrides : Map[Int32, Matrix],
  paths : Map[Int32, TextFollowGeometry?],
  path_sizes? : Map[Int32, (Double, Double)],
) -> TextFollowPathDraw {
  let radial = f.num(id, 779, 0.0) != 0.0
  let orient = f.num(id, 782, 1.0) != 0.0
  let strength = f.num(id, 785, 1.0)
  let start = f.num(id, 783, 0.0)
  let end = f.num(id, 784, 1.0)
  let offset = f.num(id, 786, 0.0)
  let inert : TextFollowPathDraw = {
    id,
    radial,
    orient,
    strength,
    from: 0.0,
    to: 0.0,
    wrap: false,
    length: 0.0,
    spans: [],
  }
  guard f.text_targets.by_modifier.get(id) is Some(target) else { return inert }
  guard paths.get_or_init(target, () => {
      f.text_follow_geometry(target, text_world, overrides, path_sizes?)
    })
    is Some(path) else {
    return inert
  }
  let low = start.min(end).clamp(min=0.0, max=1.0)
  let high = start.max(end).clamp(min=0.0, max=1.0)
  let shift = wrap_unit(offset)
  {
    id,
    radial,
    orient,
    strength,
    from: low + shift,
    to: high + shift,
    // Why: upstream wraps only over the whole of a closed path.
    wrap: path.closed && high - low == 1.0,
    length: path.length,
    spans: path.spans,
  }
}
