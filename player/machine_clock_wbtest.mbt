///|
test "only the step crossing the working range leaves time for the next state" {
  let state : State = {
    kind: 61,
    clip: 0,
    driver: -1,
    driver_bindable: None,
    speed: 1.0,
    reset: false,
    sources: [],
    edges: [],
    fire_actions: [],
    actions: [],
  }
  let clip : @rive.Clip = {
    artboard: 0,
    name: "Window",
    fps: 20,
    duration: 60,
    loop_mode: 0,
    speed: 1.0,
    start_frame: 10,
    end_frame: 30,
    quantize: false,
    tracks: [],
  }
  for speed in [2.0, -2.0] {
    let clips = [{ ..clip, speed, }]
    assert_eq(cursor_spilled_time(0.25, 0.375, state, clips), 0.125)
    assert_eq(cursor_spilled_time(0.5, 0.625, state, clips), 0.0)
    assert_eq(cursor_spilled_time(0.25, 0.25, state, clips), 0.0)
  }
  assert_eq(
    cursor_spilled_time(0.0, 2.0, state, [{ ..clip, speed: 0.0, }]),
    0.0,
  )
  let looped = { ..clip, loop_mode: 1, speed: 2.0, }
  assert_eq(cursor_spilled_time(0.0, 1.125, state, [looped]), 0.125)
  assert_eq(cursor_spilled_time(1.125, 0.125, state, [looped]), 0.0)
  // Why: the reference carries ping-pong's last reflection in clip seconds.
  let ping_pong = { ..looped, loop_mode: 2, }
  assert_eq(cursor_spilled_time(0.0, 1.125, state, [ping_pong]), 0.25)
}

///|
test "a bound duration is whole milliseconds and never negative" {
  assert_eq(bound_duration_ms(166.6), 167.0)
  assert_eq(bound_duration_ms(500.0), 500.0)
  assert_eq(bound_duration_ms(-2.0), 0.0)
  assert_eq(bound_duration_ms(-0.4), 0.0)
  assert_eq(bound_duration_ms(1.0e20), 4294967295.0)
  assert_eq(mix_seconds(500.0, false, Float::from_double(2.0)), 0.5)
  assert_eq(mix_seconds(25.0, true, Float::from_double(2.0)), 0.5)
  // Why: the percentage is of the departing animation, not a fixed one.
  assert_eq(mix_seconds(25.0, true, Float::from_double(1.0)), 0.25)
  assert_eq(mix_seconds(25.0, true, Float::from_double(0.0)), 0.0)
}

///|
test "the mix accumulates in single precision and ends on the reference's frame" {
  let state : State = {
    kind: 61,
    clip: 0,
    driver: -1,
    driver_bindable: None,
    speed: 1.0,
    reset: false,
    sources: [],
    edges: [],
    fire_actions: [],
    actions: [],
  }
  let clip : @rive.Clip = {
    artboard: 0,
    name: "Window",
    fps: 60,
    duration: 60,
    loop_mode: 0,
    speed: 1.0,
    start_frame: 0,
    end_frame: 30,
    quantize: false,
    tracks: [],
  }
  let arc : Arc = {
    to: 1,
    flags: 0,
    duration: 800.0,
    duration_bind: None,
    exit_time: 0.0,
    exit_source: 0,
    interpolator_id: -1,
    interpolator: None,
    conditions: [],
    vm_conditions: [],
    focus_conditions: [],
    fire_actions: [],
    actions: [],
  }
  let layer : Layer = { states: [state], entry: 0, any: -1, duration_binds: 0, }
  let clips = [clip]
  let started = fn(milliseconds : Double) {
    let c = Cursor::new(layer)
    c.previous = 0
    c.mix = 0.0
    c.duration = mix_seconds(milliseconds, false, Float::from_double(0.0))
    c.active_transition = Some(arc)
    c.transition_completed = false
    c
  }
  // Why: fifty shares of 0.016 s over 0.8 s fall just short of 1 in single
  // precision, so the reference ends this mix one frame later.
  let slow = started(800.0)
  for _ in 0..<50 {
    assert_true(slow.advance(0.016, state~, clips~) is None)
  }
  assert_eq(slow.previous, 0)
  assert_true(slow.mix < 1.0)
  assert_true(slow.advance(0.016, state~, clips~) is Some(_))
  assert_eq(slow.previous, -1)
  assert_eq(slow.mix, 1.0)
  let quick = started(400.0)
  for _ in 0..<24 {
    ignore(quick.advance(0.016, state~, clips~))
  }
  assert_eq(quick.previous, 0)
  assert_true(quick.advance(0.016, state~, clips~) is Some(_))
  // Why: a step of zero never ends a mix, however short its duration is.
  let held = started(1.0)
  ignore(held.advance(0.0, state~, clips~))
  assert_eq(held.mix, 0.0)
  assert_eq(held.previous, 0)
  // Why: a duration that changes mid-transition rescales only the remaining mix.
  let rescaled = started(500.0)
  ignore(rescaled.advance(0.125, state~, clips~))
  assert_eq(rescaled.mix, 0.25)
  rescaled.duration = 0.25
  ignore(rescaled.advance(0.125, state~, clips~))
  assert_eq(rescaled.mix, 0.75)
  // Why: a duration of zero ends the mix without completing the transition.
  rescaled.duration = 0.0
  ignore(rescaled.advance(0.0, state~, clips~))
  assert_eq(rescaled.mix, 1.0)
  assert_eq(rescaled.previous, 0)
  assert_true(rescaled.transition_completed == false)
  rescaled.duration = 0.5
  assert_true(rescaled.advance(0.0, state~, clips~) is Some(_))
  assert_true(rescaled.transition_completed)
}

///|
test "only the mix in progress decides whether it can be cut short" {
  let state : State = {
    kind: 61,
    clip: 0,
    driver: -1,
    driver_bindable: None,
    speed: 1.0,
    reset: false,
    sources: [],
    edges: [],
    fire_actions: [],
    actions: [],
  }
  let layer : Layer = { states: [state], entry: 0, any: -1, duration_binds: 0, }
  let arc : Arc = {
    to: 1,
    flags: 0,
    duration: 300.0,
    duration_bind: None,
    exit_time: 0.0,
    exit_source: 0,
    interpolator_id: -1,
    interpolator: None,
    conditions: [],
    vm_conditions: [],
    focus_conditions: [],
    fire_actions: [],
    actions: [],
  }
  let c = Cursor::new(layer)
  assert_true(c.can_interrupt())
  c.previous = 0
  c.mix = 0.5
  c.duration = 0.3
  c.active_transition = Some(arc)
  assert_false(c.can_interrupt())
  c.active_transition = Some({ ..arc, flags: 32, })
  assert_true(c.can_interrupt())
  c.duration = 0.0
  assert_true(c.can_interrupt())
}
