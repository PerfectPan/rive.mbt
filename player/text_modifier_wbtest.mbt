///|
test "text modifiers report animated groups, eased ranges and the characters of a bound run" {
  let f = txt_frame([
    txt_obj(1, [(7, @rive.Float32(300.0)), (8, @rive.Float32(200.0))]),
    txt_obj(134, [(5, @rive.Uint(0U))]),
    txt_obj(137, [(5, @rive.Uint(1U)), (274, @rive.Float32(20.0))]),
    txt_obj(135, [
      (5, @rive.Uint(1U)),
      (272, @rive.Uint(2U)),
      (268, @rive.Text("ab")),
    ]),
    txt_obj(135, [
      (5, @rive.Uint(1U)),
      (272, @rive.Uint(2U)),
      (268, @rive.Text("\r\n")),
    ]),
    txt_obj(135, [
      (5, @rive.Uint(1U)),
      (272, @rive.Uint(2U)),
      (268, @rive.Text("e🇺🇳")),
    ]),
    txt_obj(159, [
      (5, @rive.Uint(1U)),
      (335, @rive.Uint(127U)),
      (322, @rive.Float32(3.0)),
      (323, @rive.Float32(-4.0)),
      (332, @rive.Float32(0.5)),
      (330, @rive.Float32(2.0)),
      (331, @rive.Float32(0.5)),
      (328, @rive.Float32(6.0)),
      (329, @rive.Float32(7.0)),
      (324, @rive.Float32(0.25)),
    ]),
    txt_obj(158, [
      (5, @rive.Uint(6U)),
      (316, @rive.Uint(3U)),
      (325, @rive.Uint(1U)),
      (326, @rive.Uint(5U)),
      (333, @rive.Uint(1U)),
      (327, @rive.Float32(1.0)),
      (336, @rive.Float32(2.0)),
      (317, @rive.Float32(1.5)),
      (318, @rive.Float32(1.75)),
      (334, @rive.Float32(0.5)),
      (319, @rive.Float32(-0.25)),
      (378, @rive.Uint(5U)),
    ]),
    txt_obj(163, [
      (5, @rive.Uint(7U)),
      (337, @rive.Float32(0.1)),
      (338, @rive.Float32(0.2)),
      (339, @rive.Float32(0.3)),
      (340, @rive.Float32(0.4)),
    ]),
    // An empty group has neither flags nor modifier children.
    txt_obj(159, [(5, @rive.Uint(1U))]),
    // A follow-path modifier without a target moves nothing, but upstream still
    // takes its group's translation out.
    txt_obj(159, [(5, @rive.Uint(1U)), (335, @rive.Uint(4U))]),
    txt_obj(158, [(5, @rive.Uint(10U))]),
    txt_obj(547, [(5, @rive.Uint(10U))]),
    // An opacity group without a range hides every character upstream.
    txt_obj(159, [(5, @rive.Uint(1U)), (335, @rive.Uint(32U))]),
    // A group under a style is not this text's.
    txt_obj(159, [(5, @rive.Uint(2U)), (335, @rive.Uint(4U))]),
    txt_obj(20, [(5, @rive.Uint(2U))]),
    txt_obj(18, [(5, @rive.Uint(15U)), (37, @rive.Color(0xFF000000U))]),
  ])

  fn modifiers_of(f : Frame) -> TextModifiersDraw raise {
    guard f.text_draw_with(1, identity(), 1.0, [], true, {}) is Some(draw) &&
      draw.text is Some(td) &&
      td.modifiers is Some(modifiers) else {
      fail("expected text modifiers")
    }
    modifiers
  }

  let modifiers = modifiers_of(f)
  // "ab" then CRLF: the second line begins after both separators.
  inspect(modifiers.line_breaks.length(), content="2")
  assert_eq(modifiers.line_breaks[0], 0)
  assert_eq(modifiers.line_breaks[1], 2)
  inspect(modifiers.groups.length(), content="3")
  let group = modifiers.groups[0]
  inspect(group.id, content="6")
  inspect(group.flags, content="127")
  assert_eq(group.x, 3.0)
  assert_eq(group.y, -4.0)
  assert_eq(group.rotation, 0.5)
  assert_eq(group.scale_x, 2.0)
  assert_eq(group.scale_y, 0.5)
  assert_eq(group.origin_x, 6.0)
  assert_eq(group.origin_y, 7.0)
  assert_eq(group.opacity, 0.25)
  inspect(group.ranges.length(), content="1")
  let range = group.ranges[0]
  inspect(range.units, content="3")
  inspect(range.measure, content="1")
  inspect(range.mode, content="5")
  assert_true(range.clamp)
  assert_eq(range.modify_from, 1.0)
  assert_eq(range.modify_to, 2.0)
  assert_eq(range.falloff_from, 1.5)
  assert_eq(range.falloff_to, 1.75)
  assert_eq(range.strength, 0.5)
  assert_eq(range.offset, -0.25)
  // The bound run is "e" and a flag of two scalars, after "ab" and CRLF.
  inspect(range.run.length(), content="2")
  inspect(range.run[0], content="4")
  inspect(range.run[1], content="7")
  inspect(range.ease.length(), content="4")
  assert_eq(range.ease[2], 0.3)
  let pathless = modifiers.groups[1]
  inspect(pathless.id, content="10")
  inspect(pathless.flags, content="4")
  inspect(pathless.ranges.length(), content="1")
  guard pathless.follow is Some(follow) && follow.length() == 1 else {
    fail("expected one inert follow-path modifier")
  }
  assert_eq(follow[0].length, 0.0)
  inspect(follow[0].spans.length(), content="0")
  assert_true(group.follow is None)
  let bare = modifiers.groups[2]
  inspect(bare.id, content="13")
  inspect(bare.flags, content="32")
  inspect(bare.ranges.length(), content="0")
  assert_true(bare.follow is None)

  // Animation and bindings land in the pose.
  f.pose[(6, 323)] = @rive.Float32(9.0)
  f.pose[(7, 336)] = @rive.Float32(4.0)
  f.pose[(7, 325)] = @rive.Uint(0U)
  f.pose[(8, 340)] = @rive.Float32(0.9)
  let posed = modifiers_of(f)
  assert_eq(posed.groups[0].y, 9.0)
  assert_eq(posed.groups[0].flags, 127)
  inspect(posed.groups[0].ranges[0].measure, content="0")
  assert_eq(posed.groups[0].ranges[0].modify_to, 4.0)
  assert_eq(posed.groups[0].ranges[0].ease[3], 0.9)
  // A run edited to one character bounds its range to that character.
  f.text_overrides[5] = "x"
  let edited = modifiers_of(f)
  let span = edited.groups[0].ranges[0].run
  inspect(span.length(), content="2")
  inspect(span[0], content="4")
  inspect(span[1], content="5")
  // A group without flags reports no modifiers, unless it follows a path.
  f.pose[(6, 335)] = @rive.Uint(0U)
  f.pose[(10, 335)] = @rive.Uint(0U)
  f.pose[(13, 335)] = @rive.Uint(0U)
  guard f.text_draw_with(1, identity(), 1.0, [], true, {}) is Some(draw) &&
    draw.text is Some(td) &&
    td.modifiers is Some(left) else {
    fail("expected the follow-path group")
  }
  inspect(left.groups.length(), content="1")
  inspect(left.groups[0].id, content="10")
  inspect(left.groups[0].flags, content="0")
}

///|
test "misplaced modifiers, unreadable runs and trimmed glyph paints keep distinct warnings" {
  let board = board_from(
    [
      txt_obj(1, [(7, @rive.Float32(200.0)), (8, @rive.Float32(100.0))]),
      txt_obj(134, [(5, @rive.Uint(0U))]),
      txt_obj(137, [(5, @rive.Uint(1U)), (274, @rive.Float32(16.0))]),
      txt_obj(20, [(5, @rive.Uint(2U))]),
      txt_obj(18, [(5, @rive.Uint(3U)), (37, @rive.Color(0xFF000000U))]),
      txt_obj(47, [(5, @rive.Uint(3U)), (117, @rive.Uint(1U))]),
      txt_obj(24, [(5, @rive.Uint(2U)), (47, @rive.Float32(1.0))]),
      txt_obj(506, [(5, @rive.Uint(6U))]),
      txt_obj(159, [(5, @rive.Uint(1U)), (335, @rive.Uint(4U))]),
      txt_obj(158, [(5, @rive.Uint(8U)), (378, @rive.Uint(999U))]),
      txt_obj(158, [(5, @rive.Uint(1U))]),
      txt_obj(159, [(5, @rive.Uint(2U)), (335, @rive.Uint(4U))]),
      txt_obj(161, [(5, @rive.Uint(8U))]),
      txt_obj(135, [
        (5, @rive.Uint(1U)),
        (272, @rive.Uint(2U)),
        (268, @rive.Text("Text")),
      ]),
    ],
    [],
  )
  let warnings = board.info.warnings
  assert_true(warnings.contains("TextModifierRange"))
  assert_true(warnings.contains("TextModifierGroup"))
  assert_true(warnings.contains("TextShapeModifier"))
  assert_true(warnings.contains("TrimPath"))
  assert_false(warnings.contains("DashPath"))
  assert_eq(warnings.length(), 4)
}

///|
test "a variation-only group keeps ordered targets separate from style coordinates" {
  let width = @rive.Uint(test_tag("wdth"))
  let board = board_from(
    [
      txt_obj(1, [(7, @rive.Float32(200.0)), (8, @rive.Float32(100.0))]),
      txt_obj(134, [(5, @rive.Uint(0U))]),
      txt_obj(137, [(5, @rive.Uint(1U)), (279, @rive.Uint(0U))]),
      txt_obj(20, [(5, @rive.Uint(2U))]),
      txt_obj(18, [(5, @rive.Uint(3U)), (37, @rive.Color(0xFF000000U))]),
      txt_obj(135, [
        (5, @rive.Uint(1U)),
        (272, @rive.Uint(2U)),
        (268, @rive.Text("Wide")),
      ]),
      txt_obj(159, [(5, @rive.Uint(1U))]),
      txt_obj(158, [(5, @rive.Uint(6U))]),
      txt_obj(162, [
        (5, @rive.Uint(6U)),
        (320, width),
        (321, @rive.Float32(100.0)),
      ]),
      txt_obj(162, [
        (5, @rive.Uint(6U)),
        (320, width),
        (321, @rive.Float32(151.0)),
      ]),
      txt_obj(144, [
        (5, @rive.Uint(2U)),
        (289, width),
        (288, @rive.Float32(120.0)),
      ]),
    ],
    [],
  )
  assert_eq(board.info.warnings, [])
  let media = test_media(0, 700, [
    (
      test_tag("fvar"),
      variation_table([("wdth", 100 << 16), ("wght", 400 << 16)]),
    ),
  ])
  fn targets() -> Array[(String, Double)] raise {
    guard board.frame.text_draw_with(1, identity(), 1.0, [], true, {}, media~)
      is Some(draw) &&
      draw.text is Some(text) &&
      text.modifiers is Some({ groups: [group], .. }) &&
      group.variations is Some(axes) else {
      fail("missing width modifier")
    }
    assert_eq(group.id, 6)
    assert_eq(group.flags, 0)
    assert_eq(text.styles[0].axes.map(a => (a.tag, a.value)), [("wdth", 120.0)])
    axes.map(a => (a.tag, a.value))
  }
  assert_eq(targets(), [("wdth", 100.0), ("wdth", 151.0)])
  board.frame.pose[(8, 321)] = @rive.Float32(132.0)
  assert_eq(targets(), [("wdth", 132.0), ("wdth", 151.0)])
}

///|
test "variation targets require a valid axis tag and modifier group" {
  for
    (parent, tag) in [(0U, test_tag("wdth")), (2U, 0U), (2U, test_tag("w\\th"))] {
    let b = board_from(
      [
        txt_obj(1, []),
        txt_obj(134, [(5, @rive.Uint(0U))]),
        txt_obj(159, [(5, @rive.Uint(1U))]),
        txt_obj(162, [(5, @rive.Uint(parent)), (320, @rive.Uint(tag))]),
      ],
      [],
    )
    assert_eq(b.info.warnings, ["TextVariationModifier"])
  }
}
