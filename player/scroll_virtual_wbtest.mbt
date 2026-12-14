///|
test "buffered rows are bounded and a circular window mounts each row once" {
  let layout = VirtualLayout::new()
  layout.begin_linear(0)
  layout.begin_segment()
  for _ in 0..<256 {
    layout.add_item(1)
  }
  layout.end()
  let w = layout.window(128, 1, false, 2147483647)
  assert_eq(
    (w.start, w.visible_start, w.visible_end, w.end),
    (64, 128, 128, 192),
  )

  layout.begin_linear(2)
  layout.begin_segment()
  for _ in 0..<3 {
    layout.add_item(8)
  }
  layout.end()
  assert_eq((layout.extent(), layout.cycle_extent()), (28.0, 30.0))
  let next = layout.window(28, 4, true, 8)
  assert_eq((next.start, next.end), (1, 3))
  assert_eq((next.visible_start, next.visible_end), (3, 3))
  assert_eq(layout.wrap_line(next.visible_start), 0)
  assert_eq(layout.line_start(-1), -10.0)
}

///|
test "an exact fit wraps at the next item even when the list provider changes" {
  let layout = VirtualLayout::new()
  layout.begin_wrap(4, 4, 10, 66, 1, 1)
  layout.begin_segment()
  layout.add_item(30, raw_flow_extent=21)
  layout.add_item(10, raw_flow_extent=21)
  layout.begin_segment()
  layout.add_item(16, raw_flow_extent=16)
  layout.add_item(20, raw_flow_extent=40)
  layout.add_item(12, raw_flow_extent=12)
  layout.end()
  assert_eq(layout.line_count, 2)
  assert_eq((layout.segment_of(2), layout.line_of_item(2)), (1, 0))
  assert_eq(layout.line_last_item(0), 2)
  assert_eq(layout.line_start(1), 34.0)
  assert_eq(layout.item_line_offset(1), 10.0)
  assert_eq(layout.item_flow_offset(3), 15.0)
  let window = layout.window(34, 20, false, 1)
  assert_eq((window.visible_start, window.visible_end), (1, 1))
  assert_eq((window.start, window.end), (0, 1))
}

///|
test "grid column windows cross the cycle boundary with a nonzero leading inset" {
  let layout = VirtualLayout::new()
  layout.begin_grid(0, 3, 0, column_gap=6)
  for x in [10.0, 46, 82, 112] {
    layout.column_starts.push(x)
  }
  layout.begin_segment()
  for _ in 0..<5 {
    layout.add_item(18, raw_flow_extent=30)
  }
  layout.end()
  assert_eq(layout.column_cycle_extent(), 108.0)
  assert_eq(layout.column_start(-1), -26.0)
  let w = layout.column_window(67, 57, 1, true)
  assert_eq((w.start, w.visible_start, w.visible_end, w.end), (1, 1, 3, 3))
  assert_eq(layout.wrap_column(w.end), 0)
}

///|
test "a carousel wraps both the visible range and snap candidates" {
  let vl = VirtualLayout::new()
  vl.begin_linear(10)
  vl.begin_segment()
  for _ in 0..<20 {
    vl.add_item(100)
  }
  vl.end()
  let norm_pos = normalize_virtual_offset(160.0, 2200.0, true)
  assert_eq(norm_pos, 2040.0)
  let w_rev = vl.window(norm_pos, 500.0, true, 0)
  assert_eq((w_rev.start, w_rev.end), (18, 23))
  assert_eq(vl.line_start(18) - norm_pos, -60.0)
  assert_eq(vl.line_start(20) - norm_pos, 160.0)

  let snaps = Array::makei(20, fn(i) { i.to_double() * 117.0 })
  for (offset, goal) in [(-2350.0, -2340.0), (-2335.0, -2340.0), (160.0, 117.0)] {
    let axis = ElasticAxisHelper::new(8, 1, 0.66)
    axis.run(0, -1.0 / 0.0, 1.0 / 0.0, offset, snaps, content_size=2340)
    assert_eq(axis.snap_target, Some(goal))
  }
}

///|
test "invalid virtual dimensions stay bounded" {
  let vl_ext = VirtualLayout::new()
  vl_ext.begin_linear(1.0 / 0.0)
  vl_ext.begin_segment()
  vl_ext.add_item(0.0 / 0.0)
  vl_ext.add_item(-50.0)
  vl_ext.add_item(1.0e20)
  vl_ext.end()
  assert_true(vl_ext.extent().is_finite())
  assert_eq(normalize_virtual_offset(1.0 / 0.0, 100.0, true), 0.0)
  assert_eq(normalize_virtual_offset(-50.0, 0.0, true), 0.0)
}

///|
test "zero-sized virtual grid tracks are finite" {
  let (starts, total) = resolve_virtual_grid_axis(
    [{ min: Auto, max: Points(0.0), }, { min: Auto, max: Fr(1.0), }],
    [],
    [0.0, 0.0],
    0.0,
    0.0,
    2,
  )
  assert_eq(starts.length(), 3)
  assert_eq(total, 0.0)
}

///|
test "scroll providers are direct children even when a group contains a participant" {
  let objs : Array[@rive.RivObject] = [
    rig_obj(1, []),
    rig_obj(409, [(5, @rive.Uint(0U))]),
    rig_obj(3, [(5, @rive.Uint(1U))]),
    rig_obj(1066, [(5, @rive.Uint(2U))]),
    rig_obj(2, [(5, @rive.Uint(1U))]),
    rig_obj(3, [(5, @rive.Uint(4U))]),
    rig_obj(1066, [(5, @rive.Uint(5U))]),
    rig_obj(559, [(5, @rive.Uint(1U))]),
  ]
  let frame = rig_frame(objs)
  let collapsed = frame.compute_collapsed()
  let out : Array[Int32] = []
  collect_direct_scroll_children(frame, 1, collapsed, out)
  assert_eq(out, [2, 7])
}
