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
/// Unified invocation payload passed to `MachineContext::run` so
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
priv struct InputAction {
  kind : Int32
  input : Int32
  nested_input : Int32
  value : Double
}

///|
priv enum ListenerAction {
  Input(InputAction)
  Align(Int32, Bool)
  Report(Int32)
  ChangeModel(BindableSpec?, UInt32, UInt32)
  Focus(Int32)
  Request(PendingFocusKind)
}

///|
priv struct TimedAction {
  occurs : Int32
  action : ListenerAction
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
  actions : Array[ListenerAction]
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
#derive(Default)
priv struct HeldEvents {
  events : Array[EventRecord]
  /// The clock step they were held in.
  mut step : UInt64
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
#derive(Default)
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
    guard obj.kind is (128 | 131 | 407) else { continue }
    let props : Array[CustomPropSpec] = []
    for child_id in children[id] {
      let child = objects[child_id]
      if child.kind is (127 | 129 | 130) {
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
fn EventPass::report(
  self : EventPass,
  event_id : Int32,
  delay : Double,
) -> Unit {
  let { board, frame, source_path, local_pending, bubble_out, .. } = self
  guard self.queue is Some(queue) && board.events.get(event_id) is Some(spec) else {
    return
  }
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
  guard !held.events.is_empty() else { return }
  guard flush || (store.ease_clock.live() && held.step != store.ease_clock.step) else {
    return
  }
  local_pending.append(held.events)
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
          if inp.id == trigger_id &&
            inp.kind == 122 &&
            sm.machine.inputs.get(inp.input_id) is Some(info) &&
            info.kind == "trigger" {
            sm.values[inp.input_id] = 1.0
            return true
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
  action : InputAction,
) -> Bool {
  for inst in nested {
    for anim in inst.animations {
      guard anim.runtime is Machine(sm) else { continue }
      for inp in anim.spec.inputs {
        guard inp.id == action.nested_input else { continue }
        guard sm.machine.inputs.get(inp.input_id) is Some(info) else {
          return false
        }
        sm.values[inp.input_id] = match (action.kind, inp.kind, info.kind) {
          (115, 122, "trigger") => 1.0
          (117, 123, "boolean") => {
            let next = boolean_input_value(action, frame.num(inp.id, 238, 0))
            frame.pose[(inp.id, 238)] = @rive.Flag(next != 0)
            next
          }
          (118, 124, "number") => {
            frame.pose[(inp.id, 239)] = @rive.Float32(action.value)
            action.value
          }
          _ => return false
        }
        return true
      }
    }
  }
  false
}

///|
fn boolean_input_value(action : InputAction, old : Double) -> Double {
  let enabled = if action.value > 1.0 {
    old == 0.0
  } else {
    action.value != 0.0
  }
  if enabled {
    1.0
  } else {
    0.0
  }
}

///|
fn MachineContext::run(
  self : MachineContext,
  action : ListenerAction,
  source : InputSource,
  world_overrides? : Map[Int32, Matrix],
) -> Bool {
  guard self.events.queue is Some(queue) else { return false }
  let { instance, events, .. } = self
  let frame = events.frame
  match action {
    Align(target, preserve) =>
      apply_listener_align_target(
        frame, target, preserve, source, world_overrides,
      )
    Report(id) => {
      events.report(id, 0.0)
      true
    }
    ChangeModel(Some(b), value, index) =>
      execute_vm_listener_change(
        b,
        value,
        self.store,
        self.vm_context,
        index,
        source,
      )
    ChangeModel(None, _, _) => false
    Focus(target) => {
      let focus = queue.focus
      guard focus.node_by_target.get((focus.active_scope, target)) is Some(id) else {
        return false
      }
      focus.request_focus(id)
      true
    }
    Request(request) => {
      queue.focus.request_pending(request)
      true
    }
    Input(change) => {
      if change.nested_input >= 0 {
        return apply_nested_input_action(frame, events.nested, change)
      }
      let index = change.input
      guard instance.machine.inputs.get(index) is Some(info) else {
        return false
      }
      instance.values[index] = match (change.kind, info.kind) {
        (115, "trigger") => 1.0
        (117, "boolean") => boolean_input_value(change, instance.values[index])
        (118, "number") => change.value
        _ => return false
      }
      true
    }
  }
}

///|
fn MachineContext::fire(
  self : MachineContext,
  occurs : Int32,
  fire_actions : Array[FireAction],
  listener_actions : Array[TimedAction],
) -> Unit {
  let { events, store, vm_context, .. } = self
  guard events.queue is Some(queue) else { return }
  let held = self.instance.held_events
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
    guard fa.occurs == occurs else { continue }
    if fa.kind == 169 {
      events.report(fa.event_id, 0.0)
    } else if fa.kind == 614 && !fa.vm_path.is_empty() {
      let fa_flags = if fa.vm_path_relative { 16 } else { 0 }
      if store.resolve_bind_path(vm_context, fa.vm_path, fa_flags)
        is Some((inst_id, prop_idx)) {
        store.fire_trigger_cell(inst_id, prop_idx)
      }
    }
  }
  for act in listener_actions {
    if act.occurs == occurs {
      ignore(self.run(act.action, SrcNone))
    }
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
fn EventPass::report_range(
  self : EventPass,
  span : ClipSpan,
  tracks : Array[@rive.CallbackTrack],
  seconds_from : Float,
  seconds_to : Float,
  forward : Bool,
  from_pong : Bool,
) -> Unit {
  let { frame, nested, .. } = self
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
        self.report(track.target, delay)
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
fn EventPass::advance_clip(
  self : EventPass,
  clock : ClipClock,
  clip_index : Int32,
  dt : Double,
  speed_mult : Double,
  nested_simple~ : Bool = false,
) -> Unit {
  let board = self.board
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
    if self.queue is Some(_) && !tracks.is_empty() {
      self.report_range(span, tracks, from, to, forward, reflected)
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
  guard listener.phase == 0 else { return false }
  if source_nested_id >= 0 {
    guard listener.target == source_nested_id else { return false }
  } else if listener.target > 0 && !board.events.contains(listener.target) {
    // A self listener can target the artboard or an Event component.
    return false
  }
  listener.triggers.any(tr => tr.kind == 5 && tr.event_id == event_id)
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
// nested artboards. Uses the exact transforms and outlines of `Scene::draw`.
fn flatten_contour(c : Contour) -> Array[Point] {
  let pts : Array[Point] = []
  guard c.start() is Some(start) else { return pts }
  pts.push(start)
  ignore(
    c.walk(start, (from, seg, to) => {
      if seg.length() == 2 {
        pts.push(to)
      } else {
        let c1 = pt(seg[0], seg[1])
        let c2 = pt(seg[2], seg[3])
        // Why: slicing can stretch a short curve over the full artboard.
        let steps = cubic_segments(from, c1, c2, to, tolerance=0.0625).max(12)
        for s in 1..<=steps {
          pts.push(
            eval_cubic_point(
              from,
              c1,
              c2,
              to,
              s.to_double() / steps.to_double(),
            ),
          )
        }
      }
      true
    }),
  )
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
        guard primary else { return true }
        // Why: edge tolerance cannot extend a primary shape outside its
        // bounds. The native renderer checks the bounds before the path.
        let box : LocalAabb = Default::default()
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
  masks.all(mask => point_in_contours(p, mask.paths, mask.evenodd))
}

///|
fn HitTest::hit_shape(self : HitTest, id : Int32) -> Bool {
  let { frame: f, content_transform, overrides, collapsed, layout, .. } = self.setup
  let world_pt = self.world_pt
  let (local_world, _) = f.world_with(id, identity(), overrides)
  let inv_world = local_world.invert_or_identity()
  let paths = f.outline(
    id,
    identity(),
    inv_world,
    overrides,
    collapsed,
    path_sizes=layout.path_sizes,
  )
  guard !paths.is_empty() else { return false }
  guard point_in_masks(world_pt, self.masks(id)) else { return false }
  guard transform_point(content_transform.concat(local_world), world_pt)
    is Some(local_p) else {
    return false
  }
  let mut has_paint = false
  let hit = f.visit_shape_paints(
    id,
    paths,
    inv_world,
    overrides,
    collapsed,
    (local_world, content_transform),
    paint => {
      has_paint = true
      let outline = paint.paths.unwrap_or(paths)
      if paint.width > 0 {
        let query = if paint.stroke_transform is Some(_) {
          local_world.apply(local_p)
        } else {
          local_p
        }
        point_in_stroke_contours(query, outline, paint.width)
      } else {
        point_in_contours(local_p, outline, paint.evenodd, primary=true)
      }
    },
    path_sizes=layout.path_sizes,
  )
  // Why: a shape without paint can still serve as an invisible hit area.
  hit || (!has_paint && point_in_contours(local_p, paths, false, primary=true))
}

///|
/// The box a Text is hit-tested against: its layout slot, authored fixed size,
/// or estimated intrinsic bounds.
fn text_hit_box(
  f : Frame,
  id : Int32,
  layout : LayoutSolution,
  media~ : Media = Default::default(),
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
fn HitTest::hit_text(self : HitTest, id : Int32) -> Bool {
  let { frame, layout, scene, .. } = self.setup
  let (w, h) = text_hit_box(frame, id, layout, media=scene.media)
  guard w > 0 &&
    h > 0 &&
    point_in_masks(self.world_pt, self.masks(id)) &&
    self.node_space(id) is Some(p) else {
    return false
  }
  p.in_box(
    w,
    h,
    left=-w * frame.num(id, 366, 0),
    top=-h * frame.num(id, 367, 0),
  )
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
  guard transform_point(to_content, world_pt) is Some(lp) else { return false }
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
fn HitTest::hit_image(self : HitTest, id : Int32) -> Bool {
  let { frame: f, content_transform, overrides, scene, layout, .. } = self.setup
  let media = scene.media
  let asset_id = f.int_prop(id, 206, -1)
  guard media.assets.get(asset_id) is Some(asset) &&
    asset.info.image &&
    point_in_masks(self.world_pt, self.masks(id)) else {
    return false
  }
  if media.meshes.get(id) is Some(plan) {
    guard f.image_mesh(
        id,
        plan,
        media,
        content_transform,
        overrides,
        scale?=layout.image_scales.get(id),
      )
      is Some((mesh, to_content)) else {
      return false
    }
    return point_in_mesh(to_content, self.world_pt, mesh)
  }
  let { width: w, height: h, .. } = asset.info
  guard w > 0 && h > 0 && self.node_space(id) is Some(p) else { return false }
  p.in_box(w, h, left=-w * f.num(id, 380, 0.5), top=-h * f.num(id, 381, 0.5))
}

///|
fn MachineContext::fire_pointer(
  ctx : MachineContext,
  target : Int32,
  event_type : Int32,
  button : Int32,
  pointer_pos : Point?,
  prev_pos? : Point,
  world_overrides? : Map[Int32, Matrix],
  phase~ : Int32 = 0,
) -> Bool {
  let source = match pointer_pos {
    Some(p) => SrcPointer(p, prev_pos.unwrap_or(p))
    None => SrcNone
  }
  let mut fired = false
  for listener in ctx.instance.machine.listener_defs {
    if listener.target == target &&
      listener.phase == phase &&
      listener_has_type_button(listener, event_type, button) &&
      ctx.run_actions(listener.actions, source~, world_overrides?) {
      fired = true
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
fn HitTest::drawable(self : HitTest, id : Int32) -> Bool {
  match self.setup.frame.objects[id].kind {
    3 => self.hit_shape(id)
    409 => self.box_hit(id)
    134 => self.hit_text(id)
    100 => self.hit_image(id)
    _ => false
  }
}

///|
/// Collect matching ancestor targets for `id` in outer-to-inner order so
/// capture-phase listeners run ancestors before descendants, deduplicating
/// targets while preserving top-most hit order among equal depths.
#locals(visit)
fn Frame::hit_runs(frame : Frame, id : Int32, visit : (Int32) -> Unit) -> Unit {
  guard frame.objects[id].kind == 134 else { return }
  for child in frame.children[id] {
    if frame.objects[child].kind == 135 {
      visit(child)
    }
  }
}

///|
/// A press is captured ancestor-first. Stable depth sorting preserves the
/// order of equally deep hits, up to the first opaque drawable.
fn HitTest::capture_down(
  self : HitTest,
  ctx : MachineContext,
  drawables : Array[Int32],
  button : Int32,
  result : PointerResult,
) -> Unit {
  let targets = ctx.instance.machine.pointers.capture
  guard !targets.is_empty() else { return }
  let { frame, layout, collapsed, content_transform, overrides, scene, .. } = self.setup
  let seen : Set[Int32] = Set([])
  let ordered : Array[(Int32, Int32)] = []
  fn record(id : Int32) -> Unit {
    if targets.contains(id) && !seen.contains(id) {
      seen.insert(id)
      ordered.push((scroll_node_depth(frame.objects, id), id))
    }
  }
  if targets.contains(0) && self.box_hit(0) {
    record(0)
  }
  for id in drawables.rev_iter() {
    if node_hidden_in_artboard(frame, layout, collapsed, id) {
      continue
    }
    guard frame.hit_tests_kind(frame.objects[id].kind) && self.drawable(id) else {
      continue
    }
    frame.pointer_targets(id, false, record)
    frame.hit_runs(id, record)
    if (frame.int_prop(id, 129, 0) & 8) != 0 {
      break
    }
  }
  guard !ordered.is_empty() else { return }
  result.hit = true
  let state = scene.pointer_state
  let point = content_transform.invert_or_identity().apply(self.world_pt)
  ordered.mut_view().stable_sort_by((a, b) => a.0.compare(b.0))
  for (_, id) in ordered {
    if ctx.fire_pointer(
        id,
        2,
        button,
        Some(point),
        prev_pos?=state.target_prev_pos.get(id),
        world_overrides=overrides,
        phase=1,
      ) {
      result.fired = true
    }
  }
  let held = state.pressed.get_or_init(button, () => Set([]))
  for id in seen {
    held.insert(id)
  }
}

///|
priv struct PointerDispatch {
  world_pt : Point
  action_kind : Int32
  button : Int32
  /// A mesh miss ends hover and blocks new contacts but keeps a drag alive.
  missing : Bool
  scroll_clock : Double
  hit_text_input_node : Ref[Int32]
}

///|
#derive(Default)
priv struct PointerResult {
  mut hit : Bool
  mut fired : Bool
  mut opaque_hit : Bool
  events : Array[EventRecord]
}

///|
/// Rows behind an opaque hit can still fire exits and report events.
fn PointerResult::receive(
  self : PointerResult,
  child : PointerResult,
  listener : MachineContext?,
  host : Int32,
  can_hit~ : Bool = true,
) -> Unit {
  if can_hit {
    self.hit = self.hit || child.hit
    self.opaque_hit = self.opaque_hit || child.opaque_hit
  }
  if listener is Some(ctx) && ctx.notify(child.events, host) {
    self.fired = true
  }
  self.fired = self.fired || child.fired
}

///|
/// Only a press counts as a hit. An existing selection can keep moving
/// outside the field, unless an ancestor drag has disabled its group.
fn HitTest::text_pointer(
  self : HitTest,
  id : Int32,
  event : PointerDispatch,
  focus : FocusManager,
  result : PointerResult,
) -> Bool {
  let { frame, scene, .. } = self.setup
  let disabled = scene.pointer_state.disabled
  let state = scene.text_inputs.get(id)
  match event.action_kind {
    2 if event.button == 0 && !event.missing => {
      guard self.text_input_position(id, drag=false) is Some((point, box)) else {
        return false
      }
      result.hit = true
      guard !disabled else { return true }
      if state is Some(st) {
        st.move_cursor_to_local(frame, id, point, box, false)
        st.dragging = true
        result.fired = true
      }
      if focus.node_by_target.get((focus.active_scope, id)) is Some(nid) {
        event.hit_text_input_node.val = nid
        focus.set_focus(nid)
      }
      true
    }
    4 => {
      if !disabled &&
        state is Some(st) &&
        st.dragging &&
        self.text_input_position(id, drag=true) is Some((point, box)) {
        st.move_cursor_to_local(frame, id, point, box, true)
        result.fired = true
      }
      false
    }
    1 | 3 => {
      if state is Some(st) {
        st.dragging = false
      }
      false
    }
    _ => false
  }
}

///|
fn InputScope::dispatch_pointer(
  scope : InputScope,
  event : PointerDispatch,
  place : Placement,
  parent_masks : Array[ClipPath],
  /// A final hover refresh cannot start another drag pass on this board.
  synthetic~ : Bool = true,
) -> PointerResult {
  let { store, queue, board, path: source_path, scene, .. } = scope
  let { world_pt, action_kind, button, missing, scroll_clock, .. } = event
  let {
    pointer_state,
    text_styles,
    nested,
    nested_by_id,
    lists,
    lists_by_id,
    text_inputs,
    ..
  } = scene
  let setup = scene.setup(place)
  let hit_test = setup.hit_test(parent_masks, world_pt)
  let {
    frame,
    layout,
    overrides,
    collapsed,
    w,
    h,
    bg_transform,
    content_transform,
    ..
  } = setup
  let result : PointerResult = Default::default()
  let active = scope.scene.machines.get(0)
  let machine = active.map(sm => sm.machine)
  let listener = active.map(sm => {
    scope.listener(sm, frame~, bubble_out=result.events)
  })
  let effective_masks = hit_test.effective_masks
  // Why: collapsing the artboard cancels every active gesture, including
  // scrolling and text selection. A miss on a group preserves a drag.
  let contents_collapsed = artboard_contents_collapsed(frame)
  if contents_collapsed {
    for _, st in text_inputs {
      st.dragging = false
    }
  }
  let effective_action = if contents_collapsed { 1 } else { action_kind }
  let (scroll_changed, scroll_suppressed) = hit_test.handle_scroll_pointer(
    effective_action,
    button,
    scroll_clock,
    missing~,
  )
  let hits = PointerHitIndex::new(machine, action_kind)
  result.fired = scroll_changed

  if action_kind == 2 {
    pointer_state.pressed.remove(button)
  }
  let drawables = frame.ordered_drawables(board.order)
  // A capture listener outside a nested mesh sees only the pointer leave.
  if effective_action == 2 && !missing && listener is Some(ctx) {
    hit_test.capture_down(ctx, drawables, button, result)
  }
  let hosted : Array[NestedInstance] = []
  let style_hits : Set[Int32] = Set([])
  let record_hit = fn(id : Int32, hit : Bool) -> Unit {
    hits.record(frame, id, hit)
    frame.hit_runs(id, child => hits.record(frame, child, hit, standalone=true))
  }
  for i = drawables.length() - 1; i >= 0; i = i - 1 {
    let id = drawables[i]
    let visible = !node_hidden_in_artboard(frame, layout, collapsed, id)
    let kind = frame.objects[id].kind
    if !visible {
      record_hit(id, false)
      continue
    }
    if frame.hit_tests_kind(kind) {
      let hit = effective_action != 1 && hit_test.drawable(id)
      if hit && !missing {
        result.hit = true
        if (frame.int_prop(id, 129, 0) & 8) != 0 {
          result.opaque_hit = true
        }
      }
      record_hit(id, hit)
      if hit && !missing && kind == 134 && text_styles.listens {
        collect_text_run_hits(
          frame, id, content_transform, overrides, layout, world_pt, style_hits,
        )
      }
    } else if kind == 569 {
      let hit = !contents_collapsed &&
        hit_test.text_pointer(id, event, queue.focus, result)
      record_hit(id, hit)
    } else if is_nested_host_kind(kind) {
      guard nested_by_id.get(id) is Some(idx) else { continue }
      if !result.opaque_hit {
        hosted.push(nested[idx])
      }
      let inst = nested[idx]
      let (nested_world, _) = frame.world_with(id, content_transform, overrides)
      let child_masks = hit_test.masks(id)
      let child = resolve_nested_host_transform(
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
          child.size,
          child.origin,
          world_pt,
        ) {
        Direct => (world_pt, false, child_masks)
        ThroughMesh(position~, inside~, ..) => {
          let outside = !inside || !point_in_masks(world_pt, child_masks)
          (child.transform.apply(position), outside, [])
        }
        // The undeformed position keeps a drag moving.
        Undrawn => (world_pt, true, [])
      }
      let child_path = join_source_path(source_path, nested_path_label(inst))
      // Why: children must still receive an exit to clear their hover.
      let response = scope.dispatch_child(
        inst,
        child,
        nested_masks,
        child_path,
        {
          ..event,
          world_pt: pointer,
          missing: missing || miss,
          action_kind: effective_action,
          button: if contents_collapsed && action_kind != 1 {
            0
          } else {
            button
          },
        },
      )
      record_hit(id, response.hit && !contents_collapsed)
      result.receive(response, listener, inst.spec.id)
    } else if kind == 559 {
      guard lists_by_id.get(id) is Some(lidx) else { continue }
      if !result.opaque_hit {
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
      let list_masks = hit_test.masks(id)
      let order = ordered_list_row_indices(list_state, Some(store))
      let mut running_can_hit = true
      for k = order.length() - 1; k >= 0; k = k - 1 {
        let row_idx = order[k]
        guard list_state.rows[row_idx] is Some(row) else { continue }
        if layout.list_row_hidden.contains((id, row_idx)) {
          continue
        }
        let inst = row.inst
        let child = resolve_list_row_transform(
          id, row_idx, inst, list_world, layout,
        )
        let row_path = list_row_source_path(source_path, list_state, row_idx)
        if !running_can_hit && action_kind == 3 {
          inst.scene.pointer_state.pressed.remove(button)
        }
        let row_event = if running_can_hit && !contents_collapsed {
          event
        } else {
          { ..event, action_kind: 1, }
        }
        let response = scope.dispatch_child(
          inst, child, list_masks, row_path, row_event,
        )
        result.receive(response, listener, id, can_hit=running_can_hit)
        if running_can_hit && response.hit {
          list_hit = true
        }
        if response.opaque_hit {
          running_can_hit = false
        }
      }
      record_hit(id, list_hit)
    }
  }

  // Check artboard bounds for target 0 listeners and nested bounds hits.
  let inside = effective_action != 1 &&
    w > 0 &&
    h > 0 &&
    point_in_masks(world_pt, effective_masks) &&
    invert_matrix(bg_transform) is Some(bg_inv) &&
    bg_inv.apply(world_pt).in_box(w, h)
  if inside && !missing {
    result.hit = true
  }
  let content_p_opt = invert_matrix(content_transform).map(inv => {
    inv.apply(world_pt)
  })
  // Style machines listening to runs draw with their Text, so they take this
  // event here, before the artboard's own listeners.
  if text_styles.listens && content_p_opt is Some(style_p) {
    if text_styles.dispatch_pointer(
        style_hits,
        style_p,
        effective_action,
        button,
        overrides,
        scope,
        result.events,
      ) {
      result.fired = true
    }
  }
  if listener is Some(ctx) && content_p_opt is Some(content_p) {
    hits.record(frame, 0, inside, standalone=true)
    let mut starts = 0
    let mut ended = false
    let expand_pass = fn(kind : Int32, drag_button : Int32) -> Unit {
      guard synthetic else { return }
      if kind == 9 {
        if starts >= MAX_DRAG_START_PASSES {
          return
        }
        if starts == 0 {
          for inst in hosted {
            inst.scene.set_pointer_groups(false)
          }
        }
        starts += 1
      } else {
        if ended {
          return
        }
        ended = true
        scene.set_pointer_groups(true)
      }
      // Why: all drag phases use this event's geometry. Re-enter only the
      // listener pass so a second start cannot move the scroll or text caret.
      if dispatch_pointer_groups(
          { ..ctx, events: { ..ctx.events, local_pending: [], }, },
          pointer_state,
          hits.motion,
          content_p,
          kind,
          drag_button,
          false,
          contents_collapsed,
          overrides,
          fn(_, _) { () },
          missing~,
        ) {
        result.fired = true
      }
      if kind == 10 {
        // A final move refreshes the hover of re-enabled descendants.
        let refreshed = { ..scope, scene: { ..scene, frame, }, }
        let pass = refreshed.dispatch_pointer(
          { ..event, action_kind: 4, button: 0, },
          place,
          parent_masks,
          synthetic=false,
        )
        result.hit = result.hit || pass.hit
        result.fired = result.fired || pass.fired
        result.events.append(pass.events)
      }
    }
    if action_kind == 2 && !pointer_state.disabled && !missing {
      let held = pointer_state.pressed.get_or_init(button, () => Set([]))
      for target in hits.regular.hovered {
        held.insert(target)
      }
    }
    if dispatch_pointer_groups(
        ctx,
        pointer_state,
        hits.regular,
        content_p,
        action_kind,
        button,
        scroll_suppressed,
        contents_collapsed,
        overrides,
        expand_pass,
        missing~,
      ) {
      result.fired = true
    }
  }
  result
}
