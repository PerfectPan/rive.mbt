///|
fn image_binding_player(flags : UInt32) -> Player raise {
  let objects : Array[@rive.RivObject] = [
    rig_obj(105, []),
    rig_obj(141, []),
    rig_obj(105, []),
    rig_obj(435, [(557, @rive.Text("ChildVM"))]),
    rig_obj(585, [(557, @rive.Text("local"))]),
    rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(0U))]),
    rig_obj(435, [(557, @rive.Text("ParentVM"))]),
    rig_obj(585, [(557, @rive.Text("img"))]),
    rig_obj(431, [(557, @rive.Text("n"))]),
    rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(1U))]),
    rig_obj(587, [(554, @rive.Uint(0U)), (824, @rive.Uint(2U))]),
    rig_obj(442, [(554, @rive.Uint(1U)), (575, @rive.Float32(5.0))]),
    // A malformed instance also assigns an image to the number property.
    rig_obj(587, [(554, @rive.Uint(1U)), (824, @rive.Uint(2U))]),
    wb_model_board("Main", 1U),
    wb_stateful_host("Holder"),
    rig_obj(437, [(5, @rive.Uint(1U)), (566, @rive.Uint(0U))]),
    rig_obj(587, [
      (5, @rive.Uint(2U)),
      (554, @rive.Uint(0U)),
      (824, @rive.Uint(0U)),
    ]),
    wb_model_binding(b"\x01\x00", flags, property=824U),
    wb_model_board("Child", 0U),
  ]
  load(invalid_encode(objects)).play()
}

///|
test "a local image override writes its slot and its explicit clear back to the parent" {
  for (flags, initial) in [(2U, 0), (10U, 2)] {
    let p = image_binding_player(flags)
    assert_eq(p.vm_get("img").unwrap().image, Some(initial))
    wb_write_child(p, 0, 0, Image(None))
    p.advance(0.0)
    assert_eq(p.vm_get("img").unwrap().image, None)
    wb_write_child(p, 0, 0, Image(Some(2)))
    p.advance(0.0)
    assert_eq(p.vm_get("img").unwrap().image, Some(2))
    p.reset_view_model()
    p.advance(0.0)
    assert_eq(p.vm_get("img").unwrap().image, Some(initial))
  }
}

///|
test "image conditions distinguish a cleared selection from the wrong type of asset" {
  let p = image_binding_player(10U)
  let number = p.vm_get("n").unwrap()
  assert_eq(number.number, 5.0)
  assert_eq(number.image, None)
  let bindable = parse_bindable_spec(rig_obj(588, [])).unwrap()
  attach_bind_to_bindable(
    bindable,
    wb_model_binding(b"\x01\x00", 0U, property=823U),
  )
  fn holds(right : VmComparatorSpec, op : Int32) -> Bool {
    let cond : VmConditionSpec = {
      op,
      operands: [PropertyViewModel(bindable), right],
    }
    eval_vm_condition(
      cond,
      p.board,
      p.scene.frame,
      p.vm_store,
      [p.vm_root],
      { consumed: Map([]), touched: [], },
      trigger_baseline=0UL,
    )
  }
  assert_true(holds(ValueAsset(2U), 0))
  assert_false(holds(ValueAsset(0U), 0))
  assert_true(holds(ValueAsset(0U), 1))
  assert_false(holds(Literal(Number(2.0)), 0))
  assert_false(holds(Literal(EnumVal(2U.reinterpret_as_int(), -1)), 0))
  p.vm_set_image("img", None)
  assert_true(holds(ValueAsset(EMPTY_ASSET_ID), 0))
  assert_false(holds(ValueAsset(1U), 0))
  assert_false(holds(ValueAsset(99U), 0))
}

///|
test "a repeated image slot edit is inert while applying a nonempty asset notifies listeners" {
  let p = image_binding_player(10U)
  let store = p.vm_store
  let cell = store.instances[p.vm_root].cells[0]
  let initial = cell.changed_seq
  p.vm_set_image("img", Some(2))
  p.advance(0.0)
  assert_eq(cell.changed_seq, initial)
  write_cell_data_val(store, p.vm_root, 0, Image(Some(2)))
  assert_true(cell.changed_seq > initial)
  p.vm_set_image("img", None)
  let cleared = cell.changed_seq
  p.vm_set_image("img", None)
  write_cell_data_val(store, p.vm_root, 0, Image(None))
  p.advance(0.0)
  assert_eq(cell.changed_seq, cleared)
}
