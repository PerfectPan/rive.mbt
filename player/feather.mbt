///|
/// A soft paint edge. Strength is twice the blur's standard deviation in
/// path units. Only fills can have an inner edge. Offsets are directions in
/// the paint's local coordinates (`local_offset`) or the same space as masks.
#derive(ToJson)
pub struct FeatherDraw {
  strength : Double
  offset_x : Double
  offset_y : Double
  inner : Bool
  local_offset : Bool
}

///|
priv enum FeatherSpace {
  World
  Local
}

///|
fn feather_space(raw : UInt32) -> FeatherSpace? {
  match raw {
    0U => Some(World)
    1U => Some(Local)
    _ => None
  }
}

///|
fn feather_supported(obj : @rive.RivObject, parent_kind : Int32) -> Bool {
  guard parent_kind is (20 | 24) else { return false }
  match obj.props.get(748) {
    None => true
    Some(@rive.Uint(v)) => feather_space(v) is Some(_)
    _ => false
  }
}

///|
fn Frame::feather_draw(f : Frame, id : Int32, stroke : Bool) -> FeatherDraw? {
  guard feather_space(f.uint(id, 748, 0U)) is Some(space) else { return None }
  Some({
    strength: f.num(id, 749, 12.0).max(0.0),
    offset_x: f.num(id, 750, 0.0),
    offset_y: f.num(id, 751, 0.0),
    inner: !stroke && f.num(id, 752, 0.0) != 0.0,
    local_offset: space is Local,
  })
}

///|
/// Why: world offsets follow the enclosing artboard's axes. A translation
/// moves the path itself and must not be added to this vector again.
fn Paint::project_feather(self : Paint, placement : Matrix) -> Paint {
  guard self.feather is Some({ local_offset: false, .. } as fx) &&
    (fx.offset_x != 0 || fx.offset_y != 0) else {
    return self
  }
  let v = placement.apply_dir(pt(fx.offset_x, fx.offset_y))
  if v.x == fx.offset_x && v.y == fx.offset_y {
    return self
  }
  { ..self, feather: Some({ ..fx, offset_x: v.x, offset_y: v.y, }), }
}

///|
fn has_world_offset(paints : Array[Paint]) -> Bool {
  paints.exists(p => {
    p.feather is Some({ local_offset: false, offset_x: x, offset_y: y, .. }) &&
    (x != 0 || y != 0)
  })
}

///|
/// Why: multiple text draws can read the same resolved style from the frame.
/// Project its offsets on a copy only when the placement can change them.
fn TextStyleDraw::project_feathers(
  self : TextStyleDraw,
  placement : Matrix,
) -> TextStyleDraw {
  if placement is { a: 1.0, b: 0.0, c: 0.0, d: 1.0, .. } {
    return self
  }
  guard has_world_offset(self.paints) ||
    (self.background is Some(bg) && has_world_offset(bg.paints)) ||
    self.decorations.exists(d => has_world_offset(d.paints)) else {
    return self
  }
  fn project(paints : Array[Paint]) -> Array[Paint] {
    paints.map(p => p.project_feather(placement))
  }
  {
    ..self,
    paints: project(self.paints),
    background: self.background.map(bg => { ..bg, paints: project(bg.paints), }),
    decorations: self.decorations.map(d => { ..d, paints: project(d.paints), }),
  }
}
