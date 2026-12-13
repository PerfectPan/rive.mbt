///|
#derive(ToJson)
pub struct Picture {
  draws : Array[Draw]
  /// Clip index per state-machine layer, or a single index for timeline playback.
  clips : Array[Int32]
  frames : Array[Double]
  inputs : Array[Double]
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
  }
  player.tick(0.0)
  player
}

///|
fn Player::tick(self : Player, dt : Double) -> Unit {
  if self.machine is Some(m) {
    for i, layer in m.layers {
      self.cursors[i].advance(layer, self.values, self.board.clips, dt)
    }
    for i, input in m.inputs {
      if input.kind == "trigger" {
        self.values[i] = 0.0
      }
    }
  } else {
    self.clock += dt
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
fn frame_time(seconds : Double, clip : @rive.Clip, scrubbing : Bool) -> Double {
  let n = clip.duration.to_double()
  if n <= 0.0 {
    return 0.0
  }
  let pos = seconds * clip.fps.to_double()
  if scrubbing && (pos - n).abs() < 0.0000001 {
    return n
  }
  let t = pos - (pos / n).floor() * n
  match clip.loop_mode {
    1 => t
    2 => if (pos / n).floor().to_int() % 2 == 1 { n - t } else { t }
    _ => pos.min(n)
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
      if weight < 1.0 {
        let previous = match f.pose.get(k) {
          Some(v) => Some(v)
          None => f.objects[track.target].props.get(track.property)
        }
        if previous is Some(old) {
          f.pose[k] = crossfade(old, value, weight)
          continue
        }
      }
      f.pose[k] = value
    }
  }
}

///|
/// Produce a renderer-independent vector display list without advancing time.
pub fn Player::picture(self : Player) -> Picture {
  let f = self.frame
  f.pose.clear()
  let clips = []
  let frames = []
  let timelines = self.board.clips
  if self.machine is Some(m) {
    for i, layer in m.layers {
      let cur = self.cursors[i]
      let active = layer.states[cur.selected].clip
      let mut mix = 1.0
      if timelines.get(cur.previous) is Some(prior) && cur.duration > 0 {
        f.apply_clip(prior, frame_time(cur.previous_time, prior, false), 1.0)
        mix = (cur.progress / cur.duration).clamp(min=0, max=1)
      }
      let at = match timelines.get(active) {
        Some(c) => {
          let t = frame_time(cur.elapsed, c, self.scrubbing)
          f.apply_clip(c, t, mix)
          t
        }
        None => 0.0
      }
      clips.push(active)
      frames.push(at)
    }
  } else if timelines.get(self.clip) is Some(c) {
    let t = frame_time(self.clock, c, self.scrubbing)
    f.apply_clip(c, t, 1.0)
    clips.push(self.clip)
    frames.push(t)
  }
  { draws: f.display(), clips, frames, inputs: self.values.copy(), }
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
