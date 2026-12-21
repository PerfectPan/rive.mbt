///|
test "FollowPathConstraint positions and orients along open/closed/cubic paths with offset, strength and spaces" {
  // 0: Artboard
  // 1: Shape (path target) at (20, 30) with opacity=0 (NOT collapsed!)
  // 2: PointsPath (open line from (0,0) to (100,0) to (100,100), total length=200)
  // 3..5: StraightVertices (0,0), (100,0), (100,100)
  // 6: Node follower at (10, 5), rot=0
  // 7: FollowPathConstraint on Node 6 targeting Shape 1
  let f = rig_frame([
    rig_obj(1, [(7, @rive.Float32(300)), (8, @rive.Float32(300))]),
    rig_obj(3, [
      (5, @rive.Uint(0U)),
      (13, @rive.Float32(20)),
      (14, @rive.Float32(30)),
      (18, @rive.Float32(0)),
    ]),
    rig_obj(16, [(5, @rive.Uint(1U)), (32, @rive.Flag(false))]),
    rig_obj(5, [
      (5, @rive.Uint(2U)),
      (24, @rive.Float32(0)),
      (25, @rive.Float32(0)),
    ]),
    rig_obj(5, [
      (5, @rive.Uint(2U)),
      (24, @rive.Float32(100)),
      (25, @rive.Float32(0)),
    ]),
    rig_obj(5, [
      (5, @rive.Uint(2U)),
      (24, @rive.Float32(100)),
      (25, @rive.Float32(100)),
    ]),
    rig_obj(2, [
      (5, @rive.Uint(0U)),
      (13, @rive.Float32(10)),
      (14, @rive.Float32(5)),
      (15, @rive.Float32(0.4)),
    ]),
    rig_obj(165, [
      (5, @rive.Uint(6U)),
      (173, @rive.Uint(1U)),
      (363, @rive.Float32(0.25)), // 50 units along first segment => world (70, 30), tan=(1, 0)
    ]),
  ])

  // distance=0.25, orient=true (default), strength=1 => world (70, 30), rot=0
  let (w0, _) = f.world_with(6, identity(), f.solve_constraints())
  rig_near(w0.x, 70.0, 1.0e-4)
  rig_near(w0.y, 30.0, 1.0e-4)
  rig_near(w0.decompose().rotation, 0.0, 1.0e-4)

  // distance=0.75 => 50 units along vertical segment => world (120, 80), tan=(0, 1) => rot=pi/2
  f.pose[(7, 363)] = @rive.Float32(0.75)
  let (w1, _) = f.world_with(6, identity(), f.solve_constraints())
  rig_near(w1.x, 120.0, 1.0e-4)
  rig_near(w1.y, 80.0, 1.0e-4)
  rig_near(w1.decompose().rotation, @math.PI / 2.0, 1.0e-4)

  // distance=1.0 on open path lands at endpoint (120, 130) (not wrapped to 0)
  f.pose[(7, 363)] = @rive.Float32(1.0)
  let (w_end, _) = f.world_with(6, identity(), f.solve_constraints())
  rig_near(w_end.x, 120.0, 1.0e-4)
  rig_near(w_end.y, 130.0, 1.0e-4)

  // distance=-0.25 wraps to 0.75 => (120, 80); offset=true adds follower local (10, 5) => (130, 85)
  f.pose[(7, 363)] = @rive.Float32(-0.25)
  f.pose[(7, 365)] = @rive.Flag(true)
  f.pose[(7, 364)] = @rive.Flag(false) // orient=false preserves follower rotation 0.4
  let (w2, _) = f.world_with(6, identity(), f.solve_constraints())
  rig_near(w2.x, 130.0, 1.0e-4)
  rig_near(w2.y, 85.0, 1.0e-4)
  rig_near(w2.decompose().rotation, 0.4, 1.0e-4)

  // strength=0.5 blends translation from (10, 5) to (130, 85) => (70, 45) without accumulation
  f.pose[(7, 172)] = @rive.Float32(0.5)
  let (w3a, _) = f.world_with(6, identity(), f.solve_constraints())
  let (w3b, _) = f.world_with(6, identity(), f.solve_constraints())
  rig_near(w3a.x, 70.0, 1.0e-4)
  rig_near(w3a.y, 45.0, 1.0e-4)
  rig_near(w3b.x, w3a.x, 1.0e-12)
  rig_near(w3b.y, w3a.y, 1.0e-12)
}

///|
test "FollowPathConstraint handles degenerate zero-length path and bad references safely" {
  let f = rig_frame([
    rig_obj(1, [(7, @rive.Float32(100)), (8, @rive.Float32(100))]),
    rig_obj(3, [
      (5, @rive.Uint(0U)),
      (13, @rive.Float32(40)),
      (14, @rive.Float32(50)),
    ]),
    rig_obj(16, [(5, @rive.Uint(1U)), (32, @rive.Flag(true))]),
    rig_obj(5, [
      (5, @rive.Uint(2U)),
      (24, @rive.Float32(5)),
      (25, @rive.Float32(6)),
    ]),
    rig_obj(5, [
      (5, @rive.Uint(2U)),
      (24, @rive.Float32(5)),
      (25, @rive.Float32(6)),
    ]),
    rig_obj(2, [(5, @rive.Uint(0U))]),
    rig_obj(165, [
      (5, @rive.Uint(5U)),
      (173, @rive.Uint(2U)),
      (363, @rive.Float32(0.5)),
    ]),
  ])
  let (w, _) = f.world_with(5, identity(), f.solve_constraints())
  assert_true(
    w.a.is_finite() && w.b.is_finite() && w.x.is_finite() && w.y.is_finite(),
  )
  rig_near(w.x, 45.0, 1.0e-4)
  rig_near(w.y, 56.0, 1.0e-4)

  // Missing required target or cyclic target warns FollowPathConstraint.
  let bad = board_from(
    [
      rig_obj(1, [(7, @rive.Float32(100)), (8, @rive.Float32(100))]),
      rig_obj(3, [(5, @rive.Uint(0U))]),
      rig_obj(165, [(5, @rive.Uint(1U))]),
      rig_obj(165, [(5, @rive.Uint(1U)), (173, @rive.Uint(1U))]),
    ],
    [],
  )
  assert_true(bad.info.warnings.contains("FollowPathConstraint"))
  assert_eq(bad.frame.constraints.length(), 0)
}

///|
test "Solo collapses inactive subtrees, propagates nested solos, excludes property children and gates constraints" {
  // 0: Artboard
  // 1: Solo outer (active = 2 initially)
  // 2: Shape A at (10, 10)
  // 3: Solo inner under 1 (active = 4)
  // 4: Shape B at (200, 100)
  // 5: Shape C at (80, 80)
  // 6: TranslationConstraint on Solo 1 targeting Shape 5 (property child of Solo 1!)
  // 7: Node Follower at (0, 0) with TranslationConstraint targeting Shape 4 (collapsed while outer active=2!)
  // 8: TranslationConstraint on Node 7 targeting Shape 4
  let f = rig_frame([
    rig_obj(1, [(7, @rive.Float32(300)), (8, @rive.Float32(300))]),
    rig_obj(147, [(5, @rive.Uint(0U)), (296, @rive.Uint(2U))]),
    rig_obj(3, [
      (5, @rive.Uint(1U)),
      (13, @rive.Float32(10)),
      (14, @rive.Float32(10)),
    ]),
    rig_obj(147, [(5, @rive.Uint(1U)), (296, @rive.Uint(4U))]),
    rig_obj(3, [
      (5, @rive.Uint(3U)),
      (13, @rive.Float32(200)),
      (14, @rive.Float32(100)),
    ]),
    rig_obj(3, [
      (5, @rive.Uint(0U)),
      (13, @rive.Float32(80)),
      (14, @rive.Float32(80)),
    ]),
    rig_obj(87, [(5, @rive.Uint(1U)), (173, @rive.Uint(5U))]),
    rig_obj(2, [
      (5, @rive.Uint(0U)),
      (13, @rive.Float32(12)),
      (14, @rive.Float32(34)),
    ]),
    rig_obj(87, [(5, @rive.Uint(7U)), (173, @rive.Uint(4U))]),
  ])

  let col0 = f.compute_collapsed()
  assert_false(is_collapsed(col0, 1))
  assert_false(is_collapsed(col0, 2))
  assert_true(is_collapsed(col0, 3))
  assert_true(is_collapsed(col0, 4)) // nested active option still collapsed while outer solo is inactive!
  assert_false(is_collapsed(col0, 6)) // constraint child of Solo 1 is NOT collapsed!

  // Constraint 6 on Solo 1 runs (moves Solo 1 to (80, 80));
  // Constraint 8 targeting collapsed Shape 4 skips (Follower keeps (12, 34)).
  let ov0 = f.solve_constraints(collapsed=col0)
  let (w_solo, _) = f.world_with(1, identity(), ov0)
  rig_near(w_solo.x, 80.0, 1.0e-5)
  rig_near(w_solo.y, 80.0, 1.0e-5)
  let (w_fol0, _) = f.world_with(7, identity(), ov0)
  rig_near(w_fol0.x, 12.0, 1.0e-5)
  rig_near(w_fol0.y, 34.0, 1.0e-5)

  // Switch outer Solo 1 active to inner Solo 3 => Shape 4 uncollapses, Follower snaps to (80+200, 80+100) = (280, 180)!
  f.pose[(1, 296)] = @rive.Uint(3U)
  let col1 = f.compute_collapsed()
  assert_true(is_collapsed(col1, 2))
  assert_false(is_collapsed(col1, 3))
  assert_false(is_collapsed(col1, 4))
  let ov1 = f.solve_constraints(collapsed=col1)
  let (w_fol1, _) = f.world_with(7, identity(), ov1)
  rig_near(w_fol1.x, 280.0, 1.0e-5)
  rig_near(w_fol1.y, 180.0, 1.0e-5)
}
