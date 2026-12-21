///|
fn pb_varuint(buf : Array[Byte], value : UInt32) -> Unit {
  let mut v = value
  while true {
    let lo = v & 0x7FU
    v = v >> 7
    if v == 0U {
      buf.push(lo.to_byte())
      break
    } else {
      buf.push((lo | 0x80U).to_byte())
    }
  }
}

///|
fn pb_f32(buf : Array[Byte], value : Double) -> Unit {
  let bits = Float::from_double(value).reinterpret_as_uint()
  buf.push((bits & 0xFFU).to_byte())
  buf.push(((bits >> 8) & 0xFFU).to_byte())
  buf.push(((bits >> 16) & 0xFFU).to_byte())
  buf.push(((bits >> 24) & 0xFFU).to_byte())
}

///|
fn pb_str(buf : Array[Byte], value : String) -> Unit {
  pb_varuint(buf, value.length().reinterpret_as_uint())
  for ch in value {
    buf.push((ch.to_int() & 0xFF).to_byte())
  }
}

///|
fn pb_header() -> Array[Byte] {
  [b'R', b'I', b'V', b'E', b'\x07', b'\x00', b'\x00', b'\x00', 23, 0]
}

///|
fn pb_object(buf : Array[Byte], kind : Int32) -> Unit {
  pb_varuint(buf, kind.reinterpret_as_uint())
}

///|
fn pb_end(buf : Array[Byte]) -> Unit {
  pb_varuint(buf, 0U)
}

///|
fn pb_artboard(buf : Array[Byte]) -> Unit {
  pb_object(buf, 1)
  pb_end(buf)
}

///|
fn pb_machine(buf : Array[Byte]) -> Unit {
  pb_object(buf, 53)
  pb_end(buf)
  pb_object(buf, 56)
  pb_varuint(buf, 138U)
  pb_str(buf, "p")
  pb_varuint(buf, 140U)
  pb_f32(buf, 0.0)
  pb_end(buf)
  pb_object(buf, 57)
  pb_end(buf)
}

///|
fn pb_state(buf : Array[Byte], kind : Int32) -> Unit {
  pb_object(buf, kind)
  pb_end(buf)
}

///|
fn pb_condition(buf : Array[Byte], input : UInt32, target : Double) -> Unit {
  pb_object(buf, 70)
  pb_varuint(buf, 155U)
  pb_varuint(buf, input)
  pb_varuint(buf, 156U)
  pb_varuint(buf, 3U)
  pb_varuint(buf, 157U)
  pb_f32(buf, target)
  pb_end(buf)
}

///|
fn pb_blend1d(buf : Array[Byte], driver : UInt32) -> Unit {
  pb_object(buf, 76)
  pb_varuint(buf, 167U)
  pb_varuint(buf, driver)
  pb_end(buf)
}

///|
fn pb_blend1d_missing(buf : Array[Byte]) -> Unit {
  pb_object(buf, 76)
  pb_end(buf)
}

///|
fn pb_condition_missing(buf : Array[Byte], raw_input : UInt32) -> Unit {
  pb_object(buf, 70)
  pb_varuint(buf, 155U)
  pb_varuint(buf, raw_input)
  pb_varuint(buf, 157U)
  pb_f32(buf, 88.0)
  pb_end(buf)
}

///|
fn pb_source1d(buf : Array[Byte], threshold : Double) -> Unit {
  pb_object(buf, 75)
  pb_varuint(buf, 166U)
  pb_f32(buf, threshold)
  pb_end(buf)
}

///|
fn pb_source_direct(
  buf : Array[Byte],
  input : UInt32,
  position : Double,
) -> Unit {
  pb_object(buf, 77)
  pb_varuint(buf, 168U)
  pb_varuint(buf, input)
  pb_varuint(buf, 297U)
  pb_f32(buf, position)
  pb_end(buf)
}

///|
fn pb_parse(text : String) -> Json raise {
  @json.parse(text)
}

///|
fn pb_entries(json : Json) -> Array[(Int32, Double, Int32, String)] raise {
  guard json is { "entries": Array(entries), .. } else {
    fail("missing entries in " + json.stringify())
  }
  let out : Array[(Int32, Double, Int32, String)] = []
  for entry in entries {
    guard entry
      is {
        "input": Number(input, ..),
        "value": Number(value, ..),
        "object": Number(object, ..),
        "kind": String(kind),
        ..
      } else {
      fail("invalid boundary entry " + entry.stringify())
    }
    out.push((input.to_int(), value, object.to_int(), kind))
  }
  out
}

///|
fn pb_truncated(json : Json) -> Bool raise {
  match json {
    { "truncated": True, .. } => true
    { "truncated": False, .. } => false
    _ => fail("missing truncated flag")
  }
}

///|
test "numeric boundaries follow the selected artboard and machine" {
  let buf = pb_header()
  // Board 0, machine 0: condition and 1D blend only. Trigger conditions,
  // non-blend states, direct 77 sources and 528 view-model states contribute
  // no authored numeric input boundary.
  pb_artboard(buf)
  pb_machine(buf)
  pb_condition(buf, 0U, 0.75)
  pb_blend1d(buf, 0U)
  pb_source1d(buf, 0.5)
  pb_object(buf, 68)
  pb_varuint(buf, 155U)
  pb_varuint(buf, 0U)
  pb_end(buf)
  pb_state(buf, 61)
  pb_source1d(buf, 9.0)
  pb_state(buf, 73)
  pb_source_direct(buf, 0U, 12.5)
  pb_state(buf, 528)
  pb_source1d(buf, 7.5)
  // Missing or out-of-range input IDs are skipped, never input zero.
  pb_condition_missing(buf, 0xFFFF_FFFFU)
  // Board 0, machine 1: its own input index scope.
  pb_machine(buf)
  pb_condition(buf, 0U, 0.25)
  // Board 0, machine 2: missing driver and condition input contribute nothing.
  pb_machine(buf)
  pb_blend1d_missing(buf)
  pb_source1d(buf, 3.5)
  pb_condition_missing(buf, 0xFFFF_FFFFU)
  // Board 1, machine 0.
  pb_artboard(buf)
  pb_machine(buf)
  pb_condition(buf, 0U, 0.125)
  let data = Bytes::from_array(buf)
  let first = pb_parse(numeric_boundaries(data, 0, 0))
  assert_eq(pb_truncated(first), false)
  let entries = pb_entries(first)
  assert_eq(entries.length(), 2)
  assert_eq(entries[0].1, 0.75)
  assert_eq(entries[0].3, "condition")
  assert_eq(entries[1].1, 0.5)
  assert_eq(entries[1].3, "blend")
  let second = pb_entries(pb_parse(numeric_boundaries(data, 0, 1)))
  assert_eq(second.length(), 1)
  assert_eq(second[0].1, 0.25)
  assert_eq(pb_entries(pb_parse(numeric_boundaries(data, 0, 2))).length(), 0)
  let other = pb_entries(pb_parse(numeric_boundaries(data, 1, 0)))
  assert_eq(other.length(), 1)
  assert_eq(other[0].1, 0.125)
  assert_eq(pb_entries(pb_parse(numeric_boundaries(data, 0, -1))).length(), 0)
  assert_eq(pb_entries(pb_parse(numeric_boundaries(data, 9, 0))).length(), 0)
}

///|
test "numeric boundaries report decode errors as JSON" {
  let json = pb_parse(
    numeric_boundaries(Bytes::from_array([b'R', b'I', b'V']), 0, 0),
  )
  guard json is { "error": String(message), .. } else {
    fail("expected decode error")
  }
  assert_true(message.length() > 0)
}

///|
test "numeric boundaries cap their output and report truncation" {
  let buf = pb_header()
  pb_artboard(buf)
  pb_machine(buf)
  for i in 0..<513 {
    pb_condition(buf, 0U, i.to_double())
  }
  let json = pb_parse(numeric_boundaries(Bytes::from_array(buf), 0, 0))
  assert_eq(pb_truncated(json), true)
  let entries = pb_entries(json)
  assert_eq(entries.length(), 512)
  assert_eq(entries[0].1, 0.0)
  assert_eq(entries[511].1, 511.0)
}

///|
fn pb_condition_no_value(buf : Array[Byte], input : UInt32) -> Unit {
  pb_object(buf, 70)
  pb_varuint(buf, 155U)
  pb_varuint(buf, input)
  pb_varuint(buf, 156U)
  pb_varuint(buf, 3U)
  pb_end(buf)
}

///|
fn pb_condition_duplicate(
  buf : Array[Byte],
  input : UInt32,
  first : Double,
  last : Double,
) -> Unit {
  pb_object(buf, 70)
  pb_varuint(buf, 155U)
  pb_varuint(buf, input)
  pb_varuint(buf, 157U)
  pb_f32(buf, first)
  pb_varuint(buf, 157U)
  pb_f32(buf, last)
  pb_end(buf)
}

///|
fn pb_site_entries(json : Json) -> Array[(Int32, Int32, Int32, Double)] raise {
  guard json is { "entries": Array(entries), .. } else {
    fail("missing entries in " + json.stringify())
  }
  let out : Array[(Int32, Int32, Int32, Double)] = []
  for entry in entries {
    guard entry
      is {
        "object": Number(object, ..),
        "input": Number(input, ..),
        "offset": Number(offset, ..),
        "value": Number(value, ..),
        ..
      } else {
      fail("invalid mutable site " + entry.stringify())
    }
    out.push((object.to_int(), input.to_int(), offset.to_int(), value))
  }
  out
}

///|
fn pb_omitted(json : Json, key : String) -> Int32 raise {
  guard json is { "omitted": Object(fields), .. } else {
    fail("missing omitted counts in " + json.stringify())
  }
  match fields.get(key) {
    Some(Number(count, ..)) => count.to_int()
    _ => fail("missing omission " + key)
  }
}

///|
test "mutable sites require encoded numeric condition values and keep effective offsets" {
  let buf = pb_header()
  pb_artboard(buf)
  pb_machine(buf)
  pb_condition(buf, 0U, 0.75)
  pb_condition_duplicate(buf, 0U, 1.5, 2.25)
  pb_condition_no_value(buf, 0U)
  pb_condition(buf, 1U, 0.5)
  pb_condition_missing(buf, 0xFFFF_FFFFU)
  pb_machine(buf)
  pb_condition(buf, 0U, 0.125)
  let data = Bytes::from_array(buf)
  let json = pb_parse(mutable_sites(data, 0, 0))
  assert_eq(pb_omitted(json, "implicitDefault"), 1)
  assert_eq(pb_omitted(json, "invalidInput"), 2)
  assert_eq(pb_omitted(json, "truncated"), 0)
  let entries = pb_site_entries(json)
  assert_eq(entries.length(), 2)
  assert_eq(entries[0].1, 0)
  assert_eq(entries[0].3, 0.75)
  assert_eq(entries[1].3, 2.25)
  assert_true(entries[0].2 < entries[1].2)
  let (_, offsets) = @rive.decode_with_offsets(data, kind=70)
  assert_eq(offsets.get((entries[0].0, 157)), Some(entries[0].2))
  assert_eq(offsets.get((entries[1].0, 157)), Some(entries[1].2))
  let second = pb_site_entries(pb_parse(mutable_sites(data, 0, 1)))
  assert_eq(second.length(), 1)
  assert_eq(second[0].3, 0.125)
  assert_eq(pb_site_entries(pb_parse(mutable_sites(data, 0, -1))).length(), 0)
  assert_eq(pb_site_entries(pb_parse(mutable_sites(data, 9, 0))).length(), 0)
}

///|
test "mutable sites cap eligible sites and report the remainder" {
  let buf = pb_header()
  pb_artboard(buf)
  pb_machine(buf)
  for i in 0..<513 {
    pb_condition(buf, 0U, i.to_double())
  }
  let json = pb_parse(mutable_sites(Bytes::from_array(buf), 0, 0))
  assert_eq(pb_omitted(json, "truncated"), 1)
  assert_true(json is { "truncated": True, .. })
  assert_eq(pb_site_entries(json).length(), 512)
}
