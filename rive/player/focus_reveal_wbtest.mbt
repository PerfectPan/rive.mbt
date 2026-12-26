///|
test "nearest_snap_in_direction matches ScrollConstraint::nearestSnapOffsetInDirection" {
  let pts = [0.0, 110.0, 220.0, 330.0, 440.0, 550.0]
  assert_eq(nearest_snap_in_direction(0.0, -150.0, pts), -220.0)
  assert_eq(nearest_snap_in_direction(-500.0, -150.0, pts), -110.0)
  assert_eq(nearest_snap_in_direction(-330.0, -330.0, pts), -330.0)
  assert_eq(nearest_snap_in_direction(0.0, -220.0, pts), -220.0)
  assert_eq(nearest_snap_in_direction(-500.0, -600.0, pts), -600.0)
  assert_eq(nearest_snap_in_direction(0.0, -150.0, []), -150.0)
}

///|
test "ElasticAxisHelper::scroll_to settles without velocity phase and keeps raw target" {
  let settle = ElasticAxisHelper::new(8.0, 1.0, 0.66)
  settle.scroll_to(0.0, -267.0, -578.0, 0.0)
  assert_true(settle.is_running)
  let first = settle.advance(0.016)
  assert_true((first - -64.08).abs() < 1.0e-9)
  assert_eq(settle.advance(0.0), first)
  let mut rest = first
  for _ in 0..<60 {
    rest = settle.advance(0.016)
  }
  assert_false(settle.is_running)
  assert_eq(rest, -267.0)

  let over = ElasticAxisHelper::new(8.0, 1.0, 0.66)
  over.scroll_to(0.0, -801.0, -578.0, 0.0)
  assert_true((over.advance(0.016) - -192.24).abs() < 1.0e-9)
  let mut over_rest = -192.24
  for _ in 0..<60 {
    over_rest = over.advance(0.016)
  }
  assert_false(over.is_running)
  assert_eq(over_rest, -801.0)
}

///|
test "ScrollPhysicsRuntime::scroll_to_position primes constrained axes and retargets cleanly" {
  let runtime = ScrollPhysicsRuntime::new(PhysicsElastic(8.0, 1.0, 0.66))
  runtime.scroll_to_position(
    0.0, -534.0, 0.0, -801.0, -578.0, -578.0, 0.0, 0.0, false, true,
  )
  assert_false(runtime.target(horizontal=true) is Some(_))
  assert_true(runtime.target(horizontal=false) is Some(_))
  assert_eq(runtime.target(horizontal=false).unwrap(), -801.0)
  assert_true(runtime.running())

  let (x1, y1) = runtime.advance(0.016, 0.016)
  assert_eq(x1, 0.0)
  assert_true((y1 - -598.08).abs() < 1.0e-6)

  runtime.scroll_to_position(
    x1, y1, x1, -534.0, -578.0, -578.0, 0.0, 0.0, false, true,
  )
  assert_eq(runtime.target(horizontal=false).unwrap(), -534.0)
  let (x2, y2) = runtime.advance(0.016, 0.032)
  assert_eq(x2, 0.0)
  assert_true((y2 - -582.7008).abs() < 1.0e-6)
}

///|
test "scrollbar thumb/track sync with focus reveal, interrupt reveal, and preserve sibling semantic state flags" {
  // Backboard ElasticScrollPhysics (index 0) + 220x100 board with vertical scroll
  // (3x 80px focusable/semantic rows) and 20x100 scrollbar track/thumb.
  let objects : Array[@rive.RivObject] = [
    rig_obj(525, []),
    // 0: Artboard 220x100
    rig_board(220.0, 100.0, layout=1U),
    // 1: Artboard style (row)
    rig_obj(420, [(5, Uint(0U)), (598, Uint(2U))]),
    // 2: Viewport 200x100
    rig_item(0U, width=200.0, height=100.0, style=3U),
    rig_obj(420, [
      (5, Uint(2U)),
      (606, Flag(true)),
      (607, Uint(1U)),
      (608, Uint(1U)),
      (655, Uint(0U)),
      (656, Uint(0U)),
    ]),
    // 4: Content (column, hug height)
    rig_item(2U, width=200.0, height=100.0, style=5U),
    rig_obj(420, [
      (5, Uint(4U)),
      (598, Uint(0U)),
      (607, Uint(1U)),
      (608, Uint(3U)),
      (655, Uint(0U)),
      (656, Uint(2U)),
    ]),
    // 6: ScrollConstraint (vertical, ElasticScrollPhysics id 0)
    rig_obj(521, [(5, Uint(4U)), (722, Uint(1U)), (726, Uint(0U))]),
    // 7: Row1 (200x80) with FocusData + two SemanticData (first keeps Selected|Toggled=18U)
    rig_item(4U, width=200.0, height=80.0, style=8U),
    rig_layout_style(7U, width_scale=0U, height_scale=0U, units=(1U, 1U)),
    rig_obj(653, [(5, Uint(7U)), (1033, Uint(7U))]),
    rig_semantic(7U, 11U, "Row1", flags=18U),
    rig_semantic(7U, 7U, "Row1Extra", flags=2U),
    // 12: Row2 (200x80)
    rig_item(4U, width=200.0, height=80.0, style=13U),
    rig_layout_style(12U, width_scale=0U, height_scale=0U, units=(1U, 1U)),
    rig_obj(653, [(5, Uint(12U)), (1033, Uint(7U))]),
    rig_semantic(12U, 11U, "Row2"),
    // 16: Row3 (200x80)
    rig_item(4U, width=200.0, height=80.0, style=17U),
    rig_layout_style(16U, width_scale=0U, height_scale=0U, units=(1U, 1U)),
    rig_obj(653, [(5, Uint(16U)), (1033, Uint(7U))]),
    rig_semantic(16U, 11U, "Row3"),
    // 20: Track (20x100)
    rig_item(0U, width=20.0, height=100.0, style=21U),
    rig_layout_style(20U, width_scale=0U, height_scale=0U, units=(1U, 1U)),
    // 22: Thumb (20x20, auto-sized) + ScrollBarConstraint (24 -> 6) + unbacked SemanticData (25)
    rig_item(20U, width=20.0, height=20.0, style=23U),
    rig_layout_style(22U, width_scale=0U, height_scale=0U, units=(1U, 1U)),
    rig_obj(522, [(5, Uint(22U)), (722, Uint(1U)), (725, Uint(6U))]),
    rig_semantic(22U, 4U, "Thumb", flags=128U),
  ]
  let movie = load(invalid_encode(objects))
  let player = movie.play()

  // Focus Row1: preserves Selected|Toggled (18U) + sets Focused (128U);
  // secondary SemanticData and FocusData-less Thumb stay untouched.
  assert_true(player.focus_next())
  let n1 = player.semantic_nodes()
  let row1 = n1.iter().find_first(n => n.label == "Row1").unwrap()
  let extra = n1.iter().find_first(n => n.label == "Row1Extra").unwrap()
  let thumb0 = n1.iter().find_first(n => n.label == "Thumb").unwrap()
  assert_eq(row1.state_flags, 18U | 128U)
  assert_eq(extra.state_flags, 2U)
  assert_eq(thumb0.state_flags, 128U)
  assert_true((thumb0.height - 100.0 * (100.0 / 240.0)).abs() < 0.05)

  // Reveal Row3 (y=160..240 -> scroll -140): thumb semantic geometry moves to track bottom.
  assert_true(player.focus_next())
  assert_true(player.focus_next())
  for _ in 0..<60 {
    player.advance(0.016)
  }
  assert_true((player.focus_bounds()[1] - 20.0).abs() < 0.1)
  let n3 = player.semantic_nodes()
  let thumb3 = n3.iter().find_first(n => n.label == "Thumb").unwrap()
  assert_eq(
    n3.iter().find_first(n => n.label == "Row1").unwrap().state_flags,
    18U,
  )
  assert_true((thumb3.y - (100.0 - thumb3.height)).abs() < 0.1)

  // Start reveal back to Row1, then interrupt via scrollbar track click near bottom.
  assert_true(player.focus_previous())
  assert_true(player.focus_previous())
  player.advance(0.016)
  assert_true(player.pointer_down(210.0, 90.0))
  ignore(player.pointer_up(210.0, 90.0))
  let jumped_y = player.focus_bounds()[1]
  assert_true(jumped_y < -100.0)
  for _ in 0..<20 {
    player.advance(0.016)
  }
  assert_true((player.focus_bounds()[1] - jumped_y).abs() < 0.05)

  // Hiding root-level focused Row1 via display:none clears focus and removes
  // Row1 from semantics; unhiding restores Row1 with only its authored 18U bits.
  player.scene.frame.pose[(8, 596)] = @rive.Uint(1U)
  player.advance(0.0)
  assert_false(player.has_focus())
  let nh = player.semantic_nodes()
  assert_true(nh.iter().find_first(n => n.label == "Row1") is None)
  assert_eq(
    nh.iter().find_first(n => n.label == "Row2").unwrap().state_flags & 128U,
    0U,
  )
  player.scene.frame.pose[(8, 596)] = @rive.Uint(0U)
  player.advance(0.0)
  assert_false(player.has_focus())
  assert_eq(
    player.semantic_nodes().iter().find_first(n => n.label == "Row1").unwrap().state_flags,
    18U,
  )
}
