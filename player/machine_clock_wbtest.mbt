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
