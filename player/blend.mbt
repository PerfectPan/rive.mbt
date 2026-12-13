///|
priv struct BlendSource {
  clip : Int32
  // 1D uses a threshold. Direct uses a percentage, or a numeric input.
  position : Double
  input : Int32
}

///|
#derive(ToJson)
pub struct Contribution {
  layer : Int32
  clip : Int32
  weight : Double
  frame : Double
}

///|
fn extend_range(
  inputs : Array[InputInfo],
  id : Int32,
  v : Double,
) -> Unit raise {
  guard inputs.get(id) is Some(input) && input.kind == "number" else {
    fail("a blend must reference a numeric input")
  }
  if input.range.is_empty() {
    input.range.push(v)
    input.range.push(v)
  } else {
    input.range[0] = input.range[0].min(v)
    input.range[1] = input.range[1].max(v)
  }
}

///|
fn State::validate_blend(
  self : State,
  inputs : Array[InputInfo],
  nclips : Int32,
) -> Unit raise {
  if self.kind != 73 && self.kind != 76 {
    return
  }
  // An empty blend is a valid pass-through state, used by the exporter.
  for s in self.sources {
    guard s.clip >= 0 && s.clip < nclips else {
      fail("invalid blend animation")
    }
    if self.kind == 76 {
      extend_range(inputs, self.driver, s.position)
    } else if s.input >= 0 {
      extend_range(inputs, s.input, 0)
      extend_range(inputs, s.input, 100)
    }
  }
}

///|
fn State::length(
  self : State,
  clips : Array[@rive.Clip],
  source : Int32,
) -> Double {
  let index = match self.sources.get(source) {
    Some(child) => child.clip
    None => self.clip
  }
  match clips.get(index) {
    Some(clip) => clip.duration_seconds()
    None => 0.0
  }
}

///|
/// Animation order is observable. Equal thresholds select every child at that
/// threshold, so never sort or deduplicate the authored source list here.
fn State::weights(self : State, values : Array[Double]) -> Array[Double] {
  if self.kind == 73 {
    return self.sources.map(s => {
      let value = if s.input >= 0 { values[s.input] } else { s.position }
      (value / 100.0).clamp(min=0, max=1)
    })
  }
  let v = values[self.driver]
  let mut low = 0
  let mut high = self.sources.length() - 1
  while low <= high {
    let mid = low + (high - low) / 2
    let p = self.sources[mid].position
    if p == v {
      low = mid
      break
    }
    if p < v {
      low = mid + 1
    } else {
      high = mid - 1
    }
  }
  let left = self.sources.get(low - 1)
  let right = self.sources.get(low)
  let t = match (left, right) {
    (Some(a), Some(b)) if a.position != b.position =>
      ((v - a.position) / (b.position - a.position)).clamp(min=0, max=1)
    (Some(_), None) => 0.0
    _ => 1.0
  }
  self.sources.map(s => {
    if right is Some(r) && s.position == r.position {
      t
    } else if left is Some(l) && s.position == l.position {
      1.0 - t
    } else {
      0.0
    }
  })
}

///|
/// A reset state restores the first source's first keys. Other keyed
/// properties retain their values at entry, not the values on the last tick.
fn Player::enter_state(self : Player, state : State, cur : Cursor) -> Unit {
  cur.last_reset = cur.reset_pose
  cur.reset_pose = Map([])
  if !state.reset {
    return
  }
  for i, src in state.sources {
    for track in self.board.clips[src.clip].tracks {
      let key = (track.target, track.property)
      if cur.reset_pose.contains(key) {
        continue
      }
      if i == 0 && track.keys.get(0) is Some(first) {
        cur.reset_pose[key] = first.value
      } else {
        cur.reset_pose[key] = self.frame.value(track.target, track.property)
      }
    }
  }
}

///|
/// Omitted properties on the wire have authored defaults. Starting a mix
/// from the first supplied key instead of these values causes a visible jump.
fn Frame::value(self : Frame, id : Int32, prop : Int32) -> @rive.RivValue {
  if self.pose.get((id, prop)) is Some(v) {
    return v
  }
  if self.objects[id].props.get(prop) is Some(v) {
    return v
  }
  match prop {
    37 => @rive.Color(0xff747474U)
    38 => @rive.Color(0xffffffffU)
    16 | 17 | 18 | 46 | 47 | 96 | 99 | 104 | 107 | 172 => @rive.Float32(1)
    123 | 124 | 127 => @rive.Float32(0.5)
    102 | 110 | 112 => @rive.Uint(255U)
    103 | 111 | 113 => @rive.Uint(1U)
    _ => @rive.Float32(0)
  }
}

///|
fn Player::paint_state(
  self : Player,
  state : State,
  time : Double,
  mix : Double,
  layer : Int32,
  base : Map[(Int32, Int32), @rive.RivValue],
) -> (Int32, Double) {
  let clips = self.board.clips
  if state.sources.is_empty() {
    guard clips.get(state.clip) is Some(c) else { return (-1, 0) }
    let at = frame_time(time, c, self.scrubbing, state.speed)
    if mix > 0 {
      self.frame.apply_clip(c, at, mix)
    }
    return (state.clip, at)
  }
  let weights = state.weights(self.values)
  if state.reset && mix > 0 {
    for k, v in base {
      self.frame.pose[k] = v
    }
  }
  let mut best = -1.0
  let mut selected = (-1, 0.0)
  for i, child in state.sources {
    let clip = clips[child.clip]
    let at = frame_time(time, clip, self.scrubbing, state.speed)
    let weight = weights[i] * mix
    if weight > 0 {
      self.frame.apply_clip(clip, at, weight)
    }
    self.contributions.push({ layer, clip: child.clip, weight, frame: at, })
    if weights[i] > best {
      best = weights[i]
      selected = (child.clip, at)
    }
  }
  selected
}
