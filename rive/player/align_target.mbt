///|
/// Core types inheriting `rive::Node` (which owns `x` property 13 and `y`
/// property 14). Matches `Core::is<Node>()` used by `ListenerAlignTarget`.
fn is_node_kind(kind : Int32) -> Bool {
  kind is (2 | 147 | 465 | 4 | 7 | 8 | 16 | 51 | 52) ||
  is_drawable_base_kind(kind)
}

///|
/// Core types inheriting `rive::TransformComponent` (includes `Node` subtypes
/// plus `Bone` / `RootBone`). Matches `Joystick::onAddedDirty` and
/// `WorldTransformComponent` parent checks.
fn is_transform_component_kind(kind : Int32) -> Bool {
  is_node_kind(kind) || is_bone(kind)
}

///|
/// Compute `getParentWorld(*target)` in artboard content space.
/// Returns `identity()` when the target is a direct child of the artboard or
/// its parent is not a `WorldTransformComponent`.
fn Frame::transform_parent(
  frame : Frame,
  target_id : Int32,
  overrides : Map[Int32, Matrix]?,
) -> Matrix {
  guard target_id > 0 &&
    frame.parents.get(target_id) is Some(parent) &&
    parent > 0 &&
    frame.objects.get(parent) is Some(obj) &&
    is_transform_component_kind(obj.kind) else {
    return identity()
  }
  match overrides {
    Some(worlds) => world_of(frame, parent, worlds)
    None => world_of(frame, parent, Map([]))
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
  guard frame.objects.get(target_id) is Some(obj) && is_node_kind(obj.kind) else {
    return false
  }
  let (pos, prev) = match source {
    SrcPointer(p, prev_p) => (p, prev_p)
    _ => (pt(0.0, 0.0), pt(0.0, 0.0))
  }
  guard pos.is_finite() && prev.is_finite() else { return false }
  let parent_world = frame.transform_parent(target_id, overrides)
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
  guard nx.is_finite() && ny.is_finite() else { return false }
  frame.pose[(target_id, 13)] = @rive.Float32(nx)
  frame.pose[(target_id, 14)] = @rive.Float32(ny)
  true
}
