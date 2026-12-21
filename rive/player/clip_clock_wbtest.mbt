///|
fn clock_probe(quantize~ : Bool = false, mode~ : UInt32 = 0U) -> Player raise {
  let objects = [
    rig_obj(1, [(7, @rive.Float32(100)), (8, @rive.Float32(100))]),
    rig_obj(127, [(4, @rive.Text("n")), (5, @rive.Uint(0U))]),
    rig_obj(613, [(4, @rive.Text("pulse")), (5, @rive.Uint(0U))]),
    rig_obj(31, [
      (55, @rive.Text("Drive")),
      (56, @rive.Uint(60U)),
      (57, @rive.Uint(120U)),
      (59, @rive.Uint(mode)),
      (376, @rive.Flag(quantize)),
    ]),
    rig_obj(25, [(51, @rive.Uint(1U))]),
    rig_obj(26, [(53, @rive.Uint(243U))]),
  ]
  for (frame, value) in [(0U, 0.0), (30U, 100.0), (60U, -100.0)] {
    objects.push(
      rig_obj(30, [
        (67, @rive.Uint(frame)),
        (68, @rive.Uint(1U)),
        (70, @rive.Float32(value)),
      ]),
    )
  }
  objects.append([
    rig_obj(25, [(51, @rive.Uint(2U))]),
    rig_obj(26, [(53, @rive.Uint(869U))]),
    rig_obj(171, [(67, @rive.Uint(2U))]),
    rig_obj(171, [(67, @rive.Uint(60U))]),
  ])
  load(invalid_encode(objects)).play(clip=0)
}

///|
test "linear values round the accumulated seconds and each interpolation step" {
  let p = clock_probe()
  for _ in 0..<5 {
    p.advance(0.016)
  }
  assert_eq(
    p.component_value("n", 243),
    Some(@rive.Float32(16.000001907348633)),
  )
  for _ in 5..<42 {
    p.advance(0.016)
  }
  // A fused multiply-add gives 31.20009994506836 here.
  assert_eq(
    p.component_value("n", 243),
    Some(@rive.Float32(31.200096130371094)),
  )
}

///|
test "a seek preserves subframe time and the return direction" {
  let p = clock_probe(quantize=true, mode=2U)
  p.seek(0.024)
  assert_eq(p.picture().frames, [1.0])
  p.advance(0.010)
  assert_eq(p.picture().frames, [2.0])
  assert_eq(p.component_value("pulse", 870), Some(@rive.Uint(1U)))
  p.seek(2.75)
  assert_eq(p.component_value("pulse", 870), Some(@rive.Uint(1U)))
  assert_eq(p.picture().frames, [75.0])
  p.advance(0.25)
  assert_eq(p.picture().frames, [60.0])
  assert_eq(p.component_value("pulse", 870), Some(@rive.Uint(2U)))
}

///|
test "large reflected steps cap callback ranges and resume in the right direction" {
  let span : ClipSpan = { fps: 4.0, start: 4.0, end: 8.0, }
  for (step, first) in [(65.25, 1.75), (-65.25, 1.25)] {
    let clock = ClipClock::new()
    let mut ranges = 0
    let record = fn(_ : Float, _ : Float, _ : Bool) { ranges += 1 }
    clock.advance(span, 2, Float::from_double(step), step > 0, record)
    assert_eq(ranges, MAX_LOOP_CALLBACK_WRAPS + 1)
    assert_eq(clock.time.map(t => t.to_double()), Some(first))
    let dt : Float = if step > 0 { 0.25 } else { -0.25 }
    clock.advance(span, 2, dt, step > 0, record)
    assert_eq(clock.time.map(t => t.to_double()), Some(1.5))
    let before = ranges
    clock.advance(span, 2, Float::from_double(3.0e38), true, record)
    assert_eq(ranges, before)
    assert_true(clock.time is None)
  }
}
