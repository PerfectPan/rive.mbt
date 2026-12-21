///|
fn override_test_board(
  name : String,
  w : Double,
  h : Double,
  vm_id : Int32,
  child_w~ : Double = 26.0,
  child_h~ : Double = 18.0,
  display_none~ : Bool = false,
) -> Board raise {
  let style_props : Array[(Int32, @rive.RivValue)] = [
    (5, @rive.Uint(0U)),
    (607, @rive.Uint(1U)),
    (608, @rive.Uint(1U)),
  ]
  if display_none {
    style_props.push((596, @rive.Uint(1U)))
  }
  let objects : Array[@rive.RivObject] = [
    wb_obj(1, [
      (4, @rive.Text(name)),
      (7, @rive.Float32(w)),
      (8, @rive.Float32(h)),
      (494, @rive.Uint(1U)),
      (583, @rive.Uint(vm_id.reinterpret_as_uint())),
    ]),
    wb_obj(420, style_props),
    wb_obj(409, [
      (4, @rive.Text("Content")),
      (5, @rive.Uint(0U)),
      (7, @rive.Float32(child_w)),
      (8, @rive.Float32(child_h)),
      (494, @rive.Uint(3U)),
    ]),
    wb_obj(420, [
      (5, @rive.Uint(2U)),
      (607, @rive.Uint(1U)),
      (608, @rive.Uint(1U)),
    ]),
  ]
  board_from(objects, [])
}

///|
fn mount_test_row(
  board : Board,
  board_id : Int32,
  host_id : Int32,
  row_key : Int32,
  item_id : UInt64,
) -> ComponentListRow {
  let focus = FocusManager::new()
  let spec : NestedSpec = {
    id: host_id,
    artboard_id: board_id,
    origin_override: -1,
    data_bind_path: [],
    animations: [],
  }
  let inst = make_nested_instance(
    spec,
    board.info.name,
    board,
    [],
    Map([]),
    focus,
    row_key,
    list_row_key=row_key,
  )
  { row_key, item_id, item_inst_id: -1, board_id, inst, }
}

///|
test "row size rules track the current pose, board mapping and hidden entries" {
  let b1 = override_test_board(
    "RowA",
    96.0,
    56.0,
    0,
    child_w=26.0,
    child_h=18.0,
  )
  let b2 = override_test_board(
    "RowB",
    80.0,
    40.0,
    1,
    child_w=20.0,
    child_h=15.0,
  )
  let b3 = override_test_board("Hidden", 60.0, 30.0, 2, display_none=true)

  let objects : Array[@rive.RivObject] = [
    wb_obj(1, [(7, @rive.Float32(400.0)), (8, @rive.Float32(300.0))]),
    wb_obj(409, [
      (5, @rive.Uint(0U)),
      (7, @rive.Float32(400.0)),
      (8, @rive.Float32(300.0)),
      (494, @rive.Uint(2U)),
    ]),
    wb_obj(420, [
      (5, @rive.Uint(1U)),
      (598, @rive.Uint(0U)), // column
      (607, @rive.Uint(1U)),
      (608, @rive.Uint(1U)),
    ]),
    wb_obj(559, [(5, @rive.Uint(1U))]),
    wb_obj(447, [(586, @rive.Uint(800U)), (588, @rive.Blob(b"\x00\x00"))]),
    wb_obj(606, [
      (5, @rive.Uint(3U)),
      (859, @rive.Float32(50.0)),
      (856, @rive.Uint(2U)), // percent
      (860, @rive.Float32(44.0)),
    ]),
    wb_obj(606, [
      (5, @rive.Uint(3U)),
      (858, @rive.Uint(1U)), // exact board 1
      (859, @rive.Float32(54.0)),
      (863, @rive.Uint(2U)), // height hug with width fixed -> keeps row height 56
    ]),
  ]
  let host = board_from(objects, [])
  let host_frame = host.frame
  let (lists, lists_by_id) = build_component_list_states(host)
  let list_state = lists[0]
  assert_eq(list_state.spec.overrides.length(), 2)
  list_state.rows = [
    Some(mount_test_row(b1, 1, 3, 1, 1UL)),
    Some(mount_test_row(b2, 2, 3, 2, 2UL)),
    Some(mount_test_row(b3, 3, 3, 3, 3UL)),
  ]
  fn solve() -> LayoutSolution {
    host_frame.solve_layout(400, 300, [], Map([]), lists~, lists_by_id~)
  }

  let sol1 = solve()
  assert_eq(sol1.list_row_boxes.get((3, 0)), Some((0.0, 0.0, 54.0, 56.0)))
  assert_eq(sol1.list_row_boxes.get((3, 1)), Some((0.0, 56.0, 200.0, 44.0)))
  assert_eq(sol1.list_row_boxes.get((3, 2)), None)
  assert_true(sol1.list_row_hidden.contains((3, 2)))

  host_frame.pose[(5, 862)] = @rive.Uint(2U)
  let sol2 = solve()
  assert_eq(sol2.list_row_boxes.get((3, 0)), Some((0.0, 0.0, 26.0, 18.0)))
  assert_eq(sol2.list_row_boxes.get((3, 1)), Some((0.0, 18.0, 200.0, 44.0)))

  list_state.rows = [Some(mount_test_row(b2, 2, 3, 4, 4UL))]
  let sol3 = solve()
  assert_eq(sol3.list_row_boxes.get((3, 0)), Some((0.0, 0.0, 200.0, 44.0)))

  let oob_spec : ComponentListSpec = {
    ..list_state.spec,
    overrides: [{ id: 5, artboard_id: 99, }],
  }
  let host_board : Board = { ..host, lists: [oob_spec], }
  let boards = [host_board, b1]
  let extra : Array[Array[String]] = [[], []]
  validate_list_override_boards(boards, extra)
  assert_true(extra[0].contains("ArtboardComponentListOverride"))
  assert_eq(boards[0].lists[0].overrides.length(), 0)
}

///|
test "list paths handle negative offsets, collapsed targets and invalid data" {
  let objects : Array[@rive.RivObject] = [
    wb_obj(1, [(7, @rive.Float32(300.0)), (8, @rive.Float32(200.0))]),
    wb_obj(3, [
      (5, @rive.Uint(0U)),
      (13, @rive.Float32(10.0)),
      (14, @rive.Float32(20.0)),
    ]),
    wb_obj(16, [(5, @rive.Uint(1U)), (32, @rive.Flag(false))]),
    wb_obj(5, [
      (5, @rive.Uint(2U)),
      (24, @rive.Float32(0.0)),
      (25, @rive.Float32(0.0)),
    ]),
    wb_obj(5, [
      (5, @rive.Uint(2U)),
      (24, @rive.Float32(100.0)),
      (25, @rive.Float32(0.0)),
    ]),
    wb_obj(559, [(5, @rive.Uint(0U))]),
    wb_obj(447, [(586, @rive.Uint(800U)), (588, @rive.Blob(b"\x00\x00"))]),
    wb_obj(625, [
      (5, @rive.Uint(5U)),
      (173, @rive.Uint(1U)),
      (363, @rive.Float32(0.2)), // distance
      (888, @rive.Float32(0.8)), // distanceEnd
      (889, @rive.Float32(0.0)), // distanceOffset
    ]),
  ]
  let host = board_from(objects, [])
  let f = host.frame
  let row_b = override_test_board("Item", 20, 20, 0)
  let (lists, _) = build_component_list_states(host)
  let list_state = lists[0]
  assert_eq(list_state.spec.follow_constraints.length(), 1)
  fn solve(collapsed : Array[Bool]) -> LayoutSolution {
    let sol = empty_layout_solution()
    f.solve_list_constraints(sol, Map([]), collapsed, lists)
    sol
  }

  let sol_empty = solve([])
  assert_true(sol_empty.list_row_transforms.is_empty())

  list_state.rows = [Some(mount_test_row(row_b, 1, 5, 1, 1UL))]
  let sol_one = solve([])
  guard sol_one.list_row_transforms.get((5, 0)) is Some(m0) else {
    fail("missing single row transform")
  }
  assert_true((m0.x - 30.0).abs() < 1.0e-5)
  assert_true((m0.y - 20.0).abs() < 1.0e-5)

  list_state.rows = [
    Some(mount_test_row(row_b, 1, 5, 1, 1UL)),
    Some(mount_test_row(row_b, 1, 5, 2, 2UL)),
  ]
  f.pose[(6, 889)] = @rive.Float32(-0.5)
  let sol_wrap = solve([])
  guard sol_wrap.list_row_transforms.get((5, 0)) is Some(mw0) &&
    sol_wrap.list_row_transforms.get((5, 1)) is Some(mw1) else {
    fail("missing wrapped transforms")
  }
  assert_true((mw0.x - 80.0).abs() < 1.0e-5)
  assert_true((mw1.x - 40.0).abs() < 1.0e-5)

  let col = Array::make(f.objects.length(), false)
  col[1] = true
  let sol_col = solve(col)
  assert_true(sol_col.list_row_transforms.is_empty())

  f.pose[(4, 24)] = @rive.Float32(0.0)
  f.pose[(6, 889)] = @rive.Float32(0.0)
  let sol_deg = solve([])
  guard sol_deg.list_row_transforms.get((5, 0)) is Some(md0) else {
    fail("missing degenerate transform")
  }
  assert_true(md0.x.is_finite() && md0.y.is_finite())
  assert_true((md0.x - 10.0).abs() < 1.0e-5)
  assert_true((md0.y - 20.0).abs() < 1.0e-5)

  f.pose[(6, 889)] = @rive.Float32(0.0 / 0.0)
  let sol_nan = solve([])
  for _, m in sol_nan.list_row_transforms {
    assert_true(
      m.a.is_finite() &&
      m.b.is_finite() &&
      m.c.is_finite() &&
      m.d.is_finite() &&
      m.x.is_finite() &&
      m.y.is_finite(),
    )
  }

  for
    invalid in [
      wb_obj(625, [(5, @rive.Uint(0U)), (173, @rive.Uint(1U))]),
      wb_obj(625, [(5, @rive.Uint(5U))]),
      wb_obj(625, [(5, @rive.Uint(5U)), (173, @rive.Uint(5U))]),
      wb_obj(625, [
        (5, @rive.Uint(5U)),
        (173, @rive.Uint(1U)),
        (889, @rive.Float32(0.0 / 0.0)),
      ]),
    ] {
    objects[objects.length() - 1] = invalid
    let bad = board_from(objects, [])
    assert_true(bad.info.warnings.contains("ListFollowPathConstraint"))
    assert_true(bad.lists[0].follow_constraints.is_empty())
  }
}

///|
test "build_list_row_instance rolls back budget and next_scope on nested build failure" {
  let base = override_test_board("BadHost", 50.0, 50.0, 0)
  let bad_board : Board = {
    ..base,
    nested: [
      {
        id: 1,
        artboard_id: 99,
        origin_override: -1,
        data_bind_path: [],
        animations: [],
      },
    ],
  }
  let boards = [bad_board]
  let budget : Ref[Int32] = Ref(5)
  let next_scope : Ref[Int32] = Ref(10)
  let focus = FocusManager::new()
  for _ in 0..<5 {
    let res = build_list_row_instance(
      boards, 1, 0, -1, 1, 0, budget, focus, next_scope,
    )
    assert_true(res is None)
    assert_eq(budget.val, 5)
    assert_eq(next_scope.val, 10)
  }
}
