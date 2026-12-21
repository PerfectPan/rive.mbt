///|
priv struct ClipSpan {
  fps : Float
  start : Float
  end : Float
}

///|
fn ClipSpan::of(clip : @rive.Clip) -> ClipSpan? {
  guard clip.fps > 0 else { return None }
  Some({
    fps: Float::from_int(clip.fps),
    start: Float::from_int(clip.start_frame),
    end: Float::from_int(clip.end_frame),
  })
}

///|
fn ClipSpan::first_time(self : ClipSpan, forward : Bool) -> Float {
  (if forward { self.start } else { self.end }) / self.fps
}

///|
priv enum PlayDirection {
  PlayForward
  PlayBackward
}

///|
fn PlayDirection::flip(self : PlayDirection) -> PlayDirection {
  match self {
    PlayForward => PlayBackward
    PlayBackward => PlayForward
  }
}

///|
/// Why: LinearAnimationInstance rounds each step to a Float and retains
/// the folded time. Elapsed time times speed can reach a different key.
priv struct ClipClock {
  mut time : Float?
  mut direction : PlayDirection
}

///|
fn ClipClock::new() -> ClipClock {
  { time: None, direction: PlayForward, }
}

///|
fn ClipClock::reset(self : ClipClock) -> Unit {
  self.time = None
  self.direction = PlayForward
}

///|
fn ClipClock::advance(
  self : ClipClock,
  span : ClipSpan,
  mode : Int32,
  step : Float,
  forward : Bool,
  report : (Float, Float, Bool) -> Unit,
) -> Unit {
  let previous = self.time.unwrap_or(span.first_time(forward))
  let delta = match self.direction {
    PlayForward => step
    PlayBackward => -step
  }
  if delta == 0.0 {
    self.time = Some(previous)
    return
  }
  let next = previous + delta
  let mut frames = next * span.fps
  // Why: two finite file values can overflow on multiplication. Fall
  // back to elapsed time without emitting an unbounded callback range.
  guard frames.is_finite() else {
    self.reset()
    return
  }
  self.time = Some(next)
  report(previous, next, false)
  let range = span.end - span.start
  if range <= 0.0 {
    self.time = Some(span.start / span.fps)
    return
  }
  let mut increasing = delta > 0
  match mode {
    0 =>
      if (increasing && frames > span.end) ||
        (!increasing && frames < span.start) {
        self.time = Some(span.first_time(!increasing))
      }
    1 =>
      if (increasing && frames >= span.end) ||
        (!increasing && frames <= span.start) {
        let tail = (frames - span.start).abs() % range
        let at = if increasing { span.start + tail } else { span.end - tail }
        let seconds = at / span.fps
        self.time = Some(seconds)
        // Why: forward replay starts at file time zero. Intermediate full
        // wraps do not replay callbacks.
        let from : Float = if increasing { 0.0 } else { span.end / span.fps }
        report(from, seconds, false)
      }
    2 => {
      for wraps in 0..<MAX_LOOP_CALLBACK_WRAPS {
        let boundary = if increasing && frames >= span.end {
          span.end
        } else if !increasing && frames < span.start {
          span.start
        } else {
          return
        }
        frames = boundary + (boundary - frames)
        let seconds = frames / span.fps
        self.time = Some(seconds)
        self.direction = self.direction.flip()
        increasing = !increasing
        report(boundary / span.fps, seconds, wraps % 2 == 0)
      }
      // Why: cap notifications, but preserve the final direction even
      // when a large step lands exactly on one of the two endpoints.
      if (increasing && frames >= span.end) ||
        (!increasing && frames < span.start) {
        let period = range * 2.0
        let phase = (frames - span.start).abs() % period
        if increasing == (phase == 0.0 || phase >= range) {
          self.direction = self.direction.flip()
        }
        self.time = Some((span.start + phase.min(period - phase)) / span.fps)
      }
    }
    _ => self.time = Some(frames.clamp(min=span.start, max=span.end) / span.fps)
  }
}

///|
fn ClipClock::seek(
  clock : ClipClock,
  clip : @rive.Clip,
  seconds : Double,
  speed_mult : Double,
) -> Unit {
  if clip.fps <= 0 {
    clock.reset()
    return
  }
  let at = frame_time(seconds, clip, true, speed_mult, quantize=false)
  clock.time = Some(Float::from_double(at / clip.fps.to_double()))
  let range = (clip.end_frame - clip.start_frame).to_double()
  let travel = seconds * clip.fps.to_double() * (clip.speed * speed_mult).abs()
  clock.direction = if clip.loop_mode == 2 &&
    range > 0 &&
    (travel / range).floor() % 2.0 >= 1.0 {
    PlayBackward
  } else {
    PlayForward
  }
}

///|
/// Why: keyframes are compared in seconds. Multiplying a clock by fps
/// and dividing back can round across a discrete key.
priv struct ClipPosition {
  seconds : Float
  fps : Float
}

///|
fn ClipClock::position(self : ClipClock, clip : @rive.Clip) -> ClipPosition? {
  guard self.time is Some(time) && clip.fps > 0 else { return None }
  let fps = Float::from_int(clip.fps)
  let seconds = if clip.quantize { (time * fps).floor() / fps } else { time }
  Some({ seconds, fps, })
}

///|
fn ClipPosition::frame(self : ClipPosition, precise? : Double) -> Double {
  let nearest = (self.seconds * self.fps).round()
  if nearest / self.fps == self.seconds {
    nearest.to_double()
  } else if precise is Some(precise) &&
    Float::from_double(precise / self.fps.to_double()) == self.seconds {
    // Why: retain the host's fractional frame if it describes the same
    // playback instant at the clip's precision.
    precise
  } else {
    self.seconds.to_double() * self.fps.to_double()
  }
}
