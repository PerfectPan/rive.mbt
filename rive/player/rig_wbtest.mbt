///|
fn rig_obj(
  kind : Int32,
  props : Array[(Int32, @rive.RivValue)],
) -> @rive.RivObject {
  { kind, props: Map(props), }
}

///|
fn rig_board(
  width : Double,
  height : Double,
  name? : String,
  vm? : UInt32,
  layout? : UInt32,
) -> @rive.RivObject {
  let fields : Array[(Int32, @rive.RivValue)] = []
  if name is Some(n) {
    fields.push((4, @rive.Text(n)))
  }
  fields.push((7, @rive.Float32(width)))
  fields.push((8, @rive.Float32(height)))
  if vm is Some(id) {
    fields.push((583, @rive.Uint(id)))
  }
  if layout is Some(id) {
    fields.push((494, @rive.Uint(id)))
  }
  rig_obj(1, fields)
}

///|
fn rig_node(parent : UInt32, x : Double, y : Double) -> @rive.RivObject {
  rig_obj(2, [
    (5, @rive.Uint(parent)),
    (13, @rive.Float32(x)),
    (14, @rive.Float32(y)),
  ])
}

///|
fn rig_shape(parent : UInt32, x : Double, y : Double) -> @rive.RivObject {
  rig_obj(3, [
    (5, @rive.Uint(parent)),
    (13, @rive.Float32(x)),
    (14, @rive.Float32(y)),
  ])
}

///|
fn rig_vertex(path : UInt32, x : Double, y : Double) -> @rive.RivObject {
  rig_obj(5, [
    (5, @rive.Uint(path)),
    (24, @rive.Float32(x)),
    (25, @rive.Float32(y)),
  ])
}

///|
fn rig_rect(
  parent : UInt32,
  width : Double,
  height : Double,
) -> @rive.RivObject {
  rig_obj(7, [
    (5, @rive.Uint(parent)),
    (20, @rive.Float32(width)),
    (21, @rive.Float32(height)),
  ])
}

///|
fn rig_item(
  parent : UInt32,
  style? : UInt32,
  width? : Double,
  height? : Double,
  name? : String,
) -> @rive.RivObject {
  let fields : Array[(Int32, @rive.RivValue)] = []
  if name is Some(n) {
    fields.push((4, @rive.Text(n)))
  }
  fields.push((5, @rive.Uint(parent)))
  if width is Some(w) {
    fields.push((7, @rive.Float32(w)))
  }
  if height is Some(h) {
    fields.push((8, @rive.Float32(h)))
  }
  if style is Some(id) {
    fields.push((494, @rive.Uint(id)))
  }
  rig_obj(409, fields)
}

///|
fn rig_vm_number(
  prop : UInt32,
  value : Double,
  parent? : UInt32,
) -> @rive.RivObject {
  rig_vm_value(442, prop, parent, @rive.Float32(value), 575)
}

///|
fn rig_vm_string(
  prop : UInt32,
  value : String,
  parent? : UInt32,
) -> @rive.RivObject {
  rig_vm_value(433, prop, parent, @rive.Text(value), 561)
}

///|
fn rig_vm_value(
  kind : Int32,
  prop : UInt32,
  parent : UInt32?,
  value : @rive.RivValue,
  value_key : Int32,
) -> @rive.RivObject {
  let fields : Array[(Int32, @rive.RivValue)] = []
  if parent is Some(id) {
    fields.push((5, @rive.Uint(id)))
  }
  fields.push((554, @rive.Uint(prop)))
  fields.push((value_key, value))
  rig_obj(kind, fields)
}

///|
fn rig_grid_track(
  parent : UInt32,
  track_type : UInt32,
  value : Double,
  collection? : UInt32,
) -> @rive.RivObject {
  let fields : Array[(Int32, @rive.RivValue)] = [(5, @rive.Uint(parent))]
  if collection is Some(id) {
    fields.push((1061, @rive.Uint(id)))
  }
  fields.push((1062, @rive.Uint(track_type)))
  fields.push((1063, @rive.Float32(value)))
  rig_obj(1058, fields)
}

///|
fn rig_layout_style(
  parent : UInt32,
  width_scale~ : UInt32,
  height_scale~ : UInt32,
  units? : (UInt32, UInt32),
) -> @rive.RivObject {
  let fields : Array[(Int32, @rive.RivValue)] = [(5, @rive.Uint(parent))]
  if units is Some((w, h)) {
    fields.push((607, @rive.Uint(w)))
    fields.push((608, @rive.Uint(h)))
  }
  fields.push((655, @rive.Uint(width_scale)))
  fields.push((656, @rive.Uint(height_scale)))
  rig_obj(420, fields)
}

///|
fn rig_participant(
  parent : UInt32,
  width_scale : UInt32,
  height_scale : UInt32,
) -> @rive.RivObject {
  rig_obj(1066, [
    (5, @rive.Uint(parent)),
    (655, @rive.Uint(width_scale)),
    (656, @rive.Uint(height_scale)),
  ])
}

///|
fn rig_ik(
  bone : UInt32,
  target : UInt32,
  parent_bone_count : UInt32,
  strength? : Double,
) -> @rive.RivObject {
  let fields : Array[(Int32, @rive.RivValue)] = [(5, @rive.Uint(bone))]
  if strength is Some(s) {
    fields.push((172, @rive.Float32(s)))
  }
  fields.push((173, @rive.Uint(target)))
  fields.push((175, @rive.Uint(parent_bone_count)))
  rig_obj(81, fields)
}

///|
fn rig_tendon(skin : UInt32, bone : UInt32, tx : Double) -> @rive.RivObject {
  rig_obj(44, [
    (5, @rive.Uint(skin)),
    (95, @rive.Uint(bone)),
    (100, @rive.Float32(tx)),
  ])
}

///|
fn rig_keyframe(
  frame : UInt32,
  interpolation : UInt32,
  value : Double,
) -> @rive.RivObject {
  rig_obj(30, [
    (67, @rive.Uint(frame)),
    (68, @rive.Uint(interpolation)),
    (70, @rive.Float32(value)),
  ])
}

///|
fn rig_run(
  parent : UInt32,
  text : String,
  style : UInt32,
  name? : String,
) -> @rive.RivObject {
  let fields : Array[(Int32, @rive.RivValue)] = [
    (5, @rive.Uint(parent)),
    (268, @rive.Text(text)),
    (272, @rive.Uint(style)),
  ]
  if name is Some(n) {
    fields.push((4, @rive.Text(n)))
  }
  rig_obj(135, fields)
}

///|
fn rig_text_style(
  parent : UInt32,
  size : Double,
  font? : UInt32,
) -> @rive.RivObject {
  let fields : Array[(Int32, @rive.RivValue)] = [
    (5, @rive.Uint(parent)),
    (274, @rive.Float32(size)),
  ]
  if font is Some(id) {
    fields.push((279, @rive.Uint(id)))
  }
  rig_obj(137, fields)
}

///|
fn rig_semantic(
  parent : UInt32,
  role : UInt32,
  label : String,
  flags? : UInt32,
) -> @rive.RivObject {
  let fields : Array[(Int32, @rive.RivValue)] = [
    (5, @rive.Uint(parent)),
    (982, @rive.Uint(role)),
    (983, @rive.Text(label)),
  ]
  if flags is Some(f) {
    fields.push((988, @rive.Uint(f)))
  }
  rig_obj(668, fields)
}

///|
fn frame_children(objects : Array[@rive.RivObject]) -> Array[Array[Int32]] {
  let children : Array[Array[Int32]] = Array::makei(objects.length(), fn(_) {
    []
  })
  for i in 1..<objects.length() {
    let parent = int_field(objects[i], 5, 0)
    if parent >= 0 && parent < objects.length() {
      children[parent].push(i)
    }
  }
  children
}

///|
fn plain_frame(objects : Array[@rive.RivObject]) -> Frame {
  Frame::new(objects, frame_children(objects))
}

///|
fn rig_frame(objects : Array[@rive.RivObject]) -> Frame {
  let children = frame_children(objects)
  let bone_ids : Array[Int32] = []
  for i in 1..<objects.length() {
    if objects[i].kind == 40 || objects[i].kind == 41 {
      bone_ids.push(i)
    }
  }
  let warnings : Set[String] = Set([])
  let constraints = build_constraints(objects, children, warnings)
  Frame::new(objects, children, constraints~, bone_ids~)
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
    rig_board(200, 200),
    rig_obj(2, [
      (5, Uint(0U)),
      (13, Float32(10)),
      (14, Float32(20)),
      (16, Float32(2)),
      (17, Float32(1)),
      (18, Float32(0.5)),
    ]),
    rig_obj(41, [
      (5, Uint(1U)),
      (13, Float32(999)),
      (14, Float32(-999)),
      (90, Float32(5)),
      (91, Float32(3)),
      (89, Float32(40)),
      (15, Float32(half_pi)),
      (18, Float32(0.8)),
    ]),
    rig_obj(40, [
      (5, Uint(2U)),
      (13, Float32(777)),
      (14, Float32(-777)),
      (89, Float32(30)),
      (15, Float32(-half_pi)),
      (18, Float32(0.5)),
    ]),
    rig_obj(41, [
      (5, Uint(3U)),
      (90, Float32(7)),
      (91, Float32(-4)),
      (89, Float32(10)),
    ]),
  ])

  // RootBone world origin = Group(10 + 2*5, 20 + 1*3) = (20, 23).
  let (m_root, a_root) = f.world_with(2, identity(), {})
  rig_near_pair(m_root.x, m_root.y, 20.0, 23.0, 1.0e-6)
  assert_near(a_root, 0.4, 1.0e-6)

  // Child Bone starts at RootBone tip: local (40, 0) rotated +pi/2 => (0, 40) in Group => (20, 63).
  // Rotation cancels back to 0, while Group's scaleX=2 rotates through +pi/2 then -pi/2:
  // M_group * R(pi/2) * T(40,0) * R(-pi/2):
  // linear = [[2,0],[0,1]] * [[0,-1],[1,0]] * [[0,1],[-1,0]] = [[2,0],[0,1]].
  let (m_bone, a_bone) = f.world_with(3, identity(), {})
  rig_near_pair(m_bone.x, m_bone.y, 20.0, 63.0, 1.0e-6)
  rig_near_pair(m_bone.a, m_bone.d, 2.0, 1.0, 1.0e-6)
  assert_near(a_bone, 0.2, 1.0e-6)

  // Nested RootBone under Bone uses its own 90/91=(7,-4), not Bone's length 30.
  let (m_nested_root, _) = f.world_with(4, identity(), {})
  rig_near_pair(
    m_nested_root.x,
    m_nested_root.y,
    20.0 + 2.0 * 7.0,
    63.0 - 4.0,
    1.0e-6,
  )

  // Animating parent RootBone length (key 89) via pose moves the child bone tip anchor.
  f.pose[(2, 89)] = @rive.Float32(75)
  let (m_bone_anim, _) = f.world_with(3, identity(), {})
  rig_near_pair(m_bone_anim.x, m_bone_anim.y, 20.0, 23.0 + 75.0, 1.0e-6)
}

///|
test "matrix invert_or_identity and Rive xx/yx/xy/yy property mapping" {
  let angle = 0.6
  let c = @math.cos(angle)
  let s = @math.sin(angle)
  // Store rotation+scale+translation using Rive's Skin key order: 104=xx, 105=yx, 106=xy, 107=yy.
  let f = rig_frame([
    rig_board(100, 100),
    rig_obj(43, [
      (5, Uint(0U)),
      (104, Float32(c * 2.0)),
      (105, Float32(-s * 3.0)),
      (106, Float32(s * 2.0)),
      (107, Float32(c * 3.0)),
      (108, Float32(15.0)),
      (109, Float32(-25.0)),
    ]),
  ])
  let m = f.matrix_props(1, 104, 105, 106, 107, 108, 109)
  // Verify (1, 0) maps to (2*cos + 15, 2*sin - 25) and (0, 1) maps to (-3*sin + 15, 3*cos - 25).
  let ex = m.apply(pt(1.0, 0.0))
  rig_near_pair(ex.x, ex.y, 2.0 * c + 15.0, 2.0 * s - 25.0, 1.0e-6)
  let ey = m.apply(pt(0.0, 1.0))
  rig_near_pair(ey.x, ey.y, -3.0 * s + 15.0, 3.0 * c - 25.0, 1.0e-6)

  // M * M^-1 == I
  let inv = m.invert_or_identity()
  let prod = m.concat(inv)
  rig_near_pair(prod.a, prod.b, 1.0, 0.0, 1.0e-6)
  rig_near_pair(prod.c, prod.d, 0.0, 1.0, 1.0e-6)
  rig_near_pair(prod.x, prod.y, 0.0, 0.0, 1.0e-6)

  // Singular matrix safely falls back to identity.
  let singular : Matrix = { a: 0, b: 0, c: 0, d: 0, x: 10, y: 20, }
  let fallback = singular.invert_or_identity()
  rig_near_pair(fallback.a, fallback.d, 1.0, 1.0, 1.0e-9)
  rig_near_pair(fallback.x, fallback.y, 0.0, 0.0, 1.0e-9)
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
    rig_board(200, 200),
    rig_obj(41, [(5, Uint(0U)), (90, Float32(0))]),
    rig_obj(41, [(5, Uint(0U)), (90, Float32(10))]),
    rig_obj(41, [(5, Uint(0U)), (90, Float32(20))]),
    rig_obj(41, [(5, Uint(0U)), (90, Float32(30))]),
    rig_shape(0U, 50, 40),
    rig_obj(16, [
      (5, Uint(5U)),
      (32, Flag(true)),
      (13, Float32(88)),
      (14, Float32(-77)),
    ]),
    rig_obj(43, [(5, Uint(6U))]),
    rig_tendon(7U, 1U, 0),
    rig_tendon(7U, 2U, 10),
    rig_tendon(7U, 3U, 20),
    rig_tendon(7U, 4U, 30),
    rig_vertex(6U, 10, 0),
    rig_obj(45, [(5, Uint(12U))]),
    rig_vertex(6U, 0, 0),
    rig_obj(45, [
      (5, Uint(14U)),
      (102, Uint(pack4(25U, 45U, 55U, 130U))),
      (103, Uint(pack4(1U, 2U, 3U, 4U))),
    ]),
    rig_obj(6, [
      (5, Uint(6U)),
      (24, Float32(0)),
      (25, Float32(0)),
      (84, Float32(@math.PI)),
      (85, Float32(10)),
      (86, Float32(0)),
      (87, Float32(10)),
    ]),
    rig_obj(46, [
      (5, Uint(16U)),
      (102, Uint(pack4(255U, 0U, 0U, 0U))),
      (103, Uint(pack4(1U, 0U, 0U, 0U))),
      (110, Uint(pack4(255U, 0U, 0U, 0U))),
      (111, Uint(pack4(2U, 0U, 0U, 0U))),
      (112, Uint(pack4(255U, 0U, 0U, 0U))),
      (113, Uint(pack4(4U, 0U, 0U, 0U))),
    ]),
    rig_obj(20, [(5, Uint(5U))]),
    rig_obj(18, [(5, Uint(18U)), (37, Color(0xFF112233U))]),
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

  let vs = f.skinned_vertices(6, 7, {})
  assert_eq(vs.length(), 3)
  // v0: default Weight (255 on slot 1) => (10,0) + (10,5) = (20,5)
  rig_near_pair(vs[0].p.x, vs[0].p.y, 20.0, 5.0, 1.0e-6)
  // v1: 4-way blend (25*10 + 45*20 + 55*30 + 130*40)/255 = 8000/255, y = (25*5 + 45*10 + 55*15 + 130*20)/255 = 4000/255
  rig_near_pair(vs[1].p.x, vs[1].p.y, 8000.0 / 255.0, 4000.0 / 255.0, 1.0e-6)
  // v2: point on bone 1 => (10, 5), incoming (-10,0) on bone 2 => (10, 10), outgoing (10,0) on bone 4 => (50, 20)
  rig_near_pair(vs[2].p.x, vs[2].p.y, 10.0, 5.0, 1.0e-6)
  rig_near_pair(vs[2].incoming.x, vs[2].incoming.y, 10.0, 10.0, 1.0e-6)
  rig_near_pair(vs[2].outgoing.x, vs[2].outgoing.y, 50.0, 20.0, 1.0e-6)

  // Draw cancels Shape's (50, 40) transform so draw.transform * local_pt lands back at world (20, 5).
  let draw = static_draw(f, 5).unwrap()
  let start = draw.paths[0].segments[0]
  let world_start = draw.transform.apply(pt(start[0], start[1]))
  rig_near_pair(world_start.x, world_start.y, 20.0, 5.0, 1.0e-6)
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
    rig_board(100, 100),
    rig_obj(40, [(5, Uint(0U)), (89, Float32(40))]),
    rig_obj(3, [(5, Uint(0U))]),
    rig_obj(16, [(5, Uint(2U)), (32, Flag(true))]),
    rig_obj(43, [(5, Uint(3U)), (108, Float32(100)), (109, Float32(50))]),
    rig_obj(44, [(5, Uint(4U)), (95, Uint(999U))]),
    rig_obj(44, [(5, Uint(4U)), (95, Uint(2U))]),
    rig_vertex(3U, 12, 34),
    rig_vertex(3U, 5, 6),
    rig_obj(45, [
      (5, Uint(8U)),
      (102, Uint(pack4(255U, 0U, 0U, 0U))),
      (103, Uint(pack4(88U, 255U, 0U, 0U))),
    ]),
    rig_obj(6, [
      (5, Uint(3U)),
      (24, Float32(20)),
      (25, Float32(30)),
      (84, Float32(0)),
      (85, Float32(5)),
      (86, Float32(0)),
      (87, Float32(5)),
    ]),
    rig_obj(45, [(5, Uint(10U))]),
  ])

  let (orphan_m, _) = f.world_with(1, identity(), {})
  rig_near_pair(orphan_m.x, orphan_m.y, 0.0, 0.0, 1.0e-9)

  let vs = f.skinned_vertices(3, 4, {})
  assert_eq(vs.length(), 3)
  // Unweighted straight vertex keeps original local coords (12, 34).
  rig_near_pair(vs[0].p.x, vs[0].p.y, 12.0, 34.0, 1.0e-6)
  // Out-of-range weight index safely falls back to identity => skin_world * (5,6) = (105, 56).
  rig_near_pair(vs[1].p.x, vs[1].p.y, 105.0, 56.0, 1.0e-6)
  // CubicVertex with plain Weight(45) does not fit => treated as unweighted, keeps (20, 30).
  rig_near_pair(vs[2].p.x, vs[2].p.y, 20.0, 30.0, 1.0e-6)
}

///|
test "board_from emits no warnings for bones/skin and keeps IKConstraint and Mesh warnings" {
  let supported = board_from(
    [
      rig_board(100, 100),
      rig_obj(41, [(5, Uint(0U)), (89, Float32(30))]),
      rig_obj(40, [(5, Uint(1U)), (89, Float32(20))]),
      rig_obj(3, [(5, Uint(0U))]),
      rig_obj(16, [(5, Uint(3U)), (32, Flag(true))]),
      rig_obj(43, [(5, Uint(4U))]),
      rig_obj(44, [(5, Uint(5U)), (95, Uint(1U))]),
      rig_obj(5, [(5, Uint(4U))]),
      rig_obj(45, [(5, Uint(7U))]),
      rig_obj(6, [(5, Uint(4U))]),
      rig_obj(46, [(5, Uint(9U))]),
    ],
    [],
  )
  assert_eq(supported.info.warnings, [])

  let with_unsupported = board_from(
    [
      rig_board(100, 100),
      rig_obj(41, [(5, Uint(0U)), (89, Float32(30))]),
      rig_obj(40, [(5, Uint(1U)), (89, Float32(20))]),
      rig_obj(81, [(5, Uint(2U))]),
      rig_obj(109, [(5, Uint(0U))]),
    ],
    [],
  )
  assert_true(with_unsupported.info.warnings.contains("IKConstraint"))
  assert_true(with_unsupported.info.warnings.contains("Mesh"))
  assert_false(with_unsupported.info.warnings.contains("RootBone"))
  assert_false(with_unsupported.info.warnings.contains("Bone"))
}

///|
test "1-bone IK (parentBoneCount=0) aims root and non-root bones, blends shortest arc and does not accumulate" {
  // 0: Artboard
  // 1: Group rotated by pi/2 at (10, 20)
  // 2: RootBone under Group (x90=0, y91=0, length=40, rot=0)
  // 3: Bone under RootBone (length=30, rot=3.0 rad near +pi)
  // 4: Target node at world (10, 90) => relative to bone 3 origin (10, 60) is (0, +30)
  //    In Group (rot=pi/2), world +Y is local +X, so target direction in bone 2 local space is angle 0!
  //    Shortest arc from +3.0 to 0 is -3.0; if target angle is -3.0, shortest arc from +3.0 crosses pi!
  // 5: IKConstraint on bone 3 (parentBoneCount=0, target=4, strength=1)
  let half_pi = @math.PI / 2.0
  let f = rig_frame([
    rig_board(200, 200),
    rig_obj(2, [
      (5, Uint(0U)),
      (13, Float32(10)),
      (14, Float32(20)),
      (15, Float32(half_pi)),
    ]),
    rig_obj(41, [(5, Uint(1U)), (89, Float32(40))]),
    rig_obj(40, [(5, Uint(2U)), (89, Float32(30)), (15, Float32(2.9))]),
    rig_node(0U, 10, 90),
    rig_ik(3U, 4U, 0U),
  ])

  let ov1 = f.solve_constraints()
  let (w3, _) = f.world_with(3, identity(), ov1)
  let tip3 = w3.apply(pt(30.0, 0.0))
  // Bone 3 origin is (10, 60); aiming straight at (10, 90) puts tip at (10, 90).
  rig_near_pair(tip3.x, tip3.y, 10.0, 90.0, 1.0e-6)

  // Move target to angle -2.9 in bone 2's local space so shortest arc from +2.9 crosses +pi (not 0).
  // In Group(rot=pi/2), local vector (cos(-2.9), sin(-2.9)) maps to world (-sin(-2.9), cos(-2.9)).
  let tx = 10.0 - @math.sin(-2.9) * 30.0
  let ty = 60.0 + @math.cos(-2.9) * 30.0
  f.pose[(4, 13)] = @rive.Float32(tx)
  f.pose[(4, 14)] = @rive.Float32(ty)
  f.pose[(5, 172)] = @rive.Float32(0.5)

  let ov_half_a = f.solve_constraints()
  let ov_half_b = f.solve_constraints()
  let (wa, _) = f.world_with(3, identity(), ov_half_a)
  let (wb, _) = f.world_with(3, identity(), ov_half_b)
  // Repeated solves must not accumulate rotation.
  rig_near_pair(wa.a, wa.b, wb.a, wb.b, 1.0e-12)
  // Midpoint of shortest arc between +2.9 and -2.9 is pi; local (-1, 0) rotated by Group(pi/2) is world (0, -1).
  let tip_half = wa.apply(pt(30.0, 0.0))
  rig_near_pair(tip_half.x, tip_half.y, 10.0, 30.0, 1.0e-5)

  // Strength 0 preserves original FK rotation (2.9 rad).
  f.pose[(5, 172)] = @rive.Float32(0.0)
  let ov_zero = f.solve_constraints()
  let (w_zero, _) = f.world_with(3, identity(), ov_zero)
  let (w_fk, _) = f.world_with(3, identity(), {})
  rig_near_pair(w_zero.a, w_zero.b, w_fk.a, w_fk.b, 1.0e-6)
}

///|
test "2-bone IK solves both bend directions, clamps unreachable targets, handles zero length and feeds skin" {
  // 0: Artboard
  // 1: RootBone (length=30) at (0, 0)
  // 2: Bone (length=40) under RootBone
  // 3: Target at (50, 0) -> exact 30-40-50 right triangle!
  // 4: IKConstraint on bone 2 (parentBoneCount=1, target=3)
  // 5: Shape + 6: PointsPath + 7: Skin + 8: Tendon(bone 2, bind at (30,0)) + 9: Vertex(70,0) + 10: Weight(255/1)
  let f = rig_frame([
    rig_board(200, 200),
    rig_obj(41, [(5, Uint(0U)), (89, Float32(30))]),
    rig_obj(40, [(5, Uint(1U)), (89, Float32(40))]),
    rig_node(0U, 50, 0),
    rig_ik(2U, 3U, 1U),
    rig_obj(3, [(5, Uint(0U))]),
    rig_obj(16, [(5, Uint(5U)), (32, Flag(false))]),
    rig_obj(43, [(5, Uint(6U))]),
    rig_tendon(7U, 2U, 30),
    rig_vertex(6U, 70, 0),
    rig_obj(45, [(5, Uint(9U))]),
    rig_vertex(6U, 30, 0),
    rig_obj(45, [(5, Uint(11U))]),
    rig_obj(20, [(5, Uint(5U))]),
    rig_obj(18, [(5, Uint(13U)), (37, Color(0xFF224466U))]),
  ])

  // Normal direction (invertDirection=false): elbow at (18, +24), tip at (50, 0).
  let ov = f.solve_constraints()
  let (w2, _) = f.world_with(2, identity(), ov)
  rig_near_pair(w2.x, w2.y, 18.0, 24.0, 1.0e-5)
  let tip = w2.apply(pt(40.0, 0.0))
  rig_near_pair(tip.x, tip.y, 50.0, 0.0, 1.0e-5)

  // Skin runs after IK inside display(): vertex at bone 2 bind tip (70,0) lands at IK tip (50,0).
  let display = DisplayList::new(None)
  f.static_scene().draw(display)
  let draws = display.draws
  let bones = display.bones
  assert_eq(draws.length(), 1)
  assert_eq(bones.length(), 2)
  // Bone debug overlay reflects solved IK positions: root (0,0)->(18,24), child (18,24)->(50,0).
  rig_near_pair(bones[0].x, bones[0].y, 0.0, 0.0, 1.0e-5)
  rig_near_pair(bones[0].tip_x, bones[0].tip_y, 18.0, 24.0, 1.0e-5)
  rig_near_pair(bones[1].x, bones[1].y, 18.0, 24.0, 1.0e-5)
  rig_near_pair(bones[1].tip_x, bones[1].tip_y, 50.0, 0.0, 1.0e-5)
  let seg0 = draws[0].paths[0].segments[0]
  assert_near(seg0[0], 50.0, 1.0e-5)
  assert_near(seg0[1], 0.0, 1.0e-5)

  // Invert direction (174=true): elbow flips to (18, -24), tip still hits (50, 0).
  f.pose[(4, 174)] = @rive.Flag(true)
  let ov_inv = f.solve_constraints()
  let (w2_inv, _) = f.world_with(2, identity(), ov_inv)
  rig_near_pair(w2_inv.x, w2_inv.y, 18.0, -24.0, 1.0e-5)
  let tip_inv = w2_inv.apply(pt(40.0, 0.0))
  rig_near_pair(tip_inv.x, tip_inv.y, 50.0, 0.0, 1.0e-5)

  // Target too far (120, 0) > 30 + 40: bones straighten to reach (70, 0).
  f.pose[(3, 13)] = @rive.Float32(120)
  let ov_far = f.solve_constraints()
  let (w2_far, _) = f.world_with(2, identity(), ov_far)
  let tip_far = w2_far.apply(pt(40.0, 0.0))
  rig_near_pair(w2_far.x, w2_far.y, 30.0, 0.0, 1.0e-5)
  rig_near_pair(tip_far.x, tip_far.y, 70.0, 0.0, 1.0e-5)

  // Target too close (2, 0) < |40 - 30|: folds back without NaN.
  f.pose[(3, 13)] = @rive.Float32(2)
  let ov_near = f.solve_constraints()
  let (w2_near, _) = f.world_with(2, identity(), ov_near)
  let tip_near = w2_near.apply(pt(40.0, 0.0))
  assert_true(tip_near.x.is_finite() && tip_near.y.is_finite())
  // With a=40 > b=30, folded reach is at x = 40 - 30 = +10 (first bone points -X, second points +X).
  rig_near_pair(tip_near.x, tip_near.y, 10.0, 0.0, 1.0e-5)

  // Zero-length bones and zero-distance target stay finite without NaN.
  f.pose[(1, 89)] = @rive.Float32(0)
  f.pose[(2, 89)] = @rive.Float32(0)
  f.pose[(3, 13)] = @rive.Float32(0)
  let ov_zero = f.solve_constraints()
  let (w2_zero, _) = f.world_with(2, identity(), ov_zero)
  assert_true(
    w2_zero.a.is_finite() &&
    w2_zero.b.is_finite() &&
    w2_zero.c.is_finite() &&
    w2_zero.d.is_finite() &&
    w2_zero.x.is_finite() &&
    w2_zero.y.is_finite(),
  )
}

///|
test "chained independent IKs resolve in dependency order regardless of object order" {
  // Chain B (index 2, declared FIRST) aims at target 5 which sits under Chain A's bone 4!
  // 0: Artboard
  // 1: RootBone B (x=0, y=50, length=20)
  // 2: IK B on bone 1 targeting node 5 (declared before Chain A!)
  // 3: RootBone A (x=0, y=0, length=50)
  // 4: IK A on bone 3 targeting node 6 at (0, 50) -> rotates bone 3 down to +pi/2
  // 5: Node under bone 3 at local (50, 0) -> after IK A lands at world (0, 50), offset (0, 0) from bone 1;
  //    put node 5 at local (50, -30) -> after IK A (rot +pi/2), world is (30, 50) -> bone B aims +X!
  // 6: Target A at (0, 50)
  let f = rig_frame([
    rig_board(200, 200),
    rig_obj(41, [
      (5, Uint(0U)),
      (90, Float32(0)),
      (91, Float32(50)),
      (89, Float32(20)),
      (15, Float32(1.0)),
    ]),
    rig_ik(1U, 5U, 0U),
    rig_obj(41, [(5, Uint(0U)), (89, Float32(50))]),
    rig_ik(3U, 6U, 0U),
    rig_node(3U, 50, -30),
    rig_node(0U, 0, 50),
  ])

  let ov = f.solve_constraints()
  let (w_b, _) = f.world_with(1, identity(), ov)
  let tip_b = w_b.apply(pt(20.0, 0.0))
  // Node 5 lands at (30, 50); RootBone B at (0, 50) points straight along +X => tip at (20, 50).
  rig_near_pair(tip_b.x, tip_b.y, 20.0, 50.0, 1.0e-5)
}

///|
test "long-chain IK, stacked constraints, cycles, unsupported constraints and deep cascade limits" {
  // 1) Valid 2-bone IK -> zero warnings.
  let valid = board_from(
    [
      rig_board(100, 100),
      rig_obj(41, [(5, Uint(0U)), (89, Float32(30))]),
      rig_obj(40, [(5, Uint(1U)), (89, Float32(20))]),
      rig_obj(2, [(5, Uint(0U)), (13, Float32(40))]),
      rig_ik(2U, 3U, 1U),
    ],
    [],
  )
  assert_eq(valid.info.warnings, [])
  assert_eq(valid.frame.constraints.length(), 1)

  // 2) 3-bone chain (parentBoneCount=2 with 3 bones) -> now supported and reaches target.
  let long_chain = board_from(
    [
      rig_board(100, 100),
      rig_obj(41, [(5, Uint(0U)), (89, Float32(20))]),
      rig_obj(40, [(5, Uint(1U)), (89, Float32(20))]),
      rig_obj(40, [(5, Uint(2U)), (89, Float32(20))]),
      rig_node(0U, 30, 25),
      rig_ik(3U, 4U, 2U),
    ],
    [],
  )
  assert_eq(long_chain.info.warnings, [])
  assert_eq(long_chain.frame.constraints.length(), 1)
  let ov_long = long_chain.frame.solve_constraints()
  let (w_tip3, _) = long_chain.frame.world_with(3, identity(), ov_long)
  let tip3 = w_tip3.apply(pt(20.0, 0.0))
  rig_near_pair(tip3.x, tip3.y, 30.0, 25.0, 1.0e-4)

  // 3) Stacked IKs sharing a bone -> both run in order; zero-strength second IK preserves first.
  let stacked = board_from(
    [
      rig_board(100, 100),
      rig_obj(41, [(5, Uint(0U)), (89, Float32(20))]),
      rig_obj(40, [(5, Uint(1U)), (89, Float32(20))]),
      rig_node(0U, 25, 15),
      rig_node(0U, 0, 40),
      rig_ik(2U, 3U, 1U, strength=1.0),
      rig_ik(2U, 4U, 1U, strength=0.0),
    ],
    [],
  )
  assert_eq(stacked.info.warnings, [])
  let ov_stacked = stacked.frame.solve_constraints()
  let (w_stacked, _) = stacked.frame.world_with(2, identity(), ov_stacked)
  let tip_stacked = w_stacked.apply(pt(20.0, 0.0))
  rig_near_pair(tip_stacked.x, tip_stacked.y, 25.0, 15.0, 1.0e-4)

  // 4) Cyclic target (target parented under constrained bone) -> warns and skipped without recursion.
  let cyclic = board_from(
    [
      rig_board(100, 100),
      rig_obj(41, [(5, Uint(0U)), (89, Float32(30))]),
      rig_obj(2, [(5, Uint(1U)), (13, Float32(10))]),
      rig_ik(1U, 2U, 0U),
    ],
    [],
  )
  assert_true(cyclic.info.warnings.contains("IKConstraint"))
  assert_eq(cyclic.frame.constraints.length(), 0)

  // 5) IK stacked with RotationConstraint (89) -> zero warnings, rotation applied after IK.
  //    Unsupported FollowPathConstraint (165) still warns honestly.
  let mixed = board_from(
    [
      rig_board(100, 100),
      rig_obj(41, [(5, Uint(0U)), (89, Float32(30))]),
      rig_obj(2, [(5, Uint(0U)), (13, Float32(40))]),
      rig_ik(1U, 2U, 0U),
      rig_obj(89, [(5, Uint(1U)), (190, Flag(true)), (183, Float32(0.5))]),
    ],
    [],
  )
  assert_eq(mixed.info.warnings, [])
  let ov_mixed = mixed.frame.solve_constraints()
  let (w_mixed, _) = mixed.frame.world_with(1, identity(), ov_mixed)
  assert_near(w_mixed.decompose().rotation, 0.5, 1.0e-5)

  // Both constraints lack a path target. The list constraint also has a non-list parent.
  let with_follow = board_from(
    [
      rig_board(100, 100),
      rig_obj(2, [(5, Uint(0U))]),
      rig_obj(165, [(5, Uint(1U))]),
      rig_obj(625, [(5, Uint(1U))]),
    ],
    [],
  )
  assert_true(with_follow.info.warnings.contains("FollowPathConstraint"))
  assert_true(with_follow.info.warnings.contains("ListFollowPathConstraint"))

  // 6) Mutual inter-IK cycle (IK A targets under B, IK B targets under A) -> warns and skips both.
  let mutual = board_from(
    [
      rig_board(100, 100),
      rig_obj(41, [(5, Uint(0U)), (89, Float32(20))]),
      rig_obj(41, [(5, Uint(0U)), (89, Float32(20))]),
      rig_obj(2, [(5, Uint(2U)), (13, Float32(10))]),
      rig_obj(2, [(5, Uint(1U)), (13, Float32(10))]),
      rig_ik(1U, 3U, 0U),
      rig_ik(2U, 4U, 0U),
    ],
    [],
  )
  assert_true(mutual.info.warnings.contains("IKConstraint"))
  assert_eq(mutual.frame.constraints.length(), 0)

  // 7) Deep cross-skeleton target cascade (> MAX_IK_CASCADE_DEPTH) stays iterative, warns and caps safely.
  let deep_objs : Array[@rive.RivObject] = [
    rig_board(100, 100),
    rig_obj(2, [(5, Uint(0U)), (13, Float32(50))]),
  ]
  let mut prev_target : UInt32 = 1U
  for i in 0..<70 {
    let bone_id = deep_objs.length().reinterpret_as_uint()
    deep_objs.push(
      rig_obj(41, [
        (5, Uint(0U)),
        (90, Float32(i.to_double())),
        (89, Float32(10)),
      ]),
    )
    deep_objs.push(rig_ik(bone_id, prev_target, 0U))
    let next_target = deep_objs.length().reinterpret_as_uint()
    deep_objs.push(rig_obj(2, [(5, Uint(bone_id)), (13, Float32(10))]))
    prev_target = next_target
  }
  let deep = board_from(deep_objs, [])
  assert_true(deep.info.warnings.contains("IKConstraint"))
  assert_eq(deep.frame.constraints.length(), MAX_IK_CASCADE_DEPTH)
  let deep_ov = deep.frame.solve_constraints()
  assert_eq(deep_ov.length(), MAX_IK_CASCADE_DEPTH)
}

///|
test "display_artboard collects bone endpoints with artboard origin, hidden opacity and empty skip" {
  // Plain artboard with no bones keeps bone_ids empty and outputs zero bone lines.
  let plain = board_from(
    [rig_board(100, 100), rig_obj(3, [(5, Uint(0U))]), rig_rect(1U, 20, 20)],
    [],
  )
  assert_true(plain.frame.bone_ids.is_empty())
  let plain_display = DisplayList::new(None)
  plain.frame.static_scene().draw(plain_display)
  let plain_bones = plain_display.bones
  assert_eq(plain_bones.length(), 0)

  // Artboard with origin (0.5, 0.25) on 200x100 => offset (100, 25), visible root + hidden child.
  let with_origin = board_from(
    [
      rig_obj(1, [
        (7, Float32(200)),
        (8, Float32(100)),
        (11, Float32(0.5)),
        (12, Float32(0.25)),
      ]),
      rig_obj(41, [
        (5, Uint(0U)),
        (90, Float32(10)),
        (91, Float32(-5)),
        (89, Float32(40)),
      ]),
      rig_obj(40, [(5, Uint(1U)), (89, Float32(20)), (18, Float32(0.0))]),
    ],
    [],
  )
  let display = DisplayList::new(None)
  with_origin.frame.static_scene().draw(display)
  let bones = display.bones
  // Only the visible root bone is emitted; zero-opacity child bone is omitted.
  assert_eq(bones.length(), 1)
  rig_near_pair(bones[0].x, bones[0].y, 110.0, 20.0, 1.0e-6)
  rig_near_pair(bones[0].tip_x, bones[0].tip_y, 150.0, 20.0, 1.0e-6)
}

///|
#callsite(autofill(loc))
fn rig_near_pair(
  a : Double,
  b : Double,
  expected_a : Double,
  expected_b : Double,
  tol : Double,
  loc~ : SourceLoc,
) -> Unit raise {
  assert_near(a, expected_a, tol, loc~)
  assert_near(b, expected_b, tol, loc~)
}

///|
fn rig_vm_model(
  name : String,
  props : Array[(Int32, String)],
  instance~ : String = "Default",
  vm~ : UInt32 = 0U,
) -> Array[@rive.RivObject] {
  let out : Array[@rive.RivObject] = [rig_obj(435, [(557, Text(name))])]
  for (kind, prop) in props {
    out.push(rig_obj(kind, [(557, Text(prop))]))
  }
  out.push(rig_obj(437, [(4, Text(instance)), (566, Uint(vm))]))
  out
}

///|
fn rig_clip(name : String, duration~ : Int32 = 60) -> @rive.Clip {
  {
    artboard: 0,
    name,
    fps: 60,
    duration,
    loop_mode: 0,
    speed: 1.0,
    start_frame: 0,
    end_frame: duration,
    quantize: false,
    tracks: [],
  }
}

///|
fn static_setup(
  frame : Frame,
  media~ : Media = Default::default(),
  placement~ : Matrix = identity(),
  root~ : Bool = true,
  collapsed~ : Array[Bool] = [],
) -> ArtboardSetup {
  {
    scene: { ..frame.static_scene(media~), is_root: root, },
    frame,
    layout: Default::default(),
    overrides: {},
    collapsed,
    w: 0,
    h: 0,
    bg_transform: placement,
    content_transform: placement,
  }
}

///|
fn static_draw(
  frame : Frame,
  id : Int32,
  alpha~ : Double = 1,
  placement~ : Matrix = identity(),
  media~ : Media = Default::default(),
  root~ : Bool = true,
  collapsed~ : Array[Bool] = [],
) -> Draw? {
  let target = DisplayList::new(None)
  static_setup(frame, media~, placement~, root~, collapsed~).draw_element(
    id,
    alpha,
    [],
    target,
  )
  target.draws.get(0)
}
