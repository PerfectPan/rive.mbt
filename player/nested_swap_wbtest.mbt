///|
fn swap_host(
  property~ : Int32 = 598,
  value~ : @rive.RivObject = rig_obj(599, [
    (554, @rive.Uint(0U)),
    (846, @rive.Uint(1U)),
  ]),
) -> Array[@rive.RivObject] {
  [
    rig_obj(435, [(557, @rive.Text("Model"))]),
    rig_obj(property, [(557, @rive.Text("item"))]),
    rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(0U))]),
    value,
    wb_model_board("Main", 0U),
    wb_stateful_host("Slot"),
    wb_model_binding(b"\x00\x00", 0U, property=197U),
  ]
}

///|
test "a non-artboard binding cannot clear a slot or select another board" {
  for
    (kind, value) in [
      (431, rig_obj(442, [(554, @rive.Uint(0U)), (575, @rive.Float32(2.0))])),
      (448, rig_obj(449, [(554, @rive.Uint(0U))])),
    ] {
    let p = load(
      invalid_encode(
        [
          ..swap_host(property=kind, value~),
          wb_model_board("First", 0U),
          wb_model_board("Second", 0U),
        ],
      ),
    ).play()
    p.advance(0)
    assert_eq(p.nested.map(i => i.board.info.name), ["First"])
    assert_eq(p.component_value("Slot", 197), Some(@rive.Uint(1U)))
  }
}

///|
test "a replacement can spend the outgoing subtree's budget, a failed one spends nothing" {
  let leaf = rig_obj(92, [(5, @rive.Uint(0U)), (197, @rive.Uint(4U))])
  let p = load(
    invalid_encode(
      [
        ..swap_host(),
        wb_model_board("Small", 0U),
        wb_model_board("Full", 0U),
        leaf,
        wb_model_board("Overflow", 0U),
        leaf,
        leaf,
        wb_model_board("Leaf", 0U),
      ],
    ),
  ).play()
  // Leave room for one more child without constructing thousands of siblings.
  p.nested_budget.val = MAX_NESTED_INSTANCES_HARD - 1
  let remaining = () => MAX_NESTED_INSTANCES_HARD - p.nested_budget.val
  for
    (index, expected, free) in [
      (2, "Full", 0),
      (3, "Full", 0),
      (0, "Full", 0),
      (1, "Small", 1),
    ] {
    p.vm_set_artboard("item", index)
    p.advance(0)
    assert_eq(p.nested[0].board.info.name, expected)
    assert_eq(remaining(), free)
  }
  p.vm_set_artboard("item", -1)
  p.advance(0)
  assert_true(p.nested.is_empty())
  assert_eq(remaining(), 2)
}

///|
fn swap_button(name : String) -> Array[@rive.RivObject] {
  [
    wb_model_board(name, 0U),
    rig_obj(3, [
      (5, @rive.Uint(0U)),
      (13, @rive.Float32(50)),
      (14, @rive.Float32(35)),
    ]),
    rig_obj(7, [
      (5, @rive.Uint(1U)),
      (20, @rive.Float32(80)),
      (21, @rive.Float32(52)),
    ]),
    rig_obj(20, [(5, @rive.Uint(1U))]),
    rig_obj(18, [(5, @rive.Uint(3U)), (37, @rive.Color(0xffff0000U))]),
    rig_obj(653, [(5, @rive.Uint(1U)), (1033, @rive.Uint(7U))]),
    rig_obj(668, [
      (5, @rive.Uint(1U)),
      (982, @rive.Uint(1U)),
      (983, @rive.Text(name)),
    ]),
    rig_obj(53, [(55, @rive.Text("Button"))]),
    rig_obj(59, [(138, @rive.Text("clicked"))]),
    rig_obj(57, []),
    rig_obj(63, []),
    rig_obj(114, [(224, @rive.Uint(1U)), (225, @rive.Uint(6U))]),
    rig_obj(117, [(227, @rive.Uint(0U)), (228, @rive.Uint(1U))]),
    rig_obj(654, [(224, @rive.Uint(1U))]),
    rig_obj(669, [(965, @rive.Uint(16U))]),
    rig_obj(670, []),
    rig_obj(652, [(952, @rive.Uint(1U))]),
  ]
}

///|
test "a slot owns its press, focus and semantic keys until its source changes" {
  // Only the sibling has an explicit nested machine. A bound slot starts
  // machine zero even when the file already names that same artboard.
  let p = load(
    invalid_encode(
      [
        ..swap_host(),
        rig_obj(92, [
          (5, @rive.Uint(0U)),
          (197, @rive.Uint(3U)),
          (13, @rive.Float32(130)),
        ]),
        rig_obj(95, [(5, @rive.Uint(2U)), (198, @rive.Uint(0U))]),
        rig_obj(53, [(55, @rive.Text("Host"))]),
        rig_obj(57, []),
        rig_obj(63, []),
        ..swap_button("First"),
        ..swap_button("Second"),
        ..swap_button("Fixed"),
      ],
    ),
  ).play(machine=0)
  let before = p.semantic_nodes()
  assert_eq(before.map(n => n.label), ["First", "Fixed"])
  ignore(p.pointer_down(40, 40))
  ignore(p.pointer_up(40, 40))
  p.vm_set_artboard("item", 1)
  p.advance(0)
  assert_eq(p.nested_input("Slot", "clicked"), Some(1.0))
  assert_eq(p.semantic_nodes()[0].key, before[0].key)
  assert_true(p.focus_target(1, path="Slot"))
  ignore(p.pointer_down(40, 40))
  p.vm_set_artboard("item", 2)
  p.advance(0)
  ignore(p.pointer_up(40, 40))
  assert_eq(p.nested_input("Slot", "clicked"), Some(0.0))
  assert_false(p.has_focus())
  let after = p.semantic_nodes()
  assert_eq(after.map(n => n.label), ["Second", "Fixed"])
  assert_eq(after[1].key, before[1].key)
  assert_false(p.semantic_action(before[0].key, "tap"))
  assert_true(p.semantic_action(after[0].key, "tap"))
  assert_true(p.has_focus())
  p.vm_set_artboard("item", -1)
  p.advance(0)
  assert_eq(p.semantic_nodes().map(n => n.key), [before[1].key])
  p.reset_view_model()
  p.advance(0)
  let restored = p.semantic_nodes()
  assert_eq(restored.map(n => n.label), ["First", "Fixed"])
  assert_eq(restored[1].key, before[1].key)
  assert_not_eq(restored[0].key, before[0].key)
}

///|
test "a nested slot ignores ancestors and follows a new source on seek" {
  let bytes = invalid_encode(
    [
      rig_obj(435, [(557, @rive.Text("Host"))]),
      rig_obj(598, [(557, @rive.Text("item"))]),
      rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(0U))]),
      wb_model_board("Root", 0U),
      rig_obj(92, [
        (4, @rive.Text("Outer")),
        (5, @rive.Uint(0U)),
        (197, @rive.Uint(1U)),
      ]),
      wb_model_board("Container", 0U),
      rig_obj(92, [(4, @rive.Text("Inner")), (5, @rive.Uint(0U))]),
      wb_model_binding(b"\x00\x00", 0U, property=197U),
      ..swap_button("Leaf"),
    ],
  )
  let movie = load(bytes)
  let p = movie.play()
  assert_eq(p.nested_input("Outer/Inner", "clicked"), None)
  p.vm_set_artboard("item", 2)
  p.seek(0.5)
  assert_eq(p.nested_input("Outer/Inner", "clicked"), Some(0.0))
  let key = p.semantic_nodes()[0].key
  for index in [1, 0] {
    p.vm_set_artboard("item", index)
    p.advance(0)
    assert_eq(p.semantic_nodes()[0].key, key)
  }
  p.vm_set_artboard("item", -1)
  p.seek(0.5)
  assert_true(p.semantic_nodes().is_empty())
  assert_true(movie.info.boards[0].nested_playing)
}

///|
test "a list inside a slot releases only its rows and models when cleared" {
  fn rows(id : UInt32) -> Array[@rive.RivObject] {
    [
      rig_obj(559, [(5, @rive.Uint(0U))]),
      wb_model_binding(b"\x00\x01", 0U, property=800U, converter=0U),
      rig_obj(648, [
        (5, @rive.Uint(id)),
        (934, @rive.Uint(1U)),
        (935, @rive.Uint(1U)),
      ]),
    ]
  }
  let bytes = invalid_encode(
    [
      rig_obj(568, [(662, @rive.Text("Rows")), (816, @rive.Uint(1U))]),
      rig_obj(435, [(557, @rive.Text("Host"))]),
      rig_obj(598, [(557, @rive.Text("item"))]),
      rig_obj(431, [(557, @rive.Text("count"))]),
      rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(0U))]),
      rig_obj(442, [(554, @rive.Uint(1U)), (575, @rive.Float32(2))]),
      rig_obj(435, [(557, @rive.Text("Item"))]),
      rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(1U))]),
      wb_model_board("Main", 0U),
      rig_obj(92, [(4, @rive.Text("Slot")), (5, @rive.Uint(0U))]),
      wb_model_binding(b"\x00\x00", 0U, property=197U),
      ..rows(2U),
      wb_model_board("Row", 1U),
      wb_model_board("Holder", 0U),
      ..rows(1U),
    ],
  )
  let p = load(bytes).play()
  let live = p.vm_store.live_count
  let identity = () => {
    p.lists[0].rows.map(row => row.map(r => r.inst.focus_scope_id))
  }
  let before = identity()
  assert_true(before is [Some(_), Some(_)])
  for _ in 0..<4 {
    p.vm_set_artboard("item", 2)
    p.advance(0)
    assert_eq(p.nested.length(), 1)
    assert_true(p.nested[0].lists[0].rows is [Some(_), Some(_)])
    assert_eq(p.nested_budget.val, 5)
    p.vm_set_artboard("item", -1)
    p.advance(0)
    assert_eq(identity(), before)
    assert_eq(p.nested_budget.val, 2)
    assert_eq(p.vm_store.live_count, live)
  }
}
