///|
fn c_deg(v : Double) -> Double {
  v * @math.PI / 180.0
}

///|
test "TranslationConstraint supports world/local spaces, per-axis copy, offset, min/max and strength" {
  // 0: Artboard
  // 1: TargetParent at (50, 20), rot = pi/2
  // 2: Target under TargetParent at local (10, 30) => world (50 - 30, 20 + 10) = (20, 30)
  // 3: OwnerParent at (100, 40), scaleX = 2, scaleY = 1
  // 4: Owner under OwnerParent at local (5, 7) => world (110, 47)
  // 5: TranslationConstraint on Owner targeting Target
  let half_pi = @math.PI / 2.0
  let f = rig_frame([
    rig_obj(1, [(7, @rive.Float32(300)), (8, @rive.Float32(300))]),
    rig_obj(2, [
      (5, @rive.Uint(0U)),
      (13, @rive.Float32(50)),
      (14, @rive.Float32(20)),
      (15, @rive.Float32(half_pi)),
    ]),
    rig_obj(2, [
      (5, @rive.Uint(1U)),
      (13, @rive.Float32(10)),
      (14, @rive.Float32(30)),
    ]),
    rig_obj(2, [
      (5, @rive.Uint(0U)),
      (13, @rive.Float32(100)),
      (14, @rive.Float32(40)),
      (16, @rive.Float32(2)),
    ]),
    rig_obj(2, [
      (5, @rive.Uint(3U)),
      (13, @rive.Float32(5)),
      (14, @rive.Float32(7)),
    ]),
    rig_obj(87, [(5, @rive.Uint(4U)), (173, @rive.Uint(2U))]),
  ])

  // Default: world -> world, full copy, strength 1 => owner world matches target world (20, 30).
  let ov0 = f.solve_constraints()
  let (w0, _) = f.world_with(4, identity(), ov0)
  rig_near(w0.x, 20.0, 1.0e-5)
  rig_near(w0.y, 30.0, 1.0e-5)

  // Local -> local with copyFactor (2, 0.5) and offset=true:
  // target local = (10, 30), scaled = (20, 15), + owner local (5, 7) = (25, 22)
  // owner parent maps (25, 22) => (100 + 2*25, 40 + 22) = (150, 62).
  f.pose[(5, 179)] = @rive.Uint(1U)
  f.pose[(5, 180)] = @rive.Uint(1U)
  f.pose[(5, 182)] = @rive.Float32(2.0)
  f.pose[(5, 185)] = @rive.Float32(0.5)
  f.pose[(5, 188)] = @rive.Flag(true)
  let ov1 = f.solve_constraints()
  let (w1, _) = f.world_with(4, identity(), ov1)
  rig_near(w1.x, 150.0, 1.0e-5)
  rig_near(w1.y, 62.0, 1.0e-5)

  // doesCopyY=false in destSpace=local sets local y=0 => world y=40;
  // minMaxSpace=local clamps local x to maxValue=12 => world x = 100 + 24 = 124.
  f.pose[(5, 192)] = @rive.Flag(false)
  f.pose[(5, 195)] = @rive.Uint(1U)
  f.pose[(5, 191)] = @rive.Flag(true)
  f.pose[(5, 184)] = @rive.Float32(12.0)
  // Strength 0.5 blends owner FK world (110, 47) toward (124, 40) => (117, 43.5).
  f.pose[(5, 172)] = @rive.Float32(0.5)
  let ov2a = f.solve_constraints()
  let ov2b = f.solve_constraints()
  let (w2a, _) = f.world_with(4, identity(), ov2a)
  let (w2b, _) = f.world_with(4, identity(), ov2b)
  rig_near(w2a.x, 117.0, 1.0e-5)
  rig_near(w2a.y, 43.5, 1.0e-5)
  rig_near(w2b.x, w2a.x, 1.0e-12)
  rig_near(w2b.y, w2a.y, 1.0e-12)
}

///|
test "ScaleConstraint supports untargeted clamp, world/local spaces, copyFactor, offset and strength" {
  let f = rig_frame([
    rig_obj(1, [(7, @rive.Float32(200)), (8, @rive.Float32(200))]),
    rig_obj(2, [
      (5, @rive.Uint(0U)),
      (16, @rive.Float32(2.0)),
      (17, @rive.Float32(0.5)),
    ]),
    rig_obj(2, [
      (5, @rive.Uint(1U)),
      (16, @rive.Float32(1.5)),
      (17, @rive.Float32(3.0)),
    ]),
    rig_obj(2, [
      (5, @rive.Uint(0U)),
      (16, @rive.Float32(0.8)),
      (17, @rive.Float32(1.2)),
    ]),
    rig_obj(88, [
      (5, @rive.Uint(3U)),
      (173, @rive.Uint(2U)),
      (179, @rive.Uint(1U)), // sourceSpace=local => target local scale (1.5, 3.0)
      (182, @rive.Float32(2.0)), // copyFactorX = 2 => 3.0
      (188, @rive.Flag(true)), // offset => sx = 3.0 * 0.8 = 2.4, sy = 3.0 * 1.2 = 3.6
      (191, @rive.Flag(true)),
      (184, @rive.Float32(2.0)), // maxX = 2.0 => sx clamped to 2.0
      (194, @rive.Flag(true)),
      (187, @rive.Float32(3.0)), // maxY = 3.0 => sy clamped to 3.0
      (172, @rive.Float32(0.5)), // blend from (0.8, 1.2) => (1.4, 2.1)
    ]),
    // Untargeted ScaleConstraint clamping scaleX >= 1.5
    rig_obj(2, [
      (5, @rive.Uint(0U)),
      (16, @rive.Float32(0.4)),
      (17, @rive.Float32(2.5)),
    ]),
    rig_obj(88, [
      (5, @rive.Uint(5U)),
      (190, @rive.Flag(true)),
      (183, @rive.Float32(1.5)),
      (194, @rive.Flag(true)),
      (187, @rive.Float32(2.0)),
    ]),
  ])

  let ov = f.solve_constraints()
  let (w3, _) = f.world_with(3, identity(), ov)
  let c3 = w3.decompose()
  rig_near(c3.scale_x, 1.4, 1.0e-5)
  rig_near(c3.scale_y, 2.1, 1.0e-5)

  let (w5, _) = f.world_with(5, identity(), ov)
  let c5 = w5.decompose()
  rig_near(c5.scale_x, 1.5, 1.0e-5)
  rig_near(c5.scale_y, 2.0, 1.0e-5)
}

///|
test "RotationConstraint matches all upstream off-center limit wrap cases and shortest-arc strength" {
  // Mirrors rive-runtime/tests/unit_tests/runtime/rotation_constraint_test.cpp.
  let cases : Array[(Double, Bool, Double, Bool, Double, Double)] = [
    (-120.0, false, 0.0, true, 90.0, 90.0),
    (120.0, true, -90.0, false, 0.0, -90.0),
    (-150.0, true, 0.0, true, 90.0, 90.0),
    (-60.0, true, 0.0, true, 90.0, 0.0),
    (45.0, true, 90.0, true, 0.0, 90.0),
    (-170.0, true, 90.0, true, 0.0, 90.0),
    (170.0, true, -180.0, false, 0.0, -180.0),
    (200.0, true, 150.0, true, 210.0, -160.0),
  ]
  for tc in cases {
    let (rot_deg, has_min, min_deg, has_max, max_deg, exp_deg) = tc
    let f = rig_frame([
      rig_obj(1, [(7, @rive.Float32(100)), (8, @rive.Float32(100))]),
      rig_obj(2, [(5, @rive.Uint(0U)), (15, @rive.Float32(c_deg(rot_deg)))]),
      rig_obj(89, [
        (5, @rive.Uint(1U)),
        (190, @rive.Flag(has_min)),
        (183, @rive.Float32(c_deg(min_deg))),
        (191, @rive.Flag(has_max)),
        (184, @rive.Float32(c_deg(max_deg))),
      ]),
    ])
    let ov = f.solve_constraints()
    let (w, _) = f.world_with(1, identity(), ov)
    let mut got = w.decompose().rotation
    let mut exp = c_deg(exp_deg)
    if (exp.abs() - @math.PI).abs() < 1.0e-6 {
      got = got.abs()
      exp = exp.abs()
    }
    rig_near(got, exp, 1.0e-4)
  }

  // Shortest-arc strength blending crosses +/-pi instead of sweeping through 0.
  let f2 = rig_frame([
    rig_obj(1, [(7, @rive.Float32(100)), (8, @rive.Float32(100))]),
    rig_obj(2, [(5, @rive.Uint(0U)), (15, @rive.Float32(c_deg(170.0)))]),
    rig_obj(2, [(5, @rive.Uint(0U)), (15, @rive.Float32(c_deg(-170.0)))]),
    rig_obj(89, [
      (5, @rive.Uint(1U)),
      (173, @rive.Uint(2U)),
      (172, @rive.Float32(0.5)),
    ]),
  ])
  let ov2 = f2.solve_constraints()
  let (w2, _) = f2.world_with(1, identity(), ov2)
  rig_near(w2.decompose().rotation.abs(), @math.PI, 1.0e-4)
}

///|
test "TransformConstraint and DistanceConstraint (Closer/Further/Exact) match upstream formulas" {
  // TransformConstraint with sourceSpace=local, destSpace=local, strength=0.5
  let half_pi = @math.PI / 2.0
  let f = rig_frame([
    rig_obj(1, [(7, @rive.Float32(300)), (8, @rive.Float32(300))]),
    rig_obj(2, [(5, @rive.Uint(0U)), (13, @rive.Float32(100))]),
    rig_obj(2, [
      (5, @rive.Uint(1U)),
      (13, @rive.Float32(20)),
      (14, @rive.Float32(40)),
      (15, @rive.Float32(half_pi)),
      (16, @rive.Float32(2.0)),
      (17, @rive.Float32(0.5)),
    ]),
    rig_obj(2, [
      (5, @rive.Uint(0U)),
      (13, @rive.Float32(10)),
      (14, @rive.Float32(20)),
    ]),
    rig_obj(2, [(5, @rive.Uint(3U))]),
    rig_obj(83, [
      (5, @rive.Uint(4U)),
      (173, @rive.Uint(2U)),
      (179, @rive.Uint(1U)),
      (180, @rive.Uint(1U)),
      (172, @rive.Float32(0.5)),
    ]),
  ])
  let ov = f.solve_constraints()
  let (w4, _) = f.world_with(4, identity(), ov)
  let c4 = w4.decompose()
  // Target local = (20,40,rot=pi/2,sx=2,sy=0.5) => in owner parent (10,20): (30,60,rot=pi/2,sx=2,sy=0.5).
  // Owner FK world = (10,20,rot=0,sx=1,sy=1). Midpoint at strength=0.5:
  rig_near(c4.x, 20.0, 1.0e-5)
  rig_near(c4.y, 40.0, 1.0e-5)
  rig_near(c4.rotation, half_pi * 0.5, 1.0e-5)
  rig_near(c4.scale_x, 1.5, 1.0e-5)
  rig_near(c4.scale_y, 0.75, 1.0e-5)

  // DistanceConstraint modes 0 (Closer), 1 (Further), 2 (Exact) + coincident guard
  let fd = rig_frame([
    rig_obj(1, [(7, @rive.Float32(300)), (8, @rive.Float32(300))]),
    rig_obj(2, [
      (5, @rive.Uint(0U)),
      (13, @rive.Float32(100)),
      (14, @rive.Float32(100)),
    ]),
    rig_obj(2, [
      (5, @rive.Uint(0U)),
      (13, @rive.Float32(160)),
      (14, @rive.Float32(100)),
    ]),
    rig_obj(82, [
      (5, @rive.Uint(2U)),
      (173, @rive.Uint(1U)),
      (177, @rive.Float32(40)),
      (178, @rive.Uint(0U)), // Closer: dist 60 > 40 => pulls to (140, 100)
    ]),
  ])
  let (wd0, _) = fd.world_with(2, identity(), fd.solve_constraints())
  rig_near(wd0.x, 140.0, 1.0e-5)
  rig_near(wd0.y, 100.0, 1.0e-5)

  // Closer with dist 80 > current 60 => no move
  fd.pose[(3, 177)] = @rive.Float32(80)
  let (wd1, _) = fd.world_with(2, identity(), fd.solve_constraints())
  rig_near(wd1.x, 160.0, 1.0e-5)

  // Further (mode 1) with dist 80 > current 60 => pushes to (180, 100)
  fd.pose[(3, 178)] = @rive.Uint(1U)
  let (wd2, _) = fd.world_with(2, identity(), fd.solve_constraints())
  rig_near(wd2.x, 180.0, 1.0e-5)

  // Exact (mode 2) with dist 30 and strength 0.5 => midpoint between 160 and 130 = 145
  fd.pose[(3, 178)] = @rive.Uint(2U)
  fd.pose[(3, 177)] = @rive.Float32(30)
  fd.pose[(3, 172)] = @rive.Float32(0.5)
  let (wd3, _) = fd.world_with(2, identity(), fd.solve_constraints())
  rig_near(wd3.x, 145.0, 1.0e-5)

  // Coincident target (< 0.001) stays finite without NaN
  fd.pose[(2, 13)] = @rive.Float32(100)
  let (wd4, _) = fd.world_with(2, identity(), fd.solve_constraints())
  rig_near(wd4.x, 100.0, 1.0e-5)
  rig_near(wd4.y, 100.0, 1.0e-5)
}

///|
test "IK over RotationConstraint, IK over DistanceConstraint, sibling dependency and invalid constraint warnings" {
  // 1) RootBone with DistanceConstraint pinned near (100, 100) + Bone 1 with 2-bone IK:
  //    IK keeps RootBone pinned at distance 1 from (100, 101) while Bone 1 tip reaches (160, 130).
  let f = rig_frame([
    rig_obj(1, [(7, @rive.Float32(300)), (8, @rive.Float32(300))]),
    rig_obj(2, [
      (5, @rive.Uint(0U)),
      (13, @rive.Float32(100)),
      (14, @rive.Float32(101)),
    ]), // 1: dist target
    rig_obj(2, [
      (5, @rive.Uint(0U)),
      (13, @rive.Float32(160)),
      (14, @rive.Float32(130)),
    ]), // 2: ik target
    rig_obj(41, [
      (5, @rive.Uint(0U)),
      (90, @rive.Float32(100)),
      (91, @rive.Float32(80)),
      (89, @rive.Float32(50)),
    ]), // 3: RootBone
    rig_obj(82, [
      (5, @rive.Uint(3U)),
      (173, @rive.Uint(1U)),
      (177, @rive.Float32(1)),
      (178, @rive.Uint(0U)), // Closer => pins RootBone 1px from (100, 101) => (100, 100)
    ]),
    rig_obj(40, [(5, @rive.Uint(3U)), (89, @rive.Float32(40))]), // 5: Bone 1
    rig_obj(81, [
      (5, @rive.Uint(5U)),
      (173, @rive.Uint(2U)),
      (175, @rive.Uint(1U)),
    ]),
    // Non-chain sibling child of RootBone (id 7) must inherit POST-IK RootBone transform!
    rig_obj(2, [
      (5, @rive.Uint(3U)),
      (13, @rive.Float32(50)),
      (14, @rive.Float32(0)),
    ]),
  ])
  let ov = f.solve_constraints()
  let (w_root, _) = f.world_with(3, identity(), ov)
  let (w_tip, _) = f.world_with(5, identity(), ov)
  let (w_sib, _) = f.world_with(7, identity(), ov)
  rig_near(pt(w_root.x, w_root.y).to(pt(100.0, 101.0)).length(), 1.0, 1.0e-4)
  let tip = w_tip.apply(pt(40.0, 0.0))
  rig_near(tip.x, 160.0, 1.0e-3)
  rig_near(tip.y, 130.0, 1.0e-3)
  // Sibling at local (50, 0) on RootBone coincides with Bone 1 origin (w_tip.x, w_tip.y).
  rig_near(w_sib.x, w_tip.x, 1.0e-4)
  rig_near(w_sib.y, w_tip.y, 1.0e-4)

  // 2) Bad references emit exact constraint type warnings and never crash.
  let bad = board_from(
    [
      rig_obj(1, [(7, @rive.Float32(100)), (8, @rive.Float32(100))]),
      rig_obj(2, [(5, @rive.Uint(0U))]),
      rig_obj(2, [(5, @rive.Uint(0U))]),
      rig_obj(82, [(5, @rive.Uint(1U))]), // DistanceConstraint missing required target
      rig_obj(83, [(5, @rive.Uint(1U)), (173, @rive.Uint(999U))]), // TransformConstraint OOB target
      rig_obj(87, [(5, @rive.Uint(1U)), (173, @rive.Uint(1U))]), // TranslationConstraint self-cycle
      rig_obj(88, [(5, @rive.Uint(1U)), (173, @rive.Uint(2U))]), // Mutual cycle: 1 -> 2
      rig_obj(89, [(5, @rive.Uint(2U)), (173, @rive.Uint(1U))]), // Mutual cycle: 2 -> 1
      rig_obj(81, [(5, @rive.Uint(1U)), (173, @rive.Uint(2U))]), // IK on non-bone Node
    ],
    [],
  )
  assert_true(bad.info.warnings.contains("DistanceConstraint"))
  assert_true(bad.info.warnings.contains("TransformConstraint"))
  assert_true(bad.info.warnings.contains("TranslationConstraint"))
  assert_true(bad.info.warnings.contains("ScaleConstraint"))
  assert_true(bad.info.warnings.contains("RotationConstraint"))
  assert_true(bad.info.warnings.contains("IKConstraint"))
  assert_eq(bad.frame.constraints.length(), 0)
}
