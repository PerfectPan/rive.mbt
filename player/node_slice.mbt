///|
priv struct NodeSlices {
  by_target : Map[Int32, NodeSlice]
  sizes : Map[Int32, (Double, Double)]?
}

///|
fn NodeSlices::new() -> NodeSlices {
  { by_target: Map([]), sizes: None, }
}

///|
priv struct NodeSlice {
  id : Int32
  xs : Array[Int32]
  ys : Array[Int32]
}

///|
/// Why: a shape uses its nearest NSlicedNode, including through groups.
/// Build this index only after validating the parent chains.
fn Frame::index_node_slices(f : Frame, warnings : Set[String]) -> Unit {
  fn attach(node : NodeSlice, parent : Int32, in_shape : Bool) -> Unit {
    for child in f.children[parent] {
      let kind = f.objects[child].kind
      guard kind != 508 else { continue }
      if kind == 3 || (in_shape && is_path_kind(kind)) {
        f.node_slices.by_target[child] = node
      }
      attach(node, child, in_shape || kind == 3)
    }
  }
  for id in 1..<f.objects.length() {
    guard f.objects[id].kind == 508 else { continue }
    guard f.slice_axes(id) is Some((xs, ys)) else {
      warnings.insert("NSlicedNode")
      continue
    }
    attach({ id, xs, ys, }, id, false)
  }
}

///|
priv struct SliceAxis {
  stops : Array[Double]
  factor : Double
  extent : Double
}

///|
fn Frame::slice_axis(
  f : Frame,
  axes : Array[Int32],
  original : Double,
  extent : Double,
) -> SliceAxis {
  let stops = f.slice_uv_stops(axes, original)
  let factor = if extent == 0 {
    0.0
  } else {
    match slice_stretch(stops, original, extent.abs() / original) {
      Scaled(factor) => factor
      // Why: an empty stretch interval has no vector points to distribute.
      Blank(_) => 0.0
    }
  }
  for i in 0..<stops.length() {
    stops[i] *= original
  }
  { stops, factor, extent, }
}

///|
fn SliceAxis::map(self : SliceAxis, value : Double) -> Double {
  if self.extent == 0 {
    return 0.0
  }
  let end = self.stops[self.stops.length() - 1]
  // Why: NSlicerHelpers::mapValue keeps overhangs at their original
  // distance from the edge, allowing 0.01 units of transform roundoff.
  let mapped = if value < -0.01 {
    value
  } else if value > end + 0.01 {
    value - end + self.extent.abs()
  } else {
    let mut result = 0.0
    for i in 0..<(self.stops.length() - 1) {
      let next = self.stops[i + 1]
      let span = value.min(next) - self.stops[i]
      result += if i % 2 == 0 { span } else { span * self.factor }
      if value <= next {
        break
      }
    }
    result
  }
  if self.extent < 0 {
    -mapped
  } else {
    mapped
  }
}

///|
/// Why: endpoints and cubic control points deform in node space. The
/// caller may be building a local contour, a world mask or a hit area.
fn Frame::slice_outline(
  f : Frame,
  node : NodeSlice,
  paths : Array[Contour],
  world_to_target : Matrix,
  overrides : Map[Int32, Matrix],
) -> Unit {
  let base_w = f.num(node.id, 697, 0)
  let base_h = f.num(node.id, 698, 0)
  guard base_w > 0 && base_h > 0 else { return }
  let to_target = world_to_target.concat(world_of(f, node.id, overrides))
  guard invert_matrix(to_target) is Some(to_node) else { return }
  let (width, height) = if f.node_slices.sizes is Some(sizes) &&
    sizes.get(node.id) is Some(size) {
    size
  } else {
    (f.num(node.id, 699, 0), f.num(node.id, 700, 0))
  }
  if width == base_w && height == base_h {
    return
  }
  let x_axis = f.slice_axis(node.xs, base_w, width)
  let y_axis = f.slice_axis(node.ys, base_h, height)
  for path in paths {
    for segment in path.segments {
      for i in 0..<(segment.length() / 2) {
        let index = 2 * i
        let source = to_node.apply(pt(segment[index], segment[index + 1]))
        let p = to_target.apply(pt(x_axis.map(source.x), y_axis.map(source.y)))
        if p.x.is_finite() && p.y.is_finite() {
          segment[index] = p.x
          segment[index + 1] = p.y
        }
      }
    }
  }
}
