///|
fn rig_near(actual : Double, expected : Double, tol : Double) -> Unit raise {
  if (actual - expected).abs() > tol {
    fail("expected \{expected} +/- \{tol}, got \{actual}")
  }
}

///|
fn rig_obj(
  kind : Int32,
  props : Array[(Int32, @rive.RivValue)],
) -> @rive.RivObject {
  let map : Map[Int32, @rive.RivValue] = Map([])
  for entry in props {
    let (k, v) = entry
    map[k] = v
  }
  { kind, props: map, }
}

///|
fn rig_frame(objects : Array[@rive.RivObject]) -> Frame {
  let children : Array[Array[Int32]] = Array::makei(objects.length(), fn(_) {
    []
  })
  for i in 1..<objects.length() {
    let parent = int_field(objects[i], 5, 0)
    if parent >= 0 && parent < objects.length() {
      children[parent].push(i)
    }
  }
  { objects, children, pose: {}, }
}

///|
fn pack4(a : UInt32, b : UInt32, c : UInt32, d : UInt32) -> UInt32 {
  (a & 0xFFU) | ((b & 0xFFU) << 8) | ((c & 0xFFU) << 16) | ((d & 0xFFU) << 24)
}

///|
test "bone hierarchy inherits parent transforms, length anchoring, root keys and opacity" {
  let half_pi = @math.PI / 2.0
  // 0: Artboard
  // 1: Group (x=10, y=20, scaleX=2, scaleY=1, opacity=0.5)
  // 2: RootBone under Group (x90=5, y91=3, bogus 13/14 ignored, length=40, rot=pi/2, opacity=0.8)
  // 3: Bone under RootBone (bogus 13/14 ignored, length=30, rot=-pi/2, opacity=0.5)
  // 4: RootBone under Bone (x90=7, y91=-4, length=10) -> uses own 90/91, not parent length
  let f = rig_frame([
    rig_obj(1, [(7, @rive.Float32(200)), (8, @rive.Float32(200))]),
    rig_obj(2, [
      (5, @rive.Uint(0U)),
      (13, @rive.Float32(10)),
      (14, @rive.Float32(20)),
      (16, @rive.Float32(2)),
      (17, @rive.Float32(1)),
      (18, @rive.Float32(0.5)),
    ]),
    rig_obj(41, [
      (5, @rive.Uint(1U)),
      (13, @rive.Float32(999)),
      (14, @rive.Float32(-999)),
      (90, @rive.Float32(5)),
      (91, @rive.Float32(3)),
      (89, @rive.Float32(40)),
      (15, @rive.Float32(half_pi)),
      (18, @rive.Float32(0.8)),
    ]),
    rig_obj(40, [
      (5, @rive.Uint(2U)),
      (13, @rive.Float32(777)),
      (14, @rive.Float32(-777)),
      (89, @rive.Float32(30)),
      (15, @rive.Float32(-half_pi)),
      (18, @rive.Float32(0.5)),
    ]),
    rig_obj(41, [
      (5, @rive.Uint(3U)),
      (90, @rive.Float32(7)),
      (91, @rive.Float32(-4)),
      (89, @rive.Float32(10)),
    ]),
  ])

  // RootBone world origin = Group(10 + 2*5, 20 + 1*3) = (20, 23).
  let (m_root, a_root) = f.world(2, identity())
  rig_near(m_root.x, 20.0, 1.0e-6)
  rig_near(m_root.y, 23.0, 1.0e-6)
  rig_near(a_root, 0.4, 1.0e-6)

  // Child Bone starts at RootBone tip: local (40, 0) rotated +pi/2 => (0, 40) in Group => (20, 63).
  // Rotation cancels back to 0, while Group's scaleX=2 rotates through +pi/2 then -pi/2:
  // M_group * R(pi/2) * T(40,0) * R(-pi/2):
  // linear = [[2,0],[0,1]] * [[0,-1],[1,0]] * [[0,1],[-1,0]] = [[2,0],[0,1]].
  let (m_bone, a_bone) = f.world(3, identity())
  rig_near(m_bone.x, 20.0, 1.0e-6)
  rig_near(m_bone.y, 63.0, 1.0e-6)
  rig_near(m_bone.a, 2.0, 1.0e-6)
  rig_near(m_bone.d, 1.0, 1.0e-6)
  rig_near(a_bone, 0.2, 1.0e-6)

  // Nested RootBone under Bone uses its own 90/91=(7,-4), not Bone's length 30.
  let (m_nested_root, _) = f.world(4, identity())
  rig_near(m_nested_root.x, 20.0 + 2.0 * 7.0, 1.0e-6)
  rig_near(m_nested_root.y, 63.0 - 4.0, 1.0e-6)

  // Animating parent RootBone length (key 89) via pose moves the child bone tip anchor.
  f.pose[(2, 89)] = @rive.Float32(75)
  let (m_bone_anim, _) = f.world(3, identity())
  rig_near(m_bone_anim.x, 20.0, 1.0e-6)
  rig_near(m_bone_anim.y, 23.0 + 75.0, 1.0e-6)
}

///|
test "matrix invert_or_identity and Rive xx/yx/xy/yy property mapping" {
  let angle = 0.6
  let c = @math.cos(angle)
  let s = @math.sin(angle)
  // Store rotation+scale+translation using Rive's Skin key order: 104=xx, 105=yx, 106=xy, 107=yy.
  let f = rig_frame([
    rig_obj(1, [(7, @rive.Float32(100)), (8, @rive.Float32(100))]),
    rig_obj(43, [
      (5, @rive.Uint(0U)),
      (104, @rive.Float32(c * 2.0)),
      (105, @rive.Float32(-s * 3.0)),
      (106, @rive.Float32(s * 2.0)),
      (107, @rive.Float32(c * 3.0)),
      (108, @rive.Float32(15.0)),
      (109, @rive.Float32(-25.0)),
    ]),
  ])
  let m = f.matrix_props(1, 104, 105, 106, 107, 108, 109)
  // Verify (1, 0) maps to (2*cos + 15, 2*sin - 25) and (0, 1) maps to (-3*sin + 15, 3*cos - 25).
  let ex = m.apply(pt(1.0, 0.0))
  rig_near(ex.x, 2.0 * c + 15.0, 1.0e-6)
  rig_near(ex.y, 2.0 * s - 25.0, 1.0e-6)
  let ey = m.apply(pt(0.0, 1.0))
  rig_near(ey.x, -3.0 * s + 15.0, 1.0e-6)
  rig_near(ey.y, 3.0 * c - 25.0, 1.0e-6)

  // M * M^-1 == I
  let inv = m.invert_or_identity()
  let prod = m.concat(inv)
  rig_near(prod.a, 1.0, 1.0e-6)
  rig_near(prod.b, 0.0, 1.0e-6)
  rig_near(prod.c, 0.0, 1.0e-6)
  rig_near(prod.d, 1.0, 1.0e-6)
  rig_near(prod.x, 0.0, 1.0e-6)
  rig_near(prod.y, 0.0, 1.0e-6)

  // Singular matrix safely falls back to identity.
  let singular : Matrix = { a: 0, b: 0, c: 0, d: 0, x: 10, y: 20, }
  let fallback = singular.invert_or_identity()
  rig_near(fallback.a, 1.0, 1.0e-9)
  rig_near(fallback.d, 1.0, 1.0e-9)
  rig_near(fallback.x, 0.0, 1.0e-9)
  rig_near(fallback.y, 0.0, 1.0e-9)
}

///|
test "4-way skinning supports high-bit uint32 weights, default 255/1, cubic handles and shape transform cancel" {
  // 0: Artboard (200x200)
  // 1..4: Four RootBones initially at x=0,10,20,30, y=0 (bind transforms = identity translated by x)
  // 5: Shape translated by (50, 40) to test inverse shape transform in local draw output
  // 6: PointsPath (closed) with bogus own transform (13=88, 14=-77) that must be ignored when skinned
  // 7: Skin (identity bind)
  // 8..11: Tendons for bones 1..4
  // 12: StraightVertex (10, 0) + 13: default Weight (omitted 102/103 => 255/1)
  // 14: StraightVertex (0, 0) + 15: 4-way Weight with lane 3 = 130 (>= 128, sets uint32 sign bit)
  // 16: CubicDetachedVertex (0, 0, in=(-10,0), out=(10,0)) + 17: CubicWeight with distinct in/out bone weights
  let f = rig_frame([
    rig_obj(1, [(7, @rive.Float32(200)), (8, @rive.Float32(200))]),
    rig_obj(41, [(5, @rive.Uint(0U)), (90, @rive.Float32(0))]),
    rig_obj(41, [(5, @rive.Uint(0U)), (90, @rive.Float32(10))]),
    rig_obj(41, [(5, @rive.Uint(0U)), (90, @rive.Float32(20))]),
    rig_obj(41, [(5, @rive.Uint(0U)), (90, @rive.Float32(30))]),
    rig_obj(3, [
      (5, @rive.Uint(0U)),
      (13, @rive.Float32(50)),
      (14, @rive.Float32(40)),
    ]),
    rig_obj(16, [
      (5, @rive.Uint(5U)),
      (32, @rive.Flag(true)),
      (13, @rive.Float32(88)),
      (14, @rive.Float32(-77)),
    ]),
    rig_obj(43, [(5, @rive.Uint(6U))]),
    rig_obj(44, [
      (5, @rive.Uint(7U)),
      (95, @rive.Uint(1U)),
      (100, @rive.Float32(0)),
    ]),
    rig_obj(44, [
      (5, @rive.Uint(7U)),
      (95, @rive.Uint(2U)),
      (100, @rive.Float32(10)),
    ]),
    rig_obj(44, [
      (5, @rive.Uint(7U)),
      (95, @rive.Uint(3U)),
      (100, @rive.Float32(20)),
    ]),
    rig_obj(44, [
      (5, @rive.Uint(7U)),
      (95, @rive.Uint(4U)),
      (100, @rive.Float32(30)),
    ]),
    rig_obj(5, [
      (5, @rive.Uint(6U)),
      (24, @rive.Float32(10)),
      (25, @rive.Float32(0)),
    ]),
    rig_obj(45, [(5, @rive.Uint(12U))]),
    rig_obj(5, [
      (5, @rive.Uint(6U)),
      (24, @rive.Float32(0)),
      (25, @rive.Float32(0)),
    ]),
    rig_obj(45, [
      (5, @rive.Uint(14U)),
      (102, @rive.Uint(pack4(25U, 45U, 55U, 130U))),
      (103, @rive.Uint(pack4(1U, 2U, 3U, 4U))),
    ]),
    rig_obj(6, [
      (5, @rive.Uint(6U)),
      (24, @rive.Float32(0)),
      (25, @rive.Float32(0)),
      (84, @rive.Float32(@math.PI)),
      (85, @rive.Float32(10)),
      (86, @rive.Float32(0)),
      (87, @rive.Float32(10)),
    ]),
    rig_obj(46, [
      (5, @rive.Uint(16U)),
      (102, @rive.Uint(pack4(255U, 0U, 0U, 0U))),
      (103, @rive.Uint(pack4(1U, 0U, 0U, 0U))),
      (110, @rive.Uint(pack4(255U, 0U, 0U, 0U))),
      (111, @rive.Uint(pack4(2U, 0U, 0U, 0U))),
      (112, @rive.Uint(pack4(255U, 0U, 0U, 0U))),
      (113, @rive.Uint(pack4(4U, 0U, 0U, 0U))),
    ]),
    rig_obj(20, [(5, @rive.Uint(5U))]),
    rig_obj(18, [(5, @rive.Uint(18U)), (37, @rive.Color(0xFF112233U))]),
  ])

  // Move the four bones by dx = +10, +20, +30, +40 (and dy = +5, +10, +15, +20).
  f.pose[(1, 90)] = @rive.Float32(10)
  f.pose[(1, 91)] = @rive.Float32(5)
  f.pose[(2, 90)] = @rive.Float32(30)
  f.pose[(2, 91)] = @rive.Float32(10)
  f.pose[(3, 90)] = @rive.Float32(50)
  f.pose[(3, 91)] = @rive.Float32(15)
  f.pose[(4, 90)] = @rive.Float32(70)
  f.pose[(4, 91)] = @rive.Float32(20)

  let vs = f.skinned_vertices(6, 7)
  assert_eq(vs.length(), 3)
  // v0: default Weight (255 on slot 1) => (10,0) + (10,5) = (20,5)
  rig_near(vs[0].p.x, 20.0, 1.0e-6)
  rig_near(vs[0].p.y, 5.0, 1.0e-6)
  // v1: 4-way blend (25*10 + 45*20 + 55*30 + 130*40)/255 = 8000/255, y = (25*5 + 45*10 + 55*15 + 130*20)/255 = 4000/255
  rig_near(vs[1].p.x, 8000.0 / 255.0, 1.0e-6)
  rig_near(vs[1].p.y, 4000.0 / 255.0, 1.0e-6)
  // v2: point on bone 1 => (10, 5), incoming (-10,0) on bone 2 => (10, 10), outgoing (10,0) on bone 4 => (50, 20)
  rig_near(vs[2].p.x, 10.0, 1.0e-6)
  rig_near(vs[2].p.y, 5.0, 1.0e-6)
  rig_near(vs[2].incoming.x, 10.0, 1.0e-6)
  rig_near(vs[2].incoming.y, 10.0, 1.0e-6)
  rig_near(vs[2].outgoing.x, 50.0, 1.0e-6)
  rig_near(vs[2].outgoing.y, 20.0, 1.0e-6)

  // Draw cancels Shape's (50, 40) transform so draw.transform * local_pt lands back at world (20, 5).
  let draw = f.draw(5, identity()).unwrap()
  let start = draw.paths[0].segments[0]
  let world_start = draw.transform.apply(pt(start[0], start[1]))
  rig_near(world_start.x, 20.0, 1.0e-6)
  rig_near(world_start.y, 5.0, 1.0e-6)
}

///|
test "bad bone/tendon/weight references, unweighted vertices and non-bone parent stay safe" {
  // 0: Artboard
  // 1: Bone parented directly to Artboard (not a Bone) -> x falls back to 0
  // 2: Shape
  // 3: PointsPath (closed)
  // 4: Skin with (5) out-of-range tendon boneId=999, (6) non-bone tendon boneId=2 (Shape)
  // 7: Unweighted StraightVertex (12, 34)
  // 8: StraightVertex (5, 6) + 9: Weight referencing out-of-range slot 88 (and zero-weight slot 255)
  // 10: CubicDetachedVertex (20, 30) + 11: mismatched Weight (kind 45, not CubicWeight 46) -> treated as unweighted
  let f = rig_frame([
    rig_obj(1, [(7, @rive.Float32(100)), (8, @rive.Float32(100))]),
    rig_obj(40, [(5, @rive.Uint(0U)), (89, @rive.Float32(40))]),
    rig_obj(3, [(5, @rive.Uint(0U))]),
    rig_obj(16, [(5, @rive.Uint(2U)), (32, @rive.Flag(true))]),
    rig_obj(43, [
      (5, @rive.Uint(3U)),
      (108, @rive.Float32(100)),
      (109, @rive.Float32(50)),
    ]),
    rig_obj(44, [(5, @rive.Uint(4U)), (95, @rive.Uint(999U))]),
    rig_obj(44, [(5, @rive.Uint(4U)), (95, @rive.Uint(2U))]),
    rig_obj(5, [
      (5, @rive.Uint(3U)),
      (24, @rive.Float32(12)),
      (25, @rive.Float32(34)),
    ]),
    rig_obj(5, [
      (5, @rive.Uint(3U)),
      (24, @rive.Float32(5)),
      (25, @rive.Float32(6)),
    ]),
    rig_obj(45, [
      (5, @rive.Uint(8U)),
      (102, @rive.Uint(pack4(255U, 0U, 0U, 0U))),
      (103, @rive.Uint(pack4(88U, 255U, 0U, 0U))),
    ]),
    rig_obj(6, [
      (5, @rive.Uint(3U)),
      (24, @rive.Float32(20)),
      (25, @rive.Float32(30)),
      (84, @rive.Float32(0)),
      (85, @rive.Float32(5)),
      (86, @rive.Float32(0)),
      (87, @rive.Float32(5)),
    ]),
    rig_obj(45, [(5, @rive.Uint(10U))]),
  ])

  let (orphan_m, _) = f.world(1, identity())
  rig_near(orphan_m.x, 0.0, 1.0e-9)
  rig_near(orphan_m.y, 0.0, 1.0e-9)

  let vs = f.skinned_vertices(3, 4)
  assert_eq(vs.length(), 3)
  // Unweighted straight vertex keeps original local coords (12, 34).
  rig_near(vs[0].p.x, 12.0, 1.0e-6)
  rig_near(vs[0].p.y, 34.0, 1.0e-6)
  // Out-of-range weight index safely falls back to identity => skin_world * (5,6) = (105, 56).
  rig_near(vs[1].p.x, 105.0, 1.0e-6)
  rig_near(vs[1].p.y, 56.0, 1.0e-6)
  // CubicVertex with plain Weight(45) does not fit => treated as unweighted, keeps (20, 30).
  rig_near(vs[2].p.x, 20.0, 1.0e-6)
  rig_near(vs[2].p.y, 30.0, 1.0e-6)
}

///|
test "board_from emits no warnings for bones/skin and keeps IKConstraint and Mesh warnings" {
  let supported = board_from(
    [
      rig_obj(1, [(7, @rive.Float32(100)), (8, @rive.Float32(100))]),
      rig_obj(41, [(5, @rive.Uint(0U)), (89, @rive.Float32(30))]),
      rig_obj(40, [(5, @rive.Uint(1U)), (89, @rive.Float32(20))]),
      rig_obj(3, [(5, @rive.Uint(0U))]),
      rig_obj(16, [(5, @rive.Uint(3U)), (32, @rive.Flag(true))]),
      rig_obj(43, [(5, @rive.Uint(4U))]),
      rig_obj(44, [(5, @rive.Uint(5U)), (95, @rive.Uint(1U))]),
      rig_obj(5, [(5, @rive.Uint(4U))]),
      rig_obj(45, [(5, @rive.Uint(7U))]),
      rig_obj(6, [(5, @rive.Uint(4U))]),
      rig_obj(46, [(5, @rive.Uint(9U))]),
    ],
    [],
  )
  assert_eq(supported.info.warnings, [])

  let with_unsupported = board_from(
    [
      rig_obj(1, [(7, @rive.Float32(100)), (8, @rive.Float32(100))]),
      rig_obj(41, [(5, @rive.Uint(0U)), (89, @rive.Float32(30))]),
      rig_obj(40, [(5, @rive.Uint(1U)), (89, @rive.Float32(20))]),
      rig_obj(81, [(5, @rive.Uint(2U))]),
      rig_obj(109, [(5, @rive.Uint(0U))]),
    ],
    [],
  )
  assert_true(with_unsupported.info.warnings.contains("IKConstraint"))
  assert_true(with_unsupported.info.warnings.contains("Mesh"))
  assert_false(with_unsupported.info.warnings.contains("RootBone"))
  assert_false(with_unsupported.info.warnings.contains("Bone"))
}
