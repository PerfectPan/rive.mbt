///|
const MAX_SLICE_AXES : Int32 = 64

///|
const MAX_SLICE_PATCHES : Int32 = 2048

///|
/// Why: SliceMesh::tileRepeat counts both rows and tiles against this limit.
const MAX_SLICE_TILES : Int32 = 10_000

///|
/// Why: divide a fixed vertex budget among slice hosts before playback so
/// animated repeats cannot multiply the frame size without bound.
const MAX_SLICE_VERTICES : Int32 = 65_535

///|
fn is_slice_part_kind(kind : Int32) -> Bool {
  kind is (491 | 493 | 494 | 495)
}

///|
priv enum SliceTile {
  Stretch
  Repeat
  Hidden
}

///|
fn slice_tile(style : UInt32) -> SliceTile {
  match style {
    1U => Repeat
    2U => Hidden
    _ => Stretch
  }
}

///|
priv struct SliceSpec {
  /// AxisX components in file order.
  xs : Array[Int32]
  /// AxisY components in file order.
  ys : Array[Int32]
  /// Modes by patch index, `y * (xs.length() + 1) + x`. A patch without one stretches.
  modes : Map[UInt32, SliceTile]
  /// Vertices this slice may add to a frame: its share of `MAX_SLICE_VERTICES`.
  budget : Int32
  nested : Bool
}

///|
fn SliceSpec::patches(self : SliceSpec) -> Int32 {
  (self.xs.length() + 1) * (self.ys.length() + 1)
}

///|
fn Frame::slice_axes(f : Frame, id : Int32) -> (Array[Int32], Array[Int32])? {
  let xs : Array[Int32] = []
  let ys : Array[Int32] = []
  for child in f.children[id] {
    match f.objects[child].kind {
      495 => xs.push(child)
      494 => ys.push(child)
      _ => continue
    }
    guard xs.length() <= MAX_SLICE_AXES && ys.length() <= MAX_SLICE_AXES else {
      return None
    }
  }
  Some((xs, ys))
}

///|
fn Frame::slice_spec(f : Frame, slicer : Int32, budget : Int32) -> SliceSpec? {
  guard f.slice_axes(slicer) is Some((xs, ys)) else { return None }
  let modes : Map[UInt32, SliceTile] = Map([])
  for child in f.children[slicer] {
    let mode = f.objects[child]
    if mode.kind == 491 {
      modes[uint_field(mode, 672, 0U)] = slice_tile(uint_field(mode, 673, 0U))
    }
  }
  let parent = int_field(f.objects[slicer], 5, 0)
  let nested = f.objects.get(parent) is Some({ kind: 92, .. })
  let spec : SliceSpec = { xs, ys, modes, budget, nested, }
  if spec.patches() > MAX_SLICE_PATCHES || spec.patches() * 4 > budget {
    None
  } else {
    Some(spec)
  }
}

///|
/// Why: coincident axes can leave no source span to scale. The image then
/// distributes the unused space evenly among those empty segments.
priv enum SliceStretch {
  /// Each takes its unscaled length times this factor.
  Scaled(Double)
  /// Every stretchable segment is empty; each takes this length instead.
  Blank(Double)
}

///|
fn Frame::slice_uv_stops(
  f : Frame,
  axes : Array[Int32],
  size : Double,
) -> Array[Double] {
  let uvs : Array[Double] = [0.0]
  for axis in axes {
    let offset = f.num(axis, 675, 0.0)
    let at = if f.num(axis, 676, 0.0) != 0.0 { offset } else { offset / size }
    uvs.push(at.clamp(min=0.0, max=1.0))
  }
  uvs.push(1.0)
  uvs.sort()
  uvs
}

///|
fn slice_stretch(
  uvs : Array[Double],
  size : Double,
  scale : Double,
) -> SliceStretch {
  let mut fixed = 0.0
  let mut empty = 0
  for i in 0..<(uvs.length() - 1) {
    let range = uvs[i + 1] - uvs[i]
    if i % 2 == 0 {
      fixed += range
    } else if range == 0.0 {
      empty += 1
    }
  }
  let fixed_size = fixed * size
  let stretchable = size - fixed_size
  if stretchable != 0.0 {
    Scaled((size * scale - fixed_size) / stretchable)
  } else if empty != 0 {
    Blank((size - fixed_size / scale) / empty.to_double())
  } else {
    Blank(0.0)
  }
}

///|
/// Why: these image-space vertices still pass through the image transform.
/// Divide fixed segments by scale so they retain their on-screen size.
fn Frame::slice_stops(
  f : Frame,
  axes : Array[Int32],
  size : Double,
  scale : Double,
) -> Array[(Double, Double)]? {
  if size == 0.0 || scale == 0.0 {
    return None
  }
  let uvs = f.slice_uv_stops(axes, size)
  let stretch = slice_stretch(uvs, size, scale)
  let stops : Array[(Double, Double)] = []
  let mut vertex = 0.0
  for i in 0..<(uvs.length() - 1) {
    let segment = size * (uvs[i + 1] - uvs[i]) / scale
    stops.push((uvs[i], vertex.clamp(min=0.0, max=size)))
    vertex += if i % 2 == 0 {
      segment
    } else {
      match stretch {
        Scaled(factor) => segment * factor
        Blank(length) => length
      }
    }
    guard vertex.is_finite() else { return None }
  }
  stops.push((uvs[uvs.length() - 1], vertex.clamp(min=0.0, max=size)))
  Some(stops)
}

///|
priv struct SliceMesh {
  positions : Array[Array[Double]]
  uvs : Array[Array[Double]]
  triangles : Array[Int32]
  mut tiles_left : Int32
}

///|
fn SliceMesh::quad(
  m : SliceMesh,
  uv : (Double, Double, Double, Double),
  rect : (Double, Double, Double, Double),
) -> Unit {
  let (u0, v0, u1, v1) = uv
  let (x0, y0, x1, y1) = rect
  let base = m.positions.length()
  m.positions.append([[x0, y0], [x1, y0], [x1, y1], [x0, y1]])
  m.uvs.append([[u0, v0], [u1, v0], [u1, v1], [u0, v1]])
  m.triangles.append([base, base + 1, base + 3, base + 1, base + 2, base + 3])
}

///|
fn SliceMesh::repeat(
  m : SliceMesh,
  uv : (Double, Double, Double, Double),
  rect : (Double, Double, Double, Double),
  size : (Double, Double),
  scale : (Double, Double),
  nested : Bool,
) -> Unit {
  let (u0, v0, u1, v1) = uv
  let (x0, y0, x1, y1) = rect
  if x1 <= x0 || y1 <= y0 {
    return
  }
  // Why: nested listeners see the single-precision vertices produced by
  // each tile step. Rounding only at the end can move a press to the next
  // target when two child shapes share a boundary.
  fn coord(x : Double) -> Double {
    if nested {
      Float::from_double(x).to_double()
    } else {
      x
    }
  }
  let step_x = coord(size.0 * (u1 - u0) / scale.0)
  let step_y = coord(size.1 * (v1 - v0) / scale.1)
  if step_x < 1.0 || step_y < 1.0 || !step_x.is_finite() || !step_y.is_finite() {
    return
  }
  // Why: ignore rounding residue at the end of an exact number of tiles.
  let (slack_x, slack_y) = (step_x * 1.0e-6, step_y * 1.0e-6)
  let mut row_y = coord(y0)
  let mut remaining = MAX_SLICE_TILES
  while row_y + slack_y < y1 && remaining > 0 && m.tiles_left > 0 {
    remaining -= 1
    let frac_y = ((y1 - row_y) / step_y).min(1.0)
    let next_y = coord(row_y + step_y * frac_y)
    if next_y <= row_y {
      break
    }
    let mut tile_x = coord(x0)
    while tile_x + slack_x < x1 && remaining > 0 && m.tiles_left > 0 {
      remaining -= 1
      let frac_x = ((x1 - tile_x) / step_x).min(1.0)
      m.tiles_left -= 1
      let next_x = coord(tile_x + step_x * frac_x)
      if next_x <= tile_x {
        break
      }
      m.quad(
        (u0, v0, u0 + (u1 - u0) * frac_x, v0 + (v1 - v0) * frac_y),
        (tile_x, row_y, next_x, next_y),
      )
      tile_x = next_x
    }
    row_y = next_y
  }
}

///|
fn slice_mesh(
  spec : SliceSpec,
  x_stops : Array[(Double, Double)],
  y_stops : Array[(Double, Double)],
  size : (Double, Double),
  scale : (Double, Double),
) -> MeshDraw {
  let out : SliceMesh = {
    positions: [],
    uvs: [],
    triangles: [],
    // Reserve each patch's base quad before spending space on repeats.
    tiles_left: spec.budget / 4 - spec.patches(),
  }
  let columns = spec.xs.length() + 1
  for patch_y in 0..<(spec.ys.length() + 1) {
    let (v0, y0) = y_stops[patch_y]
    let (v1, y1) = y_stops[patch_y + 1]
    for patch_x in 0..<columns {
      let patch = (patch_y * columns + patch_x).reinterpret_as_uint()
      let (u0, x0) = x_stops[patch_x]
      let (u1, x1) = x_stops[patch_x + 1]
      let uv = (u0, v0, u1, v1)
      let rect = (x0, y0, x1, y1)
      match spec.modes.get(patch).unwrap_or(Stretch) {
        Stretch => out.quad(uv, rect)
        Repeat => out.repeat(uv, rect, size, scale, spec.nested)
        Hidden => ()
      }
    }
  }
  {
    positions: out.positions,
    uvs: out.uvs,
    triangles: out.triangles,
    skinned: false,
  }
}
