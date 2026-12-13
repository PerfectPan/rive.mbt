///|
#derive(ToJson)
pub struct Picture {
  draws : Array[Draw]
  /// Clip index per state-machine layer, or a single index for timeline playback.
  clips : Array[Int32]
  frames : Array[Double]
  /// Combined timeline and state speed for each layer, including its sign.
  rates : Array[Double]
  inputs : Array[Double]
  contributions : Array[Contribution]
}

///|
pub struct Player {
  priv board : Board
  priv frame : Frame
  priv machine : Machine?
  priv cursors : Array[Cursor]
  priv values : Array[Double]
  priv clip : Int32
  priv mut clock : Double
  priv mut scrubbing : Bool
  priv active_clips : Array[Int32]
  priv active_frames : Array[Double]
  priv contributions : Array[Contribution]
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
  let values = match active {
    Some(m) => m.inputs.map(input => input.initial)
    None => []
  }
  let cursors = match active {
    Some(m) => m.layers.map(layer => Cursor::new(layer))
    None => []
  }
  let frame = { ..b.frame, pose: {}, }
  let player : Player = {
    board: b,
    frame,
    machine: active,
    cursors,
    values,
    clip: selected,
    clock: 0.0,
    scrubbing: false,
    active_clips: [],
    active_frames: [],
    contributions: [],
  }
  player.tick(0.0)
  player
}

///|
fn Player::tick(self : Player, dt : Double) -> Unit {
  self.evaluate(Some(dt))
  if self.machine is Some(m) {
    for i, input in m.inputs {
      if input.kind == "trigger" {
        self.values[i] = 0.0
      }
    }
  }
}

///|
/// Advance a relative time interval in seconds. Conditions run at tick boundaries.
pub fn Player::advance(self : Player, dt : Double) -> Unit raise {
  guard dt.is_finite() && dt >= 0.0 && dt <= 86400.0 else {
    fail("invalid time step")
  }
  if dt > 0 {
    self.scrubbing = false
  }
  self.tick(dt)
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
  for c in self.cursors {
    c.elapsed = seconds
    c.previous = -1
    c.progress = c.duration
  }
  self.frame.pose.clear()
  self.evaluate(None)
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
fn frame_time(
  seconds : Double,
  clip : @rive.Clip,
  scrubbing : Bool,
  multiplier : Double,
) -> Double {
  let start = clip.start_frame.to_double()
  let end = clip.end_frame.to_double()
  let span = end - start
  if span <= 0 {
    return start
  }
  let rate = clip.speed * multiplier
  let pos = seconds * clip.fps.to_double() * rate.abs()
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
  } else if clip.quantize {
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
        color = color | ((x + (y - x) * mix).round().to_uint() << offset)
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
) -> Unit {
  for track in c.tracks {
    if @rive.sample(track, at) is Some(value) {
      let k = (track.target, track.property)
      f.pose[k] = if weight < 1.0 {
        crossfade(f.value(track.target, track.property), value, weight)
      } else {
        value
      }
    }
  }
}

///|
fn Player::evaluate_layer(
  self : Player,
  layer : Layer,
  cur : Cursor,
  i : Int32,
) -> (Int32, Double) {
  let mut mix = 1.0
  if layer.states.get(cur.previous) is Some(prev) && cur.duration > 0 {
    ignore(self.paint_state(prev, cur.previous_time, 1.0, i, cur.last_reset))
    mix = (cur.progress / cur.duration).clamp(min=0, max=1)
  }
  self.paint_state(
    layer.states[cur.selected],
    cur.elapsed,
    mix,
    i,
    cur.reset_pose,
  )
}

///|
/// Blend sources are applied successively to the live pose. A second read
/// of picture() must not accumulate the same contributions twice.
fn Player::evaluate(self : Player, tick : Double?) -> Unit {
  self.active_clips.clear()
  self.active_frames.clear()
  self.contributions.clear()
  if self.machine is Some(m) {
    for i, layer in m.layers {
      let cur = self.cursors[i]
      let before = self.contributions.length()
      if tick is Some(dt) {
        cur.advance(dt)
      }
      // The departing state applies once at its last frame. The new state
      // can depend on that pose even for a zero-duration transition.
      let mut result = self.evaluate_layer(layer, cur, i)
      if tick is Some(_) {
        // Some exporters route Entry through an empty blend. Resolve only
        // bounded pass-through edges, never a graph cycle in an event loop.
        for _ in 0..<16 {
          if !cur.transition(layer, self.values, self.board.clips) {
            break
          }
          self.contributions.truncate(before)
          let state = layer.states[cur.selected]
          self.enter_state(state, cur)
          result = self.evaluate_layer(layer, cur, i)
          if (state.kind != 73 && state.kind != 76) ||
            !state.sources.is_empty() ||
            cur.duration > 0 {
            break
          }
        }
      }
      let (id, at) = result
      self.active_clips.push(id)
      self.active_frames.push(at)
    }
  } else if self.board.clips.get(self.clip) is Some(c) {
    if tick is Some(dt) {
      self.clock += dt
    }
    let t = frame_time(self.clock, c, self.scrubbing, 1)
    self.frame.apply_clip(c, t, 1)
    self.active_clips.push(self.clip)
    self.active_frames.push(t)
  }
}

///|
/// Produce a renderer-independent vector display list without advancing time.
pub fn Player::picture(self : Player) -> Picture {
  {
    draws: self.frame.display(),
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
    inputs: self.values.copy(),
    contributions: self.contributions.copy(),
  }
}

///|
/// Apply all actions from a primary pointer hit together. The renderer
/// supplies a hit-tested component ID and Rive's down (2), up (3) or click (6).
pub fn Player::pointer(self : Player, target : Int32, event : Int32) -> Bool {
  guard self.machine is Some(m) else { return false }
  let mut fired = false
  for listener in m.listeners {
    if listener.target == target && listener.event == event {
      let old = self.values[listener.input]
      self.values[listener.input] = if listener.action == 117 &&
        listener.value > 1 {
        if old == 0.0 {
          1.0
        } else {
          0.0
        }
      } else {
        listener.value
      }
      fired = true
    }
  }
  if fired {
    self.tick(0)
  }
  fired
}
