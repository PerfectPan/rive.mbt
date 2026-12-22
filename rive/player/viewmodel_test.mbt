///|
fn vm_write_blob_path(
  buf : Array[Byte],
  key : UInt32,
  ids : Array[UInt32],
) -> Unit {
  let packed : Array[Byte] = []
  for id in ids {
    write_varuint(packed, id)
  }
  write_varuint(buf, key)
  write_varuint(buf, packed.length().reinterpret_as_uint())
  for b in packed {
    buf.push(b)
  }
}

///|
fn vm_emit_model(buf : Array[Byte], name : String) -> Unit {
  write_varuint(buf, 435U)
  ev_write_str(buf, 557U, name)
  write_varuint(buf, 0U)
}

///|
/// A view model property `name` of record `kind`: of the custom enum `enum_id`
/// for an enum, and readable as a state machine input when `as_input` is set.
fn vm_emit_prop(
  buf : Array[Byte],
  kind : UInt32,
  name : String,
  enum_id? : UInt32,
  as_input~ : Bool = false,
) -> Unit {
  write_varuint(buf, kind)
  ev_write_str(buf, 557U, name)
  if enum_id is Some(id) {
    write_varuint(buf, 574U)
    write_varuint(buf, id)
  }
  if as_input {
    write_varuint(buf, 957U)
    write_varuint(buf, 1U)
  }
  write_varuint(buf, 0U)
}

///|
/// An instance `name` of view model `model`, nested under the instance
/// `parent` when it has one.
fn vm_emit_instance(
  buf : Array[Byte],
  name : String,
  model : UInt32,
  parent? : UInt32,
) -> Unit {
  write_varuint(buf, 437U)
  ev_write_str(buf, 4U, name)
  if parent is Some(id) {
    write_varuint(buf, 5U)
    write_varuint(buf, id)
  }
  write_varuint(buf, 566U)
  write_varuint(buf, model)
  write_varuint(buf, 0U)
}

///|
/// The `value` of property `index` in an instance of record `kind`, nested
/// under the instance `parent` when it has one.
fn vm_emit_value(
  buf : Array[Byte],
  kind : UInt32,
  index : UInt32,
  value : @rive.RivValue,
  parent? : UInt32,
) -> Unit {
  write_varuint(buf, kind)
  if parent is Some(id) {
    write_varuint(buf, 5U)
    write_varuint(buf, id)
  }
  write_varuint(buf, 554U)
  write_varuint(buf, index)
  match value {
    @rive.Float32(v) => {
      write_varuint(buf, 575U)
      write_f32(buf, v)
    }
    @rive.Text(s) => ev_write_str(buf, 561U, s)
    @rive.Color(c) => {
      write_varuint(buf, 555U)
      write_u32(buf, c)
    }
    _ => abort("unsupported test value")
  }
  write_varuint(buf, 0U)
}

///|
/// A data bind of property `prop` to the view model `path`, through the
/// converter `converter` when it has one. `flags` is written only when given:
/// a bind that leaves it out is not the same as one set to 0.
fn vm_emit_bind(
  buf : Array[Byte],
  prop : UInt32,
  path : Array[UInt32],
  flags? : UInt32,
  converter? : UInt32,
) -> Unit {
  write_varuint(buf, 447U)
  write_varuint(buf, 586U)
  write_varuint(buf, prop)
  if flags is Some(f) {
    write_varuint(buf, 587U)
    write_varuint(buf, f)
  }
  if converter is Some(id) {
    write_varuint(buf, 660U)
    write_varuint(buf, id)
  }
  vm_write_blob_path(buf, 588U, path)
  write_varuint(buf, 0U)
}

///|
fn vm_card_fixture(with_alt~ : Bool = false) -> Bytes {
  let buf : Array[Byte] = []
  riv_header(buf)

  // DataEnumCustom 0: ["idle", "active"]
  write_varuint(buf, 438U)
  ev_write_str(buf, 572U, "Mode")
  write_varuint(buf, 0U)
  write_varuint(buf, 445U)
  ev_write_str(buf, 578U, "idle")
  write_varuint(buf, 0U)
  write_varuint(buf, 445U)
  ev_write_str(buf, 578U, "active")
  write_varuint(buf, 0U)

  // Converter 0: OperationValue (multiply by 2)
  write_varuint(buf, 500U)
  write_varuint(buf, 682U)
  write_varuint(buf, 2U)
  write_varuint(buf, 681U)
  write_f32(buf, 2.0)
  write_varuint(buf, 0U)

  // Converter 1: BooleanNegate
  ev_record(buf, 535U, [])

  // Converter 2: Cyclic DataConverterGroup referencing itself (must stay bounded!)
  ev_record(buf, 499U, [])
  ev_record(buf, 498U, [(679U, 2U)])

  // ViewModel 0 ("Card"):
  // prop 0: number "x"
  // prop 1: color "tint"
  // prop 2: string "label"
  // prop 3: boolean "flag"
  // prop 4: enum "mode" (enumId=0)
  // prop 5: trigger "ping"
  vm_emit_model(buf, "Card")
  vm_emit_prop(buf, 431U, "x")
  vm_emit_prop(buf, 440U, "tint")
  vm_emit_prop(buf, 443U, "label")
  vm_emit_prop(buf, 448U, "flag")
  vm_emit_prop(buf, 439U, "mode", enum_id=0U)
  vm_emit_prop(buf, 502U, "ping")

  // Default Instance 0 ("Default")
  vm_emit_instance(buf, "Default", 0U)
  vm_emit_value(buf, 442U, 0U, @rive.Float32(25.0))
  vm_emit_value(buf, 426U, 1U, @rive.Color(0xffff0000U))
  vm_emit_value(buf, 433U, 2U, @rive.Text("hello"))
  ev_record(buf, 449U, [(554U, 3U), (593U, 0U)])
  ev_record(buf, 432U, [(554U, 4U), (560U, 0U)])
  ev_record(buf, 501U, [(554U, 5U)])

  if with_alt {
    // Named Instance 1 ("Alt")
    vm_emit_instance(buf, "Alt", 0U)
    vm_emit_value(buf, 442U, 0U, @rive.Float32(40.0))
    vm_emit_value(buf, 433U, 2U, @rive.Text("alt"))
    ev_record(buf, 449U, [(554U, 3U), (593U, 1U)])
  }

  // Artboard 0 ("Main", viewModelId=0)
  ev_emit_artboard_named(buf, "Main", 200.0, 100.0, vm=0U)

  // Slot 1: Shape with bound x (prop 13) via Converter 0 (multiply by 2)
  write_varuint(buf, 3U)
  ev_write_str(buf, 4U, "Box")
  write_varuint(buf, 5U)
  write_varuint(buf, 0U)
  write_varuint(buf, 13U)
  write_f32(buf, 0.0)
  write_varuint(buf, 14U)
  write_f32(buf, 50.0)
  write_varuint(buf, 0U)
  vm_emit_bind(buf, 13U, [0U, 0U], flags=0U, converter=0U)
  // Slot 2: Rectangle
  write_varuint(buf, 7U)
  write_varuint(buf, 5U)
  write_varuint(buf, 1U)
  write_varuint(buf, 20U)
  write_f32(buf, 20.0)
  write_varuint(buf, 21U)
  write_f32(buf, 20.0)
  write_varuint(buf, 0U)
  // Slot 3: Fill
  ev_record(buf, 20U, [(5U, 1U)])
  // Slot 4: SolidColor bound to VM color (prop 1)
  write_varuint(buf, 18U)
  write_varuint(buf, 5U)
  write_varuint(buf, 3U)
  write_varuint(buf, 37U)
  write_u32(buf, 0xff111111U)
  write_varuint(buf, 0U)
  vm_emit_bind(buf, 37U, [0U, 1U], flags=0U)
  // Slot 5: CustomPropertyString bound to label (prop 2) with cyclic group converter (stays bounded)
  ev_emit_custom_str(buf, 0U, "Tag", "init")
  vm_emit_bind(buf, 246U, [0U, 2U], flags=0U, converter=2U)
  // Slot 6: CustomPropertyBoolean bound to flag (prop 3) via BooleanNegate (Converter 1)
  ev_emit_custom_bool(buf, 0U, "Inv", false)
  vm_emit_bind(buf, 245U, [0U, 3U], flags=0U, converter=1U)

  Bytes::from_array(buf)
}

///|
test "viewmodel definitions, instance isolation, converters, and live component bindings" {
  let movie = @player.load(vm_card_fixture())
  assert_eq(movie.info.view_models.length(), 1)
  assert_eq(movie.info.view_models[0].name, "Card")
  assert_eq(movie.info.boards[0].view_model_id, 0)
  assert_eq(movie.info.boards[0].warnings.length(), 0)

  // Two players sharing one Movie must have completely isolated VM stores.
  let p1 = movie.play(board=0)
  let p2 = movie.play(board=0)
  assert_eq(p1.vm_properties().length(), 6)
  assert_eq(p1.picture().draws[0].transform.x, 50.0) // 25 * 2
  assert_eq(p1.picture().draws[0].paints[0].stops[0].argb, 0xffff0000U)
  assert_true(p1.component_value("Tag", 246) == Some(@rive.Text("hello")))
  assert_true(p1.component_value("Inv", 245) == Some(@rive.Flag(true)))

  p1.vm_set_number("x", 60.0)
  p1.vm_set_color("tint", 0xff00ff00U)
  p1.vm_set_string("label", "world")
  p1.vm_set_boolean("flag", true)
  p1.vm_set_enum_name("mode", "active")
  p1.vm_trigger("ping")
  p1.advance(0.0)

  assert_eq(p1.picture().draws[0].transform.x, 120.0)
  assert_eq(p1.picture().draws[0].paints[0].stops[0].argb, 0xff00ff00U)
  assert_true(p1.component_value("Tag", 246) == Some(@rive.Text("world")))
  assert_true(p1.component_value("Inv", 245) == Some(@rive.Flag(false)))
  assert_eq(p1.vm_get("mode").unwrap().enum_index, 1)
  assert_eq(p1.vm_get("mode").unwrap().enum_value, "active")
  // Monotonic trigger counter never resets across advance.
  assert_eq(p1.vm_get("ping").unwrap().trigger_count, 1U)
  p1.advance(0.016)
  assert_eq(p1.vm_get("ping").unwrap().trigger_count, 1U)

  // Player 2 stays untouched!
  assert_eq(p2.picture().draws[0].transform.x, 50.0)
  assert_eq(p2.vm_get("label").unwrap().text, "hello")
  assert_eq(p2.vm_get("ping").unwrap().trigger_count, 0U)

  // Blank reset clears values cleanly.
  p1.reset_view_model(blank=true)
  p1.advance(0.0)
  assert_eq(p1.picture().draws[0].transform.x, 0.0)
  assert_eq(p1.vm_get("label").unwrap().text, "")

  // Type mismatch and invalid paths are safely rejected.
  let bad_type = try {
    p1.vm_set_string("x", "nope")
    ""
  } catch {
    e => e.to_string()
  }
  assert_true(bad_type.contains("not a string"))
  let bad_path = try {
    p1.vm_set_number("missing/prop", 1.0)
    ""
  } catch {
    e => e.to_string()
  }
  assert_true(bad_path.contains("unknown"))
}

///|
test "TransitionViewModelCondition, ListenerViewModelChange, and StateMachineFireTrigger work end-to-end" {
  let buf : Array[Byte] = []
  riv_header(buf)

  // ViewModel 0 ("Ctrl"): prop 0 number "level", prop 1 trigger "bump", prop 2 trigger "done"
  vm_emit_model(buf, "Ctrl")
  vm_emit_prop(buf, 431U, "level")
  vm_emit_prop(buf, 502U, "bump")
  vm_emit_prop(buf, 502U, "done")
  vm_emit_instance(buf, "Default", 0U)
  vm_emit_value(buf, 442U, 0U, @rive.Float32(0.0))

  // Artboard 0 (viewModelId=0), Button rect at (50, 50), Event "Ack" at slot 5
  ev_emit_artboard_named(buf, "CtrlBoard", 100.0, 100.0, vm=0U)
  emit_rect(buf, 0U, 50.0, 50.0, 60.0, 60.0, 0xff2563ebU, 1U) // slots 1..4
  ev_emit_event(buf, 128U, 0U, "Ack") // slot 5

  emit_linear_slide_clip(buf, 1U, 50.0, 50.0, 60U, 0U) // Clip 0
  emit_linear_slide_clip(buf, 1U, 80.0, 80.0, 60U, 0U) // Clip 1

  // SM 0: State 0 (Clip 0) -> State 1 (Clip 1) when level >= 5, firing VM trigger "done" on entry!
  ev_emit_machine(buf, "SM")
  ev_record(buf, 57U, [])
  // State 0
  ev_record(buf, 61U, [(149U, 0U)])
  // Transition 0 -> 1 with TransitionViewModelCondition (level >= 5)
  ev_record(buf, 65U, [(151U, 1U)])
  write_varuint(buf, 482U)
  write_varuint(buf, 650U)
  write_varuint(buf, 3U) // >=
  write_varuint(buf, 0U)
  // Left comparator: BindablePropertyNumber -> DataBindContext([0, 0]) -> TransitionPropertyViewModelComparator
  ev_record(buf, 473U, [])
  vm_emit_bind(buf, 636U, [0U, 0U], flags=0U)
  ev_record(buf, 479U, [])
  // Right comparator: TransitionValueNumberComparator(5.0)
  write_varuint(buf, 484U)
  write_varuint(buf, 652U)
  write_f32(buf, 5.0)
  write_varuint(buf, 0U)
  // State 1: on enter fires VM trigger "done" (path [0, 2])
  ev_record(buf, 61U, [(149U, 1U)])
  write_varuint(buf, 614U)
  write_varuint(buf, 393U)
  write_varuint(buf, 0U)
  vm_write_blob_path(buf, 871U, [0U, 2U])
  write_varuint(buf, 0U)
  // Any / Entry -> 0 / Exit
  ev_record(buf, 62U, [])
  ev_record(buf, 63U, [])
  ev_record(buf, 65U, [(151U, 0U)])
  ev_record(buf, 64U, [])

  // Pointer down listener on slot 1 -> ListenerViewModelChange sets level = 10.0
  ev_record(buf, 114U, [(224U, 1U), (225U, 2U)])
  write_varuint(buf, 473U)
  write_varuint(buf, 636U)
  write_f32(buf, 10.0)
  write_varuint(buf, 0U)
  write_varuint(buf, 447U)
  write_varuint(buf, 586U)
  write_varuint(buf, 636U)
  write_varuint(buf, 587U)
  write_varuint(buf, 1U) // ToSource
  vm_write_blob_path(buf, 588U, [0U, 0U])
  write_varuint(buf, 0U)
  ev_record(buf, 487U, [])

  // VM listener on "done" ([0, 2]) -> fires Event "Ack" (slot 5)
  ev_record(buf, 654U, [(224U, 0U)])
  write_varuint(buf, 660U)
  vm_write_blob_path(buf, 963U, [0U, 2U])
  write_varuint(buf, 0U)
  ev_record(buf, 168U, [(389U, 5U)])

  let movie = @player.load(Bytes::from_array(buf))
  assert_eq(movie.info.boards[0].warnings.length(), 0)
  let p = movie.play(machine=0)
  assert_eq(p.picture().draws[0].transform.x, 50.0)
  assert_eq(p.vm_get("done").unwrap().trigger_count, 0U)
  assert_eq(p.events().length(), 0)

  // Click button: ListenerViewModelChange writes level=10 -> condition level>=5 transitions
  // State 0 -> State 1 -> StateMachineFireTrigger fires "done" -> ListenerInputTypeViewModel fires "Ack"!
  assert_true(p.pointer_down(50.0, 50.0))
  assert_eq(p.vm_get("level").unwrap().number, 10.0)
  assert_eq(p.picture().draws[0].transform.x, 80.0)
  assert_eq(p.vm_get("done").unwrap().trigger_count, 1U)
  let evs = p.take_events()
  assert_eq(evs.length(), 1)
  assert_eq(evs[0].name, "Ack")
}

///|
test "VM-bound Solo skips property children, preserves active on OOB, and relayouts nested artboards" {
  // Board 0 ("Main", 400x300, viewModelId=0):
  //   Slot 1: LayoutComponentStyle (fill x fill, w_scale=1, h_scale=1)
  //   Slot 2: LayoutComponent "Host" (400x300, styleId=1)
  //   Slot 3: Solo (parent=2, activeComponentId=5) bound to VM Pages.index (number)
  //   Slot 4: FocusData (653, parent=3) -- property child must be skipped by index!
  //   Slot 5: NestedArtboardLayout "A" (452, parent=3, artboardId=1, fill x fill)
  //   Slot 6: NestedArtboardLayout "B" (452, parent=3, artboardId=2, fill x fill)
  // Board 1 ("A", 200x100): LayoutComponent "Pane" (fill x fill, red fill)
  // Board 2 ("B", 200x100): LayoutComponent "Pane" (fill x fill, green fill)
  let buf : Array[Byte] = []
  riv_header(buf)

  // ViewModel 0 ("Pages"): prop 0 number "index" (default 0)
  vm_emit_model(buf, "Pages")
  vm_emit_prop(buf, 431U, "index")
  vm_emit_instance(buf, "Default", 0U)
  vm_emit_value(buf, 442U, 0U, @rive.Float32(0.0))

  // Board 0: Main (400x300, vm=0)
  ev_emit_artboard_named(buf, "Main", 400.0, 300.0, vm=0U)
  // Slot 1: LayoutComponentStyle (fixed 400x300)
  ev_record(buf, 420U, [(5U, 0U)])
  // Slot 2: LayoutComponent "Host" (400x300, styleId=1)
  write_varuint(buf, 409U)
  ev_write_str(buf, 4U, "Host")
  write_varuint(buf, 5U)
  write_varuint(buf, 0U)
  write_varuint(buf, 7U)
  write_f32(buf, 400.0)
  write_varuint(buf, 8U)
  write_f32(buf, 300.0)
  write_varuint(buf, 494U)
  write_varuint(buf, 1U)
  write_varuint(buf, 0U)
  // Slot 3: Solo (parent=2, active=5) + DataBindContext prop 296 -> Pages.index [0, 0]
  ev_record(buf, 147U, [(5U, 2U), (296U, 5U)])
  vm_emit_bind(buf, 296U, [0U, 0U], flags=0U)
  // Slot 4: FocusData (653, parent=3) -- skipped by Solo index
  ev_record(buf, 653U, [(5U, 3U)])
  // Slot 5: NestedArtboardLayout "A" (artboardId=1, fill x fill: 667=1, 668=1)
  write_varuint(buf, 452U)
  ev_write_str(buf, 4U, "A")
  write_varuint(buf, 5U)
  write_varuint(buf, 3U)
  write_varuint(buf, 197U)
  write_varuint(buf, 1U)
  write_varuint(buf, 667U)
  write_varuint(buf, 1U)
  write_varuint(buf, 668U)
  write_varuint(buf, 1U)
  write_varuint(buf, 0U)
  // Slot 6: NestedArtboardLayout "B" (artboardId=2, fill x fill: 667=1, 668=1)
  write_varuint(buf, 452U)
  ev_write_str(buf, 4U, "B")
  write_varuint(buf, 5U)
  write_varuint(buf, 3U)
  write_varuint(buf, 197U)
  write_varuint(buf, 2U)
  write_varuint(buf, 667U)
  write_varuint(buf, 1U)
  write_varuint(buf, 668U)
  write_varuint(buf, 1U)
  write_varuint(buf, 0U)

  // Helper: emit child page artboard (200x100) with fill x fill Pane painted with argb
  for page in [("A", 0xffff0000U), ("B", 0xff00ff00U)] {
    ev_emit_artboard_named(buf, page.0, 200.0, 100.0)
    // Slot 1: LayoutComponentStyle (w_scale=1 fill, h_scale=1 fill)
    ev_record(buf, 420U, [(5U, 0U), (655U, 1U), (656U, 1U)])
    // Slot 2: LayoutComponent "Pane" (200x100, styleId=1)
    write_varuint(buf, 409U)
    ev_write_str(buf, 4U, "Pane")
    write_varuint(buf, 5U)
    write_varuint(buf, 0U)
    write_varuint(buf, 7U)
    write_f32(buf, 200.0)
    write_varuint(buf, 8U)
    write_f32(buf, 100.0)
    write_varuint(buf, 494U)
    write_varuint(buf, 1U)
    write_varuint(buf, 0U)
    // Slot 3: Fill + Slot 4: SolidColor
    ev_record(buf, 20U, [(5U, 2U)])
    write_varuint(buf, 18U)
    write_varuint(buf, 5U)
    write_varuint(buf, 3U)
    write_varuint(buf, 37U)
    write_u32(buf, page.1)
    write_varuint(buf, 0U)
  }

  let movie = @player.load(Bytes::from_array(buf))
  let p = movie.play(board=0)

  // Initial index=0 -> page A (red), 1 draw, Pane laid out to 400x300
  let p0 = p.picture()
  assert_eq(p0.draws.length(), 1)
  assert_eq(p0.draws[0].paints[0].stops[0].argb, 0xffff0000U)
  let panes0 = p0.layouts.filter(fn(b) { b.name == "Pane" })
  assert_eq(panes0.length(), 1)
  assert_eq(panes0[0].width, 400.0)
  assert_eq(panes0[0].height, 300.0)

  // Switch index=1 -> page B (green), 1 draw, Pane laid out to 400x300
  p.vm_set_number("index", 1.0)
  p.advance(0.016)
  let p1 = p.picture()
  assert_eq(p1.draws.length(), 1)
  assert_eq(p1.draws[0].paints[0].stops[0].argb, 0xff00ff00U)
  let panes1 = p1.layouts.filter(fn(b) { b.name == "Pane" })
  assert_eq(panes1.length(), 1)
  assert_eq(panes1[0].width, 400.0)
  assert_eq(panes1[0].height, 300.0)

  // Out-of-range index (-2 and 5) leaves page B intact
  p.vm_set_number("index", -2.0)
  p.advance(0.016)
  assert_eq(p.picture().draws[0].paints[0].stops[0].argb, 0xff00ff00U)
  p.vm_set_number("index", 5.0)
  p.advance(0.016)
  assert_eq(p.picture().draws[0].paints[0].stops[0].argb, 0xff00ff00U)

  // Switch back to index=0 -> page A (red) at 400x300
  p.vm_set_number("index", 0.0)
  p.advance(0.016)
  let p2 = p.picture()
  assert_eq(p2.draws.length(), 1)
  assert_eq(p2.draws[0].paints[0].stops[0].argb, 0xffff0000U)
  let panes2 = p2.layouts.filter(fn(b) { b.name == "Pane" })
  assert_eq(panes2.length(), 1)
  assert_eq(panes2[0].width, 400.0)
  assert_eq(panes2[0].height, 300.0)
}

///|
test "reset_view_model spends the instance budget on the active graph only" {
  let movie = @player.load(vm_card_fixture(with_alt=true))
  let p = movie.play(board=0)
  let other = movie.play(board=0)

  // Each rebind must still work after the lifetime count passes the graph limit.
  for i in 0..<520 {
    let (x, tint, label, inv) = match i % 3 {
      0 => {
        p.reset_view_model()
        (25.0, 0xffff0000U, "hello", true)
      }
      1 => {
        p.reset_view_model(name="Alt")
        (40.0, 0xff000000U, "alt", false)
      }
      _ => {
        p.reset_view_model(blank=true)
        (0.0, 0xff000000U, "", true)
      }
    }
    assert_eq(p.vm_get("x").unwrap().number, x)
    assert_eq(p.vm_get("tint").unwrap().color, tint)
    assert_eq(p.vm_get("label").unwrap().text, label)
    assert_eq(p.vm_get("ping").unwrap().trigger_count, 0U)
    p.advance(0.0)
    assert_eq(p.picture().draws[0].transform.x, x * 2.0)
    assert_eq(p.picture().draws[0].paints[0].stops[0].argb, tint)
    assert_true(p.component_value("Tag", 246) == Some(@rive.Text(label)))
    assert_true(p.component_value("Inv", 245) == Some(@rive.Flag(inv)))
    p.vm_trigger("ping")
  }

  p.reset_view_model()
  p.vm_set_number("x", 60.0)
  p.vm_set_string("label", "edited")
  p.vm_trigger("ping")
  p.advance(0.0)
  let bad = try {
    p.reset_view_model(name="Missing")
    ""
  } catch {
    e => e.to_string()
  }
  assert_true(bad.contains("unknown view model instance: Missing"))
  assert_eq(p.vm_get("x").unwrap().number, 60.0)
  assert_eq(p.vm_get("label").unwrap().text, "edited")
  assert_eq(p.vm_get("ping").unwrap().trigger_count, 1U)
  assert_eq(p.picture().draws[0].transform.x, 120.0)
  p.vm_set_number("x", 10.0)
  p.advance(0.0)
  assert_eq(p.picture().draws[0].transform.x, 20.0)

  assert_eq(other.vm_get("label").unwrap().text, "hello")
  assert_eq(other.picture().draws[0].transform.x, 50.0)
  other.reset_view_model(name="Alt")
  assert_eq(other.vm_get("label").unwrap().text, "alt")
  assert_eq(p.vm_get("label").unwrap().text, "edited")
}
