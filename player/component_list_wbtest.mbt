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
      virtualized_scroll: false,
      has_valid_bind: false,
    },
    rows: [],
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
  fn make_obj(
    kind : Int32,
    entries : Array[(Int32, @rive.RivValue)],
  ) -> @rive.RivObject {
    let props : Map[Int32, @rive.RivValue] = Map([])
    for e in entries {
      props[e.0] = e.1
    }
    { kind, props, }
  }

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
    make_obj(1, []),
    make_obj(409, [(5, @rive.Uint(0U))]),
    make_obj(559, [(5, @rive.Uint(1U))]),
    make_obj(648, [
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
    make_obj(1, []),
    make_obj(559, [(5, @rive.Uint(0U))]),
    make_obj(648, [(5, @rive.Uint(0U))]),
  ]
  let bad_children : Array[Array[Int32]] = [[1, 2], [], []]
  let w_bad : Set[String] = Set([])
  ignore(extract_component_lists(bad_objs, bad_children, [], catalog, w_bad))
  assert_true(w_bad.contains("ArtboardComponentList"))
  assert_true(w_bad.contains("ArtboardListMapRule"))

  // 3. Virtualized scroll parent on 559 -> keeps ArtboardComponentList warning.
  let virt_objs = [
    make_obj(1, []),
    make_obj(409, [(5, @rive.Uint(0U))]),
    make_obj(559, [(5, @rive.Uint(1U))]),
    make_obj(521, [(5, @rive.Uint(1U)), (850, @rive.Flag(true))]),
  ]
  let virt_children : Array[Array[Int32]] = [[1], [2, 3], [], []]
  let w_virt : Set[String] = Set([])
  ignore(
    extract_component_lists(virt_objs, virt_children, ok_binds, catalog, w_virt),
  )
  assert_true(w_virt.contains("ArtboardComponentList"))

  // 4. Valid 606 override parses cleanly; invalid scaleType / orphan 606 warn.
  let ov_objs = [
    make_obj(1, []),
    make_obj(409, [(5, @rive.Uint(0U))]),
    make_obj(559, [(5, @rive.Uint(1U))]),
    make_obj(606, [(5, @rive.Uint(2U))]),
  ]
  let ov_children : Array[Array[Int32]] = [[1], [2], [3], []]
  let w_ov : Set[String] = Set([])
  let specs_ov = extract_component_lists(
    ov_objs, ov_children, ok_binds, catalog, w_ov,
  )
  assert_true(w_ov.is_empty())
  assert_eq(specs_ov[0].overrides.length(), 1)
  let bad_ov_objs = [
    make_obj(1, []),
    make_obj(409, [(5, @rive.Uint(0U))]),
    make_obj(559, [(5, @rive.Uint(1U))]),
    make_obj(606, [(5, @rive.Uint(2U)), (862, @rive.Uint(9U))]),
    make_obj(606, [(5, @rive.Uint(0U))]),
  ]
  let bad_ov_children : Array[Array[Int32]] = [[1, 4], [2], [3], [], []]
  let w_bad_ov : Set[String] = Set([])
  let specs_bad_ov = extract_component_lists(
    bad_ov_objs, bad_ov_children, ok_binds, catalog, w_bad_ov,
  )
  assert_true(w_bad_ov.contains("ArtboardComponentListOverride"))
  assert_eq(specs_bad_ov[0].overrides.length(), 0)
}
