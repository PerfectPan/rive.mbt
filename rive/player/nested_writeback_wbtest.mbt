///|
fn wb_write_child(
  player : Player,
  nested_idx : Int32,
  prop_id : Int32,
  val : DataVal,
) -> Unit raise {
  guard player.nested[nested_idx].local_active_vm is Some(rt) else {
    fail("missing local_active_vm")
  }
  write_cell_data_val(player.vm_store, rt.inst_id, prop_id, val)
}

///|
fn wb_child_num(
  player : Player,
  nested_idx : Int32,
  prop_id : Int32,
) -> Double raise {
  guard player.nested[nested_idx].local_active_vm is Some(rt) else {
    fail("missing local_active_vm")
  }
  player.vm_store.instances[rt.inst_id].cells[prop_id].number
}

///|
fn wb_model_board(name : String, model : UInt32) -> @rive.RivObject {
  rig_obj(1, [
    (4, @rive.Text(name)),
    (7, @rive.Float32(100.0)),
    (8, @rive.Float32(100.0)),
    (583, @rive.Uint(model)),
  ])
}

///|
fn wb_stateful_host(name : String, board~ : UInt32 = 1U) -> @rive.RivObject {
  rig_obj(92, [
    (4, @rive.Text(name)),
    (5, @rive.Uint(0U)),
    (197, @rive.Uint(board)),
    (1014, @rive.Flag(true)),
  ])
}

///|
fn wb_model_binding(
  path : Bytes,
  flags : UInt32,
  property~ : UInt32 = 575U,
  converter? : UInt32,
) -> @rive.RivObject {
  let fields : Array[(Int32, @rive.RivValue)] = [
    (586, @rive.Uint(property)),
    (587, @rive.Uint(flags)),
    (588, @rive.Blob(path)),
  ]
  if converter is Some(id) {
    fields.push((660, @rive.Uint(id)))
  }
  rig_obj(447, fields)
}

///|
fn wb_single_flag_movie(flags : UInt32) -> Movie raise {
  let objects : Array[@rive.RivObject] = [
    rig_obj(435, [(557, @rive.Text("ChildVM"))]),
    rig_obj(431, [(557, @rive.Text("n"))]),
    rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(0U))]),
    rig_obj(435, [(557, @rive.Text("ParentVM"))]),
    rig_obj(431, [(557, @rive.Text("p"))]),
    rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(1U))]),
    rig_obj(442, [(554, @rive.Uint(0U)), (575, @rive.Float32(12.0))]),
    wb_model_board("Main", 1U),
    wb_stateful_host("ChildHost"),
    rig_obj(437, [(5, @rive.Uint(1U)), (566, @rive.Uint(0U))]),
    rig_obj(442, [(5, @rive.Uint(2U)), (554, @rive.Uint(0U))]),
    wb_model_binding(b"\x01\x00", flags),
    wb_model_board("Child", 0U),
  ]
  load(invalid_encode(objects))
}

///|
test "local writes isolate siblings, globals, unbound values and independent players" {
  let objects : Array[@rive.RivObject] = [
    rig_obj(435, [(557, @rive.Text("ChildVM"))]),
    rig_obj(431, [(557, @rive.Text("num"))]),
    rig_obj(448, [(557, @rive.Text("flag"))]),
    rig_obj(443, [(557, @rive.Text("label"))]),
    rig_obj(431, [(557, @rive.Text("oneway"))]),
    rig_obj(431, [(557, @rive.Text("unbound"))]),
    rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(0U))]),
    rig_obj(435, [(557, @rive.Text("ParentVM"))]),
    rig_obj(431, [(557, @rive.Text("pNum"))]),
    rig_obj(448, [(557, @rive.Text("pFlag"))]),
    rig_obj(443, [(557, @rive.Text("pLabel"))]),
    rig_obj(431, [(557, @rive.Text("pOneWay"))]),
    rig_obj(431, [(557, @rive.Text("pSibling"))]),
    rig_obj(431, [(557, @rive.Text("pUntouched"))]),
    rig_obj(437, [(4, @rive.Text("A")), (566, @rive.Uint(1U))]),
    rig_obj(442, [(554, @rive.Uint(0U)), (575, @rive.Float32(12.0))]),
    rig_obj(449, [(554, @rive.Uint(1U)), (593, @rive.Flag(false))]),
    rig_obj(433, [(554, @rive.Uint(2U)), (561, @rive.Text("init"))]),
    rig_obj(442, [(554, @rive.Uint(3U)), (575, @rive.Float32(7.0))]),
    rig_obj(442, [(554, @rive.Uint(4U)), (575, @rive.Float32(33.0))]),
    rig_obj(442, [(554, @rive.Uint(5U)), (575, @rive.Float32(99.0))]),
    rig_obj(435, [(557, @rive.Text("GlobalVM")), (981, @rive.Uint(2U))]),
    rig_obj(431, [(557, @rive.Text("gNum"))]),
    rig_obj(437, [(4, @rive.Text("G")), (566, @rive.Uint(2U))]),
    rig_obj(442, [(554, @rive.Uint(0U)), (575, @rive.Float32(55.0))]),
    wb_model_board("Main", 1U),
    wb_stateful_host("NestedA"),
    rig_obj(437, [(5, @rive.Uint(1U)), (566, @rive.Uint(0U))]),
    rig_obj(442, [(5, @rive.Uint(2U)), (554, @rive.Uint(0U))]),
    wb_model_binding(b"\x01\x00", 10U),
    rig_obj(449, [(5, @rive.Uint(2U)), (554, @rive.Uint(1U))]),
    wb_model_binding(b"\x01\x01", 10U, property=593U),
    rig_obj(433, [
      (5, @rive.Uint(2U)),
      (554, @rive.Uint(2U)),
      (561, @rive.Text("child-init")),
    ]),
    wb_model_binding(b"\x01\x02", 1U, property=561U),
    rig_obj(442, [(5, @rive.Uint(2U)), (554, @rive.Uint(3U))]),
    wb_model_binding(b"\x01\x03", 0U),
    rig_obj(442, [
      (5, @rive.Uint(2U)),
      (554, @rive.Uint(4U)),
      (575, @rive.Float32(5.0)),
    ]),
    wb_stateful_host("NestedB"),
    rig_obj(437, [(5, @rive.Uint(8U)), (566, @rive.Uint(0U))]),
    rig_obj(442, [(5, @rive.Uint(9U)), (554, @rive.Uint(0U))]),
    wb_model_binding(b"\x01\x04", 10U),
    wb_model_board("Child", 0U),
  ]
  let movie = load(invalid_encode(objects))
  assert_true(movie.boards[0].has_nested_vm_writeback)
  let p1 = movie.play(board=0)
  let p2 = movie.play(board=0)

  assert_eq(p1.vm_get("pNum").unwrap().number, 12.0)
  assert_eq(wb_child_num(p1, 0, 0), 12.0)
  assert_eq(p1.vm_get("pLabel").unwrap().text, "child-init")
  assert_eq(wb_child_num(p1, 0, 3), 7.0)
  assert_eq(wb_child_num(p1, 0, 4), 5.0)
  assert_eq(wb_child_num(p1, 1, 0), 33.0)

  let seq_idle = p1.vm_store.seq
  p1.advance(0.1)
  assert_eq(p1.vm_store.seq, seq_idle)

  wb_write_child(p1, 0, 0, Number(88.0))
  wb_write_child(p1, 0, 1, Boolean(true))
  wb_write_child(p1, 0, 2, Text("from-child"))
  wb_write_child(p1, 0, 3, Number(999.0))
  wb_write_child(p1, 0, 4, Number(777.0))
  p1.advance(0.0)

  assert_eq(p1.vm_get("pNum").unwrap().number, 88.0)
  assert_eq(p1.vm_get("pFlag").unwrap().boolean, true)
  assert_eq(p1.vm_get("pLabel").unwrap().text, "from-child")
  assert_eq(p1.vm_get("pOneWay").unwrap().number, 7.0)
  assert_eq(wb_child_num(p1, 0, 3), 999.0)
  assert_eq(wb_child_num(p1, 0, 4), 777.0)
  assert_eq(p1.vm_get("pSibling").unwrap().number, 33.0)
  assert_eq(wb_child_num(p1, 1, 0), 33.0)
  assert_eq(p1.vm_get("pUntouched").unwrap().number, 99.0)
  assert_eq(p1.vm_store.instances[p1.vm_globals[0]].cells[0].number, 55.0)
  assert_eq(p2.vm_get("pNum").unwrap().number, 12.0)

  let seq_after = p1.vm_store.seq
  ignore(p1.picture())
  ignore(p1.picture())
  assert_eq(p1.vm_store.seq, seq_after)

  p1.vm_set_number("pNum", 42.0)
  p1.advance(0.0)
  assert_eq(p1.vm_get("pNum").unwrap().number, 42.0)
  assert_eq(wb_child_num(p1, 0, 0), 42.0)
  let seq_stable = p1.vm_store.seq
  p1.advance(0.1)
  assert_eq(p1.vm_get("pNum").unwrap().number, 42.0)
  assert_eq(p1.vm_store.seq, seq_stable)
}

///|
test "local two-way initialization and later updates follow independent direction flags" {
  for
    (flags, initial, parent_refreshes_child) in [
      (2U, 0.0, true),
      (3U, 0.0, true),
      (10U, 12.0, true),
      (11U, 12.0, true),
      (5U, 0.0, false),
      (6U, 0.0, false),
      (7U, 0.0, false),
      (13U, 0.0, false),
      (14U, 12.0, false),
      (15U, 12.0, false),
    ] {
    let p = wb_single_flag_movie(flags).play(board=0)
    assert_eq(p.vm_get("p").unwrap().number, initial)
    assert_eq(wb_child_num(p, 0, 0), initial)
    wb_write_child(p, 0, 0, Number(100.0))
    p.advance(0.0)
    assert_eq(p.vm_get("p").unwrap().number, 100.0)
    p.vm_set_number("p", 150.0)
    p.advance(0.0)
    assert_eq(
      wb_child_num(p, 0, 0),
      if parent_refreshes_child {
        150.0
      } else {
        100.0
      },
    )
    assert_eq(p.vm_get("p").unwrap().number, 150.0)
    wb_write_child(p, 0, 0, Number(50.0))
    p.advance(0.0)
    assert_eq(p.vm_get("p").unwrap().number, 50.0)
  }
}

///|
test "rebinding drops previous child writes in both binding directions" {
  let objects : Array[@rive.RivObject] = [
    rig_obj(435, [(557, @rive.Text("ChildVM"))]),
    rig_obj(431, [(557, @rive.Text("bidi"))]),
    rig_obj(431, [(557, @rive.Text("out"))]),
    rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(0U))]),
    rig_obj(435, [(557, @rive.Text("ParentVM"))]),
    rig_obj(431, [(557, @rive.Text("pBidi"))]),
    rig_obj(431, [(557, @rive.Text("pOut"))]),
    rig_obj(437, [(4, @rive.Text("A")), (566, @rive.Uint(1U))]),
    rig_obj(442, [(554, @rive.Uint(0U)), (575, @rive.Float32(10.0))]),
    rig_obj(442, [(554, @rive.Uint(1U)), (575, @rive.Float32(0.0))]),
    rig_obj(437, [(4, @rive.Text("B")), (566, @rive.Uint(1U))]),
    rig_obj(442, [(554, @rive.Uint(0U)), (575, @rive.Float32(25.0))]),
    rig_obj(442, [(554, @rive.Uint(1U)), (575, @rive.Float32(0.0))]),
    wb_model_board("Main", 1U),
    wb_stateful_host("ChildHost"),
    rig_obj(437, [(5, @rive.Uint(1U)), (566, @rive.Uint(0U))]),
    rig_obj(442, [(5, @rive.Uint(2U)), (554, @rive.Uint(0U))]),
    wb_model_binding(b"\x01\x00", 10U),
    rig_obj(442, [
      (5, @rive.Uint(2U)),
      (554, @rive.Uint(1U)),
      (575, @rive.Float32(7.0)),
    ]),
    wb_model_binding(b"\x01\x01", 1U),
    wb_model_board("Child", 0U),
  ]
  let movie = load(invalid_encode(objects))
  let player = movie.play(board=0)
  assert_eq(player.vm_get("pBidi").unwrap().number, 10.0)
  assert_eq(player.vm_get("pOut").unwrap().number, 7.0)

  wb_write_child(player, 0, 0, Number(100.0))
  wb_write_child(player, 0, 1, Number(200.0))
  player.advance(0.0)
  assert_eq(player.vm_get("pBidi").unwrap().number, 100.0)
  assert_eq(player.vm_get("pOut").unwrap().number, 200.0)

  player.reset_view_model(name="B")
  player.advance(0.0)
  assert_eq(player.vm_get("pBidi").unwrap().number, 25.0)
  assert_eq(wb_child_num(player, 0, 0), 25.0)
  assert_eq(player.vm_get("pOut").unwrap().number, 7.0)
  assert_eq(wb_child_num(player, 0, 1), 7.0)
}

///|
test "two-way bindings reverse their converter and output-only bindings run it forward" {
  let objects : Array[@rive.RivObject] = [
    rig_obj(500, [(682, @rive.Uint(2U)), (681, @rive.Float32(2.0))]),
    rig_obj(500, [(682, @rive.Uint(0U)), (681, @rive.Float32(5.0))]),
    rig_obj(490, [(764, @rive.Uint(3U))]),
    rig_obj(435, [(557, @rive.Text("ChildVM"))]),
    rig_obj(431, [(557, @rive.Text("scaled"))]),
    rig_obj(431, [(557, @rive.Text("shifted"))]),
    rig_obj(431, [(557, @rive.Text("formatted"))]),
    rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(0U))]),
    rig_obj(435, [(557, @rive.Text("ParentVM"))]),
    rig_obj(431, [(557, @rive.Text("pScaled"))]),
    rig_obj(431, [(557, @rive.Text("pShifted"))]),
    rig_obj(443, [(557, @rive.Text("pText"))]),
    rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(1U))]),
    rig_obj(442, [(554, @rive.Uint(0U)), (575, @rive.Float32(10.0))]),
    rig_obj(442, [(554, @rive.Uint(1U)), (575, @rive.Float32(0.0))]),
    rig_obj(433, [(554, @rive.Uint(2U)), (561, @rive.Text(""))]),
    wb_model_board("Main", 1U),
    wb_stateful_host("ChildHost"),
    rig_obj(437, [(5, @rive.Uint(1U)), (566, @rive.Uint(0U))]),
    rig_obj(442, [(5, @rive.Uint(2U)), (554, @rive.Uint(0U))]),
    wb_model_binding(b"\x01\x00", 10U, converter=0U),
    rig_obj(442, [
      (5, @rive.Uint(2U)),
      (554, @rive.Uint(1U)),
      (575, @rive.Float32(1.0)),
    ]),
    wb_model_binding(b"\x01\x01", 1U, converter=1U),
    rig_obj(442, [
      (5, @rive.Uint(2U)),
      (554, @rive.Uint(2U)),
      (575, @rive.Float32(3.0)),
    ]),
    wb_model_binding(b"\x01\x02", 1U, converter=2U),
    wb_model_board("Child", 0U),
  ]
  let movie = load(invalid_encode(objects))
  let player = movie.play(board=0)
  assert_eq(wb_child_num(player, 0, 0), 20.0)
  assert_eq(player.vm_get("pShifted").unwrap().number, 6.0)
  assert_eq(player.vm_get("pText").unwrap().text, "3")

  wb_write_child(player, 0, 0, Number(50.0))
  wb_write_child(player, 0, 1, Number(30.0))
  wb_write_child(player, 0, 2, Number(42.0))
  player.advance(0.0)
  assert_eq(player.vm_get("pScaled").unwrap().number, 25.0)
  assert_eq(player.vm_get("pShifted").unwrap().number, 35.0)
  assert_eq(player.vm_get("pText").unwrap().text, "42")
}

///|
test "global overrides and input-only properties do not activate local writeback" {
  let objects : Array[@rive.RivObject] = [
    rig_obj(435, [(557, @rive.Text("ChildVM"))]),
    rig_obj(431, [(557, @rive.Text("n"))]),
    rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(0U))]),
    rig_obj(435, [(557, @rive.Text("ParentVM"))]),
    rig_obj(431, [(557, @rive.Text("p"))]),
    rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(1U))]),
    rig_obj(435, [(557, @rive.Text("GlobalVM")), (981, @rive.Uint(2U))]),
    rig_obj(431, [(557, @rive.Text("g"))]),
    rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(2U))]),
    wb_model_board("Main", 1U),
    wb_stateful_host("ChildHost"),
    rig_obj(437, [(5, @rive.Uint(1U)), (566, @rive.Uint(0U))]),
    rig_obj(442, [(5, @rive.Uint(2U)), (554, @rive.Uint(0U))]),
    wb_model_binding(b"\x01\x00", 0U),
    rig_obj(437, [(5, @rive.Uint(1U)), (566, @rive.Uint(2U))]),
    rig_obj(442, [(5, @rive.Uint(4U)), (554, @rive.Uint(0U))]),
    wb_model_binding(b"\x01\x00", 10U),
    wb_model_board("Child", 0U),
  ]
  let movie = load(invalid_encode(objects))
  assert_false(movie.boards[0].has_nested_vm_writeback)
  assert_false(movie.boards[1].has_nested_vm_writeback)
}

///|
test "seeking a static nested model preserves each instance and allows later child edits" {
  for f in 0..<16 {
    let flags = f.reinterpret_as_uint()
    let objects = [
      rig_obj(435, [(557, @rive.Text("LeafVM"))]),
      rig_obj(431, [(557, @rive.Text("l"))]),
      rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(0U))]),
      rig_obj(435, [(557, @rive.Text("MidVM"))]),
      rig_obj(431, [(557, @rive.Text("m"))]),
      rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(1U))]),
      rig_obj(435, [(557, @rive.Text("RootVM"))]),
      rig_obj(431, [(557, @rive.Text("p"))]),
      rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(2U))]),
      rig_obj(442, [(554, @rive.Uint(0U)), (575, @rive.Float32(12.0))]),
      wb_model_board("Root", 2U),
      wb_stateful_host("MidHost"),
      rig_obj(437, [(5, @rive.Uint(1U)), (566, @rive.Uint(1U))]),
      rig_obj(442, [
        (5, @rive.Uint(2U)),
        (554, @rive.Uint(0U)),
        (575, @rive.Float32(7.0)),
      ]),
      wb_model_binding(b"\x02\x00", flags),
      wb_model_board("Mid", 1U),
      wb_stateful_host("LeafHost", board=2U),
      rig_obj(437, [(5, @rive.Uint(1U)), (566, @rive.Uint(0U))]),
      rig_obj(442, [
        (5, @rive.Uint(2U)),
        (554, @rive.Uint(0U)),
        (575, @rive.Float32(7.0)),
      ]),
      wb_model_binding(b"\x01\x00", flags),
      wb_model_board("Leaf", 0U),
    ]
    let p = load(invalid_encode(objects)).play(board=0)
    guard p.nested[0].local_active_vm is Some(mid_rt) &&
      p.nested[0].nested[0].local_active_vm is Some(leaf_rt) else {
      fail("missing nested local_active_vm")
    }
    write_cell_data_val(p.vm_store, leaf_rt.inst_id, 0, Number(100.0))
    p.advance(0.0)
    p.vm_set_number("p", 87.0)
    p.advance(0.0)

    let root_before = p.vm_get("p").unwrap().number
    let mid_before = p.vm_store.instances[mid_rt.inst_id].cells[0].number
    let leaf_before = p.vm_store.instances[leaf_rt.inst_id].cells[0].number
    for t in [0.2, 0.0, 0.35] {
      p.seek(t)
      assert_eq(p.vm_get("p").unwrap().number, root_before)
      assert_eq(
        p.vm_store.instances[mid_rt.inst_id].cells[0].number,
        mid_before,
      )
      assert_eq(
        p.vm_store.instances[leaf_rt.inst_id].cells[0].number,
        leaf_before,
      )
    }

    write_cell_data_val(p.vm_store, leaf_rt.inst_id, 0, Number(55.0))
    p.advance(0.0)
    let to_source = (f & 1) == 1 || (f & 2) != 0
    if to_source {
      assert_eq(p.vm_get("p").unwrap().number, 55.0)
    } else {
      assert_eq(p.vm_get("p").unwrap().number, 87.0)
    }
  }
}

///|
test "seeking a child track resamples its value in the parent" {
  let anim_objects : Array[@rive.RivObject] = [
    rig_obj(435, [(557, @rive.Text("ChildVM"))]),
    rig_obj(431, [(557, @rive.Text("n"))]),
    rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(0U))]),
    rig_obj(435, [(557, @rive.Text("ParentVM"))]),
    rig_obj(431, [(557, @rive.Text("p"))]),
    rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(1U))]),
    rig_obj(442, [(554, @rive.Uint(0U)), (575, @rive.Float32(12.0))]),
    wb_model_board("Main", 1U),
    wb_stateful_host("ChildHost"),
    rig_obj(96, [
      (5, @rive.Uint(1U)),
      (198, @rive.Uint(0U)),
      (201, @rive.Flag(true)),
    ]),
    rig_obj(437, [(5, @rive.Uint(1U)), (566, @rive.Uint(0U))]),
    rig_obj(442, [(5, @rive.Uint(3U)), (554, @rive.Uint(0U))]),
    wb_model_binding(b"\x01\x00", 10U),
    wb_model_board("Child", 0U),
    rig_obj(3, [(5, @rive.Uint(0U)), (13, @rive.Float32(10.0))]),
    wb_model_binding(b"\x00\x00", 10U, property=13U),
    rig_obj(31, [
      (55, @rive.Text("Move")),
      (56, @rive.Uint(60U)),
      (57, @rive.Uint(60U)),
    ]),
    rig_obj(25, [(51, @rive.Uint(1U))]),
    rig_obj(26, [(53, @rive.Uint(13U))]),
    rig_obj(30, [
      (67, @rive.Uint(0U)),
      (68, @rive.Uint(1U)),
      (70, @rive.Float32(50.0)),
    ]),
    rig_obj(30, [
      (67, @rive.Uint(60U)),
      (68, @rive.Uint(1U)),
      (70, @rive.Float32(150.0)),
    ]),
  ]
  let anim_player = load(invalid_encode(anim_objects)).play(board=0)
  anim_player.seek(0.4)
  assert_near(anim_player.vm_get("p").unwrap().number, 90.0, 1.0e-6)
  anim_player.seek(0.1)
  assert_near(anim_player.vm_get("p").unwrap().number, 60.0, 1.0e-6)
}
