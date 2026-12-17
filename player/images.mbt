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
/// The last supported mesh attached to an image or a nested artboard.
priv enum MeshPlan {
  /// A Mesh (109) with explicit vertices, which a Skin may deform.
  Vertices(MeshSpec)
  /// An NSlicer (493): patches between axes, each stretched, repeated or hidden.
  Slice(SliceSpec)
}

///|
/// File assets and mesh plans shared by every instance of an artboard.
priv struct Media {
  assets : Array[FileAsset]
  /// Usable plans keyed by their host component.
  meshes : Map[Int32, MeshPlan]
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
  /// Deformed positions in the host's space, or in artboard space when skinned.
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
fn image_asset_size(asset : FileAsset) -> (Double, Double)? {
  let (width, height) = image_asset_dimensions(asset)
  if width > 0.0 && height > 0.0 {
    Some((width, height))
  } else {
    None
  }
}

///|
/// The component an NSlicer deforms: a node-mode NestedArtboard, or an Image
/// whose asset has a size to slice.
fn slicer_host(f : Frame, assets : Array[FileAsset], slicer : Int32) -> Int32? {
  let host = int_field(f.objects[slicer], 5, 0)
  guard f.objects.get(host) is Some(obj) else { return None }
  // Why: Leaf (451) and Layout (452) nested artboards cannot host a mesh.
  if obj.kind == 92 {
    return Some(host)
  }
  guard obj.kind == 100 &&
    assets.get(int_field(obj, 206, -1)) is Some(asset) &&
    asset.info.image &&
    image_asset_size(asset) is Some(_) else {
    return None
  }
  Some(host)
}

///|
fn slice_hosts(f : Frame, assets : Array[FileAsset]) -> Set[Int32] {
  let hosts : Set[Int32] = Set([])
  for id in 1..<f.objects.length() {
    if f.objects[id].kind == 493 && slicer_host(f, assets, id) is Some(host) {
      hosts.insert(host)
    }
  }
  hosts
}

///|
/// rive-runtime discards a Mesh with no Image or node-mode NestedArtboard
/// host, or with an index outside its vertex list; the host then draws as it
/// would without one. Keep only the usable ones.
fn mesh_plans(
  f : Frame,
  assets : Array[FileAsset],
  warnings : Set[String],
) -> Map[Int32, MeshPlan] {
  let plans : Map[Int32, MeshPlan] = Map([])
  let slice_budget = MAX_SLICE_VERTICES / slice_hosts(f, assets).length().max(1)
  for id in 1..<f.objects.length() {
    let obj = f.objects[id]
    if obj.kind == 100 {
      let asset_id = int_field(obj, 206, -1)
      if !(assets.get(asset_id) is Some(a) && a.info.image) {
        warnings.insert("ImageAsset")
      }
      continue
    }
    if obj.kind == 493 {
      match (f.slice_spec(id, slice_budget), slicer_host(f, assets, id)) {
        (Some(spec), Some(host)) => plans[host] = Slice(spec)
        _ => warnings.insert("NSlicer")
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
      f.objects[host].kind is (100 | 92) &&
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
      plans[host] = Vertices(spec)
      // Why: Canvas clips samples beyond the texture instead of extending
      // an artboard's edge or repeating an image.
      let outside_uv = spec.vertices
        .iter()
        .any(vertex => {
          let u = f.num(vertex, 215, 0)
          let v = f.num(vertex, 216, 0)
          u < 0.0 || u > 1.0 || v < 0.0 || v > 1.0
        })
      if !outside_uv {
        continue
      }
      if f.objects[host].kind == 92 {
        warnings.insert("MeshUV")
      } else {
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
        if wrap(1077, a => a.wrap_x) != 0 || wrap(1078, a => a.wrap_y) != 0 {
          warnings.insert("ImageWrap")
        }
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
fn Frame::authored_image_scale(f : Frame, id : Int32) -> (Double, Double) {
  (f.num(id, 16, 1.0), f.num(id, 17, 1.0))
}

///|
/// Why: a plan without geometry draws nothing at this pose. Falling back
/// to a rectangle would also make hidden or collapsed patches clickable.
fn Frame::image_mesh(
  f : Frame,
  id : Int32,
  plan : MeshPlan,
  media : Media,
  content_transform : Matrix,
  overrides : Map[Int32, Matrix],
  scale? : (Double, Double),
  world? : Matrix,
) -> (MeshDraw, Matrix)? {
  let local_world = match world {
    Some(m) => m
    None => f.world_with(id, identity(), overrides).0
  }
  match plan {
    Vertices(spec) => {
      let mesh = f.mesh_draw(spec, overrides)
      let to_content = if mesh.skinned {
        content_transform
      } else {
        content_transform.concat(local_world)
      }
      Some((mesh, to_content))
    }
    Slice(spec) =>
      f.slice_draw(id, spec, media, local_world, content_transform, scale)
  }
}

///|
fn Frame::slice_draw(
  f : Frame,
  id : Int32,
  spec : SliceSpec,
  media : Media,
  local_world : Matrix,
  content_transform : Matrix,
  scale : (Double, Double)?,
) -> (MeshDraw, Matrix)? {
  let asset = media.assets.get(f.int_prop(id, 206, -1))
  guard asset is Some(a) && a.info.image else { return None }
  guard image_asset_size(a) is Some(size) else { return None }
  // Why: only the image transform reflects. Tile and patch lengths stay positive.
  let (scale_x, scale_y) = match scale {
    Some(solved) => solved
    None => f.authored_image_scale(id)
  }
  f.sliced_mesh(
    spec,
    size,
    (f.num(id, 380, 0.5), f.num(id, 381, 0.5)),
    local_world,
    content_transform,
    (scale_x.abs(), scale_y.abs()),
  )
}

///|
/// The patches of `spec` over a source of `size` whose local origin sits
/// `origin` of that size in from its corner: an Image's texture, or the
/// artboard a nested host draws. Mesh space starts at that corner.
fn Frame::sliced_mesh(
  f : Frame,
  spec : SliceSpec,
  size : (Double, Double),
  origin : (Double, Double),
  local_world : Matrix,
  content_transform : Matrix,
  scale : (Double, Double),
) -> (MeshDraw, Matrix)? {
  match
    (
      f.slice_stops(spec.xs, size.0, scale.0),
      f.slice_stops(spec.ys, size.1, scale.1),
    ) {
    (Some(x_stops), Some(y_stops)) => {
      let to_content = content_transform
        .concat(local_world)
        .concat({ ..identity(), x: -size.0 * origin.0, y: -size.1 * origin.1, })
      Some((slice_mesh(spec, x_stops, y_stops, size, scale), to_content))
    }
    _ => None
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
  scale? : (Double, Double),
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
    Some(plan) => {
      guard f.image_mesh(
          id,
          plan,
          media,
          offset,
          overrides,
          scale?,
          world=local_world,
        )
        is Some((drawn, placed)) else {
        return None
      }
      (Some(drawn), placed)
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
    surface: None,
  })
}
