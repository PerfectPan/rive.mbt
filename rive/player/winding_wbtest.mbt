///|
fn wb_contour_winding(c : Contour) -> Int32 {
  let pts : Array[Point] = []
  for seg in c.segments {
    if seg.length() == 6 {
      pts.push(pt(seg[4], seg[5]))
    } else if seg.length() == 2 {
      pts.push(pt(seg[0], seg[1]))
    }
  }
  let n = pts.length()
  if n < 3 {
    return 0
  }
  let mut area = 0.0
  for i in 0..<n {
    let a = pts[i]
    let b = pts[(i + 1) % n]
    area += a.x * b.y - b.x * a.y
  }
  if area > 0.0 {
    1
  } else {
    -1
  }
}

///|
test "reverse_contour reverses straight, cubic, closed and open contours with swapped handles" {
  // 1) Closed straight CW square -> CCW and double reverse preserves geometry
  let sq : Contour = {
    segments: [[0.0, 0.0], [10.0, 0.0], [10.0, 10.0], [0.0, 10.0]],
    closed: true,
  }
  assert_eq(wb_contour_winding(sq), 1)
  let rsq = reverse_contour(sq)
  assert_eq(rsq.closed, true)
  assert_eq(wb_contour_winding(rsq), -1)
  assert_eq(reverse_contour(rsq).segments, sq.segments)

  // 2) Open cubic contour reverses endpoints and swaps c1/c2 handles
  let open_c : Contour = {
    segments: [[0.0, 0.0], [2.0, 8.0, 8.0, 6.0, 10.0, 0.0], [10.0, 10.0]],
    closed: false,
  }
  let ropen = reverse_contour(open_c)
  assert_eq(ropen.closed, false)
  assert_eq(ropen.segments.length(), 3)
  assert_eq(ropen.segments[0], [10.0, 10.0])
  assert_eq(ropen.segments[1], [10.0, 0.0])
  assert_eq(ropen.segments[2], [8.0, 6.0, 2.0, 8.0, 0.0, 0.0])
  assert_eq(reverse_contour(ropen).segments, open_c.segments)
}

///|
test "ClockwiseFill orients CW/CCW solids and holes, keeps strokes forward, honors animated isHole and open-path hit test" {
  // 0: Artboard
  // 1: Shape with Fill(40=2 clockwise) + Stroke(24)
  // 2: Outer CW Rectangle [0..100, 0..100] (centered at 50, 50)
  // 3: Inner CCW PointsPath (128=2, isHole=false) [10..40, 10..40]
  // 4..7: Vertices of path 3 (CCW)
  // 8: Inner CW PointsPath (128=0, isHole=true) [60..90, 10..40]
  // 9..12: Vertices of path 8 (CW)
  // 13: Open CW PointsPath (32=false, 128=0, isHole=true) (10,60)->(40,60)->(40,90)
  // 14..16: Vertices of path 13
  // 17: Fill (40=2) + 18: SolidColor
  // 19: Stroke (47=4) + 20: SolidColor
  let f = rig_frame([
    rig_board(200, 200),
    rig_obj(3, [(5, Uint(0U))]),
    rig_obj(7, [
      (5, Uint(1U)),
      (13, Float32(50)),
      (14, Float32(50)),
      (20, Float32(100)),
      (21, Float32(100)),
    ]),
    rig_obj(16, [(5, Uint(1U)), (32, Flag(true)), (128, Uint(2U))]),
    rig_vertex(3U, 10, 10),
    rig_vertex(3U, 10, 40),
    rig_vertex(3U, 40, 40),
    rig_vertex(3U, 40, 10),
    rig_obj(16, [(5, Uint(1U)), (32, Flag(true)), (770, Flag(true))]),
    rig_vertex(8U, 60, 10),
    rig_vertex(8U, 90, 10),
    rig_vertex(8U, 90, 40),
    rig_vertex(8U, 60, 40),
    rig_obj(16, [(5, Uint(1U)), (32, Flag(false)), (770, Flag(true))]),
    rig_vertex(13U, 10, 60),
    rig_vertex(13U, 40, 60),
    rig_vertex(13U, 40, 90),
    rig_obj(20, [(5, Uint(1U)), (40, Uint(2U))]),
    rig_obj(18, [(5, Uint(17U)), (37, Color(0xFFFF0000U))]),
    rig_obj(24, [(5, Uint(1U)), (47, Float32(4))]),
    rig_obj(18, [(5, Uint(19U)), (37, Color(0xFF000000U))]),
  ])

  let draw = f.draw_with(1, identity(), 1.0, [], true, {}, []).unwrap()
  // Draw.paths (shared by Stroke) preserves authored windings [1, -1, 1, 1].
  assert_eq(draw.paths.map(wb_contour_winding), [1, -1, 1, 1])
  // Fill(40=2) has Paint.paths oriented to [1, 1, -1, -1]; Stroke keeps Paint.paths = None (forward).
  let fill_paths = draw.paints[0].paths.unwrap()
  assert_eq(draw.paints[0].evenodd, false)
  assert_eq(fill_paths.map(wb_contour_winding), [1, 1, -1, -1])
  assert_true(draw.paints[1].paths is None)

  // Hit-testing in MoonBit:
  // (25, 25) inside CCW solid -> HIT; (75, 25) inside CW hole -> MISS;
  // (35, 65) inside open-path triangular hole -> MISS!
  assert_true(f.hit_shape(1, identity(), [], {}, pt(25.0, 25.0), []))
  assert_false(f.hit_shape(1, identity(), [], {}, pt(75.0, 25.0), []))
  assert_false(f.hit_shape(1, identity(), [], {}, pt(35.0, 65.0), []))

  // Animate isHole (770) on path 8 from true -> false: (75, 25) becomes solid and hittable!
  f.pose[(8, 770)] = @rive.Flag(false)
  let draw2 = f.draw_with(1, identity(), 1.0, [], true, {}, []).unwrap()
  assert_eq(draw2.paints[0].paths.unwrap().map(wb_contour_winding), [
    1, 1, 1, -1,
  ])
  assert_true(f.hit_shape(1, identity(), [], {}, pt(75.0, 25.0), []))
}

///|
test "ClockwiseFill handles skinned mirrored bone winding and unknown fillRule > 2 warns" {
  // 0: Artboard
  // 1: RootBone with scaleX = -1 (mirrors the skinned PointsPath!)
  // 2: Shape with Fill(40=2)
  // 3: Skinned PointsPath (closed, authored CW square [0..40, 0..40], isHole=false)
  // 4: Skin (identity bind) + 5: Tendon(bone=1, identity bind)
  // 6..9: Vertices + 10..13: default Weights
  // 14: Fill(40=2) + 15: SolidColor
  let f = rig_frame([
    rig_board(200, 200),
    rig_obj(41, [
      (5, Uint(0U)),
      (90, Float32(100)),
      (91, Float32(50)),
      (16, Float32(-1.0)),
    ]),
    rig_obj(3, [(5, Uint(0U))]),
    rig_obj(16, [(5, Uint(2U)), (32, Flag(true))]),
    rig_obj(43, [(5, Uint(3U))]),
    rig_obj(44, [(5, Uint(4U)), (95, Uint(1U))]),
    rig_vertex(3U, 0, 0),
    rig_vertex(3U, 40, 0),
    rig_vertex(3U, 40, 40),
    rig_vertex(3U, 0, 40),
    rig_obj(45, [(5, Uint(6U))]),
    rig_obj(45, [(5, Uint(7U))]),
    rig_obj(45, [(5, Uint(8U))]),
    rig_obj(45, [(5, Uint(9U))]),
    rig_obj(20, [(5, Uint(2U)), (40, Uint(2U))]),
    rig_obj(18, [(5, Uint(14U)), (37, Color(0xFF10B981U))]),
  ])
  let draw = f.draw_with(2, identity(), 1.0, [], true, {}, []).unwrap()
  // Bone scaleX=-1 mirrors the CW square to CCW (-1) in Draw.paths; ClockwiseFill flips it back to CW (+1).
  assert_eq(wb_contour_winding(draw.paths[0]), -1)
  assert_eq(wb_contour_winding(draw.paints[0].paths.unwrap()[0]), 1)

  // Unknown fillRule > 2 emits honest FillRule warning.
  let bad = board_from(
    [
      rig_board(100, 100),
      rig_obj(3, [(5, Uint(0U))]),
      rig_obj(20, [(5, Uint(1U)), (40, Uint(3U))]),
      rig_obj(42, [(5, Uint(1U)), (92, Uint(1U)), (93, Uint(4U))]),
    ],
    [],
  )
  assert_true(bad.info.warnings.contains("FillRule"))
  assert_false(bad.info.warnings.contains("ClockwiseFill"))
}
