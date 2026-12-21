///|
fn wb_write_varuint(buf : Array[Byte], value : Int32) -> Unit {
  let mut v = value.reinterpret_as_uint().to_uint64()
  while true {
    let low = (v & 0x7FUL).to_int()
    v = v >> 7
    if v == 0UL {
      buf.push(low.to_byte())
      break
    } else {
      buf.push((low | 0x80).to_byte())
    }
  }
}

///|
fn wb_write_header(buf : Array[Byte], toc_keys : Array[Int32]) -> Unit {
  buf.push(b'R')
  buf.push(b'I')
  buf.push(b'V')
  buf.push(b'E')
  wb_write_varuint(buf, 7)
  wb_write_varuint(buf, 0)
  wb_write_varuint(buf, 0)
  for k in toc_keys {
    wb_write_varuint(buf, k)
  }
  wb_write_varuint(buf, 0)
  let words = (toc_keys.length() + 3) / 4
  for i = 0; i < words * 4; i = i + 1 {
    buf.push(b'\x00')
  }
}

///|
fn expect_bounded_err(
  data : Bytes,
  max_toc : Int32,
  max_objects : Int32,
  max_props : Int32,
) -> DecodeError raise {
  try decode_bounded(data, max_toc, max_objects, max_props) catch {
    e => e
  } noraise {
    file => fail("expected cap error, but succeeded with \{file.summary()}")
  }
}

///|
test "defensive caps reject excessive ToC entries, objects, and properties" {
  // Exceed ToC entry cap
  let buf_toc : Array[Byte] = []
  wb_write_header(buf_toc, [70000, 70001, 70002])
  let bytes_toc = Bytes::from_array(buf_toc)
  assert_true(expect_bounded_err(bytes_toc, 2, 100, 100) is InvalidLength(_))
  let ok_toc = decode_bounded(bytes_toc, 3, 100, 100)
  assert_eq(ok_toc.toc.length(), 3)

  // Exceed object count cap (tiny 2-byte empty objects)
  let buf_obj : Array[Byte] = []
  wb_write_header(buf_obj, [])
  for i = 0; i < 5; i = i + 1 {
    wb_write_varuint(buf_obj, 1)
    wb_write_varuint(buf_obj, 0)
  }
  let bytes_obj = Bytes::from_array(buf_obj)
  assert_true(expect_bounded_err(bytes_obj, 10, 4, 100) is InvalidLength(_))
  let ok_obj = decode_bounded(bytes_obj, 10, 5, 100)
  assert_eq(ok_obj.objects.length(), 5)

  // Exceed total property cap (even with duplicate property keys on one object)
  let buf_prop : Array[Byte] = []
  wb_write_header(buf_prop, [])
  wb_write_varuint(buf_prop, 31)
  for i = 0; i < 6; i = i + 1 {
    wb_write_varuint(buf_prop, 56) // fps
    wb_write_varuint(buf_prop, 60)
  }
  wb_write_varuint(buf_prop, 0)
  let bytes_prop = Bytes::from_array(buf_prop)
  assert_true(expect_bounded_err(bytes_prop, 10, 10, 5) is InvalidLength(_))
  let ok_prop = decode_bounded(bytes_prop, 10, 10, 6)
  assert_eq(ok_prop.objects.length(), 1)
}

///|
test "stable O(n log n) sort preserves equal-frame order on large reversed input" {
  let keys : Array[Key] = []
  for i = 500; i >= 1; i = i - 1 {
    keys.push(Key::new(i, Float32(i.to_double())))
  }
  keys.push(Key::new(50, Float32(5001.0)))
  keys.push(Key::new(50, Float32(5002.0)))
  sort_keys_by_frame(keys)
  assert_eq(keys.length(), 502)
  assert_eq(keys[0].frame, 1)
  assert_eq(keys[501].frame, 500)
  // Original relative order for equal frame 50 is preserved: 50.0, 5001.0, 5002.0
  assert_true(keys[49].value == Float32(50.0))
  assert_true(keys[50].value == Float32(5001.0))
  assert_true(keys[51].value == Float32(5002.0))
}
