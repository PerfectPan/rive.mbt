///|
fn make_text_input_frame(
  initial_text : String,
  multiline~ : Bool = true,
  obscured~ : Bool = false,
  max_chars~ : UInt32 = 0U,
  max_lines~ : UInt32 = 0U,
  select_all_on_focus~ : Bool = false,
) -> Frame {
  let ti_props : Map[Int32, @rive.RivValue] = Map([
    (5, @rive.Uint(0U)),
    (817, @rive.Text(initial_text)),
    (979, @rive.Flag(multiline)),
    (1095, @rive.Flag(obscured)),
    (1099, @rive.Flag(select_all_on_focus)),
  ])
  if max_chars > 0U {
    ti_props[489] = @rive.Uint(max_chars)
  }
  if max_lines > 0U {
    ti_props[490] = @rive.Uint(max_lines)
  }
  let objects : Array[@rive.RivObject] = [
    {
      kind: 1,
      props: Map([(7, @rive.Float32(400.0)), (8, @rive.Float32(200.0))]),
    },
    { kind: 569, props: ti_props, },
    {
      kind: 573,
      props: Map([(5, @rive.Uint(1U)), (274, @rive.Float32(20.0))]),
    },
    { kind: 572, props: Map([(5, @rive.Uint(1U))]), },
    { kind: 20, props: Map([(5, @rive.Uint(3U))]), },
    {
      kind: 18,
      props: Map([(5, @rive.Uint(4U)), (37, @rive.Color(0xFFFFFFFFU))]),
    },
    { kind: 574, props: Map([(5, @rive.Uint(1U))]), },
    { kind: 20, props: Map([(5, @rive.Uint(6U))]), },
    {
      kind: 18,
      props: Map([(5, @rive.Uint(7U)), (37, @rive.Color(0x800088FFU))]),
    },
    { kind: 571, props: Map([(5, @rive.Uint(1U))]), },
    { kind: 20, props: Map([(5, @rive.Uint(9U))]), },
    {
      kind: 18,
      props: Map([(5, @rive.Uint(10U)), (37, @rive.Color(0xFFFFAA00U))]),
    },
  ]
  let children : Array[Array[Int32]] = Array::makei(objects.length(), fn(_) {
    []
  })
  children[0].push(1)
  children[1].push(2)
  children[1].push(3)
  children[1].push(6)
  children[1].push(9)
  children[3].push(4)
  children[4].push(5)
  children[6].push(7)
  children[7].push(8)
  children[9].push(10)
  children[10].push(11)
  {
    objects,
    children,
    pose: {},
    text_overrides: {},
    template_once: {},
    styled_runs: {},
    eases: Map([]),
    triggers: TriggerChanges::new(),
    constraints: [],
    bone_ids: [],
    has_solo: false,
    layout_sizes_box: false,
    fit_resizes_box: false,
  }
}

///|
test "TextInputState preserves Unicode scalar boundaries and surrogate pairs" {
  let f = make_text_input_frame("", multiline=false)
  let st = build_text_input_states(f).get(1).unwrap()
  st.on_focus(f, 1, false)
  assert_true(st.apply_text(f, 1, "A🌙🐬汉", 0.0))
  assert_eq(f.str(1, 817, ""), "A🌙🐬汉")
  assert_eq(st.cursor_end, 4)

  // Move left over 汉 and 🐬 (one scalar step each, never splitting UTF-16).
  assert_true(st.handle_key(f, 1, 263, 0, true, 0.0))
  assert_true(st.handle_key(f, 1, 263, 0, true, 0.0))
  assert_eq(st.cursor_end, 2)
  assert_true(st.handle_key(f, 1, 259, 0, true, 0.0)) // Backspace removes 🌙
  assert_eq(f.str(1, 817, ""), "A🐬汉")
  assert_true(st.handle_key(f, 1, 261, 0, true, 0.0)) // Delete removes 🐬
  assert_eq(f.str(1, 817, ""), "A汉")
}

///|
test "TextInputState enforces maxCharacters, maxLines, and refused insert invariance" {
  let f = make_text_input_frame("a\nb", multiline=false, max_chars=3U)
  let st = build_text_input_states(f).get(1).unwrap()
  st.on_focus(f, 1, false)
  // Refused insert on a full single-line input leaves the raw source newline untouched.
  assert_true(st.apply_text(f, 1, "x", 0.0))
  assert_eq(f.str(1, 817, ""), "a\nb")

  let mf = make_text_input_frame("", multiline=true, max_chars=5U, max_lines=2U)
  let mst = build_text_input_states(mf).get(1).unwrap()
  mst.on_focus(mf, 1, false)
  assert_true(mst.apply_text(mf, 1, "abcdef", 0.0))
  assert_eq(mf.str(1, 817, ""), "abcde")
  // Backspace twice -> "abc", Enter -> "abc\n", second Enter refused by maxLines=2.
  assert_true(mst.handle_key(mf, 1, 259, 0, true, 0.0))
  assert_true(mst.handle_key(mf, 1, 259, 0, true, 0.0))
  assert_true(mst.handle_key(mf, 1, 257, 0, true, 0.0))
  assert_eq(mf.str(1, 817, ""), "abc\n")
  assert_true(mst.handle_key(mf, 1, 257, 0, true, 0.0))
  assert_eq(mf.str(1, 817, ""), "abc\n")
}

///|
test "TextInputState supports word/subword boundaries, undo/redo, and obscured privacy" {
  let f = make_text_input_frame("oneTwo three", multiline=true)
  let st = build_text_input_states(f).get(1).unwrap()
  st.on_focus(f, 1, false)
  assert_true(st.handle_key(f, 1, 268, 0, true, 0.0)) // Home -> 0
  assert_true(st.handle_key(f, 1, 262, 4, true, 0.0)) // Alt+Right -> word end "oneTwo" (6)
  assert_eq(st.cursor_end, 6)
  assert_true(st.handle_key(f, 1, 268, 0, true, 0.0)) // Home -> 0
  assert_true(st.handle_key(f, 1, 262, 6, true, 0.0)) // Alt+Ctrl+Right -> subword "one" (3)
  assert_eq(st.cursor_end, 3)

  // Undo/Redo & Select-All follow system_modifier: default Meta(8) leaves Ctrl(2) unhandled.
  assert_true(st.apply_text(f, 1, "!", 0.0))
  assert_eq(f.str(1, 817, ""), "one!Two three")
  assert_false(st.handle_key(f, 1, 90, 2, true, 0.0)) // Ctrl+Z ignored under Meta(8)
  assert_false(st.handle_key(f, 1, 65, 2, true, 0.0)) // Ctrl+A ignored under Meta(8)
  assert_true(st.handle_key(f, 1, 90, 8, true, 0.0)) // Meta+Z undo
  assert_eq(f.str(1, 817, ""), "oneTwo three")
  assert_true(st.handle_key(f, 1, 90, 9, true, 0.0)) // Meta+Shift+Z redo
  assert_eq(f.str(1, 817, ""), "one!Two three")
  // Under Windows system_modifier=2, Ctrl triggers undo/redo/selectAll while Meta is left alone.
  assert_false(st.handle_key(f, 1, 65, 8, true, 0.0, system_modifier=2))
  assert_true(st.handle_key(f, 1, 90, 2, true, 0.0, system_modifier=2)) // Ctrl+Z undo
  assert_eq(f.str(1, 817, ""), "oneTwo three")
  assert_true(st.handle_key(f, 1, 90, 3, true, 0.0, system_modifier=2)) // Ctrl+Shift+Z redo
  assert_eq(f.str(1, 817, ""), "one!Two three")
  assert_true(st.handle_key(f, 1, 65, 2, true, 0.0, system_modifier=2)) // Ctrl+A selectAll
  assert_eq(st.first(), 0)
  assert_eq(st.last(), st.len())

  // Obscured field hides plaintext in draws and collapses word movement into one bullet run.
  let pf = make_text_input_frame("ab cd", multiline=false, obscured=true)
  let pst = build_text_input_states(pf).get(1).unwrap()
  pst.on_focus(pf, 1, false)
  assert_true(pst.handle_key(pf, 1, 268, 0, true, 0.0))
  assert_true(pst.handle_key(pf, 1, 262, 4, true, 0.0)) // Alt+Right skips all 5 bullets at once
  assert_eq(pst.cursor_end, 5)
  let draws : Array[Draw] = []
  pf.text_input_draws(
    1,
    Some(pst),
    identity(),
    1.0,
    [],
    true,
    Map([]),
    Array::make(pf.objects.length(), false),
    empty_layout_solution(),
    draws,
  )
  let mut saw_bullets = false
  for d in draws {
    if d.text is Some(td) {
      for para in td.paragraphs {
        for ln in para.lines {
          for seg in ln.segments {
            assert_eq(seg.text, "•••••")
            saw_bullets = true
          }
        }
      }
    }
  }
  assert_true(saw_bullets)
}

///|
test "TextInputState bounds oversized buffers and multi-phase cursor blink" {
  let f = make_text_input_frame("", multiline=false)
  let st = build_text_input_states(f).get(1).unwrap()
  st.on_focus(f, 1, false)
  assert_true(st.is_cursor_visible())
  st.advance_blink(1.0) // 2 phases -> visible
  assert_true(st.is_cursor_visible())
  st.advance_blink(1.5) // 3 phases -> hidden
  assert_false(st.is_cursor_visible())
  st.advance_blink(0.3)
  assert_false(st.is_cursor_visible())
  st.advance_blink(0.2)
  assert_true(st.is_cursor_visible())

  // Huge host paste is clamped to MAX_TEXT_INPUT_CODEPOINTS without panicking.
  let chunk = String::make(2048, 'a')
  for _ in 0..<40 {
    ignore(st.apply_text(f, 1, chunk, 0.0))
  }
  assert_eq(st.len(), MAX_TEXT_INPUT_CODEPOINTS)
  assert_true(st.undo_stack.length() <= MAX_TEXT_INPUT_UNDO)
  let mut undo_chars = 0
  for snap in st.undo_stack {
    undo_chars += snap.text.length()
  }
  assert_true(undo_chars <= MAX_TEXT_INPUT_UNDO_CHARS)
}
