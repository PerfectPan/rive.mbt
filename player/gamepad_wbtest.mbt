///|
fn gp_push_u32(buf : Array[Byte], v : UInt32) -> Unit {
  buf.push((v & 0xFFU).to_byte())
  buf.push(((v >> 8) & 0xFFU).to_byte())
  buf.push(((v >> 16) & 0xFFU).to_byte())
  buf.push(((v >> 24) & 0xFFU).to_byte())
}

///|
fn gp_push_f32(buf : Array[Byte], v : Double) -> Unit {
  gp_push_u32(buf, Float::from_double(v).reinterpret_as_uint())
}

///|
fn gp_push_connected(
  buf : Array[Byte],
  device_id : Int32,
  mapping : Int32,
  buttons : Array[Double],
  axes : Array[Double],
) -> Unit {
  buf.push(b'\x00')
  gp_push_u32(buf, device_id.reinterpret_as_uint())
  buf.push(mapping.to_byte())
  buf.push(buttons.length().to_byte())
  buf.push(axes.length().to_byte())
  buf.push(b'\x00')
  for b in buttons {
    gp_push_f32(buf, b)
  }
  for a in axes {
    gp_push_f32(buf, a)
  }
}

///|
fn gp_push_update(
  buf : Array[Byte],
  device_id : Int32,
  changes : Array[(Int32, Int32, Double)],
) -> Unit {
  buf.push(b'\x01')
  gp_push_u32(buf, device_id.reinterpret_as_uint())
  buf.push(changes.length().to_byte())
  for ch in changes {
    buf.push(ch.0.to_byte())
    buf.push(ch.1.to_byte())
    gp_push_f32(buf, ch.2)
  }
}

///|
fn gp_push_disconnected(buf : Array[Byte], device_id : Int32) -> Unit {
  buf.push(b'\x02')
  gp_push_u32(buf, device_id.reinterpret_as_uint())
}

///|
test "gamepad v2 batch parser validates version, bounds, finite floats, and device order atomically" {
  let empty_map : Map[Int32, GamepadSnapshot] = Map([])

  // Version header only is valid.
  let ok_empty : Array[Byte] = []
  gp_push_u32(ok_empty, GAMEPAD_BATCH_WIRE_VERSION)
  assert_true(
    parse_and_validate_gamepad_batch(Bytes::from_array(ok_empty), empty_map)
    is Some([]),
  )

  // Wrong version and short buffer are rejected.
  let bad_ver : Array[Byte] = []
  gp_push_u32(bad_ver, 1U)
  assert_true(
    parse_and_validate_gamepad_batch(Bytes::from_array(bad_ver), empty_map)
    is None,
  )
  assert_true(
    parse_and_validate_gamepad_batch(
      Bytes::from_array([b'\x02', b'\x00']),
      empty_map,
    )
    is None,
  )

  // Valid connect -> update -> disconnect sequence parses cleanly.
  let good : Array[Byte] = []
  gp_push_u32(good, GAMEPAD_BATCH_WIRE_VERSION)
  gp_push_connected(good, 7, 0, [0.0, 1.0], [0.25, -0.5])
  gp_push_update(good, 7, [(0, 0, 1.0), (1, 1, 0.75)])
  gp_push_disconnected(good, 7)
  guard parse_and_validate_gamepad_batch(Bytes::from_array(good), empty_map)
    is Some(recs) else {
    fail("expected valid batch")
  }
  assert_eq(recs.length(), 3)
  assert_true(empty_map.is_empty())

  // Update after disconnect inside the same batch fails atomically.
  gp_push_update(good, 7, [(0, 0, 0.0)])
  assert_true(
    parse_and_validate_gamepad_batch(Bytes::from_array(good), empty_map) is None,
  )

  // Non-finite float32 (NaN) fails validation.
  let bad_nan : Array[Byte] = []
  gp_push_u32(bad_nan, GAMEPAD_BATCH_WIRE_VERSION)
  gp_push_connected(bad_nan, 1, 0, [], [])
  bad_nan.push(b'\x01')
  gp_push_u32(bad_nan, 1U)
  bad_nan.push(b'\x01')
  bad_nan.push(b'\x01')
  bad_nan.push(b'\x00')
  gp_push_u32(bad_nan, 0x7FC0_0000U) // quiet NaN
  assert_true(
    parse_and_validate_gamepad_batch(Bytes::from_array(bad_nan), empty_map)
    is None,
  )

  // Out-of-range button index (>= 32) and axis index (>= 16) fail validation.
  let bad_idx : Array[Byte] = []
  gp_push_u32(bad_idx, GAMEPAD_BATCH_WIRE_VERSION)
  gp_push_connected(bad_idx, 1, 0, [], [])
  gp_push_update(bad_idx, 1, [(0, 32, 1.0)])
  assert_true(
    parse_and_validate_gamepad_batch(Bytes::from_array(bad_idx), empty_map)
    is None,
  )

  let bad_axis : Array[Byte] = []
  gp_push_u32(bad_axis, GAMEPAD_BATCH_WIRE_VERSION)
  gp_push_connected(bad_axis, 1, 0, [], [])
  gp_push_update(bad_axis, 1, [(1, 16, 0.5)])
  assert_true(
    parse_and_validate_gamepad_batch(Bytes::from_array(bad_axis), empty_map)
    is None,
  )

  // Exceeding GAMEPAD_MAX_DEVICES (64) fails validation.
  let too_many : Array[Byte] = []
  gp_push_u32(too_many, GAMEPAD_BATCH_WIRE_VERSION)
  for id in 0..<=GAMEPAD_MAX_DEVICES {
    gp_push_connected(too_many, id, 0, [], [])
  }
  assert_true(
    parse_and_validate_gamepad_batch(Bytes::from_array(too_many), empty_map)
    is None,
  )
}

///|
test "gamepad input filter handles standard vs raw index mapping and button phases" {
  let std_snap : GamepadSnapshot = {
    device_id: 0,
    mapping: 0,
    button_mask: 1UL,
    button_values: [1.0, 0.0],
    axes: [0.5],
  }
  let raw_snap : GamepadSnapshot = { ..std_snap, mapping: 1, }
  let btn0_down : GamepadChange = { kind: 0, index: 0, value: 1.0, }
  let btn0_up : GamepadChange = { kind: 0, index: 0, value: 0.2, }
  let axis0 : GamepadChange = { kind: 1, index: 0, value: 0.5, }

  let std_down : GamepadInputSpec = {
    kind: 0U,
    mapping: 0U,
    input_index: 0U,
    button_phase: 1U,
  }
  let std_up : GamepadInputSpec = {
    kind: 0U,
    mapping: 0U,
    input_index: 0U,
    button_phase: 2U,
  }
  let raw_down : GamepadInputSpec = {
    kind: 0U,
    mapping: 1U,
    input_index: 0U,
    button_phase: 1U,
  }
  assert_true(
    gamepad_input_matches(std_down, SrcGamepadEvent(std_snap, btn0_down)),
  )
  assert_false(
    gamepad_input_matches(std_down, SrcGamepadEvent(std_snap, btn0_up)),
  )
  assert_true(gamepad_input_matches(std_up, SrcGamepadEvent(std_snap, btn0_up)))
  // Non-standard device does not satisfy mapping=0 (standard), but satisfies mapping=1 (raw index).
  assert_false(
    gamepad_input_matches(std_down, SrcGamepadEvent(raw_snap, btn0_down)),
  )
  assert_true(
    gamepad_input_matches(raw_down, SrcGamepadEvent(raw_snap, btn0_down)),
  )
  assert_false(
    gamepad_input_matches(std_down, SrcGamepadEvent(std_snap, axis0)),
  )

  // Unknown kind / mapping / overflow index never match.
  assert_false(
    gamepad_input_matches(
      { kind: 99U, mapping: 0U, input_index: 0U, button_phase: 1U, },
      SrcGamepadEvent(std_snap, btn0_down),
    ),
  )
  assert_false(
    gamepad_input_matches(
      { kind: 0U, mapping: 99U, input_index: 0U, button_phase: 1U, },
      SrcGamepadEvent(std_snap, btn0_down),
    ),
  )
  assert_false(
    gamepad_input_matches(
      { kind: 0U, mapping: 0U, input_index: 0xFFFF_FFFFU, button_phase: 1U, },
      SrcGamepadEvent(std_snap, btn0_down),
    ),
  )

  // Connected / disconnected filters.
  let conn_spec : GamepadInputSpec = {
    kind: 2U,
    mapping: 0U,
    input_index: 0U,
    button_phase: 1U,
  }
  let disc_spec : GamepadInputSpec = {
    kind: 3U,
    mapping: 0U,
    input_index: 0U,
    button_phase: 1U,
  }
  assert_true(gamepad_input_matches(conn_spec, SrcGamepadConnected(std_snap)))
  assert_false(gamepad_input_matches(conn_spec, SrcGamepadDisconnected))
  assert_true(gamepad_input_matches(disc_spec, SrcGamepadDisconnected))
}

///|
test "resolve_listener_input_value covers all ListenerInputValue kinds and skips mismatches" {
  let snap : GamepadSnapshot = {
    device_id: 0,
    mapping: 0,
    button_mask: (1UL << 0) | (1UL << 5),
    button_values: [1.0, 0.0, 0.0, 0.0, 0.0, 0.75],
    axes: [0.5, -0.25],
  }
  let ch : GamepadChange = { kind: 1, index: 1, value: -0.25, }

  // Pointer position and delta.
  let ptr = SrcPointer(pt(120.0, 310.0), pt(100.0, 300.0))
  assert_true(
    resolve_listener_input_value(1U, 0U, 473, ptr) is Some(Number(120.0)),
  )
  assert_true(
    resolve_listener_input_value(2U, 0U, 473, ptr) is Some(Number(310.0)),
  )
  assert_true(
    resolve_listener_input_value(3U, 0U, 473, ptr) is Some(Number(20.0)),
  )
  assert_true(
    resolve_listener_input_value(4U, 0U, 473, ptr) is Some(Number(10.0)),
  )
  // Mismatched source, mismatched bindable kind, and overflow inputValue return None.
  assert_true(resolve_listener_input_value(5U, 0U, 472, ptr) is None)
  assert_true(resolve_listener_input_value(1U, 0U, 472, ptr) is None)
  assert_true(resolve_listener_input_value(0xFFFF_FFFFU, 0U, 472, ptr) is None)

  // Key and focus.
  assert_true(
    resolve_listener_input_value(5U, 0U, 472, SrcKey(true))
    is Some(Boolean(true)),
  )
  assert_true(
    resolve_listener_input_value(7U, 0U, 472, SrcFocus(false))
    is Some(Boolean(false)),
  )

  // Gamepad snapshot, changed value, and overflow inputValueIndex (never aliases to index 0).
  let gp_ev = SrcGamepadEvent(snap, ch)
  assert_true(
    resolve_listener_input_value(8U, 5U, 472, gp_ev) is Some(Boolean(true)),
  )
  assert_true(
    resolve_listener_input_value(8U, 1U, 472, gp_ev) is Some(Boolean(false)),
  )
  assert_true(
    resolve_listener_input_value(8U, 0xFFFF_FFFFU, 472, gp_ev)
    is Some(Boolean(false)),
  )
  assert_true(
    resolve_listener_input_value(9U, 5U, 473, gp_ev) is Some(Number(0.75)),
  )
  assert_true(
    resolve_listener_input_value(9U, 99U, 473, gp_ev) is Some(Number(0.0)),
  )
  assert_true(
    resolve_listener_input_value(9U, 0xFFFF_FFFFU, 473, gp_ev)
    is Some(Number(0.0)),
  )
  assert_true(
    resolve_listener_input_value(10U, 0U, 473, gp_ev) is Some(Number(0.5)),
  )
  assert_true(
    resolve_listener_input_value(10U, 1U, 473, gp_ev) is Some(Number(-0.25)),
  )
  assert_true(
    resolve_listener_input_value(10U, 0xFFFF_FFFFU, 473, gp_ev)
    is Some(Number(0.0)),
  )
  assert_true(
    resolve_listener_input_value(11U, 0U, 473, gp_ev) is Some(Number(-0.25)),
  )
  // gamepadChangedValue is unavailable on connected/disconnected invocations.
  assert_true(
    resolve_listener_input_value(11U, 0U, 473, SrcGamepadConnected(snap))
    is None,
  )
  assert_true(
    resolve_listener_input_value(8U, 5U, 472, SrcGamepadDisconnected) is None,
  )
}
