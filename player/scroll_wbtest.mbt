///|
test "nearest_snap_offset chooses closest item edge or padded end" {
  let snaps = [0.0, 210.0, 420.0, 630.0, 840.0, 1050.0, 1660.0]
  assert_eq(nearest_snap_offset(-125.0, -1240.0, snaps), -210.0)
  assert_eq(nearest_snap_offset(-80.0, -1240.0, snaps), 0.0)
  assert_eq(nearest_snap_offset(-1200.0, -1240.0, snaps), -1240.0)
  assert_eq(nearest_snap_offset(-1040.0, -1050.0, snaps), -1050.0)
}

///|
test "clamp_scroll_offset handles non-overflowing content and bounds" {
  assert_eq(clamp_scroll_offset(-50.0, 0.0), 0.0)
  assert_eq(clamp_scroll_offset(20.0, 0.0), 0.0)
  assert_eq(clamp_scroll_offset(50.0, -610.0), 0.0)
  assert_eq(clamp_scroll_offset(-120.0, -610.0), -120.0)
  assert_eq(clamp_scroll_offset(-999.0, -610.0), -610.0)
}

///|
test "invert_linear_delta maps scaled/rotated vectors and rejects singular matrices" {
  let scaled : Matrix = { a: 2.0, b: 0.0, c: 0.0, d: 4.0, x: 50.0, y: 100.0, }
  guard invert_linear_delta(scaled, pt(-20.0, -40.0)) is Some(d) else {
    fail("expected invertible matrix")
  }
  assert_eq(d.x, -10.0)
  assert_eq(d.y, -10.0)
  let singular : Matrix = { a: 0.0, b: 0.0, c: 0.0, d: 0.0, x: 0.0, y: 0.0, }
  assert_true(invert_linear_delta(singular, pt(10.0, 10.0)) is None)
}

///|
test "ElasticAxisHelper flings, respects zero-range gate, snaps to padded end and stays finite on huge dt" {
  // 1. Zero-range (content fits): never flings outward, only bounces home.
  let no_range = ElasticAxisHelper::new(2.5, 1.2, 0.66)
  no_range.run(-1_000_000.0, 0.0, 0.0, -3.0, [])
  let mut peak = 3.0
  let mut settled = -3.0
  for _ in 0..<200 {
    if !no_range.is_running {
      break
    }
    settled = no_range.advance(1.0 / 60.0)
    if settled.abs() > peak {
      peak = settled.abs()
    }
  }
  assert_false(no_range.is_running)
  assert_true(peak <= 3.001)
  assert_true(settled.abs() < 0.001)

  // Trailing viewport padding snap (-210 end vs -200 last item edge).
  let padded = ElasticAxisHelper::new(8.0, 1.0, 0.66)
  padded.run(-781_250.0, -210.0, 0.0, 0.0, [0.0, 100.0, 200.0])
  let mut last = 0.0
  for _ in 0..<500 {
    if !padded.is_running {
      break
    }
    last = padded.advance(0.016)
  }
  assert_false(padded.is_running)
  assert_true((last - -210.0).abs() < 0.5)

  // 3. Mid-content fling snaps to the nearest item, not the padded end.
  let mid = ElasticAxisHelper::new(8.0, 1.0, 0.66)
  mid.run(-343_750.0, -210.0, 0.0, 0.0, [0.0, 100.0, 200.0])
  let mut mid_last = 0.0
  for _ in 0..<500 {
    if !mid.is_running {
      break
    }
    mid_last = mid.advance(0.016)
  }
  assert_false(mid.is_running)
  assert_true((mid_last - -100.0).abs() < 0.5)

  // 4. Deterministic accel=-10000 at -100 with friction=8 settles to -103.072.
  let det = ElasticAxisHelper::new(8.0, 1.0, 0.66)
  det.run(-10_000.0, -1200.0, 0.0, -100.0, [])
  let mut det_pos = -100.0
  for _ in 0..<15 {
    if det.is_running {
      det_pos = det.advance(0.1)
    }
  }
  assert_false(det.is_running)
  assert_true((det_pos - -103.072).abs() < 0.001)

  // 5. Huge dt stays finite and settles in O(1): the velocity phase stops on
  // the first step, the settle lands on the second, and the third reports rest
  // (upstream leaves isRunning set until the step after it lands).
  let huge = ElasticAxisHelper::new(8.0, 1.0, 0.66)
  huge.run(-500_000.0, -610.0, 0.0, -50.0, [])
  let p1 = huge.advance(86400.0)
  let p2 = huge.advance(86400.0)
  let p3 = huge.advance(86400.0)
  assert_true(p1.is_finite() && p2.is_finite() && p3.is_finite())
  assert_true((p2 - -610.0).abs() < 0.001)
  assert_eq(p3, p2)
  assert_false(huge.is_running)
}

///|
test "extract_scroll and extract_scroll_bars validate hierarchy, physics and orphan warnings" {
  let make_obj = fn(
    kind : Int32,
    entries : Array[(Int32, @rive.RivValue)],
  ) -> @rive.RivObject {
    let props : Map[Int32, @rive.RivValue] = Map([])
    for e in entries {
      props[e.0] = e.1
    }
    { kind, props, }
  }
  // 0: Artboard, 1: Viewport(409), 2: Content(409), 3: ScrollConstraint(521),
  // 4: Track(409), 5: Thumb(409), 6: ScrollBarConstraint(522 -> 3)
  let objects = [
    make_obj(1, [(7, @rive.Float32(500.0)), (8, @rive.Float32(500.0))]),
    make_obj(409, [(5, @rive.Uint(0U))]),
    make_obj(409, [(5, @rive.Uint(1U))]),
    make_obj(521, [(5, @rive.Uint(2U)), (726, @rive.Uint(0U))]),
    make_obj(409, [(5, @rive.Uint(0U))]),
    make_obj(409, [(5, @rive.Uint(4U))]),
    make_obj(522, [(5, @rive.Uint(5U)), (725, @rive.Uint(3U))]),
  ]
  let children : Array[Array[Int32]] = [[1, 4], [2], [3], [], [5], [6], []]
  let phys_clamped : Array[ScrollPhysicsSpec] = [
    { kind: 524, friction: 8.0, speed_multiplier: 1.0, elastic_factor: 0.66, },
  ]
  let phys_elastic : Array[ScrollPhysicsSpec] = [
    { kind: 525, friction: 8.0, speed_multiplier: 1.0, elastic_factor: 0.66, },
  ]
  let phys_base : Array[ScrollPhysicsSpec] = [
    { kind: 523, friction: 8.0, speed_multiplier: 1.0, elastic_factor: 0.66, },
  ]

  let w_clamped : Set[String] = Set([])
  let s_clamped = extract_scroll(objects, children, phys_clamped, w_clamped)
  let b_clamped = extract_scroll_bars(objects, s_clamped, w_clamped)
  assert_eq(s_clamped.length(), 1)
  assert_eq(b_clamped.length(), 1)
  assert_true(w_clamped.is_empty())

  let w_elastic : Set[String] = Set([])
  let s_elastic = extract_scroll(objects, children, phys_elastic, w_elastic)
  let b_elastic = extract_scroll_bars(objects, s_elastic, w_elastic)
  assert_eq(s_elastic.length(), 1)
  assert_eq(b_elastic.length(), 1)
  assert_true(w_elastic.is_empty())

  // Unknown base ScrollPhysics (523) still warns ScrollPhysics.
  let w_base : Set[String] = Set([])
  ignore(extract_scroll(objects, children, phys_base, w_base))
  assert_true(w_base.contains("ScrollPhysics"))

  let virt_objects = [
    objects[0],
    objects[1],
    objects[2],
    make_obj(521, [(5, @rive.Uint(2U)), (850, @rive.Flag(true))]),
    objects[4],
    objects[5],
    objects[6],
  ]
  let w_virt : Set[String] = Set([])
  let s_virt = extract_scroll(virt_objects, children, phys_clamped, w_virt)
  let b_virt = extract_scroll_bars(virt_objects, s_virt, w_virt)
  assert_eq(s_virt.length(), 1)
  assert_eq(b_virt.length(), 1)
  assert_true(w_virt.is_empty())

  // Why: infinite scrolling requires a virtual window. Its dependent
  // scrollbar must stay inactive if the scroll constraint is rejected.
  virt_objects[3] = make_obj(521, [(5, @rive.Uint(2U)), (851, @rive.Flag(true))])
  let bad : Set[String] = Set([])
  let rejected = extract_scroll(virt_objects, children, phys_clamped, bad)
  assert_true(rejected.is_empty())
  assert_true(extract_scroll_bars(virt_objects, rejected, bad).is_empty())
  assert_true(bad.contains("ScrollConstraint"))
  assert_true(bad.contains("ScrollBarConstraint"))
}

///|
test "elastic settle finishes snap landing on same-frame zero pass and rebounds cleanly" {
  // 1. Large wheel snap step (dt=0.23 and dt=0.5): velocity phase ends on step
  // 1 and the non-NewFrame zero pass lands directly on snap_target (-1050).
  for dt in [0.23, 0.5] {
    let h = ElasticAxisHelper::new(8.0, 1.0, 0.66)
    h.run(0.0, -1240.0, 0.0, -1100.0, [
      0.0, 210.0, 420.0, 630.0, 840.0, 1050.0, 1660.0,
    ])
    ignore(h.advance(dt))
    let landed = h.advance(0.0)
    assert_false(h.is_running)
    assert_eq(landed, -1050.0)
  }

  // 2. Overscroll snap-back from +410 settles to 0 within 30 60Hz frames.
  let bounce = ElasticAxisHelper::new(8.0, 1.0, 0.66)
  bounce.run(656_000.0, -1240.0, 0.0, 410.0, [
    0.0, 210.0, 420.0, 630.0, 840.0, 1050.0, 1660.0,
  ])
  ignore(bounce.advance(0.0))
  ignore(bounce.advance(0.0))
  let mut cur = 410.0
  for _ in 0..<30 {
    if bounce.is_running {
      cur = bounce.advance(1.0 / 60.0)
    }
    if bounce.is_running {
      cur = bounce.advance(0.0)
    }
  }
  assert_false(bounce.is_running)
  assert_eq(cur, 0.0)
}
