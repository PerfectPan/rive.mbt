///|
priv struct Frame {
  objects : Array[@rive.RivObject]
  children : Array[Array[Int32]]
  pose : Map[(Int32, Int32), @rive.RivValue]
  text_overrides : Map[Int32, String]
  /// Values captured by `Once` binds on string templates, keyed by the board
  /// binding, the template and the bind's slot in it.
  template_once : Map[(Int32, Int32, Int32), DataVal]
  /// Runs of the Texts whose styles reach another artboard, by Text ID. Drawing,
  /// hit testing and measurement all read the same resolved runs.
  styled_runs : Map[Int32, Array[StyledRun]]
  /// Interpolator sites of this artboard instance: its board bindings, keyed by
  /// `bind_ease_key`, and the bound keyframes of the timeline, nested and
  /// joystick animations it plays, keyed by animation site, clip, track and key.
  eases : Map[(Int32, Int32, Int32, Int32), EaseSite]
  triggers : TriggerChanges
  constraints : Array[ConstraintStep]
  bone_ids : Array[Int32]
  has_solo : Bool
  node_slices : NodeSlices
  /// The vertices of each `ListPath (619)` of this artboard instance, resolved
  /// from its bound list. Drawing, hit testing, measurement and layout read
  /// the same table.
  list_paths : Map[Int32, ListPathState]
  list_path_limit : Int32
  clip_sources : Set[Int32]
  text_targets : TextPathTargets
  text_paths : Map[Int32, DirectTextPath]
  bound_dimensions : Set[(Int32, Int32)]
  /// Local geometry retained while a transparent shape defers a rebuild.
  measured_paths : Map[Int32, (Array[Vertex], Bool)]
  /// The decoder accepts major version 7 only.
  file_minor : Int32
}

///|
fn Frame::new(
  objects : Array[@rive.RivObject],
  children : Array[Array[Int32]],
  constraints~ : Array[ConstraintStep] = [],
  bone_ids~ : Array[Int32] = [],
  has_solo~ : Bool = false,
  node_slices~ : NodeSlices = NodeSlices::new(),
  list_path_limit~ : Int32 = MAX_VM_LIST_ITEMS,
  clip_sources~ : Set[Int32] = Set([]),
  text_targets~ : TextPathTargets = TextPathTargets::new(),
  file_minor~ : Int32 = 0,
) -> Frame {
  {
    objects,
    children,
    pose: {},
    text_overrides: {},
    template_once: {},
    styled_runs: {},
    eases: Map([]),
    triggers: TriggerChanges::new(),
    constraints,
    bone_ids,
    has_solo,
    node_slices,
    list_paths: Map([]),
    list_path_limit,
    clip_sources,
    text_targets,
    text_paths: Map([]),
    bound_dimensions: Set([]),
    measured_paths: Map([]),
    file_minor,
  }
}

///|
/// Why: a nested instance or style can share the definition's geometry
/// indices, but a list edit or trigger belongs to one player.
fn Frame::instantiate(self : Frame) -> Frame {
  Frame::new(
    self.objects,
    self.children,
    constraints=self.constraints,
    bone_ids=self.bone_ids,
    has_solo=self.has_solo,
    node_slices=self.node_slices,
    list_path_limit=self.list_path_limit,
    clip_sources=self.clip_sources,
    text_targets=self.text_targets,
    file_minor=self.file_minor,
  )
}

///|
/// A replacement model starts with no captured input or retained geometry.
fn Frame::reset_bindings(self : Frame) -> Unit {
  self.template_once.clear()
  self.list_paths.clear()
  self.measured_paths.clear()
  self.text_paths.clear()
  self.bound_dimensions.clear()
  self.eases.clear()
}

///|
fn number(raw : @rive.RivValue?, fallback : Double) -> Double {
  match raw {
    Some(@rive.Float32(v)) if v.is_finite() => v
    Some(@rive.Uint(v)) | Some(@rive.Color(v)) => v.to_double()
    Some(@rive.Flag(v)) => if v { 1.0 } else { 0.0 }
    _ => fallback
  }
}

///|
fn text(obj : @rive.RivObject, key : Int32) -> String {
  match obj.props.get(key) {
    Some(@rive.Text(name)) => name
    _ => ""
  }
}

///|
fn int_field(obj : @rive.RivObject, key : Int32, fallback : Int32) -> Int32 {
  match obj.props.get(key) {
    Some(@rive.Uint(v)) if v <= 2147483647U => v.reinterpret_as_int()
    _ => fallback
  }
}

///|
/// Why: unnamed components share a lookup path. Only the record that
/// declares this field may supply its default.
fn custom_prop_initial(kind : Int32, prop : Int32) -> @rive.RivValue? {
  match (kind, prop) {
    (127, 243) => Some(@rive.Float32(0))
    (129, 245) => Some(@rive.Flag(false))
    (130, 246) => Some(@rive.Text(""))
    (592, 836) => Some(@rive.Color(0xFF1D1D1DU))
    (613, 870) => Some(@rive.Uint(0U))
    // Why: an unset `Id` is `kEmptyId`, which is no option of the enum.
    (616, 872) => Some(@rive.Uint(0xFFFF_FFFFU))
    (100, 206) | (587, 824) => Some(@rive.Uint(EMPTY_ASSET_ID))
    _ => None
  }
}

///|
fn Frame::num(f : Frame, id : Int32, key : Int32, fallback : Double) -> Double {
  let value = match f.pose.get((id, key)) {
    Some(v) => Some(v)
    None => f.objects[id].props.get(key)
  }
  number(value, fallback)
}

///|
/// Read a string property, preferring dynamic text overrides (for TextValueRun
/// text property 268), then live animation pose, then the authored object value.
fn Frame::str(f : Frame, id : Int32, key : Int32, fallback : String) -> String {
  if key == 268 {
    if f.text_overrides.get(id) is Some(overridden) {
      return overridden
    }
  }
  let value = match f.pose.get((id, key)) {
    Some(v) => Some(v)
    None => f.objects[id].props.get(key)
  }
  match value {
    Some(@rive.Text(s)) => s
    _ => fallback
  }
}

///|
/// Read a full unsigned 32-bit field (e.g. packed 4-byte weight/index lanes)
/// without truncating values whose high bit is set.
fn Frame::uint(f : Frame, id : Int32, key : Int32, fallback : UInt32) -> UInt32 {
  let value = match f.pose.get((id, key)) {
    Some(v) => Some(v)
    None => f.objects[id].props.get(key)
  }
  match value {
    Some(@rive.Uint(v)) => v
    _ => fallback
  }
}
