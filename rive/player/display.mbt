///|
/// A packed ARGB color at a normalized position from zero to one. A solid paint
/// uses one stop at zero.
#derive(ToJson)
pub struct Stop {
  offset : Double
  argb : UInt32
}

///|
/// A fill or stroke for a draw. Use the draw's outline when `paths` is absent. A
/// present but empty array paints no paths.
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
  /// When present, use this matrix in place of the draw transform for
  /// this stroke and its paths. Their units are those of the owning artboard.
  stroke_transform : Matrix?
  /// Absent for a paint without feathering.
  feather : FeatherDraw?
}

///|
/// A mask in artboard space. Apply it before the draw transform, using the
/// specified fill rule for its contours.
#derive(ToJson)
pub struct ClipPath {
  paths : Array[Contour]
  evenodd : Bool
}

///|
/// One entry in paint order. Root components retain their local ID. Nested draws
/// use `-1` to avoid collisions with root hit targets.
#derive(ToJson)
pub struct Draw {
  masks : Array[ClipPath]
  id : Int32
  transform : Matrix
  opacity : Double
  paths : Array[Contour]
  paints : Array[Paint]
  text : TextDraw?
  image : ImageDraw?
  /// A local display list sampled through a nested artboard's mesh.
  surface : ArtboardSurface?
}

///|
/// Render the child draws in a transparent rectangle with its top left at
/// (0, 0). The mesh samples that rectangle with normalized UVs. Apply the
/// outer draw's masks, transform and opacity when compositing the result.
#derive(ToJson)
pub struct ArtboardSurface {
  width : Double
  height : Double
  mesh : MeshDraw
  /// The nested artboard's blend mode, in `ImageDraw` numbering.
  blend : Int32
  draws : Array[Draw]
}

///|
/// Joint and tip in root artboard coordinates after constraints and nested
/// transforms. Draw an overlay from `(x, y)` to `(tip_x, tip_y)`.
#derive(ToJson)
pub struct Bone {
  x : Double
  y : Double
  tip_x : Double
  tip_y : Double
}

///|
/// Collect resolved bone endpoints in root artboard space for debug overlay.
/// Artboards without bones skip immediately in O(1) without scanning objects.
fn Frame::collect_bones(
  f : Frame,
  content_transform : Matrix,
  board_alpha : Double,
  overrides : Map[Int32, Matrix],
  collapsed : Array[Bool],
  out : Array[Bone],
) -> Unit {
  if f.bone_ids.is_empty() {
    return
  }
  for bone_id in f.bone_ids {
    if is_collapsed(collapsed, bone_id) {
      continue
    }
    let (bone_world, bone_alpha) = f.world_with(
      bone_id, content_transform, overrides,
    )
    if board_alpha * bone_alpha <= 0.0 {
      continue
    }
    let tip = bone_world.apply(pt(f.num(bone_id, 89, 0), 0.0))
    if pt(bone_world.x, bone_world.y).is_finite() && tip.is_finite() {
      out.push({ x: bone_world.x, y: bone_world.y, tip_x: tip.x, tip_y: tip.y, })
    }
  }
}

///|
fn Frame::paint(
  f : Frame,
  id : Int32,
  owner : Int32,
  paths : Array[Contour],
  cw_paths? : Array[Contour],
  stroke_space? : (Matrix, Matrix),
) -> Paint? {
  if f.num(id, 41, 1) == 0 {
    return None
  }
  let stroke = f.objects[id].kind == 24
  let width = if stroke { f.num(id, 47, 1) } else { 0.0 }
  if stroke && width <= 0 {
    return None
  }
  let fill_rule = if stroke { 0 } else { f.num(id, 40, 0).to_int() }
  let is_clockwise = !stroke && fill_rule == 2
  // Why: Stroke::pickPath measures a non-scaling stroke on the artboard
  // path. Mapping after a dash or trim would stretch each interval.
  let world_stroke = if stroke && f.num(id, 50, 1) == 0 {
    stroke_space
  } else {
    None
  }
  let base_paths = match world_stroke {
    Some((world, _)) => paths.map(c => transform_contour(c, world))
    None if is_clockwise => cw_paths.unwrap_or(paths)
    None => paths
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
        for (x, y) in [(42, 33), (34, 35)] {
          let point = pt(f.num(source, x, 0), f.num(source, y, 0))
          let endpoint = match world_stroke {
            Some((world, _)) => world.apply(point)
            None => point
          }
          axis.push(endpoint.x)
          axis.push(endpoint.y)
        }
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
      let blend = match f.objects[id].props.get(747) {
        None | Some(@rive.Uint(127U)) => int_field(f.objects[owner], 23, 3)
        Some(@rive.Uint(v)) if is_valid_blend_mode(v) => v.reinterpret_as_int()
        _ => 3
      }
      let mut trimmed = None
      let mut feather : FeatherDraw? = None
      for child in f.children[id] {
        let child_kind = f.objects[child].kind
        if child_kind == 47 {
          let mode = int_field(f.objects[child], 117, 0)
          if mode != 1 && mode != 2 {
            continue
          }
          let before = trimmed.unwrap_or(base_paths)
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
        } else if child_kind == 506 && stroke {
          let dashes : Array[(Double, Bool)] = []
          for dash_id in f.children[child] {
            if f.objects[dash_id].kind == 507 {
              dashes.push(
                (f.num(dash_id, 692, 0.0), f.num(dash_id, 693, 0.0) != 0.0),
              )
            }
          }
          let before = trimmed.unwrap_or(base_paths)
          trimmed = Some(
            dash_contours(
              before,
              f.num(child, 690, 0.0),
              f.num(child, 691, 0.0) != 0.0,
              dashes,
            ),
          )
        } else if child_kind == 533 {
          // Why: ShapePaint keeps the last feather under the paint.
          feather = f.feather_draw(child, stroke)
        }
      }
      let final_paths = match trimmed {
        Some(t) => Some(t)
        None if world_stroke is Some(_) => Some(base_paths)
        None => if is_clockwise { cw_paths } else { None }
      }
      return Some({
        paths: final_paths,
        stroke_transform: world_stroke.map(space => space.1),
        width,
        blend,
        cap: f.num(id, 48, 0).to_int(),
        join: f.num(id, 49, 0).to_int(),
        evenodd: fill_rule == 1,
        opacity: f.num(source, 46, 1).clamp(min=0, max=1),
        radial: kind == 17,
        axis,
        stops,
        feather,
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
  collapsed : Array[Bool],
  paths : Array[Contour],
  path_sizes? : Map[Int32, (Double, Double)],
  clockwise_turn? : Bool,
  shape_local? : Matrix,
  shape_inv? : Matrix,
) -> Unit {
  let cur_local = match shape_local {
    Some(m) => m
    None => identity()
  }
  let inv_shape = match shape_inv {
    Some(m) => m
    None => world_to_target
  }
  for child in f.children[id] {
    if is_collapsed(collapsed, child) {
      continue
    }
    let kind = f.objects[child].kind
    match kind {
      16 | 619 | 4 | 7 | 8 | 51 | 52 => {
        if (f.uint(child, 128, 0U) & 1U) != 0U {
          continue
        }
        let is_points = kind is (16 | 619)
        let skin : Int32? = if is_points { f.path_skin(child) } else { None }
        let vertices = match skin {
          Some(skin_id) => f.skinned_vertices(child, skin_id, overrides)
          None => f.vertices(child, path_sizes?)
        }
        if vertices.length() > 1 {
          let closed = if is_points { f.num(child, 32, 0) != 0 } else { true }
          let c = match skin {
            Some(_) => contour(vertices, closed, world_to_target)
            None => {
              let child_m = match overrides.get(child) {
                Some(w) => world_to_target.concat(w)
                None => shape_to_target.concat(f.transform(child))
              }
              contour(vertices, closed, child_m, list_path=kind == 619)
            }
          }
          let oriented = match clockwise_turn {
            Some(turn_around) => {
              let local_m = match skin {
                Some(_) => inv_shape
                None =>
                  match overrides.get(child) {
                    Some(w) => inv_shape.concat(w)
                    None => cur_local.concat(f.transform(child))
                  }
              }
              if f.path_draws_backwards_clockwise(
                  child, local_m, closed, overrides,
                ) !=
                turn_around {
                reverse_contour(c)
              } else {
                c
              }
            }
            None => c
          }
          paths.push(oriented)
        }
      }
      // Why: groups can contain paths, but nested shapes own their contours.
      2 | 40 | 41 | 147 | 508 =>
        if id != 0 {
          let (next_shape_to_target, next_local) = match overrides.get(child) {
            Some(w) => (world_to_target.concat(w), inv_shape.concat(w))
            None => {
              let m = f.transform(child)
              (shape_to_target.concat(m), cur_local.concat(m))
            }
          }
          f.collect_outline(
            child,
            next_shape_to_target,
            world_to_target,
            overrides,
            collapsed,
            paths,
            path_sizes?,
            clockwise_turn?,
            shape_local=next_local,
            shape_inv=inv_shape,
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
  collapsed : Array[Bool],
  path_sizes? : Map[Int32, (Double, Double)],
  clockwise_turn? : Bool,
  shape_inv? : Matrix,
) -> Array[Contour] {
  let paths : Array[Contour] = []
  f.collect_outline(
    id,
    shape_to_target,
    world_to_target,
    overrides,
    collapsed,
    paths,
    path_sizes?,
    clockwise_turn?,
    shape_inv?,
  )
  if f.node_slices.by_target.get(id) is Some(node) {
    f.slice_outline(node, paths, world_to_target, overrides)
  }
  if id == 0 {
    let w = f.num(0, 7, 0)
    let h = f.num(0, 8, 0)
    if w > 0.0 && h > 0.0 {
      paths.push({ segments: [[0, 0], [w, 0], [w, h], [0, h]], closed: true, })
    }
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
  let mut found_world = false
  while at > 0 {
    if !found_world {
      match overrides.get(at) {
        Some(w) => {
          matrix = w.concat(matrix)
          found_world = true
        }
        None => matrix = f.transform(at).concat(matrix)
      }
    }
    alpha = alpha * f.num(at, 18, 1).clamp(min=0, max=1)
    at = f.parents[at]
  }
  (offset.concat(matrix), alpha)
}

///|
/// Why: a clockwise fill needs a second winding pass in shape space. Drawing
/// and hit testing must use identical paths, including non-scaling strokes.
/// The visitor can stop at the first hit.
fn Frame::visit_shape_paints(
  f : Frame,
  id : Int32,
  paths : Array[Contour],
  inv_world : Matrix,
  overrides : Map[Int32, Matrix],
  collapsed : Array[Bool],
  stroke_space : (Matrix, Matrix),
  visit : (Paint) -> Bool,
  path_sizes? : Map[Int32, (Double, Double)],
) -> Bool {
  let mut cw_paths = None
  for child in f.children[id] {
    let kind = f.objects[child].kind
    if is_collapsed(collapsed, child) || !(kind is (20 | 24)) {
      continue
    }
    if kind == 20 && f.num(child, 40, 0) == 2 && cw_paths is None {
      cw_paths = Some(
        f.outline(
          id,
          identity(),
          inv_world,
          overrides,
          collapsed,
          path_sizes?,
          clockwise_turn=false,
          shape_inv=inv_world,
        ),
      )
    }
    if f.paint(child, id, paths, cw_paths?, stroke_space~) is Some(paint) &&
      visit(paint) {
      return true
    }
  }
  false
}

///|
/// One drawable in a solved artboard. A foreground paint uses its own
/// component ID for clipping and events, and its parent's geometry.
priv struct DrawContext {
  setup : ArtboardSetup
  id : Int32
  source : Int32
  local_world : Matrix
  transform : Matrix
  offset : Matrix
  opacity : Double
  inherited : Array[ClipPath]
}

///|
fn DrawContext::masks(self : DrawContext) -> Array[ClipPath] {
  self.setup.frame.ancestor_masks(
    self.source,
    self.offset,
    self.inherited,
    self.setup.overrides,
  )
}

///|
fn DrawContext::command(
  self : DrawContext,
  masks : Array[ClipPath],
  paths~ : Array[Contour] = [],
  paints~ : Array[Paint] = [],
  text? : TextDraw,
  image? : ImageDraw,
  opacity? : Double,
  transform? : Matrix,
) -> Draw {
  let id = if self.setup.scene.is_root { self.source } else { -1 }
  {
    id,
    transform: transform.unwrap_or(self.transform),
    opacity: opacity.unwrap_or(self.opacity),
    paths,
    paints,
    masks,
    text,
    image,
    surface: None,
  }
}

///|
fn ArtboardSetup::draw_element(
  self : ArtboardSetup,
  source : Int32,
  alpha : Double,
  inherited : Array[ClipPath],
  target : DisplayList,
  sized_root~ : Bool = false,
) -> Unit {
  let { frame, scene, layout, collapsed, overrides, .. } = self
  let kind = frame.objects[source].kind
  let id = if kind == 513 {
    let parent = frame.parents[source]
    guard parent > 0 &&
      frame.objects.get(parent) is Some({ kind: 409, .. }) &&
      !is_collapsed(collapsed, parent) &&
      !layout.hidden.contains(parent) else {
      return
    }
    parent
  } else {
    source
  }
  let offset = if id == 0 { self.bg_transform } else { self.content_transform }
  let masks = if id == 0 {
    inherited
  } else {
    frame.layout_masks(id, offset, inherited, overrides, layout)
  }
  if is_nested_host_kind(kind) || kind == 559 {
    self.draw_host(id, alpha, masks, target)
    return
  }
  let (local_world, own_alpha) = frame.world_with(id, identity(), overrides)
  let opacity = own_alpha * alpha
  if opacity <= 0 {
    return
  }
  let ctx : DrawContext = {
    setup: self,
    id,
    source,
    local_world,
    transform: offset.concat(local_world),
    offset,
    opacity,
    inherited: masks,
  }
  let draw = match kind {
    1 if sized_root => ctx.layout_draw(self.w, self.h)
    1 | 3 => ctx.shape_draw()
    100 => ctx.image_draw()
    134 => ctx.text_draw()
    409 | 513 => {
      let (w, h) = frame.layout_size(id, layout)
      ctx.layout_draw(w, h)
    }
    569 => {
      ctx.text_input_draws(scene.text_inputs.get(id), target.draws)
      return
    }
    _ => return
  }
  if draw is Some(value) {
    target.draws.push(value)
  }
}

///|
fn DrawContext::shape_draw(self : DrawContext) -> Draw? {
  let { setup, id, local_world, offset, .. } = self
  let { frame: f, overrides, collapsed, layout, .. } = setup
  let path_sizes = if id == 0 { None } else { Some(layout.path_sizes) }
  let inv_world = local_world.invert_or_identity()
  let paths = f.outline(
    id,
    identity(),
    inv_world,
    overrides,
    collapsed,
    path_sizes?,
  )
  if paths.is_empty() {
    return None
  }
  let paints : Array[Paint] = []
  let masks = self.masks()
  ignore(
    f.visit_shape_paints(
      id,
      paths,
      inv_world,
      overrides,
      collapsed,
      (local_world, offset),
      paint => {
        paints.push(paint.project_feather(offset))
        false
      },
      path_sizes?,
    ),
  )
  if paints.is_empty() {
    return None
  }
  Some(self.command(masks, paths~, paints~))
}
