///|
test "custom defaults keep their wire types and never override the live pose" {
  let frame = wb_frame([
    wb_obj(1, []),
    wb_obj(127, []),
    wb_obj(129, []),
    wb_obj(130, []),
    wb_obj(592, [(4, @rive.Text("Tint")), (836, @rive.Color(0xff8040ffU))]),
    wb_obj(592, []),
    wb_obj(616, []),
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
    wb_obj(1, []),
    wb_obj(128, [(4, @rive.Text("Ping"))]),
    wb_obj(130, [(4, @rive.Text("Note")), (5, @rive.Uint(1U))]),
    wb_obj(592, [(4, @rive.Text("Tint")), (5, @rive.Uint(1U))]),
    wb_obj(616, [(4, @rive.Text("Mode")), (5, @rive.Uint(1U))]),
    wb_obj(613, [(4, @rive.Text("Pulse")), (5, @rive.Uint(1U))]),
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
    [wb_obj(1, []), wb_obj(592, []), wb_obj(616, [(873, @rive.Uint(0U))])],
    [],
  )
  let frame = wb_frame(board.frame.objects)
  let store = VmStore::new(empty_vm_catalog())
  fn holds(
    left : VmComparatorSpec,
    right : VmComparatorSpec,
    op : Int32,
  ) -> Bool {
    let cond : VmConditionSpec = {
      op,
      left,
      right,
      has_left: true,
      has_right: true,
    }
    eval_vm_condition(
      cond,
      board,
      frame,
      store,
      [],
      Map([]),
      trigger_baseline=0UL,
    ).0
  }

  let tint = PropertyComponent(1, 836)
  let mode = PropertyComponent(2, 872)
  for op in 0..<6 {
    assert_eq(holds(tint, ValueColor(0xff1d1d1dU), op), op == 0)
    assert_eq(holds(mode, ValueEnum(0xffffffffU), op), op == 0)
  }
  frame.pose[(1, 836)] = @rive.Color(0xff8040ffU)
  frame.pose[(2, 872)] = @rive.Uint(2U)
  assert_true(holds(tint, ValueColor(0xff8040ffU), 0))
  assert_false(holds(tint, ValueColor(0x008040ffU), 0))
  assert_true(holds(mode, ValueEnum(1U), 1))
  assert_false(holds(mode, ValueEnum(3U), 4))
  let same = parse_bindable_spec(wb_obj(474, [(637, @rive.Uint(2U))]))
  assert_true(holds(mode, PropertyViewModel(same), 0))
  assert_false(holds(mode, PropertyViewModel(same), 5))
  for op in 0..<6 {
    assert_false(holds(tint, ValueNumber(4286595327.0), op))
    assert_false(holds(mode, ValueNumber(2.0), op))
  }
  assert_true(holds(PropertyComponent(2, 873), ValueNumber(1.0), 4))
}
