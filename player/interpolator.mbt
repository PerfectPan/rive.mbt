///|
/// The evaluation in progress, shared by every artboard instance of one player.
priv struct EaseClock {
  /// Counts evaluations; a state remembers the one it last advanced in.
  mut step : UInt64
  /// Counts the evaluations that carried time, which is how many advances a
  /// binding has had since any moment.
  mut frame : Int64
  /// Time step of the evaluation, zero unless it is a frame.
  mut dt : Double
  /// A zero-time evaluation that applies an input event between frames. Upstream
  /// applies such an event at the start of the next frame, ahead of that frame's
  /// advance, so an interpolator takes the new target there and not now.
  mut settling : Bool
  /// An evaluation that rebuilds a pose without time, such as a seek. It
  /// changes no interpolator.
  mut reading : Bool
}

///|
fn EaseClock::begin(
  self : EaseClock,
  tick : Double?,
  new_frame~ : Bool,
) -> Unit {
  self.step += 1UL
  self.dt = tick.unwrap_or(0.0)
  if tick is Some(dt) && dt > 0.0 {
    self.frame += 1L
  }
  self.settling = tick is Some(_) && !new_frame
  self.reading = tick is None
}

///|
/// Whether this evaluation is a frame, which `advance` starts with or without
/// time. Only a frame steps a clock, takes a new target and settles what
/// changed. A read or a zero-time evaluation between frames changes no
/// interpolator, as upstream applies what it carries at the start of the next
/// frame.
fn EaseClock::live(self : EaseClock) -> Bool {
  !self.reading && !self.settling
}

///|
/// A binding on a component: its frame advances the tween, then takes a new
/// target, which shows from the next frame.
const EASE_BINDING : Int32 = 0

///|
/// A bound keyframe: read where the animation applies, before that frame's
/// advance, so it shows the value of the last step.
const EASE_KEYFRAME : Int32 = 1

///|
/// A view model condition: its frame takes a new target, advances, and the
/// transition search then reads the stepped value.
const EASE_CONDITION : Int32 = 2

///|
/// No interpolator has taken a value yet.
const EASE_NONE : Int32 = 0

///|
const EASE_NUMBER : Int32 = 1

///|
const EASE_COLOR : Int32 = 2

///|
/// State of one `DataConverterInterpolator` (534) as a single binding uses it,
/// mirroring `InterpolatorAdvancer`. `a` is the tween and `b` the one smoothing
/// from an `a` that was interrupted.
priv struct EaseState {
  mut kind : Int32
  mut a_from : DataVal
  mut a_to : DataVal
  mut a_elapsed : Double
  mut b_from : DataVal
  mut b_to : DataVal
  mut b_elapsed : Double
  mut smoothing : Bool
  mut current : DataVal
  /// Time advances so far, up to 2; the first two take a value without easing.
  mut count : Int32
  /// The clock's frame counter when `count` was last brought up to date.
  mut counted : Int64
  /// Clock step this state last advanced in.
  mut step : UInt64
  /// Duration as a frame last read it. An advance runs with the previous one.
  mut duration : Double
  /// Clock step in which a frame last read the duration.
  mut read_step : UInt64
  /// The authored easing curve.
  curve : @rive.Interpolator?
  /// What a bound keyframe shows in `shown_step`: its value before that advance.
  mut shown : DataVal
  mut shown_step : UInt64
}

///|
/// One place in a converter chain. Group items hold child nodes by position,
/// so two items using one converter keep separate clocks, and a group that leads
/// back to itself gets a node per level until the path check cuts it. The
/// converters a converter's binds use hold theirs under negative keys.
priv struct EaseNode {
  /// The interpolator at this place, once it has taken a value.
  mut leaf : EaseState?
  items : Map[Int32, EaseNode]
}

///|
/// The interpolator sites of one binding. `source` is the cell it last read:
/// `DataBindContext::bindFromContext` starts a converter over when that changes
/// and leaves its progress when the same cell is bound again.
priv struct EaseSite {
  mut source : (Int32, Int32)
  root : EaseNode
  /// How many interpolators of the chain, at any node, have a tween that has
  /// not landed.
  ///
  /// Why: each node's state counts once when its tween takes off and stops
  /// counting when it lands. A frame evaluates a chain more than once and a
  /// read evaluates it too, and a later evaluation revisits only part of it,
  /// such as a bound duration that a frame reads once. A flag set by the last
  /// evaluation would then be cleared while another step's tween is still in
  /// flight and the next frame would skip the bind.
  mut active_tweens : Int32
  /// An interpolator of the chain advanced in the latest frame evaluation
  /// with time still to cover. Upstream then marks the converter dirty, so
  /// the bind applies again although neither side of it changed.
  mut dirtied : Bool
  /// An evaluation that writes the source left an interpolator in flight.
  /// Upstream re-asserts that direction each frame until the tween lands, so
  /// the bind keeps writing although its target no longer changes.
  mut writing : Bool
  /// The bindable of a state machine condition or blend driver this site
  /// belongs to, when it is one. The sites of bound keyframes and of board
  /// bindings keep none.
  mut bindable : BindableState?
}

///|
/// What a state machine instance keeps for one bindable beyond the
/// interpolators of its chain. Each instance has a clone of the bind, so none
/// of this is shared with another player, nested artboard or list row. The
/// bind writes `value` only while it is dirty; see `stored_bindable`.
priv struct BindableState {
  /// What the chain's `Once` binds captured at this site.
  once : Map[(Int32, Int32, Int32), DataVal]
  /// Whether the bind has written a value. One that reads a new cell has not.
  mut applied : Bool
  /// The source value and the change counter of its cell at the last write.
  mut input : DataVal
  mut seq : UInt64
  /// The value the layers and the transition conditions read.
  mut value : DataVal
  /// The cells the chain's binds read at the last write, with their counters.
  mut inputs : BindInputs
  /// The clock step of the last evaluation that stepped the chain.
  mut step : UInt64
  /// The value as of the first evaluation of that step, which is before the
  /// step's advance and what a frame with time shows.
  mut frame : DataVal
  /// What a blend state last read, which a read of the frame repeats.
  mut shown : DataVal?
}

///|
/// Where the interpolators of one chain keep their state and how they are
/// stepped in a frame.
priv struct EaseUse {
  /// The place being evaluated: the chain's root, a group item's node or the
  /// node of a converter a bind uses.
  mut node : EaseNode
  /// The binding's site, which learns from a board binding whether it writes
  /// the source.
  site : EaseSite?
  clock : EaseClock
  /// One of `EASE_BINDING`, `EASE_KEYFRAME` and `EASE_CONDITION`.
  order : Int32
  to_source : Bool
}

///|
/// The bound keyframes one animation instance samples. `site` tells instances
/// apart where they share an artboard instance's table.
priv struct KeyEases {
  site : Int32
  clip : Int32
  states : Map[(Int32, Int32, Int32, Int32), EaseSite]
}

///|
fn EaseNode::child(self : EaseNode, key : Int32) -> EaseNode {
  match self.items.get(key) {
    Some(node) => node
    None => {
      let node : EaseNode = { leaf: None, items: Map([]), }
      self.items[key] = node
      node
    }
  }
}

///|
/// Key of converter bind `slot` in its converter's node. A group item's key is
/// its position.
///
/// Why: a group item's position is never negative, so the two kinds of node
/// cannot meet in one map.
fn ease_bind_key(slot : Int32) -> Int32 {
  -1 - slot
}

///|
fn ease_same(a : DataVal, b : DataVal) -> Bool {
  match (a, b) {
    (Number(x), Number(y)) => x == y
    (Color(x), Color(y)) => x == y
    _ => false
  }
}

///|
/// Whether the tween of this interpolator has not reached its target. One that
/// took no value yet has none to reach.
fn EaseState::in_flight(self : EaseState) -> Bool {
  self.kind != EASE_NONE && !ease_same(self.to_of(self.smoothing), self.current)
}

///|
/// Round to single precision. The reference runtime keeps time, fractions and
/// mixtures in floats, and a color channel lands on a half that way.
fn ease_f32(x : Double) -> Double {
  Float::from_double(x).to_double()
}

///|
/// `DataValueNumber::interpolate` and `colorLerp`: numbers mix directly and
/// colors round each channel, each step in single precision.
fn ease_mix(from : DataVal, to : DataVal, f : Double) -> DataVal {
  let rest = ease_f32(1.0 - f)
  match (from, to) {
    (Number(a), Number(b)) =>
      Number(ease_f32(ease_f32(b * f) + ease_f32(a * rest)))
    (Color(a), Color(b)) => {
      fn channel(x : UInt32, y : UInt32, shift : Int32) -> UInt32 {
        let raw = ease_f32(
          ease_f32(x.to_double() * rest) + ease_f32(y.to_double() * f),
        ).clamp(min=0.0, max=255.0)
        ((raw + 0.5).floor().to_int() << shift).reinterpret_as_uint()
      }

      Color(
        channel((a >> 24) & 0xFFU, (b >> 24) & 0xFFU, 24) |
        channel((a >> 16) & 0xFFU, (b >> 16) & 0xFFU, 16) |
        channel((a >> 8) & 0xFFU, (b >> 8) & 0xFFU, 8) |
        channel(a & 0xFFU, b & 0xFFU, 0),
      )
    }
    _ => from
  }
}

///|
/// The eased fraction of `elapsed` in `duration`. A tween that has reached its
/// end is exactly done, whatever the curve answers for 1.
fn ease_fraction(
  elapsed : Double,
  duration : Double,
  curve : @rive.Interpolator?,
) -> Double {
  let raw = if duration > 0.0 { ease_f32(elapsed / duration) } else { 1.0 }
  if raw >= 1.0 {
    return 1.0
  }
  match curve {
    Some(c) => ease_f32(@rive.ease_factor(@rive.Linear, Some(c), raw))
    None => raw
  }
}

///|
fn EaseState::to_of(self : EaseState, on_b : Bool) -> DataVal {
  if on_b {
    self.b_to
  } else {
    self.a_to
  }
}

///|
fn EaseState::set_elapsed(
  self : EaseState,
  on_b : Bool,
  elapsed : Double,
) -> Unit {
  if on_b {
    self.b_elapsed = elapsed
  } else {
    self.a_elapsed = elapsed
  }
}

///|
/// One step of the tween in flight, `InterpolatorAdvancer::advanceAnimationData`.
/// Returns what `InterpolatorAdvancer::advance` then does: it marks its
/// converter dirty whenever the step began with time still to cover, so the
/// bind applies again. A tween that lands only because its duration shrank
/// below the time already covered marks nothing, and its landed value waits
/// for the next change to reach the target.
fn EaseState::advance(self : EaseState, step : Double) -> Bool {
  // A landed tween has nothing to advance until it gets a new target.
  let mut on_b = self.smoothing
  if step == 0.0 || ease_same(self.to_of(on_b), self.current) {
    return false
  }
  let marks = (if on_b { self.b_elapsed } else { self.a_elapsed }) <
    self.duration
  let dt = ease_f32(step)
  if self.smoothing {
    // B starts where A's own tween is, and keeps following it until A lands.
    let f = ease_fraction(self.a_elapsed, self.duration, self.curve)
    self.b_from = ease_mix(self.a_from, self.a_to, f)
    if f == 1.0 {
      // B now lives in A. Advancing B instead would leave A one frame behind.
      self.a_from = self.b_from
      self.a_to = self.b_to
      self.a_elapsed = self.b_elapsed
      self.smoothing = false
      on_b = false
    } else {
      self.a_elapsed = ease_f32(self.a_elapsed + dt)
    }
  }
  let mut elapsed = if on_b { self.b_elapsed } else { self.a_elapsed }
  if elapsed >= self.duration {
    self.current = self.to_of(on_b)
    if self.smoothing {
      self.smoothing = false
      self.a_from = self.b_from
      self.a_to = self.b_to
      self.a_elapsed = 0.0
    }
    elapsed = 0.0
  } else {
    elapsed = ease_f32(elapsed + dt)
    let f = ease_fraction(elapsed, self.duration, self.curve)
    self.current = ease_mix(
      if on_b {
        self.b_from
      } else {
        self.a_from
      },
      self.to_of(on_b),
      f,
    )
  }
  self.set_elapsed(on_b, elapsed)
  marks
}

///|
/// Give the interpolator its input, `InterpolatorAdvancer::updateValues`. A new
/// target restarts the tween, or smooths from one still in flight.
fn EaseState::retarget(self : EaseState, input : DataVal) -> Unit {
  let mut on_b = self.smoothing
  if !ease_same(input, self.to_of(on_b)) {
    let elapsed = if on_b { self.b_elapsed } else { self.a_elapsed }
    // Only smooth from an animation that is still in flight. One that reached
    // its target starts a fresh tween.
    if elapsed != 0.0 && !ease_same(self.to_of(on_b), self.current) {
      if self.smoothing {
        self.a_from = self.b_from
        self.a_to = self.b_to
        self.a_elapsed = self.b_elapsed
      }
      self.smoothing = true
    } else {
      self.smoothing = false
    }
    on_b = self.smoothing
    if on_b {
      self.b_from = self.current
      self.b_to = input
    } else {
      self.a_from = self.current
      self.a_to = input
    }
    self.set_elapsed(on_b, 0.0)
  }
}

///|
/// `InterpolatorAdvancer::resetValues`: the first run takes the value as it is.
fn EaseState::snap(self : EaseState, input : DataVal) -> Unit {
  if self.smoothing {
    self.b_from = input
    self.b_to = input
  } else {
    self.a_from = input
    self.a_to = input
  }
  self.current = input
}

///|
/// `InterpolatorAdvancer::resetToStart`.
fn EaseState::reset_to_start(self : EaseState, input : DataVal) -> Unit {
  self.snap(input)
  self.smoothing = false
  self.a_elapsed = 0.0
  self.b_elapsed = 0.0
}

///|
/// Claim the clock's step for this state, as `DataBind::advance` does each
/// frame. Returns whether it had not advanced in it yet.
fn EaseState::step_on(self : EaseState, clock : EaseClock) -> Bool {
  if clock.reading || clock.settling || self.step == clock.step {
    return false
  }
  self.step = clock.step
  true
}

///|
/// Count the frames with time since this state last took one. Upstream advances
/// every bind that has a source in each frame, whether or not anything reads
/// it, so a bind left alone for a while is past its first run when its value
/// next changes.
fn EaseState::count_frames(self : EaseState, clock : EaseClock) -> Unit {
  if self.count < 2 {
    self.count += (clock.frame - self.counted).clamp(min=0L, max=2L).to_int()
  }
  self.counted = clock.frame
}

///|
/// The site of a binding under `key` in `table`. One that now reads another
/// cell starts over.
fn ease_site(
  table : Map[(Int32, Int32, Int32, Int32), EaseSite],
  key : (Int32, Int32, Int32, Int32),
  source : (Int32, Int32),
) -> EaseSite {
  guard table.get(key) is Some(site) && site.source == source else {
    let fresh : EaseSite = {
      source,
      root: { leaf: None, items: Map([]), },
      active_tweens: 0,
      dirtied: false,
      writing: false,
      bindable: None,
    }
    table[key] = fresh
    return fresh
  }
  site
}

///|
/// A binding whose source no longer resolves starts over when it resolves
/// again, even to a cell whose index a reclaimed instance lent it.
fn ease_forget(
  table : Map[(Int32, Int32, Int32, Int32), EaseSite],
  key : (Int32, Int32, Int32, Int32),
) -> Unit {
  match table.get(key) {
    Some(site) => site.source = (-1, -1)
    None => ()
  }
}

///|
/// Take a new value and step the interpolators in the converter chain of every
/// bindable of a state machine instance for the frame in progress. Upstream
/// clones a bind for each of them when the instance binds and advances and
/// updates all of them every frame, whatever state is active, so a condition
/// that no transition reads for a while stays in step with the value the others
/// ease to. Each bindable has a site of its own; two that use one converter do
/// not share a clock. The chain runs whole, so every group item and bound
/// converter takes its value in order.
///
/// Why: upstream's machine converts a bindable once before its advance and
/// again after it, and the transition search reads the second. The sweep is
/// the first one: every converter takes what the one before it showed at the
/// last step, and only then advances, so an interpolator fed by another one
/// steps toward that one's value as of the last step. Which evaluations write
/// the value a blend state or a condition reads is decided in
/// `stored_bindable`.
fn ease_sweep(
  table : Map[(Int32, Int32, Int32, Int32), EaseSite],
  store : VmStore,
  context : Array[Int32],
  bindables : Array[BindableSpec],
) -> Unit {
  if bindables.is_empty() {
    return
  }
  let clock = store.ease_clock
  if !clock.live() {
    return
  }
  for b in bindables {
    // A trigger and a list bindable run no converter.
    if b.kind == 503 ||
      b.kind == 590 ||
      !converter_eases(store, b.to_target_conv) {
      continue
    }
    let key = bindable_ease_key(b.site)
    match
      store.resolve_bind_path(context, b.to_target_path, b.to_target_flags) {
      None => ease_forget(table, key)
      Some((inst_id, prop_idx)) =>
        ignore(
          stored_bindable(
            b,
            store,
            context,
            table,
            inst_id,
            prop_idx,
            order=EASE_KEYFRAME,
          ),
        )
    }
  }
}

///|
/// Key of board binding `idx` in an artboard instance's `eases` table.
fn bind_ease_key(idx : Int32) -> (Int32, Int32, Int32, Int32) {
  (-1 - idx, 0, 0, 0)
}

///|
/// Key of bindable `site` in a state machine instance's table.
fn bindable_ease_key(site : Int32) -> (Int32, Int32, Int32, Int32) {
  (site, 0, 0, 0)
}

///|
/// The timeline an artboard instance plays on its own.
const EASE_TIMELINE : Int32 = 0

///|
/// Animation sites are never negative, so they do not meet a board binding's
/// key. Joysticks and nested animations take their numbers from object ids of
/// different artboards, so their ranges are kept apart.
fn joystick_ease_site(id : Int32) -> Int32 {
  1 + id * 2
}

///|
fn nested_ease_site(id : Int32, remap~ : Bool = false) -> Int32 {
  2 + id * 2 + (if remap { 1 } else { 0 })
}

///|
/// The table of the animation `clip` that an artboard instance plays at `site`.
fn Frame::key_eases(self : Frame, site : Int32, clip : Int32) -> KeyEases {
  { site, clip, states: self.eases, }
}

///|
/// The same table for another clip of the animation instance, as a blend state
/// has several.
fn KeyEases::for_clip(self : KeyEases, clip : Int32) -> KeyEases {
  { site: self.site, clip, states: self.states, }
}

///|
fn KeyEases::site(
  self : KeyEases,
  track : Int32,
  key : Int32,
  source : (Int32, Int32),
) -> EaseSite {
  ease_site(self.states, (self.site, self.clip, track, key), source)
}

///|
fn KeyEases::forget(self : KeyEases, track : Int32, key : Int32) -> Unit {
  ease_forget(self.states, (self.site, self.clip, track, key))
}

///|
/// The authored easing curve of an interpolator converter. A missing or
/// scripted slot eases linearly.
fn converter_curve(
  catalog : VmCatalog,
  conv : VmConverterDef,
) -> @rive.Interpolator? {
  if conv.ease_interpolator < 0 {
    None
  } else {
    match catalog.interpolators.get(conv.ease_interpolator) {
      Some(Some(curve)) => Some(curve)
      _ => None
    }
  }
}

///|
/// `DataConverterInterpolator::convert` for the chain node in `scope`. The
/// duration is property 756 of the converter, so a bind written on it is read
/// like any other bound parameter: with the chain's `Once` captures, work
/// budget and path check, and a converter of its own node in the chain.
fn apply_interpolator(
  scope : ConverterScope,
  store : VmStore,
  context : Array[Int32],
  conv_id : Int32,
  conv : VmConverterDef,
  input : DataVal,
  depth : Int32,
) -> DataVal {
  let ease = scope.ease.unwrap()
  let clock = ease.clock
  // Only a number or a color can be eased; anything else passes through.
  let input_kind = match input {
    Number(_) => EASE_NUMBER
    Color(_) => EASE_COLOR
    _ => return input
  }
  let st = match ease.node.leaf {
    Some(s) => s
    None =>
      // Why: a read leaves no state behind. The first frame snaps instead.
      if clock.reading {
        return input
      } else {
        let s : EaseState = {
          kind: EASE_NONE,
          a_from: Empty,
          a_to: Empty,
          a_elapsed: 0.0,
          b_from: Empty,
          b_to: Empty,
          b_elapsed: 0.0,
          smoothing: false,
          current: Empty,
          count: 0,
          // Why: a state made in a frame with time has had that frame's
          // advance, which upstream counts before the converter is set up.
          counted: clock.frame - (if clock.dt > 0.0 { 1L } else { 0L }),
          step: 0UL,
          duration: conv.duration,
          read_step: 0UL,
          curve: converter_curve(store.catalog, conv),
          shown: Empty,
          shown_step: 0UL,
        }
        ease.node.leaf = Some(s)
        s
      }
  }
  let fresh = st.kind == EASE_NONE
  if fresh {
    st.kind = input_kind
  }
  // A source keeps its type; a value of another one is not this state's.
  if st.kind != input_kind {
    return input
  }
  let frame = clock.live()
  // A bound keyframe shows one value for the whole frame, even when its pose
  // is evaluated again after the advance.
  if ease.order == EASE_KEYFRAME && frame && st.shown_step == clock.step {
    return st.shown
  }
  let before = !fresh && st.in_flight()
  let stepped = st.step_on(clock)
  // Whether the advance of this evaluation marks the converter dirty.
  let mut marked = false
  if ease.order == EASE_BINDING && stepped {
    st.count_frames(clock)
    if !fresh {
      marked = st.advance(clock.dt)
    }
  }
  // A frame reads a bound duration before the value that follows its advance,
  // so that advance still runs with the previous one.
  if fresh || (frame && st.read_step != clock.step) {
    st.read_step = clock.step
    st.duration = bound_number(
      store,
      context,
      conv_id,
      conv,
      756,
      conv.duration,
      depth,
      scope=Some(scope),
    )
  }
  let mut shown = if frame {
    if st.duration == 0.0 {
      st.reset_to_start(input)
      input
    } else {
      if st.count < 2 {
        st.snap(input)
      } else {
        st.retarget(input)
      }
      st.current
    }
  } else if st.duration == 0.0 {
    input
  } else {
    if fresh {
      st.snap(input)
    }
    st.current
  }
  if ease.order != EASE_BINDING && stepped {
    st.count_frames(clock)
    if !fresh {
      marked = st.advance(clock.dt)
    }
    // A condition is read after its advance, a keyframe before it.
    if ease.order == EASE_CONDITION {
      shown = if st.duration == 0.0 { input } else { st.current }
    }
  }
  if ease.order == EASE_KEYFRAME && frame {
    st.shown = shown
    st.shown_step = clock.step
  }
  match ease.site {
    Some(site) => {
      // An interpolator in flight, or one whose advance marked the converter
      // dirty, keeps its bind applying in the direction of this evaluation
      // until it lands. A change of the source takes the tween back to the
      // target.
      let after = st.in_flight()
      site.active_tweens += (if after { 1 } else { 0 }) -
        (if before { 1 } else { 0 })
      if marked {
        site.dirtied = true
      }
      if after && ease.to_source {
        site.writing = true
      }
      if !ease.to_source || site.active_tweens == 0 {
        site.writing = false
      }
    }
    None => ()
  }
  shown
}
