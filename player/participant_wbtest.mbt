///|
fn part_frame(objects : Array[@rive.RivObject]) -> Frame {
  let children : Array[Array[Int32]] = Array::makei(objects.length(), fn(_) {
    []
  })
  let mut has_solo = false
  for i in 1..<objects.length() {
    if objects[i].kind == 147 {
      has_solo = true
    }
    let parent = int_field(objects[i], 5, 0)
    if parent >= 0 && parent < objects.length() {
      children[parent].push(i)
    }
  }
  {
    objects,
    children,
    pose: {},
    text_overrides: {},
    template_once: {},
    styled_runs: {},
    eases: Map([]),
    triggers: TriggerChanges::new(),
    constraints: [],
    bone_ids: [],
    has_solo,
    layout_sizes_box: false,
    fit_resizes_box: false,
  }
}

///|
test "fixed, constrained and hug shape participants solve boxes and transforms without content-sizing paths" {
  // 200x200 flex row container holding:
  // - Shape 2: 10x10 rect, fixed 60x40 participant -> slot (0,0,60,40), world (30,20) scale (6,4)
  // - Shape 5: 10x10 rect, fixed width 10 clamped by minW=50, fill height clamped by maxH=30 -> slot (60,0,50,30)
  // - Shape 8: 20x12 rect, hug/hug participant -> slot (110,0,20,12)
  let f = part_frame([
    lay_obj(1, [(7, @rive.Float32(200.0)), (8, @rive.Float32(200.0))]),
    lay_obj(409, [
      (5, @rive.Uint(0U)),
      (7, @rive.Float32(200.0)),
      (8, @rive.Float32(200.0)),
      (494, @rive.Uint(11U)),
    ]),
    lay_obj(3, [(5, @rive.Uint(1U))]),
    lay_obj(7, [
      (5, @rive.Uint(2U)),
      (20, @rive.Float32(10.0)),
      (21, @rive.Float32(10.0)),
    ]),
    lay_obj(1066, [
      (5, @rive.Uint(2U)),
      (1066, @rive.Float32(60.0)),
      (1067, @rive.Float32(40.0)),
    ]),
    lay_obj(3, [(5, @rive.Uint(1U))]),
    lay_obj(7, [
      (5, @rive.Uint(5U)),
      (20, @rive.Float32(10.0)),
      (21, @rive.Float32(10.0)),
    ]),
    lay_obj(1066, [
      (5, @rive.Uint(5U)),
      (1066, @rive.Float32(10.0)),
      (502, @rive.Float32(50.0)),
      (627, @rive.Uint(1U)),
      (656, @rive.Uint(1U)),
      (501, @rive.Float32(30.0)),
      (630, @rive.Uint(1U)),
    ]),
    lay_obj(3, [(5, @rive.Uint(1U))]),
    lay_obj(7, [
      (5, @rive.Uint(8U)),
      (20, @rive.Float32(20.0)),
      (21, @rive.Float32(12.0)),
    ]),
    lay_obj(1066, [
      (5, @rive.Uint(8U)),
      (655, @rive.Uint(2U)),
      (656, @rive.Uint(2U)),
    ]),
    lay_obj(420, [(5, @rive.Uint(1U))]),
  ])
  let sol = f.solve_layout(200.0, 200.0, [], Map([]))
  // Participant parametric paths must NEVER be overwritten via path_sizes.
  inspect(sol.path_sizes.contains(3), content="false")
  inspect(sol.path_sizes.contains(6), content="false")
  inspect(sol.path_sizes.contains(9), content="false")
  // LayoutParticipant records themselves must never enter boxes.
  inspect(sol.boxes.contains(4), content="false")
  assert_eq(sol.boxes.get(2), Some((0.0, 0.0, 60.0, 40.0)))
  assert_eq(sol.boxes.get(5), Some((60.0, 0.0, 50.0, 30.0)))
  assert_eq(sol.boxes.get(8), Some((110.0, 0.0, 20.0, 12.0)))
  guard sol.transforms.get(2) is Some(m2) else { fail("missing shape 2 world") }
  lay_near(m2.x, 30.0)
  lay_near(m2.y, 20.0)
  lay_near(m2.a, 6.0)
  lay_near(m2.d, 4.0)
  guard sol.transforms.get(5) is Some(m5) else { fail("missing shape 5 world") }
  lay_near(m5.x, 85.0)
  lay_near(m5.y, 15.0)
  lay_near(m5.a, 5.0)
  lay_near(m5.d, 3.0)
}

///|
test "grid placement 1068, transparent groups, solo, opaque bone and display:none work with participants" {
  // 200x100 2-column grid (100px each, 100px row)
  let objects : Array[@rive.RivObject] = [
    lay_obj(1, [(7, @rive.Float32(200.0)), (8, @rive.Float32(100.0))]),
    lay_obj(409, [
      (5, @rive.Uint(0U)),
      (7, @rive.Float32(200.0)),
      (8, @rive.Float32(100.0)),
      (494, @rive.Uint(2U)),
    ]),
    lay_obj(420, [(5, @rive.Uint(1U)), (1059, @rive.Uint(1U))]),
    lay_obj(1058, [
      (5, @rive.Uint(1U)),
      (1062, @rive.Uint(1U)),
      (1063, @rive.Float32(100.0)),
    ]),
    lay_obj(1058, [
      (5, @rive.Uint(1U)),
      (1062, @rive.Uint(1U)),
      (1063, @rive.Float32(100.0)),
    ]),
    lay_obj(1058, [
      (5, @rive.Uint(1U)),
      (1061, @rive.Uint(1U)),
      (1062, @rive.Uint(1U)),
      (1063, @rive.Float32(100.0)),
    ]),
    // 6: Group -> 7: Shape placed at col 2 via 1068 appearing BEFORE 1066
    lay_obj(2, [(5, @rive.Uint(1U))]),
    lay_obj(3, [(5, @rive.Uint(6U))]),
    lay_obj(1068, [
      (5, @rive.Uint(7U)),
      (1047, @rive.Uint(4U)), // col 2 (ZigZag)
      (1048, @rive.Uint(2U)), // row 1 (ZigZag)
    ]),
    lay_obj(7, [
      (5, @rive.Uint(7U)),
      (20, @rive.Float32(10.0)),
      (21, @rive.Float32(10.0)),
    ]),
    lay_obj(1066, [
      (5, @rive.Uint(7U)),
      (655, @rive.Uint(1U)),
      (1067, @rive.Float32(50.0)),
    ]),
    // 11: Solo (active=12) -> 12 active Shape (fill/fill), 15 inactive Shape (fill/fill)
    lay_obj(147, [(5, @rive.Uint(1U)), (296, @rive.Uint(12U))]),
    lay_obj(3, [(5, @rive.Uint(11U))]),
    lay_obj(7, [
      (5, @rive.Uint(12U)),
      (20, @rive.Float32(10.0)),
      (21, @rive.Float32(10.0)),
    ]),
    lay_obj(1066, [
      (5, @rive.Uint(12U)),
      (655, @rive.Uint(1U)),
      (656, @rive.Uint(1U)),
    ]),
    lay_obj(3, [(5, @rive.Uint(11U))]),
    lay_obj(7, [
      (5, @rive.Uint(15U)),
      (20, @rive.Float32(10.0)),
      (21, @rive.Float32(10.0)),
    ]),
    lay_obj(1066, [
      (5, @rive.Uint(15U)),
      (655, @rive.Uint(1U)),
      (656, @rive.Uint(1U)),
    ]),
    // 18: display:none Shape -> hidden, out of flow
    lay_obj(3, [(5, @rive.Uint(1U))]),
    lay_obj(1066, [
      (5, @rive.Uint(18U)),
      (596, @rive.Uint(1U)),
      (655, @rive.Uint(1U)),
      (656, @rive.Uint(1U)),
    ]),
    // 20: RootBone (opaque) -> 21 Shape participant stays out of layout
    lay_obj(41, [(5, @rive.Uint(1U))]),
    lay_obj(3, [(5, @rive.Uint(20U))]),
    lay_obj(1066, [
      (5, @rive.Uint(21U)),
      (655, @rive.Uint(1U)),
      (656, @rive.Uint(1U)),
    ]),
  ]
  let f = part_frame(objects)
  let warnings : Set[String] = Set([])
  validate_participant_warnings(objects, warnings)
  inspect(warnings.is_empty(), content="true")

  let collapsed = f.compute_collapsed()
  let sol = f.solve_layout(200.0, 100.0, [], Map([]), collapsed~)
  assert_eq(sol.boxes.get(7), Some((100.0, 0.0, 100.0, 50.0)))
  assert_eq(sol.boxes.get(12), Some((0.0, 0.0, 100.0, 100.0)))
  inspect(sol.boxes.contains(15), content="false")
  inspect(sol.boxes.contains(18), content="false")
  inspect(sol.hidden.contains(18), content="true")
  inspect(sol.boxes.contains(21), content="false")
}

///|
test "custom PointsPath bounds, empty PointsPath guard and deep group recursion stay bounded" {
  // 200x100 flex row with:
  // - Shape 2: custom PointsPath spanning [10, 20]..[50, 40] (40x20), fill/fill -> 100x100 (or 200x100 with empty sibling fixed 0)
  // - Shape 8: empty PointsPath (0 vertices), fixed 40x30 -> must stay finite at (160, 0)
  let f = part_frame([
    lay_obj(1, [(7, @rive.Float32(200.0)), (8, @rive.Float32(100.0))]),
    lay_obj(409, [
      (5, @rive.Uint(0U)),
      (7, @rive.Float32(200.0)),
      (8, @rive.Float32(100.0)),
      (494, @rive.Uint(11U)),
    ]),
    lay_obj(3, [(5, @rive.Uint(1U))]),
    lay_obj(16, [(5, @rive.Uint(2U)), (32, @rive.Uint(1U))]),
    lay_obj(5, [
      (5, @rive.Uint(3U)),
      (24, @rive.Float32(10.0)),
      (25, @rive.Float32(20.0)),
    ]),
    lay_obj(5, [
      (5, @rive.Uint(3U)),
      (24, @rive.Float32(50.0)),
      (25, @rive.Float32(20.0)),
    ]),
    lay_obj(5, [
      (5, @rive.Uint(3U)),
      (24, @rive.Float32(50.0)),
      (25, @rive.Float32(40.0)),
    ]),
    lay_obj(1066, [
      (5, @rive.Uint(2U)),
      (655, @rive.Uint(1U)),
      (656, @rive.Uint(1U)),
    ]),
    lay_obj(3, [(5, @rive.Uint(1U))]),
    lay_obj(16, [(5, @rive.Uint(8U)), (32, @rive.Uint(1U))]),
    lay_obj(1066, [
      (5, @rive.Uint(8U)),
      (1066, @rive.Float32(40.0)),
      (1067, @rive.Float32(30.0)),
    ]),
    lay_obj(420, [(5, @rive.Uint(1U))]),
  ])
  let sol = f.solve_layout(200.0, 100.0, [], Map([]))
  // Shape 2 fills remaining 160x100: intrinsic [10,20,40,20] -> sx=4, sy=5, bx=-40, by=-100
  assert_eq(sol.boxes.get(2), Some((0.0, 0.0, 160.0, 100.0)))
  guard sol.transforms.get(2) is Some(m2) else { fail("missing m2") }
  lay_near(m2.a, 4.0)
  lay_near(m2.d, 5.0)
  lay_near(m2.x, -40.0)
  lay_near(m2.y, -100.0)
  // Shape 8 has empty PointsPath -> finite identity scale at slot (160, 0)
  assert_eq(sol.boxes.get(8), Some((160.0, 0.0, 40.0, 30.0)))
  guard sol.transforms.get(8) is Some(m8) else { fail("missing m8") }
  lay_near(m8.a, 1.0)
  lay_near(m8.d, 1.0)
  lay_near(m8.x, 160.0)
  lay_near(m8.y, 0.0)

  // Deep transparent Node chain (> MAX_PARTICIPANT_DESCEND_DEPTH) terminates safely.
  let deep : Array[@rive.RivObject] = [
    lay_obj(1, [(7, @rive.Float32(100.0)), (8, @rive.Float32(100.0))]),
    lay_obj(409, [
      (5, @rive.Uint(0U)),
      (7, @rive.Float32(100.0)),
      (8, @rive.Float32(100.0)),
    ]),
  ]
  for d in 0..<80 {
    deep.push(lay_obj(2, [(5, @rive.Uint((d + 1).reinterpret_as_uint()))]))
  }
  let leaf_parent = deep.length() - 1
  deep.push(lay_obj(3, [(5, @rive.Uint(leaf_parent.reinterpret_as_uint()))]))
  deep.push(
    lay_obj(1066, [
      (5, @rive.Uint((deep.length() - 1).reinterpret_as_uint())),
      (655, @rive.Uint(1U)),
      (656, @rive.Uint(1U)),
    ]),
  )
  let deep_sol = part_frame(deep).solve_layout(100.0, 100.0, [], Map([]))
  inspect(deep_sol.boxes.contains(deep.length() - 2), content="false")
}

///|
test "text and image participants compose origin and fit transforms matching upstream" {
  // 200x120 flex row: 60x40 sibling + Text(origin 0.25,0.75) or Image(400x200, fit=contain)
  let png_hdr : Bytes = [
    b'\x89', b'\x50', b'\x4E', b'\x47', b'\x0D', b'\x0A', b'\x1A', b'\x0A', b'\x00',
    b'\x00', b'\x00', b'\x0D', b'\x49', b'\x48', b'\x44', b'\x52', b'\x00', b'\x00',
    b'\x01', b'\x90', // 400
     b'\x00', b'\x00', b'\x00', b'\xC8', // 200
  ]
  let img_asset : FileAsset = {
    kind: 105,
    info: {
      asset_id: 1U,
      name: "img",
      image: true,
      width: 0.0,
      height: 0.0,
      bytes: png_hdr.length(),
    },
    data: png_hdr,
    filter: 0,
    wrap_x: 0,
    wrap_y: 0,
  }
  let media : Media = { assets: [img_asset], meshes: Map([]), }
  let f = part_frame([
    lay_obj(1, [(7, @rive.Float32(200.0)), (8, @rive.Float32(120.0))]),
    lay_obj(409, [
      (5, @rive.Uint(0U)),
      (7, @rive.Float32(200.0)),
      (8, @rive.Float32(120.0)),
      (494, @rive.Uint(2U)),
    ]),
    lay_obj(420, [(5, @rive.Uint(1U))]),
    // 3: Text participant fixed 100x80 with origin (0.25, 0.75)
    lay_obj(134, [
      (5, @rive.Uint(1U)),
      (366, @rive.Float32(0.25)),
      (367, @rive.Float32(0.75)),
    ]),
    lay_obj(1066, [
      (5, @rive.Uint(3U)),
      (1066, @rive.Float32(100.0)),
      (1067, @rive.Float32(80.0)),
    ]),
    // 5: Image participant fill/fill (100x120 remaining), fit=1 (contain), 400x200 PNG -> s=0.25
    lay_obj(100, [
      (5, @rive.Uint(1U)),
      (206, @rive.Uint(0U)),
      (974, @rive.Uint(1U)),
    ]),
    lay_obj(1066, [
      (5, @rive.Uint(5U)),
      (655, @rive.Uint(1U)),
      (656, @rive.Uint(1U)),
    ]),
  ])
  let sol = f.solve_layout(200.0, 120.0, [], Map([]), media~)
  assert_eq(sol.boxes.get(3), Some((0.0, 0.0, 100.0, 80.0)))
  assert_eq(sol.text_slots.get(3), Some((100.0, 80.0, 0, 0)))
  guard sol.transforms.get(3) is Some(mt) else { fail("missing text world") }
  lay_near(mt.x, 25.0)
  lay_near(mt.y, 60.0)
  assert_eq(sol.boxes.get(5), Some((100.0, 0.0, 100.0, 120.0)))
  guard sol.transforms.get(5) is Some(mi) else { fail("missing image world") }
  // 400x200 contained in 100x120 -> scale 0.25 -> 100x50 centered vertically at y=60 -> (150, 60)
  lay_near(mi.a, 0.25)
  lay_near(mi.d, 0.25)
  lay_near(mi.x, 150.0)
  lay_near(mi.y, 60.0)
}

///|
test "invalid hosts, duplicate 1066, bad props and misplaced 1068 emit warnings" {
  // Invalid host: 1066 on 409
  let objs1 = [
    lay_obj(1, []),
    lay_obj(409, [(5, @rive.Uint(0U))]),
    lay_obj(1066, [(5, @rive.Uint(1U))]),
  ]
  let w1 : Set[String] = Set([])
  validate_participant_warnings(objs1, w1)
  inspect(w1.contains("LayoutParticipant"), content="true")

  // Duplicate 1066 on same Shape
  let objs2 = [
    lay_obj(1, []),
    lay_obj(3, [(5, @rive.Uint(0U))]),
    lay_obj(1066, [(5, @rive.Uint(1U))]),
    lay_obj(1066, [(5, @rive.Uint(1U))]),
  ]
  let w2 : Set[String] = Set([])
  validate_participant_warnings(objs2, w2)
  inspect(w2.contains("LayoutParticipant"), content="true")

  // Bad property value (scale type 9)
  let objs3 = [
    lay_obj(1, []),
    lay_obj(3, [(5, @rive.Uint(0U))]),
    lay_obj(1066, [(5, @rive.Uint(1U)), (655, @rive.Uint(9U))]),
  ]
  let w3 : Set[String] = Set([])
  validate_participant_warnings(objs3, w3)
  inspect(w3.contains("LayoutParticipant"), content="true")

  // Misplaced 1068 on plain non-participating Shape
  let objs4 = [
    lay_obj(1, []),
    lay_obj(3, [(5, @rive.Uint(0U))]),
    lay_obj(1068, [(5, @rive.Uint(1U)), (1047, @rive.Uint(2U))]),
  ]
  let w4 : Set[String] = Set([])
  validate_participant_warnings(objs4, w4)
  inspect(w4.contains("GridItemPlacement"), content="true")
}

///|
test "flex fill auto-basis, grid intrinsic fr/auto/minmax tracks, and text/image constraints" {
  // 1. Flex row 200x120: filling LayoutComponent 3 (auto flex-basis, child 50x20) +
  //    filling/y-hug Shape participant 7 (flex-basis 0pt, 260x180 rect).
  //    Remaining 150 splits 75/75 => Sibling 125x40, Participant [125, 0, 75, 120].
  let flex_f = part_frame([
    lay_obj(1, [(7, @rive.Float32(200.0)), (8, @rive.Float32(120.0))]),
    lay_obj(409, [
      (5, @rive.Uint(0U)),
      (7, @rive.Float32(200.0)),
      (8, @rive.Float32(120.0)),
      (494, @rive.Uint(2U)),
    ]),
    lay_obj(420, [(5, @rive.Uint(1U))]),
    lay_obj(409, [
      (5, @rive.Uint(1U)),
      (7, @rive.Float32(60.0)),
      (8, @rive.Float32(40.0)),
      (494, @rive.Uint(4U)),
    ]),
    lay_obj(420, [(5, @rive.Uint(3U)), (655, @rive.Uint(1U))]),
    lay_obj(409, [
      (5, @rive.Uint(3U)),
      (7, @rive.Float32(50.0)),
      (8, @rive.Float32(20.0)),
      (494, @rive.Uint(6U)),
    ]),
    lay_obj(420, [(5, @rive.Uint(5U))]),
    lay_obj(3, [(5, @rive.Uint(1U))]),
    lay_obj(7, [
      (5, @rive.Uint(7U)),
      (20, @rive.Float32(260.0)),
      (21, @rive.Float32(180.0)),
    ]),
    lay_obj(1066, [
      (5, @rive.Uint(7U)),
      (655, @rive.Uint(1U)),
      (656, @rive.Uint(2U)),
    ]),
  ])
  let flex_sol = flex_f.solve_layout(200.0, 120.0, [], Map([]))
  assert_eq(flex_sol.boxes.get(3), Some((0.0, 0.0, 125.0, 40.0)))
  assert_eq(flex_sol.boxes.get(7), Some((125.0, 0.0, 75.0, 120.0)))

  // 2. Grid 200x120: cols [60pt, 1fr], rows [40pt, 80pt] with 260x180 hug participant in col 1 -> [60, 0, 260, 40].
  let grid_col_fr = part_frame([
    lay_obj(1, [(7, @rive.Float32(200.0)), (8, @rive.Float32(120.0))]),
    lay_obj(409, [
      (5, @rive.Uint(0U)),
      (7, @rive.Float32(200.0)),
      (8, @rive.Float32(120.0)),
      (494, @rive.Uint(2U)),
    ]),
    lay_obj(420, [(5, @rive.Uint(1U)), (1059, @rive.Uint(1U))]),
    lay_obj(1058, [
      (5, @rive.Uint(1U)),
      (1062, @rive.Uint(1U)),
      (1063, @rive.Float32(60.0)),
    ]),
    lay_obj(1058, [
      (5, @rive.Uint(1U)),
      (1062, @rive.Uint(3U)),
      (1063, @rive.Float32(1.0)),
    ]),
    lay_obj(1058, [
      (5, @rive.Uint(1U)),
      (1061, @rive.Uint(1U)),
      (1062, @rive.Uint(1U)),
      (1063, @rive.Float32(40.0)),
    ]),
    lay_obj(1058, [
      (5, @rive.Uint(1U)),
      (1061, @rive.Uint(1U)),
      (1062, @rive.Uint(1U)),
      (1063, @rive.Float32(80.0)),
    ]),
    lay_obj(409, [
      (5, @rive.Uint(1U)),
      (7, @rive.Float32(60.0)),
      (8, @rive.Float32(40.0)),
      (494, @rive.Uint(8U)),
    ]),
    lay_obj(420, [(5, @rive.Uint(7U))]),
    lay_obj(3, [(5, @rive.Uint(1U))]),
    lay_obj(7, [
      (5, @rive.Uint(9U)),
      (20, @rive.Float32(260.0)),
      (21, @rive.Float32(180.0)),
    ]),
    lay_obj(1066, [
      (5, @rive.Uint(9U)),
      (655, @rive.Uint(2U)),
      (656, @rive.Uint(2U)),
    ]),
  ])
  let gsol = grid_col_fr.solve_layout(200.0, 120.0, [], Map([]))
  assert_eq(gsol.boxes.get(9), Some((60.0, 0.0, 260.0, 40.0)))

  // 3. Grid minmax(auto, 100px) clamps a hug participant's track to 100px.
  let grid_minmax = part_frame([
    lay_obj(1, [(7, @rive.Float32(200.0)), (8, @rive.Float32(120.0))]),
    lay_obj(409, [
      (5, @rive.Uint(0U)),
      (7, @rive.Float32(200.0)),
      (8, @rive.Float32(120.0)),
      (494, @rive.Uint(2U)),
    ]),
    lay_obj(420, [(5, @rive.Uint(1U)), (1059, @rive.Uint(1U))]),
    lay_obj(1058, [
      (5, @rive.Uint(1U)),
      (1062, @rive.Uint(0U)),
      (1064, @rive.Uint(2U)), // max_type=2 -> Points
      (1065, @rive.Float32(100.0)),
    ]),
    lay_obj(1058, [
      (5, @rive.Uint(1U)),
      (1061, @rive.Uint(1U)),
      (1062, @rive.Uint(1U)),
      (1063, @rive.Float32(40.0)),
    ]),
    lay_obj(3, [(5, @rive.Uint(1U))]),
    lay_obj(7, [
      (5, @rive.Uint(5U)),
      (20, @rive.Float32(260.0)),
      (21, @rive.Float32(180.0)),
    ]),
    lay_obj(1066, [
      (5, @rive.Uint(5U)),
      (655, @rive.Uint(2U)),
      (656, @rive.Uint(2U)),
    ]),
  ])
  let mmsol = grid_minmax.solve_layout(200.0, 120.0, [], Map([]))
  assert_eq(mmsol.boxes.get(5), Some((0.0, 0.0, 100.0, 40.0)))

  // 4. Text (134) accepts TranslationConstraint (87), while non-transform Fill (20) /
  //    LayoutParticipant (1066) still reject constraints with warnings.
  let c_board = board_from(
    [
      lay_obj(1, [(7, @rive.Float32(200.0)), (8, @rive.Float32(120.0))]),
      lay_obj(2, [
        (5, @rive.Uint(0U)),
        (13, @rive.Float32(140.0)),
        (14, @rive.Float32(30.0)),
      ]),
      lay_obj(134, [(5, @rive.Uint(0U))]),
      lay_obj(87, [(5, @rive.Uint(2U)), (173, @rive.Uint(1U))]),
      lay_obj(20, [(5, @rive.Uint(0U))]),
      lay_obj(87, [(5, @rive.Uint(4U)), (173, @rive.Uint(1U))]),
    ],
    [],
  )
  // Fill 4 is invalid owner -> TranslationConstraint warning; Text 2 is valid and solves to (140, 30).
  inspect(
    c_board.info.warnings.contains("TranslationConstraint"),
    content="true",
  )
  let cw = c_board.frame.solve_constraints()
  guard cw.get(2) is Some(m_text) else { fail("missing constrained text") }
  lay_near(m_text.x, 140.0)
  lay_near(m_text.y, 30.0)

  // 5. Filling NestedArtboardLayout (452) inside a filling column container does
  //    not leak its default child artboard height (235) into the parent's basis.
  let col_f = part_frame([
    lay_obj(1, [
      (7, @rive.Float32(500.0)),
      (8, @rive.Float32(500.0)),
      (494, @rive.Uint(1U)),
    ]),
    lay_obj(420, [
      (5, @rive.Uint(0U)),
      (598, @rive.Uint(0U)),
      (512, @rive.Float32(20.0)),
      (617, @rive.Uint(1U)),
      (513, @rive.Float32(20.0)),
      (618, @rive.Uint(1U)),
      (514, @rive.Float32(20.0)),
      (619, @rive.Uint(1U)),
      (515, @rive.Float32(20.0)),
      (620, @rive.Uint(1U)),
    ]),
    // 2: fill container (frac_h = 1) wrapping a fill/fill 452 with default 235x235
    lay_obj(409, [(5, @rive.Uint(0U)), (494, @rive.Uint(3U))]),
    lay_obj(420, [
      (5, @rive.Uint(2U)),
      (598, @rive.Uint(0U)),
      (655, @rive.Uint(1U)),
      (656, @rive.Uint(1U)),
    ]),
    lay_obj(452, [
      (5, @rive.Uint(2U)),
      (663, @rive.Float32(235.0)),
      (664, @rive.Float32(235.0)),
      (667, @rive.Uint(1U)),
      (668, @rive.Uint(1U)),
    ]),
    // 5: fill container (frac_h = 3)
    lay_obj(409, [
      (5, @rive.Uint(0U)),
      (707, @rive.Float32(3.0)),
      (494, @rive.Uint(6U)),
    ]),
    lay_obj(420, [
      (5, @rive.Uint(5U)),
      (598, @rive.Uint(0U)),
      (655, @rive.Uint(1U)),
      (656, @rive.Uint(1U)),
    ]),
  ])
  let col_sol = col_f.solve_layout(500.0, 500.0, [], Map([]))
  assert_eq(col_sol.boxes.get(2), Some((20.0, 20.0, 460.0, 115.0)))
  assert_eq(col_sol.boxes.get(5), Some((20.0, 135.0, 460.0, 345.0)))
}
