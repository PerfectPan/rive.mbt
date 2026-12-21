///|
/// The skewed card of nested_mesh_pointers.riv: a square whose right edge is
/// pushed 100 out, so Inner's (x, y) draws at (x + y, y). `origin` and
/// `transform` are those of its host.
fn skew_mesh(origin : (Double, Double), transform : Matrix) -> NestedMesh {
  {
    mesh: {
      positions: [[0.0, 0.0], [100.0, 0.0], [200.0, 100.0], [100.0, 100.0]],
      uvs: [[0.0, 0.0], [1.0, 0.0], [1.0, 1.0], [0.0, 1.0]],
      triangles: [0, 1, 2, 0, 2, 3],
      skinned: false,
    },
    size: (100.0, 100.0),
    origin,
    transform,
  }
}

///|
/// Where the artboard point `at` is drawn: the triangle holding its UV, by
/// the triangle's own map.
fn drawn_at(mesh : NestedMesh, at : Point) -> Point {
  let uv = pt(
    at.x / mesh.size.0 + mesh.origin.0,
    at.y / mesh.size.1 + mesh.origin.1,
  )
  let t = mesh.mesh.triangles
  let first = mesh_triangle(uv, mesh.mesh.uvs, t).unwrap().0
  let by_uv = mesh_basis(mesh.mesh.positions, t, first).concat(
    invert_matrix(mesh_basis(mesh.mesh.uvs, t, first)).unwrap(),
  )
  mesh.transform.apply(by_uv.apply(uv))
}

///|
fn near_point(actual : Point, x : Double, y : Double) -> Unit raise {
  rig_near(actual.x, x, 1.0e-9)
  rig_near(actual.y, y, 1.0e-9)
}

///|
test "a mesh triangle is found by containment, whichever way it winds, and extended from the nearest" {
  let square : Array[Array[Double]] = [
    [0.0, 0.0],
    [10.0, 0.0],
    [10.0, 10.0],
    [0.0, 10.0],
  ]
  // A square split along its diagonal: the point, the first index of the
  // triangle that answers, and whether it holds the point.
  let contained : Array[(Double, Double, Int32, Bool)] = [
    (1.0, 1.0, 0, true),
    // Only the upper triangle holds this one.
    (9.0, 1.0, 3, true),
    // On the seam the upper, topmost triangle wins.
    (5.0, 5.0, 3, true),
    // Past each edge the nearest triangle answers, marked outside.
    (15.0, 5.0, 3, false),
    (-5.0, 5.0, 0, false),
    (5.0, 15.0, 3, false),
    (-20.0, -20.0, 0, false),
  ]
  let windings : Array[Array[Int32]] = [[0, 1, 3, 1, 2, 3], [0, 3, 1, 1, 3, 2]]
  for winding in windings {
    for (x, y, first, inside) in contained {
      assert_eq(mesh_triangle(pt(x, y), square, winding), Some((first, inside)))
    }
  }
  // A collapsed triangle covers nothing, a partial one at the end is none,
  // and the rest of the mesh still answers.
  let sliver : Array[Array[Double]] = [
    [0.0, 0.0],
    [10.0, 0.0],
    [20.0, 0.0],
    [0.0, 10.0],
  ]
  let degenerate : Array[(Double, Double, Array[Int32], (Int32, Bool)?)] = [
    (10.0, 4.0, [0, 1, 2, 1, 2, 3], Some((3, true))),
    (1.0, 1.0, [0, 1, 2, 1, 2, 3], Some((3, false))),
    (10.0, 4.0, [0, 1, 2, 1, 2, 3, 0], Some((3, true))),
    (1.0, 1.0, [0, 1, 2], None),
    (1.0, 1.0, [], None),
  ]
  for (x, y, triangles, expected) in degenerate {
    assert_eq(mesh_triangle(pt(x, y), sliver, triangles), expected)
  }
  assert_eq(mesh_triangle(pt(0.0 / 0.0, 0.0), square, [0, 1, 3, 1, 2, 3]), None)
}

///|
test "a pointer lands in the artboard a mesh draws and maps back to where it is" {
  let card = skew_mesh((0.0, 0.0), { ..identity(), x: 50.0, y: 50.0, })
  // The local coordinates come from NestedArtboard::worldToLocal in the
  // pinned runtime. Compare the actual single-precision results at edges.
  let landing : Array[(Double, Double, Float, Float, Bool)] = [
    // Undeformed this would be Inner (80, 50).
    (130.0, 100.0, 30.000002, 50.0, true),
    // Undeformed this would miss Inner altogether.
    (200.0, 140.0, 60.000004, 90.0, true),
    // Past the edge, to Inner (-30, 90).
    (110.0, 140.0, -30.000002, 90.0, false),
    (150.0, 260.0, -110.0, 209.99998, false),
  ]
  for (x, y, at_x, at_y, inside) in landing {
    let (at, _, drawn) = card.pointer(pt(x, y)).unwrap()
    assert_eq(at.x, at_x.to_double())
    assert_eq(at.y, at_y.to_double())
    assert_eq(drawn, inside)
    if inside {
      let back = drawn_at(card, at)
      assert_eq(Float::from_double(back.x), Float::from_double(x))
      assert_eq(Float::from_double(back.y), Float::from_double(y))
    }
  }
  // A delta takes the linear map of the triangle under the pointer, past the
  // edge too. The skew shears a step down into a step left as well.
  for (x, y, _, _, _) in landing {
    let (_, moved, _) = card.pointer(pt(x, y), delta=pt(0.0, 10.0)).unwrap()
    near_point(moved, -10.0, 10.0)
  }

  // A bent mesh gives each triangle a map of its own.
  let bent : NestedMesh = {
    mesh: {
      positions: [[0.0, 0.0], [100.0, 0.0], [100.0, 100.0], [0.0, 200.0]],
      uvs: [[0.0, 0.0], [1.0, 0.0], [1.0, 1.0], [0.0, 1.0]],
      triangles: [0, 1, 2, 0, 2, 3],
      skinned: false,
    },
    size: (100.0, 100.0),
    origin: (0.0, 0.0),
    transform: identity(),
  }
  // (60, 20) is in the right triangle, (20, 120) in the left one.
  for (x, y, moved_y) in [(60.0, 20.0, 10.0), (20.0, 120.0, 5.0)] {
    near_point(
      bent.pointer(pt(x, y), delta=pt(0.0, 10.0)).unwrap().1,
      0.0,
      moved_y,
    )
  }
}

///|
test "mesh pointers use the artboard origin, reflections and repeated tiles" {
  // A centered artboard: its bounds start at (-50, -50), and so do its UVs.
  let centered = skew_mesh((0.5, 0.5), { ..identity(), x: 50.0, y: 50.0, })
  let centers : Array[(Double, Float)] = [(130.0, -19.999998), (100.0, -50.0)]
  for (x, at_x) in centers {
    near_point(centered.pointer(pt(x, 100.0)).unwrap().0, at_x.to_double(), 0.0)
  }

  // Mirrored about x = 175: the mesh is hit where it is drawn.
  let mirrored = skew_mesh((0.0, 0.0), {
    ..identity(),
    a: -1.0,
    x: 350.0,
    y: 50.0,
  })
  let (at, moved, inside) = mirrored
    .pointer(pt(270.0, 100.0), delta=pt(-10.0, 0.0))
    .unwrap()
  assert_true(inside)
  near_point(at, (30.000002 : Float).to_double(), 50.0)
  near_point(moved, 10.0, 0.0)
  assert_false(mirrored.pointer(pt(130.0, 100.0)).unwrap().2)

  // The center tile of a threefold-scaled strip, TiledStrip's. A delta
  // crosses the tile in proportion to what is drawn there, wherever it would
  // end: mapping its end point instead would land in the tile before.
  let edge = 250.0 / 6.0
  let strip : NestedMesh = {
    mesh: {
      positions: [[25.0, 0.0], [edge, 0.0], [edge, 100.0], [25.0, 100.0]],
      uvs: [[0.25, 0.0], [0.75, 0.0], [0.75, 1.0], [0.25, 1.0]],
      triangles: [0, 1, 3, 1, 2, 3],
      skinned: false,
    },
    size: (100.0, 100.0),
    origin: (0.0, 0.0),
    transform: { a: 3.0, b: 0.0, c: 0.0, d: 1.0, x: 50.0, y: 400.0, },
  }
  let (at, moved, inside) = strip
    .pointer(pt(137.5, 450.0), delta=pt(-40.0, 0.0))
    .unwrap()
  assert_true(inside)
  near_point(at, (37.500004 : Float).to_double(), 50.0)
  near_point(moved, -40.0, 0.0)
  // Past the tile's edge the pointer is outside, though it still maps.
  assert_false(strip.pointer(pt(260.0, 450.0)).unwrap().2)

  // A host collapsed to a line, or without a finite place, maps nothing.
  for
    transform in [
      { ..identity(), a: 0.0, x: 50.0, y: 50.0, },
      { ..identity(), x: 0.0 / 0.0, y: 50.0, },
    ] {
    assert_true(
      skew_mesh((0.0, 0.0), transform).pointer(pt(130.0, 100.0)) is None,
    )
  }
}
