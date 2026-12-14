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
  /// True while a primary pointer press is tracking this viewport.
  mut dragging : Bool
  /// True while an associated ScrollBarConstraint thumb is being dragged.
  mut scrollbar_dragging : Bool
  /// True once the press moved beyond the configured threshold.
  mut drag_started : Bool
  mut last_x : Double
  mut last_y : Double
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
  mut virtual_valid : Bool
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
  mut dragging_thumb : Bool
  mut last_x : Double
  mut last_y : Double
}

///|
fn ScrollState::new(spec : ScrollSpec, f : Frame) -> ScrollState {
  let ox = f.num(spec.id, 759, 0.0)
  let oy = f.num(spec.id, 760, 0.0)
  let init_x = if ox.is_finite() { ox } else { 0.0 }
  let init_y = if oy.is_finite() { oy } else { 0.0 }
  {
    spec,
    offset_x: init_x,
    offset_y: init_y,
    last_frame_x: init_x,
    last_frame_y: init_y,
    scrolling: false,
    idle_seconds: 0.0,
    dragging: false,
    scrollbar_dragging: false,
    drag_started: false,
    last_x: 0.0,
    last_y: 0.0,
    synced_x: init_x,
    synced_y: init_y,
    physics: ScrollPhysicsRuntime::new(spec.physics),
    virtual_layout: None,
    virtual_segment_hosts: [],
    virtual_is_column: true,
    virtual_windows_columns: false,
    virtual_valid: false,
    anchor_item: -1,
    anchor_host_id: -1,
    anchor_item_id: 0UL,
    anchor_start: 0.0,
    anchor_count: 0,
    pooled_rows: Map([]),
  }
}

///|
fn ScrollBarState::new(spec : ScrollBarSpec) -> ScrollBarState {
  { spec, dragging_thumb: false, last_x: 0.0, last_y: 0.0, }
}

///|
fn build_scroll_states(board : Board) -> Array[ScrollState] {
  board.scrolls.map(spec => ScrollState::new(spec, board.frame))
}

///|
fn build_scroll_bar_states(board : Board) -> Array[ScrollBarState] {
  board.scroll_bars.map(spec => ScrollBarState::new(spec))
}

///|
fn ScrollState::clear_gesture(
  self : ScrollState,
  f : Frame,
  now : Double,
) -> Unit {
  self.scrolling = false
  self.idle_seconds = 0.0
  self.dragging = false
  self.scrollbar_dragging = false
  self.drag_started = false
  self.physics.reset(now)
  self.sync_to_pose(f)
}

///|
fn ScrollBarState::clear_gesture(self : ScrollBarState) -> Unit {
  self.dragging_thumb = false
}

///|
fn ScrollState::direction(self : ScrollState, f : Frame) -> Int32 {
  f.num(self.spec.id, 722, self.spec.direction.to_double()).to_int()
}

///|
fn ScrollState::constrains_x(self : ScrollState, f : Frame) -> Bool {
  let d = self.direction(f)
  d == 0 || d == 2
}

///|
fn ScrollState::constrains_y(self : ScrollState, f : Frame) -> Bool {
  let d = self.direction(f)
  d == 1 || d == 2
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
  let m = f.num(self.spec.id, 1029, 1.0)
  if m.is_finite() {
    m
  } else {
    1.0
  }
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
  let limit = MAX_VIRTUAL_BUFFER.reinterpret_as_uint()
  if raw > limit {
    MAX_VIRTUAL_BUFFER
  } else {
    raw.reinterpret_as_int()
  }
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
  self.dragging ||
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
fn ScrollState::sync_metrics_to_pose(
  self : ScrollState,
  f : Frame,
  sol : LayoutSolution,
) -> Unit {
  self.sync_to_pose(f)
  let (max_x, max_y) = self.max_offsets(f, sol)
  let pct_x = if max_x.is_finite() && max_x != 0.0 {
    self.offset_x / max_x
  } else {
    0.0
  }
  let pct_y = if max_y.is_finite() && max_y != 0.0 {
    self.offset_y / max_y
  } else {
    0.0
  }
  f.pose[(self.spec.id, 761)] = @rive.Float32(
    if pct_x.is_finite() {
      pct_x
    } else {
      0.0
    },
  )
  f.pose[(self.spec.id, 762)] = @rive.Float32(
    if pct_y.is_finite() {
      pct_y
    } else {
      0.0
    },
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
fn ScrollBarState::direction(self : ScrollBarState, f : Frame) -> Int32 {
  f.num(self.spec.id, 722, self.spec.direction.to_double()).to_int()
}

///|
fn ScrollBarState::constrains_x(self : ScrollBarState, f : Frame) -> Bool {
  let d = self.direction(f)
  d == 0 || d == 2
}

///|
fn ScrollBarState::constrains_y(self : ScrollBarState, f : Frame) -> Bool {
  let d = self.direction(f)
  d == 1 || d == 2
}

///|
fn ScrollBarState::auto_size(self : ScrollBarState, f : Frame) -> Bool {
  f.num(self.spec.id, 734, 1.0) != 0.0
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
/// Collect valid ScrollConstraint (521) entries on a board, sorted outermost
/// first so nested scrolls compose cleanly. Invalid setups or non-virtualized
/// infinite views retain "ScrollConstraint" warnings.
fn extract_scroll(
  objects : Array[@rive.RivObject],
  _children : Array[Array[Int32]],
  physics : Array[ScrollPhysicsSpec],
  warnings : Set[String],
) -> Array[ScrollSpec] {
  let specs : Array[ScrollSpec] = []
  for id in 1..<objects.length() {
    if objects[id].kind != 521 {
      continue
    }
    let content = int_field(objects[id], 5, 0)
    let content_ok = content > 0 &&
      content < objects.length() &&
      objects[content].kind == 409
    let viewport = if content_ok {
      int_field(objects[content], 5, 0)
    } else {
      -1
    }
    let viewport_ok = viewport >= 0 &&
      viewport < objects.length() &&
      (objects[viewport].kind == 409 || objects[viewport].kind == 1)
    let dir = int_field(objects[id], 722, 1)
    let dir_ok = dir >= 0 && dir <= 2
    let virtualize = number(objects[id].props.get(850), 0.0) != 0.0
    let infinite = number(objects[id].props.get(851), 0.0) != 0.0
    if !content_ok || !viewport_ok || !dir_ok || (infinite && !virtualize) {
      warnings.insert("ScrollConstraint")
      continue
    }
    // Why: ScrollConstraint::import only clones a Backboard physics record
    // addressed by physicsId (726); physicsTypeValue (727) alone does not
    // instantiate a physics object when physicsId is unset (-1 / 0xFFFFFFFF).
    let phys_kind : ScrollPhysicsKind = match objects[id].props.get(726) {
      None | Some(@rive.Uint(0xFFFF_FFFFU)) => PhysicsNone
      Some(@rive.Uint(v)) if v <= 2147483647U => {
        let pid = v.reinterpret_as_int()
        match physics.get(pid) {
          Some(p) =>
            if p.kind == 524 {
              PhysicsClamped
            } else if p.kind == 525 {
              PhysicsElastic(p.friction, p.speed_multiplier, p.elastic_factor)
            } else {
              warnings.insert("ScrollPhysics")
              PhysicsNone
            }
          None => {
            warnings.insert("ScrollPhysics")
            PhysicsNone
          }
        }
      }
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
    if objects[id].kind != 522 {
      continue
    }
    let thumb = int_field(objects[id], 5, 0)
    let thumb_ok = thumb > 0 &&
      thumb < objects.length() &&
      objects[thumb].kind == 409
    let track = if thumb_ok { int_field(objects[thumb], 5, 0) } else { -1 }
    let track_ok = track >= 0 &&
      track < objects.length() &&
      (objects[track].kind == 409 || objects[track].kind == 1)
    let dir = int_field(objects[id], 722, 1)
    let dir_ok = dir >= 0 && dir <= 2
    let target_id = int_field(objects[id], 725, -1)
    match by_id.get(target_id) {
      Some(scroll_index) if thumb_ok && track_ok && dir_ok =>
        bars.push({ id, thumb, track, scroll_index, direction: dir, })
      _ => warnings.insert("ScrollBarConstraint")
    }
  }
  bars
}
