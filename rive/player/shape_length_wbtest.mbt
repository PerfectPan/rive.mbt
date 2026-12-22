///|
test "shape length reads are local to the solved pose and player" {
  let base = rig_frame([
    rig_board(480.0, 300.0),
    rig_obj(2, [(5, Uint(0U)), (16, Float32(-2.0))]),
    rig_obj(3, [(5, Uint(1U))]),
    rig_rect(2U, 60.0, 40.0),
  ])
  let f = base.instantiate()
  let peer = base.instantiate()
  // A query alone must not populate a later deferred path.
  assert_eq(peer.shape_measures().length(2), 320.0)
  peer.pose[(1, 18)] = @rive.Float32(0.0)
  assert_eq(peer.shape_measures().length(2), 0.0)

  let live = f.shape_measures()
  assert_eq(live.length(2, record=true), 320.0)
  f.pose[(1, 18)] = @rive.Float32(0.0)
  f.pose[(3, 20)] = @rive.Float32(90.0)
  f.pose[(1, 16)] = @rive.Float32(1.5)
  // The visible path's width was 60. Its current world scale is 1.5.
  assert_eq(f.shape_measures().length(2), 260.0)
  assert_eq(peer.shape_measures().length(2), 0.0)
  f.pose[(1, 18)] = @rive.Float32(1.0)
  assert_eq(f.shape_measures().length(2, record=true), 350.0)
}

///|
test "an inactive Solo branch contributes no edges to the measured shape" {
  let frame = rig_frame(
    [
      rig_board(320.0, 200.0),
      rig_obj(3, [(5, Uint(0U))]),
      rig_obj(147, [(5, Uint(1U)), (296, Uint(3U))]),
      ..[60.0, 10.0].map(w => rig_rect(2U, w, 20.0)),
    ],
  )
  assert_eq(frame.shape_measures().length(1), 160.0)
  frame.pose[(2, 296)] = @rive.Uint(4U)
  assert_eq(frame.shape_measures().length(1), 60.0)
}
