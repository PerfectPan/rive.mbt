///|
// Type and property keys from rive-runtime generated *_base.hpp:
// FileAsset 103 (name 203, assetId 204), ImageAsset 105 (height 207, width 208,
// sampler 1073-1075), FileAssetContents 106 (bytes 212), Image 100 (asset 206,
// origin 380/381, sampler 1076-1078), MeshVertex 108, ContourMeshVertex 111
// (u 215, v 216) and Mesh 109 (triangleIndexBytes 223).

///|
priv struct MeshSpec {
  vertices : Array[Int32]
  /// Weight bound to each vertex, -1 when it keeps its authored position.
  weights : Array[Int32]
  /// Skin deforming the mesh, -1 when the mesh is not bound to bones.
  skin : Int32
  /// Triangle corners in groups of three. Each is a vertex index.
  triangles : Array[Int32]
}

///|
/// File assets and mesh plans shared by every instance of an artboard.
priv struct Media {
  assets : Array[FileAsset]
  /// Usable meshes keyed by their host Image.
  meshes : Map[Int32, MeshSpec]
}

///|
fn empty_media() -> Media {
  { assets: [], meshes: Map([]), }
}

///|
/// An indexed texture mesh. Each triangle uses the same three indices into the
/// position and texture-coordinate arrays.
#derive(ToJson)
pub struct MeshDraw {
  /// Deformed positions in the Image's space, or in artboard space when skinned.
  positions : Array[Array[Double]]
  /// Normalized texture coordinates, one per position.
  uvs : Array[Array[Double]]
  /// Vertex indices in groups of three.
  triangles : Array[Int32]
  /// A Skin already moved the vertices into artboard space.
  skinned : Bool
}

///|
/// Image placement and sampling instructions. Resolve `asset` in the file-wide
/// asset list and fetch the bytes separately from the frame.
#derive(ToJson)
pub struct ImageDraw {
  /// Index into the file's asset list.
  asset : Int32
  /// Size recorded in the file. The decoded image decides the drawn size.
  width : Double
  height : Double
  origin_x : Double
  origin_y : Double
  blend : Int32
  /// 0 samples linearly, 1 takes the nearest texel.
  filter : Int32
  /// 0 clamps, 1 repeats, 2 mirrors. Only a mesh can sample outside 0..1.
  wrap_x : Int32
  wrap_y : Int32
  /// Omitted for a plain rectangle image.
  mesh : MeshDraw?
}

///|
/// Decode Mesh.triangleIndexBytes, a stream of little-endian varints. Returns
/// None for a truncated or oversized varint. A partial triangle at the end is
/// dropped, as a rasterizer ignores indices beyond its last complete triangle.
fn triangle_indices(data : Bytes) -> Array[Int32]? {
  let indices : Array[Int32] = []
  let mut at = 0
  while at < data.length() {
    let mut value : UInt64 = 0UL
    let mut shift = 0
    while true {
      guard at < data.length() && shift < 21 else { return None }
      let byte = data[at].to_uint()
      at += 1
      value = value | ((byte & 0x7FU).to_uint64() << shift)
      if (byte & 0x80U) == 0U {
        break
      }
      shift += 7
    }
    guard value <= 0xFFFFUL else { return None }
    indices.push(value.to_int())
  }
  Some(indices)
}

///|
/// An Image's sampler, where a non-zero node value replaces the asset's.
fn sampler(own : Int32, inherited : Int32) -> Int32 {
  if own != 0 {
    own - 1
  } else {
    inherited
  }
}

///|
/// rive-runtime discards a Mesh with no Image host or with an index outside
/// its vertex list; the Image then draws as a plain rectangle. Keep only the
/// usable ones. Sampling outside the texture needs tiling, which is missing.
fn mesh_plans(
  f : Frame,
  assets : Array[FileAsset],
  warnings : Set[String],
) -> Map[Int32, MeshSpec] {
  let plans : Map[Int32, MeshSpec] = Map([])
  for id in 1..<f.objects.length() {
    let obj = f.objects[id]
    if obj.kind == 100 {
      let asset_id = int_field(obj, 206, -1)
      if !(assets.get(asset_id) is Some(a) && a.info.image) {
        warnings.insert("ImageAsset")
      }
      continue
    }
    if obj.kind != 109 {
      continue
    }
    let mesh = obj
    let host = int_field(mesh, 5, 0)
    let mut plan : MeshSpec? = None
    if host > 0 &&
      host < f.objects.length() &&
      f.objects[host].kind == 100 &&
      mesh.props.get(223) is Some(@rive.Blob(data)) {
      let vertices : Array[Int32] = []
      let weights : Array[Int32] = []
      let mut skin = -1
      for child in f.children[id] {
        match f.objects[child].kind {
          108 | 111 =>
            match f.vertex_weight(child, false) {
              Some(weight) => {
                vertices.push(child)
                weights.push(weight)
              }
              None => {
                vertices.push(child)
                weights.push(-1)
              }
            }
          43 => skin = child
          _ => ()
        }
      }
      if triangle_indices(data) is Some(triangles) &&
        !triangles.is_empty() &&
        triangles.length() % 3 == 0 {
        if triangles.iter().all(i => i >= 0 && i < vertices.length()) {
          plan = Some({ vertices, weights, skin, triangles, })
        }
      }
    }
    if plan is Some(spec) {
      plans[host] = spec
      let image = f.objects[host]
      let asset = assets.get(int_field(image, 206, -1))
      let wrap = fn(own, key) {
        sampler(
          int_field(image, own, 0),
          match asset {
            Some(a) => key(a)
            None => 0
          },
        )
      }
      if (wrap(1077, a => a.wrap_x) != 0 || wrap(1078, a => a.wrap_y) != 0) &&
        spec.vertices
        .iter()
        .any(v => {
          let u = f.num(v, 215, 0)
          let w = f.num(v, 216, 0)
          u < 0.0 || u > 1.0 || w < 0.0 || w > 1.0
        }) {
        warnings.insert("ImageWrap")
      }
    } else {
      warnings.insert("Mesh")
    }
  }
  plans
}

///|
/// Deform mesh vertices for the current pose. Like a skinned path, a bound
/// mesh lands in artboard coordinates, where a vertex without a Weight keeps
/// its authored position.
fn Frame::mesh_draw(
  f : Frame,
  spec : MeshSpec,
  overrides : Map[Int32, Matrix],
) -> MeshDraw {
  let bound = spec.skin >= 0
  let skin_world = if bound {
    f.matrix_props(spec.skin, 104, 105, 106, 107, 108, 109)
  } else {
    identity()
  }
  let bones : Array[Matrix] = if bound {
    f.skin_bones(spec.skin, overrides)
  } else {
    []
  }
  let positions : Array[Array[Double]] = []
  let uvs : Array[Array[Double]] = []
  for i, vertex in spec.vertices {
    let x = f.num(vertex, 24, 0)
    let y = f.num(vertex, 25, 0)
    let p = if bound && spec.weights[i] >= 0 {
      let weight = spec.weights[i]
      deform_point(
        pt(x, y),
        f.uint(weight, 103, 1U),
        f.uint(weight, 102, 255U),
        skin_world,
        bones,
      )
    } else {
      pt(x, y)
    }
    positions.push([p.x, p.y])
    uvs.push([f.num(vertex, 215, 0), f.num(vertex, 216, 0)])
  }
  { positions, uvs, triangles: spec.triangles.copy(), skinned: bound, }
}

///|
fn Frame::int_prop(
  f : Frame,
  id : Int32,
  key : Int32,
  fallback : Int32,
) -> Int32 {
  let value = match f.pose.get((id, key)) {
    Some(v) => Some(v)
    None => f.objects[id].props.get(key)
  }
  match value {
    Some(@rive.Uint(v)) if v <= 2147483647U => v.reinterpret_as_int()
    _ => fallback
  }
}

///|
/// Resolve one Image node in original draw order. A node whose asset is
/// missing or of another kind draws nothing, as in rive-runtime.
fn Frame::image_draw(
  f : Frame,
  id : Int32,
  offset : Matrix,
  board_alpha : Double,
  inherited_masks : Array[ClipPath],
  is_root : Bool,
  media : Media,
  overrides : Map[Int32, Matrix],
) -> Draw? {
  let (local_world, own_alpha) = f.world_with(id, identity(), overrides)
  let opacity = own_alpha * board_alpha
  let asset_id = f.int_prop(id, 206, -1)
  if opacity <= 0.0 {
    return None
  }
  guard media.assets.get(asset_id) is Some(asset) && asset.info.image else {
    return None
  }
  let image = f.objects[id]
  let masks = f.ancestor_masks(id, offset, inherited_masks, overrides)
  let (mesh, transform) = match media.meshes.get(id) {
    Some(spec) => {
      let mesh = f.mesh_draw(spec, overrides)
      (
        Some(mesh),
        if mesh.skinned {
          offset
        } else {
          offset.concat(local_world)
        },
      )
    }
    None => (None, offset.concat(local_world))
  }
  Some({
    masks,
    id: if is_root {
      id
    } else {
      -1
    },
    transform,
    opacity,
    paths: [],
    paints: [],
    text: None,
    image: Some({
      asset: asset_id,
      width: asset.info.width,
      height: asset.info.height,
      origin_x: f.num(id, 380, 0.5),
      origin_y: f.num(id, 381, 0.5),
      blend: f.num(id, 23, 3).to_int(),
      filter: sampler(int_field(image, 1076, 0), asset.filter),
      wrap_x: sampler(int_field(image, 1077, 0), asset.wrap_x),
      wrap_y: sampler(int_field(image, 1078, 0), asset.wrap_y),
      mesh,
    }),
  })
}
