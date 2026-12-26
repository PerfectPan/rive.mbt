///|
/// One mounted artboard. Child indices and scroll state must stay paired with
/// this pose through list recycling and slot replacement.
priv struct Scene {
  frame : Frame
  media : Media
  order : DrawOrderPlan
  is_root : Bool
  scope_id : Int32
  /// Declaration order drives focus, semantics and input. Playback also
  /// needs the simple and remapped clips interleaved with these machines.
  machines : Array[MachineInstance]
  text_styles : TextStyles
  held_vms : Map[Int32, HeldVms]
  nested : Array[NestedInstance]
  nested_by_id : Map[Int32, Int32]
  lists : Array[ComponentListState]
  lists_by_id : Map[Int32, Int32]
  scrolls : Array[ScrollState]
  scroll_bars : Array[ScrollBarState]
  pointer_state : PointerState
  text_inputs : Map[Int32, TextInputState]
  joystick_overrides : Map[Int32, (Double, Double)]
  layout_anim : LayoutAnimState
  has_layout_anim : Bool
}

///|
fn Board::new_scene(
  self : Board,
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  machines : Array[MachineInstance],
  text_styles : TextStyles,
  scope? : Int32,
) -> Scene {
  let frame = self.frame.instantiate()
  let (lists, lists_by_id) = build_component_list_states(self)
  {
    frame,
    media: self.media,
    order: self.order,
    is_root: scope is None,
    scope_id: scope.unwrap_or(0),
    machines,
    text_styles,
    held_vms: Map([]),
    nested,
    nested_by_id,
    lists,
    lists_by_id,
    scrolls: self.scrolls.map(spec => ScrollState::new(spec, self.frame)),
    scroll_bars: self.scroll_bars.map(spec => { spec, thumb_press: None, }),
    pointer_state: Default::default(),
    joystick_overrides: Map([]),
    text_inputs: build_text_input_states(frame),
    layout_anim: Default::default(),
    has_layout_anim: self.has_layout_anim,
  }
}

///|
/// A static query has no mounted children, playback or input state.
fn Frame::static_scene(
  self : Frame,
  order~ : DrawOrderPlan = Default::default(),
  media~ : Media = Default::default(),
) -> Scene {
  {
    frame: self,
    media,
    order,
    is_root: true,
    scope_id: 0,
    machines: [],
    text_styles: Default::default(),
    held_vms: Map([]),
    nested: [],
    nested_by_id: {},
    lists: [],
    lists_by_id: {},
    scrolls: [],
    scroll_bars: [],
    pointer_state: Default::default(),
    joystick_overrides: Map([]),
    text_inputs: {},
    layout_anim: Default::default(),
    has_layout_anim: false,
  }
}

///|
priv struct Placement {
  transform : Matrix
  origin : (Double, Double)?
  size : (Double, Double)?
  ltr : Bool
}

///|
fn Placement::root() -> Placement {
  { transform: identity(), origin: None, size: None, ltr: true, }
}

///|
fn Scene::active_layout_anim(self : Scene) -> LayoutAnimState? {
  if self.has_layout_anim || (!self.is_root && self.layout_anim.initialized) {
    Some(self.layout_anim)
  } else {
    None
  }
}

///|
fn Frame::origin(self : Frame, origin : (Double, Double)?) -> (Double, Double) {
  match origin {
    Some(pair) => pair
    None => (self.num(0, 11, 0), self.num(0, 12, 0))
  }
}

///|
fn Frame::dimensions(
  self : Frame,
  size : (Double, Double)?,
) -> (Double, Double) {
  match size {
    Some(pair) => pair
    None => (self.num(0, 7, 0), self.num(0, 8, 0))
  }
}

///|
/// Why: declaration order puts direct children before mounted rows. A row's
/// synthetic spec carries the list host id. Drawing and hit testing have their
/// own order, and unmounted rows participate only in focus traversal.
#locals(visit)
fn Scene::each_child(
  self : Scene,
  visit : (NestedInstance, Bool) -> Unit,
) -> Unit {
  for inst in self.nested {
    visit(inst, false)
  }
  for list in self.lists {
    for row in list.rows {
      if row is Some(item) {
        visit(item.inst, true)
      }
    }
  }
}

///|
fn Scene::any_child(
  self : Scene,
  test_child : (NestedInstance) -> Bool,
) -> Bool {
  self.nested.any(test_child) ||
  self.lists.any(list => {
    list.rows.any(row => row is Some(item) && test_child(item.inst))
  })
}

///|
fn Frame::nested_size(
  self : Frame,
  id : Int32,
  layout : LayoutSolution,
) -> (Double, Double)? {
  match self.objects[id].kind {
    452 => layout.nested_sizes.get(id)
    451 if self.num(id, 538, 0).to_int() == 7 =>
      layout.boxes.get(self.parents[id]).map(box => (box.2, box.3))
    _ => None
  }
}

///|
fn LayoutSolution::row_slot(
  self : LayoutSolution,
  key : (Int32, Int32),
) -> ((Double, Double)?, Bool) {
  (
    self.list_row_boxes.get(key).map(box => (box.2, box.3)),
    self.list_row_ltr.get(key).unwrap_or(true),
  )
}

///|
#locals(visit)
fn Scene::each_child_path(
  self : Scene,
  parent : String,
  visit : (NestedInstance, String) -> Unit,
) -> Unit {
  for inst in self.nested {
    visit(inst, join_source_path(parent, nested_path_label(inst)))
  }
  for list in self.lists {
    for i, slot in list.rows {
      if slot is Some(row) {
        visit(row.inst, list_row_source_path(parent, list, i))
      }
    }
  }
}

///|
fn Scene::each_descendant(
  self : Scene,
  visit : (NestedInstance) -> Unit,
) -> Unit {
  self.each_child((inst, _) => {
    visit(inst)
    inst.scene.each_descendant(visit)
  })
}

///|
/// Paths name direct mounts in declaration order. Synthetic list rows have a
/// separate addressing scheme, even when they share a name with a mount.
fn Scene::child_named(self : Scene, name : String) -> NestedInstance? {
  self.nested.iter().find_first(inst => inst.name == name)
}

///|
fn Scene::nested_path(self : Scene, path : String) -> (Frame, NestedInstance)? {
  if path == "" {
    return None
  }
  let mut scene = self
  let mut found = None
  for part in path.split("/") {
    guard scene.child_named(part.to_owned()) is Some(inst) else { return None }
    found = Some((scene.frame, inst))
    scene = inst.scene
  }
  found
}

///|
fn Scene::frame_at(self : Scene, path : String) -> Frame? {
  if path == "" {
    Some(self.frame)
  } else {
    self.nested_path(path).map(found => found.1.scene.frame)
  }
}

///|
/// Why: a new store reuses instance ids and sequence numbers. Release each
/// previous binding before any instance can read from the replacement store.
/// Preserve local clocks before descending into a subtree, once per subtree.
fn Scene::release_view_models(
  self : Scene,
  mounts : Mounts,
  keep? : Map[Int32, KeptDurations],
) -> Unit {
  self.frame.reset_bindings()
  for sm in self.machines {
    sm.reset_bindings()
  }
  for inst in self.nested {
    if keep is Some(kept) {
      inst.keep_durations(kept)
    }
    if inst.local_active_vm is Some(runtime) {
      clear_nested_vm_parent_writebacks(runtime, self.frame)
    }
    inst.vm_inst_id = -1
    inst.local_active_vm = None
    inst.local_global_vms.clear()
    inst.scene.held_vms.clear()
    inst.scene.release_view_models(mounts)
  }
  self.text_styles.release()
  self.frame.styled_runs.clear()
  release_component_lists_view_models(self.lists, mounts)
}
