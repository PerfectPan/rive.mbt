///|
/// A style artboard whose paint takes its font size from the first property of
/// view model `vm`, and paints with `color`.
fn global_style_board(
  buf : Array[Byte],
  name : String,
  vm : UInt32,
  color : UInt32,
) -> Unit {
  ev_emit_artboard_named(buf, name, 100.0, 100.0, vm~)

  // TextStylePaint: the authored size is replaced by the bound one.
  write_varuint(buf, 137U)
  write_varuint(buf, 5U)
  write_varuint(buf, 0U)
  write_varuint(buf, 274U)
  write_f32(buf, 99.0)
  write_varuint(buf, 279U)
  write_varuint(buf, 0U)
  write_varuint(buf, 0U)
  vm_emit_bind(buf, 274U, [vm, 0U])
  ev_record(buf, 20U, [(5U, 1U)])
  write_varuint(buf, 18U)
  write_varuint(buf, 5U)
  write_varuint(buf, 2U)
  write_varuint(buf, 37U)
  write_u32(buf, color)
  write_varuint(buf, 0U)
}

///|
/// A view model with one input number `fontSize`, and its default instance.
fn global_style_number_vm(
  buf : Array[Byte],
  vm : UInt32,
  name : String,
  default : Double,
) -> Unit {
  vm_emit_model(buf, name)
  vm_emit_prop(buf, 431U, "fontSize", as_input=true)
  vm_emit_instance(buf, "Default", vm)
  vm_emit_value(buf, 442U, 0U, @rive.Float32(default))
}

///|
/// text_style_global_binding.riv in miniature. A Text draws one run through a
/// handle whose artboardId binds to the main view model's artboard property
/// `style`. The handle's child instance exposes fontSize 48 for the authored
/// style "Heading" (view model default 17). "Body" (default 30) is the other
/// style, and "Plain" has no text style.
/// Boards: 0 Main, 1 Heading, 2 Body, 3 Plain. View models: 0 HeadingVM,
/// 1 BodyVM (unless `shared`, when Body reads HeadingVM), then MainVM with the
/// artboard property `style` (initially `initial`) and the number `n`.
fn global_style_fixture(
  shared~ : Bool = false,
  initial~ : UInt32 = 1U,
  authored~ : UInt32 = 1U,
) -> Bytes {
  let buf : Array[Byte] = []
  riv_header(buf)
  global_style_number_vm(buf, 0U, "HeadingVM", 17.0)
  let main_vm = if shared { 1U } else { 2U }
  if !shared {
    global_style_number_vm(buf, 1U, "BodyVM", 30.0)
  }
  vm_emit_model(buf, "MainVM")
  write_varuint(buf, 598U)
  ev_write_str(buf, 557U, "style")
  write_varuint(buf, 0U)
  vm_emit_prop(buf, 431U, "n")
  vm_emit_instance(buf, "Default", main_vm)
  write_varuint(buf, 599U)
  write_varuint(buf, 554U)
  write_varuint(buf, 0U)
  write_varuint(buf, 846U)
  write_varuint(buf, initial)
  write_varuint(buf, 0U)
  vm_emit_value(buf, 442U, 1U, @rive.Float32(7.0))

  ev_emit_artboard_named(buf, "Main", 200.0, 100.0, vm=main_vm)
  // Text
  ev_record(buf, 134U, [(5U, 0U)])
  // TextStyleGlobal: its artboardId binds to MainVM.style.
  write_varuint(buf, 1101U)
  write_varuint(buf, 5U)
  write_varuint(buf, 1U)
  write_varuint(buf, 493U)
  write_varuint(buf, authored)
  write_varuint(buf, 0U)
  vm_emit_bind(buf, 493U, [main_vm, 0U])
  // The handle's child instance holds the exposed fontSize.
  vm_emit_instance(buf, "Custom", 0U, parent=2U)
  vm_emit_value(buf, 442U, 0U, @rive.Float32(48.0), parent=3U)
  // The only run, drawn with the handle.
  write_varuint(buf, 135U)
  write_varuint(buf, 5U)
  write_varuint(buf, 1U)
  ev_write_str(buf, 268U, "A")
  write_varuint(buf, 272U)
  write_varuint(buf, 2U)
  write_varuint(buf, 0U)

  global_style_board(buf, "Heading", 0U, 0xffb40000U)
  global_style_board(buf, "Body", if shared { 0U } else { 1U }, 0xff0000ffU)
  ev_emit_artboard_named(buf, "Plain", 100.0, 100.0)
  Bytes::from_array(buf)
}

///|
/// The font size and fill of the one run of the player's only Text.
fn global_style_run(p : @player.Player) -> (Double, UInt32) raise {
  let draws = p.picture().draws
  assert_eq(draws.length(), 1)
  let styles = draws[0].text.unwrap().styles
  assert_eq(styles.length(), 1)
  assert_eq(styles[0].paints.length(), 1)
  (styles[0].font_size, styles[0].paints[0].stops[0].argb)
}

///|
test "a bound artboard property swaps a text style handle, keeps the current style and restores the authored one" {
  let movie = @player.load(global_style_fixture())
  assert_eq(movie.info.boards[0].warnings, [])
  let peer = movie.play(board=0)
  let p = movie.play(board=0)

  // The authored style with the handle's own exposed value.
  assert_eq(global_style_run(p), (48.0, 0xffb40000U))
  let style = p.vm_get("style").unwrap()
  assert_eq(style.kind, "artboard")
  assert_eq(style.number, 1.0)
  assert_eq(p.vm_properties()[0].value.number, 1.0)
  assert_eq(p.vm_properties()[1].value.number, 7.0)

  // A runtime-set style reads a default instance of its own view model.
  p.vm_set_artboard("style", 2)
  assert_eq(global_style_run(peer), (48.0, 0xffb40000U))
  p.advance(0.0)
  assert_eq(global_style_run(p), (30.0, 0xff0000ffU))
  // Reading the frame again does not move or re-instance anything.
  assert_eq(global_style_run(p), (30.0, 0xff0000ffU))

  // An artboard without a text style keeps the current one.
  p.vm_set_artboard("style", 3)
  p.advance(0.0)
  assert_eq(global_style_run(p), (30.0, 0xff0000ffU))

  // Clearing the property reverts to the authored style and its own values.
  p.vm_set_artboard("style", -1)
  p.advance(0.0)
  assert_eq(p.vm_get("style").unwrap().number, -1.0)
  assert_eq(global_style_run(p), (48.0, 0xffb40000U))

  // The host itself is an artboard index, but no text style.
  p.vm_set_artboard("style", 0)
  p.advance(0.0)
  assert_eq(global_style_run(p), (48.0, 0xffb40000U))

  // An index outside the file raises and leaves the value alone.
  for bad in [-2, 4, 2147483647] {
    let error = try {
      p.vm_set_artboard("style", bad)
      ""
    } catch {
      e => e.to_string()
    }
    assert_true(error.contains("out of range"))
    assert_eq(p.vm_get("style").unwrap().number, 0.0)
  }
  let wrong_type = try {
    p.vm_set_artboard("n", 1)
    ""
  } catch {
    e => e.to_string()
  }
  assert_true(wrong_type.contains("not an artboard"))
  assert_eq(p.vm_get("n").unwrap().number, 7.0)
  let unknown = try {
    p.vm_set_artboard("missing", 1)
    ""
  } catch {
    e => e.to_string()
  }
  assert_true(unknown.contains("unknown"))

  // Another player of the same movie never sees the swap.
  assert_eq(peer.vm_get("style").unwrap().number, 1.0)
  assert_eq(global_style_run(peer), (48.0, 0xffb40000U))

  // A rebind builds the styles again from the default instance.
  p.reset_view_model()
  p.advance(0.0)
  assert_eq(p.vm_get("style").unwrap().number, 1.0)
  assert_eq(global_style_run(p), (48.0, 0xffb40000U))
}

///|
test "a style sharing the handle's view model keeps the handle's values and an initial non-style keeps the authored one" {
  let shared = @player.load(global_style_fixture(shared=true))
  let p = shared.play(board=0)
  // Body draws with its own paint but the handle's exposed fontSize.
  let expected = [
    (48.0, 0xff0000ffU),
    (48.0, 0xff0000ffU),
    (48.0, 0xffb40000U),
    (48.0, 0xff0000ffU),
  ]
  for pair in [2, 3, -1, 2].zip(expected) {
    let (index, want) = pair
    p.vm_set_artboard("style", index)
    p.advance(0.0)
    assert_eq(global_style_run(p), want)
  }

  // The binding names no text style before the first frame: the style the
  // handle was authored against is instanced first and kept.
  let plain_first = @player.load(global_style_fixture(initial=3U)).play(board=0)
  assert_eq(global_style_run(plain_first), (48.0, 0xffb40000U))
  plain_first.vm_set_artboard("style", 2)
  plain_first.advance(0.0)
  assert_eq(global_style_run(plain_first), (30.0, 0xff0000ffU))
}

///|
test "a handle authored against an artboard without a text style is reported and draws nothing" {
  let movie = @player.load(global_style_fixture(authored=3U, initial=3U))
  assert_eq(movie.info.boards[0].warnings, ["TextStyleGlobal"])
  let p = movie.play(board=0)
  assert_eq(p.picture().draws.length(), 0)
  // A later binding that names a real style still takes over.
  p.vm_set_artboard("style", 2)
  p.advance(0.0)
  assert_eq(global_style_run(p), (30.0, 0xff0000ffU))
}
