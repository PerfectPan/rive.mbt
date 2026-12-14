///|
/// Core types inheriting `rive::Node` (which owns `x` property 13 and `y`
/// property 14). Matches `Core::is<Node>()` used by `ListenerAlignTarget`.
fn is_node_kind(kind : Int32) -> Bool {
  kind == 2 ||
  kind == 147 ||
  kind == 465 ||
  is_drawable_base_kind(kind) ||
  kind == 4 ||
  kind == 7 ||
  kind == 8 ||
  kind == 16 ||
  kind == 51 ||
  kind == 52
}

///|
/// Core types inheriting `rive::TransformComponent` (includes `Node` subtypes
/// plus `Bone` / `RootBone`). Matches `Joystick::onAddedDirty` and
/// `WorldTransformComponent` parent checks.
fn is_transform_component_kind(kind : Int32) -> Bool {
  is_node_kind(kind) || kind == 40 || kind == 41
}

///|
/// Compute `getParentWorld(*target)` in artboard content space.
/// Returns `identity()` when the target is a direct child of the artboard or
/// its parent is not a `WorldTransformComponent`.
fn align_target_parent_world(
  frame : Frame,
  target_id : Int32,
  overrides : Map[Int32, Matrix]?,
) -> Matrix {
  if target_id <= 0 || target_id >= frame.objects.length() {
    return identity()
  }
  let parent = int_field(frame.objects[target_id], 5, 0)
  if parent <= 0 || parent >= frame.objects.length() {
    return identity()
  }
  if !is_transform_component_kind(frame.objects[parent].kind) {
    return identity()
  }
  match overrides {
    Some(worlds) => world_of(frame, parent, worlds)
    None => {
      let empty : Map[Int32, Matrix] = Map([])
      world_of(frame, parent, empty)
    }
  }
}

///|
/// Execute `ListenerAlignTarget` (type 126), matching
/// `ListenerAlignTarget::perform` in upstream rive-runtime.
/// Converts pointer positions into the target parent's local coordinate space
/// and rejects missing targets, non-`Node` targets, non-finite coordinates, or
/// singular parent transforms without mutating other nodes.
fn apply_listener_align_target(
  frame : Frame,
  target_id : Int32,
  preserve_offset : Bool,
  source : InputSource,
  overrides : Map[Int32, Matrix]?,
) -> Bool {
  if target_id < 0 || target_id >= frame.objects.length() {
    return false
  }
  if !is_node_kind(frame.objects[target_id].kind) {
    return false
  }
  let (pos, prev) = match source {
    SrcPointer(p, prev_p) => (p, prev_p)
    _ => (pt(0.0, 0.0), pt(0.0, 0.0))
  }
  if !pos.x.is_finite() ||
    !pos.y.is_finite() ||
    !prev.x.is_finite() ||
    !prev.y.is_finite() {
    return false
  }
  let parent_world = align_target_parent_world(frame, target_id, overrides)
  guard invert_matrix(parent_world) is Some(inv) else { return false }
  let local_pos = inv.apply(pos)
  let (nx, ny) = if preserve_offset {
    let prev_local = inv.apply(prev)
    (
      frame.num(target_id, 13, 0.0) + local_pos.x - prev_local.x,
      frame.num(target_id, 14, 0.0) + local_pos.y - prev_local.y,
    )
  } else {
    (local_pos.x, local_pos.y)
  }
  if !nx.is_finite() || !ny.is_finite() {
    return false
  }
  frame.pose[(target_id, 13)] = @rive.Float32(nx)
  frame.pose[(target_id, 14)] = @rive.Float32(ny)
  true
}
