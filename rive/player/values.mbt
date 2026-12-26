///|
priv struct Frame {
  objects : Array[@rive.RivObject]
  /// Authored parent links are immutable and shared by every instance.
  parents : Array[Int32]
  children : Array[Array[Int32]]
  index : ComponentIndex
  pose : Map[(Int32, Int32), @rive.RivValue]
  /// Seek preserves bound values while rebuilding the pose. A replacement
  /// model starts with no matching source or previous target.
  applied_once : Set[Int32]
  bind_sync : Map[Int32, BindSync]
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
  node_slices : NodeSlices
  /// The vertices of each `ListPath (619)` of this artboard instance, resolved
  /// from its bound list. Drawing, hit testing, measurement and layout read
  /// the same table.
  list_paths : Map[Int32, ListPathState]
  list_path_limit : Int32
  /// None on a frame without the import-time index.
  clip_sources : Set[Int32]?
  text_targets : TextPathTargets
  text_paths : Map[Int32, DirectTextPath]
  bound_dimensions : Set[(Int32, Int32)]
  /// Local geometry retained while a transparent shape defers a rebuild.
  measured_paths : Map[Int32, (Array[Vertex], Bool)]
  /// The decoder accepts major version 7 only.
  file_minor : Int32
}

///|
fn component_parents(objects : Array[@rive.RivObject]) -> Array[Int32] {
  objects.map(obj => int_field(obj, 5, 0))
}

///|
/// Component links are fixed at import. Style values and the Solo's
/// selected child are read from each instance's current pose.
priv struct ComponentIndex {
  has_layout : Bool
  solo_options : Map[Int32, Array[Int32]]
  styles : Array[Int32]
  participants : Map[Int32, Int32]
}

///|
fn index_components(
  objects : Array[@rive.RivObject],
  children : Array[Array[Int32]],
  warnings : Set[String],
) -> ComponentIndex {
  let participants : Map[Int32, Int32] = Map([])
  let styles = Array::make(objects.length(), -1)
  let solo_options : Map[Int32, Array[Int32]] = Map([])
  let mut has_layout = false
  for i, obj in objects {
    // An explicit style always wins, including when it follows its host.
    let explicit = int_field(obj, 494, -1)
    if objects.get(explicit) is Some({ kind: 420, .. }) {
      styles[i] = explicit
    }
    if i == 0 {
      continue
    }
    match obj.kind {
      147 => {
        solo_options[i] = children[i].filter(id => {
          !is_solo_property_child(objects[id].kind)
        })
        continue
      }
      420 => {
        let host = int_field(obj, 5, 0)
        if styles.get(host) is Some(-1) {
          styles[host] = i
        }
        continue
      }
      559 if int_field(obj, 5, 0) == 0 || (int_field(obj, 129, 0) & 256) != 0 =>
        has_layout = true
      409 | 451 | 452 | 1066 => has_layout = true
      _ => continue
    }
    guard obj.kind == 1066 else { continue }
    let parent = int_field(obj, 5, 0)
    guard parent > 0 &&
      objects.get(parent) is Some(host) &&
      is_participant_host_kind(host.kind) &&
      !participants.contains(parent) else {
      warnings.insert("LayoutParticipant")
      continue
    }
    participants[parent] = i
    let bad_props = uint_prop_exceeds(obj, 596, 1U) ||
      uint_prop_exceeds(obj, 1046, 9U) ||
      [655, 656].any(key => uint_prop_exceeds(obj, key, 2U)) ||
      [607, 608, 627, 628, 629, 630].any(key => uint_prop_exceeds(obj, key, 3U)) ||
      [500, 501, 502, 503, 1057, 1058, 1066, 1067].any(key => {
        has_non_finite_prop(obj, key)
      })
    if bad_props {
      warnings.insert("LayoutParticipant")
    }
  }
  for i in 1..<objects.length() {
    guard objects[i].kind == 1068 else { continue }
    let parent = int_field(objects[i], 5, 0)
    guard parent > 0 &&
      objects.get(parent) is Some(host) &&
      (is_layout_provider_kind(host.kind) || participants.contains(parent)) else {
      warnings.insert("GridItemPlacement")
      continue
    }
  }
  { has_layout, solo_options, styles, participants, }
}

///|
fn Frame::new(
  objects : Array[@rive.RivObject],
  children : Array[Array[Int32]],
  parents? : Array[Int32],
  index? : ComponentIndex,
  constraints~ : Array[ConstraintStep] = [],
  bone_ids~ : Array[Int32] = [],
  node_slices~ : NodeSlices = Default::default(),
  list_path_limit~ : Int32 = MAX_VM_LIST_ITEMS,
  clip_sources? : Set[Int32],
  text_targets~ : TextPathTargets = Default::default(),
  file_minor~ : Int32 = 0,
) -> Frame {
  {
    objects,
    parents: match parents {
      Some(ids) => ids
      None => component_parents(objects)
    },
    children,
    index: match index {
      Some(index) => index
      None => index_components(objects, children, Set([]))
    },
    pose: {},
    applied_once: Set([]),
    bind_sync: Map([]),
    text_overrides: {},
    template_once: {},
    styled_runs: {},
    eases: Map([]),
    triggers: Default::default(),
    constraints,
    bone_ids,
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
    parents=self.parents,
    index=self.index,
    constraints=self.constraints,
    bone_ids=self.bone_ids,
    node_slices=self.node_slices,
    list_path_limit=self.list_path_limit,
    clip_sources?=self.clip_sources,
    text_targets=self.text_targets,
    file_minor=self.file_minor,
  )
}

///|
/// A replacement model starts with no captured input or retained geometry.
fn Frame::reset_bindings(self : Frame) -> Unit {
  self.applied_once.clear()
  self.bind_sync.clear()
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
fn Frame::prop(f : Frame, id : Int32, key : Int32) -> @rive.RivValue? {
  match f.pose.get((id, key)) {
    Some(v) => Some(v)
    None => f.objects[id].props.get(key)
  }
}

///|
fn Frame::num(f : Frame, id : Int32, key : Int32, fallback : Double) -> Double {
  number(f.prop(id, key), fallback)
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
  match f.prop(id, key) {
    Some(@rive.Text(s)) => s
    _ => fallback
  }
}

///|
/// Read a full unsigned 32-bit field (e.g. packed 4-byte weight/index lanes)
/// without truncating values whose high bit is set.
fn Frame::uint(f : Frame, id : Int32, key : Int32, fallback : UInt32) -> UInt32 {
  match f.prop(id, key) {
    Some(@rive.Uint(v)) => v
    _ => fallback
  }
}

///|
fn Frame::named_component(self : Frame, name : String, kind : Int32) -> Int32? {
  if name == "" {
    return None
  }
  for id in 1..<self.objects.length() {
    let obj = self.objects[id]
    if obj.kind == kind && text(obj, 4) == name {
      return Some(id)
    }
  }
  None
}
