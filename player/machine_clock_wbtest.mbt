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
  let layer : Layer = { states: [state], entry: 0, any: -1, durations: [], }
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
  let layer : Layer = { states: [state], entry: 0, any: -1, durations: [], }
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

///|
/// A store whose view model has the numbers `duration` and `t`, and three
/// interpolators: 0 eases over half a second, 1 over a quarter, and 2 over
/// the value of `t`.
fn duration_store() -> VmStore {
  let objects : Array[@rive.RivObject] = [
    { kind: 534, props: Map([(756, @rive.Float32(0.5))]), },
    { kind: 534, props: Map([(756, @rive.Float32(0.25))]), },
    { kind: 534, props: Map([(756, @rive.Float32(0.5))]), },
    {
      kind: 447,
      props: Map([(586, @rive.Uint(756U)), (588, @rive.Blob(b"\x00\x01"))]),
    },
    { kind: 435, props: Map([(557, @rive.Text("Root"))]), },
    { kind: 431, props: Map([(557, @rive.Text("duration"))]), },
    { kind: 431, props: Map([(557, @rive.Text("t"))]), },
    {
      kind: 437,
      props: Map([(4, @rive.Text("First")), (566, @rive.Uint(0U))]),
    },
    {
      kind: 442,
      props: Map([(554, @rive.Uint(0U)), (575, @rive.Float32(400.0))]),
    },
    {
      kind: 442,
      props: Map([(554, @rive.Uint(1U)), (575, @rive.Float32(0.5))]),
    },
  ]
  VmStore::new(extract_vm_catalog(objects))
}

///|
/// A layer with one transition whose duration is bound to `duration` through
/// converter `conv`.
fn duration_layer(conv : Int32) -> Layer {
  let states : Array[State] = []
  {
    states,
    entry: 0,
    any: -1,
    durations: [
      {
        slot: 0,
        once: false,
        flags: 0,
        converter_id: conv,
        source_path: [0, 0],
      },
    ],
  }
}

///|
test "a bound duration steps its converter once per clock step and sees a source changed in that step" {
  let store = duration_store()
  let inst = store.instantiate_default(0)
  let context = [inst]
  let states : Array[State] = []
  let layer : Layer = {
    states,
    entry: 0,
    any: -1,
    durations: [
      { slot: 0, once: false, flags: 0, converter_id: 0, source_path: [0, 0], },
      { slot: 1, once: false, flags: 0, converter_id: 1, source_path: [0, 0], },
    ],
  }
  let c = Cursor::new(layer)
  let frame = fn(dt : Double) -> Unit {
    store.ease_clock.begin(Some(dt), new_frame=true)
    c.refresh_durations(layer, store, context)
  }
  // The first frames with time take the value as it is.
  frame(0.05)
  assert_eq(c.bound_durations, [400.0, 400.0])
  frame(0.05)
  assert_eq(c.bound_durations, [400.0, 400.0])
  // A new target shows from the next frame. Each chain advances once, by a
  // tenth and a fifth of the way.
  store.set_number(inst, "duration", 1000.0)
  frame(0.05)
  assert_eq(c.bound_durations, [400.0, 400.0])
  // Read again in the same step, both answer that value...
  c.refresh_durations(layer, store, context)
  assert_eq(c.bound_durations, [400.0, 400.0])
  // ...until the source changes in the step, as an action of an earlier
  // transition can change it. Each chain takes the new target and answers the
  // value of its one advance, and the next frames step from there: a second
  // advance in the step would answer 434 and 456 at once.
  store.set_number(inst, "duration", 200.0)
  c.refresh_durations(layer, store, context)
  assert_eq(c.bound_durations, [460.0, 520.0])
  frame(0.05)
  assert_eq(c.bound_durations, [460.0, 520.0])
  frame(0.05)
  assert_eq(c.bound_durations, [434.0, 456.0])
}

///|
test "a bound duration takes a parameter changed in a step from its next read" {
  let store = duration_store()
  let inst = store.instantiate_default(0)
  let context = [inst]
  let layer = duration_layer(2)
  let c = Cursor::new(layer)
  let frame = fn(dt : Double) -> Unit {
    store.ease_clock.begin(Some(dt), new_frame=true)
    c.refresh_durations(layer, store, context)
  }
  frame(0.05)
  frame(0.05)
  store.set_number(inst, "duration", 1000.0)
  frame(0.05)
  assert_eq(c.bound_durations[0], 400.0)
  // The parameter changes within the step. The chain runs again without
  // advancing and answers the value of the advance it made, 460.
  store.set_number(inst, "t", 0.1)
  c.refresh_durations(layer, store, context)
  assert_eq(c.bound_durations[0], 460.0)
  // The next frame reads the new duration, and one more step ends the tween.
  frame(0.05)
  assert_eq(c.bound_durations[0], 460.0)
  frame(0.05)
  assert_eq(c.bound_durations[0], 1000.0)
}
