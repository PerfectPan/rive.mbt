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
priv struct DisplayList {
  draws : Array[Draw]
  bones : Array[Bone]
  layouts : Array[LayoutBox]
  store : VmStore?
}

///|
#derive(Default)
priv struct LayerOutput {
  clips : Array[Int32]
  frames : Array[Double]
  contributions : Array[Contribution]
}

///|
/// Playback state for one selected artboard. Create separate players from a movie
/// for independent inputs, clocks, poses and event queues.
pub struct Player {
  /// The mount table survives a view model reset. Its live count also covers
  /// rows that get released when bindings change.
  priv mounts : Mounts
  priv board : Board
  /// A root scene plays at most one machine. A nested scene can run several.
  priv scene : Scene
  priv board_index : Int32
  priv clip : Int32
  /// Wall time drives direct samples. The clip clock also tracks loop
  /// direction and callback boundaries across advances.
  priv mut clock : Double
  priv clip_clock : ClipClock
  priv mut scrubbing : Bool
  priv output : LayerOutput
  priv has_swaps : Bool
  /// Why: a target id is local to one artboard. Queued focus changes keep
  /// the original scope and target even when list edits rebuild the focus
  /// tree and assign different node indices.
  priv events : EventQueue
  priv focus : FocusManager
  priv gamepads : Map[Int32, GamepadSnapshot]
  /// Whether the board, a nested artboard or a list row may own text styles.
  priv uses_text_styles : Bool
  priv mut scroll_clock : Double
  priv mut vm_store : VmStore
  priv mut vm_root : Int32
  priv mut vm_globals : Array[Int32]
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
  let focus = FocusManager::new()
  let machines = match active {
    Some(m) => [m.instantiate(focus~)]
    None => []
  }
  let mounts = Mounts::new(self.boards, focus)
  let (nested, nested_by_id) = mounts.children(b, 0, [board])
  let styles = TextStyles::new(self.boards, ancestors=[board], board=b)
  let scene = b.new_scene(nested, nested_by_id, machines, styles)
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
  let has_swaps = self.boards.any(fn(artboard) { !artboard.swaps.is_empty() })
  // Why: a newly bound artboard or list row can introduce the first style.
  let uses_text_styles = has_swaps ||
    scene.uses_text_styles() ||
    !scene.lists.is_empty()
  let player : Player = {
    mounts,
    board: b,
    board_index: board,
    scene,
    clip: selected,
    clock: 0.0,
    clip_clock: ClipClock::new(),
    scrubbing: false,
    output: Default::default(),
    has_swaps,
    events: EventQueue::new(focus~),
    focus,
    gamepads: Map([]),
    uses_text_styles,
    scroll_clock: 0.0,
    vm_store,
    vm_root,
    vm_globals,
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
  self.scene.sync_local_vms(self.vm_store)
  let sync : ListSync = {
    mounts: self.mounts,
    store: self.vm_store,
    queue: self.events,
    ancestors: [],
    reclaim_vm: Ref(false),
  }
  let ctx = self.vm_context()
  let lists_changed = self.scene.sync_lists(sync, "", ctx, 0)
  let virt_changed = self.scene.sync_virtual_scrolls(sync, "", ctx, 0)
  if sync.reclaim_vm.val {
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
    (self.scene.nested.is_empty() && self.scene.lists.is_empty()) {
    return false
  }
  self.scene.flush_writebacks(self.vm_store, ctx)
}

///|
fn Player::apply_nested_vm_writebacks(
  self : Player,
  ctx : Array[Int32],
) -> Unit {
  if self.flush_nested_vm_writebacks(ctx) {
    self.scene.frame.apply_bindings(self.board, self.vm_store, ctx)
  }
}

///|
/// Why: a layer may read a value written by another layer in this step.
/// Check transitions again without advancing the animation a second time.
fn Player::write_back_animated(self : Player, ctx : Array[Int32]) -> Bool {
  guard self.board.binds_to_source else { return false }
  let before = self.vm_store.seq
  self.scene.frame.apply_bindings(
    self.board,
    self.vm_store,
    ctx,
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
fn Player::sync_layout_animations(
  self : Player,
  animate~ : Bool = true,
) -> Unit {
  guard self.board.has_layout_anim else { return }
  self.scene.sync_layout_animations(self.board, None, true, animate)
}

///|
fn Player::tick(self : Player, dt : Double, new_frame~ : Bool = false) -> Unit {
  if self.in_tick {
    return
  }
  self.in_tick = true
  self.evaluate(Some(dt), new_frame~)
  if self.scene.machines.get(0) is Some(sm) {
    sm.clear_triggers()
  }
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
  if self.scene.machines.get(0) is Some(sm) {
    for i, c in sm.cursors {
      c.elapsed = seconds
      c.elapsed32 = Float::from_double(seconds)
      c.previous = -1
      c.mix = 1.0
      c.transition_completed = true
      c.mix_from = 1.0
      c.transition_reset.clear()
      let state = sm.machine.layers[i].states[c.selected]
      c.seek_travel(seconds, state, self.board.clips)
      if self.board.clips.get(state.clip) is Some(clip) {
        c.clip_clock.seek(clip, seconds, state.speed)
      } else {
        c.clip_clock.reset()
      }
    }
  }
  self.scene.clear_pose_for_seek(self.board)
  self.scene.restore_text_inputs()
  self.focus.pending_reveals.clear()
  self.focus.reveal_target = None
  self.focus.reveal_frames = 0
  self.scene.restore_joystick_overrides()
  self.scene.clear_scroll_input(self.scroll_clock)
  if self.board.has_layout_anim {
    self.scene.reset_layout_animations()
  }
  self.evaluate(None)
  let settle = !self.scene.machines.is_empty()
  let collapsed = self.scene.frame.compute_collapsed()
  let ctx = self.vm_context()
  self.scene.seek_children(seconds, settle, collapsed, self.vm_store, ctx)
  // Why: the first seek may resolve a binding inside a nested board.
  // Newly mounted children need the same absolute time as their parent.
  if self.has_swaps && self.sync_lists() {
    self.scene.seek_children(seconds, settle, collapsed, self.vm_store, ctx)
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
  guard self.scene.machines.get(0) is Some(sm) &&
    sm.machine.inputs.get(index) is Some(item) else {
    fail("unknown input")
  }
  guard value.is_finite() else { fail("invalid input value") }
  if item.kind != "number" && value != 0.0 && value != 1.0 {
    fail("input must be zero or one")
  }
  sm.values[index] = value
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
    self.scene.layout_anim.initialized {
    self.scene.advance_layout_animations(dt)
  }
  self.output.clear()
  let ctx = self.vm_context()
  if tick is Some(_) {
    ignore(self.flush_nested_vm_writebacks(ctx))
  }
  self.scene.frame.apply_bindings(self.board, self.vm_store, ctx)
  sync_text_inputs(self.scene.frame, self.scene.text_inputs)
  ignore(self.sync_lists())
  stage_nested_remaps(self.scene.nested, self.scene.frame)
  let emit_queue : EventQueue? = if tick is Some(_) && !self.scrubbing {
    Some(self.events)
  } else {
    None
  }
  let events = EventPass::new(
    self.board,
    self.scene.frame,
    self.scene.nested,
    "",
    emit_queue,
  )
  let mut events_mutated = false
  self.events.focus.active_scope = 0
  if emit_queue is Some(_) {
    ignore(self.process_focus_reveals())
    if self.process_focus_events() {
      events_mutated = true
    }
  }
  let active = self.scene.machines
    .get(0)
    .map(sm => events.machine(sm, self.vm_store, ctx))
  if active is Some(step) {
    if step.evaluate(tick, self.scrubbing, output=self.output) {
      events_mutated = true
    }
  } else if self.board.clips.get(self.clip) is Some(c) {
    if tick is Some(dt) {
      if dt > 0.0 && !self.scrubbing {
        events.advance_clip(self.clip_clock, self.clip, dt, 1.0)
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
    self.scene.frame.apply_clip(
      c,
      t,
      1,
      position?,
      key_binds?=self.board.clip_key_binds.get(self.clip),
      store=self.vm_store,
      vm_context=ctx,
      eases=Some(self.scene.frame.key_eases(EASE_TIMELINE, self.clip)),
    )
    self.output.clips.push(self.clip)
    self.output.frames.push(t)
  }
  let sampled = self.scene.sample_joysticks(
    self.board,
    self.vm_store,
    ctx,
    self.vm_store.seq,
    stage=true,
  )
  if tick is Some(dt) {
    if !self.scrubbing && dt > 0.0 && dt.is_finite() {
      advance_text_inputs_blink(self.scene.text_inputs, dt)
    }
    if new_frame && dt > 0.0 && dt.is_finite() {
      self.scroll_clock += dt
    }
    self.scene.advance_scrolls(dt, self.scroll_clock, new_frame)
    ignore(self.sync_lists())
    let collapsed = self.scene.frame.compute_collapsed()
    let seq_before_nested = self.vm_store.seq
    fn run(pass : ChildPass, flags : Array[Bool]) -> Bool {
      events.run_children(
        self.scene.lists,
        self.scene.machines.get(0),
        pass,
        flags,
        self.vm_store,
        ctx,
      )
    }
    if run(AdvanceChildren(dt, []), collapsed) {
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
      let (changed, _) = self.process_focus_pass(true, false)
      if changed {
        focus_changed = true
        events_mutated = true
      }
    }
    // If a nested machine or focus listener mutated a shared ViewModel
    // property/trigger or focus state during advance, run one settle pass
    // across nested instances so siblings see the change in the same frame.
    if self.vm_store.seq != seq_before_nested || focus_changed {
      ignore(self.sync_lists())
      ignore(run(AfterInput, self.scene.frame.compute_collapsed()))
      self.apply_nested_vm_writebacks(ctx)
    }
    // If event, VM or focus listeners updated inputs/triggers/focus during this
    // tick, settle state machines with bounded passes so chained transitions
    // take effect.
    if active is Some(listener) && emit_queue is Some(_) {
      let sm = listener.instance
      let mut pass = 0
      while pass < MAX_SETTLE_PASSES {
        let wrote_back = self.write_back_animated(ctx)
        let vm_fired = listener.check_vm_listeners()
        let can_step = (
            events_mutated || vm_fired || wrote_back || focus_changed
          ) &&
          listener.can_transition()
        let had_focus_work = focus_changed
        focus_changed = false
        if !can_step && !vm_fired && !had_focus_work {
          break
        }
        if can_step {
          self.output.clear()
          listener.evaluate_pose(Some(0.0), false, output=self.output)
        }
        ignore(listener.apply_local())
        let settled_collapsed = self.scene.frame.compute_collapsed()
        ignore(self.sync_lists())
        ignore(run(SettleChildren, settled_collapsed))
        self.apply_nested_vm_writebacks(ctx)
        self.sync_focus_state()
        let (changed, touched) = self.process_focus_pass(true, false)
        if changed {
          focus_changed = true
        }
        if touched {
          events_mutated = true
        }
        sm.clear_triggers()
        pass += 1
      }
    }
    if emit_queue is Some(_) {
      self.sync_focus_state()
      let (final_changed, _) = self.process_focus_pass(false, new_frame)
      if final_changed {
        ignore(run(AfterInput, self.scene.frame.compute_collapsed()))
        ignore(self.flush_nested_vm_writebacks(ctx))
      }
    }
  }
  self.scene.finish_bindings(
    self.board,
    self.vm_store,
    ctx,
    if events_mutated {
      None
    } else {
      sampled
    },
    refresh_remaps=false,
  )
  if tick is Some(_) && !self.board.joysticks.is_empty() {
    settle_joystick_remaps(
      self.scene.frame,
      self.scene.nested,
      self.board.joystick_remaps,
      self.vm_store,
      ctx,
      settle=!self.scene.machines.is_empty(),
    )
  }
  sync_text_inputs(self.scene.frame, self.scene.text_inputs)
  ignore(self.sync_lists())
  // After the list sync so rows mounted in this tick resolve their styles too.
  if self.uses_text_styles {
    self.sync_text_styles(ctx, tick, emit_queue)
  }
  self.scene.each_descendant(inst => inst.layout_ready = true)
  self.sync_layout_animations(
    animate=tick is Some(_) && self.scene.layout_anim.initialized,
  )
  self.scene.frame.update_text_paths(self.board.media)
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
  let mut dropped = self.scene.text_styles.resolve(
    self.scene.frame,
    self.vm_store,
  )
  self.scene.each_descendant(inst => {
    if inst.scene.text_styles.resolve(inst.scene.frame, self.vm_store) {
      dropped = true
    }
  })
  // Why: reclaim before the next phase instances a style, so a handle that
  // just swapped can allocate even when the store was full.
  if dropped {
    self.vm_store.reclaim_unreachable(self.vm_gc_roots())
  }
  let store = self.vm_store
  fn evaluate(scene : Scene, context : Array[Int32], path : String) -> Unit {
    scene.text_styles.evaluate(scene.frame, context, store, queue, tick, path)
    scene.each_child((inst, is_row) => {
      let child_ctx = inst.effective_vm_context(store, context)
      // Why: styles inside a row report to the host path without a row segment.
      let child_path = if is_row {
        path
      } else {
        join_source_path(path, nested_path_label(inst))
      }
      evaluate(inst.scene, child_ctx, child_path)
    })
  }
  evaluate(self.scene, ctx, "")
}

///|
/// Read the current state-machine inputs in declaration order, without
/// evaluating a frame or creating the display list.
pub fn Player::input_values(self : Player) -> Array[Double] {
  match self.scene.machines.get(0) {
    Some(sm) => sm.values.copy()
    None => []
  }
}

///|
/// Produce a renderer-independent vector display list without advancing time.
pub fn Player::picture(self : Player) -> Picture {
  let display = DisplayList::new(Some(self.vm_store))
  self.scene.draw(display)
  {
    draws: display.draws,
    bones: display.bones,
    layouts: display.layouts,
    clips: self.output.clips.copy(),
    frames: self.output.frames.copy(),
    rates: self.output.clips.mapi(fn(i, clip) {
      guard self.board.clips.get(clip) is Some(c) else { return 0.0 }
      if self.scene.machines.get(0) is Some(sm) {
        c.speed * sm.machine.layers[i].states[sm.cursors[i].selected].speed
      } else {
        c.speed
      }
    }),
    inputs: self.input_values(),
    contributions: self.output.contributions.copy(),
  }
}

///|
/// Apply all actions from a primary pointer hit together. The renderer
/// supplies a hit-tested component ID and Rive's pointer event code
/// (enter=0, exit=1, down=2, up=3, move=4, click=6).
pub fn Player::pointer(self : Player, target : Int32, event : Int32) -> Bool {
  if is_collapsed(self.scene.frame.compute_collapsed(), target) ||
    self.scene.frame.is_hidden_in_chain(target) {
    return false
  }
  guard self.scene.machines.get(0) is Some(sm) else { return false }
  if self.in_tick {
    return false
  }
  let ctx = self.vm_context()
  self.events.focus.active_scope = 0
  let listener = self.root_scope(ctx).listener(sm)
  let fired = listener.fire_pointer(target, event, 0, None)
  if fired {
    ignore(listener.apply_local())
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
  let fired = self
    .root_scope(ctx)
    .dispatch_pointer(
      {
        world_pt: pt(x, y),
        action_kind,
        button,
        missing: false,
        scroll_clock: self.scroll_clock,
        hit_text_input_node,
      },
      Placement::root(),
      [],
    ).fired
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
  } else if !self.focus.nodes.is_empty() && self.scene.has_scrolls() {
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
  let handled = self.scene.dispatch_scroll(
    Placement::root(),
    [],
    pt(x, y),
    pt(dx, dy),
    self.scroll_clock,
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
  guard self.scene.nested_path(path) is Some((_, inst)) &&
    inst.input_named(name) is Some((sm, _, i)) else {
    return None
  }
  Some(sm.values[i])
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
  guard self.scene.nested_path(path) is Some((parent_frame, inst)) else {
    fail("unknown nested artboard path")
  }
  guard inst.input_named(name) is Some((sm, spec, i)) else {
    fail("unknown nested input")
  }
  if sm.machine.inputs[i].kind != "number" && value != 0.0 && value != 1.0 {
    fail("input must be zero or one")
  }
  sm.values[i] = value
  for inp in spec.inputs {
    guard inp.input_id == i else { continue }
    match inp.kind {
      123 => parent_frame.pose[(inp.id, 238)] = @rive.Flag(value != 0.0)
      124 => parent_frame.pose[(inp.id, 239)] = @rive.Float32(value)
      _ => ()
    }
  }
}

///|
/// Fire a trigger input on a nested artboard addressed by path.
pub fn Player::fire_nested_trigger(
  self : Player,
  path : String,
  name : String,
) -> Unit raise {
  guard self.scene.nested_path(path) is Some((_, inst)) else {
    fail("unknown nested artboard path")
  }
  guard inst.input_named(name, trigger_only=true) is Some((sm, _, i)) else {
    fail("unknown nested trigger")
  }
  sm.values[i] = 1.0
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
  guard self.scene.frame_at(path) is Some(f) else {
    fail("unknown nested artboard path")
  }
  guard f.named_component(name, 613) is Some(id) else {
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
/// Why: marking uses the union of these roots. Reclamation visits dead slots
/// in id order, independently of the order in which scenes were traversed.
fn Scene::collect_vm_roots(self : Scene, roots : Array[Int32]) -> Unit {
  self.text_styles.collect_vm_roots(roots)
  collect_held_vm_roots(self.held_vms, roots)
  for list in self.lists {
    for item in list.num_to_list_items {
      if item.inst_id >= 0 {
        roots.push(item.inst_id)
      }
    }
  }
  self.each_child((inst, is_row) => {
    if inst.vm_inst_id >= 0 {
      roots.push(inst.vm_inst_id)
    }
    if !is_row {
      if inst.local_active_vm is Some(rt) && rt.inst_id >= 0 {
        roots.push(rt.inst_id)
      }
      for rt in inst.local_global_vms {
        if rt.inst_id >= 0 {
          roots.push(rt.inst_id)
        }
      }
    }
    inst.scene.collect_vm_roots(roots)
  })
}

///|
fn Player::vm_gc_roots(self : Player) -> Array[Int32] {
  let roots = self.vm_context()
  self.scene.collect_vm_roots(roots)
  roots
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
    store.build_instance(self.board.view_model_id, None)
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
  // Why: local duration bindings keep their progress across a host rebind.
  let kept : Map[Int32, KeptDurations] = Map([])
  self.scene.release_view_models(self.mounts, keep=kept)
  self.scene.held_vms.clear()
  self.focus.reveal_target = None
  self.focus.reveal_frames = 0
  for s in self.scene.scrolls {
    s.pooled_rows.clear()
  }
  let ctx = self.vm_context()
  self.scene.frame.apply_bindings(self.board, self.vm_store, ctx)
  ignore(self.sync_lists())
  for inst in self.scene.nested {
    inst.restore_durations(self.vm_store, kept)
  }
  self.scene.frame.update_text_paths(self.board.media)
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
  guard self.scene.frame_at(path) is Some(frame) else { return None }
  find_component_prop(frame, name, property)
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

///|
fn LayerOutput::clear(self : LayerOutput) -> Unit {
  self.clips.clear()
  self.frames.clear()
  self.contributions.clear()
}

///|
fn Player::process_focus_pass(
  self : Player,
  drain_reveal : Bool,
  reveal_new_frame : Bool,
) -> (Bool, Bool) {
  let pending = self.focus.drain_pending(drain_reveal)
  let virt = self.resolve_virtual_reveal(reveal_new_frame)
  let drop = self.focus.drop_focus_if_target_hidden()
  let rev = self.process_focus_reveals()
  let ev = self.process_focus_events()
  (pending || virt || drop || rev || ev, pending || virt || drop || ev)
}
