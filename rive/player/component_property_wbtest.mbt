///|
test "custom defaults keep their wire types and never override the live pose" {
  let frame = plain_frame([
    rig_obj(1, []),
    rig_obj(127, []),
    rig_obj(129, []),
    rig_obj(130, []),
    rig_obj(592, [(4, Text("Tint")), (836, Color(0xff8040ffU))]),
    rig_obj(592, []),
    rig_obj(616, []),
  ])
  assert_eq(frame.value(1, 243), @rive.Float32(0))
  assert_eq(frame.value(2, 245), @rive.Flag(false))
  assert_eq(frame.value(3, 246), @rive.Text(""))
  assert_eq(frame.value(0, 836), @rive.Float32(0))
  assert_eq(
    find_component_prop(frame, "Tint", 836),
    Some(@rive.Color(0xff8040ffU)),
  )
  assert_eq(find_component_prop(frame, "", 836), Some(@rive.Color(0xff1d1d1dU)))
  assert_eq(find_component_prop(frame, "", 872), Some(@rive.Uint(0xffffffffU)))
  assert_eq(find_component_prop(frame, "", 37), None)
  frame.pose[(5, 836)] = @rive.Color(0U)
  assert_eq(find_component_prop(frame, "", 836), Some(@rive.Color(0U)))
}

///|
test "unsupported event fields keep their individual warnings" {
  let event = [
    rig_obj(1, []),
    rig_obj(128, [(4, Text("Ping"))]),
    rig_obj(130, [(4, Text("Note")), (5, Uint(1U))]),
    rig_obj(592, [(4, Text("Tint")), (5, Uint(1U))]),
    rig_obj(616, [(4, Text("Mode")), (5, Uint(1U))]),
    rig_obj(613, [(4, Text("Pulse")), (5, Uint(1U))]),
  ]
  let warnings = board_from(event, []).info.warnings
  assert_eq(warnings.length(), 3)
  assert_true(warnings.contains("CustomPropertyColor"))
  assert_true(warnings.contains("CustomPropertyEnum"))
  assert_true(warnings.contains("CustomPropertyTrigger"))
}

///|
test "component enum and color comparisons preserve type and alpha" {
  let board = board_from(
    [rig_obj(1, []), rig_obj(592, []), rig_obj(616, [(873, Uint(0U))])],
    [],
  )
  let frame = plain_frame(board.frame.objects)
  let store = VmStore::new(empty_vm_catalog())
  fn holds(
    left : VmComparatorSpec,
    right : VmComparatorSpec,
    op : Int32,
  ) -> Bool {
    let cond : VmConditionSpec = { op, operands: [left, right], }
    eval_vm_condition(
      cond,
      board,
      frame,
      store,
      [],
      { consumed: Map([]), touched: [], },
      trigger_baseline=0UL,
    )
  }

  let tint = PropertyComponent(1, 836)
  let mode = PropertyComponent(2, 872)
  for op in 0..<6 {
    assert_eq(holds(tint, Literal(Color(0xff1d1d1dU)), op), op == 0)
    assert_eq(
      holds(mode, Literal(EnumVal(0xffffffffU.reinterpret_as_int(), -1)), op),
      op == 0,
    )
  }
  frame.pose[(1, 836)] = @rive.Color(0xff8040ffU)
  frame.pose[(2, 872)] = @rive.Uint(2U)
  assert_true(holds(tint, Literal(Color(0xff8040ffU)), 0))
  assert_false(holds(tint, Literal(Color(0x008040ffU)), 0))
  assert_true(holds(mode, Literal(EnumVal(1U.reinterpret_as_int(), -1)), 1))
  assert_false(holds(mode, Literal(EnumVal(3U.reinterpret_as_int(), -1)), 4))
  let same = parse_bindable_spec(rig_obj(474, [(637, Uint(2U))])).unwrap()
  assert_true(holds(mode, PropertyViewModel(same), 0))
  assert_false(holds(mode, PropertyViewModel(same), 5))
  for op in 0..<6 {
    assert_false(holds(tint, Literal(Number(4286595327.0)), op))
    assert_false(holds(mode, Literal(Number(2.0)), op))
  }
  assert_true(holds(PropertyComponent(2, 873), Literal(Number(1.0)), 4))
}
