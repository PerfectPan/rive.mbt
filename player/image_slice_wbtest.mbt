///|
/// The media of one square image asset, with the mesh plans of `f` and the
/// warnings they produce.
fn slice_media(
  f : Frame,
  warnings : Set[String],
  size~ : Double = 100.0,
) -> Media {
  let asset : FileAsset = {
    kind: 105,
    info: {
      asset_id: 0U,
      name: "square",
      image: true,
      width: size,
      height: size,
      bytes: 0,
    },
    data: b"",
    filter: 0,
    wrap_x: 0,
    wrap_y: 0,
  }
  { assets: [asset], meshes: mesh_plans(f, [asset], warnings), }
}

///|
/// An NSlicer `slicer` under Image `host`, four axes below it and a tile mode
/// for each `(patch, style)` pair, in that object order.
fn slice_parts(
  host : Int32,
  slicer : Int32,
  modes : Array[(Int32, UInt32)],
  offsets~ : (Double, Double) = (25.0, 75.0),
) -> Array[@rive.RivObject] {
  let below = @rive.Uint(slicer.reinterpret_as_uint())
  let parts : Array[@rive.RivObject] = [
    rig_obj(493, [(5, @rive.Uint(host.reinterpret_as_uint()))]),
  ]
  let (first, second) = offsets
  for
    (kind, offset) in [(495, first), (495, second), (494, first), (494, second)] {
    parts.push(rig_obj(kind, [(5, below), (675, @rive.Float32(offset))]))
  }
  for (patch, style) in modes {
    parts.push(
      rig_obj(491, [
        (5, below),
        (672, @rive.Uint(patch.reinterpret_as_uint())),
        (673, @rive.Uint(style)),
      ]),
    )
  }
  parts
}

///|
fn slice_image(props : Array[(Int32, @rive.RivValue)]) -> @rive.RivObject {
  rig_obj(100, [(5, @rive.Uint(0U)), (206, @rive.Uint(0U)), ..props])
}

///|
/// A 100x100 Image 1 at (190, 100) scaled `(scale_x, scale_y)` under a slice.
fn slice_frame(
  scale_x : Double,
  scale_y : Double,
  modes : Array[(Int32, UInt32)],
) -> Frame {
  rig_frame(
    [
      rig_obj(1, [(7, @rive.Float32(400)), (8, @rive.Float32(400))]),
      slice_image([
        (13, @rive.Float32(190)),
        (14, @rive.Float32(100)),
        (16, @rive.Float32(scale_x)),
        (17, @rive.Float32(scale_y)),
      ]),
      ..slice_parts(1, 2, modes),
    ],
  )
}

///|
fn slice_geometry(
  f : Frame,
  media : Media,
  image : Int32,
) -> (MeshDraw, Matrix)? {
  guard media.meshes.get(image) is Some(plan) else { return None }
  f.image_mesh(image, plan, media, identity(), {})
}

///|
fn assert_slice_stops(
  pairs : Array[Array[Double]],
  axis : Int32,
  expected : Array[Double],
) -> Unit raise {
  let actual = pairs.map(point => point[axis])
  // A tiled edge may arrive at the same stop by a different sum.
  for (from, to) in [(actual, expected), (expected, actual)] {
    for stop in from {
      assert_true(
        to.any(x => (x - stop).abs() <= 1.0e-9),
        msg="missing stop \{stop}",
      )
    }
  }
}

///|
/// The 100x100 image asset of files built with `rig_obj`.
fn slice_asset() -> @rive.RivObject {
  rig_obj(105, [
    (203, @rive.Text("square")),
    (207, @rive.Float32(100)),
    (208, @rive.Float32(100)),
  ])
}

///|
/// A file with `components`, a 100x100 image asset and a machine whose pointer
/// down listener on `target` sets its bool input.
fn slice_listener_file(
  components : Array[@rive.RivObject],
  target : Int32,
  minor~ : Int32 = 5,
) -> Bytes {
  let machine : Array[@rive.RivObject] = [
    rig_obj(53, [(55, @rive.Text("SM"))]),
    rig_obj(59, [(138, @rive.Text("hit"))]),
    rig_obj(57, []),
    rig_obj(63, []),
    rig_obj(114, [
      (224, @rive.Uint(target.reinterpret_as_uint())),
      (225, @rive.Uint(2U)),
    ]),
    rig_obj(117, [(227, @rive.Uint(0U)), (228, @rive.Uint(1U))]),
    slice_asset(),
  ]
  invalid_encode(components + machine, minor~)
}

///|
test "stops keep fixed patches at their image size and give the rest to stretch" {
  // Image 1 at (100, 100) scaled (2, 3); 2: NSlicer; 3..6: axes at 25 and 75;
  // 7: the hidden center.
  let f = rig_frame(
    [
      rig_obj(1, [(7, @rive.Float32(200)), (8, @rive.Float32(200))]),
      slice_image([
        (13, @rive.Float32(100)),
        (14, @rive.Float32(100)),
        (16, @rive.Float32(2)),
        (17, @rive.Float32(3)),
      ]),
      ..slice_parts(1, 2, [(4, 2U)]),
    ],
  )
  let warnings : Set[String] = Set([])
  let media = slice_media(f, warnings)
  assert_true(warnings.is_empty())
  let (mesh, to_content) = slice_geometry(f, media, 1).unwrap()
  assert_false(mesh.skinned)
  assert_eq(mesh.triangles.length(), 8 * 6)
  let t = 25.0 / 3.0
  assert_slice_stops(mesh.positions, 0, [0.0, 12.5, 87.5, 100.0])
  assert_slice_stops(mesh.positions, 1, [0.0, t, 11 * t, 100.0])
  for axis in 0..<2 {
    assert_slice_stops(mesh.uvs, axis, [0.0, 0.25, 0.75, 1.0])
  }
  // The origin and the Image's own transform place the unscaled vertices.
  assert_eq([to_content.a, to_content.d, to_content.x, to_content.y], [
    2.0, 3.0, 0.0, -50.0,
  ])
  assert_true(point_in_mesh(to_content, pt(20.0, -20.0), mesh))
  assert_false(point_in_mesh(to_content, pt(100.0, 100.0), mesh))
  assert_false(point_in_mesh(to_content, pt(250.0, 250.0), mesh))
}

///|
test "a repeat patch tiles its texture across the stretched box" {
  let f = slice_frame(3.0, 1.0, [(4, 1U)])
  let (mesh, _) = slice_geometry(f, slice_media(f, Set([])), 1).unwrap()
  assert_eq(mesh.triangles.length(), (8 + 5) * 6)
  // Two fixed 25-pixel borders leave 250 pixels for five 50-pixel tiles.
  let t = 25.0 / 3.0
  assert_slice_stops(mesh.positions, 0, [
    0.0,
    t,
    25.0,
    5 * t,
    7 * t,
    75.0,
    11 * t,
    100.0,
  ])
  assert_slice_stops(mesh.positions, 1, [0.0, 25.0, 75.0, 100.0])
  for axis in 0..<2 {
    assert_slice_stops(mesh.uvs, axis, [0.0, 0.25, 0.75, 1.0])
  }
}

///|
test "a negative scale reflects through the matrix and leaves the stops alone" {
  let mirrored = slice_frame(-2.0, 1.0, [(4, 2U)])
  let (mesh, to_content) = slice_geometry(
    mirrored,
    slice_media(mirrored, Set([])),
    1,
  ).unwrap()
  assert_eq([to_content.a, to_content.d, to_content.x, to_content.y], [
    -2.0, 1.0, 290.0, 50.0,
  ])
  let upright = slice_frame(2.0, 1.0, [(4, 2U)])
  let (plain, _) = slice_geometry(upright, slice_media(upright, Set([])), 1).unwrap()
  assert_eq(mesh.positions, plain.positions)
  assert_eq(mesh.uvs, plain.uvs)
  assert_true(point_in_mesh(to_content, pt(285.0, 50.0), mesh))
  assert_false(point_in_mesh(to_content, pt(200.0, 100.0), mesh))
  assert_false(point_in_mesh(to_content, pt(300.0, 50.0), mesh))
}

///|
test "a slice without geometry for a pose draws nothing and takes no hits" {
  let hidden = slice_frame(1.0, 1.0, Array::makei(9, i => (i, 2U)))
  let (empty, _) = slice_geometry(hidden, slice_media(hidden, Set([])), 1).unwrap()
  assert_eq(empty.triangles, [])
  for f in [hidden, slice_frame(0.0, 1.0, []), slice_frame(1.0e-310, 1.0, [])] {
    let media = slice_media(f, Set([]))
    assert_false(f.hit_image(1, identity(), [], {}, media, pt(2.0, 2.0)))
    match f.image_draw(1, identity(), 1.0, [], true, media, {}) {
      None => ()
      Some(draw) => assert_eq(draw.image.unwrap().mesh.unwrap().triangles, [])
    }
  }
  for scale in [1.0e-300, 1.0e300] {
    let f = slice_frame(scale, scale, [])
    let (mesh, _) = slice_geometry(f, slice_media(f, Set([])), 1).unwrap()
    assert_true(mesh.positions.all(p => p.all(c => c.is_finite())))
  }
}

///|
test "axis offsets follow the pose, in pixels or normalized, and clamp into the image" {
  let f = slice_frame(1.0, 1.0, [])
  let media = slice_media(f, Set([]))
  let first_stop = fn() {
    slice_geometry(f, media, 1).unwrap().0.positions[1][0]
  }
  assert_eq(first_stop(), 25.0)
  f.pose[(3, 675)] = @rive.Float32(40.0)
  assert_eq(first_stop(), 40.0)
  f.pose[(3, 676)] = @rive.Flag(true)
  f.pose[(3, 675)] = @rive.Float32(0.6)
  assert_eq(first_stop(), 60.0)
  f.pose[(3, 675)] = @rive.Float32(150.0)
  assert_eq(first_stop(), 75.0)
  // A non-finite offset reads as the property's default.
  f.pose[(3, 675)] = @rive.Float32(0.0 / 0.0)
  assert_eq(first_stop(), 0.0)
}

///|
test "slice parts keep their warnings under a parent that cannot host them" {
  let m = load(
    invalid_encode([
      rig_obj(1, [(7, @rive.Float32(200)), (8, @rive.Float32(100))]),
      rig_obj(2, [(5, @rive.Uint(0U))]),
      rig_obj(493, [(5, @rive.Uint(1U))]),
      rig_obj(495, [(5, @rive.Uint(0U))]),
      slice_image([]),
      rig_obj(491, [
        (5, @rive.Uint(4U)),
        (672, @rive.Uint(0U)),
        (673, @rive.Uint(2U)),
      ]),
      slice_asset(),
    ]),
  )
  let warnings = m.info.boards[0].warnings.copy()
  warnings.sort()
  assert_eq(warnings, ["AxisX", "NSlicer", "NSlicerTileMode"])
  for host in [92, 451, 452] {
    let nested = load(
        invalid_encode([
          rig_obj(1, [(7, @rive.Float32(200)), (8, @rive.Float32(100))]),
          rig_obj(host, [(5, @rive.Uint(0U)), (197, @rive.Uint(1U))]),
          rig_obj(493, [(5, @rive.Uint(1U))]),
          rig_obj(494, [(5, @rive.Uint(2U))]),
          rig_obj(1, [(7, @rive.Float32(100)), (8, @rive.Float32(100))]),
        ]),
      ).info.boards[0].warnings
    assert_eq(nested.contains("NSlicer"), host != 92)
    assert_false(nested.contains("AxisY"))
  }
}

///|
test "too many axes keep the NSlicer warning and the Image keeps its rectangle" {
  let axes = fn(count : Int32, kind : Int32) {
    Array::makei(count, fn(_) { rig_obj(kind, [(5, @rive.Uint(2U))]) })
  }
  let board_with = fn(parts : Array[@rive.RivObject]) {
    rig_frame(
      [
        rig_obj(1, [(7, @rive.Float32(200)), (8, @rive.Float32(200))]),
        slice_image([]),
        rig_obj(493, [(5, @rive.Uint(1U))]),
        ..parts,
      ],
    )
  }
  for parts in [axes(65, 495), axes(45, 495) + axes(45, 494)] {
    let warnings : Set[String] = Set([])
    let media = slice_media(board_with(parts), warnings)
    assert_eq(warnings.to_array(), ["NSlicer"])
    assert_true(media.meshes.is_empty())
  }
  let warnings : Set[String] = Set([])
  let media = slice_media(board_with(axes(44, 495) + axes(44, 494)), warnings)
  assert_true(warnings.is_empty())
  assert_true(media.meshes.get(1) is Some(Slice(_)))
  // Without a size the core can read there is nothing to slice either.
  let unreadable : Set[String] = Set([])
  let plain = slice_media(board_with([]), unreadable, size=0.0)
  assert_eq(unreadable.to_array(), ["NSlicer"])
  assert_true(plain.meshes.is_empty())
}

///|
test "the slices of one artboard share one vertex budget" {
  // Scaled 64, a 128x128 image repeats its center in 127 rows of one-pixel tiles.
  let board = rig_obj(1, [(7, @rive.Float32(2000)), (8, @rive.Float32(200))])
  let big = [(16, @rive.Float32(64)), (17, @rive.Float32(64))]
  let one = rig_frame(
    [
      board,
      slice_image(big),
      ..slice_parts(1, 2, [(4, 1U)], offsets=(32.0, 96.0)),
    ],
  )
  let (mesh, _) = slice_geometry(one, slice_media(one, Set([]), size=128.0), 1).unwrap()
  assert_eq(mesh.positions.length(), 32 + 4 * 9921)
  let two = rig_frame(
    [
      board,
      slice_image(big),
      ..slice_parts(1, 2, [(4, 1U)], offsets=(32.0, 96.0)),
      slice_image([(13, @rive.Float32(300)), ..big]),
      ..slice_parts(8, 9, [(4, 1U)], offsets=(32.0, 96.0)),
    ],
  )
  let media = slice_media(two, Set([]), size=128.0)
  for image in [1, 8] {
    let (mesh, _) = slice_geometry(two, media, image).unwrap()
    assert_eq(mesh.positions.length(), 32 + 4 * 8182)
    assert_true(mesh.positions.all(p => p.all(c => c.is_finite())))
  }
}

///|
test "the last of a Mesh and an NSlicer under one Image is the one drawn" {
  let vertex_mesh = fn(mesh : Int32) -> Array[@rive.RivObject] {
    let below = @rive.Uint(mesh.reinterpret_as_uint())
    let corners = [(-40.0, -40.0), (40.0, -40.0), (40.0, 40.0)]
    [
      rig_obj(109, [(5, @rive.Uint(1U)), (223, @rive.Blob(b"\x00\x01\x02"))]),
      ..corners.map(fn(corner) {
        let (x, y) = corner
        rig_obj(108, [
          (5, below),
          (24, @rive.Float32(x)),
          (25, @rive.Float32(y)),
        ])
      }),
    ]
  }
  let plan = fn(parts : Array[@rive.RivObject]) {
    let f = rig_frame(
      [
        rig_obj(1, [(7, @rive.Float32(200)), (8, @rive.Float32(200))]),
        slice_image([]),
        ..parts,
      ],
    )
    slice_media(f, Set([])).meshes.get(1)
  }
  let slicer = rig_obj(493, [(5, @rive.Uint(1U))])
  assert_true(plan([slicer] + vertex_mesh(3)) is Some(Vertices(_)))
  assert_true(plan(vertex_mesh(2) + [slicer]) is Some(Slice(_)))
}

///|
test "a participating Image slices by its fitted scale and keeps its own origin" {
  let participating = fn(fit : Int32, origin : Double) {
    rig_frame(
      [
        rig_obj(1, [(7, @rive.Float32(200)), (8, @rive.Float32(100))]),
        rig_obj(409, [
          (5, @rive.Uint(0U)),
          (7, @rive.Float32(200)),
          (8, @rive.Float32(100)),
          (494, @rive.Uint(2U)),
        ]),
        rig_obj(420, [(5, @rive.Uint(1U))]),
        slice_image([
          (5, @rive.Uint(1U)),
          (974, @rive.Uint(fit.reinterpret_as_uint())),
          (380, @rive.Float32(origin)),
        ]),
        ..slice_parts(3, 4, [(4, 2U)]),
        rig_obj(1066, [
          (5, @rive.Uint(3U)),
          (655, @rive.Uint(1U)),
          (656, @rive.Uint(1U)),
        ]),
      ],
    )
  }
  let placed = fn(f : Frame) -> (MeshDraw, Matrix) raise {
    let media = slice_media(f, Set([]))
    let sol = f.solve_layout(200.0, 100.0, [], Map([]), media~)
    let plan = media.meshes.get(3).unwrap()
    guard f.image_mesh(
        3,
        plan,
        media,
        identity(),
        sol.transforms,
        scale?=sol.image_scales.get(3),
      )
      is Some(placed) else {
      fail("no slice mesh")
    }
    placed
  }
  // Filled into 200x100 the image is scaled (2, 1): a 25 pixel patch is 12.5.
  let (mesh, _) = placed(participating(0, 0.5))
  assert_eq(mesh.positions[1], [12.5, 0.0])
  assert_eq(mesh.positions[2], [12.5, 25.0])
  // Contain uses the image origin inside its centered 100-pixel square.
  let (_, to_content) = placed(participating(1, 0.0))
  assert_eq([to_content.a, to_content.d, to_content.x, to_content.y], [
    1.0, 1.0, 50.0, 0.0,
  ])
}

///|
test "a sliced Image is a pointer target around its holes from 7.5 on" {
  // The image spans 0..100 with a hidden center. In the second board a Node holds it.
  let direct = [
    rig_obj(1, [(7, @rive.Float32(200)), (8, @rive.Float32(100))]),
    slice_image([(13, @rive.Float32(50)), (14, @rive.Float32(50))]),
    ..slice_parts(1, 2, [(4, 2U)]),
  ]
  let grouped = [
    rig_obj(1, [(7, @rive.Float32(200)), (8, @rive.Float32(100))]),
    rig_obj(2, [(5, @rive.Uint(0U))]),
    slice_image([
      (5, @rive.Uint(1U)),
      (13, @rive.Float32(50)),
      (14, @rive.Float32(50)),
    ]),
    ..slice_parts(2, 3, [(4, 2U)]),
  ]
  for components in [direct, grouped] {
    let p = load(slice_listener_file(components, 1)).play(machine=0)
    for
      (x, expected) in [
        (5.0, true),
        (50.0, false),
        (95.0, true),
        (150.0, false),
      ] {
      assert_eq(p.pointer_down(x, 50.0), expected)
      ignore(p.pointer_up(x, 50.0))
      assert_eq(p.picture().inputs[0], if expected { 1.0 } else { 0.0 })
      p.input(0, 0.0)
    }
    let old = load(slice_listener_file(components, 1, minor=4)).play(machine=0)
    for x in [5.0, 50.0, 95.0] {
      assert_eq(old.pointer_down(x, 50.0), false)
      ignore(old.pointer_up(x, 50.0))
    }
    assert_eq(old.picture().inputs[0], 0.0)
  }
}

///|
test "semantic bounds cover the patches a sliced Image draws" {
  let nodes = load(
      invalid_encode(
        [
          rig_obj(1, [(7, @rive.Float32(200)), (8, @rive.Float32(100))]),
          slice_image([(13, @rive.Float32(50)), (14, @rive.Float32(50))]),
          ..slice_parts(1, 2, [(2, 2U), (5, 2U), (8, 2U)]),
          rig_obj(668, [
            (5, @rive.Uint(1U)),
            (982, @rive.Uint(8U)),
            (983, @rive.Text("Square")),
          ]),
          slice_asset(),
        ],
      ),
    )
    .play()
    .semantic_nodes()
  assert_eq(nodes.length(), 1)
  assert_eq([nodes[0].x, nodes[0].y, nodes[0].width, nodes[0].height], [
    0.0, 0.0, 75.0, 100.0,
  ])
}

///|
test "players sharing a file keep their own slice pose and read it without side effects" {
  let movie = load(
    invalid_encode(
      [
        rig_obj(1, [(7, @rive.Float32(200)), (8, @rive.Float32(200))]),
        slice_image([]),
        ..slice_parts(1, 2, []),
        rig_obj(31, [
          (55, @rive.Text("Move")),
          (56, @rive.Uint(60U)),
          (57, @rive.Uint(60U)),
          (59, @rive.Uint(1U)),
        ]),
        rig_obj(25, [(51, @rive.Uint(3U))]),
        rig_obj(26, [(53, @rive.Uint(675U))]),
        rig_obj(30, [
          (67, @rive.Uint(0U)),
          (68, @rive.Uint(1U)),
          (70, @rive.Float32(25)),
        ]),
        rig_obj(30, [
          (67, @rive.Uint(60U)),
          (68, @rive.Uint(1U)),
          (70, @rive.Float32(75)),
        ]),
        slice_asset(),
      ],
    ),
  )
  let first_stop = fn(p : Player) -> Double raise {
    let draw = p.picture().draws[0].image
    guard draw is Some(image) else { fail("no image draw") }
    guard image.mesh is Some(mesh) else { fail("no slice mesh") }
    mesh.positions[1][0]
  }
  let a = movie.play(clip=0)
  let b = movie.play(clip=0)
  assert_eq(first_stop(a), 25.0)
  a.advance(0.5)
  assert_eq(first_stop(a), 50.0)
  assert_eq(first_stop(a), 50.0)
  assert_eq(first_stop(b), 25.0)
  b.seek(0.25)
  assert_eq(first_stop(b), 37.5)
  assert_eq(first_stop(a), 50.0)
}
