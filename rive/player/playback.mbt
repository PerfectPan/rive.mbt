///|
/// A snapshot of one player. Render `draws` in order. Layer indices align
/// `clips`, `frames` and `rates`, with `-1` for no active clip.
#derive(ToJson)
pub struct Picture {
  draws : Array[Draw]
  bones : Array[Bone]
  layouts : Array[LayoutBox]
  /// Clip index per state-machine layer, or a single index for timeline playback.
  clips : Array[Int32]
  frames : Array[Double]
  /// Combined timeline and state speed for each layer, including its sign.
  rates : Array[Double]
  inputs : Array[Double]
  contributions : Array[Contribution]
}

///|
/// Playback state for one selected artboard. Create separate players from a movie
/// for independent inputs, clocks, poses and event queues.
pub struct Player {
  priv boards : Array[Board]
  priv board : Board
  priv board_index : Int32
  priv frame : Frame
  priv machine : Machine?
  priv cursors : Array[Cursor]
  priv values : Array[Double]
  priv clip : Int32
  priv mut clock : Double
  priv clip_clock : ClipClock
  priv mut scrubbing : Bool
  priv active_clips : Array[Int32]
  priv active_frames : Array[Double]
  priv contributions : Array[Contribution]
  priv nested : Array[NestedInstance]
  priv nested_by_id : Map[Int32, Int32]
  priv lists : Array[ComponentListState]
  priv lists_by_id : Map[Int32, Int32]
  priv has_swaps : Bool
  priv held_vms : Map[Int32, HeldVms]
  priv nested_budget : Ref[Int32]
  priv next_scope : Ref[Int32]
  priv next_row_key : Ref[Int32]
  priv events : EventQueue
  priv focus : FocusManager
  priv gamepads : GamepadState
  priv pointer_state : PointerState
  priv scrolls : Array[ScrollState]
  priv scroll_bars : Array[ScrollBarState]
  priv text_inputs : Map[Int32, TextInputState]
  priv text_styles : TextStyles
  /// Whether the board, a nested artboard or a list row may own text styles.
  priv uses_text_styles : Bool
  priv mut scroll_clock : Double
  priv joystick_overrides : Map[Int32, (Double, Double)]
  priv mut vm_store : VmStore
  priv mut vm_root : Int32
  priv mut vm_globals : Array[Int32]
  priv applied_once : Set[Int32]
  priv bind_sync : Map[Int32, BindSync]
  priv vm_listener_consumed : Ref[UInt64]
  priv held_events : HeldEvents
  priv layout_anim : LayoutAnimState
  priv mut in_tick : Bool
}

///|
/// Create a single-timeline player. Pass a machine instead to play its layers.
/// A static artboard can be played without specifying either parameter.
pub fn Movie::play(
  self : Movie,
  board~ : Int32 = 0,
  clip? : Int32,
  machine? : Int32,
) -> Player raise {
  guard self.boards.get(board) is Some(b) else { fail("unknown artboard") }
  let active = match machine {
    Some(i) => {
      guard clip is None else {
        fail("select either an animation or a state machine")
      }
      guard b.machines.get(i) is Some(m) else { fail("unknown state machine") }
      guard m.unsupported == "" else {
        fail("unsupported state machine: " + m.unsupported)
      }
      Some(m)
    }
    None => None
  }
  let selected = match clip {
    Some(index) => {
      guard index >= 0 && index < b.clips.length() else {
        fail("unknown timeline")
      }
      index
    }
    None => if b.clips.is_empty() || active is Some(_) { -1 } else { 0 }
  }
  self.start_player(b, board, selected, active)
}

///|
/// Keep the root artboard in its authored pose, even when it has timelines.
/// Nested content and data bindings can still respond to playback steps.
pub fn Movie::play_static(self : Movie, board~ : Int32 = 0) -> Player raise {
  guard self.boards.get(board) is Some(b) else { fail("unknown artboard") }
  self.start_player(b, board, -1, None)
}

///|
fn Movie::start_player(
  self : Movie,
  b : Board,
  board : Int32,
  selected : Int32,
  active : Machine?,
) -> Player raise {
  let values = match active {
    Some(m) => m.inputs.map(input => input.initial)
    None => []
  }
  let focus = FocusManager::new()
  let cursors = match active {
    Some(m) => {
      // Every layer of the state machine instance shares the interpolators of
      // its bindables.
      let eases : Map[(Int32, Int32, Int32, Int32), EaseSite] = Map([])
      m.layers.map(layer => Cursor::new(layer, focus~, scope=0, eases~))
    }
    None => []
  }
  let frame = b.frame.instantiate()
  let budget : Ref[Int32] = Ref(0)
  let next_scope : Ref[Int32] = Ref(1)
  let (nested, nested_by_id) = build_nested_instances(
    self.boards,
    b,
    0,
    budget,
    focus,
    next_scope,
    ancestors=[board],
  )
  let (lists, lists_by_id) = build_component_list_states(b)
  let vm_store = VmStore::new(
    self.vm_catalog,
    global_vm_ids=b.global_vm_ids,
    manifest=b.manifest,
    assets=b.media.assets,
  )
  let vm_root = if b.view_model_id >= 0 {
    vm_store.instantiate_default(b.view_model_id)
  } else {
    -1
  }
  let vm_globals = vm_store.instantiate_globals(
    skip_vm_id=if vm_root >= 0 { b.view_model_id } else { -1 },
  )
  let text_styles = TextStyles::new(self.boards, ancestors=[board], board=b)
  let has_swaps = self.boards.any(fn(artboard) { !artboard.swaps.is_empty() })
  // Why: a newly bound artboard or list row can introduce the first style.
  let uses_text_styles = has_swaps ||
    !text_styles.boards.is_empty() ||
    tree_uses_text_styles(nested, lists) ||
    !lists.is_empty()
  let player : Player = {
    boards: self.boards,
    board: b,
    board_index: board,
    frame,
    machine: active,
    cursors,
    values,
    clip: selected,
    clock: 0.0,
    clip_clock: ClipClock::new(),
    scrubbing: false,
    active_clips: [],
    active_frames: [],
    contributions: [],
    nested,
    nested_by_id,
    lists,
    lists_by_id,
    has_swaps,
    held_vms: Map([]),
    nested_budget: budget,
    next_scope,
    next_row_key: Ref(1),
    events: EventQueue::new(focus~),
    focus,
    gamepads: GamepadState::new(),
    pointer_state: PointerState::new(),
    scrolls: build_scroll_states(b),
    scroll_bars: build_scroll_bar_states(b),
    text_inputs: build_text_input_states(frame),
    text_styles,
    uses_text_styles,
    scroll_clock: 0.0,
    joystick_overrides: Map([]),
    vm_store,
    vm_root,
    vm_globals,
    applied_once: Set([]),
    bind_sync: Map([]),
    vm_listener_consumed: Ref(0UL),
    held_events: HeldEvents::new(),
    layout_anim: LayoutAnimState::new(),
    in_tick: false,
  }
  ignore(player.sync_lists())
  player.rebuild_focus_tree()
  player.sync_focus_state()
  player.tick(0.0)
  player
}

///|
fn Player::sync_lists(self : Player) -> Bool {
  let swapped = self.sync_swaps()
  sync_nested_local_vms_tree(self.frame, self.nested, self.lists, self.vm_store)
  let ancestors : Array[(Int32, (Int32, Int32)?)] = []
  let reclaim_vm : Ref[Bool] = Ref(false)
  let ctx = self.vm_context()
  let lists_changed = sync_component_lists_tree(
    self.boards,
    self.frame,
    self.scrolls,
    self.nested,
    self.lists,
    "",
    self.vm_store,
    ctx,
    0,
    self.nested_budget,
    self.focus,
    self.events,
    self.next_scope,
    self.next_row_key,
    ancestors,
    reclaim_vm,
  )
  let virt_changed = if has_any_virtual_scrolls(
      self.frame,
      self.scrolls,
      self.nested,
      self.lists,
    ) {
    sync_virtual_scrolls_artboard(
      self.boards,
      self.frame,
      self.board.media,
      self.scrolls,
      self.scroll_bars,
      self.nested,
      self.nested_by_id,
      self.lists,
      self.lists_by_id,
      "",
      self.vm_store,
      ctx,
      0,
      self.nested_budget,
      self.focus,
      self.events,
      self.next_scope,
      self.next_row_key,
      ancestors,
      reclaim_vm,
    )
  } else {
    false
  }
  if reclaim_vm.val {
    self.vm_store.reclaim_unreachable(self.vm_gc_roots())
  }
  let changed = swapped || lists_changed || virt_changed
  if changed {
    self.rebuild_focus_tree()
  }
  changed
}

///|
fn Player::flush_nested_vm_writebacks(
  self : Player,
  ctx : Array[Int32],
) -> Bool {
  if !self.board.has_nested_vm_writeback ||
    (self.nested.is_empty() && self.lists.is_empty()) {
    return false
  }
  flush_nested_local_vm_writebacks_tree(
    self.frame,
    self.nested,
    self.lists,
    self.vm_store,
    ctx,
  )
}

///|
fn Player::apply_nested_vm_writebacks(
  self : Player,
  ctx : Array[Int32],
) -> Unit {
  if self.flush_nested_vm_writebacks(ctx) {
    apply_board_bindings(
      self.board,
      self.frame,
      self.vm_store,
      ctx,
      self.applied_once,
      self.bind_sync,
    )
  }
}

///|
/// Why: a layer may read a value written by another layer in this step.
/// Check transitions again without advancing the animation a second time.
fn Player::write_back_animated(self : Player, ctx : Array[Int32]) -> Bool {
  guard self.board.binds_to_source else { return false }
  let before = self.vm_store.seq
  apply_board_bindings(
    self.board,
    self.frame,
    self.vm_store,
    ctx,
    self.applied_once,
    self.bind_sync,
    defer_triggers=true,
  )
  self.vm_store.seq != before
}

///|
fn Player::vm_context(self : Player) -> Array[Int32] {
  let ctx : Array[Int32] = []
  if self.vm_root >= 0 {
    ctx.push(self.vm_root)
  }
  for gid in self.vm_globals {
    if gid >= 0 {
      ctx.push(gid)
    }
  }
  ctx
}

///|
fn Player::active_layout_anim(self : Player) -> LayoutAnimState? {
  if self.board.has_layout_anim {
    Some(self.layout_anim)
  } else {
    None
  }
}

///|
fn Player::sync_layout_animations(
  self : Player,
  animate~ : Bool = true,
) -> Unit {
  if !self.board.has_layout_anim {
    return
  }
  sync_layout_animations_artboard(
    self.board,
    self.frame,
    self.nested,
    self.nested_by_id,
    self.scrolls,
    self.scroll_bars,
    self.lists,
    self.lists_by_id,
    self.layout_anim,
    true,
    None,
    true,
    animate,
  )
}

///|
fn Player::clear_triggers(self : Player) -> Unit {
  if self.machine is Some(m) {
    for i, input in m.inputs {
      if input.kind == "trigger" {
        self.values[i] = 0.0
      }
    }
  }
}

///|
fn Player::tick(self : Player, dt : Double, new_frame~ : Bool = false) -> Unit {
  if self.in_tick {
    return
  }
  self.in_tick = true
  self.evaluate(Some(dt), new_frame~)
  self.clear_triggers()
  self.in_tick = false
}

///|
/// Advance a relative time interval in seconds. Conditions run at tick boundaries.
/// Clears events reported during the previous advance before evaluating this step.
pub fn Player::advance(self : Player, dt : Double) -> Unit raise {
  guard dt.is_finite() && dt >= 0.0 && dt <= 86400.0 else {
    fail("invalid time step")
  }
  if self.in_tick {
    return
  }
  self.events.clear()
  if dt > 0 {
    self.scrubbing = false
  }
  self.tick(dt, new_frame=true)
}

///|
/// Scrub the selected timeline or the current states at a time in seconds.
/// This preserves the inputs and does not replay earlier external events.
pub fn Player::seek(self : Player, seconds : Double) -> Unit raise {
  guard seconds.is_finite() && seconds >= 0.0 && seconds <= 86400.0 else {
    fail("invalid seek")
  }
  self.scrubbing = true
  self.clock = seconds
  self.events.clear()
  if self.board.clips.get(self.clip) is Some(c) {
    self.clip_clock.seek(c, seconds, 1.0)
  } else {
    self.clip_clock.reset()
  }
  for i, c in self.cursors {
    c.elapsed = seconds
    c.elapsed32 = Float::from_double(seconds)
    c.previous = -1
    c.mix = 1.0
    c.transition_completed = true
    c.mix_from = 1.0
    c.transition_reset.clear()
    if self.machine is Some(m) {
      let state = m.layers[i].states[c.selected]
      c.seek_travel(seconds, state, self.board.clips)
      if self.board.clips.get(state.clip) is Some(clip) {
        c.clip_clock.seek(clip, seconds, state.speed)
      } else {
        c.clip_clock.reset()
      }
    }
  }
  clear_pose_for_seek(
    self.board,
    self.frame,
    self.nested,
    self.applied_once,
    self.bind_sync,
  )
  for _, st in self.text_inputs {
    st.dragging = false
  }
  restore_text_inputs_pose(self.frame, self.text_inputs)
  self.focus.pending_reveals.clear()
  self.focus.reveal_target = None
  self.focus.reveal_frames = 0
  restore_joystick_overrides(self.frame, self.joystick_overrides)
  for s in self.scrolls {
    s.clear_gesture(self.frame, self.scroll_clock)
  }
  for bar in self.scroll_bars {
    bar.clear_gesture()
  }
  if self.board.has_layout_anim {
    reset_layout_animations_tree(self.nested, self.lists, self.layout_anim)
  }
  self.evaluate(None)
  let settle = self.machine is Some(_)
  let collapsed = self.frame.compute_collapsed()
  let ctx = self.vm_context()
  for inst in self.nested {
    inst.seek(self.frame, seconds, settle, collapsed, self.vm_store, ctx)
  }
  seek_component_lists(
    self.frame,
    self.lists,
    seconds,
    settle,
    collapsed,
    self.vm_store,
    ctx,
  )
  // Why: the first seek may resolve a binding inside a nested board.
  // Newly mounted children need the same absolute time as their parent.
  if self.has_swaps && self.sync_lists() {
    for inst in self.nested {
      inst.seek(self.frame, seconds, settle, collapsed, self.vm_store, ctx)
    }
    seek_component_lists(
      self.frame,
      self.lists,
      seconds,
      settle,
      collapsed,
      self.vm_store,
      ctx,
    )
  }
  self.apply_nested_vm_writebacks(ctx)
  self.sync_layout_animations(animate=false)
  self.sync_focus_state()
}

///|
/// Booleans use 0 and 1. Triggers are pulses consumed after all layers have seen them.
pub fn Player::input(
  self : Player,
  index : Int32,
  value : Double,
) -> Unit raise {
  guard self.machine is Some(m) && m.inputs.get(index) is Some(item) else {
    fail("unknown input")
  }
  guard value.is_finite() else { fail("invalid input value") }
  if item.kind != "number" && value != 0.0 && value != 1.0 {
    fail("input must be zero or one")
  }
  self.values[index] = value
  self.tick(0)
}

///|
/// Read the ordered queue of events reported since the last clear/advance
/// without consuming it. Repeated calls never re-trigger events.
pub fn Player::events(self : Player) -> Array[ReportedEvent] {
  self.events.items.copy()
}

///|
/// Consume and return the ordered queue of reported events.
pub fn Player::take_events(self : Player) -> Array[ReportedEvent] {
  let out = self.events.items.copy()
  self.events.clear()
  out
}

///|
/// Position in the clip for a clock at `seconds`. A state machine passes the
/// same clock again in `reference`, accumulated the way the reference runtime's
/// animation instance accumulates it, in single precision.
fn frame_time(
  seconds : Double,
  clip : @rive.Clip,
  scrubbing : Bool,
  multiplier : Double,
  reference~ : Float? = None,
  quantize~ : Bool = true,
) -> Double {
  let start = clip.start_frame.to_double()
  let end = clip.end_frame.to_double()
  let span = end - start
  if span <= 0 {
    return start
  }
  let rate = clip.speed * multiplier
  let mut pos = seconds * clip.fps.to_double() * rate.abs()
  // Why: a state clock adds its steps in double, which after steps of equal
  // length can leave a whole frame a few ULPs short of it or past it. Either
  // is too close to say whether a key on that frame was reached, so this
  // follows the reference's single precision sum of the same steps, which lands
  // on one side of it. Elsewhere the double position is the closer one.
  if reference is Some(clock) &&
    !scrubbing &&
    rate.abs() == 1.0 &&
    (pos - pos.round()).abs() < 1.0e-6 {
    let whole = pos.round()
    if clock * Float::from_double(clip.fps.to_double()) >=
      Float::from_double(whole) {
      pos = whole
    } else {
      // No keyframe lies this close to a whole frame, so it samples as the
      // frame before.
      pos = whole - 1.0e-6
    }
  }
  let turns = (pos / span).floor()
  let t = pos - turns * span
  let f = if scrubbing && (pos - span).abs() < 0.0000001 {
    span
  } else {
    match clip.loop_mode {
      1 => t
      2 => if turns % 2.0 >= 1.0 { span - t } else { t }
      _ => pos.min(span)
    }
  }
  let result = if rate < 0.0 { end - f } else { start + f }
  // Converting an exact frame to seconds and back can land one ULP below
  // the intended integer. Never round ordinary playback across a keyframe.
  if scrubbing && (result - result.round()).abs() < 1.0e-7 {
    result.round()
  } else if quantize && clip.quantize {
    result.floor()
  } else {
    result
  }
}

///|
fn crossfade(
  left : @rive.RivValue,
  right : @rive.RivValue,
  mix : Double,
) -> @rive.RivValue {
  match (left, right) {
    (@rive.Float32(a), @rive.Float32(b)) => @rive.Float32(a + (b - a) * mix)
    (@rive.Color(a), @rive.Color(b)) => {
      let mut color = 0U
      for offset in [0, 8, 16, 24] {
        let x = ((a >> offset) & 255U).to_double()
        let y = ((b >> offset) & 255U).to_double()
        let v = (x + (y - x) * mix).clamp(min=0.0, max=255.0)
        color = color | (v.round().to_uint() << offset)
      }
      @rive.Color(color)
    }
    _ => if mix < 0.5 { left } else { right }
  }
}

///|
fn Frame::apply_clip(
  f : Frame,
  c : @rive.Clip,
  at : Double,
  weight : Double,
  position? : ClipPosition,
  key_binds? : ClipKeyBinds,
  store? : VmStore,
  vm_context~ : Array[Int32] = [],
  eases~ : KeyEases? = None,
  remap? : NestedRemapState,
) -> Unit {
  if weight == 0.0 {
    return
  }
  for i, track in c.tracks {
    if sample_track_bound(
        track,
        i,
        at,
        key_binds,
        store,
        vm_context,
        eases~,
        position?,
      )
      is Some(value) {
      let k = (track.target, track.property)
      f.pose[k] = if weight != 1.0 &&
        !((track.property == 7 || track.property == 8) &&
        f.layout_overrides_keyed_interp(track.target)) {
        let before = f.value(track.target, track.property)
        match remap {
          Some(state) => state.mix_value(track.property, before, value, weight)
          None => crossfade(before, value, weight)
        }
      } else {
        value
      }
    }
  }
}

///|
/// Blend sources are applied successively to the live pose. A second read
/// of picture() must not accumulate the same contributions twice.
fn Player::evaluate(
  self : Player,
  tick : Double?,
  new_frame~ : Bool = false,
) -> Unit {
  let listener_start = self.vm_store.seq
  self.vm_store.ease_clock.begin(tick, new_frame~)
  if new_frame &&
    tick is Some(dt) &&
    self.board.has_layout_anim &&
    self.layout_anim.initialized {
    advance_layout_animations_artboard(
      self.frame,
      self.nested,
      self.lists,
      self.layout_anim,
      dt,
    )
  }
  self.active_clips.clear()
  self.active_frames.clear()
  self.contributions.clear()
  let ctx = self.vm_context()
  if tick is Some(_) {
    ignore(self.flush_nested_vm_writebacks(ctx))
  }
  apply_board_bindings(
    self.board,
    self.frame,
    self.vm_store,
    ctx,
    self.applied_once,
    self.bind_sync,
  )
  sync_text_inputs(self.frame, self.text_inputs)
  ignore(self.sync_lists())
  stage_nested_remaps(self.nested, self.frame)
  let emit_queue : EventQueue? = if tick is Some(_) && !self.scrubbing {
    Some(self.events)
  } else {
    None
  }
  let local_pending : Array[EventRecord] = []
  let bubble_out : Array[EventRecord] = []
  let mut events_mutated = false
  self.events.focus.active_scope = 0
  if emit_queue is Some(_) {
    ignore(self.process_focus_reveals())
    if self.process_focus_events() {
      events_mutated = true
    }
  }
  if self.machine is Some(m) {
    if emit_queue is Some(q) {
      release_held_events(self.vm_store, self.held_events, local_pending)
      if check_vm_listeners(
          self.board,
          self.frame,
          m,
          self.values,
          self.nested,
          "",
          self.vm_store,
          ctx,
          self.vm_listener_consumed,
          q,
          local_pending,
          bubble_out,
        ) {
        events_mutated = true
      }
    }
    evaluate_machine_pose(
      self.board,
      self.frame,
      m,
      self.cursors,
      self.values,
      self.nested,
      "",
      self.scrubbing,
      tick,
      Some(self.active_clips),
      Some(self.active_frames),
      Some(self.contributions),
      self.vm_store,
      ctx,
      emit_queue,
      local_pending,
      bubble_out,
      held=self.held_events,
    )
    if emit_queue is Some(q) {
      if apply_local_events(
          self.board,
          self.frame,
          m,
          self.values,
          self.nested,
          "",
          self.vm_store,
          ctx,
          q,
          local_pending,
          bubble_out,
        ) {
        events_mutated = true
      }
    }
  } else if self.board.clips.get(self.clip) is Some(c) {
    if tick is Some(dt) {
      if dt > 0.0 && !self.scrubbing {
        advance_clip_clock_callbacks(
          self.clip_clock,
          self.board,
          self.frame,
          self.nested,
          "",
          self.clip,
          dt,
          1.0,
          Some(self.events),
          local_pending,
          bubble_out,
        )
      }
      self.clock += dt
    }
    let position = if self.scrubbing {
      None
    } else {
      self.clip_clock.position(c)
    }
    let precise = frame_time(self.clock, c, self.scrubbing, 1)
    let t = match position {
      Some(p) => p.frame(precise~)
      None => precise
    }
    self.frame.apply_clip(
      c,
      t,
      1,
      position?,
      key_binds?=self.board.clip_key_binds.get(self.clip),
      store=self.vm_store,
      vm_context=ctx,
      eases=Some(self.frame.key_eases(EASE_TIMELINE, self.clip)),
    )
    self.active_clips.push(self.clip)
    self.active_frames.push(t)
  }
  let seq_before_joysticks = self.vm_store.seq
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
    refresh_remaps=false,
  )
  stage_nested_remaps(self.nested, self.frame, ids=self.board.joystick_remaps)
  let axes_after_first = if self.board.joysticks.is_empty() {
    []
  } else {
    snapshot_joystick_axes(self.board, self.frame)
  }
  if tick is Some(dt) {
    if !self.scrubbing && dt > 0.0 && dt.is_finite() {
      advance_text_inputs_blink(self.text_inputs, dt)
    }
    if new_frame && dt > 0.0 && dt.is_finite() {
      self.scroll_clock += dt
    }
    advance_nested_scrolls(
      self.frame,
      self.board.media,
      self.nested,
      self.nested_by_id,
      self.scrolls,
      self.scroll_bars,
      dt,
      self.scroll_clock,
      new_frame,
      lists=self.lists,
      lists_by_id=self.lists_by_id,
      layout_anim=self.active_layout_anim(),
    )
    ignore(self.sync_lists())
    let settle = self.machine is Some(_)
    let collapsed = self.frame.compute_collapsed()
    let seq_before_nested = self.vm_store.seq
    for inst in self.nested {
      if is_collapsed(collapsed, inst.spec.id) {
        continue
      }
      let child_bubble = inst.advance(
        self.frame,
        "",
        dt,
        settle,
        self.vm_store,
        ctx,
        emit_queue,
      )
      if !child_bubble.is_empty() {
        if self.machine is Some(m) && emit_queue is Some(q) {
          if notify_event_listeners(
              self.board,
              self.frame,
              m,
              self.values,
              self.nested,
              "",
              child_bubble,
              inst.spec.id,
              self.vm_store,
              ctx,
              q,
              local_pending,
              bubble_out,
            ) {
            events_mutated = true
            ignore(
              apply_local_events(
                self.board,
                self.frame,
                m,
                self.values,
                self.nested,
                "",
                self.vm_store,
                ctx,
                q,
                local_pending,
                bubble_out,
              ),
            )
          }
        }
      }
    }
    if advance_component_lists(
        self.board,
        self.frame,
        self.machine,
        self.values,
        self.nested,
        self.lists,
        "",
        dt,
        settle,
        collapsed,
        self.vm_store,
        ctx,
        emit_queue,
        local_pending,
        bubble_out,
      ) {
      events_mutated = true
    }
    self.apply_nested_vm_writebacks(ctx)
    ignore(self.sync_lists())
    // Sync focus flags, eligibility and bounds after root + nested advances,
    // then apply pending focus requests, resolve virtualized reveals, and
    // re-home any newly hidden target.
    self.sync_focus_state()
    let mut focus_changed = false
    if emit_queue is Some(_) {
      if self.focus.drain_pending(true) {
        focus_changed = true
      }
      if self.resolve_virtual_reveal(false) {
        focus_changed = true
      }
      if self.focus.drop_focus_if_target_hidden() {
        focus_changed = true
      }
      if self.process_focus_reveals() {
        focus_changed = true
      }
      if self.process_focus_events() {
        focus_changed = true
        events_mutated = true
      }
      if focus_changed {
        events_mutated = true
      }
    }
    // If a nested machine or focus listener mutated a shared ViewModel
    // property/trigger or focus state during advance, run one settle pass
    // across nested instances so siblings see the change in the same frame.
    if self.vm_store.seq != seq_before_nested || focus_changed {
      ignore(self.sync_lists())
      let nested_collapsed = self.frame.compute_collapsed()
      for inst in self.nested {
        ignore(inst.settle(self.frame, "", self.vm_store, ctx, emit_queue))
      }
      settle_component_lists(
        self.board,
        self.frame,
        self.machine,
        self.values,
        self.nested,
        self.lists,
        "",
        nested_collapsed,
        self.vm_store,
        ctx,
        emit_queue,
        local_pending,
        bubble_out,
      )
      self.apply_nested_vm_writebacks(ctx)
    }
    // If event, VM or focus listeners updated inputs/triggers/focus during this
    // tick, settle state machines with bounded passes so chained transitions
    // take effect.
    if self.machine is Some(m) && emit_queue is Some(q) {
      let mut pass = 0
      while pass < MAX_SETTLE_PASSES {
        let wrote_back = self.write_back_animated(ctx)
        let vm_fired = check_vm_listeners(
          self.board,
          self.frame,
          m,
          self.values,
          self.nested,
          "",
          self.vm_store,
          ctx,
          self.vm_listener_consumed,
          q,
          local_pending,
          bubble_out,
        )
        let can_step = (
            events_mutated || vm_fired || wrote_back || focus_changed
          ) &&
          machine_can_transition(
            self.board,
            self.frame,
            m,
            self.cursors,
            self.values,
            self.board.clips,
            self.vm_store,
            ctx,
          )
        let had_focus_work = focus_changed
        focus_changed = false
        if !can_step && !vm_fired && !had_focus_work {
          break
        }
        if can_step {
          self.active_clips.clear()
          self.active_frames.clear()
          self.contributions.clear()
          evaluate_machine_pose(
            self.board,
            self.frame,
            m,
            self.cursors,
            self.values,
            self.nested,
            "",
            false,
            Some(0.0),
            Some(self.active_clips),
            Some(self.active_frames),
            Some(self.contributions),
            self.vm_store,
            ctx,
            Some(q),
            local_pending,
            bubble_out,
            held=self.held_events,
          )
        }
        ignore(
          apply_local_events(
            self.board,
            self.frame,
            m,
            self.values,
            self.nested,
            "",
            self.vm_store,
            ctx,
            q,
            local_pending,
            bubble_out,
          ),
        )
        let settled_collapsed = self.frame.compute_collapsed()
        ignore(self.sync_lists())
        for inst in self.nested {
          if is_collapsed(settled_collapsed, inst.spec.id) {
            continue
          }
          let settled_bubble = inst.settle(
            self.frame,
            "",
            self.vm_store,
            ctx,
            Some(q),
          )
          if !settled_bubble.is_empty() {
            if notify_event_listeners(
                self.board,
                self.frame,
                m,
                self.values,
                self.nested,
                "",
                settled_bubble,
                inst.spec.id,
                self.vm_store,
                ctx,
                q,
                local_pending,
                bubble_out,
              ) {
              ignore(
                apply_local_events(
                  self.board,
                  self.frame,
                  m,
                  self.values,
                  self.nested,
                  "",
                  self.vm_store,
                  ctx,
                  q,
                  local_pending,
                  bubble_out,
                ),
              )
            }
          }
        }
        settle_component_lists(
          self.board,
          self.frame,
          Some(m),
          self.values,
          self.nested,
          self.lists,
          "",
          settled_collapsed,
          self.vm_store,
          ctx,
          Some(q),
          local_pending,
          bubble_out,
        )
        self.apply_nested_vm_writebacks(ctx)
        self.sync_focus_state()
        if self.focus.drain_pending(true) {
          focus_changed = true
          events_mutated = true
        }
        if self.resolve_virtual_reveal(false) {
          focus_changed = true
          events_mutated = true
        }
        if self.focus.drop_focus_if_target_hidden() {
          focus_changed = true
          events_mutated = true
        }
        if self.process_focus_reveals() {
          focus_changed = true
        }
        if self.process_focus_events() {
          focus_changed = true
          events_mutated = true
        }
        self.clear_triggers()
        pass += 1
      }
    }
    if emit_queue is Some(_) {
      self.sync_focus_state()
      let final_pend = self.focus.drain_pending(false)
      let final_virt = self.resolve_virtual_reveal(new_frame)
      let final_drop = self.focus.drop_focus_if_target_hidden()
      let final_rev = self.process_focus_reveals()
      let final_ev = self.process_focus_events()
      if final_pend || final_virt || final_drop || final_rev || final_ev {
        let final_collapsed = self.frame.compute_collapsed()
        for inst in self.nested {
          ignore(inst.settle(self.frame, "", self.vm_store, ctx, emit_queue))
        }
        settle_component_lists(
          self.board,
          self.frame,
          self.machine,
          self.values,
          self.nested,
          self.lists,
          "",
          final_collapsed,
          self.vm_store,
          ctx,
          emit_queue,
          local_pending,
          bubble_out,
        )
        ignore(self.flush_nested_vm_writebacks(ctx))
      }
    }
  }
  apply_board_bindings(
    self.board,
    self.frame,
    self.vm_store,
    ctx,
    self.applied_once,
    self.bind_sync,
  )
  if !self.board.joysticks.is_empty() &&
    (
      events_mutated ||
      self.vm_store.seq != seq_before_joysticks ||
      !self.board.joysticks_before_update ||
      joystick_axes_changed(self.board, self.frame, axes_after_first)
    ) {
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
      refresh_remaps=false,
    )
    apply_board_bindings(
      self.board,
      self.frame,
      self.vm_store,
      ctx,
      self.applied_once,
      self.bind_sync,
    )
  }
  if tick is Some(_) && !self.board.joysticks.is_empty() {
    settle_joystick_remaps(
      self.frame,
      self.nested,
      self.board.joystick_remaps,
      self.vm_store,
      ctx,
      settle=self.machine is Some(_),
    )
  }
  sync_text_inputs(self.frame, self.text_inputs)
  ignore(self.sync_lists())
  // After the list sync so rows mounted in this tick resolve their styles too.
  if self.uses_text_styles {
    self.sync_text_styles(ctx, tick, emit_queue)
  }
  mark_virtual_rows_layout_ready(self.nested, self.lists)
  self.sync_layout_animations(
    animate=tick is Some(_) && self.layout_anim.initialized,
  )
  self.frame.update_text_paths(self.board.media)
  self.sync_focus_state()
  // Why: writes after a child already checked its listeners must survive
  // until the next evaluation. A seek does not deliver any notifications.
  if emit_queue is Some(_) {
    self.vm_store.listener_floor = listener_start
  }
  // An evaluation that does not go through this function only reads.
  self.vm_store.ease_clock.reading = true
}

///|
/// Keep the global text styles of every artboard instance current: which
/// artboard each handle draws, the bindings and machines of each style, and
/// the runs they resolve. `tick` is None when a seek rebuilds the pose, which
/// moves no style machine.
fn Player::sync_text_styles(
  self : Player,
  ctx : Array[Int32],
  tick : Double?,
  queue : EventQueue?,
) -> Unit {
  let mut dropped = self.text_styles.resolve(self.frame, self.vm_store)
  if resolve_text_styles_tree(self.nested, self.lists, self.vm_store) {
    dropped = true
  }
  // Why: reclaim before the next phase instances a style, so a handle that
  // just swapped can allocate even when the store was full.
  if dropped {
    self.vm_store.reclaim_unreachable(self.vm_gc_roots())
  }
  self.text_styles.evaluate(self.frame, ctx, self.vm_store, queue, tick, "")
  evaluate_text_styles_tree(
    self.nested,
    self.lists,
    ctx,
    self.vm_store,
    queue,
    tick,
    "",
  )
}

///|
/// Read the current state-machine inputs in declaration order, without
/// evaluating a frame or creating the display list.
pub fn Player::input_values(self : Player) -> Array[Double] {
  self.values.copy()
}

///|
/// Produce a renderer-independent vector display list without advancing time.
pub fn Player::picture(self : Player) -> Picture {
  let draws : Array[Draw] = []
  let bones : Array[Bone] = []
  let layouts : Array[LayoutBox] = []
  display_artboard(
    self.frame,
    self.nested,
    self.nested_by_id,
    identity(),
    1.0,
    [],
    true,
    None,
    draws,
    bones,
    media=self.board.media,
    order=self.board.order,
    scroll=self.scrolls,
    scroll_bars=self.scroll_bars,
    text_inputs=self.text_inputs,
    lists=self.lists,
    lists_by_id=self.lists_by_id,
    vm_store=self.vm_store,
    layouts_out=layouts,
    layout_anim=self.active_layout_anim(),
  )
  {
    draws,
    bones,
    layouts,
    clips: self.active_clips.copy(),
    frames: self.active_frames.copy(),
    rates: self.active_clips.mapi(fn(i, clip) {
      guard self.board.clips.get(clip) is Some(c) else { return 0.0 }
      if self.machine is Some(m) {
        c.speed * m.layers[i].states[self.cursors[i].selected].speed
      } else {
        c.speed
      }
    }),
    inputs: self.input_values(),
    contributions: self.contributions.copy(),
  }
}

///|
/// Apply all actions from a primary pointer hit together. The renderer
/// supplies a hit-tested component ID and Rive's pointer event code
/// (enter=0, exit=1, down=2, up=3, move=4, click=6).
pub fn Player::pointer(self : Player, target : Int32, event : Int32) -> Bool {
  if is_collapsed(self.frame.compute_collapsed(), target) ||
    self.frame.is_hidden_in_chain(target) {
    return false
  }
  guard self.machine is Some(m) else { return false }
  if self.in_tick {
    return false
  }
  let ctx = self.vm_context()
  self.events.focus.active_scope = 0
  let local_pending : Array[EventRecord] = []
  let bubble_out : Array[EventRecord] = []
  let fired = fire_pointer_listeners(
    self.board,
    self.frame,
    m,
    self.values,
    self.nested,
    "",
    target,
    event,
    0,
    self.vm_store,
    ctx,
    None,
    self.events,
    local_pending,
    bubble_out,
  )
  if fired {
    ignore(
      apply_local_events(
        self.board,
        self.frame,
        m,
        self.values,
        self.nested,
        "",
        self.vm_store,
        ctx,
        self.events,
        local_pending,
        bubble_out,
      ),
    )
    self.tick(0.0)
  }
  fired
}

///|
fn Player::dispatch_pointer_xy(
  self : Player,
  x : Double,
  y : Double,
  action_kind : Int32,
  button : Int32,
) -> Bool {
  if !x.is_finite() || !y.is_finite() || self.in_tick {
    return false
  }
  let ctx = self.vm_context()
  self.events.focus.active_scope = 0
  let prev_focus = self.focus.primary
  if action_kind == 2 && button == 0 {
    self.focus.focus_reaffirmed = false
  }
  let hit_text_input_node : Ref[Int32] = Ref(-1)
  let (_, fired, _, _) = dispatch_pointer_artboard(
    self.board,
    self.frame,
    self.machine,
    self.values,
    self.pointer_state,
    self.nested,
    self.nested_by_id,
    identity(),
    [],
    true,
    None,
    "",
    pt(x, y),
    action_kind,
    button,
    self.vm_store,
    ctx,
    self.events,
    scrolls=self.scrolls,
    scroll_bars=self.scroll_bars,
    scroll_clock=self.scroll_clock,
    text_inputs=self.text_inputs,
    hit_text_input_node~,
    lists=self.lists,
    lists_by_id=self.lists_by_id,
    layout_anim=self.active_layout_anim(),
    text_styles=Some(self.text_styles),
  )
  let hit_ti = hit_text_input_node.val >= 0
  if action_kind == 2 &&
    button == 0 &&
    prev_focus >= 0 &&
    self.focus.primary == prev_focus &&
    self.focus.pending.is_empty() &&
    !self.focus.focus_reaffirmed &&
    hit_text_input_node.val != prev_focus &&
    self.is_focus_node_text_input(prev_focus) {
    self.focus.clear_focus()
  }
  if fired ||
    hit_ti ||
    !self.focus.pending.is_empty() ||
    !self.focus.pending_reveals.is_empty() ||
    !self.focus.queued_events.is_empty() {
    self.tick(0.0)
  } else if !self.focus.nodes.is_empty() &&
    has_any_scrolls(self.scrolls, self.nested, lists=self.lists) {
    self.sync_focus_state()
  }
  fired || hit_ti
}

///|
/// Dispatch a pointer-down event in root artboard coordinates.
/// `button`: 0 = primary, 1 = secondary, 2 = middle.
pub fn Player::pointer_down(
  self : Player,
  x : Double,
  y : Double,
  button~ : Int32 = 0,
) -> Bool {
  self.dispatch_pointer_xy(x, y, 2, button)
}

///|
/// Dispatch a pointer-up (and matching click) event in root artboard coordinates.
pub fn Player::pointer_up(
  self : Player,
  x : Double,
  y : Double,
  button~ : Int32 = 0,
) -> Bool {
  self.dispatch_pointer_xy(x, y, 3, button)
}

///|
/// Dispatch a pointer-move (updating enter/exit hover transitions) in root artboard coordinates.
pub fn Player::pointer_move(self : Player, x : Double, y : Double) -> Bool {
  self.dispatch_pointer_xy(x, y, 4, 0)
}

///|
/// Dispatch a pointer-exit event leaving the artboard surface.
pub fn Player::pointer_exit(self : Player, x : Double, y : Double) -> Bool {
  self.dispatch_pointer_xy(x, y, 1, 0)
}

///|
/// Dispatch a scroll wheel delta in root artboard coordinates. `dx` and `dy`
/// specify content displacement (negative moves content left/up to reveal
/// trailing content). Returns true if a scroll view handled the event.
pub fn Player::scroll(
  self : Player,
  x : Double,
  y : Double,
  dx : Double,
  dy : Double,
) -> Bool {
  if !x.is_finite() ||
    !y.is_finite() ||
    !dx.is_finite() ||
    !dy.is_finite() ||
    (dx == 0.0 && dy == 0.0) ||
    self.in_tick {
    return false
  }
  let handled = dispatch_scroll_artboard(
    self.board,
    self.frame,
    self.scrolls,
    self.scroll_bars,
    self.nested,
    self.nested_by_id,
    identity(),
    [],
    true,
    None,
    pt(x, y),
    pt(dx, dy),
    self.scroll_clock,
    lists=self.lists,
    lists_by_id=self.lists_by_id,
    layout_anim=self.active_layout_anim(),
  )
  if handled {
    let seq_before = self.vm_store.seq
    ignore(self.sync_lists())
    self.sync_focus_state()
    if self.vm_store.seq != seq_before ||
      !self.focus.pending.is_empty() ||
      !self.focus.pending_reveals.is_empty() ||
      !self.focus.queued_events.is_empty() {
      self.tick(0.0)
    }
  }
  handled
}

///|
/// Read the current value of an input on a nested artboard addressed by a
/// slash-separated component name path (e.g. `"CircleOuter/CircleInner"`).
pub fn Player::nested_input(
  self : Player,
  path : String,
  name : String,
) -> Double? {
  guard resolve_nested_path(self.frame, self.nested, path) is Some((_, inst)) else {
    return None
  }
  for anim in inst.animations {
    if anim.runtime is Machine(sm) {
      for i, info in sm.machine.inputs {
        if info.name == name {
          return Some(sm.values[i])
        }
      }
    }
  }
  None
}

///|
/// Set a boolean (0/1) or numeric input on a nested artboard addressed by path.
pub fn Player::set_nested_input(
  self : Player,
  path : String,
  name : String,
  value : Double,
) -> Unit raise {
  guard value.is_finite() else { fail("invalid input value") }
  guard resolve_nested_path(self.frame, self.nested, path)
    is Some((parent_frame, inst)) else {
    fail("unknown nested artboard path")
  }
  for anim in inst.animations {
    if anim.runtime is Machine(sm) {
      for i, info in sm.machine.inputs {
        if info.name == name {
          if info.kind != "number" && value != 0.0 && value != 1.0 {
            fail("input must be zero or one")
          }
          sm.values[i] = value
          for inp in anim.spec.inputs {
            if inp.input_id == i {
              if inp.kind == 123 {
                parent_frame.pose[(inp.id, 238)] = @rive.Flag(value != 0.0)
              } else if inp.kind == 124 {
                parent_frame.pose[(inp.id, 239)] = @rive.Float32(value)
              }
            }
          }
          return
        }
      }
    }
  }
  fail("unknown nested input")
}

///|
/// Fire a trigger input on a nested artboard addressed by path.
pub fn Player::fire_nested_trigger(
  self : Player,
  path : String,
  name : String,
) -> Unit raise {
  guard resolve_nested_path(self.frame, self.nested, path) is Some((_, inst)) else {
    fail("unknown nested artboard path")
  }
  for anim in inst.animations {
    if anim.runtime is Machine(sm) {
      for i, info in sm.machine.inputs {
        if info.name == name && info.kind == "trigger" {
          sm.values[i] = 1.0
          return
        }
      }
    }
  }
  fail("unknown nested trigger")
}

///|
/// Increment a named component trigger on the root or a slash-separated
/// nested path. Each layer observes the pulse on the next advance, including
/// a zero-second step. A missing path or trigger raises before any change.
pub fn Player::fire_component_trigger(
  self : Player,
  name : String,
  path~ : String = "",
) -> Unit raise {
  let frame = if path == "" {
    Some(self.frame)
  } else {
    resolve_nested_path(self.frame, self.nested, path).map(found => {
      found.1.frame
    })
  }
  guard frame is Some(f) else { fail("unknown nested artboard path") }
  guard f.find_component_trigger(name) is Some(id) else {
    fail(
      if name != "" && f.objects.exists(obj => text(obj, 4) == name) {
        "not a component trigger: " + name
      } else {
        "unknown component trigger: " + name
      },
    )
  }
  f.fire_component_trigger(id)
}

///|
/// Enumerate ViewModel properties on the root instance or a nested VM path.
/// Read-only: never triggers events or mutates playback state.
pub fn Player::vm_properties(
  self : Player,
  path~ : String = "",
) -> Array[VmPropertyEntry] {
  self.vm_store.list_properties(self.vm_root, path)
}

///|
/// Read a ViewModel property by name or slash-separated path (e.g. `"child1/label"`).
/// Read-only: never triggers events or mutates playback state.
pub fn Player::vm_get(self : Player, path : String) -> VmValue? {
  self.vm_store.get_value(self.vm_root, path)
}

///|
/// Write a finite number at a slash-separated property path. Call `advance(0.0)`
/// to apply pending bindings without advancing time.
pub fn Player::vm_set_number(
  self : Player,
  path : String,
  value : Double,
) -> Unit raise {
  self.vm_store.set_number(self.vm_root, path, value)
}

///|
/// Update a string binding at the given path. A direct text-run override still
/// takes precedence when the frame is drawn.
pub fn Player::vm_set_string(
  self : Player,
  path : String,
  value : String,
) -> Unit raise {
  self.vm_store.set_string(self.vm_root, path, value)
}

///|
/// Write a boolean to a view-model property by path. Use `input` instead
/// when addressing a state-machine input by index.
pub fn Player::vm_set_boolean(
  self : Player,
  path : String,
  value : Bool,
) -> Unit raise {
  self.vm_store.set_boolean(self.vm_root, path, value)
}

///|
/// Write a packed `0xAARRGGBB` color. Use the high byte for opacity, including
/// when setting a fully opaque color.
pub fn Player::vm_set_color(
  self : Player,
  path : String,
  argb : UInt32,
) -> Unit raise {
  self.vm_store.set_color(self.vm_root, path, argb)
}

///|
/// Select an enum value by zero-based index. A negative index or one outside a
/// known definition raises an error.
pub fn Player::vm_set_enum(
  self : Player,
  path : String,
  index : Int32,
) -> Unit raise {
  self.vm_store.set_enum_index(self.vm_root, path, index)
}

///|
/// Select an enum member by exact name. Raises if the definition or member is
/// missing, leaving the prior value intact.
pub fn Player::vm_set_enum_name(
  self : Player,
  path : String,
  name : String,
) -> Unit raise {
  self.vm_store.set_enum_name(self.vm_root, path, name)
}

///|
/// Point an artboard property at another artboard of this file by index, or at
/// `-1` to clear it. Any other index raises and leaves the value unchanged.
/// Call `advance(0.0)` to apply pending bindings without advancing time.
pub fn Player::vm_set_artboard(
  self : Player,
  path : String,
  index : Int32,
) -> Unit raise {
  self.vm_store.set_artboard(self.vm_root, path, index, self.boards.length())
}

///|
/// Select the image at file asset slot `index` for the image property at
/// `path`, or clear it with `None`. The slot must be an image of this file;
/// any other index, an unknown path or a property of another kind raises and
/// leaves the value unchanged. Call `advance(0.0)` to apply pending bindings
/// without advancing time.
pub fn Player::vm_set_image(
  self : Player,
  path : String,
  index : Int32?,
) -> Unit raise {
  self.vm_store.set_image(self.vm_root, path, index)
}

///|
/// Fire a ViewModel trigger property by path. The underlying counter increments
/// monotonically and is never reset by advance().
pub fn Player::vm_trigger(self : Player, path : String) -> Unit raise {
  self.vm_store.fire_trigger(self.vm_root, path)
}

///|
fn collect_nested_vm_roots(
  nested : Array[NestedInstance],
  roots : Array[Int32],
) -> Unit {
  for inst in nested {
    if inst.vm_inst_id >= 0 {
      roots.push(inst.vm_inst_id)
    }
    if inst.local_active_vm is Some(rt) && rt.inst_id >= 0 {
      roots.push(rt.inst_id)
    }
    for rt in inst.local_global_vms {
      if rt.inst_id >= 0 {
        roots.push(rt.inst_id)
      }
    }
    collect_held_vm_roots(inst.held_vms, roots)
    collect_nested_vm_roots(inst.nested, roots)
    collect_list_vm_roots(inst.lists, roots)
  }
}

///|
fn Player::vm_gc_roots(self : Player) -> Array[Int32] {
  let roots : Array[Int32] = []
  if self.vm_root >= 0 {
    roots.push(self.vm_root)
  }
  for gid in self.vm_globals {
    if gid >= 0 {
      roots.push(gid)
    }
  }
  collect_held_vm_roots(self.held_vms, roots)
  collect_nested_vm_roots(self.nested, roots)
  collect_list_vm_roots(self.lists, roots)
  self.text_styles.collect_vm_roots(roots)
  collect_text_styles_tree_roots(self.nested, self.lists, roots)
  roots
}

///|
/// Return the number of items in a ViewModel list property addressed by a
/// slash-separated path (e.g. `"menu"` or `"child/items"`), or `None` when the
/// path does not resolve to a list property. Read-only: never mutates playback
/// state or triggers transitions.
pub fn Player::vm_list_length(self : Player, path : String) -> Int32? {
  self.vm_store.list_length(self.vm_root, path)
}

///|
/// Instantiate a file-declared ViewModel (`model`) and insert it into the list
/// at `path` at zero-based position `index` (`0 <= index <= length`). When
/// `instance` is empty, uses the model's default template or a blank instance
/// if the model declares no templates; otherwise instantiates the named
/// template. Returns `false` for out-of-range `index` without modifying the
/// list or advancing its change sequence; raises for an unknown/non-list `path`,
/// unknown `model` or `instance`, or when the list row limit (1024) or active
/// ViewModel instance limit (512) is exceeded. Call `advance(0.0)` to evaluate
/// pending transitions and bindings.
pub fn Player::vm_list_insert(
  self : Player,
  path : String,
  index : Int32,
  model : String,
  instance~ : String = "",
) -> Bool raise {
  let roots = self.vm_gc_roots()
  self.vm_store.list_insert(self.vm_root, roots, path, index, model, instance)
}

///|
/// Remove the item at zero-based `index` from the ViewModel list at `path` and
/// reclaim ViewModel instances that become unreachable from active roots.
/// Returns `false` for out-of-range `index` without modifying the list or
/// advancing its change sequence; raises if `path` does not resolve to a list
/// property. Call `advance(0.0)` to evaluate pending transitions and bindings.
pub fn Player::vm_list_remove(
  self : Player,
  path : String,
  index : Int32,
) -> Bool raise {
  let roots = self.vm_gc_roots()
  self.vm_store.list_remove(self.vm_root, roots, path, index)
}

///|
/// Swap the items at zero-based indices `first` and `second` in the ViewModel
/// list at `path`, preserving row identities and updating `List Index` symbols.
/// Returns `false` when either index is out of range without modifying the list
/// or advancing its change sequence; raises if `path` does not resolve to a list
/// property. Call `advance(0.0)` to evaluate pending transitions and bindings.
pub fn Player::vm_list_swap(
  self : Player,
  path : String,
  first : Int32,
  second : Int32,
) -> Bool raise {
  self.vm_store.list_swap(self.vm_root, path, first, second)
}

///|
/// Rebind the active artboard to its default, named, or blank ViewModel instance.
/// A failed selection leaves the current binding intact. Playback time, machine
/// inputs and queued events survive a rebind. Advance to refresh nested boards.
pub fn Player::reset_view_model(
  self : Player,
  name~ : String = "",
  blank~ : Bool = false,
) -> Unit raise {
  guard self.board.view_model_id >= 0 else {
    fail("artboard has no view model")
  }
  // Why: a replacement needs its own instance budget even when the current
  // graph fills the store. Keep the live store until selection succeeds.
  let store = VmStore::new(
    self.vm_store.catalog,
    global_vm_ids=self.vm_store.global_vm_ids,
    manifest=self.vm_store.manifest,
    assets=self.vm_store.assets,
  )
  let next = if blank {
    store.instantiate_blank(self.board.view_model_id)
  } else if name != "" {
    let id = store.instantiate_named(self.board.view_model_id, name)
    guard id >= 0 else { fail("unknown view model instance: " + name) }
    id
  } else {
    store.instantiate_default(self.board.view_model_id)
  }
  guard next >= 0 else { fail("failed to instantiate view model") }
  let next_globals = store.instantiate_globals(
    skip_vm_id=self.board.view_model_id,
  )
  // Why: every bind reads a new instance, so each interpolator starts over as
  // on a first bind. The clock keeps counting, as no state of the old store
  // survives to mistake a new step for one it already advanced in.
  store.ease_clock.step = self.vm_store.ease_clock.step
  store.ease_clock.frame = self.vm_store.ease_clock.frame
  self.vm_store = store
  self.vm_root = next
  self.vm_globals = next_globals
  self.applied_once.clear()
  self.bind_sync.clear()
  self.frame.reset_bindings()
  self.vm_listener_consumed.val = 0UL
  for cur in self.cursors {
    cur.vm_consumed.clear()
    cur.forget_durations()
    cur.restart_eases()
  }
  // Why: local duration bindings keep their progress across a host rebind.
  let kept : Map[Int32, KeptDurations] = Map([])
  for inst in self.nested {
    inst.keep_durations(kept)
    inst.release_view_models(self.nested_budget, parent_frame=Some(self.frame))
  }
  self.text_styles.release()
  self.frame.styled_runs.clear()
  release_component_lists_view_models(self.lists, self.nested_budget)
  self.held_vms.clear()
  self.focus.reveal_target = None
  self.focus.reveal_frames = 0
  for s in self.scrolls {
    s.pooled_rows.clear()
  }
  let ctx = self.vm_context()
  apply_board_bindings(
    self.board,
    self.frame,
    self.vm_store,
    ctx,
    self.applied_once,
    self.bind_sync,
  )
  ignore(self.sync_lists())
  for inst in self.nested {
    inst.restore_durations(self.vm_store, kept)
  }
  self.frame.update_text_paths(self.board.media)
  self.rebuild_focus_tree()
  self.sync_focus_state()
}

///|
/// Read a live component property value (such as `TextValueRun::text` key 268
/// or `CustomProperty*` keys 243/245/246) on the root artboard or a nested path.
pub fn Player::component_value(
  self : Player,
  name : String,
  property : Int32,
  path~ : String = "",
) -> @rive.RivValue? {
  if path == "" {
    find_component_prop(self.frame, name, property)
  } else {
    match resolve_nested_path(self.frame, self.nested, path) {
      Some((_, inst)) => find_component_prop(inst.frame, name, property)
      None => None
    }
  }
}

///|
/// Read the evaluated property as a JSON scalar. Missing values and binary blobs
/// return JSON null. Use `component_value` for the typed result.
pub fn Player::component_prop_json(
  self : Player,
  name : String,
  property : Int32,
  path~ : String = "",
) -> Json {
  riv_value_to_json(self.component_value(name, property, path~))
}
