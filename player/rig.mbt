///|
/// Rive encodes Skin/Tendon matrix keys in (xx, yx, xy, yy, tx, ty) order while
/// Mat2D and Matrix store [xx, xy, yx, yy, tx, ty] = { a, b, c, d, x, y }.
fn Frame::matrix_props(
  f : Frame,
  id : Int32,
  xx : Int32,
  yx : Int32,
  xy : Int32,
  yy : Int32,
  tx : Int32,
  ty : Int32,
) -> Matrix {
  {
    a: f.num(id, xx, 1.0),
    b: f.num(id, xy, 0.0),
    c: f.num(id, yx, 0.0),
    d: f.num(id, yy, 1.0),
    x: f.num(id, tx, 0.0),
    y: f.num(id, ty, 0.0),
  }
}

///|
fn Frame::path_skin(f : Frame, path_id : Int32) -> Int32? {
  let mut found : Int32? = None
  for child in f.children[path_id] {
    if f.objects[child].kind == 43 {
      found = Some(child)
    }
  }
  found
}

///|
/// Build the per-slot bone deformation table in artboard content space (before
/// artboard origin offset): slot 0 is identity; slot i+1 is
/// `bone.worldTransform * inverse(tendon.bindTransform)` for the i-th Tendon.
fn Frame::skin_bones(
  f : Frame,
  skin_id : Int32,
  overrides : Map[Int32, Matrix],
) -> Array[Matrix] {
  let bones : Array[Matrix] = [identity()]
  for child in f.children[skin_id] {
    if f.objects[child].kind != 44 {
      continue
    }
    let bone_id = int_field(f.objects[child], 95, -1)
    if bone_id > 0 && f.objects.get(bone_id) is Some(bone) && is_bone(bone.kind) {
      let (bone_world, _) = f.world_with(bone_id, identity(), overrides)
      let inv_bind = f
        .matrix_props(child, 96, 97, 98, 99, 100, 101)
        .invert_or_identity()
      bones.push(bone_world.concat(inv_bind))
    } else {
      // Hold bind pose for unresolved or non-bone tendon targets without crashing.
      bones.push(identity())
    }
  }
  bones
}

///|
fn deform_point(
  p : Point,
  indices : UInt32,
  weights : UInt32,
  skin_world : Matrix,
  bones : Array[Matrix],
) -> Point {
  let mut a = 0.0
  let mut b = 0.0
  let mut c = 0.0
  let mut d = 0.0
  let mut x = 0.0
  let mut y = 0.0
  for i in 0..<4 {
    let shift = i * 8
    let w = ((weights >> shift) & 0xFFU).reinterpret_as_int()
    if w == 0 {
      continue
    }
    let nw = w.to_double() / 255.0
    let idx = ((indices >> shift) & 0xFFU).reinterpret_as_int()
    let m = match bones.get(idx) {
      Some(mat) => mat
      None => identity()
    }
    a += m.a * nw
    b += m.b * nw
    c += m.c * nw
    d += m.d * nw
    x += m.x * nw
    y += m.y * nw
  }
  let blend : Matrix = { a, b, c, d, x, y, }
  blend.apply(skin_world.apply(p))
}

///|
/// Match Rive's Weight::fitsVertex rule: cubic vertices only accept CubicWeight
/// (46); straight vertices accept either Weight (45) or CubicWeight (46).
fn Frame::vertex_weight(
  f : Frame,
  vertex_id : Int32,
  is_cubic : Bool,
) -> Int32? {
  let mut found : Int32? = None
  for child in f.children[vertex_id] {
    let kind = f.objects[child].kind
    if kind == 46 || (!is_cubic && kind == 45) {
      found = Some(child)
    }
  }
  found
}

///|
/// Deform a skinned PointsPath's vertices into artboard content space, then
/// apply corner rounding on the deformed positions and handles.
fn Frame::skinned_vertices(
  f : Frame,
  path_id : Int32,
  skin_id : Int32,
  overrides : Map[Int32, Matrix],
) -> Array[Vertex] {
  let skin_world = f.matrix_props(skin_id, 104, 105, 106, 107, 108, 109)
  let bones = f.skin_bones(skin_id, overrides)
  let nodes : Array[Vertex] = []
  for child in f.children[path_id] {
    let kind = f.objects[child].kind
    match kind {
      5 | 6 | 34 | 35 => {
        let v = f.path_vertex(child)
        let is_cubic = kind != 5
        match f.vertex_weight(child, is_cubic) {
          None => nodes.push(v)
          Some(wid) => {
            let values = f.uint(wid, 102, 255U)
            let indices = f.uint(wid, 103, 1U)
            let p = deform_point(v.p, indices, values, skin_world, bones)
            if is_cubic {
              let in_values = f.uint(wid, 110, 255U)
              let in_indices = f.uint(wid, 111, 1U)
              let out_values = f.uint(wid, 112, 255U)
              let out_indices = f.uint(wid, 113, 1U)
              let incoming = deform_point(
                v.incoming,
                in_indices,
                in_values,
                skin_world,
                bones,
              )
              let outgoing = deform_point(
                v.outgoing,
                out_indices,
                out_values,
                skin_world,
                bones,
              )
              nodes.push(cubic(p, incoming, outgoing))
            } else {
              nodes.push(vertex(p, v.radius))
            }
          }
        }
      }
      _ => ()
    }
  }
  rounded(nodes)
}
