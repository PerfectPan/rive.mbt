///|
/// Maximum number of reported events retained in a single player's host queue.
const MAX_EVENT_QUEUE : Int32 = 256

///|
/// Maximum chained event-listener passes within a single tick to break cycles.
const MAX_EVENT_ITERATIONS : Int32 = 32

///|
/// Maximum state-machine settle passes within a single tick.
const MAX_SETTLE_PASSES : Int32 = 8

///|
/// Maximum ping-pong segments scanned for timeline callbacks in one step.
const MAX_LOOP_CALLBACK_WRAPS : Int32 = 64

///|
/// A sampled event payload field. Use `kind` to select `number`, `boolean` or
/// `text` (for a string).
#derive(ToJson)
pub struct EventProperty {
  name : String
  kind : String
  number : Double
  boolean : Bool
  text : String
}

///|
/// An event declared on an artboard. Use the reported event for the values in
/// effect when the event fires.
#derive(ToJson)
pub struct EventInfo {
  id : Int32
  name : String
  kind : String
  url : String
  target : Int32
  asset_id : Int32
}

///|
/// An event instance with its source path and evaluated properties. The host
/// decides whether to act on a link or an audio request.
#derive(ToJson)
pub struct ReportedEvent {
  id : Int32
  name : String
  kind : String
  artboard : String
  source_path : String
  delay : Double
  url : String
  target : Int32
  asset_id : Int32
  properties : Array[EventProperty]
}

///|
priv struct CustomPropSpec {
  id : Int32
  kind : Int32
  name : String
}

///|
priv struct EventSpec {
  id : Int32
  kind : Int32
  name : String
  target : Int32
  asset_id : Int32
  props : Array[CustomPropSpec]
}

///|
priv struct FireAction {
  kind : Int32
  occurs : Int32
  event_id : Int32
  vm_path : Array[Int32]
  vm_path_relative : Bool
}

///|
/// Unified invocation payload passed to `execute_listener_action` so
/// `ListenerViewModelChange` (`ListenerInputValue` 453 / `inputValueIndex` 454)
/// resolves pointer, keyboard, text, focus, and gamepad inputs through one path.
priv enum InputSource {
  SrcNone
  SrcPointer(Point, Point)
  SrcKey(Bool)
  SrcText(String)
  SrcFocus(Bool)
  SrcGamepadConnected(GamepadSnapshot)
  SrcGamepadEvent(GamepadSnapshot, GamepadChange)
  SrcGamepadDisconnected
}

///|
priv struct ListenerActionSpec {
  kind : Int32
  occurs : Int32
  input : Int32
  nested_input : Int32
  value : Double
  event_id : Int32
  bindable : BindableSpec?
  input_value : UInt32
  input_value_index : UInt32
  focus_target : Int32
  traversal_kind : Int32
  align_target : Int32
  preserve_offset : Bool
}

///|
priv struct ListenerTrigger {
  kind : Int32
  event_id : Int32
  button : Int32
  vm_path : Array[Int32]
  vm_path_relative : Bool
  semantic_actions : Array[Int32]
  keys : Array[KeyboardInputSpec]
  gamepads : Array[GamepadInputSpec]
}

///|
priv struct ListenerDef {
  target : Int32
  phase : Int32
  triggers : Array[ListenerTrigger]
  actions : Array[ListenerActionSpec]
}

///|
priv struct EventRecord {
  event_id : Int32
}

///|
/// The events a state or a transition of one machine fired while a frame
/// advanced it. The host is told of them at once and the artboard hosting the
/// machine hears them at once; the machine's own listeners read them in its
/// next advance.
priv struct HeldEvents {
  events : Array[EventRecord]
  /// The clock step they were held in.
  mut step : UInt64
}

///|
fn HeldEvents::new() -> HeldEvents {
  { events: [], step: 0UL, }
}

///|
priv struct EventQueue {
  items : Array[ReportedEvent]
  focus : FocusManager
  /// Set while a state's or a transition's actions run in a new frame. What
  /// they report goes to that machine's `HeldEvents`, not to its listeners.
  mut holding : Array[EventRecord]?
}

///|
fn EventQueue::new(focus~ : FocusManager = FocusManager::new()) -> EventQueue {
  { items: [], focus, holding: None, }
}

///|
fn EventQueue::clear(self : EventQueue) -> Unit {
  self.items.clear()
}

///|
fn EventQueue::push(self : EventQueue, ev : ReportedEvent) -> Unit {
  if self.items.length() < MAX_EVENT_QUEUE {
    self.items.push(ev)
  }
}

///|
priv struct PointerState {
  hovered : Set[Int32]
  pressed : Map[Int32, Set[Int32]]
  target_prev_pos : Map[Int32, Point]
  /// Per-listener gesture state, keyed by the listener index in
  /// `Machine.listener_defs` (`rive::ListenerGroup`'s `_PointerData`).
  groups : Map[Int32, ListenerGroupState]
  /// A drag on the artboard hosting this instance turns its pointers off
  /// until the drag ends (`StateMachineInstance::disablePointerEvents`).
  mut disabled : Bool
}

///|
fn PointerState::new() -> PointerState {
  {
    hovered: Set([]),
    pressed: Map([]),
    target_prev_pos: Map([]),
    groups: Map([]),
    disabled: false,
  }
}

///|
fn PointerState::clear(self : PointerState) -> Unit {
  self.hovered.clear()
  self.pressed.clear()
  self.target_prev_pos.clear()
  self.groups.clear()
  self.disabled = false
}

///|
fn event_kind_label(kind : Int32) -> String {
  match kind {
    131 => "open_url"
    407 => "audio"
    _ => "general"
  }
}

///|
fn extract_events(
  objects : Array[@rive.RivObject],
  children : Array[Array[Int32]],
) -> (Map[Int32, EventSpec], Array[EventInfo]) {
  let by_id : Map[Int32, EventSpec] = Map([])
  let infos : Array[EventInfo] = []
  for id in 1..<objects.length() {
    let obj = objects[id]
    if obj.kind != 128 && obj.kind != 131 && obj.kind != 407 {
      continue
    }
    let props : Array[CustomPropSpec] = []
    for child_id in children[id] {
      let child = objects[child_id]
      if child.kind == 127 || child.kind == 129 || child.kind == 130 {
        props.push({ id: child_id, kind: child.kind, name: text(child, 4), })
      }
    }
    let name = text(obj, 4)
    let url = if obj.kind == 131 { text(obj, 248) } else { "" }
    let target = if obj.kind == 131 { int_field(obj, 249, 0) } else { 0 }
    let asset_id = if obj.kind == 407 { int_field(obj, 408, -1) } else { -1 }
    let spec : EventSpec = {
      id,
      kind: obj.kind,
      name,
      target,
      asset_id,
      props,
    }
    by_id[id] = spec
    infos.push({
      id,
      name,
      kind: event_kind_label(obj.kind),
      url,
      target,
      asset_id,
    })
  }
  (by_id, infos)
}

///|
fn Frame::text_value(f : Frame, id : Int32, key : Int32) -> String {
  match f.pose.get((id, key)) {
    Some(@rive.Text(s)) => s
    _ => text(f.objects[id], key)
  }
}

///|
fn build_reported_event(
  board : Board,
  frame : Frame,
  spec : EventSpec,
  source_path : String,
  delay : Double,
) -> ReportedEvent {
  let properties : Array[EventProperty] = []
  for p in spec.props {
    match p.kind {
      127 =>
        properties.push({
          name: p.name,
          kind: "number",
          number: frame.num(p.id, 243, 0.0),
          boolean: false,
          text: "",
        })
      129 =>
        properties.push({
          name: p.name,
          kind: "boolean",
          number: 0.0,
          boolean: frame.num(p.id, 245, 0.0) != 0.0,
          text: "",
        })
      130 =>
        properties.push({
          name: p.name,
          kind: "string",
          number: 0.0,
          boolean: false,
          text: frame.text_value(p.id, 246),
        })
      _ => ()
    }
  }
  let url = if spec.kind == 131 { frame.text_value(spec.id, 248) } else { "" }
  let target = if spec.kind == 131 {
    frame.num(spec.id, 249, spec.target.to_double()).to_int()
  } else {
    0
  }
  {
    id: spec.id,
    name: spec.name,
    kind: event_kind_label(spec.kind),
    artboard: board.info.name,
    source_path,
    delay,
    url,
    target,
    asset_id: spec.asset_id,
    properties,
  }
}

///|
fn emit_event_id(
  board : Board,
  frame : Frame,
  event_id : Int32,
  source_path : String,
  delay : Double,
  queue : EventQueue,
  local_pending : Array[EventRecord],
  bubble_out : Array[EventRecord],
) -> Unit {
  guard board.events.get(event_id) is Some(spec) else { return }
  let reported = build_reported_event(board, frame, spec, source_path, delay)
  queue.push(reported)
  let rec : EventRecord = { event_id: spec.id, }
  // Why: an event of a nested artboard reaches the host artboard's listeners
  // at once, as it always did. Only the machine that fired it waits.
  bubble_out.push(rec)
  match queue.holding {
    Some(held) => hold_event(held, rec)
    None => local_pending.push(rec)
  }
}

///|
/// Why: a machine that stops advancing never reads what it held. A full list
/// drops its oldest, so what a live machine fires is never refused.
fn hold_event(held : Array[EventRecord], event : EventRecord) -> Unit {
  if held.length() >= MAX_EVENT_QUEUE {
    ignore(held.remove(0))
  }
  held.push(event)
}

///|
/// Hands the events a state or a transition of this machine fired in an
/// earlier frame to its own listeners. They come first in this pass, before
/// anything the machine reports in it.
///
/// Only a new frame reads them: a pass within the frame they fired in, or an
/// input settled between frames, would run them early. `flush` is for a
/// machine that is about to be discarded and will get no frame.
fn release_held_events(
  store : VmStore,
  held : HeldEvents,
  local_pending : Array[EventRecord],
  flush~ : Bool = false,
) -> Unit {
  if held.events.is_empty() {
    return
  }
  if !flush && (!store.ease_clock.live() || held.step == store.ease_clock.step) {
    return
  }
  for rec in held.events {
    local_pending.push(rec)
  }
  held.events.clear()
}

///|
fn fire_nested_trigger_component(
  nested : Array[NestedInstance],
  trigger_id : Int32,
) -> Bool {
  for inst in nested {
    for anim in inst.animations {
      if anim.runtime is Machine(sm) {
        for inp in anim.spec.inputs {
          if inp.id == trigger_id && inp.kind == 122 {
            if sm.machine.inputs.get(inp.input_id) is Some(info) &&
              info.kind == "trigger" {
              sm.values[inp.input_id] = 1.0
              return true
            }
          }
        }
      }
    }
  }
  false
}

///|
fn apply_nested_input_action(
  frame : Frame,
  nested : Array[NestedInstance],
  action : ListenerActionSpec,
) -> Bool {
  for inst in nested {
    for anim in inst.animations {
      if anim.runtime is Machine(sm) {
        for inp in anim.spec.inputs {
          if inp.id != action.nested_input {
            continue
          }
          guard sm.machine.inputs.get(inp.input_id) is Some(info) else {
            return false
          }
          match (action.kind, inp.kind, info.kind) {
            (115, 122, "trigger") => {
              sm.values[inp.input_id] = 1.0
              return true
            }
            (117, 123, "boolean") => {
              let old = frame.num(inp.id, 238, 0.0)
              let next = if action.value > 1.0 {
                if old == 0.0 {
                  1.0
                } else {
                  0.0
                }
              } else if action.value != 0.0 {
                1.0
              } else {
                0.0
              }
              frame.pose[(inp.id, 238)] = @rive.Flag(next != 0.0)
              sm.values[inp.input_id] = next
              return true
            }
            (118, 124, "number") => {
              frame.pose[(inp.id, 239)] = @rive.Float32(action.value)
              sm.values[inp.input_id] = action.value
              return true
            }
            _ => return false
          }
        }
      }
    }
  }
  false
}

///|
fn execute_listener_action(
  board : Board,
  frame : Frame,
  machine : Machine,
  values : Array[Double],
  nested : Array[NestedInstance],
  source_path : String,
  action : ListenerActionSpec,
  store : VmStore,
  vm_context : Array[Int32],
  pointer_pos : Point?,
  queue : EventQueue,
  local_pending : Array[EventRecord],
  bubble_out : Array[EventRecord],
  invocation~ : ListenerInvocation = InvNone,
  input_source~ : InputSource = SrcNone,
  world_overrides? : Map[Int32, Matrix],
) -> Bool {
  match action.kind {
    126 => {
      let source = match input_source {
        SrcNone =>
          match pointer_pos {
            Some(p) => SrcPointer(p, p)
            None => SrcNone
          }
        s => s
      }
      apply_listener_align_target(
        frame,
        action.align_target,
        action.preserve_offset,
        source,
        world_overrides,
      )
    }
    168 => {
      emit_event_id(
        board,
        frame,
        action.event_id,
        source_path,
        0.0,
        queue,
        local_pending,
        bubble_out,
      )
      true
    }
    487 =>
      match action.bindable {
        Some(b) => {
          let source = match input_source {
            SrcNone =>
              match invocation {
                InvKey(is_down) => SrcKey(is_down)
                InvText(text) => SrcText(text)
                InvFocus(is_focus) => SrcFocus(is_focus)
                InvNone =>
                  match pointer_pos {
                    Some(p) => SrcPointer(p, p)
                    None => SrcNone
                  }
              }
            s => s
          }
          execute_vm_listener_change(
            b,
            action.input_value,
            store,
            vm_context,
            pointer_pos,
            input_value_index=action.input_value_index,
            source~,
          )
        }
        None => false
      }
    652 =>
      match
        queue.focus.node_by_target.get(
          (queue.focus.active_scope, action.focus_target),
        ) {
        Some(nid) => {
          queue.focus.request_focus(nid)
          true
        }
        None => false
      }
    672 => {
      queue.focus.request_traversal(action.traversal_kind)
      true
    }
    1037 => {
      queue.focus.request_clear_focus()
      true
    }
    115 | 117 | 118 =>
      if action.nested_input >= 0 {
        apply_nested_input_action(frame, nested, action)
      } else {
        guard machine.inputs.get(action.input) is Some(info) else {
          return false
        }
        match (action.kind, info.kind) {
          (115, "trigger") => {
            values[action.input] = 1.0
            true
          }
          (117, "boolean") => {
            let old = values[action.input]
            values[action.input] = if action.value > 1.0 {
              if old == 0.0 {
                1.0
              } else {
                0.0
              }
            } else if action.value != 0.0 {
              1.0
            } else {
              0.0
            }
            true
          }
          (118, "number") => {
            values[action.input] = action.value
            true
          }
          _ => false
        }
      }
    _ => false
  }
}

///|
fn execute_fire_actions(
  board : Board,
  frame : Frame,
  machine : Machine,
  values : Array[Double],
  nested : Array[NestedInstance],
  source_path : String,
  occurs : Int32,
  fire_actions : Array[FireAction],
  listener_actions : Array[ListenerActionSpec],
  store : VmStore,
  vm_context : Array[Int32],
  queue : EventQueue,
  local_pending : Array[EventRecord],
  bubble_out : Array[EventRecord],
  held~ : HeldEvents,
) -> Unit {
  // Why: in a new frame a state's or a transition's actions are the machine's
  // own advance. Upstream applies a machine's events before that, so what
  // they report reaches the machine's own listeners in the next frame, while
  // the host sees an event now and a condition sees a trigger count at once.
  // An input settled between frames runs its whole chain at once, as it
  // always did.
  let advance = store.ease_clock.live()
  if advance {
    queue.holding = Some(held.events)
    held.step = store.ease_clock.step
    store.state_reports = true
  }
  for fa in fire_actions {
    if fa.occurs != occurs {
      continue
    }
    if fa.kind == 169 {
      emit_event_id(
        board,
        frame,
        fa.event_id,
        source_path,
        0.0,
        queue,
        local_pending,
        bubble_out,
      )
    } else if fa.kind == 614 && !fa.vm_path.is_empty() {
      let fa_flags = if fa.vm_path_relative { 16 } else { 0 }
      if store.resolve_bind_path(vm_context, fa.vm_path, fa_flags)
        is Some((inst_id, prop_idx)) {
        store.fire_trigger_cell(inst_id, prop_idx)
      }
    }
  }
  for act in listener_actions {
    if act.occurs != occurs {
      continue
    }
    ignore(
      execute_listener_action(
        board,
        frame,
        machine,
        values,
        nested,
        source_path,
        act,
        store,
        vm_context,
        None,
        queue,
        local_pending,
        bubble_out,
      ),
    )
  }
  if advance {
    queue.holding = None
    store.state_reports = false
  }
}

///|
/// Matches `KeyedProperty::closestFrameIndex` from rive-runtime.
fn closest_callback_index(
  frames : Array[Int32],
  fps : Float,
  seconds : Float,
  exact_offset : Int32,
) -> Int32 {
  let n = frames.length()
  if n == 0 {
    return 0
  }
  if seconds > Float::from_int(frames[n - 1]) / fps {
    return n
  }
  let mut start = 0
  let mut end = n - 1
  while start <= end {
    let mid = (start + end) / 2
    let s = Float::from_int(frames[mid]) / fps
    if s < seconds {
      start = mid + 1
    } else if s > seconds {
      end = mid - 1
    } else {
      return mid + exact_offset
    }
  }
  start
}

///|
/// Matches `LinearAnimation::reportKeyedCallbacks` + `KeyedProperty::reportKeyedCallbacks`.
fn report_callbacks_range(
  board : Board,
  frame : Frame,
  nested : Array[NestedInstance],
  source_path : String,
  span : ClipSpan,
  tracks : Array[@rive.CallbackTrack],
  seconds_from : Float,
  seconds_to : Float,
  forward : Bool,
  from_pong : Bool,
  queue : EventQueue,
  local_pending : Array[EventRecord],
  bubble_out : Array[EventRecord],
) -> Unit {
  if tracks.is_empty() || seconds_from == seconds_to {
    return
  }
  let is_at_start = span.first_time(forward) == seconds_from
  if is_at_start && from_pong {
    return
  }
  let is_forward = seconds_from <= seconds_to
  let from_exact = if is_forward != is_at_start { 1 } else { 0 }
  let to_exact = if is_forward { 1 } else { 0 }
  for track in tracks {
    if track.frames.is_empty() {
      continue
    }
    let mut idx = closest_callback_index(
      track.frames,
      span.fps,
      seconds_from,
      from_exact,
    )
    let mut idx_to = closest_callback_index(
      track.frames,
      span.fps,
      seconds_to,
      to_exact,
    )
    if idx_to < idx {
      let tmp = idx
      idx = idx_to
      idx_to = tmp
    }
    while idx < idx_to {
      let kf_sec = Float::from_int(track.frames[idx]) / span.fps
      let delay = (seconds_to - kf_sec).to_double()
      if track.property == 395 {
        emit_event_id(
          board,
          frame,
          track.target,
          source_path,
          delay,
          queue,
          local_pending,
          bubble_out,
        )
      } else if track.property == 401 {
        ignore(fire_nested_trigger_component(nested, track.target))
      } else if track.property == 869 {
        if frame.objects.get(track.target) is Some(obj) && obj.kind == 613 {
          frame.fire_component_trigger(track.target)
        }
      } else if track.property == 1016 {
        if frame.objects.get(track.target) is Some(obj) && obj.kind == 501 {
          let cur = frame.uint(track.target, 687, 0U)
          frame.pose[(track.target, 687)] = @rive.Uint(cur + 1U)
        }
      }
      idx += 1
    }
  }
}

///|
/// Advance a `ClipClock` by `dt` seconds and report crossed callback keyframes,
/// mirroring `LinearAnimationInstance::advance`.
fn advance_clip_clock_callbacks(
  clock : ClipClock,
  board : Board,
  frame : Frame,
  nested : Array[NestedInstance],
  source_path : String,
  clip_index : Int32,
  dt : Double,
  speed_mult : Double,
  queue : EventQueue?,
  local_pending : Array[EventRecord],
  bubble_out : Array[EventRecord],
  nested_simple~ : Bool = false,
) -> Unit {
  guard board.clips.get(clip_index) is Some(clip) &&
    ClipSpan::of(clip) is Some(span) else {
    return
  }
  let speed = Float::from_double(clip.speed)
  let multiplier = Float::from_double(speed_mult)
  // Why: a NestedSimpleAnimation scales the time step after the clip
  // has chosen its starting end. A state applies its speed at creation.
  let forward = if nested_simple {
    speed >= 0.0
  } else {
    speed * multiplier >= 0.0
  }
  let step = Float::from_double(dt) * multiplier * speed
  let tracks = board.callbacks.get(clip_index).unwrap_or([])
  clock.advance(span, clip.loop_mode, step, forward, fn(from, to, reflected) {
    if queue is Some(q) && !tracks.is_empty() {
      report_callbacks_range(
        board, frame, nested, source_path, span, tracks, from, to, forward, reflected,
        q, local_pending, bubble_out,
      )
    }
  })
}

///|
fn listener_matches_event(
  listener : ListenerDef,
  event_id : Int32,
  source_nested_id : Int32,
  board : Board,
) -> Bool {
  if listener.phase != 0 {
    return false
  }
  if source_nested_id >= 0 {
    if listener.target != source_nested_id {
      return false
    }
    // Disambiguate self events from nested events: self listener must target
    // either the artboard (0) or an Event component itself.
  } else if listener.target > 0 {
    match board.frame.objects.get(listener.target) {
      Some(obj) if obj.kind == 128 || obj.kind == 131 || obj.kind == 407 => ()
      _ => return false
    }
  }
  for tr in listener.triggers {
    if tr.kind == 5 && tr.event_id == event_id {
      return true
    }
  }
  false
}

///|
fn notify_event_listeners(
  board : Board,
  frame : Frame,
  machine : Machine,
  values : Array[Double],
  nested : Array[NestedInstance],
  source_path : String,
  batch : Array[EventRecord],
  source_nested_id : Int32,
  store : VmStore,
  vm_context : Array[Int32],
  queue : EventQueue,
  local_pending : Array[EventRecord],
  bubble_out : Array[EventRecord],
) -> Bool {
  if batch.is_empty() {
    return false
  }
  let mut changed = false
  for listener in machine.listener_defs {
    for ev in batch {
      if listener_matches_event(listener, ev.event_id, source_nested_id, board) {
        for act in listener.actions {
          if execute_listener_action(
              board,
              frame,
              machine,
              values,
              nested,
              source_path,
              act,
              store,
              vm_context,
              None,
              queue,
              local_pending,
              bubble_out,
            ) {
            changed = true
          }
        }
        break
      }
    }
  }
  changed
}

///|
/// Drain local self-event listeners up to `MAX_EVENT_ITERATIONS` to break cycles.
fn apply_local_events(
  board : Board,
  frame : Frame,
  machine : Machine,
  values : Array[Double],
  nested : Array[NestedInstance],
  source_path : String,
  store : VmStore,
  vm_context : Array[Int32],
  queue : EventQueue,
  local_pending : Array[EventRecord],
  bubble_out : Array[EventRecord],
) -> Bool {
  let mut any_changed = false
  let mut iter = 0
  while !local_pending.is_empty() && iter < MAX_EVENT_ITERATIONS {
    let batch = local_pending.copy()
    local_pending.clear()
    if notify_event_listeners(
        board, frame, machine, values, nested, source_path, batch, -1, store, vm_context,
        queue, local_pending, bubble_out,
      ) {
      any_changed = true
    }
    iter += 1
  }
  local_pending.clear()
  any_changed
}

///|
fn nested_path_label(inst : NestedInstance) -> String {
  if inst.name != "" {
    inst.name
  } else if inst.board.info.name != "" {
    inst.board.info.name
  } else {
    "nested#" + inst.spec.id.to_string()
  }
}

///|
fn join_source_path(parent_path : String, segment : String) -> String {
  if parent_path == "" {
    segment
  } else if segment == "" {
    parent_path
  } else {
    parent_path + "/" + segment
  }
}

///|
// Pure-MoonBit 2D geometry hit-testing for pointer events across root and
// nested artboards. Uses the exact transforms and outlines of `display_artboard`.
fn flatten_contour(c : Contour) -> Array[Point] {
  let pts : Array[Point] = []
  if c.segments.is_empty() {
    return pts
  }
  let first = c.segments[0]
  if first.length() < 2 {
    return pts
  }
  let mut cur = pt(first[0], first[1])
  pts.push(cur)
  for i in 1..<c.segments.length() {
    let seg = c.segments[i]
    if seg.length() == 2 {
      cur = pt(seg[0], seg[1])
      pts.push(cur)
    } else if seg.length() == 6 {
      let c1 = pt(seg[0], seg[1])
      let c2 = pt(seg[2], seg[3])
      let p2 = pt(seg[4], seg[5])
      // Why: slicing can stretch a short curve over the full artboard.
      // Retain the existing minimum for small curves under a large transform.
      let steps = cubic_segments(cur, c1, c2, p2, tolerance=0.0625).max(12)
      for s in 1..<=steps {
        pts.push(
          eval_cubic_point(cur, c1, c2, p2, s.to_double() / steps.to_double()),
        )
      }
      cur = p2
    }
  }
  pts
}

///|
fn point_in_contours(
  p : Point,
  contours : Array[Contour],
  evenodd : Bool,
  primary~ : Bool = false,
) -> Bool {
  let mut crossings = 0
  let mut winding = 0
  for c in contours {
    let pts = flatten_contour(c)
    let n = pts.length()
    if n < 3 {
      continue
    }
    // Why: a zero-size slice can collapse a filled contour to a line.
    // Points on that line have no fill or mask area to hit.
    let origin = pts[0]
    guard pts.search_by(v => v.x != origin.x || v.y != origin.y) is Some(i) else {
      continue
    }
    let axis = origin.to(pts[i])
    guard pts.any(v => vec_cross(axis, origin.to(v)).abs() > 1.0e-9) else {
      continue
    }
    // Filled and clipped open subpaths close implicitly in Canvas2D and Rive.
    for i in 0..<n {
      let a = pts[i]
      let b = pts[(i + 1) % n]
      if point_segment_dist_sq(p, a, b) <= 1.0e-9 {
        if !primary {
          return true
        }
        // Why: edge tolerance cannot extend a primary shape outside its
        // bounds. The native renderer checks the bounds before the path.
        let box = LocalAabb::new()
        for path in contours {
          expand_contour_precise_bounds(path, box)
        }
        return p.x >= box.min_x &&
          p.x <= box.max_x &&
          p.y >= box.min_y &&
          p.y <= box.max_y
      }
      if evenodd {
        if (a.y > p.y) != (b.y > p.y) {
          let x_int = a.x + (p.y - a.y) * (b.x - a.x) / (b.y - a.y)
          if p.x < x_int {
            crossings += 1
          }
        }
      } else if a.y <= p.y {
        if b.y > p.y {
          let is_left = (b.x - a.x) * (p.y - a.y) - (p.x - a.x) * (b.y - a.y)
          if is_left > 0.0 {
            winding += 1
          }
        }
      } else if b.y <= p.y {
        let is_left = (b.x - a.x) * (p.y - a.y) - (p.x - a.x) * (b.y - a.y)
        if is_left < 0.0 {
          winding -= 1
        }
      }
    }
  }
  if evenodd {
    crossings % 2 == 1
  } else {
    winding != 0
  }
}

///|
fn point_segment_dist_sq(p : Point, a : Point, b : Point) -> Double {
  let dx = b.x - a.x
  let dy = b.y - a.y
  let len_sq = dx * dx + dy * dy
  if len_sq <= 1.0e-12 {
    let ex = p.x - a.x
    let ey = p.y - a.y
    return ex * ex + ey * ey
  }
  let t = ((p.x - a.x) * dx + (p.y - a.y) * dy) / len_sq
  let tc = t.clamp(min=0.0, max=1.0)
  let px = a.x + tc * dx - p.x
  let py = a.y + tc * dy - p.y
  px * px + py * py
}

///|
fn point_in_stroke_contours(
  p : Point,
  contours : Array[Contour],
  width : Double,
) -> Bool {
  if width <= 0.0 {
    return false
  }
  let half = width * 0.5
  let limit = half * half
  for c in contours {
    let pts = flatten_contour(c)
    let n = pts.length()
    if n < 2 {
      continue
    }
    let count = if c.closed { n } else { n - 1 }
    for i in 0..<count {
      let a = pts[i]
      let b = pts[(i + 1) % n]
      if point_segment_dist_sq(p, a, b) <= limit {
        return true
      }
    }
  }
  false
}

///|
fn point_in_masks(p : Point, masks : Array[ClipPath]) -> Bool {
  for mask in masks {
    if !point_in_contours(p, mask.paths, mask.evenodd) {
      return false
    }
  }
  true
}

///|
fn Frame::is_hidden_in_chain(f : Frame, id : Int32) -> Bool {
  let mut at = id
  let mut depth = 0
  while at > 0 && depth < 128 {
    if (f.int_prop(at, 129, 0) & 1) != 0 {
      return true
    }
    at = int_field(f.objects[at], 5, 0)
    depth += 1
  }
  false
}

///|
fn Frame::hit_shape(
  f : Frame,
  id : Int32,
  content_transform : Matrix,
  inherited_masks : Array[ClipPath],
  overrides : Map[Int32, Matrix],
  world_pt : Point,
  collapsed : Array[Bool],
  path_sizes? : Map[Int32, (Double, Double)],
) -> Bool {
  let (local_world, _) = f.world_with(id, identity(), overrides)
  let draw_transform = content_transform.concat(local_world)
  let inv_world = local_world.invert_or_identity()
  let paths = f.outline(
    id,
    identity(),
    inv_world,
    overrides,
    collapsed,
    path_sizes?,
  )
  if paths.is_empty() {
    return false
  }
  let masks = f.ancestor_masks(
    id, content_transform, inherited_masks, overrides,
  )
  if !point_in_masks(world_pt, masks) {
    return false
  }
  let det = draw_transform.a * draw_transform.d -
    draw_transform.b * draw_transform.c
  if !det.is_finite() || det.abs() < 1.0e-12 {
    return false
  }
  let local_p = draw_transform.invert_or_identity().apply(world_pt)
  let mut cw_paths : Array[Contour]? = None
  let mut has_paint = false
  for child in f.children[id] {
    if is_collapsed(collapsed, child) {
      continue
    }
    let kind = f.objects[child].kind
    if kind == 20 || kind == 24 {
      if kind == 20 && f.num(child, 40, 0) == 2 && cw_paths is None {
        cw_paths = Some(
          f.outline(
            id,
            identity(),
            inv_world,
            overrides,
            collapsed,
            path_sizes?,
            clockwise_turn=false,
            shape_inv=inv_world,
          ),
        )
      }
      if f.paint(
          child,
          id,
          paths,
          cw_paths?,
          stroke_space=(local_world, content_transform),
        )
        is Some(paint) {
        has_paint = true
        let target_paths = match paint.paths {
          Some(trimmed) => trimmed
          None => paths
        }
        if paint.width > 0.0 {
          let query = match paint.stroke_transform {
            Some(_) => local_world.apply(local_p)
            None => local_p
          }
          if point_in_stroke_contours(query, target_paths, paint.width) {
            return true
          }
        } else if point_in_contours(
            local_p,
            target_paths,
            paint.evenodd,
            primary=true,
          ) {
          return true
        }
      }
    }
  }
  // Invisible / paintless hitbox shapes still test their outline geometry.
  if !has_paint {
    return point_in_contours(local_p, paths, false, primary=true)
  }
  false
}

///|
/// Hit-test a LayoutComponent (409) against its solved local bounds [0,0,w,h]
/// and effective clip masks, matching `LayoutComponent::hitTestPoint`.
fn Frame::hit_layout_box(
  f : Frame,
  id : Int32,
  content_transform : Matrix,
  inherited_masks : Array[ClipPath],
  overrides : Map[Int32, Matrix],
  layout : LayoutSolution,
  world_pt : Point,
) -> Bool {
  let (bw, bh) = match layout.boxes.get(id) {
    Some((_, _, w, h)) => (w, h)
    None => (f.num(id, 7, 0.0), f.num(id, 8, 0.0))
  }
  if bw <= 0.0 || bh <= 0.0 {
    return false
  }
  let masks = f.ancestor_masks(
    id, content_transform, inherited_masks, overrides,
  )
  if !point_in_masks(world_pt, masks) {
    return false
  }
  let (local_world, _) = f.world_with(id, identity(), overrides)
  let draw_transform = content_transform.concat(local_world)
  let det = draw_transform.a * draw_transform.d -
    draw_transform.b * draw_transform.c
  if !det.is_finite() || det.abs() < 1.0e-12 {
    return false
  }
  let local_p = draw_transform.invert_or_identity().apply(world_pt)
  local_p.x >= 0.0 && local_p.x <= bw && local_p.y >= 0.0 && local_p.y <= bh
}

///|
/// The box a Text is hit-tested against: its layout slot, authored fixed size,
/// or estimated intrinsic bounds.
fn text_hit_box(
  f : Frame,
  id : Int32,
  layout : LayoutSolution,
  media~ : Media = empty_media(),
) -> (Double, Double) {
  match layout.text_slots.get(id) {
    Some((slot_w, slot_h, w_scale, h_scale)) => {
      let (est_w, est_h) = estimate_text_intrinsic(f, id, media~)
      let w = if (w_scale == 0 || w_scale == 1) && slot_w > 0.0 {
        slot_w
      } else {
        est_w
      }
      let h = if (h_scale == 0 || h_scale == 1) && slot_h > 0.0 {
        slot_h
      } else {
        est_h
      }
      (w, h)
    }
    None => {
      let sizing = f.num(id, 284, 0.0).to_int()
      let aw = f.num(id, 285, 0.0)
      let ah = f.num(id, 286, 0.0)
      let (est_w, est_h) = estimate_text_intrinsic(f, id, media~)
      let w = if sizing >= 1 && aw > 0.0 { aw } else { est_w }
      let h = if sizing >= 2 && ah > 0.0 { ah } else { est_h }
      (w, h)
    }
  }
}

///|
/// Hit-test a Text (134) node against its resolved box (layout slot, authored
/// fixed size, or estimated intrinsic bounds) and clip masks.
fn Frame::hit_text(
  f : Frame,
  id : Int32,
  content_transform : Matrix,
  inherited_masks : Array[ClipPath],
  overrides : Map[Int32, Matrix],
  layout : LayoutSolution,
  world_pt : Point,
  media~ : Media = empty_media(),
) -> Bool {
  let (tw, th) = text_hit_box(f, id, layout, media~)
  if tw <= 0.0 || th <= 0.0 {
    return false
  }
  let masks = f.ancestor_masks(
    id, content_transform, inherited_masks, overrides,
  )
  if !point_in_masks(world_pt, masks) {
    return false
  }
  let (local_world, _) = f.world_with(id, identity(), overrides)
  let draw_transform = content_transform.concat(local_world)
  let det = draw_transform.a * draw_transform.d -
    draw_transform.b * draw_transform.c
  if !det.is_finite() || det.abs() < 1.0e-12 {
    return false
  }
  let local_p = draw_transform.invert_or_identity().apply(world_pt)
  let ox = f.num(id, 366, 0.0)
  let oy = f.num(id, 367, 0.0)
  let left = -tw * ox
  let top = -th * oy
  local_p.x >= left &&
  local_p.x <= left + tw &&
  local_p.y >= top &&
  local_p.y <= top + th
}

///|
fn point_in_triangle_2d(p : Point, a : Point, b : Point, c : Point) -> Bool {
  let v0x = c.x - a.x
  let v0y = c.y - a.y
  let v1x = b.x - a.x
  let v1y = b.y - a.y
  let v2x = p.x - a.x
  let v2y = p.y - a.y
  let dot00 = v0x * v0x + v0y * v0y
  let dot01 = v0x * v1x + v0y * v1y
  let dot02 = v0x * v2x + v0y * v2y
  let dot11 = v1x * v1x + v1y * v1y
  let dot12 = v1x * v2x + v1y * v2y
  let denom = dot00 * dot11 - dot01 * dot01
  if !denom.is_finite() || denom.abs() < 1.0e-12 {
    return false
  }
  let inv = 1.0 / denom
  let u = (dot11 * dot02 - dot01 * dot12) * inv
  let v = (dot00 * dot12 - dot01 * dot02) * inv
  u >= 0.0 && v >= 0.0 && u + v <= 1.0
}

///|
fn point_in_mesh(
  to_content : Matrix,
  world_pt : Point,
  mesh : MeshDraw,
) -> Bool {
  let det = to_content.a * to_content.d - to_content.b * to_content.c
  if !det.is_finite() || det.abs() < 1.0e-12 {
    return false
  }
  let lp = to_content.invert_or_identity().apply(world_pt)
  let mut i = 0
  while i + 2 < mesh.triangles.length() {
    let p0 = mesh.positions[mesh.triangles[i]]
    let p1 = mesh.positions[mesh.triangles[i + 1]]
    let p2 = mesh.positions[mesh.triangles[i + 2]]
    if point_in_triangle_2d(
        lp,
        pt(p0[0], p0[1]),
        pt(p1[0], p1[1]),
        pt(p2[0], p2[1]),
      ) {
      return true
    }
    i += 3
  }
  false
}

///|
fn Frame::hit_image(
  f : Frame,
  id : Int32,
  content_transform : Matrix,
  inherited_masks : Array[ClipPath],
  overrides : Map[Int32, Matrix],
  media : Media,
  world_pt : Point,
  scale? : (Double, Double),
) -> Bool {
  let asset_id = f.int_prop(id, 206, -1)
  guard media.assets.get(asset_id) is Some(asset) && asset.info.image else {
    return false
  }
  let masks = f.ancestor_masks(
    id, content_transform, inherited_masks, overrides,
  )
  if !point_in_masks(world_pt, masks) {
    return false
  }
  match media.meshes.get(id) {
    Some(plan) =>
      match
        f.image_mesh(id, plan, media, content_transform, overrides, scale?) {
        Some((mesh, to_content)) => point_in_mesh(to_content, world_pt, mesh)
        None => false
      }
    None => {
      let w = asset.info.width
      let h = asset.info.height
      if w <= 0.0 || h <= 0.0 {
        return false
      }
      let (local_world, _) = f.world_with(id, identity(), overrides)
      let draw_transform = content_transform.concat(local_world)
      let det = draw_transform.a * draw_transform.d -
        draw_transform.b * draw_transform.c
      if !det.is_finite() || det.abs() < 1.0e-12 {
        return false
      }
      let lp = draw_transform.invert_or_identity().apply(world_pt)
      let left = -w * f.num(id, 380, 0.5)
      let top = -h * f.num(id, 381, 0.5)
      lp.x >= left && lp.x <= left + w && lp.y >= top && lp.y <= top + h
    }
  }
}

///|
fn capture_press_targets(machine : Machine?) -> Set[Int32] {
  let targets : Set[Int32] = Set([])
  if machine is Some(m) {
    for listener in m.listener_defs {
      if listener.phase == 1 &&
        listener.target >= 0 &&
        listener_has_type(listener, 2) {
        targets.insert(listener.target)
      }
    }
  }
  targets
}

///|
fn listener_matches_pointer(
  listener : ListenerDef,
  event_type : Int32,
  button : Int32,
  phase~ : Int32 = 0,
) -> Bool {
  if listener.phase != phase {
    return false
  }
  for tr in listener.triggers {
    if tr.kind == event_type {
      if pointer_type_has_button(event_type) {
        if tr.button == button {
          return true
        }
      } else {
        return true
      }
    }
  }
  false
}

///|
fn fire_pointer_listeners(
  board : Board,
  frame : Frame,
  machine : Machine,
  values : Array[Double],
  nested : Array[NestedInstance],
  source_path : String,
  target : Int32,
  event_type : Int32,
  button : Int32,
  store : VmStore,
  vm_context : Array[Int32],
  pointer_pos : Point?,
  queue : EventQueue,
  local_pending : Array[EventRecord],
  bubble_out : Array[EventRecord],
  prev_pos? : Point,
  world_overrides? : Map[Int32, Matrix],
  phase~ : Int32 = 0,
) -> Bool {
  let input_source = match pointer_pos {
    Some(p) =>
      match prev_pos {
        Some(prev) => SrcPointer(p, prev)
        None => SrcPointer(p, p)
      }
    None => SrcNone
  }
  let mut fired = false
  for listener in machine.listener_defs {
    if listener.target == target &&
      listener_matches_pointer(listener, event_type, button, phase~) {
      for act in listener.actions {
        if execute_listener_action(
            board,
            frame,
            machine,
            values,
            nested,
            source_path,
            act,
            store,
            vm_context,
            pointer_pos,
            queue,
            local_pending,
            bubble_out,
            input_source~,
            world_overrides?,
          ) {
          fired = true
        }
      }
    }
  }
  fired
}

///|
/// Why: before 7.5 an image contributed no hit area, even to a listener
/// attached to one of its ancestors.
fn Frame::hit_tests_kind(f : Frame, kind : Int32) -> Bool {
  match kind {
    3 | 409 | 134 => true
    100 => f.file_minor >= 5
    _ => false
  }
}

///|
fn hit_drawable_in_board(
  board : Board,
  frame : Frame,
  id : Int32,
  content_transform : Matrix,
  masks : Array[ClipPath],
  overrides : Map[Int32, Matrix],
  layout : LayoutSolution,
  collapsed : Array[Bool],
  world_pt : Point,
) -> Bool {
  match frame.objects[id].kind {
    3 =>
      frame.hit_shape(
        id,
        content_transform,
        masks,
        overrides,
        world_pt,
        collapsed,
        path_sizes=layout.path_sizes,
      )
    409 =>
      frame.hit_layout_box(
        id, content_transform, masks, overrides, layout, world_pt,
      )
    134 =>
      frame.hit_text(
        id,
        content_transform,
        masks,
        overrides,
        layout,
        world_pt,
        media=board.media,
      )
    100 =>
      frame.hit_image(
        id,
        content_transform,
        masks,
        overrides,
        board.media,
        world_pt,
        scale?=layout.image_scales.get(id),
      )
    _ => false
  }
}

///|
/// Collect matching ancestor targets for `id` in outer-to-inner order so
/// capture-phase listeners run ancestors before descendants, deduplicating
/// targets while preserving top-most hit order among equal depths.
fn record_capture_ancestors(
  f : Frame,
  id : Int32,
  capture_targets : Set[Int32],
  seen : Set[Int32],
  out : Array[(Int32, Int32, Int32)],
) -> Unit {
  let chain : Array[Int32] = []
  let mut at = id
  while at > 0 {
    if capture_targets.contains(at) && (at == id || f.objects[at].kind != 409) {
      chain.push(at)
    }
    at = int_field(f.objects[at], 5, 0)
  }
  for i = chain.length() - 1; i >= 0; i = i - 1 {
    let tid = chain[i]
    if !seen.contains(tid) {
      seen.insert(tid)
      out.push((scroll_node_depth(f.objects, tid), out.length(), tid))
    }
  }
}

///|
fn dispatch_pointer_artboard(
  board : Board,
  frame : Frame,
  machine : Machine?,
  values : Array[Double],
  pointer_state : PointerState,
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  parent_transform : Matrix,
  parent_masks : Array[ClipPath],
  is_root : Bool,
  origin_override : (Double, Double)?,
  source_path : String,
  world_pt : Point,
  action_kind : Int32,
  button : Int32,
  store : VmStore,
  vm_context : Array[Int32],
  queue : EventQueue,
  size_override? : (Double, Double),
  scrolls~ : Array[ScrollState] = [],
  scroll_bars~ : Array[ScrollBarState] = [],
  scroll_clock~ : Double = 0.0,
  text_inputs~ : Map[Int32, TextInputState] = Map([]),
  hit_text_input_node~ : Ref[Int32] = Ref(-1),
  lists~ : Array[ComponentListState] = [],
  lists_by_id~ : Map[Int32, Int32] = Map([]),
  parent_is_ltr~ : Bool = true,
  layout_anim~ : LayoutAnimState? = None,
  /// False inside the dragStart/dragEnd passes, which raise no further pass.
  synthetic~ : Bool = true,
  /// A mesh miss ends hover and blocks new contacts, but keeps an existing drag alive.
  missing~ : Bool = false,
  /// Global text styles of this artboard instance, whose machines may listen
  /// to the runs drawn with them.
  text_styles~ : TextStyles? = None,
) -> (Bool, Bool, Array[EventRecord], Bool) {
  // Returns (any_hit, any_fired, bubble_events_to_parent, any_opaque).
  let local_pending : Array[EventRecord] = []
  let bubble_out : Array[EventRecord] = []
  let collapsed = frame.compute_collapsed()
  let (w, h) = resolve_artboard_own_size(
    frame,
    is_root,
    size_override,
    nested,
    nested_by_id,
    collapsed,
    board.media,
    lists,
    lists_by_id,
    parent_is_ltr,
  )
  let (ox, oy) = match origin_override {
    Some(pair) => pair
    None => (frame.num(0, 11, 0), frame.num(0, 12, 0))
  }
  let bg_transform = if is_root {
    parent_transform
  } else {
    parent_transform.concat({ ..identity(), x: -ox * w, y: -oy * h, })
  }
  let content_transform = if is_root {
    parent_transform.concat({ ..identity(), x: ox * w, y: oy * h, })
  } else {
    parent_transform
  }
  let effective_masks = parent_masks.copy()
  if !is_root && w > 0.0 && h > 0.0 && frame.num(0, 196, 1) != 0 {
    effective_masks.push(clip_rect(w, h, bg_transform))
  }
  let layout = frame.solve_layout(
    w,
    h,
    nested,
    nested_by_id,
    collapsed~,
    media=board.media,
    scroll=scrolls,
    scroll_bars~,
    lists~,
    lists_by_id~,
    parent_is_ltr~,
    anim=layout_anim,
  )
  let (frame, overrides) = frame.solve_geometry(layout, collapsed, lists~)
  // Why: collapsing the artboard cancels every active gesture, including
  // scrolling and text selection. A miss on a group preserves a drag.
  let contents_collapsed = artboard_contents_collapsed(frame)
  if contents_collapsed {
    for _, st in text_inputs {
      st.dragging = false
    }
  }
  let (scroll_changed, scroll_suppressed) = handle_scroll_pointer(
    frame,
    scrolls,
    scroll_bars,
    nested,
    pointer_state,
    bg_transform,
    content_transform,
    effective_masks,
    overrides,
    layout,
    collapsed,
    w,
    h,
    world_pt,
    if contents_collapsed {
      1
    } else {
      action_kind
    },
    button,
    scroll_clock,
    lists~,
    lists_by_id~,
    missing~,
  )
  let capture_targets = if action_kind == 2 {
    capture_press_targets(machine)
  } else {
    Set([])
  }
  let hits = PointerHitIndex::new(machine, action_kind)
  let mut any_hit = false
  let mut any_fired = scroll_changed
  let mut any_opaque = false

  if action_kind == 2 {
    pointer_state.pressed.remove(button)
  }
  let drawables = frame.ordered_drawables(board.order)
  // Capture-phase pointer down runs ancestor-first on this board (outermost
  // scope before inner targets, respecting top-most opaque occlusion) before
  // descending into nested artboards or list rows.
  // Why: a capture listener off a nested mesh only sees the pointer leave,
  // as under an opaque hit drawn above it.
  if action_kind == 2 &&
    !missing &&
    !capture_targets.is_empty() &&
    !contents_collapsed &&
    machine is Some(m) {
    let cap_seen : Set[Int32] = Set([])
    let cap_ordered : Array[(Int32, Int32, Int32)] = []
    let bg_p_cap = bg_transform.invert_or_identity().apply(world_pt)
    let content_p_cap = content_transform.invert_or_identity().apply(world_pt)
    if capture_targets.contains(0) &&
      w > 0.0 &&
      h > 0.0 &&
      point_in_masks(world_pt, effective_masks) &&
      bg_p_cap.x >= 0.0 &&
      bg_p_cap.x <= w &&
      bg_p_cap.y >= 0.0 &&
      bg_p_cap.y <= h {
      cap_seen.insert(0)
      cap_ordered.push((0, 0, 0))
    }
    let mut cap_occluded = false
    for i = drawables.length() - 1; i >= 0; i = i - 1 {
      if cap_occluded {
        break
      }
      let id = drawables[i]
      if is_collapsed(collapsed, id) ||
        layout.hidden.contains(id) ||
        frame.is_hidden_in_chain(id) {
        continue
      }
      let kind = frame.objects[id].kind
      if !frame.hit_tests_kind(kind) {
        continue
      }
      let masks = frame.layout_masks(
        id, content_transform, effective_masks, overrides, layout,
      )
      if hit_drawable_in_board(
          board, frame, id, content_transform, masks, overrides, layout, collapsed,
          world_pt,
        ) {
        record_capture_ancestors(
          frame, id, capture_targets, cap_seen, cap_ordered,
        )
        if kind == 134 {
          for child in frame.children[id] {
            if frame.objects[child].kind == 135 &&
              capture_targets.contains(child) &&
              !cap_seen.contains(child) {
              cap_seen.insert(child)
              cap_ordered.push(
                (
                  scroll_node_depth(frame.objects, child),
                  cap_ordered.length(),
                  child,
                ),
              )
            }
          }
        }
        if (frame.int_prop(id, 129, 0) & 8) != 0 {
          cap_occluded = true
        }
      }
    }
    cap_ordered.sort_by(fn(a, b) {
      let c = a.0.compare(b.0)
      if c != 0 {
        c
      } else {
        a.1.compare(b.1)
      }
    })
    for entry in cap_ordered {
      let cap_id = entry.2
      any_hit = true
      if fire_pointer_listeners(
          board,
          frame,
          m,
          values,
          nested,
          source_path,
          cap_id,
          2,
          button,
          store,
          vm_context,
          Some(content_p_cap),
          queue,
          local_pending,
          bubble_out,
          prev_pos?=pointer_state.target_prev_pos.get(cap_id),
          world_overrides=overrides,
          phase=1,
        ) {
        any_fired = true
      }
    }
    if !cap_seen.is_empty() {
      let existing = match pointer_state.pressed.get(button) {
        Some(s) => s
        None => Set([])
      }
      for cap_id in cap_seen {
        existing.insert(cap_id)
      }
      pointer_state.pressed[button] = existing
    }
  }
  let hosted : Array[NestedInstance] = []
  let style_hits : Set[Int32] = Set([])
  let record_hit = fn(id : Int32, hit : Bool) -> Unit {
    hits.record(frame, id, hit)
    if frame.objects[id].kind == 134 {
      for child in frame.children[id] {
        if frame.objects[child].kind == 135 {
          hits.record(frame, child, hit, standalone=true)
        }
      }
    }
  }
  for i = drawables.length() - 1; i >= 0; i = i - 1 {
    let id = drawables[i]
    let visible = !is_collapsed(collapsed, id) &&
      !layout.hidden.contains(id) &&
      !frame.is_hidden_in_chain(id)
    let kind = frame.objects[id].kind
    if !visible {
      record_hit(id, false)
      continue
    }
    let masks = frame.layout_masks(
      id, content_transform, effective_masks, overrides, layout,
    )
    if frame.hit_tests_kind(kind) {
      let hit = action_kind != 1 &&
        !contents_collapsed &&
        hit_drawable_in_board(
          board, frame, id, content_transform, masks, overrides, layout, collapsed,
          world_pt,
        )
      if hit && !missing {
        any_hit = true
        if (frame.int_prop(id, 129, 0) & 8) != 0 {
          any_opaque = true
        }
      }
      record_hit(id, hit)
      if hit &&
        !missing &&
        action_kind != 1 &&
        kind == 134 &&
        text_styles is Some(ts) &&
        ts.listens {
        collect_text_run_hits(
          frame, id, content_transform, overrides, layout, world_pt, style_hits,
        )
      }
    } else if kind == 569 {
      let mut ti_hit = false
      if !contents_collapsed {
        if action_kind == 2 && button == 0 && !missing {
          if frame.hit_text_input(
              id, content_transform, effective_masks, overrides, layout, world_pt,
            )
            is Some((local_p, bw, bh)) {
            ti_hit = true
            any_hit = true
            // A drag on the artboard hosting this one turned its pointers off.
            if !pointer_state.disabled {
              if text_inputs.get(id) is Some(st) {
                st.move_cursor_to_local(
                  frame,
                  id,
                  local_p.x,
                  local_p.y,
                  false,
                  bw,
                  bh,
                )
                st.dragging = true
                any_fired = true
              }
              if queue.focus.node_by_target.get((queue.focus.active_scope, id))
                is Some(nid) {
                hit_text_input_node.val = nid
                queue.focus.set_focus(nid)
              }
            }
          }
        } else if action_kind == 4 {
          if !pointer_state.disabled &&
            text_inputs.get(id) is Some(st) &&
            st.dragging {
            if frame.text_input_world_to_local(
                id, content_transform, overrides, layout, world_pt, true,
              )
              is Some((local_p, bw, bh)) {
              st.move_cursor_to_local(
                frame,
                id,
                local_p.x,
                local_p.y,
                true,
                bw,
                bh,
              )
              any_fired = true
            }
          }
        } else if action_kind == 3 || action_kind == 1 {
          if text_inputs.get(id) is Some(st) && st.dragging {
            st.dragging = false
          }
        }
      }
      record_hit(id, ti_hit)
    } else if kind == 92 || kind == 451 || kind == 452 {
      guard nested_by_id.get(id) is Some(idx) else { continue }
      if !any_opaque {
        hosted.push(nested[idx])
      }
      let inst = nested[idx]
      let (nested_world, _) = frame.world_with(id, content_transform, overrides)
      let child_masks = frame.ancestor_masks(
        id, content_transform, masks, overrides,
      )
      let (child_transform, child_origin, child_size) = resolve_nested_host_transform(
        frame, id, inst, nested_world, layout,
      )
      // Why: a mesh moves what the artboard draws, not what clips it. The
      // host's clips are tested where the pointer is, before going in; the
      // artboard's own stay around its undeformed content.
      let (pointer, miss, nested_masks) = match
        frame.nested_pointer(
          id,
          inst,
          board.media,
          content_transform,
          overrides,
          child_size,
          child_origin,
          world_pt,
        ) {
        Direct => (world_pt, false, child_masks)
        ThroughMesh(position~, inside~, ..) => {
          let outside = !inside || !point_in_masks(world_pt, child_masks)
          (child_transform.apply(position), outside, [])
        }
        // The undeformed position keeps a drag moving.
        Undrawn => (world_pt, true, [])
      }
      let child_path = join_source_path(source_path, nested_path_label(inst))
      let mut child_sm : Machine? = None
      let mut child_vals : Array[Double] = []
      for anim in inst.animations {
        if anim.runtime is Machine(sm) {
          child_sm = Some(sm.machine)
          child_vals = sm.values
          break
        }
      }
      let child_ctx = inst.effective_vm_context(store, vm_context)
      let prev_scope = queue.focus.active_scope
      queue.focus.active_scope = inst.focus_scope_id
      let (c_hit, c_fired, c_bubble, c_opaque) = dispatch_pointer_artboard(
        inst.board,
        inst.frame,
        child_sm,
        child_vals,
        inst.pointer_state,
        inst.nested,
        inst.nested_by_id,
        child_transform,
        nested_masks,
        false,
        child_origin,
        child_path,
        pointer,
        // Why: children must still receive an exit to clear their hover.
        if contents_collapsed && action_kind != 1 {
          1
        } else {
          action_kind
        },
        if contents_collapsed && action_kind != 1 {
          0
        } else {
          button
        },
        store,
        child_ctx,
        queue,
        size_override?=child_size,
        scrolls=inst.scrolls,
        scroll_bars=inst.scroll_bars,
        scroll_clock~,
        text_inputs=inst.text_inputs,
        hit_text_input_node~,
        lists=inst.lists,
        lists_by_id=inst.lists_by_id,
        layout_anim=inst.active_layout_anim(),
        text_styles=Some(inst.text_styles),
        missing=missing || miss,
      )
      queue.focus.active_scope = prev_scope
      if c_hit {
        any_hit = true
      }
      record_hit(id, c_hit && !contents_collapsed)
      if c_fired {
        any_fired = true
      }
      if c_opaque {
        any_opaque = true
      }
      if !c_bubble.is_empty() && machine is Some(m) {
        if notify_event_listeners(
            board,
            frame,
            m,
            values,
            nested,
            source_path,
            c_bubble,
            inst.spec.id,
            store,
            vm_context,
            queue,
            local_pending,
            bubble_out,
          ) {
          any_fired = true
        }
      }
    } else if kind == 559 {
      guard lists_by_id.get(id) is Some(lidx) else { continue }
      if !any_opaque {
        for row in lists[lidx].rows {
          if row is Some(item) {
            hosted.push(item.inst)
          }
        }
      }
      let list_state = lists[lidx]
      if list_state.rows.is_empty() {
        record_hit(id, false)
        continue
      }
      let mut list_hit = false
      let (list_world, _) = frame.world_with(id, content_transform, overrides)
      let list_masks = frame.ancestor_masks(
        id, content_transform, masks, overrides,
      )
      let list_label = if list_state.spec.name != "" {
        list_state.spec.name
      } else {
        "list#" + id.to_string()
      }
      let order = ordered_list_row_indices(list_state, Some(store))
      let mut running_can_hit = true
      for k = order.length() - 1; k >= 0; k = k - 1 {
        let row_idx = order[k]
        guard list_state.rows[row_idx] is Some(row) else { continue }
        if layout.list_row_hidden.contains((id, row_idx)) {
          continue
        }
        let inst = row.inst
        let (child_transform, child_size, row_ltr) = resolve_list_row_transform(
          id, row_idx, inst, list_world, layout,
        )
        let row_path = join_source_path(
          source_path,
          list_label + "[" + row_idx.to_string() + "]",
        )
        let mut child_sm : Machine? = None
        let mut child_vals : Array[Double] = []
        for anim in inst.animations {
          if anim.runtime is Machine(sm) {
            child_sm = Some(sm.machine)
            child_vals = sm.values
            break
          }
        }
        let child_ctx = inst.effective_vm_context(store, vm_context)
        let effective_action = if running_can_hit && !contents_collapsed {
          action_kind
        } else {
          1
        }
        if !running_can_hit && action_kind == 3 {
          inst.pointer_state.pressed.remove(button)
        }
        let prev_scope = queue.focus.active_scope
        queue.focus.active_scope = inst.focus_scope_id
        let (c_hit, c_fired, c_bubble, c_opaque) = dispatch_pointer_artboard(
          inst.board,
          inst.frame,
          child_sm,
          child_vals,
          inst.pointer_state,
          inst.nested,
          inst.nested_by_id,
          child_transform,
          list_masks,
          false,
          None,
          row_path,
          world_pt,
          effective_action,
          button,
          store,
          child_ctx,
          queue,
          size_override?=child_size,
          scrolls=inst.scrolls,
          scroll_bars=inst.scroll_bars,
          scroll_clock~,
          text_inputs=inst.text_inputs,
          hit_text_input_node~,
          lists=inst.lists,
          lists_by_id=inst.lists_by_id,
          parent_is_ltr=row_ltr,
          layout_anim=inst.active_layout_anim(),
          text_styles=Some(inst.text_styles),
          missing~,
        )
        queue.focus.active_scope = prev_scope
        if running_can_hit && c_hit {
          any_hit = true
          list_hit = true
        }
        if c_fired {
          any_fired = true
        }
        if running_can_hit && c_opaque {
          any_opaque = true
          running_can_hit = false
        }
        if !c_bubble.is_empty() && machine is Some(m) {
          if notify_event_listeners(
              board, frame, m, values, nested, source_path, c_bubble, id, store,
              vm_context, queue, local_pending, bubble_out,
            ) {
            any_fired = true
          }
        }
      }
      record_hit(id, list_hit)
    }
  }

  // Check artboard bounds for target 0 listeners and nested bounds hits.
  let mut inside = false
  let bg_p_opt = match invert_matrix(bg_transform) {
    Some(inv) => Some(inv.apply(world_pt))
    None => None
  }
  if action_kind != 1 &&
    !contents_collapsed &&
    w > 0.0 &&
    h > 0.0 &&
    point_in_masks(world_pt, effective_masks) {
    if bg_p_opt is Some(bg_p) &&
      bg_p.x >= 0.0 &&
      bg_p.x <= w &&
      bg_p.y >= 0.0 &&
      bg_p.y <= h {
      inside = true
      if !missing {
        any_hit = true
      }
    }
  }

  let content_p_opt = match invert_matrix(content_transform) {
    Some(inv) => Some(inv.apply(world_pt))
    None => None
  }
  // Style machines listening to runs draw with their Text, so they take this
  // event here, before the artboard's own listeners.
  if text_styles is Some(ts) && ts.listens && content_p_opt is Some(style_p) {
    let style_action = if contents_collapsed && action_kind != 1 {
      1
    } else {
      action_kind
    }
    if ts.dispatch_pointer(
        style_hits, style_p, style_action, button, overrides, vm_context, store,
        queue, source_path, bubble_out,
      ) {
      any_fired = true
    }
  }
  if machine is Some(m) && content_p_opt is Some(content_p) {
    hits.record(frame, 0, inside, standalone=true)
    let mut starts = 0
    let mut ended = false
    let expand_pass = fn(kind : Int32, drag_button : Int32) -> Unit {
      if !synthetic {
        return
      }
      if kind == 9 {
        if starts >= MAX_DRAG_START_PASSES {
          return
        }
        if starts == 0 {
          for inst in hosted {
            set_pointer_groups_tree(
              inst.pointer_state,
              inst.nested,
              false,
              lists=inst.lists,
            )
          }
        }
        starts += 1
      } else {
        if ended {
          return
        }
        ended = true
        set_pointer_groups_tree(pointer_state, nested, true, lists~)
      }
      // Why: all drag phases use this event's geometry. Re-enter only the
      // listener pass so a second start cannot move the scroll or text caret.
      if dispatch_pointer_groups(
          board,
          frame,
          m,
          values,
          nested,
          pointer_state,
          source_path,
          hits.motion,
          content_p,
          kind,
          drag_button,
          None,
          false,
          contents_collapsed,
          overrides,
          store,
          vm_context,
          queue,
          [],
          bubble_out,
          fn(_, _) { () },
          missing~,
        ) {
        any_fired = true
      }
      if kind == 10 {
        // A final move refreshes the hover of re-enabled descendants.
        let (pass_hit, pass_fired, pass_bubble, _) = dispatch_pointer_artboard(
          board,
          frame,
          machine,
          values,
          pointer_state,
          nested,
          nested_by_id,
          parent_transform,
          parent_masks,
          is_root,
          origin_override,
          source_path,
          world_pt,
          4,
          0,
          store,
          vm_context,
          queue,
          size_override?,
          scrolls~,
          scroll_bars~,
          scroll_clock~,
          text_inputs~,
          hit_text_input_node~,
          lists~,
          lists_by_id~,
          parent_is_ltr~,
          layout_anim~,
          synthetic=false,
          text_styles~,
          missing~,
        )
        any_hit = any_hit || pass_hit
        any_fired = any_fired || pass_fired
        bubble_out.append(pass_bubble)
      }
    }
    // Presses are tracked per button: a click needs the same button down
    // and up, and another button's release never ends a held press.
    let pressed : Set[Int32]? = match action_kind {
      2 => {
        if !pointer_state.disabled && !missing {
          let held = match pointer_state.pressed.get(button) {
            Some(existing) => existing
            None => Set([])
          }
          for cur in hits.regular.hovered {
            held.insert(cur)
          }
          pointer_state.pressed[button] = held
        }
        None
      }
      3 =>
        match pointer_state.pressed.get(button) {
          Some(held) => {
            pointer_state.pressed.remove(button)
            Some(held)
          }
          None => None
        }
      // A pointer that left is forgotten, press included.
      1 => {
        pointer_state.pressed.clear()
        None
      }
      _ => None
    }
    if dispatch_pointer_groups(
        board,
        frame,
        m,
        values,
        nested,
        pointer_state,
        source_path,
        hits.regular,
        content_p,
        action_kind,
        button,
        pressed,
        scroll_suppressed,
        contents_collapsed,
        overrides,
        store,
        vm_context,
        queue,
        local_pending,
        bubble_out,
        expand_pass,
        missing~,
      ) {
      any_fired = true
    }
  }
  (any_hit, any_fired, bubble_out, any_opaque)
}

///|
/// Resolve a slash-separated nested artboard path (e.g. `"CircleOuter/CircleInner"`).
fn resolve_nested_path(
  root_frame : Frame,
  root_nested : Array[NestedInstance],
  path : String,
) -> (Frame, NestedInstance)? {
  if path == "" {
    return None
  }
  let mut cur_frame = root_frame
  let mut cur_list = root_nested
  let mut found : (Frame, NestedInstance)? = None
  for part_view in path.split("/") {
    let segment = part_view.to_owned()
    let mut matched : NestedInstance? = None
    for inst in cur_list {
      if inst.name == segment {
        matched = Some(inst)
        break
      }
    }
    guard matched is Some(inst) else { return None }
    found = Some((cur_frame, inst))
    cur_frame = inst.frame
    cur_list = inst.nested
  }
  found
}
