///|
#derive(ToJson)
pub struct Stop {
  offset : Double
  argb : UInt32
}

///|
#derive(ToJson)
pub struct Paint {
  /// Zero denotes a fill. A visible stroke always has a positive width.
  width : Double
  blend : Int32
  cap : Int32
  join : Int32
  evenodd : Bool
  opacity : Double
  /// Solid colors have no axis. Gradients store [x1,y1,x2,y2].
  axis : Array[Double]
  radial : Bool
  stops : Array[Stop]
  /// None shares the original outline. A trimmed stroke can be empty while
  /// a fill on the very same shape still uses the entire outline.
  paths : Array[Contour]?
}

///|
#derive(ToJson)
pub struct ClipPath {
  paths : Array[Contour]
  evenodd : Bool
}

///|
#derive(ToJson)
pub struct Draw {
  masks : Array[ClipPath]
  id : Int32
  transform : Matrix
  opacity : Double
  paths : Array[Contour]
  paints : Array[Paint]
}

///|
fn Frame::paint(
  f : Frame,
  id : Int32,
  owner : Int32,
  paths : Array[Contour],
) -> Paint? {
  if f.num(id, 41, 1) == 0 {
    return None
  }
  let stroke = f.objects[id].kind == 24
  let width = if stroke { f.num(id, 47, 1) } else { 0.0 }
  if stroke && width <= 0 {
    return None
  }
  for source in f.children[id] {
    let stops : Array[Stop] = []
    let axis : Array[Double] = []
    let kind = f.objects[source].kind
    match kind {
      18 =>
        stops.push({
          offset: 0,
          argb: f.num(source, 37, 4285822068.0).to_uint(),
        })
      17 | 22 => {
        axis.push(f.num(source, 42, 0))
        axis.push(f.num(source, 33, 0))
        axis.push(f.num(source, 34, 0))
        axis.push(f.num(source, 35, 0))
        for stop in f.children[source] {
          if f.objects[stop].kind == 19 {
            stops.push({
              offset: f.num(stop, 39, 0).clamp(min=0, max=1),
              argb: f.num(stop, 38, 4294967295.0).to_uint(),
            })
          }
        }
        stops.sort_by((a, b) => a.offset.compare(b.offset))
      }
      _ => continue
    }
    if !stops.is_empty() {
      let own = int_field(f.objects[id], 747, 127)
      let blend = if own == 127 {
        int_field(f.objects[owner], 23, 3)
      } else {
        own
      }
      let mut trimmed = None
      for child in f.children[id] {
        if f.objects[child].kind != 47 {
          continue
        }
        let mode = int_field(f.objects[child], 117, 0)
        if mode != 1 && mode != 2 {
          continue
        }
        let before = match trimmed {
          Some(contours) => contours
          None => paths
        }
        trimmed = Some(
          trim_contours(
            before,
            f.num(child, 114, 0),
            f.num(child, 115, 0),
            f.num(child, 116, 0),
            mode,
            !stroke,
          ),
        )
      }
      return Some({
        paths: trimmed,
        width,
        blend,
        cap: f.num(id, 48, 0).to_int(),
        join: f.num(id, 49, 0).to_int(),
        evenodd: f.num(id, 40, 0) == 1,
        opacity: f.num(source, 46, 1).clamp(min=0, max=1),
        radial: kind == 17,
        axis,
        stops,
      })
    }
  }
  None
}

///|
fn Frame::collect_outline(
  f : Frame,
  id : Int32,
  shape_to_target : Matrix,
  world_to_target : Matrix,
  overrides : Map[Int32, Matrix],
  paths : Array[Contour],
) -> Unit {
  for child in f.children[id] {
    let kind = f.objects[child].kind
    match kind {
      16 =>
        match f.path_skin(child) {
          Some(skin_id) => {
            let vertices = f.skinned_vertices(child, skin_id, overrides)
            let closed = f.num(child, 32, 0) != 0
            if vertices.length() > 1 {
              paths.push(contour(vertices, closed, world_to_target))
            }
          }
          None => {
            let vertices = f.vertices(child)
            let closed = f.num(child, 32, 0) != 0
            if vertices.length() > 1 {
              paths.push(
                contour(
                  vertices,
                  closed,
                  shape_to_target.concat(f.transform(child)),
                ),
              )
            }
          }
        }
      4 | 7 | 8 | 51 | 52 => {
        let vertices = f.vertices(child)
        if vertices.length() > 1 {
          paths.push(
            contour(vertices, true, shape_to_target.concat(f.transform(child))),
          )
        }
      }
      // Paths may sit inside a Node or Bone grouped under a Shape; never
      // cross into a nested Shape, which renders its own geometry.
      2 | 40 | 41 =>
        if id != 0 {
          let local_m = match overrides.get(child) {
            Some(m) => m
            None => f.transform(child)
          }
          f.collect_outline(
            child,
            shape_to_target.concat(local_m),
            world_to_target,
            overrides,
            paths,
          )
        }
      _ => ()
    }
  }
}

///|
/// Build contours in a target space: unskinned paths map from their local
/// transform through `shape_to_target`, while skinned PointsPaths already live
/// in artboard content space and map directly through `world_to_target`.
fn Frame::outline(
  f : Frame,
  id : Int32,
  shape_to_target : Matrix,
  world_to_target : Matrix,
  overrides : Map[Int32, Matrix],
) -> Array[Contour] {
  let paths : Array[Contour] = []
  f.collect_outline(id, shape_to_target, world_to_target, overrides, paths)
  if id == 0 {
    let w = f.num(0, 7, 0)
    let h = f.num(0, 8, 0)
    paths.push({ segments: [[0, 0], [w, 0], [w, h], [0, h]], closed: true, })
  }
  paths
}

///|
fn Frame::world_with(
  f : Frame,
  id : Int32,
  offset : Matrix,
  overrides : Map[Int32, Matrix],
) -> (Matrix, Double) {
  let mut matrix = identity()
  let mut alpha = 1.0
  let mut at = id
  while at > 0 {
    let local_m = match overrides.get(at) {
      Some(m) => m
      None => f.transform(at)
    }
    matrix = local_m.concat(matrix)
    alpha = alpha * f.num(at, 18, 1).clamp(min=0, max=1)
    at = int_field(f.objects[at], 5, 0)
  }
  (offset.concat(matrix), alpha)
}

///|
fn Frame::draw(
  f : Frame,
  id : Int32,
  offset : Matrix,
  overrides : Map[Int32, Matrix],
) -> Draw? {
  let (local_world, opacity) = f.world_with(id, identity(), overrides)
  if opacity <= 0 {
    return None
  }
  let transform = offset.concat(local_world)
  let paths = f.outline(
    id,
    identity(),
    local_world.invert_or_identity(),
    overrides,
  )
  if paths.is_empty() {
    return None
  }
  let paints : Array[Paint] = []
  let masks : Array[ClipPath] = []
  for child in f.children[id] {
    match f.objects[child].kind {
      20 | 24 =>
        if f.paint(child, id, paths) is Some(paint) {
          paints.push(paint)
        }
      42 => {
        // The mask's outline is in artboard space. Even an invisible paint
        // may supply geometry for another shape's clipping path.
        let source = int_field(f.objects[child], 92, -1)
        if f.num(child, 94, 1) != 0 &&
          f.objects.get(source) is Some(obj) &&
          obj.kind == 3 {
          let (matrix, _) = f.world_with(source, offset, overrides)
          masks.push({
            paths: f.outline(source, matrix, offset, overrides),
            evenodd: f.num(child, 93, 0) == 1,
          })
        }
      }
      _ => ()
    }
  }
  if paints.is_empty() {
    return None
  }
  Some({ id, transform, opacity, paths, paints, masks, })
}

///|
fn Frame::display(f : Frame) -> Array[Draw] {
  let overrides = f.solve_iks()
  let commands = []
  if f.draw(0, identity(), overrides) is Some(bg) {
    commands.push(bg)
  }
  let offset = {
    ..identity(),
    x: f.num(0, 11, 0) * f.num(0, 7, 0),
    y: f.num(0, 12, 0) * f.num(0, 8, 0),
  }
  // Rive's ordinary draw order starts at the last drawable. Component
  // indices remain in import order so that animation and parent IDs hold.
  for id = f.objects.length() - 1; id >= 1; id = id - 1 {
    if f.objects[id].kind != 3 {
      continue
    }
    if f.draw(id, offset, overrides) is Some(draw) {
      commands.push(draw)
    }
  }
  commands
}
