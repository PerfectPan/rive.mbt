///|
fn feather_values(fx : FeatherDraw) -> (Double, Double, Double, Bool, Bool) {
  (fx.strength, fx.offset_x, fx.offset_y, fx.inner, fx.local_offset)
}

///|
fn feather_shape() -> Array[@rive.RivObject] {
  [
    wb_obj(1, [(7, @rive.Float32(100)), (8, @rive.Float32(100))]),
    wb_obj(3, [(5, @rive.Uint(0U)), (16, @rive.Float32(4))]),
    wb_obj(7, [
      (5, @rive.Uint(1U)),
      (20, @rive.Float32(10)),
      (21, @rive.Float32(10)),
    ]),
    wb_obj(20, [(5, @rive.Uint(1U))]),
    wb_obj(18, [(5, @rive.Uint(3U))]),
    wb_obj(533, [(5, @rive.Uint(3U))]),
    wb_obj(24, [(5, @rive.Uint(1U)), (47, @rive.Float32(2))]),
    wb_obj(18, [(5, @rive.Uint(6U))]),
    wb_obj(533, [
      (5, @rive.Uint(6U)),
      (752, @rive.Flag(true)),
      (749, @rive.Float32(30)),
    ]),
  ]
}

///|
fn feather_draw_at(f : Frame, placement : Matrix) -> Draw {
  f.draw_with(1, placement, 1, [], false, {}, f.compute_collapsed()).unwrap()
}

///|
test "the last feather under a paint supplies its animated values" {
  let objects = feather_shape()
  objects[5].props[749] = @rive.Float32(55)
  objects.push(wb_obj(533, [(5, @rive.Uint(3U))]))
  let f = txt_frame(objects)
  let get = fn() {
    feather_draw_at(f, identity()).paints
    .filter_map(p => p.feather)
    .map(feather_values)
  }
  // Even with the inner flag set, a stroke has no interior.
  assert_eq(get(), [
    (12.0, 0.0, 0.0, false, false),
    (30.0, 0.0, 0.0, false, false),
  ])
  f.pose[(9, 749)] = @rive.Float32(-1)
  f.pose[(9, 750)] = @rive.Float32(2.5)
  f.pose[(9, 751)] = @rive.Float32(-1)
  f.pose[(9, 752)] = @rive.Flag(true)
  f.pose[(9, 748)] = @rive.Uint(1U)
  f.pose[(8, 750)] = @rive.Float32(6)
  assert_eq(get(), [
    (0.0, 2.5, -1.0, true, true),
    (30.0, 6.0, 0.0, false, false),
  ])
  f.pose[(9, 748)] = @rive.Uint(7U)
  assert_eq(get(), [(30.0, 6.0, 0.0, false, false)])
}

///|
test "the parent placement changes world directions once, leaving local offsets and geometry alone" {
  let f = txt_frame(feather_shape())
  for id in [5, 8] {
    f.pose[(id, 750)] = @rive.Float32(10)
    f.pose[(id, 751)] = @rive.Float32(4)
  }
  f.pose[(5, 748)] = @rive.Uint(1U)
  let placement = { a: 2.0, b: 1.0, c: 0.0, d: 3.0, x: 100.0, y: -20.0, }
  let own = feather_draw_at(f, identity())
  let nested = feather_draw_at(f, placement)
  assert_eq(nested.paints.filter_map(p => p.feather).map(feather_values), [
    (12.0, 10.0, 4.0, false, true),
    (30.0, 20.0, 22.0, false, false),
  ])
  assert_eq(nested.transform.a, own.transform.a * 2)
  assert_eq(nested.transform.d, own.transform.d * 3)
  assert_eq(nested.paths[0].segments, own.paths[0].segments)
  assert_eq(
    feather_draw_at(f, identity()).paints[1].feather.unwrap().offset_x,
    10,
  )
}

///|
test "glyph, background and decoration preserve shared offsets across draws" {
  let f = txt_frame([
    wb_obj(1, [(7, @rive.Float32(200)), (8, @rive.Float32(100))]),
    wb_obj(134, [(5, @rive.Uint(0U))]),
    wb_obj(137, [(5, @rive.Uint(1U)), (274, @rive.Float32(20))]),
    wb_obj(20, [(5, @rive.Uint(2U))]),
    wb_obj(18, [(5, @rive.Uint(3U))]),
    wb_obj(533, [
      (5, @rive.Uint(3U)),
      (750, @rive.Float32(3)),
      (751, @rive.Float32(4)),
    ]),
    wb_obj(1069, [(5, @rive.Uint(2U))]),
    wb_obj(20, [(5, @rive.Uint(6U))]),
    wb_obj(18, [(5, @rive.Uint(7U))]),
    wb_obj(533, [
      (5, @rive.Uint(7U)),
      (748, @rive.Uint(1U)),
      (750, @rive.Float32(2)),
    ]),
    wb_obj(207, [(5, @rive.Uint(2U))]),
    wb_obj(20, [(5, @rive.Uint(10U))]),
    wb_obj(18, [(5, @rive.Uint(11U))]),
    wb_obj(533, [(5, @rive.Uint(11U)), (750, @rive.Float32(-1))]),
    wb_obj(135, [
      (5, @rive.Uint(1U)),
      (272, @rive.Uint(2U)),
      (268, @rive.Text("Hi")),
    ]),
  ])
  let style = f.resolve_text_style(2, 1)
  f.styled_runs[1] = [{ text: "Hi", style, key: 2, run_id: 14, }]
  fn inspect(placement : Matrix) -> Array[Double] {
    let text = f.text_draw_with(1, placement, 1, [], true, {}).unwrap().text.unwrap()
    let entry = text.styles[0]
    let glyph = entry.paints[0].feather.unwrap()
    [
      glyph.offset_x,
      glyph.offset_y,
      entry.background.unwrap().paints[0].feather.unwrap().offset_x,
      entry.decorations[0].paints[0].feather.unwrap().offset_x,
    ]
  }
  let nested = { a: 2.0, b: 0.0, c: 0.0, d: 3.0, x: 100.0, y: 50.0, }
  assert_eq(inspect(nested), [6.0, 12.0, 2.0, -2.0])
  assert_eq(inspect(identity()), [3.0, 4.0, 2.0, -1.0])
  assert_eq(style.paints[0].feather.unwrap().offset_x, 3)
}

///|
test "text input glyphs, cursor and selected range use the same world offset" {
  let objs = make_text_input_frame("input", multiline=false).objects.copy()
  for parent in [4U, 7U, 10U] {
    objs.push(wb_obj(533, [(5, @rive.Uint(parent)), (750, @rive.Float32(3))]))
  }
  let f = txt_frame(objs)
  let state = build_text_input_states(f).get(1).unwrap()
  state.on_focus(f, 1, false)
  let placement = { a: 0.0, b: 2.0, c: -2.0, d: 0.0, x: 50.0, y: 20.0, }
  for selected in [false, true] {
    if selected {
      assert_true(state.handle_key(f, 1, 65, 2, true, 0.0, system_modifier=2))
    }
    let out : Array[Draw] = []
    f.text_input_draws(
      1,
      Some(state),
      placement,
      1,
      [],
      true,
      {},
      f.compute_collapsed(),
      empty_layout_solution(),
      out,
    )
    assert_eq(out.length(), 2)
    for item in out {
      let paints = match item.text {
        Some(text) => text.styles[0].paints
        None => item.paints
      }
      assert_eq(
        paints[0].feather.map(feather_values),
        Some((12.0, 0.0, 6.0, false, false)),
      )
    }
  }
}

///|
test "an invalid parent or space independently retains the feather diagnostic" {
  let objects = feather_shape()
  let valid = load(invalid_encode(objects))
  assert_false(valid.info.boards[0].warnings.contains("Feather"))
  for
    replacement in [
      wb_obj(533, [(5, @rive.Uint(1U))]),
      wb_obj(533, [(5, @rive.Uint(3U)), (748, @rive.Uint(7U))]),
    ] {
    objects[5] = replacement
    let broken = load(invalid_encode(objects))
    assert_true(broken.info.boards[0].warnings.contains("Feather"))
    let paints = broken.play().picture().draws[0].paints
    assert_true(paints[0].feather is None)
    assert_eq(paints[1].feather.unwrap().strength, 30)
  }
}
