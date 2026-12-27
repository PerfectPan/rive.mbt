///|
test "the standalone package exposes the tuner example" {
  let data = @hex.decode(radio)
  assert_true(first_frame(data, 0, 0).draws.length() > 0)
  let pic = tune(data)
  assert_eq(pic.contributions.length(), 3)
  assert_eq(pic.contributions[0].weight, 0.5)
  assert_eq(pic.contributions[1].weight, 0.5)
}

///|
test "an external player toggles the upstream lamp at artboard coordinates" {
  let m = @player.load(@hex.decode(light_switch))
  let instance = m.play(machine=0)
  assert_eq(instance.picture().inputs[0], 1.0)
  for expected in [0.0, 1.0] {
    ignore(instance.pointer_down(150.0, 258.0))
    ignore(instance.pointer_up(150.0, 258.0))
    instance.advance(0.25)
    assert_eq(instance.picture().inputs[0], expected)
    assert_eq(instance.input_values()[0], expected)
  }
}

///|
test "a bound Solo keeps its selected page inside the parent layout" {
  let m = @player.load(@hex.decode(solo_nested_layout_switch))
  let instance = m.play(machine=0)
  for index in [0.0, 1.0, 0.0] {
    instance.vm_set_number("index", index)
    instance.advance(0.016)
    let page = instance.picture()
    assert_eq(page.draws.length(), 1)
    let panes = page.layouts.filter(b => b.name == "Pane")
    assert_eq(panes.length(), 1)
    assert_eq(panes[0].width, 400.0)
    assert_eq(panes[0].height, 300.0)
  }
}

///|
test "an external renderer can read a nested surface and address its child" {
  let movie = @player.load(@hex.decode(nested_mesh))
  let player = movie.play(machine=0)
  player.advance(0.0)
  let surfaces = player.picture().draws.filter_map(draw => draw.surface)
  guard surfaces.filter(s => s.mesh.triangles.length() == 6) is [card] else {
    fail("missing skewed card")
  }
  assert_eq((card.width, card.height), (100.0, 100.0))
  assert_eq(card.mesh.positions[2], [200.0, 100.0])
  assert_eq(card.mesh.uvs[2], [1.0, 1.0])
  assert_eq(card.draws.length(), 3)
  assert_true(card.draws.all(draw => draw.id == -1))
  ignore(player.pointer_down(130.0, 100.0))
  ignore(player.pointer_up(130.0, 100.0))
  player.advance(0.0)
  assert_eq(player.nested_input("Card", "Left"), Some(1.0))
  assert_eq(player.nested_input("Card", "Right"), Some(0.0))
}

///|
test "grid placement follows the signed column and span of each player" {
  let movie = @player.load(@hex.decode(grid_placement))
  let first = movie.play()
  let second = movie.play()
  second.vm_set_number("span", 2.0)
  second.advance(0.0)
  for (column, x) in [(-1.0, 100.0), (-2.0, 0.0), (2.0, 100.0)] {
    first.vm_set_number("column", column)
    first.vm_set_number("span", 1.0)
    first.advance(0.0)
    let cell = first.picture().layouts[1]
    assert_eq(cell.x, x)
    assert_eq(cell.width, 100.0)
    assert_eq(second.picture().layouts[1].width, 200.0)
  }
}

///|
test "a semantic action changes only the selected player's tab" {
  let movie = @player.load(@hex.decode(semantic_tabs))
  let first = movie.play(machine=0)
  let second = movie.play(machine=0)
  let tabs = first.semantic_nodes().filter(n => n.role == 12)
  assert_eq(tabs.length(), 3)
  let child = tabs.filter(n => n.label == "Child")[0]
  assert_eq(child.actions, ["tap"])
  assert_false(first.semantic_action(child.key, "decrease"))
  assert_true(first.semantic_action(child.key, "tap"))
  for (view, label) in [(first, "Child"), (second, "All")] {
    let selected = view.semantic_nodes().filter(n => n.selected)
    assert_eq(selected.map(n => n.label), [label])
  }
}

///|
test "semantic focus follows the row key across a swap and rejects removed keys" {
  let movie = @player.load(@hex.decode(semantic_rows))
  let p = movie.play(machine=0)
  let peer = movie.play(machine=0)
  let nodes = p.semantic_nodes()
  let key = nodes[2].key
  assert_true(p.vm_list_swap("listProperty", 0, 2))
  p.advance(0.0)
  assert_true(p.focus_semantic(key))
  assert_eq(p.focus_bounds(), [0.0, 0.0, 122.0, 59.0])
  assert_false(peer.has_focus())
  assert_true(p.vm_list_remove("listProperty", 0))
  p.advance(0.0)
  assert_false(p.has_focus())
  assert_true(p.focus_semantic(nodes[0].key))
  assert_false(p.focus_semantic(key))
  assert_eq(p.focus_bounds(), [0.0, 75.0, 122.0, 134.0])
}

///|
test "keyboard phases reach only the active focus path" {
  let m = @player.load(@hex.decode(key_events))
  let p = m.play(machine=0)
  assert_true(p.has_focus_nodes())
  assert_false(p.has_focus())
  assert_false(p.key_input(65))
  assert_true(p.focus_previous())
  assert_true(p.has_focus())
  assert_false(p.key_input(66))
  assert_true(p.key_input(65, modifiers=0, is_down=true, repeat=false))
  guard p.vm_get("hasKeyed") is Some(keyed) else { fail("missing key flag") }
  assert_true(keyed.boolean)
  assert_false(p.text_input("汉字"))
  guard p.vm_get("hasTexted") is Some(texted) else { fail("missing text flag") }
  assert_true(texted.boolean)
  p.clear_focus()
  assert_false(p.key_input(65))
  assert_false(p.focus_target(-1))
  assert_eq(p.focus_bounds(), [])
  assert_true(p.focus_next())
}

///|
test "scroll displacement is local to one player and shared with layout" {
  let movie = @player.load(@hex.decode(scroll_view))
  let p = movie.play(machine=0)
  let other = movie.play(machine=0)
  assert_false(p.scroll(-10.0, -10.0, 0.0, -50.0))
  let board = movie.info.boards[0]
  let size = (1200.0, 1000.0)
  let down = (0.0, 100.0)
  assert_false(scroll_canvas(p, board, size, (30.0, 500.0), down))
  assert_false(scroll_canvas(p, board, (0.0, 0.0), (0.0, 0.0), down))
  assert_true(scroll_canvas(p, board, size, (600.0, 500.0), down))
  assert_true(p.scroll(50.0, 250.0, 0.0, -70.0))
  for (view, y) in [(p, -110.0), (other, 10.0)] {
    let boxes = view.picture().layouts
    assert_eq(boxes.filter(b => b.name == "Content")[0].y, 10.0)
    assert_eq(boxes.filter(b => b.name == "Item 1")[0].y, y)
  }
}

///|
test "list edits and invalid indices stay local to a player" {
  let movie = @player.load(@hex.decode(list_changes))
  let p = movie.play(machine=0)
  let other = movie.play(machine=0)
  assert_eq(p.vm_list_length("missing"), None)
  assert_true(p.vm_list_insert("lis", 0, "child"))
  assert_true(p.vm_list_insert("lis", 1, "child"))
  assert_false(p.vm_list_swap("lis", 0, 2))
  assert_true(p.vm_list_swap("lis", 0, 1))
  assert_true(p.vm_list_remove("lis", 1))
  assert_false(p.vm_list_remove("lis", 1))
  p.advance(0.0)
  assert_eq(p.vm_list_length("lis"), Some(1))
  assert_eq(other.vm_list_length("lis"), Some(0))
  p.reset_view_model()
  assert_eq(p.vm_list_length("lis"), Some(0))
}

///|
test "an animated component, its model and the listening layer agree at 60 Hz" {
  let movie = @player.load(@hex.decode(keyed_enum))
  let p = movie.play(machine=0)
  let peer = movie.play(machine=0)
  let timelines = movie.info.boards[0].timelines
  let changes = []
  let mut last = ""
  for i in 0..=180 {
    if i > 0 {
      p.advance(1.0 / 60.0)
    }
    guard p.vm_get("en") is Some(option) else { fail("missing enum") }
    let index = option.enum_index.reinterpret_as_uint()
    assert_eq(p.component_value("", 872), Some(@rive.Uint(index)))
    let frame = p.picture()
    assert_eq(timelines[frame.clips[1]].name, option.enum_value)
    if option.enum_value != last {
      last = option.enum_value
      changes.push((i, last))
    }
  }
  assert_eq(changes, [(0, "red"), (69, "blue"), (128, "green"), (178, "yellow")])
  p.advance(0.0)
  assert_eq(p.component_value("", 872), Some(@rive.Uint(3U)))
  assert_eq(peer.component_value("", 872), Some(@rive.Uint(0U)))
  assert_eq(peer.component_value("", 836), Some(@rive.Color(0xFF1D1D1DU)))
  assert_eq(peer.component_value("", 246), Some(@rive.Text("")))
}

///|
test "a component trigger changes only its player on the next advance" {
  let movie = @player.load(@hex.decode(trigger_buttons))
  let first = movie.play(machine=0)
  let other = movie.play(machine=0)
  first.fire_component_trigger("Press")
  assert_eq(first.picture().clips, [0])
  for (name, path) in [("Triggers", ""), ("Release", "missing")] {
    try first.fire_component_trigger(name, path~) catch {
      _ => ()
    } noraise {
      _ => fail("invalid component trigger accepted")
    }
  }
  first.advance(0.0)
  other.advance(0.0)
  assert_eq(first.picture().clips, [1])
  assert_eq(other.picture().clips, [0])
  first.fire_component_trigger("Release")
  first.advance(0.016)
  assert_eq(first.picture().clips, [0])
  assert_eq(first.component_value("Press", 870), Some(@rive.Uint(1U)))
  assert_eq(other.component_value("Press", 870), Some(@rive.Uint(0U)))
}

///|
test "gamepad updates use the connected device and reject a truncated batch" {
  let p = @player.load(@hex.decode(listener_values)).play(machine=0)
  p.advance(0.016)
  p.advance(0.016)
  // Version 2, connect device 7, then set its first axis to 0.5.
  let connect = "000700000000000000"
  let axis = "01070000000101000000003f"
  let version = "02000000"
  assert_false(p.submit_gamepads(@hex.decode(version + axis)))
  assert_false(p.submit_gamepads(@hex.decode(version + connect + "01")))
  assert_false(p.submit_gamepads(@hex.decode(version + axis)))
  assert_true(p.submit_gamepads(@hex.decode(version + connect + axis)))
  guard p.vm_get("mapped") is Some(mapped) else { fail("missing axis") }
  assert_eq(mapped.number, 75.0)
}

///|
test "native, JS and Wasm-GC expose authored IK endpoints across the package boundary" {
  let movie = @player.load(@hex.decode(two_bone_ik))
  let player = movie.play(clip=0)
  for (time, x, y) in [(0.0, 296.0, 202.0), (1.0, 450.0, 337.0)] {
    player.seek(time)
    let bones = player.picture().bones
    assert_eq(bones.length(), 2)
    assert_true((bones[1].tip_x - x).abs() < 0.001)
    assert_true((bones[1].tip_y - y).abs() < 0.001)
  }
}

///|
test "raw inspection survives a drawable rejected by the playback API" {
  let bytes = @hex.decode(solar_system)
  let file = @rive.decode(bytes)
  assert_eq(file.major, 7)
  assert_eq(describe_riv(bytes), file.summary())
  let error = try {
    ignore(@player.load(bytes))
    ""
  } catch {
    e => e.to_string()
  }
  assert_true(error.contains("invalid blend mode"))
}

///|
test "editing keeps scalar boundaries and separates host shortcuts from modifiers" {
  let movie = @player.load(@hex.decode(text_tray))
  let p = movie.play(machine=0)
  let peer = movie.play(machine=0)
  assert_false(p.text_input("ignored"))
  assert_true(p.focus_next())
  assert_true(p.text_input("文🐬"))
  assert_true(p.key_input(259))
  p.advance(0.016)
  guard p.vm_get("text") is Some(first) else { fail("missing text") }
  assert_eq(first.text, "文")
  assert_false(p.key_input(65, modifiers=2))
  assert_false(p.key_input(65, modifiers=2, system_modifier=4))
  assert_true(p.key_input(65, modifiers=2, system_modifier=2))
  assert_true(p.text_input("替换"))
  p.advance(0.016)
  guard p.vm_get("text") is Some(next) else { fail("missing new text") }
  guard peer.vm_get("text") is Some(other) else { fail("missing peer") }
  assert_eq(next.text, "替换")
  assert_eq(other.text, "")
}

///|
test "focus moves with a row and disappears when that row is removed" {
  let p = @player.load(@hex.decode(row_focus)).play(machine=0)
  for y in [20.0, 135.0, 250.0, 365.0] {
    assert_true(p.focus_next())
    assert_eq(p.focus_bounds(), [20.0, y, 480.0, y + 115.0])
  }
  assert_true(p.vm_list_swap("layoutChildren", 0, 2))
  p.advance(0.0)
  assert_eq(p.focus_bounds(), [20.0, 135.0, 480.0, 250.0])
  assert_true(p.vm_list_remove("layoutChildren", 0))
  p.advance(0.0)
  assert_false(p.has_focus())
}

///|
test "a replacement at the same index cannot receive the previous press" {
  let p = @player.load(@hex.decode(row_click)).play(machine=0)
  ignore(p.pointer_down(100.0, 20.0))
  assert_true(p.vm_list_remove("rows", 0))
  assert_true(p.vm_list_insert("rows", 0, "Row"))
  p.advance(0.016)
  ignore(p.pointer_up(100.0, 20.0))
  p.advance(0.016)
  guard p.vm_get("rows/0/clicked") is Some(before) else { fail("missing new row") }
  assert_false(before.boolean)
  ignore(p.pointer_down(100.0, 20.0))
  ignore(p.pointer_up(100.0, 20.0))
  p.advance(0.016)
  guard p.vm_get("rows/0/clicked") is Some(after) else { fail("missing row") }
  assert_true(after.boolean)
}

///|
test "a caller can trace a sampled axis to the file and override its key values" {
  let bytes = @hex.decode(stick_flags)
  let file = @rive.decode(bytes)
  let (clips, records) = @rive.animations_with_key_sources(file)
  let track = clips[4].tracks[0]
  assert_eq(track.target, 1)
  assert_eq(track.property, 13)
  let source = records[4][0]
  assert_eq(source.length(), 2)
  let original = file.objects[source[0]].get(70)
  assert_eq(original, Some(@rive.Float32(300.0)))
  let val = @rive.sample_with(track, 30.0, fn(i, fallback) {
    if i == 0 { @rive.Float32(200.0) } else { fallback }
  })
  assert_eq(val, Some(@rive.Float32(300.0)))
  assert_eq(@rive.sample(track, 30.0), Some(@rive.Float32(350.0)))
  let p = @player.load(bytes).play()
  assert_true(p.set_joystick(10, 1.0, 0.0))
  assert_eq(p.component_value("invert_x_rect", 13), original)
  assert_false(p.set_joystick(10, -1.0, 0.0, path="missing"))
  assert_eq(p.component_value("invert_x_rect", 13), original)
}

///|
test "a row's transformed center follows the animated path on each backend" {
  let movie = @player.load(@hex.decode(row_path))
  let p = movie.play(machine=0)
  let peer = movie.play(machine=0)
  p.advance(0.1)
  for _ in 0..<20 {
    p.advance(0.016)
  }
  let rects = p.picture().draws.filter(d => d.id < 0)
  assert_eq(rects.length(), 20)
  let t = rects[0].transform
  let x = t.x + t.a * 10.5 + t.c * 11.0
  let y = t.y + t.b * 10.5 + t.d * 11.0
  assert_true((x - 293.834).abs() < 0.05)
  assert_true((y - 108.829).abs() < 0.05)
  p.vm_set_number("ItemCount", 1.0)
  p.advance(0.016)
  assert_eq(p.picture().draws.filter(d => d.id < 0).length(), 1)
  assert_eq(peer.picture().draws.filter(d => d.id < 0).length(), 20)
}

///|
test "only the player containing the exiting row receives its global trigger" {
  let movie = @player.load(@hex.decode(row_exit))
  let p = movie.play(machine=0)
  let peer = movie.play(machine=0)
  for target in [p, peer] {
    for _ in 0..<10 {
      target.advance(1.0 / 60.0)
    }
    assert_eq(target.picture().clips, [0])
  }
  ignore(p.pointer_move(120.0, 30.0))
  p.advance(1.0 / 60.0)
  ignore(p.pointer_move(320.0, 30.0))
  for _ in 0..<10 {
    p.advance(1.0 / 60.0)
    peer.advance(1.0 / 60.0)
  }
  guard p.vm_get("virtualItems/0/leftEvent") is Some(left) else {
    fail("missing exit flag")
  }
  assert_true(left.boolean)
  assert_eq(p.picture().clips, [1])
  assert_eq(peer.picture().clips, [0])
}

///|
test "navigation mounts the next row and releases the old focus" {
  let p = @player.load(@hex.decode(window_focus)).play(machine=0)
  for _ in 0..<4 {
    p.advance(0.016)
  }
  assert_eq(p.picture().layouts.filter(b => b.name == "Target").length(), 4)
  for _ in 0..<5 {
    assert_true(p.focus_next())
  }
  for _ in 0..<60 {
    p.advance(0.016)
  }
  guard p.vm_get("items/4/focused") is Some(focused) else { fail("missing row") }
  assert_true(focused.boolean)
  assert_eq(p.focus_bounds(), [0.0, 150.0, 200.0, 200.0])
  assert_eq(p.picture().layouts.filter(b => b.name == "Target").length(), 4)
  p.clear_focus()
  assert_false(p.has_focus())
}

///|
test "renderers can read text trim, adornments and modifier ranges" {
  let movie = @player.load(@hex.decode(styled_text))
  let p = movie.play()
  guard p.picture().draws[0].text is Some(text) else { fail("expected text") }
  assert_eq(text.vertical_trim_top, 2)
  assert_eq(text.vertical_trim_bottom, 1)
  assert_true(text.fit_font_scale is None)
  let style = text.styles[0]
  guard style.background is Some(bg) else { fail("missing text background") }
  assert_eq(bg.corner_radius, 4.0)
  assert_eq(bg.paints[0].stops[0].argb, 0xFFFFD400U)
  assert_eq(style.decorations.length(), 1)
  let strike = style.decorations[0]
  assert_eq(strike.kind, 1)
  assert_eq(strike.thickness, 2.0)
  assert_eq(strike.paints[0].stops[0].argb, 0xFFCD1033U)
  guard text.modifiers is Some(effects) else { fail("missing text ranges") }
  let group = effects.groups[0]
  assert_true(group.variations is None)
  assert_eq(group.flags, 36)
  assert_eq(group.x, 4.0)
  assert_eq(group.opacity, 0.5)
  let range = group.ranges[0]
  assert_eq(range.modify_to, 0.5)
  assert_eq(range.run, [0, 2])
}

///|
test "a renderer sees the font base and the ordered variation targets" {
  let p = @player.load(@hex.decode(variable_text)).play()
  guard p.picture().draws[0].text is Some(text) &&
    text.modifiers is Some(modifiers) &&
    modifiers.groups is [group] &&
    group.variations is Some([axis]) &&
    text.styles[0].axes is [base] else {
    fail("missing width modifier")
  }
  assert_eq(group.flags, 0)
  assert_eq(axis.tag, "wdth")
  assert_eq(axis.value, 100.0)
  assert_eq(base.tag, axis.tag)
  assert_eq(base.value, 100.0)
}

///|
test "a global style can change on just one player of a shared movie" {
  let movie = @player.load(@hex.decode(global_style))
  let first = movie.play()
  let second = movie.play()
  for (board, size) in [(2, 30.0), (3, 30.0), (-1, 48.0), (1, 48.0)] {
    first.vm_set_artboard("style", board)
    first.advance(0.0)
    guard first.vm_get("style") is Some(value) else {
      fail("missing artboard binding")
    }
    assert_eq(value.kind, "artboard")
    assert_eq(value.number, board.to_double())
    for (p, expected) in [(first, size), (second, 48.0)] {
      let draws = p.picture().draws
      assert_eq(draws.length(), 1)
      guard draws[0].text is Some(text) else { fail("expected a heading") }
      assert_eq(text.styles[0].font_size, expected)
    }
  }
}

///|
test "a renderer gets the same scale as the title's measured slot" {
  let movie = @player.load(@hex.decode(fitted_title))
  let player = movie.play(machine=0)
  player.advance(0.0)
  let frame = player.picture()
  let draws = frame.draws.filter(d => d.id == 7)
  guard draws.length() == 1 && draws[0].text is Some(title) else {
    fail("missing title")
  }
  guard title.fit_font_scale is Some(scale) else { fail("missing fitted scale") }
  assert_eq(title.styles[0].font_size, 175.0)
  assert_true((scale * title.styles[0].font_size - 121.0).abs() < 0.01)
  let slot = frame.layouts.filter(b => b.id == 5)
  assert_true((slot[0].height - 292.81).abs() < 0.5)
}

///|
test "list item edits update an external consumer's path on the next advance" {
  let movie = @player.load(@hex.decode(list_path))
  let p = movie.play(machine=0)
  for i in 0..<4 {
    assert_true(p.vm_list_insert("lis", i, "vertex-x-y"))
  }
  p.vm_set_number("lis/1/x", 100.0)
  p.vm_set_number("lis/2/x", 100.0)
  p.vm_set_number("lis/2/y", 100.0)
  p.vm_set_number("lis/3/y", 100.0)
  for x in [0.0, 50.0] {
    p.vm_set_number("lis/0/x", x)
    p.advance(0.0)
    guard p.picture().draws.filter(d => d.id == 1) is [shape] else {
      fail("missing list path")
    }
    let outline = shape.paths[0]
    assert_true(outline.closed)
    assert_eq(outline.segments[0], [x, 0.0])
    guard p.component_value("", 781) is Some(@rive.Float32(length)) else {
      fail("missing shape length")
    }
    let expected = 300.0 - x + (x * x + 10000.0).sqrt()
    assert_true((length - expected).abs() < 0.001)
  }
}

///|
test "a renderer can sample a followed text without loading the Canvas host" {
  let p = @player.load(@hex.decode(path_text)).play(machine=0)
  p.advance(0.1)
  guard p.picture().draws.filter(d => d.id == 121) is [draw] &&
    draw.text is Some(text) &&
    text.modifiers is Some(modifiers) &&
    modifiers.groups[0].follow is Some([path]) else {
    fail("expected a followed text run")
  }
  assert_true(path.orient && !path.radial && !path.wrap)
  assert_true((path.from - 0.2).abs() < 0.00001)
  assert_true((path.to - 0.8).abs() < 0.00001)
  assert_true((path.length - 221.84285).abs() < 0.001)
  let (x, y, angle) = path.spans[0].samples[0]
  assert_true((x - 28.5).abs() < 0.001 && (y - 27.0).abs() < 0.001)
  assert_true((angle + 1.4269).abs() < 0.001)
  let mut previous = 0.0
  let mut count = 0
  for span in path.spans {
    assert_true(span.end_distance > previous && span.samples.length() >= 2)
    previous = span.end_distance
    count += span.samples.length()
  }
  assert_true(count <= 256)
  assert_true((previous - path.length).abs() < 0.00001)
}

///|
test "choosing and clearing images changes just one player's model" {
  let movie = @player.load(@hex.decode(bound_images))
  let p = movie.play(machine=0)
  let peer = movie.play(machine=0)
  fn assets(p : @player.Player) -> Array[Int32] {
    p.picture().draws.filter_map(d => d.image).map(i => i.asset)
  }
  guard p.vm_get("main_im") is Some(initial) else { fail("missing image property") }
  assert_eq(initial.kind, "image")
  assert_eq(initial.image, Some(8))
  let original = assets(p)
  assert_eq(original, [5, 2, 1, 8])
  p.vm_set_image("main_im", Some(2))
  p.vm_set_image("sub_1/sub_1_im", Some(6))
  assert_eq(assets(p), original)
  p.advance(0.0)
  assert_eq(assets(p), [6, 2, 1, 2])
  p.vm_set_image("main_im", None)
  guard p.vm_get("main_im") is Some(cleared) else {
    fail("clearing an image must preserve its property")
  }
  assert_eq(cleared.image, None)
  p.advance(0.0)
  assert_eq(assets(p), [6, 2, 1])
  assert_eq(assets(peer), original)
  p.reset_view_model()
  p.advance(0.0)
  assert_eq(assets(p), original)
}

///|
test "a nested stroke exposes its own paths and placement to the host" {
  let player = @player.load(@hex.decode(nested_stroke)).play(machine=0)
  let frame = player.picture()
  let pen = frame.draws[0].paints[0]
  guard pen.stroke_transform is Some(matrix) && pen.paths is Some(paths) else {
    fail("missing artboard-space stroke")
  }
  assert_eq(pen.width, 8.0)
  assert_eq([matrix.a, matrix.d, matrix.x, matrix.y], [1.0, 1.0, 80.0, 110.0])
  assert_true((paths[0].segments[0][1] + 30.6).abs() < 0.001)
}

///|
test "a paint exposes its optional feather independently of an adjacent stroke" {
  let p = @player.load(@hex.decode(soft_strokes)).play(board=1)
  let draw = p.picture().draws[0]
  assert_eq(draw.id, 10)
  assert_eq(draw.paints.length(), 2)
  assert_true(draw.paints[0].feather is None)
  guard draw.paints[1].feather is Some(fx) else { fail("missing feather") }
  assert_eq([fx.strength, fx.offset_x, fx.offset_y], [12.0, 0.0, 0.0])
  assert_false(fx.inner)
  assert_false(fx.local_offset)
}

///|
test "an inspector can locate and read a particular wire property without re-encoding the file" {
  let data = @hex.decode(radio)
  let (file, offsets) = @rive.decode_with_offsets(data, kind=1)
  let width = offsets.get((1, 7)).unwrap()
  assert_eq(file.objects[1].get(7), Some(@rive.Float32(960.0)))
  assert_eq(data[width:width + 4].to_owned(), b"\x00\x00\x70\x44")
  assert_eq(offsets.get((2, 13)), None)
}

///|
test "neutral vector extraction leaves the live state machine untouched" {
  let m = @player.load(@hex.decode(light_switch))
  let lamp = m.play(machine=0)
  ignore(lamp.pointer_down(150.0, 258.0))
  lamp.advance(0.1)
  let before = lamp.picture()
  let still = m.play_static()
  still.advance(0.3)
  assert_true(still.picture().clips.is_empty())
  assert_true(still.input_values().is_empty())
  let geometry = m.vector_geometry()
  assert_true(geometry.length() > 0)
  let after = lamp.picture()
  assert_eq(after.inputs, before.inputs)
  assert_eq(after.frames, before.frames)
}

///|
test "a terminal host reads RGB cells without emitting escape codes" {
  let rgba : Bytes = [255, 0, 0, 255, 0, 0, 0, 0]
  assert_eq(host_rows(rgba, 1, 1).length(), 1)
  let frame = @tui.Grid::new(rgba, 1, 1, background=0x112233).unwrap()
  assert_eq(frame.cell(0, 0), Some((0xFF0000, 0x112233)))
  assert_eq(frame.cell(1, 0), None)
  assert_eq(frame.lines(), [
    "\u001b[48;2;17;34;51m\u001b[38;2;255;0;0m▀\u001b[0m",
  ])
  assert_eq(
    @tui.ansi_frame(rgba, 1, 1, 0x112233),
    frame.lines().join("\n"),
  )
  assert_true(@tui.Grid::new(rgba, 2, 1, background=0x112233) is None)
}
