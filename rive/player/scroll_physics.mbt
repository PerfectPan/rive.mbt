///|
/// Backboard scroll physics record in file order: 523 ScrollPhysics,
/// 524 ClampedScrollPhysics, 525 ElasticScrollPhysics. Addressed by
/// `ScrollConstraint::physicsId` (726).
priv struct ScrollPhysicsSpec {
  kind : Int32
  friction : Double
  speed_multiplier : Double
  elastic_factor : Double
}

///|
fn is_scroll_physics_kind(kind : Int32) -> Bool {
  kind == 523 || kind == 524 || kind == 525
}

///|
fn scroll_physics_spec(obj : @rive.RivObject) -> ScrollPhysicsSpec {
  let raw_friction = number(obj.props.get(728), 8.0)
  let raw_speed_mul = number(obj.props.get(729), 1.0)
  let raw_elastic = number(obj.props.get(730), 0.66)
  {
    kind: obj.kind,
    friction: if raw_friction.is_finite() && raw_friction > 0.0 {
      raw_friction
    } else {
      8.0
    },
    speed_multiplier: if raw_speed_mul.is_finite() {
      raw_speed_mul
    } else {
      1.0
    },
    elastic_factor: if raw_elastic.is_finite() && raw_elastic > 0.0 {
      raw_elastic
    } else {
      0.66
    },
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
  if !value.is_finite() {
    return 0.0
  }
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
  if !value.is_finite() {
    return 0.0
  }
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
  mut is_running : Bool
  mut last_time : Double
  mut speed_x : Double
  mut speed_y : Double
  mut accel_x : Double
  mut accel_y : Double
  mut helper_x : ElasticAxisHelper?
  mut helper_y : ElasticAxisHelper?
  mut clamped_x : Double
  mut clamped_y : Double
}

///|
fn ScrollPhysicsRuntime::new(kind : ScrollPhysicsKind) -> ScrollPhysicsRuntime {
  {
    kind,
    is_running: false,
    last_time: 0.0,
    speed_x: 0.0,
    speed_y: 0.0,
    accel_x: 0.0,
    accel_y: 0.0,
    helper_x: None,
    helper_y: None,
    clamped_x: 0.0,
    clamped_y: 0.0,
  }
}

///|
fn ScrollPhysicsRuntime::has_physics(self : ScrollPhysicsRuntime) -> Bool {
  !(self.kind is PhysicsNone)
}

///|
fn ScrollPhysicsRuntime::enabled(self : ScrollPhysicsRuntime) -> Bool {
  match self.kind {
    PhysicsElastic(_, _, _) =>
      self.helper_x is Some(_) || self.helper_y is Some(_)
    PhysicsClamped => self.is_running
    PhysicsNone => false
  }
}

///|
fn ScrollPhysicsRuntime::running(self : ScrollPhysicsRuntime) -> Bool {
  match self.kind {
    PhysicsElastic(_, _, _) =>
      (self.helper_x is Some(hx) && hx.is_running) ||
      (self.helper_y is Some(hy) && hy.is_running)
    PhysicsClamped => self.is_running
    PhysicsNone => false
  }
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
  self.speed_x = 0.0
  self.speed_y = 0.0
  self.accel_x = 0.0
  self.accel_y = 0.0
  self.is_running = false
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
fn ScrollPhysicsRuntime::clamp(
  self : ScrollPhysicsRuntime,
  min_x : Double,
  min_y : Double,
  max_x : Double,
  max_y : Double,
  val_x : Double,
  val_y : Double,
) -> (Double, Double) {
  match self.kind {
    PhysicsElastic(_, _, _) => {
      let cx = match self.helper_x {
        Some(hx) => hx.clamp(min_x, max_x, val_x)
        None => 0.0
      }
      let cy = match self.helper_y {
        Some(hy) => hy.clamp(min_y, max_y, val_y)
        None => 0.0
      }
      (cx, cy)
    }
    PhysicsClamped | PhysicsNone =>
      (
        clamp_axis_range(val_x, min_x, max_x),
        clamp_axis_range(val_y, min_y, max_y),
      )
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
fn ScrollPhysicsRuntime::run(
  self : ScrollPhysicsRuntime,
  min_x : Double,
  min_y : Double,
  max_x : Double,
  max_y : Double,
  val_x : Double,
  val_y : Double,
  snaps_x : Array[Double],
  snaps_y : Array[Double],
  content_w~ : Double = 0.0,
  content_h~ : Double = 0.0,
) -> Unit {
  match self.kind {
    PhysicsNone => ()
    PhysicsClamped => {
      self.is_running = true
      self.clamped_x = clamp_axis_range(val_x, min_x, max_x)
      self.clamped_y = clamp_axis_range(val_y, min_y, max_y)
    }
    PhysicsElastic(_, _, _) => {
      self.is_running = true
      if self.helper_x is Some(hx) {
        hx.run(
          self.accel_x,
          min_x,
          max_x,
          val_x,
          snaps_x,
          content_size=content_w,
        )
      }
      if self.helper_y is Some(hy) {
        hy.run(
          self.accel_y,
          min_y,
          max_y,
          val_y,
          snaps_y,
          content_size=content_h,
        )
      }
    }
  }
}

///|
fn ScrollPhysicsRuntime::has_target_x(self : ScrollPhysicsRuntime) -> Bool {
  match self.kind {
    PhysicsElastic(_, _, _) => self.helper_x is Some(_)
    PhysicsClamped | PhysicsNone => false
  }
}

///|
fn ScrollPhysicsRuntime::has_target_y(self : ScrollPhysicsRuntime) -> Bool {
  match self.kind {
    PhysicsElastic(_, _, _) => self.helper_y is Some(_)
    PhysicsClamped | PhysicsNone => false
  }
}

///|
fn ScrollPhysicsRuntime::target_x(self : ScrollPhysicsRuntime) -> Double {
  match self.helper_x {
    Some(hx) => hx.target
    None => 0.0
  }
}

///|
fn ScrollPhysicsRuntime::target_y(self : ScrollPhysicsRuntime) -> Double {
  match self.helper_y {
    Some(hy) => hy.target
    None => 0.0
  }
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
  match self.kind {
    PhysicsElastic(friction, speed_mul, elastic_factor) => {
      self.speed_x = 0.0
      self.speed_y = 0.0
      self.accel_x = 0.0
      self.accel_y = 0.0
      if horizontal {
        let hx = match self.helper_x {
          Some(existing) => existing
          None => ElasticAxisHelper::new(friction, speed_mul, elastic_factor)
        }
        hx.scroll_to(cur_x, target_x, min_x, max_x)
        self.helper_x = Some(hx)
      } else {
        self.helper_x = None
      }
      if vertical {
        let hy = match self.helper_y {
          Some(existing) => existing
          None => ElasticAxisHelper::new(friction, speed_mul, elastic_factor)
        }
        hy.scroll_to(cur_y, target_y, min_y, max_y)
        self.helper_y = Some(hy)
      } else {
        self.helper_y = None
      }
      self.is_running = horizontal || vertical
    }
    PhysicsClamped | PhysicsNone => ()
  }
}

///|
fn ScrollPhysicsRuntime::advance(
  self : ScrollPhysicsRuntime,
  dt : Double,
  now : Double,
) -> (Double, Double) {
  match self.kind {
    PhysicsNone => (0.0, 0.0)
    PhysicsClamped => {
      self.is_running = false
      self.speed_x = 0.0
      self.speed_y = 0.0
      (self.clamped_x, self.clamped_y)
    }
    PhysicsElastic(_, _, _) => {
      let prev_x = match self.helper_x {
        Some(hx) => hx.current
        None => 0.0
      }
      let prev_y = match self.helper_y {
        Some(hy) => hy.current
        None => 0.0
      }
      let adv_x = match self.helper_x {
        Some(hx) => hx.advance(dt)
        None => 0.0
      }
      let adv_y = match self.helper_y {
        Some(hy) => hy.advance(dt)
        None => 0.0
      }
      if dt > 0.0 && dt.is_finite() {
        let sx = (adv_x - prev_x) / dt
        let sy = (adv_y - prev_y) / dt
        self.speed_x = if sx.is_finite() { sx } else { 0.0 }
        self.speed_y = if sy.is_finite() { sy } else { 0.0 }
      }
      let run_x = self.helper_x is Some(hx) && hx.is_running
      let run_y = self.helper_y is Some(hy) && hy.is_running
      if !run_x && !run_y {
        self.reset(now)
      }
      (adv_x, adv_y)
    }
  }
}
