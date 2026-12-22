///|
fn lay_frame(objects : Array[@rive.RivObject]) -> Frame {
  let children : Array[Array[Int32]] = Array::makei(objects.length(), fn(_) {
    []
  })
  for i in 1..<objects.length() {
    let parent = int_field(objects[i], 5, 0)
    if parent >= 0 && parent < objects.length() {
      children[parent].push(i)
    }
  }
  Frame::new(objects, children)
}

///|
#callsite(autofill(loc))
fn lay_near(actual : Double, expected : Double, loc~ : SourceLoc) -> Unit raise {
  guard actual.is_close(
    expected,
    relative_tolerance=0.0,
    absolute_tolerance=0.01,
  ) else {
    fail("expected \{expected}, got \{actual}", loc~)
  }
}

///|
test "flex row/column, reverse, RTL, gap, padding, margin, fill weights and wrap" {
  // Artboard 300x200, row-reverse, paddingL=10, paddingR=20, gapH=10
  let f = lay_frame([
    rig_board(300.0, 200.0, layout=1U),
    rig_obj(420, [
      (5, Uint(0U)),
      (598, Uint(3U)), // RowReverse
      (512, Float32(10.0)),
      (617, Uint(1U)),
      (513, Float32(20.0)),
      (618, Uint(1U)),
      (498, Float32(10.0)),
      (625, Uint(1U)),
    ]),
    // Child A: fixed 60x40
    rig_item(0U, name="A", width=60.0, height=40.0, style=3U),
    rig_obj(420, [(5, Uint(2U))]),
    // Child B: fill width (weight 1), fixed height 40
    rig_obj(409, [
      (4, Text("B")),
      (5, Uint(0U)),
      (8, Float32(40.0)),
      (706, Float32(1.0)),
      (494, Uint(5U)),
    ]),
    rig_obj(420, [(5, Uint(4U)), (655, Uint(1U))]),
    // Child C: fill width (weight 2), fill height
    rig_obj(409, [
      (4, Text("C")),
      (5, Uint(0U)),
      (706, Float32(2.0)),
      (494, Uint(7U)),
    ]),
    rig_layout_style(6U, width_scale=1U, height_scale=1U),
  ])
  let sol = f.solve_layout(300.0, 200.0, [], Map([]))
  // Inner width = 300 - 10 - 20 = 270; gaps = 20; fixed A = 60 -> remaining = 190 (B=63.333, C=126.667)
  // RowReverse: A on right [220, 280], B in middle [146.667, 210], C on left [10, 136.667]
  guard sol.boxes.get(2) is Some((ax, ay, aw, ah)) else { fail("missing A") }
  guard sol.boxes.get(4) is Some((bx, _, bw, bh)) else { fail("missing B") }
  guard sol.boxes.get(6) is Some((cx, _, cw, ch)) else { fail("missing C") }
  lay_near(ax, 220.0)
  lay_near(ay, 0.0)
  lay_near(aw, 60.0)
  lay_near(ah, 40.0)
  lay_near(bw, 190.0 / 3.0)
  lay_near(bh, 40.0)
  lay_near(bx, 220.0 - 10.0 - bw)
  lay_near(cw, 380.0 / 3.0)
  lay_near(ch, 200.0)
  lay_near(cx, 10.0)
}

///|
test "display none hides subtree, absolute positioning and hug text relayout on text update" {
  let f = lay_frame([
    // 0: Artboard 400x200 row
    rig_board(400.0, 200.0, layout=1U),
    rig_obj(420, [(5, Uint(0U)), (598, Uint(2U))]),
    // 2: Hug container wrapping Text (5)
    rig_item(0U, name="Badge", style=3U),
    rig_obj(420, [
      (5, Uint(2U)),
      (655, Uint(2U)), // hug width
      (656, Uint(2U)), // hug height
      (512, Float32(10.0)),
      (617, Uint(1U)),
      (513, Float32(10.0)),
      (618, Uint(1U)),
    ]),
    // 4: Hidden container (display: none) with nested child (8)
    rig_item(0U, name="Hidden", width=90.0, height=50.0, style=9U),
    // 5: Text under Badge (2)
    rig_obj(134, [(5, Uint(2U))]),
    // 6: TextStylePaint
    rig_text_style(5U, 20.0),
    // 7: TextValueRun
    rig_obj(135, [
      (4, Text("Label")),
      (5, Uint(5U)),
      (272, Uint(6U)),
      (268, Text("Hi")),
    ]),
    // 8: Child inside Hidden (4)
    rig_item(4U, width=20.0, height=20.0),
    // 9: Style for Hidden (4) -> displayValue=1 (none)
    rig_obj(420, [(5, Uint(4U)), (596, Uint(1U))]),
    // 10: Sibling after Hidden -> should sit right next to Badge (Hidden takes 0 space)
    rig_item(0U, name="Next", width=50.0, height=40.0),
    // 11: Absolute overlay pinned right=15, bottom=12
    rig_item(0U, name="Overlay", width=40.0, height=30.0, style=12U),
    rig_obj(420, [
      (5, Uint(11U)),
      (597, Uint(2U)), // absolute
      (517, Float32(15.0)),
      (622, Uint(1U)),
      (519, Float32(12.0)),
      (624, Uint(1U)),
    ]),
  ])
  let sol1 = f.solve_layout(400.0, 200.0, [], Map([]))
  inspect(sol1.hidden.contains(4), content="true")
  inspect(sol1.hidden.contains(8), content="true")
  guard sol1.boxes.get(2) is Some((_, _, w1, h1)) else { fail("missing Badge") }
  guard sol1.boxes.get(10) is Some((next_x1, _, _, _)) else {
    fail("missing Next")
  }
  guard sol1.boxes.get(11) is Some((ox, oy, ow, oh)) else {
    fail("missing Overlay")
  }
  lay_near(next_x1, w1)
  lay_near(ox, 400.0 - 15.0 - 40.0)
  lay_near(oy, 200.0 - 12.0 - 30.0)
  lay_near(ow, 40.0)
  lay_near(oh, 30.0)

  // Updating text expands Hug container and shifts sibling immediately.
  f.text_overrides[7] = "Hello Layout World\nSecond Line"
  let sol2 = f.solve_layout(400.0, 200.0, [], Map([]))
  guard sol2.boxes.get(2) is Some((_, _, w2, h2)) else {
    fail("missing Badge 2")
  }
  guard sol2.boxes.get(10) is Some((next_x2, _, _, _)) else {
    fail("missing Next 2")
  }
  inspect(w2 > w1 + 50.0, content="true")
  inspect(h2 > h1 + 10.0, content="true")
  lay_near(next_x2, w2)
}

///|
fn stack_layout(
  width : Double,
  height : Double,
  alignment : UInt32,
  children : Array[(Double, Double, Array[(Int32, @rive.RivValue)])],
  style~ : Array[(Int32, @rive.RivValue)] = [],
) -> LayoutSolution {
  let root = rig_obj(420, style)
  root.props[1059] = @rive.Uint(2U)
  root.props[632] = @rive.Uint(alignment)
  let objects = [rig_board(width, height, layout=1U), root]
  // Each child occupies an even component slot, followed by its style.
  for (w, h, props) in children {
    let id = objects.length().reinterpret_as_uint()
    objects.push(rig_item(0U, width=w, height=h, style=id + 1U))
    let child = rig_obj(420, props)
    child.props[5] = @rive.Uint(id)
    objects.push(child)
  }
  lay_frame(objects).solve_layout(width, height, [], Map([]))
}

///|
test "stack shares the padded cell across fixed, fill and hidden children" {
  let padding = [
    (512, @rive.Float32(10.0)),
    (617, @rive.Uint(1U)),
    (513, @rive.Float32(20.0)),
    (618, @rive.Uint(1U)),
    (514, @rive.Float32(15.0)),
    (619, @rive.Uint(1U)),
    (515, @rive.Float32(25.0)),
    (620, @rive.Uint(1U)),
  ]
  let positions : Array[(UInt32, Double, Double)] = [
    (0U, 10.0, 15.0),
    (1U, 75.0, 15.0),
    (2U, 140.0, 15.0),
    (3U, 10.0, 80.0),
    (4U, 75.0, 80.0),
    (5U, 140.0, 80.0),
    (6U, 10.0, 145.0),
    (7U, 75.0, 145.0),
    (8U, 140.0, 145.0),
    // A single cell has no space between rows.
    (9U, 10.0, 15.0),
    (10U, 75.0, 15.0),
    (11U, 140.0, 15.0),
  ]
  for (alignment, x, y) in positions {
    let sol = stack_layout(
      200.0,
      200.0,
      alignment,
      [
        (0.0, 0.0, [(655, Uint(1U)), (656, Uint(1U))]),
        (90.0, 90.0, [(596, Uint(1U))]),
        (40.0, 30.0, []),
      ],
      style=padding,
    )
    assert_true(sol.hidden.contains(4))
    assert_eq(sol.boxes.get(4), None)
    assert_eq(sol.boxes.get(2), Some((10.0, 15.0, 170.0, 160.0)))
    assert_eq(sol.boxes.get(6), Some((x, y, 40.0, 30.0)))
  }
}

///|
test "stack aligns oversized children without growing the cell" {
  for (align, offset) in [(0U, 0.0), (4U, -50.0), (8U, -100.0)] {
    let s = stack_layout(100.0, 100.0, align, [(200.0, 200.0, [])])
    assert_eq(s.boxes.get(2), Some((offset, offset, 200.0, 200.0)))
  }
}

///|
test "stack applies relative offsets after child alignment, reversing inline offsets in RTL" {
  let offset = [
    (516, @rive.Float32(15.0)),
    (621, @rive.Uint(1U)),
    (518, @rive.Float32(5.0)),
    (623, @rive.Uint(1U)),
  ]
  let s = stack_layout(200.0, 160.0, 4U, [
    (40.0, 32.0, offset),
    (
      40.0,
      32.0,
      [
        (1046, Uint(9U)),
        (517, Float32(10.0)),
        (622, Uint(1U)),
        (519, Float32(6.0)),
        (624, Uint(1U)),
      ],
    ),
    (
      40.0,
      32.0,
      [
        (516, Float32(10.0)),
        (621, Uint(2U)),
        (518, Float32(10.0)),
        (623, Uint(2U)),
      ],
    ),
  ])
  assert_eq(s.boxes.get(2), Some((95.0, 69.0, 40.0, 32.0)))
  assert_eq(s.boxes.get(4), Some((150.0, 58.0, 40.0, 32.0)))
  assert_eq(s.boxes.get(6), Some((100.0, 80.0, 40.0, 32.0)))
  let rtl = stack_layout(200.0, 160.0, 4U, [(40.0, 32.0, offset)], style=[
    (599, Uint(2U)),
  ])
  assert_eq(rtl.boxes.get(2), Some((65.0, 69.0, 40.0, 32.0)))
}

///|
test "stack clamps fill at the start edge and lets auto margins consume free space" {
  let s = stack_layout(200.0, 160.0, 4U, [
    (
      40.0,
      32.0,
      [
        (656, Uint(1U)),
        (501, Float32(60.0)),
        (630, Uint(1U)),
        (510, Float32(9.0)),
        (615, Uint(1U)),
      ],
    ),
    (40.0, 32.0, [(613, Uint(3U)), (509, Float32(15.0)), (614, Uint(1U))]),
    (40.0, 32.0, [(655, Uint(1U)), (613, Uint(3U))]),
  ])
  assert_eq(s.boxes.get(2), Some((80.0, 9.0, 40.0, 60.0)))
  assert_eq(s.boxes.get(4), Some((145.0, 64.0, 40.0, 32.0)))
  assert_eq(s.boxes.get(6), Some((200.0, 64.0, 0.0, 32.0)))
  let both = stack_layout(200.0, 160.0, 8U, [
    (
      40.0,
      32.0,
      [(613, Uint(3U)), (614, Uint(3U)), (615, Uint(3U)), (616, Uint(3U))],
    ),
  ])
  assert_eq(both.boxes.get(2), Some((80.0, 64.0, 40.0, 32.0)))
}

///|
test "a hugging stack uses the widest and tallest children plus padding" {
  let hug_f = lay_frame([
    rig_board(400.0, 400.0, layout=1U),
    rig_obj(420, [(5, Uint(0U)), (598, Uint(2U))]),
    // 2: Hug stack container with padding 5 on all sides
    rig_item(0U, name="HugStack", style=3U),
    rig_obj(420, [
      (5, Uint(2U)),
      (1059, Uint(2U)), // Stack
      (655, Uint(2U)), // hug w
      (656, Uint(2U)), // hug h
      (512, Float32(5.0)),
      (617, Uint(1U)),
      (513, Float32(5.0)),
      (618, Uint(1U)),
      (514, Float32(5.0)),
      (619, Uint(1U)),
      (515, Float32(5.0)),
      (620, Uint(1U)),
    ]),
    // 4: Child A 120x30
    rig_item(2U, width=120.0, height=30.0),
    // 5: Child B 60x80
    rig_item(2U, width=60.0, height=80.0),
  ])
  let hug_sol = hug_f.solve_layout(400.0, 400.0, [], Map([]))
  guard hug_sol.boxes.get(2) is Some((_, _, sw, sh)) else {
    fail("missing HugStack")
  }
  lay_near(sw, 130.0)
  lay_near(sh, 90.0)
}

///|
test "a grid without tracks and scroll without a constraint warn independently of Stack" {
  let warnings : Set[String] = Set([])
  validate_layout_warnings(
    [
      rig_obj(420, [(1059, Uint(1U))]), // grid
      rig_obj(420, [(1059, Uint(2U))]), // stack (supported)
      rig_obj(420, [(605, Uint(2U))]), // scroll
    ],
    warnings,
  )
  inspect(warnings.contains("LayoutGrid"), content="true")
  inspect(warnings.contains("LayoutStack"), content="false")
  inspect(warnings.contains("LayoutScroll"), content="true")
}
