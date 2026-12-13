///|
priv struct BinBuilder {
  buf : Array[Byte]
}

///|
fn BinBuilder::new() -> BinBuilder {
  { buf: [], }
}

///|
fn BinBuilder::to_bytes(self : BinBuilder) -> Bytes {
  Bytes::from_array(self.buf)
}

///|
fn BinBuilder::write_byte(self : BinBuilder, b : Int32) -> Unit {
  self.buf.push((b & 0xFF).to_byte())
}

///|
fn BinBuilder::write_ascii(self : BinBuilder, s : String) -> Unit {
  for c in s {
    self.buf.push((c.to_int() & 0xFF).to_byte())
  }
}

///|
fn BinBuilder::write_bytes(self : BinBuilder, bs : Bytes) -> Unit {
  for i = 0; i < bs.length(); i = i + 1 {
    self.buf.push(bs[i])
  }
}

///|
fn BinBuilder::write_varuint64(self : BinBuilder, value : UInt64) -> Unit {
  let mut v = value
  while true {
    let low = (v & 0x7FUL).to_int()
    v = v >> 7
    if v == 0UL {
      self.write_byte(low)
      break
    } else {
      self.write_byte(low | 0x80)
    }
  }
}

///|
fn BinBuilder::write_varuint(self : BinBuilder, value : Int32) -> Unit {
  self.write_varuint64(value.reinterpret_as_uint().to_uint64())
}

///|
fn BinBuilder::write_u32_le(self : BinBuilder, value : UInt32) -> Unit {
  self.write_byte((value & 0xFFU).reinterpret_as_int())
  self.write_byte(((value >> 8) & 0xFFU).reinterpret_as_int())
  self.write_byte(((value >> 16) & 0xFFU).reinterpret_as_int())
  self.write_byte(((value >> 24) & 0xFFU).reinterpret_as_int())
}

///|
fn BinBuilder::write_f32_le(self : BinBuilder, value : Double) -> Unit {
  let bits = Float::from_double(value).reinterpret_as_uint()
  self.write_u32_le(bits)
}

///|
fn BinBuilder::write_string(self : BinBuilder, s : String) -> Unit {
  let bytes = @utf8.encode(s[:])
  self.write_varuint(bytes.length())
  self.write_bytes(bytes)
}

///|
fn BinBuilder::write_header(
  self : BinBuilder,
  major : Int32,
  minor : Int32,
  file_id : UInt64,
  toc_entries : Array[(Int32, Int32)],
) -> Unit {
  self.write_ascii("RIVE")
  self.write_varuint(major)
  self.write_varuint(minor)
  self.write_varuint64(file_id)
  for entry in toc_entries {
    self.write_varuint(entry.0)
  }
  self.write_varuint(0)
  // Pack 4 x 2-bit types into the low byte of each little-endian u32.
  let mut i = 0
  while i < toc_entries.length() {
    let mut word : UInt32 = 0U
    let mut bit = 0
    while bit < 8 && i < toc_entries.length() {
      let field_type = toc_entries[i].1.reinterpret_as_uint() & 3U
      word = word | (field_type << bit)
      bit += 2
      i += 1
    }
    self.write_u32_le(word)
  }
}

///|
fn expect_decode_err(data : Bytes) -> @rive.DecodeError raise {
  try @rive.decode(data) catch {
    e => e
  } noraise {
    file => fail("expected decode error, but succeeded with \{file.summary()}")
  }
}

///|
test "varuint boundary values and 64-bit file_id" {
  let cases : Array[UInt64] = [
    0UL, 1UL, 127UL, 128UL, 16383UL, 16384UL, 0xFFFF_FFFFUL, 0x1_0000_0000UL, 0xFFFF_FFFF_FFFF_FFFFUL,
  ]
  for file_id in cases {
    let b = BinBuilder::new()
    b.write_header(7, 3, file_id, [])
    let file = @rive.decode(b.to_bytes())
    assert_eq(file.major, 7)
    assert_eq(file.minor, 3)
    assert_eq(file.file_id, file_id)
    assert_eq(file.objects.length(), 0)
  }
}

///|
test "varuint overflow and int32 range overflow rejected" {
  // 10th byte = 0x02 exceeds 64-bit range
  let b1 = BinBuilder::new()
  b1.write_ascii("RIVE")
  b1.write_varuint(7)
  b1.write_varuint(0)
  for i = 0; i < 9; i = i + 1 {
    b1.write_byte(0xFF)
  }
  b1.write_byte(0x02)
  match expect_decode_err(b1.to_bytes()) {
    VarUintOverflow(_) => ()
    other => fail("expected VarUintOverflow for 10th byte 0x02, got \{other}")
  }

  // 11-byte varuint (10th byte has continuation bit set)
  let b2 = BinBuilder::new()
  b2.write_ascii("RIVE")
  b2.write_varuint(7)
  b2.write_varuint(0)
  for i = 0; i < 10; i = i + 1 {
    b2.write_byte(0x80)
  }
  b2.write_byte(0x00)
  match expect_decode_err(b2.to_bytes()) {
    VarUintOverflow(_) => ()
    other => fail("expected VarUintOverflow for 11-byte varuint, got \{other}")
  }

  // 33-bit value in u32 property (fps prop 56) -> IntRangeOverflow
  let b3 = BinBuilder::new()
  b3.write_header(7, 0, 0UL, [])
  b3.write_varuint(31) // LinearAnimation
  b3.write_varuint(56) // fps (field_kind 0)
  b3.write_varuint64(0x1_0000_0000UL)
  b3.write_varuint(0)
  match expect_decode_err(b3.to_bytes()) {
    IntRangeOverflow(_) => ()
    other => fail("expected IntRangeOverflow for >u32 property, got \{other}")
  }

  // >Int32.max value in minor header field -> IntRangeOverflow
  let b4 = BinBuilder::new()
  b4.write_ascii("RIVE")
  b4.write_varuint(7)
  b4.write_varuint64(0x8000_0000UL)
  match expect_decode_err(b4.to_bytes()) {
    IntRangeOverflow(_) => ()
    other => fail("expected IntRangeOverflow for >i32 minor, got \{other}")
  }
}

///|
test "malformed inputs: magic, version, truncation, malicious lengths, utf8, unknown field" {
  // Empty and short magic
  assert_true(expect_decode_err(b"") is InvalidMagic(_))
  assert_true(expect_decode_err(b"RIV") is InvalidMagic(_))
  assert_true(expect_decode_err(b"NOPE\x07\x00") is InvalidMagic(_))

  // Unsupported major versions (6 and 8)
  let b6 = BinBuilder::new()
  b6.write_ascii("RIVE")
  b6.write_varuint(6)
  b6.write_varuint(1)
  match expect_decode_err(b6.to_bytes()) {
    UnsupportedMajorVersion(6) => ()
    other => fail("expected UnsupportedMajorVersion(6), got \{other}")
  }

  let b8 = BinBuilder::new()
  b8.write_ascii("RIVE")
  b8.write_varuint(8)
  b8.write_varuint(0)
  match expect_decode_err(b8.to_bytes()) {
    UnsupportedMajorVersion(8) => ()
    other => fail("expected UnsupportedMajorVersion(8), got \{other}")
  }

  // Truncated varuint in header
  let b_eof1 = BinBuilder::new()
  b_eof1.write_ascii("RIVE")
  b_eof1.write_varuint(7)
  b_eof1.write_byte(0x80)
  assert_true(expect_decode_err(b_eof1.to_bytes()) is UnexpectedEof(_))

  // Truncated ToC u32 (only 2 bytes instead of 4)
  let b_eof2 = BinBuilder::new()
  b_eof2.write_ascii("RIVE")
  b_eof2.write_varuint(7)
  b_eof2.write_varuint(0)
  b_eof2.write_varuint(0)
  b_eof2.write_varuint(9001)
  b_eof2.write_varuint(0)
  b_eof2.write_byte(0x00)
  b_eof2.write_byte(0x00)
  assert_true(expect_decode_err(b_eof2.to_bytes()) is UnexpectedEof(_))

  // Truncated object missing 0 terminator
  let b_eof3 = BinBuilder::new()
  b_eof3.write_header(7, 0, 0UL, [])
  b_eof3.write_varuint(1) // Artboard without property terminator
  assert_true(expect_decode_err(b_eof3.to_bytes()) is UnexpectedEof(_))

  // Truncated f32 property (only 3 bytes)
  let b_eof4 = BinBuilder::new()
  b_eof4.write_header(7, 0, 0UL, [])
  b_eof4.write_varuint(2) // Node
  b_eof4.write_varuint(13) // x (f32)
  b_eof4.write_byte(0)
  b_eof4.write_byte(0)
  b_eof4.write_byte(0)
  assert_true(expect_decode_err(b_eof4.to_bytes()) is UnexpectedEof(_))

  // Malicious huge 64-bit string length (0x1_0000_0001 must NOT wrap to 1 on 32-bit)
  let b_len = BinBuilder::new()
  b_len.write_header(7, 0, 0UL, [])
  b_len.write_varuint(31) // LinearAnimation
  b_len.write_varuint(55) // name (string)
  b_len.write_varuint64(0x1_0000_0001UL)
  b_len.write_ascii("ABCD")
  b_len.write_varuint(0)
  assert_true(expect_decode_err(b_len.to_bytes()) is InvalidLength(_))

  // Malicious length exceeding remaining bytes by 1
  let b_len2 = BinBuilder::new()
  b_len2.write_header(7, 0, 0UL, [])
  b_len2.write_varuint(31)
  b_len2.write_varuint(55)
  b_len2.write_varuint(10)
  b_len2.write_ascii("123456789")
  assert_true(expect_decode_err(b_len2.to_bytes()) is InvalidLength(_))

  // Invalid UTF-8 in known schema string property (prop 55 = Animation.name)
  let b_utf8 = BinBuilder::new()
  b_utf8.write_header(7, 0, 0UL, [])
  b_utf8.write_varuint(31)
  b_utf8.write_varuint(55)
  b_utf8.write_varuint(2)
  b_utf8.write_byte(0xFF)
  b_utf8.write_byte(0xFE)
  b_utf8.write_varuint(0)
  match expect_decode_err(b_utf8.to_bytes()) {
    InvalidUtf8(property=55, ..) => ()
    other => fail("expected InvalidUtf8(property=55), got \{other}")
  }

  // Unknown property missing from both schema and ToC
  let b_unk = BinBuilder::new()
  b_unk.write_header(7, 0, 0UL, [])
  b_unk.write_varuint(9999)
  b_unk.write_varuint(88888)
  b_unk.write_varuint(1)
  b_unk.write_varuint(0)
  match expect_decode_err(b_unk.to_bytes()) {
    UnknownField(object_kind=9999, property=88888, ..) as err =>
      assert_true("\{err}".contains("88888"))
    other => fail("expected UnknownField(9999, 88888), got \{other}")
  }
}

///|
test "ToC 8-bit-per-u32 packing, high 24 bits ignored, and unknown object preservation" {
  // 6 unknown property keys (>4) so packing spans two u32 words.
  // Word 0 low byte: key0=0(uint), key1=1(utf8 text), key2=2(f32), key3=3(color)
  //   -> (0 << 0) | (1 << 2) | (2 << 4) | (3 << 6) = 0xE4
  // Word 0 high 24 bits: 0xABCDEF (noise that MUST be ignored because currentBit resets at 8!)
  // Word 1 low byte: key4=2(f32), key5=1(non-UTF8 bytes -> Blob)
  //   -> (2 << 0) | (1 << 2) = 0x06
  let k0 = 70000
  let k1 = 70001
  let k2 = 70002
  let k3 = 70003
  let k4 = 70004
  let k5 = 70005

  let b = BinBuilder::new()
  b.write_ascii("RIVE")
  b.write_varuint(7)
  b.write_varuint(2)
  b.write_varuint64(42UL)
  for k in [k0, k1, k2, k3, k4, k5] {
    b.write_varuint(k)
  }
  b.write_varuint(0)
  b.write_u32_le(0xABCD_EFE4U)
  b.write_u32_le(0x1234_5606U)

  // Unknown object kind 9090 carrying all 6 ToC properties
  b.write_varuint(9090)
  b.write_varuint(k0)
  b.write_varuint(123456)
  b.write_varuint(k1)
  b.write_string("hello-toc")
  b.write_varuint(k2)
  b.write_f32_le(3.5)
  b.write_varuint(k3)
  b.write_u32_le(0xFF11_2233U)
  b.write_varuint(k4)
  b.write_f32_le(-12.25)
  b.write_varuint(k5)
  b.write_varuint(3)
  b.write_byte(0xFF)
  b.write_byte(0x00)
  b.write_byte(0xFE)
  b.write_varuint(0)

  let file = @rive.decode(b.to_bytes())
  assert_eq(file.toc.get(k0), Some(0))
  assert_eq(file.toc.get(k1), Some(1))
  assert_eq(file.toc.get(k2), Some(2))
  assert_eq(file.toc.get(k3), Some(3))
  assert_eq(file.toc.get(k4), Some(2))
  assert_eq(file.toc.get(k5), Some(1))
  assert_eq(file.objects.length(), 1)
  let obj = file.objects[0]
  assert_eq(obj.kind, 9090)
  assert_true(obj.get(k0) == Some(Uint(123456U)))
  assert_true(obj.get(k1) == Some(Text("hello-toc")))
  assert_true(obj.get(k2) == Some(Float32(3.5)))
  assert_true(obj.get(k3) == Some(Color(0xFF11_2233U)))
  assert_true(obj.get(k4) == Some(Float32(-12.25)))
  assert_true(obj.get(k5) == Some(Blob(b"\xFF\x00\xFE")))
}
