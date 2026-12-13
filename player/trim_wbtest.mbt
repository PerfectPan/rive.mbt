///|
#callsite(autofill(loc))
fn assert_near(
  actual : Double,
  expected : Double,
  tol : Double,
  loc~ : SourceLoc,
) -> Unit raise {
  guard actual.is_close(
    expected,
    relative_tolerance=0.0,
    absolute_tolerance=tol,
  ) else {
    fail("expected \{expected} +/- \{tol}, got \{actual}", loc~)
  }
}

///|
fn assert_pt_near(
  seg : Array[Double],
  x : Double,
  y : Double,
  tol : Double,
) -> Unit raise {
  let n = seg.length()
  assert_true(n >= 2)
  assert_near(seg[n - 2], x, tol)
  assert_near(seg[n - 1], y, tol)
}

///|
fn measured_len(c : Contour) -> Double {
  match measure_contour(c) {
    Some(m) => m.length
    None => 0.0
  }
}

///|
fn wb_square(x : Double, y : Double, size : Double) -> Contour {
  {
    segments: [[x, y], [x + size, y], [x + size, y + size], [x, y + size]],
    closed: true,
  }
}

///|
fn wb_circle(r : Double) -> Contour {
  let k = r * 0.5522847498307936
  {
    segments: [
      [0.0, -r],
      [k, -r, r, -k, r, 0.0],
      [r, k, k, r, 0.0, r],
      [-k, r, -r, k, -r, 0.0],
      [-r, -k, -k, -r, 0.0, -r],
    ],
    closed: true,
  }
}

///|
test "trim straight lines sequential vs synchronized across contours" {
  let c1 : Contour = { segments: [[0.0, 0.0], [100.0, 0.0]], closed: false, }
  let c2 : Contour = { segments: [[0.0, 50.0], [300.0, 50.0]], closed: false, }
  let paths = [c1, c2]

  // Sequential: total length 400, [0.125, 0.625] -> [50, 250]
  let seq = trim_contours(paths, 0.125, 0.625, 0.0, 1, false)
  assert_eq(seq.length(), 2)
  assert_eq(seq[0].closed, false)
  assert_eq(seq[0].segments.length(), 2)
  assert_pt_near(seq[0].segments[0], 50.0, 0.0, 1.0e-6)
  assert_pt_near(seq[0].segments[1], 100.0, 0.0, 1.0e-6)
  assert_eq(seq[1].closed, false)
  assert_eq(seq[1].segments.length(), 2)
  assert_pt_near(seq[1].segments[0], 0.0, 50.0, 1.0e-6)
  assert_pt_near(seq[1].segments[1], 150.0, 50.0, 1.0e-6)

  // Synchronized: [0.25, 0.75] independently on each contour
  let sync = trim_contours(paths, 0.25, 0.75, 0.0, 2, false)
  assert_eq(sync.length(), 2)
  assert_pt_near(sync[0].segments[0], 25.0, 0.0, 1.0e-6)
  assert_pt_near(sync[0].segments[1], 75.0, 0.0, 1.0e-6)
  assert_pt_near(sync[1].segments[0], 75.0, 50.0, 1.0e-6)
  assert_pt_near(sync[1].segments[1], 225.0, 50.0, 1.0e-6)

  // Swapped start/end matches normal order in both modes
  let seq_swap = trim_contours(paths, 0.625, 0.125, 0.0, 1, false)
  assert_eq(seq_swap.length(), 2)
  assert_pt_near(seq_swap[0].segments[0], 50.0, 0.0, 1.0e-6)
  assert_pt_near(seq_swap[1].segments[1], 150.0, 50.0, 1.0e-6)

  let sync_swap = trim_contours(paths, 0.75, 0.25, 0.0, 2, false)
  assert_eq(sync_swap.length(), 2)
  assert_pt_near(sync_swap[0].segments[0], 25.0, 0.0, 1.0e-6)
  assert_pt_near(sync_swap[1].segments[1], 225.0, 50.0, 1.0e-6)
}

///|
test "trim closing edge implicit vs explicit and negative offset wrap" {
  let implicit_sq = wb_square(0.0, 0.0, 10.0)
  let explicit_sq : Contour = {
    segments: [[0.0, 0.0], [10.0, 0.0], [10.0, 10.0], [0.0, 10.0], [0.0, 0.0]],
    closed: true,
  }
  assert_near(measured_len(implicit_sq), 40.0, 1.0e-6)
  assert_near(measured_len(explicit_sq), 40.0, 1.0e-6)

  // Last quarter [0.75, 1.0] must be the closing edge (0,10) -> (0,0)
  for sq in [implicit_sq, explicit_sq] {
    let tail = trim_contours([sq], 0.75, 1.0, 0.0, 1, false)
    assert_eq(tail.length(), 1)
    assert_eq(tail[0].closed, false)
    assert_eq(tail[0].segments.length(), 2)
    assert_pt_near(tail[0].segments[0], 0.0, 10.0, 1.0e-6)
    assert_pt_near(tail[0].segments[1], 0.0, 0.0, 1.0e-6)
  }

  // Negative offset -0.25 equals +0.75 and -3.25; closed contour joins across seam
  for mode in [1, 2] {
    for off in [-0.25, 0.75, -3.25, 2.75] {
      let wrapped = trim_contours([implicit_sq], 0.0, 0.5, off, mode, false)
      assert_eq(wrapped.length(), 1)
      assert_eq(wrapped[0].closed, false)
      assert_eq(wrapped[0].segments.length(), 3)
      assert_pt_near(wrapped[0].segments[0], 0.0, 10.0, 1.0e-6)
      assert_pt_near(wrapped[0].segments[1], 0.0, 0.0, 1.0e-6)
      assert_pt_near(wrapped[0].segments[2], 10.0, 0.0, 1.0e-6)
    }
  }
}

///|
test "trim wrap splits open contours and merges closed contours across multi-contour" {
  // Open polyline length 20, offset 0.75, span [0, 0.5] -> [15, 20] and [0, 5]
  let open_poly : Contour = {
    segments: [[0.0, 0.0], [10.0, 0.0], [10.0, 10.0]],
    closed: false,
  }
  for mode in [1, 2] {
    let split = trim_contours([open_poly], 0.0, 0.5, 0.75, mode, false)
    assert_eq(split.length(), 2)
    assert_eq(split[0].closed, false)
    assert_eq(split[1].closed, false)
    assert_pt_near(split[0].segments[0], 10.0, 5.0, 1.0e-6)
    assert_pt_near(split[0].segments[1], 10.0, 10.0, 1.0e-6)
    assert_pt_near(split[1].segments[0], 0.0, 0.0, 1.0e-6)
    assert_pt_near(split[1].segments[1], 5.0, 0.0, 1.0e-6)

    // With fill=true, both split pieces become closed
    let filled = trim_contours([open_poly], 0.0, 0.5, 0.75, mode, true)
    assert_eq(filled.length(), 2)
    assert_eq(filled[0].closed, true)
    assert_eq(filled[1].closed, true)
  }

  // Two closed squares in sequential mode: full loop with offset wraps and closes both
  let sq1 = wb_square(0.0, 0.0, 10.0)
  let sq2 = wb_square(100.0, 0.0, 10.0)
  let seq_full = trim_contours([sq1, sq2], 0.0, 1.0, 0.125, 1, false)
  assert_eq(seq_full.length(), 2)
  assert_eq(seq_full[0].closed, true)
  assert_eq(seq_full[1].closed, true)
  assert_near(measured_len(seq_full[0]), 40.0, 1.0e-5)
  assert_near(measured_len(seq_full[1]), 40.0, 1.0e-5)

  // Sequential wrap across 2 closed contours without completing contour 0:
  // Total length 80, offset 0.375 -> start 30, end 100 -> sq1 [30..40] + sq2 [0..40] + sq1 [0..20]
  let seq_partial_wrap = trim_contours([sq1, sq2], 0.0, 0.875, 0.375, 1, false)
  assert_eq(seq_partial_wrap.length(), 2)
  // First output merges sq1 tail [30..40] and head [0..20] into one open contour of len 30
  assert_eq(seq_partial_wrap[0].closed, false)
  assert_near(measured_len(seq_partial_wrap[0]), 30.0, 1.0e-5)
  // Second output is full closed sq2 of len 40
  assert_eq(seq_partial_wrap[1].closed, true)
  assert_near(measured_len(seq_partial_wrap[1]), 40.0, 1.0e-5)

  // Synchronized full loop with offset closes both squares
  let sync_full = trim_contours([sq1, sq2], 0.0, 1.0, 0.3, 2, false)
  assert_eq(sync_full.length(), 2)
  assert_eq(sync_full[0].closed, true)
  assert_eq(sync_full[1].closed, true)
  assert_near(measured_len(sync_full[0]), 40.0, 1.0e-5)
  assert_near(measured_len(sync_full[1]), 40.0, 1.0e-5)
}

///|
test "trim degenerate empty zero-length extreme params and immutability" {
  let sq = wb_square(0.0, 0.0, 10.0)
  let zero_pt : Contour = { segments: [[5.0, 5.0]], closed: false, }
  let zero_seg : Contour = { segments: [[5.0, 5.0], [5.0, 5.0]], closed: true, }
  let empty_c : Contour = { segments: [], closed: false, }

  // Empty trim windows and invalid modes/params
  assert_eq(trim_contours([sq], 0.5, 0.5, 0.0, 1, false).length(), 0)
  assert_eq(trim_contours([sq], 0.0, 0.0, 0.3, 2, false).length(), 0)
  assert_eq(trim_contours([sq], -0.5, -0.1, 0.0, 1, false).length(), 0)
  assert_eq(trim_contours([sq], 0.0, 1.0, 0.0, 0, false).length(), 0)
  assert_eq(trim_contours([sq], 0.0, 1.0, 0.0, 3, false).length(), 0)
  assert_eq(trim_contours([], 0.0, 1.0, 0.0, 1, false).length(), 0)
  assert_eq(
    trim_contours([zero_pt, zero_seg, empty_c], 0.0, 1.0, 0.0, 1, false).length(),
    0,
  )
  let nan = 0.0 / 0.0
  let inf = 1.0 / 0.0
  assert_eq(trim_contours([sq], nan, 1.0, 0.0, 1, false).length(), 0)
  assert_eq(trim_contours([sq], 0.0, inf, 0.0, 2, false).length(), 0)
  assert_eq(trim_contours([sq], 0.0, 1.0, -inf, 1, false).length(), 0)

  // Zero-length contours mixed with valid contour are skipped cleanly
  let mixed = trim_contours([zero_pt, sq, zero_seg], 0.0, 0.5, 0.0, 1, false)
  assert_eq(mixed.length(), 1)
  assert_near(measured_len(mixed[0]), 20.0, 1.0e-6)

  // Extreme span and offset stay bounded to at most one full loop
  for mode in [1, 2] {
    let huge = trim_contours([sq], 0.0, 1000.0, -1000000.25, mode, false)
    assert_eq(huge.length(), 1)
    assert_eq(huge[0].closed, true)
    assert_near(measured_len(huge[0]), 40.0, 1.0e-5)
  }

  // Input contours are never mutated
  assert_eq(sq.segments.length(), 4)
  assert_eq(sq.closed, true)
  assert_near(sq.segments[0][0], 0.0, 1.0e-9)
  assert_near(sq.segments[3][1], 10.0, 1.0e-9)
}

///|
test "trim preserves cubic beziers with accurate arc length and de Casteljau split" {
  // Quarter circle of radius 100: arc length = 50 * pi ~= 157.07963
  let r = 100.0
  let k = r * 0.5522847498307936
  let arc : Contour = {
    segments: [[0.0, -r], [k, -r, r, -k, r, 0.0]],
    closed: false,
  }
  let full_len = measured_len(arc)
  let expected_q = 0.5 * @math.PI * r
  assert_near(full_len, expected_q, 0.05)

  // Trim middle half [0.25, 0.75]: must remain a single 6-element cubic segment
  let mid = trim_contours([arc], 0.25, 0.75, 0.0, 1, false)
  assert_eq(mid.length(), 1)
  assert_eq(mid[0].closed, false)
  assert_eq(mid[0].segments.length(), 2)
  assert_eq(mid[0].segments[1].length(), 6)

  // Endpoints should sit at 22.5 deg and 67.5 deg from top (0, -r)
  let a1 = @math.PI / 8.0
  let a2 = 3.0 * @math.PI / 8.0
  assert_pt_near(mid[0].segments[0], r * @math.sin(a1), -r * @math.cos(a1), 0.1)
  assert_pt_near(mid[0].segments[1], r * @math.sin(a2), -r * @math.cos(a2), 0.1)

  // Sub-cubic midpoint at t=0.5 must stay on the circle at 45 deg
  let p0 = pt(mid[0].segments[0][0], mid[0].segments[0][1])
  let s = mid[0].segments[1]
  let (_, _, _, mid_pt, _, _, _) = split_cubic(
    p0,
    pt(s[0], s[1]),
    pt(s[2], s[3]),
    pt(s[4], s[5]),
    0.5,
  )
  let diag = r * @math.cos(@math.PI / 4.0)
  assert_near(mid_pt.x, diag, 0.1)
  assert_near(mid_pt.y, -diag, 0.1)
  assert_near(measured_len(mid[0]), expected_q * 0.5, 0.05)
}

///|
test "trim closed cubic circle wraps seamlessly and preserves cubics" {
  let r = 50.0
  let circle = wb_circle(r)
  let circ = 2.0 * @math.PI * r
  assert_near(measured_len(circle), circ, 0.1)

  // Full loop with no offset keeps all 4 cubics and closed=true
  let full = trim_contours([circle], 0.0, 1.0, 0.0, 1, false)
  assert_eq(full.length(), 1)
  assert_eq(full[0].closed, true)
  assert_eq(full[0].segments.length(), 5)
  for i in 1..<5 {
    assert_eq(full[0].segments[i].length(), 6)
  }

  // Full loop with 0.125 offset wraps across seam, closes, and keeps all cubics
  for mode in [1, 2] {
    let rot = trim_contours([circle], 0.0, 1.0, 0.125, mode, false)
    assert_eq(rot.length(), 1)
    assert_eq(rot[0].closed, true)
    assert_eq(rot[0].segments.length(), 6)
    for i in 1..<6 {
      assert_eq(rot[0].segments[i].length(), 6)
    }
    assert_near(measured_len(rot[0]), circ, 0.1)
  }

  // Half circle crossing seam: single open cubic contour of half circumference
  let half = trim_contours([circle], 0.0, 0.5, 0.75, 2, false)
  assert_eq(half.length(), 1)
  assert_eq(half[0].closed, false)
  assert_eq(half[0].segments.length(), 3)
  assert_eq(half[0].segments[1].length(), 6)
  assert_eq(half[0].segments[2].length(), 6)
  assert_near(measured_len(half[0]), circ * 0.5, 0.1)
}

///|
test "trim non-uniform cubic loop cubic and sample cap" {
  // Non-uniformly parameterized straight cubic: B(t) = (100 * t^3, 0)
  // At 50% arc length, x must be 50 (t = cbrt(0.5) ~= 0.7937), NOT 12.5!
  let skewed : Contour = {
    segments: [[0.0, 0.0], [0.0, 0.0, 0.0, 0.0, 100.0, 0.0]],
    closed: false,
  }
  let right_half = trim_contours([skewed], 0.5, 1.0, 0.0, 1, false)
  assert_eq(right_half.length(), 1)
  assert_eq(right_half[0].segments.length(), 2)
  assert_eq(right_half[0].segments[1].length(), 6)
  assert_pt_near(right_half[0].segments[0], 50.0, 0.0, 0.2)
  assert_pt_near(right_half[0].segments[1], 100.0, 0.0, 1.0e-6)

  // Zero-chord cubic loop (p0 == p3) still measures non-zero and trims
  let loop_cubic : Contour = {
    segments: [[0.0, 0.0], [100.0, 100.0, -100.0, 100.0, 0.0, 0.0]],
    closed: false,
  }
  let m = measure_contour(loop_cubic)
  match m {
    Some(mc) => {
      assert_true(mc.length > 100.0)
      match mc.edges[0].kind {
        Cubic(_, _, _, _, samples) =>
          assert_true(samples.length() <= MAX_CUBIC_SAMPLES)
        Line(_, _) => fail("expected cubic edge")
      }
    }
    None => fail("expected non-empty loop cubic")
  }
  let half_loop = trim_contours([loop_cubic], 0.0, 0.5, 0.0, 1, false)
  assert_eq(half_loop.length(), 1)
  assert_eq(half_loop[0].segments[1].length(), 6)
  // By symmetry, 50% arc length ends at apex x == 0, y == 75
  assert_pt_near(half_loop[0].segments[1], 0.0, 75.0, 0.2)
}

///|
test "trim mixed line and cubic contour seam wrap and multi-contour modes" {
  // D-shape: straight vertical edge (0,-50)->(0,50) of len 100 + cubic semicircle back to (0,-50)
  let r = 50.0
  let k = r * 0.5522847498307936
  let d_shape : Contour = {
    segments: [
      [0.0, -r],
      [0.0, r],
      [k, r, r, k, r, 0.0],
      [r, -k, k, -r, 0.0, -r],
    ],
    closed: true,
  }
  let d_len = measured_len(d_shape)
  let expected_d_len = 2.0 * r + @math.PI * r
  assert_near(d_len, expected_d_len, 0.1)

  // Wrap full loop starting inside line segment and starting inside cubic segment
  for off in [0.2, 0.65] {
    for mode in [1, 2] {
      let res = trim_contours([d_shape], 0.0, 1.0, off, mode, false)
      assert_eq(res.length(), 1)
      assert_eq(res[0].closed, true)
      assert_near(measured_len(res[0]), expected_d_len, 0.1)
      let mut has_cubic = false
      for i in 1..<res[0].segments.length() {
        if res[0].segments[i].length() == 6 {
          has_cubic = true
        }
      }
      assert_true(has_cubic)
    }
  }

  // Mixed contours: one straight square (len 40) + one circle (len 20*pi ~= 62.83)
  let sq = wb_square(0.0, 0.0, 10.0)
  let circle = wb_circle(10.0)
  let c_len = measured_len(circle)
  let total = 40.0 + c_len

  // Sequential [0.2, 0.8] spans across square and circle
  let seq = trim_contours([sq, circle], 0.2, 0.8, 0.0, 1, false)
  assert_eq(seq.length(), 2)
  assert_near(measured_len(seq[0]) + measured_len(seq[1]), total * 0.6, 0.1)
  assert_eq(seq[0].closed, false)
  assert_eq(seq[1].closed, false)

  // Synchronized [0.25, 0.75] trims half of each independently
  let sync = trim_contours([sq, circle], 0.25, 0.75, 0.0, 2, false)
  assert_eq(sync.length(), 2)
  assert_near(measured_len(sync[0]), 20.0, 1.0e-5)
  assert_near(measured_len(sync[1]), c_len * 0.5, 0.1)
}

///|
test "trim many contours sequential wrap has no overshoot segment" {
  // 16 closed squares of length 40 each
  let squares = Array::makei(16, fn(i) {
    wb_square(i.to_double() * 20.0, 0.0, 10.0)
  })
  // Full loop with zero offset: exactly 16 closed contours, no extra overshoot contour
  let full0 = trim_contours(squares, 0.0, 1.0, 0.0, 1, false)
  assert_eq(full0.length(), 16)
  for c in full0 {
    assert_eq(c.closed, true)
    assert_near(measured_len(c), 40.0, 1.0e-5)
  }

  // Full loop with non-zero offset starting inside contour 0: still exactly 16 closed contours
  let full_off = trim_contours(squares, 0.0, 1.0, 1.0 / 32.0, 1, false)
  assert_eq(full_off.length(), 16)
  for c in full_off {
    assert_eq(c.closed, true)
    assert_near(measured_len(c), 40.0, 1.0e-5)
  }

  // 3 closed squares partial wrap: start in sq0, wrap through sq1 & sq2 back into sq0
  let three = [
    wb_square(0.0, 0.0, 10.0),
    wb_square(20.0, 0.0, 10.0),
    wb_square(40.0, 0.0, 10.0),
  ]
  // Total 120, offset 0.25 -> start 30, span 0.9 -> end 138 -> sq0 [30..40]+[0..18] (len 28, open), sq2 (40, closed), sq1 (40, closed)
  let wrap3 = trim_contours(three, 0.0, 0.9, 0.25, 1, false)
  assert_eq(wrap3.length(), 3)
  assert_eq(wrap3[0].closed, false)
  assert_near(measured_len(wrap3[0]), 28.0, 1.0e-5)
  assert_eq(wrap3[1].closed, true)
  assert_near(measured_len(wrap3[1]), 40.0, 1.0e-5)
  assert_eq(wrap3[2].closed, true)
  assert_near(measured_len(wrap3[2]), 40.0, 1.0e-5)
}
