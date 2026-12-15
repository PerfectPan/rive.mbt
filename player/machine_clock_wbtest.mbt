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

///|
/// A state playing `clip`, and the animation-less state of an entry.
fn exit_state(clip : Int32) -> State {
  {
    kind: 61,
    clip,
    driver: -1,
    driver_bindable: None,
    speed: 1.0,
    reset: false,
    sources: [],
    edges: [],
    fire_actions: [],
    actions: [],
  }
}

///|
/// Fifteen frames at sixty a second: a quarter of a second.
fn exit_clip(loop_mode : Int32, speed~ : Double = 1.0) -> @rive.Clip {
  {
    artboard: 0,
    name: "Clip",
    fps: 60,
    duration: 15,
    loop_mode,
    speed,
    start_frame: 0,
    end_frame: 15,
    quantize: false,
    tracks: [],
  }
}

///|
/// A transition that leaves once its state has played `exit` milliseconds.
fn exit_arc(exit : Double, percentage~ : Bool = false) -> Arc {
  {
    to: 1,
    flags: if percentage {
      12
    } else {
      4
    },
    duration: 0.0,
    duration_bind: None,
    exit_time: exit,
    exit_source: -1,
    interpolator_id: -1,
    interpolator: None,
    conditions: [],
    vm_conditions: [],
    focus_conditions: [],
    fire_actions: [],
    actions: [],
  }
}

///|
test "the exit clock adds each step in single precision as the reference does" {
  let state = exit_state(0)
  let layer : Layer = { states: [state], entry: 0, any: -1, durations: [], }
  let c = Cursor::new(layer)
  // Why: the totals are those the reference's animation instance reports for
  // the same steps. A step without time leaves both where they were.
  let steps = [0.016, 0.0, 0.05, 0.075]
  let last = [0.0, 0.0, 0.01600000076, 0.06599999964]
  let total = [0.01600000076, 0.01600000076, 0.06599999964, 0.1410000026]
  let clips = [exit_clip(1)]
  for i, dt in steps {
    ignore(c.advance(dt, state~, clips~))
    assert_eq(
      c.travel_before.to_double(),
      Float::from_double(last[i]).to_double(),
    )
    assert_eq(c.travel.to_double(), Float::from_double(total[i]).to_double())
  }
  // A quarter of a second ends 0.051 s into the fifth step: the time that is
  // left is what the next state's instance starts with. The reference reports
  // 0.0509999916; the remainder is measured in double here, which is within
  // one unit of single precision of the reference's rounded operations.
  ignore(c.advance(0.16, state~, clips~))
  assert_eq(
    c.travel_before.to_double(),
    Float::from_double(0.1410000026).to_double(),
  )
  assert_true(c.travel > Float::from_double(0.25))
  assert_true((c.spilled - 0.051).abs() < 1.0e-6)
  assert_true(
    (state_travel_step(c.spilled, state, clips[0]).to_double() - 0.0509999916).abs() <
    1.0e-7,
  )
  // At half speed each step adds 0.025 s, which has no exact single precision
  // form: ten of them come to just past a quarter, not just short of it.
  let slow_clips = [exit_clip(1, speed=0.5)]
  let d = Cursor::new(layer)
  let totals = [
    0.02500000037, 0.05000000075, 0.07500000298, 0.1000000015, 0.125, 0.150000006,
    0.1750000119, 0.2000000179, 0.2250000238, 0.2500000298,
  ]
  for value in totals {
    ignore(d.advance(0.05, state~, clips=slow_clips))
    assert_eq(d.travel.to_double(), Float::from_double(value).to_double())
  }
}

///|
test "an exit time is met once per loop, in the loop the time before the step was in" {
  let state = exit_state(0)
  let layer : Layer = { states: [state], entry: 0, any: -1, durations: [], }
  let c = Cursor::new(layer)
  let clips = [exit_clip(1)]
  let arc = exit_arc(250.0)
  let step = fn(dt : Double) -> Bool {
    ignore(c.advance(dt, state~, clips~))
    c.crossed_exit_time(arc, state, clips)
  }
  for _ in 0..<4 {
    assert_false(step(0.05))
  }
  assert_true(step(0.05))
  // Past the point is not at it: the loop it was crossed in has gone by, as
  // it has for a mix that could not be interrupted. The next loop brings it.
  for _ in 0..<4 {
    assert_false(step(0.05))
  }
  assert_true(step(0.05))
  // An advance without time, as a settling pass makes, still finds the
  // crossing of its frame.
  assert_true(step(0.0))
  assert_false(step(0.05))
  // A one-shot animation plays its point once, and from then on has passed it.
  let once = Cursor::new(layer)
  let once_clips = [exit_clip(0)]
  let once_arc = exit_arc(250.0)
  let once_step = fn(dt : Double) -> Bool {
    ignore(once.advance(dt, state~, clips=once_clips))
    once.crossed_exit_time(once_arc, state, once_clips)
  }
  for _ in 0..<4 {
    assert_false(once_step(0.05))
  }
  for _ in 0..<8 {
    assert_true(once_step(0.05))
  }
  // So does a point past the whole clip, on a looping one.
  let far = Cursor::new(layer)
  let far_arc = exit_arc(400.0)
  let far_step = fn(dt : Double) -> Bool {
    ignore(far.advance(dt, state~, clips~))
    far.crossed_exit_time(far_arc, state, clips)
  }
  for _ in 0..<7 {
    assert_false(far_step(0.05))
  }
  for _ in 0..<4 {
    assert_true(far_step(0.05))
  }
}

///|
test "a bound duration reads a cell the host synced in the same frame as the frame before left it" {
  let store = duration_store()
  let model = store.instantiate_default(0)
  let layer = duration_layer(-1)
  let c = Cursor::new(layer)
  let read = fn(deferred : HostSyncs) -> Unit {
    c.refresh_durations(layer, store, [model], deferred~)
  }
  let frame = fn(deferred : HostSyncs) -> Unit {
    store.ease_clock.begin(Some(0.05), new_frame=true)
    read(deferred)
  }
  frame([])
  assert_eq(c.bound_durations[0], 400.0)
  // The host's value for the cell changes and a sync carries it in. The frame
  // of the sync still answers the value of the frame before, however often it
  // is read; the next frame answers the new one.
  store.set_number(model, "duration", 1000.0)
  let synced = [
    { cell: (model, 0), seq: store.instances[model].cells[0].changed_seq, },
  ]
  frame(synced)
  assert_eq(c.bound_durations[0], 400.0)
  read(synced)
  assert_eq(c.bound_durations[0], 400.0)
  frame([])
  assert_eq(c.bound_durations[0], 1000.0)
  // A cell that changed in any other way is read at once.
  store.set_number(model, "duration", 200.0)
  frame([])
  assert_eq(c.bound_durations[0], 200.0)
  // A bind that has not read its cell before takes the cell as it is.
  let fresh = Cursor::new(layer)
  store.set_number(model, "duration", 700.0)
  store.ease_clock.begin(Some(0.05), new_frame=true)
  fresh.refresh_durations(layer, store, [model], deferred=[
    { cell: (model, 0), seq: store.instances[model].cells[0].changed_seq, },
  ])
  assert_eq(fresh.bound_durations[0], 700.0)
  // Within one step the bind moves to another cell that carries the same
  // counter, as one just made does while the first was never written. The
  // read of the first cell does not stand for it: the new cell has no value
  // of the frame before and is taken as it is.
  let late = duration_store()
  let first = late.instantiate_default(0)
  let second = late.instantiate_default(0)
  late.instances[second].cells[0].number = 900.0
  assert_eq(
    late.instances[first].cells[0].changed_seq,
    late.instances[second].cells[0].changed_seq,
  )
  let moved_layer = duration_layer(-1)
  let moved = Cursor::new(moved_layer)
  late.ease_clock.begin(Some(0.05), new_frame=true)
  moved.refresh_durations(moved_layer, late, [first], deferred=[])
  let moved_read = fn(inst : Int32) -> Unit {
    moved.refresh_durations(moved_layer, late, [inst], deferred=[
      { cell: (inst, 0), seq: late.instances[inst].cells[0].changed_seq, },
    ])
  }
  late.ease_clock.begin(Some(0.05), new_frame=true)
  moved_read(first)
  assert_eq(moved.bound_durations[0], 400.0)
  moved_read(second)
  assert_eq(moved.bound_durations[0], 900.0)
}

///|
test "a rebind of the host keeps what the durations on an artboard's local models had made" {
  let store = duration_store()
  let before = store.instantiate_default(0)
  let after = store.instantiate_default(0)
  let layer = duration_layer(0)
  let frame = fn(c : Cursor, inst : Int32, deferred : HostSyncs) -> Unit {
    store.ease_clock.begin(Some(0.05), new_frame=true)
    c.refresh_durations(layer, store, [inst], deferred~)
  }
  let kept = Cursor::new(layer)
  frame(kept, before, [])
  frame(kept, before, [])
  store.set_number(before, "duration", 1000.0)
  frame(kept, before, [])
  assert_eq(kept.bound_durations[0], 400.0)
  // The host rebinds: the model comes back as another instance that holds
  // the new host's value, and the frame of the rebind counts it as the host's
  // write. The tween is still on its way to the 1000 the frame before took.
  kept.park_durations()
  assert_eq(kept.bound_durations[0], 0.0)
  let state = kept.parked.unwrap()
  kept.parked = None
  kept.unpark_durations(state, [(before, after)])
  frame(kept, after, [
    { cell: (after, 0), seq: store.instances[after].cells[0].changed_seq, },
  ])
  assert_eq(kept.bound_durations[0], 460.0)
  frame(kept, after, [])
  assert_eq(kept.bound_durations[0], 520.0)
  // A duration whose source the rebind replaced outright has nothing to come
  // back to and starts over.
  let replaced = Cursor::new(layer)
  store.set_number(before, "duration", 400.0)
  frame(replaced, before, [])
  frame(replaced, before, [])
  store.set_number(before, "duration", 1000.0)
  frame(replaced, before, [])
  assert_eq(replaced.bound_durations[0], 400.0)
  replaced.park_durations()
  let lost = replaced.parked.unwrap()
  replaced.parked = None
  replaced.unpark_durations(lost, [])
  assert_eq(replaced.bound_durations[0], 0.0)
  assert_true(replaced.bound_eases[0] is None)
  assert_true(replaced.bound_reads[0] is None)
}
