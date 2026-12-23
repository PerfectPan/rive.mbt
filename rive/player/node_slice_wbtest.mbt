///|
test "sliced axes sort the current stops and preserve overhangs after reflection" {
  let f = rig_frame([
    rig_obj(1, []),
    rig_obj(495, [(675, Float32(80))]),
    rig_obj(495, [(675, Float32(0.2)), (676, Flag(true))]),
  ])
  let axis = f.slice_axis([1, 2], 100, -160)
  for
    (source, expected) in [
      (-8, 8),
      (10, -10),
      (50, -80),
      (90, -150),
      (108, -168),
    ] {
    assert_near(axis.map(source.to_double()), expected.to_double(), 1.0e-8)
  }
  f.pose[(1, 675)] = @rive.Float32(20)
  let coincident = f.slice_axis([1, 2], 100, 160)
  assert_eq(coincident.map(50), 50.0)
  assert_eq(coincident.map(108), 168.0)
  assert_eq(f.slice_axis([1, 2], 100, 0).map(90), 0.0)
}

///|
test "an excessive number of slice axes retains the warning and the original geometry" {
  let data = invalid_encode(
    [
      rig_board(200, 100),
      rig_obj(508, [
        (5, Uint(0U)),
        (697, Float32(100)),
        (698, Float32(100)),
        (699, Float32(200)),
        (700, Float32(100)),
      ]),
      rig_obj(3, [(5, Uint(1U))]),
      rig_rect(2U, 40, 20),
      rig_obj(20, [(5, Uint(2U))]),
      rig_obj(18, [(5, Uint(4U)), (37, Color(0xffff0000U))]),
      ..Array::makei(MAX_SLICE_AXES + 1, _ => rig_obj(495, [(5, Uint(1U))])),
    ],
  )
  let movie = load(data)
  assert_eq(movie.info.boards[0].warnings, ["NSlicedNode"])
  let frame = movie.play().picture()
  assert_eq(frame.draws.length(), 1)
  assert_eq(frame.draws[0].paths[0].segments[0], [-20.0, -10.0])
}
