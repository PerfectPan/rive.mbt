///|
priv struct JoystickSpec {
  id : Int32
  x_clip : Int32
  y_clip : Int32
  flags : UInt32
  handle_source : Int32
  nested_remaps : Array[Int32]
}

///|
const JOYSTICK_FLAG_INVERT_X : UInt32 = 1U

///|
const JOYSTICK_FLAG_INVERT_Y : UInt32 = 2U

///|
/// Largest finite IEEE-754 single-precision magnitude accepted for joystick
/// axis inputs. Values outside this range overflow to infinity in Rive's
/// 32-bit float properties and can overflow frame math.
const MAX_JOYSTICK_AXIS : Double = 3.4028234663852886e38

///|
fn is_valid_joystick_axis(v : Double) -> Bool {
  v.is_finite() && v.abs() <= MAX_JOYSTICK_AXIS
}

///|
fn collect_clip_nested_remaps(
  objects : Array[@rive.RivObject],
  clip : @rive.Clip,
  out : Array[Int32],
) -> Unit {
  for track in clip.tracks {
    if objects.get(track.target) is Some(target) &&
      target.kind == 98 &&
      !out.contains(track.target) {
      out.push(track.target)
    }
  }
}

///|
/// Extract `Joystick` (148) components declared on an artboard along with
/// their axis animation clips, optional handle source, and dependent
/// `NestedRemapAnimation` (98) targets.
fn extract_joysticks(
  objects : Array[@rive.RivObject],
  clips : Array[@rive.Clip],
  warnings : Set[String],
) -> (Array[JoystickSpec], Bool) {
  let specs : Array[JoystickSpec] = []
  let mut apply_before_update = true
  for id in 1..<objects.length() {
    let obj = objects[id]
    if obj.kind != 148 {
      continue
    }
    let raw_x_id = int_field(obj, 301, -1)
    let raw_y_id = int_field(obj, 302, -1)
    let x_clip = if raw_x_id >= 0 && raw_x_id < clips.length() {
      raw_x_id
    } else {
      -1
    }
    let y_clip = if raw_y_id >= 0 && raw_y_id < clips.length() {
      raw_y_id
    } else {
      -1
    }
    let flags : UInt32 = match obj.props.get(312) {
      Some(@rive.Uint(v)) => v
      _ => 0U
    }
    let handle_source = match obj.props.get(313) {
      None | Some(@rive.Uint(0xFFFF_FFFFU)) => -1
      Some(@rive.Uint(v)) if v <= 2147483647U => {
        let hs = v.reinterpret_as_int()
        if hs > 0 &&
          hs < objects.length() &&
          hs != id &&
          is_transform_component_kind(objects[hs].kind) {
          hs
        } else {
          warnings.insert("JoystickHandleSource")
          -1
        }
      }
      _ => {
        warnings.insert("JoystickHandleSource")
        -1
      }
    }
    if handle_source >= 0 {
      apply_before_update = false
    }
    let nested_remaps : Array[Int32] = []
    if y_clip >= 0 {
      collect_clip_nested_remaps(objects, clips[y_clip], nested_remaps)
    }
    if x_clip >= 0 {
      collect_clip_nested_remaps(objects, clips[x_clip], nested_remaps)
    }
    specs.push({ id, x_clip, y_clip, flags, handle_source, nested_remaps, })
  }
  (specs, apply_before_update)
}

///|
fn joystick_axis_frame(
  clip : @rive.Clip,
  raw_axis : Double,
  invert : Bool,
) -> Double? {
  if !raw_axis.is_finite() || clip.fps <= 0 {
    return None
  }
  let axis = if invert { -raw_axis } else { raw_axis }
  let duration = clip.duration_seconds()
  let factor = axis * 0.5 + 0.5
  let raw_frame = factor * duration * clip.fps.to_double()
  let clamped_frame = if raw_frame.is_finite() {
    raw_frame
  } else if factor < 0.0 {
    clip.start_frame.to_double()
  } else {
    clip.end_frame.to_double()
  }
  Some(if clip.quantize { clamped_frame.floor() } else { clamped_frame })
}

///|
/// Mirror `Joystick::update`: derive `(x, y)` in `[-1, 1]` from the resolved
/// `handleSource` world translation mapped into the joystick's local bounds.
fn update_joystick_from_handle(
  frame : Frame,
  media : Media,
  lists : Array[ComponentListState],
  lists_by_id : Map[Int32, Int32],
  spec : JoystickSpec,
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  scrolls : Array[ScrollState],
  scroll_bars : Array[ScrollBarState],
) -> Unit {
  if spec.handle_source <= 0 || spec.handle_source >= frame.objects.length() {
    return
  }
  let w_board = frame.num(0, 7, 0.0)
  let h_board = frame.num(0, 8, 0.0)
  let collapsed = frame.compute_collapsed()
  let layout = frame.solve_layout(
    w_board,
    h_board,
    nested,
    nested_by_id,
    collapsed~,
    media~,
    lists~,
    lists_by_id~,
    scroll=scrolls,
    scroll_bars~,
  )
  let overrides = frame.solve_constraints(worlds=layout.transforms, collapsed~)
  let pos_x = frame.num(spec.id, 303, 0.0)
  let pos_y = frame.num(spec.id, 304, 0.0)
  if !pos_x.is_finite() || !pos_y.is_finite() {
    return
  }
  let parent = int_field(frame.objects[spec.id], 5, 0)
  let parent_world = if parent > 0 &&
    parent < frame.objects.length() &&
    is_transform_component_kind(frame.objects[parent].kind) {
    world_of(frame, parent, overrides)
  } else {
    identity()
  }
  let world = parent_world.concat({ ..identity(), x: pos_x, y: pos_y, })
  guard invert_matrix(world) is Some(inv) else { return }
  let handle_world = world_of(frame, spec.handle_source, overrides)
  if !handle_world.x.is_finite() || !handle_world.y.is_finite() {
    return
  }
  let pos = inv.apply(pt(handle_world.x, handle_world.y))
  let width = frame.num(spec.id, 305, 100.0)
  let height = frame.num(spec.id, 306, 100.0)
  let origin_x = frame.num(spec.id, 307, 0.5)
  let origin_y = frame.num(spec.id, 308, 0.5)
  if !origin_x.is_finite() || !origin_y.is_finite() {
    return
  }
  let left = -width * origin_x
  let top = -height * origin_y
  let fx = if !width.is_finite() || width == 0.0 {
    0.0
  } else {
    (pos.x - left) * 2.0 / width - 1.0
  }
  let fy = if !height.is_finite() || height == 0.0 {
    0.0
  } else {
    (pos.y - top) * 2.0 / height - 1.0
  }
  if fx.is_finite() {
    frame.pose[(spec.id, 299)] = @rive.Float32(fx)
  }
  if fy.is_finite() {
    frame.pose[(spec.id, 300)] = @rive.Float32(fy)
  }
}

///|
fn refresh_nested_remaps_by_ids(
  parent_frame : Frame,
  remap_ids : Array[Int32],
  nested : Array[NestedInstance],
  store : VmStore,
  vm_context : Array[Int32],
  depth : Int32,
) -> Unit {
  if remap_ids.is_empty() || depth >= MAX_NESTED_DEPTH {
    return
  }
  let collapsed = parent_frame.compute_collapsed()
  for remap_id in remap_ids {
    for inst in nested {
      if is_collapsed(collapsed, inst.spec.id) {
        continue
      }
      for anim in inst.animations {
        if anim.spec.id == remap_id && anim.runtime is Remap(clip_index) {
          let child_ctx = inst.effective_vm_context(store, vm_context)
          apply_nested_remap(
            inst.board,
            inst.frame,
            parent_frame,
            anim.spec,
            clip_index,
            store~,
            vm_context=child_ctx,
          )
          // Propagate chained remaps or nested joysticks driven by this remap
          // within the same frame, bounded by MAX_NESTED_DEPTH.
          let sub_remaps : Array[Int32] = []
          if inst.board.clips.get(clip_index) is Some(sub_clip) {
            collect_clip_nested_remaps(inst.frame.objects, sub_clip, sub_remaps)
          }
          if !sub_remaps.is_empty() {
            refresh_nested_remaps_by_ids(
              inst.frame,
              sub_remaps,
              inst.nested,
              store,
              child_ctx,
              depth + 1,
            )
          }
          if !inst.board.joysticks.is_empty() {
            apply_board_joysticks(
              inst.board,
              inst.frame,
              inst.nested,
              inst.nested_by_id,
              inst.scrolls,
              inst.scroll_bars,
              inst.lists,
              inst.lists_by_id,
              store,
              child_ctx,
              inst.applied_once,
              inst.bind_sync,
              depth=depth + 1,
            )
          }
        }
      }
    }
  }
}

///|
fn apply_single_joystick(
  board : Board,
  frame : Frame,
  spec : JoystickSpec,
  nested : Array[NestedInstance],
  store : VmStore,
  vm_context : Array[Int32],
  refresh_remaps : Bool,
  depth : Int32,
) -> Unit {
  if board.clips.get(spec.x_clip) is Some(x_clip) {
    let raw_x = frame.num(spec.id, 299, 0.0)
    if joystick_axis_frame(
        x_clip,
        raw_x,
        (spec.flags & JOYSTICK_FLAG_INVERT_X) != 0U,
      )
      is Some(at) {
      frame.apply_clip(
        x_clip,
        at,
        1.0,
        key_binds?=board.clip_key_binds.get(spec.x_clip),
        store~,
        vm_context~,
        eases=Some(frame.key_eases(joystick_ease_site(spec.id), spec.x_clip)),
      )
    }
  }
  if board.clips.get(spec.y_clip) is Some(y_clip) {
    let raw_y = frame.num(spec.id, 300, 0.0)
    if joystick_axis_frame(
        y_clip,
        raw_y,
        (spec.flags & JOYSTICK_FLAG_INVERT_Y) != 0U,
      )
      is Some(at) {
      frame.apply_clip(
        y_clip,
        at,
        1.0,
        key_binds?=board.clip_key_binds.get(spec.y_clip),
        store~,
        vm_context~,
        eases=Some(frame.key_eases(joystick_ease_site(spec.id), spec.y_clip)),
      )
    }
  }
  if refresh_remaps {
    refresh_nested_remaps_by_ids(
      frame,
      spec.nested_remaps,
      nested,
      store,
      vm_context,
      depth,
    )
  }
}

///|
/// Snapshot current `(x, y)` axis values of every joystick on `board` so a
/// post-settle pass can detect whether bindings or nested events changed any
/// joystick and avoid re-applying partial-mix nested remaps redundantly.
fn snapshot_joystick_axes(
  board : Board,
  frame : Frame,
) -> Array[(Double, Double)] {
  board.joysticks.map(spec => {
    (frame.num(spec.id, 299, 0.0), frame.num(spec.id, 300, 0.0))
  })
}

///|
fn joystick_axes_changed(
  board : Board,
  frame : Frame,
  before : Array[(Double, Double)],
) -> Bool {
  if before.length() != board.joysticks.length() {
    return true
  }
  for i, spec in board.joysticks {
    let cur_x = frame.num(spec.id, 299, 0.0)
    let cur_y = frame.num(spec.id, 300, 0.0)
    if cur_x != before[i].0 || cur_y != before[i].1 {
      return true
    }
  }
  false
}

///|
/// Apply all `Joystick` (148) components on a board following upstream
/// `Artboard::updatePass` ordering: handle-free joysticks apply directly, while
/// boards with a `handleSource` joystick refresh transforms and bindings before
/// applying each handle-driven joystick.
fn apply_board_joysticks(
  board : Board,
  frame : Frame,
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  scrolls : Array[ScrollState],
  scroll_bars : Array[ScrollBarState],
  lists : Array[ComponentListState],
  lists_by_id : Map[Int32, Int32],
  store : VmStore,
  vm_context : Array[Int32],
  applied_once : Set[Int32],
  bind_sync : Map[Int32, BindSync],
  refresh_remaps~ : Bool = true,
  depth~ : Int32 = 0,
) -> Unit {
  if board.joysticks.is_empty() || depth >= MAX_NESTED_DEPTH {
    return
  }
  if board.joysticks_before_update {
    for spec in board.joysticks {
      apply_single_joystick(
        board, frame, spec, nested, store, vm_context, refresh_remaps, depth,
      )
    }
  } else {
    for spec in board.joysticks {
      if spec.handle_source >= 0 {
        apply_board_bindings(
          board, frame, store, vm_context, applied_once, bind_sync,
        )
        update_joystick_from_handle(
          frame,
          board.media,
          lists,
          lists_by_id,
          spec,
          nested,
          nested_by_id,
          scrolls,
          scroll_bars,
        )
      }
      apply_single_joystick(
        board, frame, spec, nested, store, vm_context, refresh_remaps, depth,
      )
    }
  }
}

///|
fn restore_joystick_overrides(
  frame : Frame,
  overrides : Map[Int32, (Double, Double)],
) -> Unit {
  for id, pair in overrides {
    frame.pose[(id, 299)] = @rive.Float32(pair.0)
    frame.pose[(id, 300)] = @rive.Float32(pair.1)
  }
}

///|
fn has_joystick_id(board : Board, id : Int32) -> Bool {
  for spec in board.joysticks {
    if spec.id == id {
      return true
    }
  }
  false
}

///|
/// Set the `(x, y)` axis coordinates of a `Joystick` (148) component identified
/// by its artboard component slot ID, optionally addressing a nested artboard
/// via a slash-separated component name path. Returns `false` without mutating
/// other nodes when the ID, path, or coordinates are invalid.
pub fn Player::set_joystick(
  self : Player,
  id : Int32,
  x : Double,
  y : Double,
  path~ : String = "",
) -> Bool {
  if self.in_tick ||
    id <= 0 ||
    !is_valid_joystick_axis(x) ||
    !is_valid_joystick_axis(y) {
    return false
  }
  if path == "" {
    if !has_joystick_id(self.board, id) {
      return false
    }
    self.joystick_overrides[id] = (x, y)
    self.frame.pose[(id, 299)] = @rive.Float32(x)
    self.frame.pose[(id, 300)] = @rive.Float32(y)
    let ctx = self.vm_context()
    apply_board_joysticks(
      self.board,
      self.frame,
      self.nested,
      self.nested_by_id,
      self.scrolls,
      self.scroll_bars,
      self.lists,
      self.lists_by_id,
      self.vm_store,
      ctx,
      self.applied_once,
      self.bind_sync,
    )
    return true
  }
  let mut cur_nested = self.nested
  let mut cur_ctx = self.vm_context()
  let mut found : NestedInstance? = None
  for part_view in path.split("/") {
    let segment = part_view.to_owned()
    if segment == "" {
      return false
    }
    let mut matched : NestedInstance? = None
    for inst in cur_nested {
      if inst.name == segment {
        matched = Some(inst)
        break
      }
    }
    guard matched is Some(inst) else { return false }
    cur_ctx = inst.effective_vm_context(self.vm_store, cur_ctx)
    found = Some(inst)
    cur_nested = inst.nested
  }
  guard found is Some(inst) else { return false }
  if !has_joystick_id(inst.board, id) {
    return false
  }
  inst.joystick_overrides[id] = (x, y)
  inst.frame.pose[(id, 299)] = @rive.Float32(x)
  inst.frame.pose[(id, 300)] = @rive.Float32(y)
  apply_board_joysticks(
    inst.board,
    inst.frame,
    inst.nested,
    inst.nested_by_id,
    inst.scrolls,
    inst.scroll_bars,
    inst.lists,
    inst.lists_by_id,
    self.vm_store,
    cur_ctx,
    inst.applied_once,
    inst.bind_sync,
  )
  true
}
