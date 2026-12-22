///|
fn grid_frame(objects : Array[@rive.RivObject]) -> Frame {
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
fn grid_near(a : Double, b : Double) -> Unit raise {
  let d = (a - b).abs()
  if d > 0.01 {
    fail("expected " + b.to_string() + ", got " + a.to_string())
  }
}

///|
test "read_signed_grid_line decodes ZigZag wire Uint and preserves bound Float32" {
  let f = grid_frame([
    rig_board(200.0, 100.0),
    rig_obj(1068, [
      (5, Uint(0U)),
      (1047, Uint(1U)), // ZigZag -1
      (1048, Uint(4U)), // ZigZag +2
    ]),
  ])
  inspect(read_signed_grid_line(f, 1, 1047), content="-1")
  inspect(read_signed_grid_line(f, 1, 1048), content="2")
  // Dynamic binding writes plain Float32 into pose; must not ZigZag-decode again.
  f.pose[(1, 1047)] = @rive.Float32(-1.0)
  f.pose[(1, 1048)] = @rive.Float32(2.0)
  inspect(read_signed_grid_line(f, 1, 1047), content="-1")
  inspect(read_signed_grid_line(f, 1, 1048), content="2")
}

///|
test "grid handles gap, absolute child and display:none" {
  let f = grid_frame([
    rig_board(220.0, 110.0),
    rig_item(0U, width=220.0, height=110.0, style=2U),
    rig_obj(420, [
      (5, Uint(1U)),
      (1059, Uint(1U)),
      (498, Float32(20.0)),
      (625, Uint(1U)),
      (499, Float32(10.0)),
      (626, Uint(1U)),
    ]),
    rig_grid_track(1U, 3U, 1.0),
    rig_grid_track(1U, 3U, 1.0),
    rig_grid_track(1U, 3U, 1.0, collection=1U),
    rig_grid_track(1U, 3U, 1.0, collection=1U),
    rig_item(1U, style=8U),
    rig_layout_style(7U, width_scale=1U, height_scale=1U),
    rig_item(1U, style=10U),
    rig_obj(420, [
      (5, Uint(9U)),
      (596, Uint(1U)),
      (655, Uint(1U)),
      (656, Uint(1U)),
    ]),
    rig_item(1U, style=12U),
    rig_layout_style(11U, width_scale=1U, height_scale=1U),
    rig_item(1U, width=30.0, height=20.0, style=14U),
    rig_obj(420, [
      (5, Uint(13U)),
      (597, Uint(2U)),
      (516, Float32(5.0)),
      (621, Uint(1U)),
      (518, Float32(7.0)),
      (623, Uint(1U)),
    ]),
  ])

  let sol = f.solve_layout(220.0, 110.0, [], Map([]))
  guard sol.boxes.get(7) is Some((ax, ay, aw, ah)) else {
    fail("missing Cell A")
  }
  grid_near(ax, 0.0)
  grid_near(ay, 0.0)
  grid_near(aw, 100.0)
  grid_near(ah, 50.0)

  inspect(sol.hidden.contains(9), content="true")

  guard sol.boxes.get(11) is Some((bx, by, bw, bh)) else {
    fail("missing Cell B")
  }
  grid_near(bx, 120.0)
  grid_near(by, 0.0)
  grid_near(bw, 100.0)
  grid_near(bh, 50.0)

  guard sol.boxes.get(13) is Some((px, py, pw, ph)) else { fail("missing Abs") }
  grid_near(px, 5.0)
  grid_near(py, 7.0)
  grid_near(pw, 30.0)
  grid_near(ph, 20.0)
}

///|
test "extreme untrusted grid placement stays bounded and emits LayoutGrid warning" {
  let objects = [
    rig_board(200.0, 100.0),
    rig_item(0U, width=200.0, height=100.0, style=2U),
    rig_obj(420, [(5, Uint(1U)), (1059, Uint(1U))]),
    rig_grid_track(1U, 1U, 100.0),
    rig_item(1U, style=5U),
    rig_layout_style(4U, width_scale=1U, height_scale=1U),
    rig_obj(1068, [
      (5, Uint(4U)),
      (1047, Uint(2000000U)), // ZigZag +1000000
      (1049, Uint(99999U)),
    ]),
  ]
  let warnings : Set[String] = Set([])
  validate_layout_warnings(objects, warnings)
  inspect(warnings.contains("LayoutGrid"), content="true")

  let f = grid_frame(objects)
  let sol = f.solve_layout(200.0, 100.0, [], Map([]))
  guard sol.boxes.get(4) is Some((cx, cy, cw, ch)) else { fail("missing Cell") }
  inspect(
    cx.is_finite() && cy.is_finite() && cw.is_finite() && ch.is_finite(),
    content="true",
  )
}

///|
test "grid placement cursor, negative implicit columns and RTL mirroring" {
  // 2 explicit 60px columns + 35px autoColumns; 1 explicit 40px row + 25px autoRows.
  // Item 1: explicit col=-3 (implicit col -1, width 35), auto row -> (0, 0, 35, 40)
  // Item 2: explicit col=2 (explicit col 1, x=35+60=95), auto row -> (95, 0, 60, 40)
  // Item 3: auto -> cursor is at (col=1, row=0) which is occupied, wraps to next row (0, 40, 35, 25)
  let f = grid_frame([
    rig_board(200.0, 100.0),
    rig_item(0U, width=200.0, height=100.0, style=2U),
    rig_obj(420, [(5, Uint(1U)), (1059, Uint(1U))]),
    rig_grid_track(1U, 1U, 60.0),
    rig_grid_track(1U, 1U, 60.0),
    rig_grid_track(1U, 1U, 35.0, collection=2U),
    rig_grid_track(1U, 1U, 40.0, collection=1U),
    rig_grid_track(1U, 1U, 25.0, collection=3U),
    // 8: Item 1 at col=-3 (ZigZag 5)
    rig_item(1U, style=9U),
    rig_layout_style(8U, width_scale=1U, height_scale=1U),
    rig_obj(1068, [(5, Uint(8U)), (1047, Uint(5U))]),
    // 11: Item 2 at col=2 (ZigZag 4)
    rig_item(1U, style=12U),
    rig_layout_style(11U, width_scale=1U, height_scale=1U),
    rig_obj(1068, [(5, Uint(11U)), (1047, Uint(4U))]),
    // 14: Item 3 auto
    rig_item(1U, style=15U),
    rig_layout_style(14U, width_scale=1U, height_scale=1U),
  ])
  let sol = f.solve_layout(200.0, 100.0, [], Map([]))
  guard sol.boxes.get(8) is Some((x1, y1, w1, h1)) else { fail("missing 8") }
  grid_near(x1, 0.0)
  grid_near(y1, 0.0)
  grid_near(w1, 35.0)
  grid_near(h1, 40.0)
  guard sol.boxes.get(11) is Some((x2, y2, w2, h2)) else { fail("missing 11") }
  grid_near(x2, 95.0)
  grid_near(y2, 0.0)
  grid_near(w2, 60.0)
  grid_near(h2, 40.0)
  guard sol.boxes.get(14) is Some((x3, y3, w3, h3)) else { fail("missing 14") }
  grid_near(x3, 0.0)
  grid_near(y3, 40.0)
  grid_near(w3, 35.0)
  grid_near(h3, 25.0)

  // RTL mirrors the entire grid horizontally: Item 1 (w=35 at logical x=0) -> x = 200 - 35 = 165.
  f.pose[(2, 599)] = @rive.Uint(2U)
  let rtl = f.solve_layout(200.0, 100.0, [], Map([]))
  guard rtl.boxes.get(8) is Some((rx1, _, rw1, _)) else {
    fail("missing rtl 8")
  }
  grid_near(rx1, 165.0)
  grid_near(rw1, 35.0)
}

///|
test "grid track sizing: minmax growth, fr < 1, span-auto and warning bounds" {
  // 1. minmax-limit: [minmax(20, 180), minmax(40, 120)] in 200 -> [90, 110]
  let f_lim = grid_frame([
    rig_board(200.0, 80.0),
    rig_item(0U, width=200.0, height=80.0, style=2U),
    rig_obj(420, [(5, Uint(1U)), (1059, Uint(1U))]),
    rig_obj(1058, [
      (5, Uint(1U)),
      (1062, Uint(1U)),
      (1063, Float32(20.0)),
      (1064, Uint(2U)),
      (1065, Float32(180.0)),
    ]),
    rig_obj(1058, [
      (5, Uint(1U)),
      (1062, Uint(1U)),
      (1063, Float32(40.0)),
      (1064, Uint(2U)),
      (1065, Float32(120.0)),
    ]),
    rig_item(1U, style=6U),
    rig_layout_style(5U, width_scale=1U, height_scale=1U),
    rig_item(1U, style=8U),
    rig_layout_style(7U, width_scale=1U, height_scale=1U),
  ])
  let s_lim = f_lim.solve_layout(200.0, 80.0, [], Map([]))
  guard s_lim.boxes.get(5) is Some((_, _, w0, _)) else { fail("missing 5") }
  guard s_lim.boxes.get(7) is Some((x1, _, w1, _)) else { fail("missing 7") }
  grid_near(w0, 90.0)
  grid_near(x1, 90.0)
  grid_near(w1, 110.0)

  // 2. tight fr < 1: [0.5fr, 0.25fr] in 200 -> [100, 50]
  let f_fr = grid_frame([
    rig_board(200.0, 80.0),
    rig_item(0U, width=200.0, height=80.0, style=2U),
    rig_obj(420, [(5, Uint(1U)), (1059, Uint(1U))]),
    rig_grid_track(1U, 3U, 0.5),
    rig_grid_track(1U, 3U, 0.25),
    rig_item(1U, style=6U),
    rig_layout_style(5U, width_scale=1U, height_scale=1U),
    rig_item(1U, style=8U),
    rig_layout_style(7U, width_scale=1U, height_scale=1U),
  ])
  let s_fr = f_fr.solve_layout(200.0, 80.0, [], Map([]))
  guard s_fr.boxes.get(5) is Some((_, _, fw0, _)) else { fail("missing 5") }
  guard s_fr.boxes.get(7) is Some((fx1, _, fw1, _)) else { fail("missing 7") }
  grid_near(fw0, 100.0)
  grid_near(fx1, 100.0)
  grid_near(fw1, 50.0)

  // 3. span-auto: 120px item spanning 2 auto cols -> 60px each
  let f_span = grid_frame([
    rig_board(200.0, 160.0),
    rig_item(0U, width=200.0, height=160.0, style=2U),
    rig_obj(420, [(5, Uint(1U)), (1059, Uint(1U))]),
    rig_obj(1058, [(5, Uint(1U)), (1062, Uint(0U))]),
    rig_obj(1058, [(5, Uint(1U)), (1062, Uint(0U))]),
    rig_grid_track(1U, 1U, 80.0, collection=1U),
    rig_grid_track(1U, 1U, 80.0, collection=1U),
    rig_item(1U, width=120.0, height=80.0, style=8U),
    rig_obj(420, [(5, Uint(7U))]),
    rig_obj(1068, [(5, Uint(7U)), (1049, Uint(2U))]),
    rig_item(1U, style=11U),
    rig_layout_style(10U, width_scale=1U, height_scale=1U),
  ])
  let s_span = f_span.solve_layout(200.0, 160.0, [], Map([]))
  guard s_span.boxes.get(10) is Some((_, sy, sw, _)) else { fail("missing 10") }
  grid_near(sy, 80.0)
  grid_near(sw, 60.0)

  // 4. Warning bounds: 0xFFFFFFFFU span and 257 tracks in one collection
  let w_u32 : Set[String] = Set([])
  validate_layout_warnings(
    [rig_obj(1068, [(5, Uint(1U)), (1049, Uint(0xFFFF_FFFFU))])],
    w_u32,
  )
  inspect(w_u32.contains("LayoutGrid"), content="true")

  let many : Array[@rive.RivObject] = []
  for _ in 0..<257 {
    many.push(rig_grid_track(1U, 1U, 10.0, collection=0U))
  }
  let w_many : Set[String] = Set([])
  validate_layout_warnings(many, w_many)
  inspect(w_many.contains("LayoutGrid"), content="true")
}
