///|
fn invalid_encode(
  objects : Array[@rive.RivObject],
  minor~ : Int32 = 0,
) -> Bytes {
  let buf : Array[Byte] = [
    b'R',
    b'I',
    b'V',
    b'E',
    b'\x07',
    minor.to_byte(),
    b'\x00',
    b'\x00',
  ]
  img_write_varuint(buf, 23U)
  img_write_varuint(buf, 0U)
  for obj in objects {
    img_write_varuint(buf, obj.kind.reinterpret_as_uint())
    let keys = obj.props.keys().to_array()
    keys.sort()
    for key in keys {
      img_write_varuint(buf, key.reinterpret_as_uint())
      match obj.props.get(key) {
        Some(@rive.Uint(v)) => img_write_varuint(buf, v)
        Some(@rive.Float32(v)) => img_write_f32(buf, v)
        Some(@rive.Color(v)) => img_write_u32(buf, v)
        Some(@rive.Flag(v)) => buf.push(if v { b'\x01' } else { b'\x00' })
        Some(@rive.Text(s)) => img_write_str(buf, s)
        Some(@rive.Blob(b)) => img_write_bytes(buf, b)
        None => ()
      }
    }
    img_write_varuint(buf, 0U)
  }
  Bytes::from_array(buf)
}

///|
fn invalid_rect_file(
  board_props~ : Array[(Int32, @rive.RivValue)] = [],
  shape_props~ : Array[(Int32, @rive.RivValue)] = [],
  fill_props~ : Array[(Int32, @rive.RivValue)] = [],
  extra~ : Array[@rive.RivObject] = [],
) -> Bytes {
  let objects : Array[@rive.RivObject] = [
    rig_obj(
      1,
      [(7, @rive.Float32(100)), (8, @rive.Float32(100)), ..board_props],
    ),
    rig_obj(3, [(5, @rive.Uint(0U)), ..shape_props]),
    rig_obj(7, [
      (5, @rive.Uint(1U)),
      (20, @rive.Float32(40)),
      (21, @rive.Float32(40)),
    ]),
    rig_obj(20, [(5, @rive.Uint(1U)), ..fill_props]),
    rig_obj(18, [(5, @rive.Uint(3U)), (37, @rive.Color(0xffff0000U))]),
    ..extra,
  ]
  invalid_encode(objects)
}

///|
fn invalid_load_error(bytes : Bytes) -> String {
  try {
    ignore(load(bytes))
    ""
  } catch {
    e => e.to_string()
  }
}

///|
test "Drawable blend mode 23 accepts default and all official BlendMode values" {
  let d = load(invalid_rect_file())
  assert_eq(d.info.boards[0].warnings, [])
  for
    mode in [
      3U, 12U, 14U, 15U, 16U, 17U, 18U, 19U, 20U, 21U, 22U, 23U, 24U, 25U, 26U, 27U,
      28U,
    ] {
    let m = load(invalid_rect_file(shape_props=[(23, @rive.Uint(mode))]))
    assert_eq(m.info.boards[0].warnings, [])
  }
}

///|
test "Drawable blend mode 23 rejects invalid enums across Drawable subclasses without uint fallback" {
  // Invalid enum values (0, 5 = solar-system.riv, 13, 29, inherit sentinel 127,
  // > uint8 such as 256/259, and high-bit UInt32 values).
  for
    bad in [
      0U, 1U, 2U, 4U, 5U, 11U, 13U, 29U, 127U, 255U, 256U, 259U, 0x8000_0003U, 0xFFFF_FFFFU,
    ] {
    let err = invalid_load_error(
      invalid_rect_file(shape_props=[(23, @rive.Uint(bad))]),
    )
    assert_true(err.contains("invalid blend mode"))
  }

  // Other Drawable subclasses (Artboard 1, NestedArtboard 92, Image 100, Text 134, Layout 409, Scripted 603).
  assert_true(
    invalid_load_error(invalid_rect_file(board_props=[(23, @rive.Uint(5U))])).contains(
      "invalid blend mode",
    ),
  )
  for kind in [92, 100, 134, 409, 603] {
    let err = invalid_load_error(
      invalid_rect_file(extra=[
        rig_obj(kind, [(5, @rive.Uint(0U)), (23, @rive.Uint(5U))]),
      ]),
    )
    assert_true(err.contains("invalid blend mode"))
  }
}

///|
test "ShapePaint 747 inherits 127, applies legal overrides, and warns+falls back on unknown values" {
  // Omitted or 127 inherits owner Drawable blend mode (14 = screen) with no warning.
  for paint_mode in [None, Some(127U)] {
    let fill_props = match paint_mode {
      Some(v) => [(747, @rive.Uint(v))]
      None => []
    }
    let m = load(
      invalid_rect_file(shape_props=[(23, @rive.Uint(14U))], fill_props~),
    )
    assert_eq(m.info.boards[0].warnings, [])
    assert_eq(m.play().picture().draws[0].paints[0].blend, 14)
  }
  // Valid override (24 = multiply) overrides owner mode cleanly.
  let over = load(
    invalid_rect_file(shape_props=[(23, @rive.Uint(14U))], fill_props=[
      (747, @rive.Uint(24U)),
    ]),
  )
  assert_eq(over.info.boards[0].warnings, [])
  assert_eq(over.play().picture().draws[0].paints[0].blend, 24)

  // Unknown ShapePaint 747 values still load (matching C++ runtime), emit
  // "PaintBlendMode" warning, and fall back to srcOver (3).
  for unknown in [0U, 5U, 29U, 255U, 0xFFFF_FFFFU] {
    let m = load(
      invalid_rect_file(shape_props=[(23, @rive.Uint(14U))], fill_props=[
        (747, @rive.Uint(unknown)),
      ]),
    )
    assert_true(m.info.boards[0].warnings.contains("PaintBlendMode"))
    assert_eq(m.play().picture().draws[0].paints[0].blend, 3)
  }
}

///|
test "TrimPath mode 117 accepts 1 and 2 and rejects omitted, 0, and out-of-range values" {
  for mode in [1U, 2U] {
    let trim = rig_obj(47, [(5, @rive.Uint(3U)), (117, @rive.Uint(mode))])
    let m = load(invalid_rect_file(extra=[trim]))
    assert_eq(m.info.boards[0].warnings, [])
  }
  for mode in [0U, 3U, 256U, 0x8000_0001U, 0xFFFF_FFFFU] {
    let trim = rig_obj(47, [(5, @rive.Uint(3U)), (117, @rive.Uint(mode))])
    let err = invalid_load_error(invalid_rect_file(extra=[trim]))
    assert_true(err.contains("invalid trim path mode"))
  }
  let omitted = rig_obj(47, [(5, @rive.Uint(3U))])
  assert_true(
    invalid_load_error(invalid_rect_file(extra=[omitted])).contains(
      "invalid trim path mode",
    ),
  )
}

///|
test "independent decoder still reads raw objects that @player.load rejects" {
  let bad = invalid_rect_file(shape_props=[(23, @rive.Uint(5U))])
  assert_true(invalid_load_error(bad).contains("invalid blend mode"))
  let file = @rive.decode(bad)
  assert_eq(file.objects[2].kind, 3)
  assert_eq(file.objects[2].props.get(23), Some(@rive.Uint(5U)))
}
