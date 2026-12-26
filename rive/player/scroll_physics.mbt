///|
fn is_scroll_physics_kind(kind : Int32) -> Bool {
  kind is (523 | 524 | 525)
}

///|
/// Preserve slots for unsupported base records (523). Warn only if a
/// constraint actually references one of them.
fn scroll_physics_spec(obj : @rive.RivObject) -> ScrollPhysicsKind {
  fn positive(id : Int32, fallback : Double) -> Double {
    let value = number(obj.props.get(id), fallback)
    if value > 0 {
      value
    } else {
      fallback
    }
  }
  match obj.kind {
    524 => PhysicsClamped
    525 =>
      PhysicsElastic(
        positive(728, 8.0),
        number(obj.props.get(729), 1.0),
        positive(730, 0.66),
      )
    _ => PhysicsNone
  }
}

///|
/// Why: the constructors are prefixed so they never shadow the package-wide
/// `Some`/`None` option constructors used by every other file.
priv enum ScrollPhysicsKind {
  PhysicsNone
  PhysicsClamped
  PhysicsElastic(Double, Double, Double)
}

///|
/// Per-axis elastic overscroll, fling decay and snap settling helper,
/// matching `rive::ElasticScrollPhysicsHelper`.
priv struct ElasticAxisHelper {
  base_friction : Double
  speed_multiplier : Double
  elastic_factor : Double
  mut friction : Double
  mut target : Double
  mut current : Double
  mut speed : Double
  mut snap_target : Double?
  mut run_min : Double
  mut run_max : Double
  mut is_running : Bool
}

///|
fn ElasticAxisHelper::new(
  friction : Double,
  speed_multiplier : Double,
  elastic_factor : Double,
) -> ElasticAxisHelper {
  {
    base_friction: friction,
    speed_multiplier,
    elastic_factor,
    friction,
    target: 0.0,
    current: 0.0,
    speed: 0.0,
    snap_target: None,
    run_min: 0.0,
    run_max: 0.0,
    is_running: false,
  }
}

///|
fn clamp_axis_range(
  value : Double,
  range_min : Double,
  range_max : Double,
) -> Double {
  guard value.is_finite() else { return 0.0 }
  let mut v = value
  if range_min.is_finite() && v < range_min {
    v = range_min
  }
  if range_max.is_finite() && v > range_max {
    v = range_max
  }
  v
}

///|
fn ElasticAxisHelper::clamp(
  self : ElasticAxisHelper,
  range_min : Double,
  range_max : Double,
  value : Double,
) -> Double {
  guard value.is_finite() else { return 0.0 }
  if range_min.is_finite() && value < range_min {
    range_min - @math.pow(-(value - range_min), self.elastic_factor)
  } else if range_max.is_finite() && value > range_max {
    range_max + @math.pow(value - range_max, self.elastic_factor)
  } else {
    value
  }
}

///|
fn nearest_snap_candidate(
  end_target : Double,
  section : Double,
  points : Array[Double],
  infinite : Bool,
  initial_best : Double,
) -> (Double, Double, Double) {
  let multiple = if infinite { (end_target / section).floor() } else { 0.0 }
  let mod_end = if infinite {
    let rem = end_target - multiple * section
    if rem < 0.0 {
      rem + section
    } else if rem >= section {
      rem - section
    } else {
      rem
    }
  } else {
    end_target
  }
  let mut closest = 1.0e30
  let mut best = initial_best
  for p in points {
    let diff = (p - mod_end).abs()
    if diff < closest {
      closest = diff
      best = p + multiple * section
    }
    if infinite {
      let next_diff = (p + section - mod_end).abs()
      if next_diff < closest {
        closest = next_diff
        best = p + (multiple + 1.0) * section
      }
    }
  }
  (best, closest, mod_end)
}

///|
fn ElasticAxisHelper::run(
  self : ElasticAxisHelper,
  acceleration : Double,
  range_min : Double,
  range_max : Double,
  value : Double,
  snap_points : Array[Double],
  content_size~ : Double = 0.0,
) -> Unit {
  self.is_running = true
  self.friction = self.base_friction
  self.run_min = range_min
  self.run_max = range_max
  let can_scroll = range_min < range_max
  if can_scroll && acceleration.is_finite() && acceleration.abs() > 100.0 {
    self.speed = acceleration * 0.16 * 0.16 * 0.1 * self.speed_multiplier
  } else {
    self.speed = 0.0
  }
  self.target = clamp_axis_range(value, range_min, range_max)
  self.current = value
  if can_scroll && !snap_points.is_empty() {
    let end_target = -(self.current + self.speed / self.friction)
    let is_infinite = !range_max.is_finite()
    let section = if content_size.is_finite() && content_size > 0.0 {
      content_size
    } else {
      1.0
    }
    let (snap_best, closest, mod_end) = nearest_snap_candidate(
      end_target, section, snap_points, is_infinite, 0.0,
    )
    let mut best = snap_best
    // Include the padded end-of-scroll as a snap candidate so a fling past the
    // last item does not snap backward and drop trailing viewport padding.
    if !is_infinite && range_min.is_finite() {
      let max_target = -range_min
      let end_diff = (max_target - mod_end).abs()
      if end_diff < closest {
        best = max_target
      }
      best = best.clamp(min=0.0, max=max_target)
    }
    self.speed = -(best + self.current) * self.friction
    self.snap_target = Some(-best)
  } else {
    self.snap_target = None
  }
}

///|
fn ElasticAxisHelper::shift(self : ElasticAxisHelper, delta : Double) -> Unit {
  if !delta.is_finite() || delta == 0.0 {
    return
  }
  self.current += delta
  self.target += delta
  if self.snap_target is Some(st) {
    self.snap_target = Some(st + delta)
  }
}

///|
fn ElasticAxisHelper::scroll_to(
  self : ElasticAxisHelper,
  current : Double,
  target : Double,
  range_min : Double,
  range_max : Double,
) -> Unit {
  self.is_running = true
  self.friction = self.base_friction
  self.run_min = range_min
  self.run_max = range_max
  self.current = current
  self.target = target
  self.speed = 0.0
  self.snap_target = None
}

///|
fn ElasticAxisHelper::advance(
  self : ElasticAxisHelper,
  elapsed_seconds : Double,
) -> Double {
  // Why: a zero-length step is not a no-op upstream. While a velocity phase
  // is outside the range it still multiplies friction by four, so a host that
  // advances by zero between frames changes how fast the release settles.
  if !self.is_running || !elapsed_seconds.is_finite() {
    return self.current
  }
  if self.speed != 0.0 {
    let moved = self.current + self.speed * elapsed_seconds
    // Upstream integrates the whole step in O(1); a step this large can only
    // overflow, so fall back to the clamped stop instead of subdividing.
    self.current = if moved.is_finite() { moved } else { self.target }
    if (self.run_min.is_finite() && self.current < self.run_min) ||
      (self.run_max.is_finite() && self.current > self.run_max) {
      self.friction *= 4.0
    }
    self.speed += -self.speed * (elapsed_seconds * self.friction).min(1.0)
    if !self.speed.is_finite() || self.speed.abs() < 5.0 {
      self.speed = 0.0
      self.target = clamp_axis_range(self.current, self.run_min, self.run_max)
    }
    return self.current
  }
  let diff = self.target - self.current
  if diff.abs() < 0.1 {
    self.current = match self.snap_target {
      Some(st) => st
      None => self.target
    }
    self.is_running = false
  } else {
    self.current += diff * (elapsed_seconds * 15.0).min(1.0)
  }
  self.current
}

///|
/// Runtime physics state owned per `ScrollState` instance. Uses the player's
/// deterministic simulation clock (`scroll_clock`) instead of wall-clock time.
priv struct ScrollPhysicsRuntime {
  kind : ScrollPhysicsKind
  mut last_time : Double
  mut speed_x : Double
  mut speed_y : Double
  mut accel_x : Double
  mut accel_y : Double
  mut helper_x : ElasticAxisHelper?
  mut helper_y : ElasticAxisHelper?
}

///|
fn ScrollPhysicsRuntime::new(kind : ScrollPhysicsKind) -> ScrollPhysicsRuntime {
  {
    kind,
    last_time: 0.0,
    speed_x: 0.0,
    speed_y: 0.0,
    accel_x: 0.0,
    accel_y: 0.0,
    helper_x: None,
    helper_y: None,
  }
}

///|
fn ScrollPhysicsRuntime::running(self : ScrollPhysicsRuntime) -> Bool {
  (self.helper_x is Some(hx) && hx.is_running) ||
  (self.helper_y is Some(hy) && hy.is_running)
}

///|
fn ScrollPhysicsRuntime::clear_velocity(self : ScrollPhysicsRuntime) -> Unit {
  self.speed_x = 0.0
  self.speed_y = 0.0
}

///|
fn ScrollPhysicsRuntime::reset(
  self : ScrollPhysicsRuntime,
  now : Double,
) -> Unit {
  self.last_time = now
  self.clear_velocity()
  self.accel_x = 0.0
  self.accel_y = 0.0
  self.helper_x = None
  self.helper_y = None
}

///|
fn ScrollPhysicsRuntime::prepare(
  self : ScrollPhysicsRuntime,
  dir : Int32,
  now : Double,
) -> Unit {
  self.reset(now)
  if self.kind is PhysicsElastic(friction, speed_mul, elastic_factor) {
    if dir == 0 || dir == 2 {
      self.helper_x = Some(
        ElasticAxisHelper::new(friction, speed_mul, elastic_factor),
      )
    }
    if dir == 1 || dir == 2 {
      self.helper_y = Some(
        ElasticAxisHelper::new(friction, speed_mul, elastic_factor),
      )
    }
  }
}

///|
fn ScrollPhysicsRuntime::accumulate(
  self : ScrollPhysicsRuntime,
  dx : Double,
  dy : Double,
  now : Double,
) -> Unit {
  if self.kind is PhysicsNone {
    return
  }
  let elapsed = now - self.last_time
  self.last_time = now
  if elapsed > 0.0 && elapsed.is_finite() {
    let last_sx = self.speed_x
    let last_sy = self.speed_y
    let sx = dx / elapsed
    let sy = dy / elapsed
    if sx.is_finite() && sy.is_finite() {
      self.speed_x = sx
      self.speed_y = sy
      let ax = (last_sx + sx) / elapsed
      let ay = (last_sy + sy) / elapsed
      if ax.is_finite() {
        self.accel_x = ax
      }
      if ay.is_finite() {
        self.accel_y = ay
      }
    }
  }
}

///|
fn ScrollPhysicsRuntime::shift(
  self : ScrollPhysicsRuntime,
  dx : Double,
  dy : Double,
) -> Unit {
  if self.helper_x is Some(hx) {
    hx.shift(dx)
  }
  if self.helper_y is Some(hy) {
    hy.shift(dy)
  }
}

///|
fn ScrollPhysicsRuntime::target(
  self : ScrollPhysicsRuntime,
  horizontal~ : Bool,
) -> Double? {
  let helper = if horizontal { self.helper_x } else { self.helper_y }
  helper.map(axis => axis.target)
}

///|
fn ScrollPhysicsRuntime::scroll_to_position(
  self : ScrollPhysicsRuntime,
  cur_x : Double,
  cur_y : Double,
  target_x : Double,
  target_y : Double,
  min_x : Double,
  min_y : Double,
  max_x : Double,
  max_y : Double,
  horizontal : Bool,
  vertical : Bool,
) -> Unit {
  guard self.kind is PhysicsElastic(friction, speed_mul, elastic_factor) else {
    return
  }
  self.clear_velocity()
  self.accel_x = 0.0
  self.accel_y = 0.0
  fn move_axis(
    enabled : Bool,
    axis : ElasticAxisHelper?,
    start : Double,
    target : Double,
    lo : Double,
    hi : Double,
  ) -> ElasticAxisHelper? {
    guard enabled else { return None }
    let helper = match axis {
      Some(existing) => existing
      None => ElasticAxisHelper::new(friction, speed_mul, elastic_factor)
    }
    helper.scroll_to(start, target, lo, hi)
    Some(helper)
  }
  self.helper_x = move_axis(
    horizontal,
    self.helper_x,
    cur_x,
    target_x,
    min_x,
    max_x,
  )
  self.helper_y = move_axis(
    vertical,
    self.helper_y,
    cur_y,
    target_y,
    min_y,
    max_y,
  )
}

///|
fn ScrollPhysicsRuntime::advance(
  self : ScrollPhysicsRuntime,
  dt : Double,
  now : Double,
) -> (Double, Double) {
  fn step(axis : ElasticAxisHelper?) -> (Double, Double) {
    guard axis is Some(helper) else { return (0, 0) }
    let prev = helper.current
    (prev, helper.advance(dt))
  }
  let (prev_x, adv_x) = step(self.helper_x)
  let (prev_y, adv_y) = step(self.helper_y)
  if dt > 0.0 && dt.is_finite() {
    let sx = (adv_x - prev_x) / dt
    let sy = (adv_y - prev_y) / dt
    self.speed_x = if sx.is_finite() { sx } else { 0.0 }
    self.speed_y = if sy.is_finite() { sy } else { 0.0 }
  }
  if !self.running() {
    self.reset(now)
  }
  (adv_x, adv_y)
}
