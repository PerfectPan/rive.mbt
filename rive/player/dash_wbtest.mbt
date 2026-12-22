///|
test "dash_contours handles zero-length dashes, percentages, negative offsets and closed wrap" {
  let line : Array[Contour] = [
    { segments: [[0.0, 0.0], [100.0, 0.0]], closed: false, },
  ]
  // Zero-length dashes return empty without looping or crashing (dash_test.cpp).
  assert_eq(
    dash_contours(line, 0.0, false, [(0.0, false), (0.0, false)]).length(),
    0,
  )
  // 20px dash, 30px gap across 100px -> [0,20] and [50,70]
  let fixed = dash_contours(line, 0.0, false, [(20.0, false), (30.0, false)])
  assert_eq(fixed.length(), 2)
  rig_near_pair(
    fixed[0].segments[0][0],
    fixed[0].segments[1][0],
    0.0,
    20.0,
    1.0e-5,
  )
  rig_near_pair(
    fixed[1].segments[0][0],
    fixed[1].segments[1][0],
    50.0,
    70.0,
    1.0e-5,
  )

  // Percentage dash (25% on, 25% off) with negative percentage offset (-0.1 -> wraps to 0.9)
  let pct = dash_contours(line, -0.1, true, [(0.25, true), (0.25, true)])
  assert_eq(pct.length(), 3) // [90,100], [0,15], [40,65]
  rig_near_pair(
    pct[0].segments[0][0],
    pct[0].segments[1][0],
    90.0,
    100.0,
    1.0e-5,
  )

  // Closed square with offset wrapping across seam joins continuously into one contour.
  let box : Array[Contour] = [
    {
      segments: [[0.0, 0.0], [25.0, 0.0], [25.0, 25.0], [0.0, 25.0]],
      closed: true,
    },
  ]
  let wrapped = dash_contours(box, 90.0, false, [(30.0, false), (70.0, false)])
  assert_eq(wrapped.length(), 1)
}
