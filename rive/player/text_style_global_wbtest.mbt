///|
/// A binary data bind path, as property 588 carries it.
fn style_bind_path(ids : Array[UInt32]) -> @rive.RivValue {
  let packed : Array[Byte] = []
  for id in ids {
    img_write_varuint(packed, id)
  }
  @rive.Blob(Bytes::from_array(packed))
}

///|
/// A view model `vm` with one input number property `fontSize`, and its
/// default instance. The instance names its view model by index.
fn style_number_vm(
  vm : UInt32,
  name : String,
  default : Double,
) -> Array[@rive.RivObject] {
  [
    rig_obj(435, [(557, @rive.Text(name))]),
    rig_obj(431, [(557, @rive.Text("fontSize")), (957, @rive.Uint(1U))]),
    rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(vm))]),
    rig_obj(442, [(554, @rive.Uint(0U)), (575, @rive.Float32(default))]),
  ]
}

///|
/// A text style artboard whose paint takes fontSize from property 0 of its
/// view model `vm`.
fn bound_style_board(
  name : String,
  vm : UInt32,
  color : UInt32,
) -> Array[@rive.RivObject] {
  [
    rig_obj(1, [
      (4, @rive.Text(name)),
      (7, @rive.Float32(100.0)),
      (8, @rive.Float32(100.0)),
      (583, @rive.Uint(vm)),
    ]),
    rig_obj(137, [
      (5, @rive.Uint(0U)),
      (274, @rive.Float32(99.0)),
      (279, @rive.Uint(0U)),
    ]),
    rig_obj(447, [(586, @rive.Uint(274U)), (588, style_bind_path([vm, 0U]))]),
    rig_obj(20, [(5, @rive.Uint(1U))]),
    rig_obj(18, [(5, @rive.Uint(2U)), (37, @rive.Color(color))]),
  ]
}

///|
/// A text style artboard with a fixed font size.
fn plain_style_board(
  name : String,
  font_size : Double,
  color : UInt32,
) -> Array[@rive.RivObject] {
  [
    rig_obj(1, [
      (4, @rive.Text(name)),
      (7, @rive.Float32(100.0)),
      (8, @rive.Float32(100.0)),
    ]),
    rig_obj(137, [
      (5, @rive.Uint(0U)),
      (274, @rive.Float32(font_size)),
      (279, @rive.Uint(0U)),
    ]),
    rig_obj(20, [(5, @rive.Uint(1U))]),
    rig_obj(18, [(5, @rive.Uint(2U)), (37, @rive.Color(color))]),
  ]
}

///|
/// A local text style "Local" in slots `first`..`first + 2` of its artboard.
fn local_style(first : UInt32, color : UInt32) -> Array[@rive.RivObject] {
  [
    rig_obj(137, [
      (4, @rive.Text("Local")),
      (5, @rive.Uint(first - 1U)),
      (274, @rive.Float32(12.0)),
      (279, @rive.Uint(0U)),
    ]),
    rig_obj(20, [(5, @rive.Uint(first))]),
    rig_obj(18, [(5, @rive.Uint(first + 1U)), (37, @rive.Color(color))]),
  ]
}

///|
/// A text style handle in the slots after its Text (slot `parent`): the
/// handle, the binding of its artboardId to `path`, a child instance exposing
/// fontSize 48, and one run "A" drawn with the handle.
fn style_handle(
  parent : UInt32,
  authored : UInt32,
  path : Array[UInt32],
) -> Array[@rive.RivObject] {
  [
    rig_obj(1101, [(5, @rive.Uint(parent)), (493, @rive.Uint(authored))]),
    rig_obj(447, [(586, @rive.Uint(493U)), (588, style_bind_path(path))]),
    rig_obj(437, [
      (4, @rive.Text("Custom")),
      (5, @rive.Uint(parent + 1U)),
      (566, @rive.Uint(0U)),
    ]),
    rig_obj(442, [
      (5, @rive.Uint(parent + 2U)),
      (554, @rive.Uint(0U)),
      (575, @rive.Float32(48.0)),
    ]),
    rig_obj(135, [
      (5, @rive.Uint(parent)),
      (268, @rive.Text("A")),
      (272, @rive.Uint(parent + 1U)),
    ]),
  ]
}

///|
/// A state machine with a boolean input `hover` and one pointer listener on
/// `target`, as a text style uses it to follow the runs drawn with it.
fn style_machine_records(target : Int32) -> Array[@rive.RivObject] {
  let listener : @rive.RivObject = if target < 0 {
    rig_obj(654, [])
  } else {
    rig_obj(654, [(224, @rive.Uint(target.reinterpret_as_uint()))])
  }
  [
    rig_obj(53, [(55, @rive.Text("SM"))]),
    rig_obj(57, []),
    rig_obj(63, []),
    rig_obj(59, [(138, @rive.Text("hover"))]),
    listener,
    rig_obj(658, [(965, @rive.Uint(0U))]),
    rig_obj(117, [(227, @rive.Uint(0U)), (228, @rive.Uint(1U))]),
  ]
}

///|
/// Boards: 0 Main, 1 Heading (view model 0, default 17), 2 Body (view model
/// 1, default 30), 3 Plain. View model 2 is Main's: its artboard property
/// `style` starts at `initial` and binds to the handle's artboardId.
fn style_handle_file(initial~ : UInt32 = 1U, authored~ : UInt32 = 1U) -> Bytes {
  invalid_encode(
    [
      ..style_number_vm(0U, "HeadingVM", 17.0),
      ..style_number_vm(1U, "BodyVM", 30.0),
      rig_obj(435, [(557, @rive.Text("MainVM"))]),
      rig_obj(598, [(557, @rive.Text("style"))]),
      rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(2U))]),
      rig_obj(599, [(554, @rive.Uint(0U)), (846, @rive.Uint(initial))]),
      rig_obj(1, [
        (4, @rive.Text("Main")),
        (7, @rive.Float32(200.0)),
        (8, @rive.Float32(100.0)),
        (583, @rive.Uint(2U)),
      ]),
      rig_obj(134, [(5, @rive.Uint(0U))]),
      ..style_handle(1U, authored, [2U, 0U]),
      ..bound_style_board("Heading", 0U, 0xffb40000U),
      ..bound_style_board("Body", 1U, 0xff0000ffU),
      rig_obj(1, [
        (4, @rive.Text("Plain")),
        (7, @rive.Float32(100.0)),
        (8, @rive.Float32(100.0)),
      ]),
    ],
  )
}

///|
fn styled_sizes(p : Player) -> Array[Double] {
  let sizes : Array[Double] = []
  for draw in p.picture().draws {
    if draw.text is Some(text) {
      for style in text.styles {
        sizes.push(style.font_size)
      }
    }
  }
  sizes
}

///|
test "swapping a handle's style many times keeps resolving and never grows the view model store" {
  let p = load(style_handle_file()).play(board=0)
  let base = p.vm_store.live_count
  for _ in 0..<600 {
    p.vm_set_artboard("style", 2)
    p.advance(0.0)
    assert_eq(styled_sizes(p), [30.0])
    p.vm_set_artboard("style", 1)
    p.advance(0.0)
    assert_eq(styled_sizes(p), [48.0])
  }
  // The default instance of the style left behind is reclaimed, not leaked.
  assert_eq(p.vm_store.live_count, base)
  assert_true(p.vm_store.instances.length() <= base + 1)
}

///|
test "a handle reads its artboardId from the pose: the cleared sentinel and values outside the file name no style" {
  let objects : Array[@rive.RivObject] = [
    rig_obj(1, []),
    rig_obj(1101, [(5, @rive.Uint(0U)), (493, @rive.Uint(1U))]),
  ]
  let f = wb_frame(objects)
  let slot : TextStyleGlobalSlot = {
    handle_id: 1,
    text_id: 0,
    authored_board: 1,
    instance: None,
    local_vm: None,
    local_vm_spec: None,
  }
  // Unbound: the authored artboard.
  assert_eq(slot.requested_board(f), 1)
  for
    entry in [
      (@rive.Uint(2U), 2),
      (@rive.Float32(3.0), 3),
      (@rive.Uint(0xFFFF_FFFFU), -1),
      (@rive.Uint(0x8000_0000U), -1),
      (@rive.Uint(99999U), 99999),
    ] {
    let (raw, expected) = entry
    f.pose[(1, 493)] = raw
    assert_eq(slot.requested_board(f), expected)
  }
}

///|
test "a text style artboard is analyzed by its paint and by what its default state machine does" {
  let plain = board_from([rig_obj(1, [])], [])
  assert_eq(analyze_text_style(plain).paint_id, -1)
  assert_false(analyze_text_style(plain).has_machine)
  assert_false(analyze_text_style(plain).listens)

  let paint : @rive.RivObject = rig_obj(137, [
    (5, @rive.Uint(0U)),
    (274, @rive.Float32(12.0)),
    (279, @rive.Uint(0U)),
  ])
  let still = board_from([rig_obj(1, []), paint], [])
  assert_eq(analyze_text_style(still).paint_id, 1)
  assert_false(analyze_text_style(still).has_machine)
  assert_false(analyze_text_style(still).listens)

  // Only the artboard's default state machine speaks for the style.
  let with_default_machine : @rive.RivObject = rig_obj(1, [
    (236, @rive.Uint(0U)),
  ])
  let targeted = board_from(
    [with_default_machine, paint, ..style_machine_records(0)],
    [],
  )
  assert_true(analyze_text_style(targeted).has_machine)
  assert_false(analyze_text_style(targeted).listens)

  // The listener without a target stays registered for the style, without the
  // warning a board that cannot serve it keeps.
  let listening = board_from(
    [with_default_machine, paint, ..style_machine_records(-1)],
    [],
  )
  let info = analyze_text_style(listening)
  assert_true(info.has_machine)
  assert_true(info.listens)
  assert_eq(listening.machines[0].listener_defs.length(), 1)
  assert_eq(listening.machines[0].listener_defs[0].target, -1)
  assert_false(listening.info.warnings.contains("Listener"))
}

///|
test "a listener without a target is dropped outside a text style, keeping its warning" {
  let elsewhere = board_from([rig_obj(1, []), ..style_machine_records(-1)], [])
  assert_eq(elsewhere.machines[0].listener_defs.length(), 0)
  assert_true(elsewhere.info.warnings.contains("Listener"))
  assert_false(analyze_text_style(elsewhere).listens)
}

///|
test "run hit areas follow the advances the resolved styles are measured with" {
  let objects : Array[@rive.RivObject] = [
    rig_obj(1, []),
    rig_obj(134, [(5, @rive.Uint(0U))]),
  ]
  let f = wb_frame(objects)
  fn run(text : String, size : Double, key : Int32) -> StyledRun {
    {
      text,
      style: {
        id: key,
        font_asset_id: -1,
        font_size: size,
        line_height: -1.0,
        letter_spacing: 0.0,
        font_weight: 400.0,
        font_slant: 0.0,
        axes: [],
        paints: [],
        background: None,
        decorations: [],
      },
      key,
      run_id: 5,
    }
  }
  f.styled_runs[1] = [
    run("one ", 30.0, 7),
    run("plain", 20.0, 0),
    run("three", 30.0, 9),
  ]
  fn hits_at(x : Double, y : Double) -> Set[Int32] {
    let hits : Set[Int32] = Set([])
    collect_text_run_hits(
      f,
      1,
      identity(),
      {},
      empty_layout_solution(),
      pt(x, y),
      hits,
    )
    hits
  }
  // "one " spans 0..61.8, "plain" 61.8..119.8 and "three" 119.8..206.8.
  assert_eq(hits_at(24.0, 17.0), Set([7]))
  // A run drawn with one of the Text's own paints has no style listening.
  assert_eq(hits_at(90.0, 17.0), Set([]))
  assert_eq(hits_at(150.0, 17.0), Set([9]))
  assert_eq(hits_at(24.0, 35.9), Set([7]))
  assert_eq(hits_at(590.0, 390.0), Set([]))
  assert_eq(hits_at(24.0, 40.0), Set([]))
}

///|
/// Boards: 0 Main (view model 0: the artboard property `styleA` = Body), with
/// a local style "Local" (12) and a run whose styleId binds to that property;
/// 1 Body (view model 1, default 30); 2 Plain.
fn bound_run_file() -> Bytes {
  invalid_encode(
    [
      rig_obj(435, [(557, @rive.Text("MainVM"))]),
      rig_obj(598, [(557, @rive.Text("styleA"))]),
      rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(0U))]),
      rig_obj(599, [(554, @rive.Uint(0U)), (846, @rive.Uint(1U))]),
      ..style_number_vm(1U, "BodyVM", 30.0),
      rig_obj(1, [
        (4, @rive.Text("Main")),
        (7, @rive.Float32(200.0)),
        (8, @rive.Float32(100.0)),
        (583, @rive.Uint(0U)),
      ]),
      rig_obj(134, [(5, @rive.Uint(0U))]),
      ..local_style(2U, 0xffffffffU),
      rig_obj(135, [
        (5, @rive.Uint(1U)),
        (268, @rive.Text("A")),
        (272, @rive.Uint(2U)),
      ]),
      rig_obj(447, [(586, @rive.Uint(272U)), (588, style_bind_path([0U, 0U]))]),
      ..bound_style_board("Body", 1U, 0xff0000ffU),
      rig_obj(1, [
        (4, @rive.Text("Plain")),
        (7, @rive.Float32(100.0)),
        (8, @rive.Float32(100.0)),
      ]),
    ],
  )
}

///|
test "a run whose styleId binds to an artboard property draws that style or its authored one, and frees what it leaves" {
  let p = load(bound_run_file()).play(board=0)
  assert_eq(styled_sizes(p), [30.0])
  assert_eq(
    p.picture().draws[0].text.unwrap().styles[0].paints[0].stops[0].argb,
    0xff0000ffU,
  )
  let base = p.vm_store.live_count

  // Cleared, or an artboard without a text style: the run's authored style.
  for index in [-1, 2] {
    p.vm_set_artboard("styleA", index)
    p.advance(0.0)
    assert_eq(styled_sizes(p), [12.0])
    assert_eq(
      p.picture().draws[0].text.unwrap().styles[0].paints[0].stops[0].argb,
      0xffffffffU,
    )
  }
  // The style no run draws is dropped together with its view model instance.
  p.advance(0.0)
  assert_true(p.vm_store.live_count < base)

  p.vm_set_artboard("styleA", 1)
  p.advance(0.0)
  assert_eq(styled_sizes(p), [30.0])
}

///|
/// Boards: 0 Main (view model 1: the list `items` of ItemVM), with a Text
/// bound to that list and a local style "Local" (12); 1 Body (30); 2 Plain.
/// ItemVM: globalTextStyle, textContent, textStyle; instances "Init" and "Body".
fn list_run_file() -> Bytes {
  invalid_encode(
    [
      rig_obj(435, [(557, @rive.Text("ItemVM"))]),
      rig_obj(598, [
        (557, @rive.Text("globalTextStyle")),
        (875, @rive.Uint(17U)),
      ]),
      rig_obj(443, [(557, @rive.Text("textContent")), (875, @rive.Uint(14U))]),
      rig_obj(443, [(557, @rive.Text("textStyle")), (875, @rive.Uint(13U))]),
      rig_obj(437, [(4, @rive.Text("Init")), (566, @rive.Uint(0U))]),
      rig_obj(433, [(554, @rive.Uint(1U)), (561, @rive.Text("x"))]),
      rig_obj(433, [(554, @rive.Uint(2U)), (561, @rive.Text("Local"))]),
      rig_obj(437, [(4, @rive.Text("Body")), (566, @rive.Uint(0U))]),
      rig_obj(433, [(554, @rive.Uint(1U)), (561, @rive.Text("Body "))]),
      rig_obj(433, [(554, @rive.Uint(2U)), (561, @rive.Text("Local"))]),
      rig_obj(599, [(554, @rive.Uint(0U)), (846, @rive.Uint(1U))]),
      rig_obj(435, [(557, @rive.Text("MainVM"))]),
      rig_obj(434, [(557, @rive.Text("items"))]),
      rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(1U))]),
      rig_obj(441, [(554, @rive.Uint(0U))]),
      rig_obj(427, [(549, @rive.Uint(0U)), (550, @rive.Uint(1U))]),
      rig_obj(1, [
        (4, @rive.Text("Main")),
        (7, @rive.Float32(200.0)),
        (8, @rive.Float32(100.0)),
        (583, @rive.Uint(1U)),
      ]),
      rig_obj(134, [(5, @rive.Uint(0U))]),
      rig_obj(447, [(586, @rive.Uint(932U)), (588, style_bind_path([1U, 0U]))]),
      ..local_style(2U, 0xffffffffU),
      ..plain_style_board("Body", 30.0, 0xff0000ffU),
      rig_obj(1, [
        (4, @rive.Text("Plain")),
        (7, @rive.Float32(100.0)),
        (8, @rive.Float32(100.0)),
      ]),
    ],
  )
}

///|
fn styled_runs(p : Player) -> Array[(String, Double)] {
  let text = p.picture().draws[0].text.unwrap()
  let out : Array[(String, Double)] = []
  for para in text.paragraphs {
    for line in para.lines {
      for seg in line.segments {
        out.push((seg.text, text.styles[seg.style].font_size))
      }
    }
  }
  out
}

///|
test "list-driven runs take their text and style from each item and disappear with the list" {
  let p = load(list_run_file()).play(board=0)
  assert_eq(styled_runs(p), [("Body ", 30.0)])

  assert_true(p.vm_list_insert("items", 1, "ItemVM"))
  p.advance(0.0)
  // A new item names a style: the Text's own, by name.
  assert_eq(styled_runs(p), [("Body ", 30.0), ("x", 12.0)])
  p.vm_set_string("items/1/textContent", "Title")
  p.advance(0.0)
  assert_eq(styled_runs(p), [("Body ", 30.0), ("Title", 12.0)])

  // The global style the item names wins over its style name.
  p.vm_set_artboard("items/1/globalTextStyle", 1)
  p.advance(0.0)
  assert_eq(styled_runs(p), [("Body ", 30.0), ("Title", 30.0)])
  for index in [-1, 2] {
    p.vm_set_artboard("items/1/globalTextStyle", index)
    p.advance(0.0)
    assert_eq(styled_runs(p), [("Body ", 30.0), ("Title", 12.0)])
  }

  assert_true(p.vm_list_swap("items", 0, 1))
  p.advance(0.0)
  assert_eq(styled_runs(p), [("Title", 12.0), ("Body ", 30.0)])

  assert_true(p.vm_list_remove("items", 0))
  p.advance(0.0)
  assert_eq(styled_runs(p), [("Body ", 30.0)])
  assert_true(p.vm_list_remove("items", 0))
  p.advance(0.0)
  assert_eq(styled_sizes(p), [])

  p.reset_view_model()
  p.advance(0.0)
  assert_eq(styled_runs(p), [("Body ", 30.0)])
}

///|
/// Two nested instances of one artboard, each bound to its own instance of
/// the same view model, so their handles read different artboard properties.
/// View models: 0 HeadingVM, 1 CardVM (the artboard property `style`, with
/// instances naming Heading and Body), 2 MainVM (two CardVM properties),
/// 3 BodyVM. Boards: 0 Main, 1 Heading, 2 Body, 3 Card.
fn nested_handle_file() -> Bytes {
  invalid_encode(
    [
      ..style_number_vm(0U, "HeadingVM", 17.0),
      rig_obj(435, [(557, @rive.Text("CardVM"))]),
      rig_obj(598, [(557, @rive.Text("style"))]),
      rig_obj(437, [(4, @rive.Text("Heading")), (566, @rive.Uint(1U))]),
      rig_obj(599, [(554, @rive.Uint(0U)), (846, @rive.Uint(1U))]),
      rig_obj(437, [(4, @rive.Text("Body")), (566, @rive.Uint(1U))]),
      rig_obj(599, [(554, @rive.Uint(0U)), (846, @rive.Uint(2U))]),
      rig_obj(435, [(557, @rive.Text("MainVM"))]),
      rig_obj(436, [(557, @rive.Text("first")), (565, @rive.Uint(1U))]),
      rig_obj(436, [(557, @rive.Text("second")), (565, @rive.Uint(1U))]),
      rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(2U))]),
      rig_obj(444, [(554, @rive.Uint(0U)), (577, @rive.Uint(1U))]),
      rig_obj(444, [(554, @rive.Uint(1U)), (577, @rive.Uint(0U))]),
      ..style_number_vm(3U, "BodyVM", 30.0),
      rig_obj(1, [
        (4, @rive.Text("Main")),
        (7, @rive.Float32(200.0)),
        (8, @rive.Float32(100.0)),
        (583, @rive.Uint(2U)),
      ]),
      rig_obj(92, [
        (4, @rive.Text("First")),
        (5, @rive.Uint(0U)),
        (197, @rive.Uint(3U)),
        (582, style_bind_path([2U, 0U])),
      ]),
      rig_obj(92, [
        (4, @rive.Text("Second")),
        (5, @rive.Uint(0U)),
        (197, @rive.Uint(3U)),
        (582, style_bind_path([2U, 1U])),
      ]),
      ..bound_style_board("Heading", 0U, 0xffb40000U),
      ..bound_style_board("Body", 3U, 0xff0000ffU),
      rig_obj(1, [
        (4, @rive.Text("Card")),
        (7, @rive.Float32(100.0)),
        (8, @rive.Float32(100.0)),
        (583, @rive.Uint(1U)),
      ]),
      rig_obj(134, [(5, @rive.Uint(0U))]),
      ..style_handle(1U, 1U, [1U, 0U]),
    ],
  )
}

///|
test "nested hosts keep their own style instance: a swap in one leaves its sibling, other players and the source artboard alone" {
  let movie = load(nested_handle_file())
  assert_eq(movie.info.boards[0].warnings, [])
  let p = movie.play(board=0)
  let peer = movie.play(board=0)
  // Draws come top-most first: "Second" names Heading, "First" names Body.
  let initial = [48.0, 30.0]
  assert_eq(styled_sizes(p), initial)
  p.vm_set_artboard("second/style", 2)
  p.advance(0.0)
  assert_eq(styled_sizes(p), [30.0, 30.0])
  assert_eq(styled_sizes(peer), initial)
  // A fresh player of the same movie starts from the file again.
  assert_eq(styled_sizes(movie.play(board=0)), initial)
  // No instance wrote its pose or resolved runs into the source artboards.
  for i in [1, 2, 3] {
    assert_true(movie.boards[i].frame.pose.is_empty())
    assert_true(movie.boards[i].frame.styled_runs.is_empty())
  }
  p.reset_view_model()
  p.advance(0.0)
  assert_eq(styled_sizes(p), initial)
}

///|
/// A style artboard with a default state machine, so each run bound to it
/// gets an instance of its own. Its paint takes the font size from property 0
/// of view model `vm`, and with `bind_ink` also the fill color from
/// property 1.
fn stateful_style_board(
  name : String,
  vm : UInt32,
  color : UInt32,
  bind_ink~ : Bool = false,
) -> Array[@rive.RivObject] {
  let fill : Array[@rive.RivObject] = [
    rig_obj(20, [(5, @rive.Uint(1U))]),
    rig_obj(18, [(5, @rive.Uint(2U)), (37, @rive.Color(color))]),
  ]
  if bind_ink {
    fill.push(
      rig_obj(447, [(586, @rive.Uint(37U)), (588, style_bind_path([vm, 1U]))]),
    )
  }
  [
    rig_obj(1, [
      (4, @rive.Text(name)),
      (7, @rive.Float32(100.0)),
      (8, @rive.Float32(100.0)),
      (583, @rive.Uint(vm)),
      (236, @rive.Uint(0U)),
    ]),
    rig_obj(137, [
      (5, @rive.Uint(0U)),
      (274, @rive.Float32(99.0)),
      (279, @rive.Uint(0U)),
    ]),
    rig_obj(447, [(586, @rive.Uint(274U)), (588, style_bind_path([vm, 0U]))]),
    ..fill,
    ..style_machine_records(-1),
  ]
}

///|
/// Text, font size and first color of every run of every text draw, in draw
/// order.
fn styled_marks(p : Player) -> Array[(String, Double, UInt32)] {
  let out : Array[(String, Double, UInt32)] = []
  for draw in p.picture().draws {
    if draw.text is Some(text) {
      for para in text.paragraphs {
        for line in para.lines {
          for seg in line.segments {
            let style = text.styles[seg.style]
            out.push((seg.text, style.font_size, style.paints[0].stops[0].argb))
          }
        }
      }
    }
  }
  out
}

///|
/// Boards: 0 Main (view model 2: the artboard property `style` = Heading),
/// 1 Heading (view model 0, default 17; a state machine), 2 Body (view model
/// 1, default 30), 3 Plain. One Text holds a handle authored against Heading
/// that exposes fontSize 48, run A whose styleId binds to `style`, and run B
/// drawn with the handle.
fn per_run_file() -> Bytes {
  invalid_encode(
    [
      ..style_number_vm(0U, "HeadingVM", 17.0),
      ..style_number_vm(1U, "BodyVM", 30.0),
      rig_obj(435, [(557, @rive.Text("MainVM"))]),
      rig_obj(598, [(557, @rive.Text("style"))]),
      rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(2U))]),
      rig_obj(599, [(554, @rive.Uint(0U)), (846, @rive.Uint(1U))]),
      rig_obj(1, [
        (4, @rive.Text("Main")),
        (7, @rive.Float32(200.0)),
        (8, @rive.Float32(100.0)),
        (583, @rive.Uint(2U)),
      ]),
      rig_obj(134, [(5, @rive.Uint(0U))]),
      rig_obj(1101, [(5, @rive.Uint(1U)), (493, @rive.Uint(1U))]),
      rig_obj(437, [
        (4, @rive.Text("Custom")),
        (5, @rive.Uint(2U)),
        (566, @rive.Uint(0U)),
      ]),
      rig_obj(442, [
        (5, @rive.Uint(3U)),
        (554, @rive.Uint(0U)),
        (575, @rive.Float32(48.0)),
      ]),
      rig_obj(135, [
        (5, @rive.Uint(1U)),
        (268, @rive.Text("A")),
        (272, @rive.Uint(2U)),
      ]),
      rig_obj(447, [(586, @rive.Uint(272U)), (588, style_bind_path([2U, 0U]))]),
      rig_obj(135, [
        (5, @rive.Uint(1U)),
        (268, @rive.Text("B")),
        (272, @rive.Uint(2U)),
      ]),
      ..stateful_style_board("Heading", 0U, 0xffb40000U),
      ..bound_style_board("Body", 1U, 0xff0000ffU),
      rig_obj(1, [
        (4, @rive.Text("Plain")),
        (7, @rive.Float32(100.0)),
        (8, @rive.Float32(100.0)),
      ]),
    ],
  )
}

///|
test "a run bound to the stateful style its Text's handle shows draws its own instance, started from the handle's exposed values" {
  let movie = load(per_run_file())
  assert_eq(movie.info.boards[0].warnings, [])
  let p = movie.play(board=0)
  let peer = movie.play(board=0)
  fn sizes(p : Player) -> Array[Double] {
    let out : Array[Double] = []
    for run in styled_runs(p) {
      let (_, size) = run
      out.push(size)
    }
    out
  }
  // A's instance starts from the handle's 48, not the view model's 17.
  assert_eq(sizes(p), [48.0, 48.0])
  let base = p.vm_store.live_count
  // [index, sizes of A and B]: another style, the handle's again, the cleared
  // property, an artboard without a text style, then the handle's twice.
  let steps : Array[(Int32, Array[Double])] = [
    (2, [30.0, 48.0]),
    (1, [48.0, 48.0]),
    (-1, [48.0, 48.0]),
    (1, [48.0, 48.0]),
    (3, [48.0, 48.0]),
    (1, [48.0, 48.0]),
  ]
  for step in steps {
    let (index, want) = step
    p.vm_set_artboard("style", index)
    p.advance(0.0)
    assert_eq(sizes(p), want)
    // Reading the frame again changes nothing.
    assert_eq(sizes(p), want)
  }
  // The instance each style left behind is reclaimed with its view model
  // instance: swapping never grows the store.
  assert_eq(p.vm_store.live_count, base)
  assert_eq(p.text_styles.on_demand.length(), 1)
  // Another player of the same movie keeps its own value and instances.
  peer.vm_set_artboard("style", 2)
  peer.advance(0.0)
  assert_eq(sizes(peer), [30.0, 48.0])
  assert_eq(sizes(p), [48.0, 48.0])
  // A rebind builds the styles again from the file.
  p.reset_view_model()
  p.advance(0.0)
  assert_eq(sizes(p), [48.0, 48.0])
  assert_eq(p.vm_store.live_count, base)
}

///|
/// Boards: 0 Main (view model 1: the artboard property `style` = Tint, the
/// number `size` and the color `ink`), 1 Tint (view model 0: the input
/// `fontSize` and the color `ink`; a state machine), 2 Plain. The first Text
/// holds a handle exposing fontSize bound to `size` and ink bound to `ink`,
/// run A whose styleId binds to `style`, and run B drawn with the handle. The
/// second Text holds a handle exposing a fixed 30 and run C bound to `style`.
fn exposed_follow_file() -> Bytes {
  invalid_encode(
    [
      rig_obj(435, [(557, @rive.Text("TintVM"))]),
      rig_obj(431, [(557, @rive.Text("fontSize")), (957, @rive.Uint(1U))]),
      rig_obj(440, [(557, @rive.Text("ink"))]),
      rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(0U))]),
      rig_obj(442, [(554, @rive.Uint(0U)), (575, @rive.Float32(17.0))]),
      rig_obj(426, [(554, @rive.Uint(1U)), (555, @rive.Color(0xff000000U))]),
      rig_obj(435, [(557, @rive.Text("MainVM"))]),
      rig_obj(598, [(557, @rive.Text("style"))]),
      rig_obj(431, [(557, @rive.Text("size"))]),
      rig_obj(440, [(557, @rive.Text("ink"))]),
      rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(1U))]),
      rig_obj(599, [(554, @rive.Uint(0U)), (846, @rive.Uint(1U))]),
      rig_obj(442, [(554, @rive.Uint(1U)), (575, @rive.Float32(48.0))]),
      rig_obj(426, [(554, @rive.Uint(2U)), (555, @rive.Color(0xffb40000U))]),
      rig_obj(1, [
        (4, @rive.Text("Main")),
        (7, @rive.Float32(200.0)),
        (8, @rive.Float32(100.0)),
        (583, @rive.Uint(1U)),
      ]),
      rig_obj(134, [(5, @rive.Uint(0U))]),
      rig_obj(1101, [(5, @rive.Uint(1U)), (493, @rive.Uint(1U))]),
      rig_obj(437, [
        (4, @rive.Text("Exposed")),
        (5, @rive.Uint(2U)),
        (566, @rive.Uint(0U)),
      ]),
      rig_obj(442, [
        (5, @rive.Uint(3U)),
        (554, @rive.Uint(0U)),
        (575, @rive.Float32(48.0)),
      ]),
      rig_obj(447, [(586, @rive.Uint(575U)), (588, style_bind_path([1U, 1U]))]),
      rig_obj(426, [
        (5, @rive.Uint(3U)),
        (554, @rive.Uint(1U)),
        (555, @rive.Color(0xffb40000U)),
      ]),
      rig_obj(447, [(586, @rive.Uint(555U)), (588, style_bind_path([1U, 2U]))]),
      rig_obj(135, [
        (5, @rive.Uint(1U)),
        (268, @rive.Text("A")),
        (272, @rive.Uint(2U)),
      ]),
      rig_obj(447, [(586, @rive.Uint(272U)), (588, style_bind_path([1U, 0U]))]),
      rig_obj(135, [
        (5, @rive.Uint(1U)),
        (268, @rive.Text("B")),
        (272, @rive.Uint(2U)),
      ]),
      rig_obj(134, [(5, @rive.Uint(0U))]),
      rig_obj(1101, [(5, @rive.Uint(8U)), (493, @rive.Uint(1U))]),
      rig_obj(437, [
        (4, @rive.Text("Fixed")),
        (5, @rive.Uint(9U)),
        (566, @rive.Uint(0U)),
      ]),
      rig_obj(442, [
        (5, @rive.Uint(10U)),
        (554, @rive.Uint(0U)),
        (575, @rive.Float32(30.0)),
      ]),
      rig_obj(135, [
        (5, @rive.Uint(8U)),
        (268, @rive.Text("C")),
        (272, @rive.Uint(9U)),
      ]),
      rig_obj(447, [(586, @rive.Uint(272U)), (588, style_bind_path([1U, 0U]))]),
      ..stateful_style_board("Tint", 0U, 0xffffffffU, bind_ink=true),
      rig_obj(1, [
        (4, @rive.Text("Plain")),
        (7, @rive.Float32(100.0)),
        (8, @rive.Float32(100.0)),
      ]),
    ],
  )
}

///|
test "a bound run's instance follows the handle's inputs only, keeps what it writes itself and never reads another Text's handle" {
  let movie = load(exposed_follow_file())
  assert_eq(movie.info.boards[0].warnings, [])
  let p = movie.play(board=0)
  // Draws come top-most first: Text 2, then Text 1.
  let c = ("C", 30.0, 0xff000000U)
  let red = 0xffb40000U
  let blue = 0xff0000ffU
  assert_eq(styled_marks(p), [c, ("A", 48.0, red), ("B", 48.0, red)])
  let base = p.vm_store.live_count

  // The input follows the handle's exposed value in the same frame.
  p.vm_set_number("size", 60.0)
  p.advance(0.0)
  assert_eq(styled_marks(p), [c, ("A", 60.0, red), ("B", 60.0, red)])
  // A value that is no input is taken once, when the instance is made.
  p.vm_set_color("ink", blue)
  p.advance(0.0)
  assert_eq(styled_marks(p), [c, ("A", 60.0, red), ("B", 60.0, blue)])

  // What the instance writes itself stays, until the handle's value changes.
  let mut own = -1
  for od in p.text_styles.on_demand {
    if od.owner == 6 {
      own = od.instance.vm_inst_id
    }
  }
  assert_true(own >= 0)
  p.vm_store.get_inst(own).unwrap().cells[0].number = 70.0
  p.advance(0.0)
  assert_eq(styled_marks(p), [c, ("A", 70.0, red), ("B", 60.0, blue)])
  p.vm_set_number("size", 80.0)
  p.advance(0.0)
  assert_eq(styled_marks(p), [c, ("A", 80.0, red), ("B", 80.0, blue)])

  // Away from the style the runs draw their handles; back on it, new
  // instances take the handle's values of that moment.
  p.vm_set_artboard("style", 2)
  p.advance(0.0)
  assert_eq(styled_marks(p), [c, ("A", 80.0, blue), ("B", 80.0, blue)])
  // The instances no run draws go with their view model instances at the
  // next update.
  p.advance(0.0)
  assert_eq(p.vm_store.live_count, base - 2)
  p.vm_set_artboard("style", 1)
  p.advance(0.0)
  assert_eq(styled_marks(p), [c, ("A", 80.0, blue), ("B", 80.0, blue)])
  assert_eq(p.vm_store.live_count, base)
}

///|
/// Boards: 0 Host (view model 0: the list `items`, the numbers `left` and
/// `right`), 1 Heading (view model 1: the input `fontSize`; a state machine).
/// Two Texts are bound to `items`, whose one item names Heading. Each Text
/// has a handle of its own exposing fontSize bound to `left` and `right`.
fn dual_list_file() -> Bytes {
  invalid_encode(
    [
      rig_obj(435, [(557, @rive.Text("Root"))]),
      rig_obj(434, [(557, @rive.Text("items"))]),
      rig_obj(431, [(557, @rive.Text("left"))]),
      rig_obj(431, [(557, @rive.Text("right"))]),
      rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(0U))]),
      rig_obj(441, [(554, @rive.Uint(0U))]),
      rig_obj(427, [(549, @rive.Uint(2U)), (550, @rive.Uint(0U))]),
      rig_obj(442, [(554, @rive.Uint(1U)), (575, @rive.Float32(48.0))]),
      rig_obj(442, [(554, @rive.Uint(2U)), (575, @rive.Float32(33.0))]),
      rig_obj(435, [(557, @rive.Text("HeadingVM"))]),
      rig_obj(431, [(557, @rive.Text("fontSize")), (957, @rive.Uint(1U))]),
      rig_obj(437, [(4, @rive.Text("First")), (566, @rive.Uint(1U))]),
      rig_obj(442, [(554, @rive.Uint(0U)), (575, @rive.Float32(17.0))]),
      rig_obj(435, [(557, @rive.Text("ItemVM"))]),
      rig_obj(598, [(557, @rive.Text("source")), (875, @rive.Uint(17U))]),
      rig_obj(443, [(557, @rive.Text("title")), (875, @rive.Uint(14U))]),
      rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(2U))]),
      rig_obj(433, [(554, @rive.Uint(1U)), (561, @rive.Text("Test"))]),
      rig_obj(599, [(554, @rive.Uint(0U)), (846, @rive.Uint(1U))]),
      rig_obj(1, [
        (4, @rive.Text("Host")),
        (7, @rive.Float32(400.0)),
        (8, @rive.Float32(260.0)),
        (583, @rive.Uint(0U)),
      ]),
      rig_obj(134, [(5, @rive.Uint(0U))]),
      rig_obj(447, [(586, @rive.Uint(932U)), (588, style_bind_path([0U, 0U]))]),
      rig_obj(1101, [(5, @rive.Uint(1U)), (493, @rive.Uint(1U))]),
      rig_obj(437, [(5, @rive.Uint(2U)), (566, @rive.Uint(1U))]),
      rig_obj(442, [
        (5, @rive.Uint(3U)),
        (554, @rive.Uint(0U)),
        (575, @rive.Float32(40.0)),
      ]),
      rig_obj(447, [(586, @rive.Uint(575U)), (588, style_bind_path([0U, 1U]))]),
      rig_obj(134, [(5, @rive.Uint(0U))]),
      rig_obj(447, [(586, @rive.Uint(932U)), (588, style_bind_path([0U, 0U]))]),
      rig_obj(1101, [(5, @rive.Uint(5U)), (493, @rive.Uint(1U))]),
      rig_obj(437, [(5, @rive.Uint(6U)), (566, @rive.Uint(1U))]),
      rig_obj(442, [
        (5, @rive.Uint(7U)),
        (554, @rive.Uint(0U)),
        (575, @rive.Float32(41.0)),
      ]),
      rig_obj(447, [(586, @rive.Uint(575U)), (588, style_bind_path([0U, 2U]))]),
      ..stateful_style_board("Heading", 1U, 0xffb40000U),
    ],
  )
}

///|
test "two texts bound to one list item each start their own instance from their own handle and follow it alone" {
  let movie = load(dual_list_file())
  assert_eq(movie.info.boards[0].warnings, [])
  let p = movie.play(board=0)
  // Draws come top-most first: Text 2, then Text 1.
  assert_eq(styled_sizes(p), [33.0, 48.0])
  assert_eq(p.text_styles.on_demand.length(), 2)
  // [path, value, sizes of Text 2 and Text 1].
  let steps : Array[(String, Double, Array[Double])] = [
    ("left", 53.0, [33.0, 53.0]),
    ("right", 27.0, [27.0, 53.0]),
    ("left", 24.0, [27.0, 24.0]),
  ]
  for step in steps {
    let (path, value, want) = step
    p.vm_set_number(path, value)
    p.advance(0.0)
    assert_eq(styled_sizes(p), want)
  }
}
