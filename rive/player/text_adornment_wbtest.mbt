///|
test "text paints follow style order and ignore unused glyph paint after edits" {
  let f = txt_frame([
    txt_obj(1, [(7, @rive.Float32(300.0)), (8, @rive.Float32(200.0))]),
    txt_obj(134, [
      (5, @rive.Uint(0U)),
      (18, @rive.Float32(0.5)),
      (23, @rive.Uint(24U)),
    ]),
    txt_obj(137, [(5, @rive.Uint(1U)), (274, @rive.Float32(20.0))]),
    txt_obj(1069, [(5, @rive.Uint(2U)), (1071, @rive.Float32(12.0))]),
    txt_obj(20, [(5, @rive.Uint(3U))]),
    txt_obj(18, [(5, @rive.Uint(4U)), (37, @rive.Color(0xFFFF0000U))]),
    txt_obj(1069, [(5, @rive.Uint(2U)), (1071, @rive.Float32(8.0))]),
    txt_obj(20, [(5, @rive.Uint(6U))]),
    txt_obj(18, [
      (5, @rive.Uint(7U)),
      (37, @rive.Color(0xFF00FF00U)),
      (46, @rive.Float32(0.8)),
    ]),
    txt_obj(24, [
      (5, @rive.Uint(6U)),
      (47, @rive.Float32(2.0)),
      (747, @rive.Uint(14U)), // explicit screen override
    ]),
    txt_obj(18, [(5, @rive.Uint(9U)), (37, @rive.Color(0xFFFF00FFU))]),
    txt_obj(207, [(5, @rive.Uint(2U)), (1151, @rive.Float32(1.0))]),
    txt_obj(20, [(5, @rive.Uint(11U))]),
    txt_obj(18, [(5, @rive.Uint(12U)), (37, @rive.Color(0xFF0000FFU))]),
    txt_obj(207, [
      (5, @rive.Uint(2U)),
      (1149, @rive.Uint(1U)),
      (1150, @rive.Float32(2.0)),
    ]),
    txt_obj(20, [(5, @rive.Uint(14U))]),
    txt_obj(18, [(5, @rive.Uint(15U)), (37, @rive.Color(0xFFFF0000U))]),
    txt_obj(137, [(5, @rive.Uint(1U)), (274, @rive.Float32(16.0))]),
    txt_obj(20, [(5, @rive.Uint(17U))]),
    txt_obj(18, [(5, @rive.Uint(18U)), (37, @rive.Color(0xFF111111U))]),
    txt_obj(135, [
      (5, @rive.Uint(1U)),
      (272, @rive.Uint(17U)),
      (268, @rive.Text("Plain ")),
    ]),
    txt_obj(135, [
      (5, @rive.Uint(1U)),
      (272, @rive.Uint(2U)),
      (268, @rive.Text("Adorned")),
    ]),
  ])

  guard f.text_draw_with(1, identity(), 1.0, [], true, {}) is Some(draw) else {
    fail("expected TextDraw")
  }
  guard draw.text is Some(td) else { fail("expected draw.text") }
  assert_eq(td.styles.length(), 2)
  assert_eq(td.styles[0].id, 2)
  assert_eq(td.styles[1].id, 17)
  assert_eq(td.paragraphs[0].lines[0].segments[0].style, 1)
  assert_eq(td.paragraphs[0].lines[0].segments[1].style, 0)

  let s0 = td.styles[0]
  assert_eq(s0.paints.length(), 0)
  guard s0.background is Some(bg) else { fail("expected background") }
  assert_eq(bg.corner_radius, 8.0)
  assert_eq(bg.paints.length(), 2)
  assert_eq(bg.paints[0].blend, 24)
  assert_eq(bg.paints[0].opacity, 0.8)
  assert_eq(bg.paints[0].stops[0].argb, 0xff00ff00U)
  assert_eq(bg.paints[1].blend, 14)
  assert_eq(bg.paints[1].width, 2.0)
  assert_eq(s0.decorations.length(), 2)
  assert_eq(s0.decorations[0].kind, 0)
  assert_eq(s0.decorations[0].thickness, -1.0)
  assert_eq(s0.decorations[0].offset, 1.0)
  assert_eq(s0.decorations[1].kind, 1)
  assert_eq(s0.decorations[1].thickness, 2.0)
  assert_eq(s0.decorations[1].offset, 0.0)

  assert_true(td.styles[1].background is None)
  assert_true(td.styles[1].decorations.is_empty())

  f.pose[(6, 1071)] = @rive.Float32(-4.0)
  f.pose[(11, 1149)] = @rive.Uint(1U)
  f.pose[(11, 1151)] = @rive.Float32(3.5)
  f.pose[(14, 1150)] = @rive.Float32(0.0)
  guard f.text_draw_with(1, identity(), 1.0, [], true, {}) is Some(updated) &&
    updated.text is Some(td2) else {
    fail("expected updated TextDraw")
  }
  guard td2.styles[0].background is Some(bg2) else {
    fail("expected updated background")
  }
  assert_eq(bg2.corner_radius, 0.0)
  assert_eq(td2.styles[0].decorations.length(), 1)
  assert_eq(td2.styles[0].decorations[0].kind, 1)
  assert_eq(td2.styles[0].decorations[0].offset, 3.5)

  f.text_overrides[20] = ""
  f.pose[(7, 41)] = @rive.Flag(false)
  f.pose[(9, 41)] = @rive.Flag(false)
  f.pose[(11, 1150)] = @rive.Float32(0.0)
  assert_true(f.text_draw_with(1, identity(), 1.0, [], true, {}) is None)
}

///|
test "invalid style parents and unsupported effects keep distinct warnings" {
  let valid = board_from(
    [
      txt_obj(1, [(7, @rive.Float32(200.0)), (8, @rive.Float32(100.0))]),
      txt_obj(134, [(5, @rive.Uint(0U))]),
      txt_obj(137, [(5, @rive.Uint(1U)), (274, @rive.Float32(16.0))]),
      txt_obj(1069, [(5, @rive.Uint(2U)), (1071, @rive.Float32(4.0))]),
      txt_obj(20, [(5, @rive.Uint(3U))]),
      txt_obj(18, [(5, @rive.Uint(4U)), (37, @rive.Color(0xFF00FF00U))]),
      txt_obj(207, [
        (5, @rive.Uint(2U)),
        (1149, @rive.Uint(1U)),
        (1150, @rive.Float32(2.0)),
      ]),
      txt_obj(20, [(5, @rive.Uint(6U))]),
      txt_obj(18, [(5, @rive.Uint(7U)), (37, @rive.Color(0xFFFF0000U))]),
    ],
    [],
  )
  assert_true(valid.info.warnings.is_empty())

  let invalid = board_from(
    [
      txt_obj(1, [(7, @rive.Float32(200.0)), (8, @rive.Float32(100.0))]),
      txt_obj(134, [(5, @rive.Uint(0U))]),
      txt_obj(573, [(5, @rive.Uint(1U))]),
      txt_obj(1069, [(5, @rive.Uint(2U))]),
      txt_obj(137, [(5, @rive.Uint(1U))]),
      txt_obj(207, [(5, @rive.Uint(4U)), (1149, @rive.Uint(5U))]),
      txt_obj(1069, [(5, @rive.Uint(4U))]),
      txt_obj(24, [(5, @rive.Uint(6U)), (47, @rive.Float32(1.0))]),
      txt_obj(506, [(5, @rive.Uint(7U))]),
      txt_obj(507, [(5, @rive.Uint(8U)), (692, @rive.Float32(3.0))]),
      txt_obj(20, [(5, @rive.Uint(6U))]),
      txt_obj(47, [(5, @rive.Uint(10U)), (117, @rive.Uint(1U))]),
    ],
    [],
  )
  assert_true(invalid.info.warnings.contains("TextStyleBackground"))
  assert_true(invalid.info.warnings.contains("TextStyleDecoration"))
  assert_true(invalid.info.warnings.contains("DashPath"))
  assert_true(invalid.info.warnings.contains("TrimPath"))
}
