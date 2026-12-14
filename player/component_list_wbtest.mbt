///|
test "number-to-list clamps huge/invalid doubles and reclaims shrunk VM instances" {
  let model : VmModelDef = {
    name: "Item",
    properties: [
      { name: "idx", kind: 564, enum_id: -1, ref_vm: -1, symbol_type: 15, },
    ],
    instances: [{ name: "Default", values: [], }],
  }
  let catalog : VmCatalog = {
    enums: [],
    converters: [],
    interpolators: [],
    models: [model],
  }
  let store = VmStore::new(catalog)
  let root_id = store.instantiate_default(0)
  let state : ComponentListState = {
    spec: {
      id: 1,
      name: "List",
      bind_source_path: [],
      bind_converter_id: -1,
      bind_flags: 0,
      map_rules: Map([]),
      overrides: [],
      follow_constraints: [],
      has_valid_bind: false,
    },
    items: [],
    item_boards: [],
    item_sizes: [],
    rows: [],
    virtualized: false,
    window_order: [],
    window_visible: Set([]),
    num_to_list_vm_id: -1,
    num_to_list_items: [],
  }

  // Negative, NaN, and Infinity produce empty lists cleanly.
  let reclaim : Ref[Bool] = Ref(false)
  assert_eq(
    eval_number_to_list_items(state, store, 0, -5.0, reclaim).length(),
    0,
  )
  assert_eq(
    eval_number_to_list_items(state, store, 0, 0.0 / 0.0, reclaim).length(),
    0,
  )
  assert_eq(
    eval_number_to_list_items(state, store, 0, 1.0 / 0.0, reclaim).length(),
    0,
  )

  // Huge positive finite Double clamps before Int32 conversion (no wraparound)
  // and stops cleanly at MAX_VM_INSTANCES.
  let huge = eval_number_to_list_items(state, store, 0, 1.0e20, reclaim)
  assert_true(huge.length() > 0 && huge.length() <= MAX_VM_INSTANCES)
  reclaim.val = false
  let cleared = eval_number_to_list_items(state, store, 0, 0.0, reclaim)
  assert_eq(cleared.length(), 0)
  assert_true(reclaim.val)
  store.reclaim_unreachable([root_id])
  assert_eq(store.live_count, 1)

  // Repeated 12 -> 0 -> 12 cycles exceed MAX_VM_INSTANCES without leaking slots.
  for _ in 0..<60 {
    reclaim.val = false
    let grown = eval_number_to_list_items(state, store, 0, 12.0, reclaim)
    assert_eq(grown.length(), 12)
    assert_eq(store.live_count, 13)
    let shrunk = eval_number_to_list_items(state, store, 0, 0.0, reclaim)
    assert_eq(shrunk.length(), 0)
    assert_true(reclaim.val)
    store.reclaim_unreachable([root_id])
    assert_eq(store.live_count, 1)
  }

  // Growing keeps front item_ids stable; shrinking and regrowing creates fresh ids.
  let three = eval_number_to_list_items(state, store, 0, 3.0, reclaim)
  let id0 = three[0].item_id
  let id1 = three[1].item_id
  let id2 = three[2].item_id
  let five = eval_number_to_list_items(state, store, 0, 5.0, reclaim)
  assert_eq(five[0].item_id, id0)
  assert_eq(five[1].item_id, id1)
  assert_eq(five[2].item_id, id2)
  ignore(eval_number_to_list_items(state, store, 0, 1.0, reclaim))
  store.reclaim_unreachable([root_id, state.num_to_list_items[0].inst_id])
  let regrown = eval_number_to_list_items(state, store, 0, 2.0, reclaim)
  assert_eq(regrown[0].item_id, id0)
  assert_true(regrown[1].item_id != id1)
}

///|
test "refuses_nested_list_row isolates same-source cycles and respects depth cap" {
  let ancestors : Array[(Int32, (Int32, Int32)?)] = [(1, Some((0, 0)))]
  // Same board + same direct VM list source -> cycle refused.
  assert_true(refuses_nested_list_row(ancestors, 1, Some((0, 0)), 1))
  // Same board + different list source (tree) -> allowed under depth cap.
  assert_false(refuses_nested_list_row(ancestors, 1, Some((2, 0)), 1))
  // Converter list (source = None) -> allowed under depth cap, stopped at cap.
  assert_false(refuses_nested_list_row(ancestors, 1, None, 1))
  assert_true(refuses_nested_list_row(ancestors, 1, None, MAX_NESTED_DEPTH))
}

///|
test "extract_component_lists preserves warnings for unsupported list setups" {
  let catalog : VmCatalog = {
    enums: [],
    converters: [
      {
        kind: 568,
        op_type: 0,
        op_value: 1.0,
        flags: 0,
        decimals: 0,
        color_format: "",
        trim_type: 1,
        pad_length: 1,
        pad_text: "",
        pad_type: 0,
        min_in: 1.0,
        max_in: 1.0,
        min_out: 1.0,
        max_out: 1.0,
        interpolation_type: 1,
        interpolator_id: -1,
        view_model_id: 0,
        group_items: [],
        source_path: [],
      },
    ],
    interpolators: [],
    models: [{ name: "Item", properties: [], instances: [], }],
  }

  // 1. Valid 559 with 648 map rule and 568 converter -> no warnings.
  let ok_objs = [
    wb_obj(1, []),
    wb_obj(409, [(5, @rive.Uint(0U))]),
    wb_obj(559, [(5, @rive.Uint(1U))]),
    wb_obj(648, [
      (5, @rive.Uint(2U)),
      (934, @rive.Uint(1U)),
      (935, @rive.Uint(0U)),
    ]),
  ]
  let ok_children : Array[Array[Int32]] = [[1], [2], [3], []]
  let ok_binds : Array[ComponentBindSpec] = [
    {
      target: 2,
      property: 800,
      flags: 0,
      converter_id: 0,
      source_path: [0, 0],
    },
  ]
  let w_ok : Set[String] = Set([])
  let specs_ok = extract_component_lists(
    ok_objs, ok_children, ok_binds, catalog, w_ok,
  )
  assert_eq(specs_ok.length(), 1)
  assert_true(w_ok.is_empty())
  assert_eq(specs_ok[0].map_rules.get(0), Some(1))

  // 2. Unbound 559 + orphan 648 -> keeps both warnings.
  let bad_objs = [
    wb_obj(1, []),
    wb_obj(559, [(5, @rive.Uint(0U))]),
    wb_obj(648, [(5, @rive.Uint(0U))]),
  ]
  let bad_children : Array[Array[Int32]] = [[1, 2], [], []]
  let w_bad : Set[String] = Set([])
  ignore(extract_component_lists(bad_objs, bad_children, [], catalog, w_bad))
  assert_true(w_bad.contains("ArtboardComponentList"))
  assert_true(w_bad.contains("ArtboardListMapRule"))

  let virt_objs = [
    wb_obj(1, []),
    wb_obj(409, [(5, @rive.Uint(0U))]),
    wb_obj(559, [(5, @rive.Uint(1U))]),
    wb_obj(521, [(5, @rive.Uint(1U)), (850, @rive.Flag(true))]),
  ]
  let virt_children : Array[Array[Int32]] = [[1], [2, 3], [], []]
  let w_virt : Set[String] = Set([])
  ignore(
    extract_component_lists(virt_objs, virt_children, ok_binds, catalog, w_virt),
  )
  assert_true(w_virt.is_empty())
  virt_objs[3] = wb_obj(521, [(5, @rive.Uint(1U)), (851, @rive.Flag(true))])
  let unsupported : Set[String] = Set([])
  ignore(
    extract_component_lists(
      virt_objs, virt_children, ok_binds, catalog, unsupported,
    ),
  )
  assert_true(unsupported.contains("ArtboardComponentList"))

  // 4. Valid 606 override parses cleanly; invalid scaleType / orphan 606 warn.
  let ov_objs = [
    wb_obj(1, []),
    wb_obj(409, [(5, @rive.Uint(0U))]),
    wb_obj(559, [(5, @rive.Uint(1U))]),
    wb_obj(606, [(5, @rive.Uint(2U))]),
  ]
  let ov_children : Array[Array[Int32]] = [[1], [2], [3], []]
  let w_ov : Set[String] = Set([])
  let specs_ov = extract_component_lists(
    ov_objs, ov_children, ok_binds, catalog, w_ov,
  )
  assert_true(w_ov.is_empty())
  assert_eq(specs_ov[0].overrides.length(), 1)
  let bad_ov_objs = [
    wb_obj(1, []),
    wb_obj(409, [(5, @rive.Uint(0U))]),
    wb_obj(559, [(5, @rive.Uint(1U))]),
    wb_obj(606, [(5, @rive.Uint(2U)), (862, @rive.Uint(9U))]),
    wb_obj(606, [(5, @rive.Uint(0U))]),
  ]
  let bad_ov_children : Array[Array[Int32]] = [[1, 4], [2], [3], [], []]
  let w_bad_ov : Set[String] = Set([])
  let specs_bad_ov = extract_component_lists(
    bad_ov_objs, bad_ov_children, ok_binds, catalog, w_bad_ov,
  )
  assert_true(w_bad_ov.contains("ArtboardComponentListOverride"))
  assert_eq(specs_bad_ov[0].overrides.length(), 0)
}

///|
test "virtualizing a list suspends its path without discarding the rule" {
  let objects : Array[@rive.RivObject] = [
    wb_obj(1, [(7, @rive.Float32(160.0)), (8, @rive.Float32(120.0))]),
    wb_obj(409, [(5, @rive.Uint(0U))]),
    wb_obj(409, [(5, @rive.Uint(1U))]),
    wb_obj(521, [(5, @rive.Uint(2U)), (850, @rive.Flag(true))]),
    wb_obj(3, [(5, @rive.Uint(0U))]),
    wb_obj(16, [(5, @rive.Uint(4U)), (32, @rive.Flag(false))]),
    wb_obj(5, [
      (5, @rive.Uint(5U)),
      (24, @rive.Float32(10.0)),
      (25, @rive.Float32(20.0)),
    ]),
    wb_obj(5, [
      (5, @rive.Uint(5U)),
      (24, @rive.Float32(100.0)),
      (25, @rive.Float32(20.0)),
    ]),
    wb_obj(559, [(5, @rive.Uint(2U))]),
    wb_obj(447, [(586, @rive.Uint(800U)), (588, @rive.Blob(b"\x00\x00"))]),
    wb_obj(625, [(5, @rive.Uint(8U)), (173, @rive.Uint(4U))]),
  ]
  let host = board_from(objects, [])
  assert_false(host.info.warnings.contains("ArtboardComponentList"))
  assert_false(host.info.warnings.contains("ListFollowPathConstraint"))
  assert_eq(host.lists.length(), 1)
  assert_eq(host.lists[0].follow_constraints.length(), 1)

  let row_board = board_from(
    [wb_obj(1, [(7, @rive.Float32(60.0)), (8, @rive.Float32(20.0))])],
    [],
  )
  let (lists, _) = build_component_list_states(host)
  let list_state = lists[0]
  list_state.rows = [Some(mount_test_row(row_board, 1, 8, 1, 1UL))]

  list_state.virtualized = true
  let sol_virt = empty_layout_solution()
  host.frame.solve_list_constraints(sol_virt, Map([]), [], lists)
  assert_true(sol_virt.list_row_transforms.is_empty())

  // Turning virtualization off applies the same 625 constraint dynamically.
  list_state.virtualized = false
  let sol_plain = empty_layout_solution()
  host.frame.solve_list_constraints(sol_plain, Map([]), [], lists)
  guard sol_plain.list_row_transforms.get((8, 0)) is Some(m) else {
    fail("expected path transform when virtualization is off")
  }
  assert_true((m.x - 10.0).abs() < 1.0e-5)
  assert_true((m.y - 20.0).abs() < 1.0e-5)

  // Invalid 625 under virtualized scroll still emits a diagnostic.
  objects[10] = wb_obj(625, [(5, @rive.Uint(8U))])
  let bad_path = board_from(objects, [])
  assert_true(bad_path.info.warnings.contains("ListFollowPathConstraint"))
  assert_true(bad_path.lists[0].follow_constraints.is_empty())

  // Non-virtualized infinite scroll retains diagnostics for both 559 and 625.
  objects[3] = wb_obj(521, [(5, @rive.Uint(2U)), (851, @rive.Flag(true))])
  objects[10] = wb_obj(625, [(5, @rive.Uint(8U)), (173, @rive.Uint(4U))])
  let inf_only = board_from(objects, [])
  assert_true(inf_only.info.warnings.contains("ArtboardComponentList"))
  assert_true(inf_only.info.warnings.contains("ListFollowPathConstraint"))
  assert_true(inf_only.lists[0].follow_constraints.is_empty())
}
