///|
/// A wheel gesture reports no explicit end and closes after this idle interval,
/// matching `rive::scrollIdleSeconds`.
const SCROLL_IDLE_SECONDS : Double = 0.1

///|
/// Authored, immutable description of one validated ScrollConstraint (521).
/// Its parent is the scrolling content LayoutComponent (409) and the content's
/// parent is the viewport (LayoutComponent 409 or Artboard 1).
priv struct ScrollSpec {
  id : Int32
  content : Int32
  viewport : Int32
  /// DraggableConstraintDirection: 0 = horizontal, 1 = vertical, 2 = both.
  direction : Int32
  physics : ScrollPhysicsKind
  /// Tree depth of `content` so outer scrolls apply before inner scrolls.
  depth : Int32
}

///|
/// Authored, immutable description of one validated ScrollBarConstraint (522).
/// Its parent is the thumb LayoutComponent (409), its grandparent is the track
/// (LayoutComponent 409 or Artboard 1), and `scroll_index` points into the
/// owning board's `scrolls` array.
priv struct ScrollBarSpec {
  id : Int32
  thumb : Int32
  track : Int32
  scroll_index : Int32
  /// DraggableConstraintDirection: 0 = horizontal, 1 = vertical, 2 = both.
  direction : Int32
}

///|
/// Why: upstream `m_rowPool` reuses recycled row artboards, carrying over
/// layout readiness and inner scroll offsets (which are not reset by property
/// recorders). Storing only those pure numeric snapshots preserves nested
/// scroll/reveal timing while instantiating fresh state machines, pointers,
/// and focus scopes so recycled slots can never leak stale input or focus.
priv struct PooledRowSnapshot {
  scroll_offsets : Array[(Double, Double)]
  inner_pools : Array[Map[(Int32, Int32), Array[PooledRowSnapshot]]]
}

///|
/// Bounded pool stack depth per `(list_host_id, board_id)`.
const MAX_POOLED_ROW_SNAPSHOTS : Int32 = 64

///|
priv enum ScrollDrag {
  Idle
  Tracking(Point)
  Dragging(Point)
}

///|
/// Playback-owned mutable state of one ScrollConstraint. Offsets represent
/// content displacement in viewport space (negative toward trailing content).
/// Owned strictly by `Player` or `NestedInstance`; `picture()` only reads it.
priv struct ScrollState {
  spec : ScrollSpec
  mut offset_x : Double
  mut offset_y : Double
  mut last_frame_x : Double
  mut last_frame_y : Double
  /// True while a wheel gesture owns this view (closes after SCROLL_IDLE_SECONDS).
  mut scrolling : Bool
  mut idle_seconds : Double
  mut drag : ScrollDrag
  mut scrollbar_dragging : Bool
  /// Last offset written to `frame.pose` so external animation/binding updates
  /// can be distinguished from our own writes.
  mut synced_x : Double
  mut synced_y : Double
  physics : ScrollPhysicsRuntime
  /// Per-player virtualized layout & anchoring state (populated when `virtualize` is active).
  mut virtual_layout : VirtualLayout?
  mut virtual_segment_hosts : Array[Int32]
  mut virtual_is_column : Bool
  mut virtual_windows_columns : Bool
  mut anchor_item : Int32
  mut anchor_host_id : Int32
  mut anchor_item_id : UInt64
  mut anchor_start : Double
  mut anchor_count : Int32
  /// LIFO pool snapshots per `(list_host_id, board_id)` to mirror upstream
  /// `m_rowPool` layout-readiness and carried-over inner scroll offsets without
  /// reusing dirty state machine, pointer, or focus instances.
  pooled_rows : Map[(Int32, Int32), Array[PooledRowSnapshot]]
}

///|
/// Playback-owned drag state of one ScrollBarConstraint (522).
priv struct ScrollBarState {
  spec : ScrollBarSpec
  mut thumb_press : Point?
}

///|
fn ScrollState::new(spec : ScrollSpec, f : Frame) -> ScrollState {
  let init_x = f.num(spec.id, 759, 0.0)
  let init_y = f.num(spec.id, 760, 0.0)
  {
    spec,
    offset_x: init_x,
    offset_y: init_y,
    last_frame_x: init_x,
    last_frame_y: init_y,
    scrolling: false,
    idle_seconds: 0.0,
    drag: Idle,
    scrollbar_dragging: false,
    synced_x: init_x,
    synced_y: init_y,
    physics: ScrollPhysicsRuntime::new(spec.physics),
    virtual_layout: None,
    virtual_segment_hosts: [],
    virtual_is_column: true,
    virtual_windows_columns: false,
    anchor_item: -1,
    anchor_host_id: -1,
    anchor_item_id: 0UL,
    anchor_start: 0.0,
    anchor_count: 0,
    pooled_rows: Map([]),
  }
}

///|
fn ScrollState::stop_wheel(self : ScrollState) -> Unit {
  self.scrolling = false
  self.idle_seconds = 0.0
}

///|
fn Scene::clear_scroll_input(self : Scene, now : Double) -> Unit {
  for scroll in self.scrolls {
    scroll.clear_gesture(self.frame, now)
  }
  for bar in self.scroll_bars {
    bar.clear_gesture()
  }
}

///|
fn ScrollState::clear_gesture(
  self : ScrollState,
  f : Frame,
  now : Double,
) -> Unit {
  self.stop_wheel()
  self.drag = Idle
  self.scrollbar_dragging = false
  self.physics.reset(now)
  self.sync_to_pose(f)
}

///|
fn ScrollBarState::clear_gesture(self : ScrollBarState) -> Unit {
  self.thumb_press = None
}

///|
fn ScrollState::direction(self : ScrollState, f : Frame) -> Int32 {
  f.num(self.spec.id, 722, self.spec.direction.to_double()).to_int()
}

///|
fn ScrollState::constrains_x(self : ScrollState, f : Frame) -> Bool {
  self.direction(f) is (0 | 2)
}

///|
fn ScrollState::constrains_y(self : ScrollState, f : Frame) -> Bool {
  self.direction(f) is (1 | 2)
}

///|
fn ScrollState::interactive(self : ScrollState, f : Frame) -> Bool {
  f.num(self.spec.id, 891, 1.0) != 0.0
}

///|
fn ScrollState::wheel_enabled(self : ScrollState, f : Frame) -> Bool {
  self.interactive(f) && (f.uint(self.spec.id, 466, 1U) & 1U) != 0U
}

///|
fn ScrollState::drag_multiplier(self : ScrollState, f : Frame) -> Double {
  f.num(self.spec.id, 1029, 1.0)
}

///|
fn ScrollState::snap(self : ScrollState, f : Frame) -> Bool {
  f.num(self.spec.id, 724, 0.0) != 0.0
}

///|
fn ScrollState::threshold(self : ScrollState, f : Frame) -> Double {
  f.num(self.spec.id, 894, 0.0).max(0.0)
}

///|
fn ScrollState::virtualize(self : ScrollState, f : Frame) -> Bool {
  f.num(self.spec.id, 850, 0.0) != 0.0
}

///|
fn ScrollState::infinite(self : ScrollState, f : Frame) -> Bool {
  self.virtualize(f) && f.num(self.spec.id, 851, 0.0) != 0.0
}

///|
fn ScrollState::virtualize_buffer(self : ScrollState, f : Frame) -> Int32 {
  let raw = f.uint(self.spec.id, 221, 0U)
  raw.min(MAX_VIRTUAL_BUFFER.reinterpret_as_uint()).reinterpret_as_int()
}

///|
fn ScrollState::loops_x(self : ScrollState, f : Frame) -> Bool {
  self.infinite(f) && (!self.virtual_is_column || self.virtual_windows_columns)
}

///|
fn ScrollState::loops_y(self : ScrollState, f : Frame) -> Bool {
  self.infinite(f) && self.virtual_is_column
}

///|
fn ScrollState::scroll_active(self : ScrollState) -> Bool {
  !(self.drag is Idle) ||
  self.scrollbar_dragging ||
  self.scrolling ||
  self.physics.running()
}

///|
fn ScrollState::sync_to_pose(self : ScrollState, f : Frame) -> Unit {
  if self.constrains_x(f) {
    f.pose[(self.spec.id, 759)] = @rive.Float32(self.offset_x)
    self.synced_x = self.offset_x
  }
  if self.constrains_y(f) {
    f.pose[(self.spec.id, 760)] = @rive.Float32(self.offset_y)
    self.synced_y = self.offset_y
  }
  f.pose[(self.spec.id, 1023)] = @rive.Float32(self.physics.speed_x)
  f.pose[(self.spec.id, 1024)] = @rive.Float32(self.physics.speed_y)
  f.pose[(self.spec.id, 1025)] = @rive.Flag(self.scroll_active())
}

///|
fn scroll_metric_ratio(offset : Double, max_offset : Double) -> Double {
  guard max_offset.is_finite() && max_offset != 0.0 else { return 0.0 }
  let pct = offset / max_offset
  if pct.is_finite() {
    pct
  } else {
    0.0
  }
}

///|
fn ScrollState::sync_metrics_to_pose(
  self : ScrollState,
  f : Frame,
  sol : LayoutSolution,
) -> Unit {
  self.sync_to_pose(f)
  let (max_x, max_y) = self.max_offsets(f, sol)
  f.pose[(self.spec.id, 761)] = @rive.Float32(
    scroll_metric_ratio(self.offset_x, max_x),
  )
  f.pose[(self.spec.id, 762)] = @rive.Float32(
    scroll_metric_ratio(self.offset_y, max_y),
  )
}

///|
fn ScrollState::adopt_pose_offsets(self : ScrollState, f : Frame) -> Unit {
  if f.pose.get((self.spec.id, 759)) is Some(v) {
    let x = number(Some(v), self.offset_x)
    if x.is_finite() && x != self.synced_x {
      self.offset_x = x
      self.synced_x = x
    }
  }
  if f.pose.get((self.spec.id, 760)) is Some(v) {
    let y = number(Some(v), self.offset_y)
    if y.is_finite() && y != self.synced_y {
      self.offset_y = y
      self.synced_y = y
    }
  }
}

///|
fn scroll_node_depth(objects : Array[@rive.RivObject], id : Int32) -> Int32 {
  let mut depth = 0
  let mut at = id
  while at > 0 && depth < 128 {
    at = int_field(objects[at], 5, 0)
    depth += 1
  }
  depth
}

///|
fn scroll_hierarchy(
  objects : Array[@rive.RivObject],
  id : Int32,
) -> (Int32, Int32, Int32)? {
  let child = int_field(objects[id], 5, 0)
  let dir = int_field(objects[id], 722, 1)
  guard child > 0 &&
    objects.get(child) is Some({ kind: 409, .. }) &&
    dir is (0 | 1 | 2) else {
    return None
  }
  let parent = int_field(objects[child], 5, 0)
  guard objects.get(parent) is Some(obj) && obj.kind is (409 | 1) else {
    return None
  }
  Some((child, parent, dir))
}

///|
/// Collect valid ScrollConstraint (521) entries on a board, sorted outermost
/// first so nested scrolls compose cleanly. Invalid setups or non-virtualized
/// infinite views retain "ScrollConstraint" warnings.
fn extract_scroll(
  objects : Array[@rive.RivObject],
  physics : Array[ScrollPhysicsKind],
  warnings : Set[String],
) -> Array[ScrollSpec] {
  let specs : Array[ScrollSpec] = []
  for id in 1..<objects.length() {
    guard objects[id].kind == 521 else { continue }
    guard scroll_hierarchy(objects, id) is Some((content, viewport, dir)) &&
      (
        number(objects[id].props.get(851), 0.0) == 0.0 ||
        number(objects[id].props.get(850), 0.0) != 0.0
      ) else {
      warnings.insert("ScrollConstraint")
      continue
    }
    // Why: ScrollConstraint::import only clones a Backboard physics record
    // addressed by physicsId (726); physicsTypeValue (727) alone does not
    // instantiate a physics object when physicsId is unset (-1 / 0xFFFFFFFF).
    let phys_kind : ScrollPhysicsKind = match objects[id].props.get(726) {
      None | Some(@rive.Uint(0xFFFF_FFFFU)) => PhysicsNone
      Some(@rive.Uint(v)) if physics.get(v.reinterpret_as_int()) is Some(kind) &&
        !(kind is PhysicsNone) => kind
      _ => {
        warnings.insert("ScrollPhysics")
        PhysicsNone
      }
    }
    specs.push({
      id,
      content,
      viewport,
      direction: dir,
      physics: phys_kind,
      depth: scroll_node_depth(objects, content),
    })
  }
  specs.sort_by((a, b) => a.depth.compare(b.depth))
  specs
}

///|
/// Collect valid ScrollBarConstraint (522) entries referencing a validated
/// ScrollConstraint on this board. Orphan or invalid scrollbars retain the
/// "ScrollBarConstraint" warning.
fn extract_scroll_bars(
  objects : Array[@rive.RivObject],
  scrolls : Array[ScrollSpec],
  warnings : Set[String],
) -> Array[ScrollBarSpec] {
  let by_id : Map[Int32, Int32] = Map([])
  for i, s in scrolls {
    by_id[s.id] = i
  }
  let bars : Array[ScrollBarSpec] = []
  for id in 1..<objects.length() {
    guard objects[id].kind == 522 else { continue }
    guard scroll_hierarchy(objects, id) is Some((thumb, track, direction)) &&
      by_id.get(int_field(objects[id], 725, -1)) is Some(scroll_index) else {
      warnings.insert("ScrollBarConstraint")
      continue
    }
    bars.push({ id, thumb, track, scroll_index, direction, })
  }
  bars
}
