///|
/// Shared by drawing, hit testing and scroll dispatch at the current pose.
priv struct NestedMesh {
  mesh : MeshDraw
  size : (Double, Double)
  origin : (Double, Double)
  transform : Matrix
}

///|
/// Why: compare the area to the edge lengths so uniform scaling cannot
/// turn a valid triangle into a degenerate one.
fn barycentric(
  p : Point,
  a : Point,
  b : Point,
  c : Point,
) -> (Double, Double, Double)? {
  let ab = a.to(b)
  let ac = a.to(c)
  let ap = a.to(p)
  let area = vec_cross(ab, ac)
  guard area.abs() > 1.0e-6 * ab.length() * ac.length() else { return None }
  let wb = vec_cross(ap, ac) / area
  let wc = vec_cross(ab, ap) / area
  Some((1.0 - wb - wc, wb, wc))
}

///|
/// Maps the unit triangle to the corresponding positions or texture coordinates.
fn mesh_basis(
  points : Array[Array[Double]],
  indices : Array[Int32],
  first : Int32,
) -> Matrix {
  let a = mesh_point(points, indices[first])
  let ab = a.to(mesh_point(points, indices[first + 1]))
  let ac = a.to(mesh_point(points, indices[first + 2]))
  { a: ab.x, b: ab.y, c: ac.x, d: ac.y, x: a.x, y: a.y, }
}

///|
fn mesh_point(points : Array[Array[Double]], index : Int32) -> Point {
  let at = points[index]
  pt(at[0], at[1])
}

///|
/// Why: later triangles cover earlier ones. Beyond the mesh, a drag
/// follows the affine extension of the nearest visible triangle.
fn mesh_triangle(
  point : Point,
  from : Array[Array[Double]],
  triangles : Array[Int32],
) -> (Int32, Bool)? {
  if !(point.x.is_finite() && point.y.is_finite()) {
    return None
  }
  let mut nearest : (Int32, Double)? = None
  for i = triangles.length() / 3 - 1; i >= 0; i = i - 1 {
    let first = i * 3
    let a = mesh_point(from, triangles[first])
    let b = mesh_point(from, triangles[first + 1])
    let c = mesh_point(from, triangles[first + 2])
    if barycentric(point, a, b, c) is Some((w0, w1, w2)) {
      // Why: include seams despite rounding at shared edges.
      if w0 >= -1.0e-5 && w1 >= -1.0e-5 && w2 >= -1.0e-5 {
        return Some((first, true))
      }
      let distance = point_segment_dist_sq(point, a, b)
        .min(point_segment_dist_sq(point, b, c))
        .min(point_segment_dist_sq(point, c, a))
      match nearest {
        Some((_, best)) if best <= distance => ()
        _ => nearest = Some((first, distance))
      }
    }
  }
  nearest.map(pair => (pair.0, false))
}

///|
priv enum NestedPointer {
  Direct
  ThroughMesh(position~ : Point, delta~ : Point, inside~ : Bool)
  Undrawn
}

///|
/// Why: a mesh maps a pointer into single-precision vertex space before
/// interpolating UVs. Folding both transforms together moves shared edges.
fn Matrix::mesh_position(m : Matrix, world : Point, offset : Matrix) -> Point {
  fn axis(a : Double, b : Double) -> Double {
    let x = Float::from_double(a)
    let y = Float::from_double(b)
    let p = x * Float::from_double(world.x) + y * Float::from_double(world.y)
    let origin = x * Float::from_double(offset.x) +
      y * Float::from_double(offset.y)
    (p - origin).to_double()
  }
  pt(axis(m.a, m.c), axis(m.b, m.d))
}

///|
fn NestedMesh::pointer(
  self : NestedMesh,
  world : Point,
  delta~ : Point = pt(0.0, 0.0),
) -> (Point, Point, Bool)? {
  guard invert_matrix(self.transform) is Some(to_mesh) else { return None }
  let pointer = to_mesh.mesh_position(world, self.transform)
  guard mesh_triangle(pointer, self.mesh.positions, self.mesh.triangles)
    is Some((first, inside)) else {
    return None
  }
  let t = self.mesh.triangles
  guard invert_matrix(mesh_basis(self.mesh.positions, t, first))
    is Some(to_unit) else {
    return None
  }
  let to_uv = mesh_basis(self.mesh.uvs, t, first).concat(to_unit)
  let (w, h) = self.size
  // Why: a hosted artboard has no frame origin, so its bounds start at
  // -size * origin and its UVs span exactly those.
  let to_artboard = {
    ..identity(),
    a: w,
    d: h,
    x: -self.origin.0 * w,
    y: -self.origin.1 * h,
  }
  let uv = to_uv.apply(pointer)
  let at = pt(
    (Float::from_double(to_artboard.x) +
    Float::from_double(uv.x) * Float::from_double(w)).to_double(),
    (Float::from_double(to_artboard.y) +
    Float::from_double(uv.y) * Float::from_double(h)).to_double(),
  )
  // Why: moving across a repeated tile can land in a different copy.
  // The delta stays in the triangle where the wheel event began.
  let moved = to_artboard.apply_dir(to_uv.apply_dir(to_mesh.apply_dir(delta)))
  if at.x.is_finite() &&
    at.y.is_finite() &&
    moved.x.is_finite() &&
    moved.y.is_finite() {
    Some((at, moved, inside))
  } else {
    None
  }
}

///|
/// Why: a valid plan with no geometry at the current pose must neither
/// render the undeformed child nor allow a press through its rectangle.
fn Frame::hosted_mesh(
  f : Frame,
  id : Int32,
  inst : NestedInstance,
  plan : MeshPlan,
  media : Media,
  content_transform : Matrix,
  overrides : Map[Int32, Matrix],
  size : (Double, Double)?,
  origin : (Double, Double)?,
) -> NestedMesh? {
  let (w, h) = resolve_artboard_own_size(
    inst.frame,
    false,
    size,
    inst.nested,
    inst.nested_by_id,
    inst.frame.compute_collapsed(),
    inst.board.media,
    inst.lists,
    inst.lists_by_id,
    true,
  )
  if !(w.is_finite() && h.is_finite() && w > 0.0 && h > 0.0) {
    return None
  }
  let (ox, oy) = match origin {
    Some(pair) => pair
    None => (inst.frame.num(0, 11, 0), inst.frame.num(0, 12, 0))
  }
  let (scale_x, scale_y) = f.authored_image_scale(id)
  let local_world = f.world_with(id, identity(), overrides).0
  let placed = match plan {
    Vertices(_) =>
      f.image_mesh(
        id,
        plan,
        media,
        content_transform,
        overrides,
        world=local_world,
      )
    Slice(spec) =>
      f.sliced_mesh(
        spec,
        (w, h),
        (ox, oy),
        local_world,
        content_transform,
        (scale_x.abs(), scale_y.abs()),
      )
  }
  guard placed is Some((mesh, transform)) else { return None }
  if !(transform.a.is_finite() &&
    transform.b.is_finite() &&
    transform.c.is_finite() &&
    transform.d.is_finite() &&
    transform.x.is_finite() &&
    transform.y.is_finite()) {
    return None
  }
  Some({ mesh, size: (w, h), origin: (ox, oy), transform, })
}

///|
fn Frame::nested_pointer(
  f : Frame,
  id : Int32,
  inst : NestedInstance,
  media : Media,
  content_transform : Matrix,
  overrides : Map[Int32, Matrix],
  size : (Double, Double)?,
  origin : (Double, Double)?,
  world : Point,
  delta~ : Point = pt(0.0, 0.0),
) -> NestedPointer {
  guard media.meshes.get(id) is Some(plan) else { return Direct }
  guard f.hosted_mesh(
      id, inst, plan, media, content_transform, overrides, size, origin,
    )
    is Some(mesh) else {
    return Undrawn
  }
  match mesh.pointer(world, delta~) {
    Some((position, delta, inside)) => ThroughMesh(position~, delta~, inside~)
    None => Undrawn
  }
}
