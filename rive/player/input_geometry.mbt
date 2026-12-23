///|
priv struct ArtboardSetup {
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
fn artboard_setup(
  frame : Frame,
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  parent_transform : Matrix,
  is_root : Bool,
  origin_override : (Double, Double)?,
  size_override : (Double, Double)?,
  size_media : Media,
  media : Media,
  scrolls : Array[ScrollState],
  scroll_bars : Array[ScrollBarState],
  lists : Array[ComponentListState],
  lists_by_id : Map[Int32, Int32],
  parent_is_ltr : Bool,
  layout_anim : LayoutAnimState?,
) -> ArtboardSetup {
  let collapsed = frame.compute_collapsed()
  let (w, h) = resolve_artboard_own_size(
    frame, is_root, size_override, nested, nested_by_id, collapsed, size_media, lists,
    lists_by_id, parent_is_ltr,
  )
  let (ox, oy) = match origin_override {
    Some(pair) => pair
    None => (frame.num(0, 11, 0.0), frame.num(0, 12, 0.0))
  }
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
  let layout = frame.solve_layout(
    w,
    h,
    nested,
    nested_by_id,
    collapsed~,
    media~,
    scroll=scrolls,
    scroll_bars~,
    lists~,
    lists_by_id~,
    parent_is_ltr~,
    anim=layout_anim,
  )
  let (frame, overrides) = frame.solve_geometry(layout, collapsed, lists~)
  {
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
fn node_hidden_in_artboard(
  frame : Frame,
  layout : LayoutSolution,
  collapsed : Array[Bool],
  id : Int32,
) -> Bool {
  is_collapsed(collapsed, id) ||
  layout.hidden.contains(id) ||
  frame.is_hidden_in_chain(id)
}

///|
fn ArtboardSetup::masks(
  self : ArtboardSetup,
  parent_masks : Array[ClipPath],
  is_root : Bool,
) -> Array[ClipPath] {
  let masks = parent_masks.copy()
  if !is_root && self.w > 0.0 && self.h > 0.0 && self.frame.num(0, 196, 1) != 0 {
    masks.push(clip_rect(self.w, self.h, self.bg_transform))
  }
  masks
}

///|
fn ArtboardSetup::scroll_hit(
  self : ArtboardSetup,
  parent_masks : Array[ClipPath],
  is_root : Bool,
  world_pt : Point,
) -> ScrollHit {
  {
    frame: self.frame,
    bg_transform: self.bg_transform,
    content_transform: self.content_transform,
    effective_masks: self.masks(parent_masks, is_root),
    overrides: self.overrides,
    layout: self.layout,
    w: self.w,
    h: self.h,
    world_pt,
  }
}

///|
fn transform_point(m : Matrix, world_pt : Point) -> Point? {
  let det = m.a * m.d - m.b * m.c
  if !det.is_finite() || det.abs() < 1.0e-12 {
    return None
  }
  Some(m.invert_or_identity().apply(world_pt))
}

///|
fn local_hit_point(
  f : Frame,
  id : Int32,
  content_transform : Matrix,
  inherited_masks : Array[ClipPath],
  overrides : Map[Int32, Matrix],
  world_pt : Point,
) -> Point? {
  let masks = f.ancestor_masks(
    id, content_transform, inherited_masks, overrides,
  )
  if !point_in_masks(world_pt, masks) {
    return None
  }
  let (local_world, _) = f.world_with(id, identity(), overrides)
  transform_point(content_transform.concat(local_world), world_pt)
}
