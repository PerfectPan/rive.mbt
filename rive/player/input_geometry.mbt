///|
priv struct ArtboardSetup {
  scene : Scene
  frame : Frame
  layout : LayoutSolution
  overrides : Map[Int32, Matrix]
  collapsed : Array[Bool]
  w : Double
  h : Double
  bg_transform : Matrix
  content_transform : Matrix
}

///|
fn Scene::setup(
  self : Scene,
  place : Placement,
  size_media? : Media,
) -> ArtboardSetup {
  let { frame, is_root, lists, .. } = self
  let parent_transform = place.transform
  let collapsed = frame.compute_collapsed()
  let (w, h) = self.own_size(place.size, collapsed, place.ltr, size_media?)
  let (ox, oy) = frame.origin(place.origin)
  let bg_transform = if is_root {
    parent_transform
  } else {
    parent_transform.concat({ ..identity(), x: -ox * w, y: -oy * h, })
  }
  let content_transform = if is_root {
    parent_transform.concat({ ..identity(), x: ox * w, y: oy * h, })
  } else {
    parent_transform
  }
  let layout = self.layout(
    (w, h),
    collapsed,
    place.ltr,
    anim=self.active_layout_anim(),
  )
  let (frame, overrides) = frame.solve_geometry(layout, collapsed, lists~)
  {
    scene: self,
    frame,
    layout,
    overrides,
    collapsed,
    w,
    h,
    bg_transform,
    content_transform,
  }
}

///|
fn Frame::is_hidden_in_chain(
  f : Frame,
  id : Int32,
  check_layout~ : Bool = false,
) -> Bool {
  let mut at = id
  for _ in 0..<128 {
    if at <= 0 {
      break
    }
    if (f.int_prop(at, 129, 0) & 1) != 0 {
      return true
    }
    if check_layout {
      if f.objects[at].kind == 409 && f.layout_field(at, 596) == 1 {
        return true
      }
      if f.participant_display_none(at) {
        return true
      }
    }
    at = f.parents[at]
  }
  false
}

///|
fn node_hidden_in_artboard(
  frame : Frame,
  layout : LayoutSolution,
  collapsed : Array[Bool],
  id : Int32,
  check_layout~ : Bool = false,
) -> Bool {
  is_collapsed(collapsed, id) ||
  layout.hidden.contains(id) ||
  frame.is_hidden_in_chain(id, check_layout~)
}

///|
fn ArtboardSetup::masks(
  self : ArtboardSetup,
  parent_masks : Array[ClipPath],
) -> Array[ClipPath] {
  let masks = parent_masks.copy()
  if !self.scene.is_root &&
    self.w > 0.0 &&
    self.h > 0.0 &&
    self.frame.num(0, 196, 1) != 0 {
    masks.push(clip_rect(self.w, self.h, self.bg_transform))
  }
  masks
}

///|
priv struct HitTest {
  setup : ArtboardSetup
  effective_masks : Array[ClipPath]
  world_pt : Point
}

///|
fn ArtboardSetup::hit_test(
  self : ArtboardSetup,
  parent_masks : Array[ClipPath],
  world_pt : Point,
) -> HitTest {
  { setup: self, effective_masks: self.masks(parent_masks), world_pt, }
}

///|
/// Pointer input rejects nearly singular transforms, even when a constraint
/// can still use the matrix inverse.
fn pointer_invertible(det : Double) -> Bool {
  det.is_finite() && det.abs() >= 1.0e-12
}

///|
fn transform_point(m : Matrix, world_pt : Point) -> Point? {
  guard pointer_invertible(matrix_det(m)) else { return None }
  Some(m.invert_or_identity().apply(world_pt))
}

///|
fn ArtboardSetup::hidden_for_focus(self : ArtboardSetup, id : Int32) -> Bool {
  node_hidden_in_artboard(
    self.frame,
    self.layout,
    self.collapsed,
    id,
    check_layout=true,
  )
}

///|
/// Visit direct children then mounted rows in declaration order. The caller
/// chooses which hosts to enter and can stop a search after any child.
/// Why: reveal uses solved transforms, semantics reads the original pose.
fn[T] ArtboardSetup::visit_placements(
  self : ArtboardSetup,
  source : Frame,
  enter : (Int32) -> T?,
  visit : (T, NestedInstance, Placement, (ComponentListState, Int32)?) -> Bool,
) -> Bool {
  let { scene, layout, content_transform, overrides, .. } = self
  for inst in scene.nested {
    let id = inst.spec.id
    guard enter(id) is Some(context) else { continue }
    let (world, _) = source.world_with(id, content_transform, overrides)
    let place = resolve_nested_host_transform(source, id, inst, world, layout)
    if visit(context, inst, place, None) {
      return true
    }
  }
  for list in scene.lists {
    let id = list.spec.id
    guard enter(id) is Some(context) else { continue }
    let (world, _) = source.world_with(id, content_transform, overrides)
    for i, slot in list.rows {
      guard slot is Some(row) && !layout.list_row_hidden.contains((id, i)) else {
        continue
      }
      let place = resolve_list_row_transform(id, i, row.inst, world, layout)
      if visit(context, row.inst, place, Some((list, i))) {
        return true
      }
    }
  }
  false
}

///|
/// Input checks the layout clip before clipping shapes. Text input may
/// use its viewport for the layout clip while inheriting its own shapes.
fn HitTest::masks(
  self : HitTest,
  id : Int32,
  owner? : Int32,
) -> Array[ClipPath] {
  let { frame, content_transform, overrides, layout, .. } = self.setup
  let masks = frame.layout_masks(
    owner.unwrap_or(id),
    content_transform,
    self.effective_masks,
    overrides,
    layout,
  )
  frame.ancestor_masks(id, content_transform, masks, overrides)
}

///|
fn Point::in_box(
  p : Point,
  w : Double,
  h : Double,
  left~ : Double = 0,
  top~ : Double = 0,
) -> Bool {
  p.x >= left && p.x <= left + w && p.y >= top && p.y <= top + h
}

///|
fn HitTest::node_space(self : HitTest, node_id : Int32) -> Point? {
  let { frame, bg_transform, content_transform, overrides, .. } = self.setup
  let total = if node_id == 0 {
    bg_transform
  } else {
    let (cw, _) = frame.world_with(node_id, identity(), overrides)
    content_transform.concat(cw)
  }
  transform_point(total, self.world_pt)
}

///|
fn HitTest::box_hit(self : HitTest, id : Int32) -> Bool {
  let { frame, w, h, bg_transform, layout, .. } = self.setup
  if id == 0 {
    return w > 0 &&
      h > 0 &&
      point_in_masks(self.world_pt, self.effective_masks) &&
      bg_transform.invert_or_identity().apply(self.world_pt).in_box(w, h)
  }
  let (width, height) = frame.layout_size(id, layout)
  width > 0 &&
  height > 0 &&
  point_in_masks(self.world_pt, self.masks(id)) &&
  self.node_space(id) is Some(p) &&
  p.in_box(width, height)
}
