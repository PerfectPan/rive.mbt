///|
fn wrapping_cards(row : Bool, count : Int32) -> Frame {
  let (root_dir, dir, w_scale, h_scale) = if row {
    (0U, 2U, 1U, 2U)
  } else {
    (2U, 0U, 2U, 1U)
  }
  let objects = [
    lay_obj(1, [
      (7, @rive.Float32(300)),
      (8, @rive.Float32(260)),
      (494, @rive.Uint(1U)),
    ]),
    lay_obj(420, [(5, @rive.Uint(0U)), (598, @rive.Uint(root_dir))]),
    lay_obj(409, [(5, @rive.Uint(0U)), (494, @rive.Uint(3U))]),
    lay_obj(420, [
      (5, @rive.Uint(2U)),
      (598, @rive.Uint(root_dir)),
      (607, @rive.Uint(3U)),
      (608, @rive.Uint(3U)),
      (655, @rive.Uint(2U)),
      (656, @rive.Uint(2U)),
    ]),
    lay_obj(409, [(5, @rive.Uint(2U)), (494, @rive.Uint(5U))]),
    lay_obj(420, [
      (5, @rive.Uint(4U)),
      (598, @rive.Uint(dir)),
      (604, @rive.Uint(1U)),
      (632, @rive.Uint(1U)),
      (498, @rive.Float32(10)),
      (625, @rive.Uint(1U)),
      (499, @rive.Float32(8)),
      (626, @rive.Uint(1U)),
      (512, @rive.Float32(8)),
      (617, @rive.Uint(1U)),
      (513, @rive.Float32(12)),
      (618, @rive.Uint(1U)),
      (514, @rive.Float32(6)),
      (619, @rive.Uint(1U)),
      (515, @rive.Float32(4)),
      (620, @rive.Uint(1U)),
      (607, @rive.Uint(3U)),
      (608, @rive.Uint(3U)),
      (655, @rive.Uint(w_scale)),
      (656, @rive.Uint(h_scale)),
    ]),
  ]
  for _ in 0..<count {
    let id = objects.length().reinterpret_as_uint()
    objects.push(
      lay_obj(409, [
        (5, @rive.Uint(4U)),
        (7, @rive.Float32(112)),
        (8, @rive.Float32(70)),
        (494, @rive.Uint(id + 1U)),
      ]),
    )
    objects.push(
      lay_obj(420, [
        (5, @rive.Uint(id)),
        (508, @rive.Float32(3)),
        (613, @rive.Uint(1U)),
        (509, @rive.Float32(1)),
        (614, @rive.Uint(1U)),
        (510, @rive.Float32(2)),
        (615, @rive.Uint(1U)),
        (511, @rive.Float32(1)),
        (616, @rive.Uint(1U)),
      ]),
    )
  }
  lay_frame(objects)
}

///|
test "a reverse row contracts after its last wrapped card disappears" {
  let f = wrapping_cards(true, 3)
  f.pose[(5, 604)] = @rive.Uint(2U)
  let before = f.solve_layout(300, 260, [], Map([])).boxes
  for id in [2, 4] {
    assert_eq(before.get(id), Some((0.0, 0.0, 300.0, 164.0)))
  }
  assert_eq(before.get(6), Some((30.0, 86.0, 112.0, 70.0)))
  assert_eq(before.get(10), Some((93.0, 5.0, 112.0, 70.0)))
  f.pose[(11, 596)] = @rive.Uint(1U)
  let after = f.solve_layout(300, 260, [], Map([])).boxes
  assert_eq(after.get(2), Some((0.0, 0.0, 262.0, 83.0)))
  assert_eq(after.get(6), Some((11.0, 5.0, 112.0, 70.0)))
}

///|
test "column centers and reverse wrapping account for unequal margins" {
  let f = wrapping_cards(false, 5)
  for (mode, x0, x3) in [(1U, 10.0, 136.0), (2U, 140.0, 14.0)] {
    f.pose[(5, 604)] = @rive.Uint(mode)
    let boxes = f.solve_layout(300, 260, [], Map([])).boxes
    assert_eq(boxes.get(4), Some((0.0, 0.0, 262.0, 260.0)))
    assert_eq(boxes.get(6), Some((x0, 8.0, 112.0, 70.0)))
    assert_eq(boxes.get(12), Some((x3, 8.0, 112.0, 70.0)))
  }
}

///|
test "one layout pass can measure a wrapping child under more than one width" {
  let f = wrapping_cards(true, 3)
  let sol = empty_layout_solution()
  fn measure(width : Double) -> (Double, Double) {
    measure_container_hug(
      f,
      4,
      width,
      260,
      true,
      [],
      Map([]),
      [],
      empty_media(),
      sol,
      0,
    )
  }
  assert_eq(measure(500), (388.0, 83.0))
  assert_eq(measure(300), (300.0, 164.0))
  assert_eq(measure(500), (388.0, 83.0))
}
