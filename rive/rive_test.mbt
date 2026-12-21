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
fn assert_close(
  actual : Double,
  expected : Double,
  tol~ : Double = 1.0e-5,
) -> Unit raise {
  let diff = (actual - expected).abs()
  if diff > tol {
    fail("expected \{expected} (+/- \{tol}), got \{actual} (diff=\{diff})")
  }
}

///|
fn expect_float(v : @rive.RivValue?) -> Double raise {
  match v {
    Some(Float32(x)) => x
    _ => fail("expected Some(Float32(_)), got \{@debug.to_string(v)}")
  }
}

///|
fn expect_color(v : @rive.RivValue?) -> UInt32 raise {
  match v {
    Some(Color(c)) => c
    _ => fail("expected Some(Color(_)), got \{@debug.to_string(v)}")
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

///|
test "decode all schema value kinds and multi-artboard animations with interpolators" {
  let b = BinBuilder::new()
  b.write_header(7, 0, 777UL, [])

  // Backboard (kind 23)
  b.write_varuint(23)
  b.write_varuint(0)

  // --- Artboard 0 ---
  // slot 0: Artboard (kind 1)
  b.write_varuint(1)
  b.write_varuint(4) // Component.name (string)
  b.write_string("BoardA")
  b.write_varuint(0)

  // slot 1: Node (kind 2)
  b.write_varuint(2)
  b.write_varuint(13) // x (f32)
  b.write_f32_le(10.0)
  b.write_varuint(0)

  // DataBind (kind 446) MUST NOT increment artboard component slot!
  b.write_varuint(446)
  b.write_varuint(0)

  // slot 2: CubicEaseInterpolator (kind 28)
  b.write_varuint(28)
  b.write_varuint(63) // x1
  b.write_f32_le(0.25)
  b.write_varuint(64) // y1
  b.write_f32_le(0.1)
  b.write_varuint(65) // x2
  b.write_f32_le(0.25)
  b.write_varuint(66) // y2
  b.write_f32_le(1.0)
  b.write_varuint(0)

  // slot 3: CubicValueInterpolator (kind 138)
  b.write_varuint(138)
  b.write_varuint(63)
  b.write_f32_le(0.3)
  b.write_varuint(64)
  b.write_f32_le(20.0)
  b.write_varuint(65)
  b.write_f32_le(0.7)
  b.write_varuint(66)
  b.write_f32_le(80.0)
  b.write_varuint(0)

  // LinearAnimation 0 on Artboard 0 (tests multi-byte UTF-8 name, bool Flag, explicit values)
  b.write_varuint(31)
  b.write_varuint(55) // name
  b.write_string("移动Move")
  b.write_varuint(56) // fps
  b.write_varuint(30)
  b.write_varuint(57) // duration
  b.write_varuint(60)
  b.write_varuint(59) // loop
  b.write_varuint(1)
  b.write_varuint(62) // enableWorkArea (bool -> Flag)
  b.write_byte(1)
  b.write_varuint(0)

  // KeyedObject target=1
  b.write_varuint(25)
  b.write_varuint(51)
  b.write_varuint(1)
  b.write_varuint(0)

  // KeyedProperty prop=13 (x)
  b.write_varuint(26)
  b.write_varuint(53)
  b.write_varuint(13)
  b.write_varuint(0)

  // Out-of-order keyframes to verify stable sorting: frame 30 before frame 0
  // KeyFrameDouble at frame 30 (value=100.0, linear)
  b.write_varuint(30)
  b.write_varuint(67)
  b.write_varuint(30)
  b.write_varuint(68)
  b.write_varuint(1)
  b.write_varuint(70)
  b.write_f32_le(100.0)
  b.write_varuint(0)

  // KeyFrameDouble at frame 0 (omitted frame=0 & value=0.0 defaults; cubic referencing slot 2)
  b.write_varuint(30)
  b.write_varuint(68)
  b.write_varuint(2) // cubic
  b.write_varuint(69)
  b.write_varuint(2) // slot 2 = CubicEaseInterpolator
  b.write_varuint(0)

  // KeyFrameDouble at frame 60 (value=200.0)
  b.write_varuint(30)
  b.write_varuint(67)
  b.write_varuint(60)
  b.write_varuint(70)
  b.write_f32_le(200.0)
  b.write_varuint(0)

  // StateMachine (kind 53) closes the active LinearAnimation context
  b.write_varuint(53)
  b.write_varuint(55)
  b.write_string("SM")
  b.write_varuint(0)
  // Stray KeyedObject after StateMachine must NOT attach to the previous clip
  b.write_varuint(25)
  b.write_varuint(51)
  b.write_varuint(99)
  b.write_varuint(0)

  // --- Artboard 1 ---
  // slot 0: Artboard 1
  b.write_varuint(1)
  b.write_varuint(4)
  b.write_string("BoardB")
  b.write_varuint(0)

  // LinearAnimation on Artboard 1 (omitted fps/duration/loop -> defaults 60/60/0)
  b.write_varuint(31)
  b.write_varuint(55)
  b.write_string("Tint")
  b.write_varuint(0)

  // KeyedObject target=0 (default omitted)
  b.write_varuint(25)
  b.write_varuint(0)

  // KeyedProperty prop=37 (SolidColor.colorValue)
  b.write_varuint(26)
  b.write_varuint(53)
  b.write_varuint(37)
  b.write_varuint(0)

  // KeyFrameColor at frame 0 -> red, linear
  b.write_varuint(37)
  b.write_varuint(68)
  b.write_varuint(1)
  b.write_varuint(88)
  b.write_u32_le(0xFFFF_0000U)
  b.write_varuint(0)

  // KeyFrameColor at frame 10 -> blue
  b.write_varuint(37)
  b.write_varuint(67)
  b.write_varuint(10)
  b.write_varuint(88)
  b.write_u32_le(0xFF00_00FFU)
  b.write_varuint(0)

  // FileAssetContents (bytes property 212 has field_kind == 5)
  b.write_varuint(106)
  b.write_varuint(212)
  b.write_varuint(4)
  b.write_bytes(b"\x89PNG")
  b.write_varuint(0)

  let file = @rive.decode(b.to_bytes())
  assert_eq(file.summary(), "RIVE 7.0 (file_id=777, toc=0, objects=21)")
  assert_eq(file.objects[1].name(), "Artboard")
  assert_true(file.objects[6].get(62) == Some(Flag(true)))
  assert_true(file.objects[20].get(212) == Some(Blob(b"\x89PNG")))

  let clips = @rive.animations(file)
  assert_eq(clips.length(), 2)

  // Clip 0 belongs to artboard 0
  let c0 = clips[0]
  assert_eq(c0.artboard, 0)
  assert_eq(c0.name, "移动Move")
  assert_eq(c0.fps, 30)
  assert_eq(c0.duration, 60)
  assert_eq(c0.loop_mode, 1)
  assert_close(c0.duration_seconds(), 2.0)
  assert_eq(c0.tracks.length(), 1)
  let t0 = c0.tracks[0]
  assert_eq(t0.target, 1)
  assert_eq(t0.property, 13)
  assert_eq(t0.keys.length(), 3)
  assert_eq(t0.keys[0].frame, 0)
  assert_eq(t0.keys[1].frame, 30)
  assert_eq(t0.keys[2].frame, 60)
  assert_true(t0.keys[0].interpolation == Cubic)
  match t0.keys[0].interpolator {
    Some(CubicEase(x1~, y1~, x2~, y2~)) => {
      assert_close(x1, 0.25)
      assert_close(y1, 0.1)
      assert_close(x2, 0.25)
      assert_close(y2, 1.0)
    }
    other =>
      fail(
        "expected Some(CubicEase(0.25, 0.1, 0.25, 1.0)), got \{@debug.to_string(other)}",
      )
  }
  // Sample midpoint of cubic segment [0, 30] and linear segment [30, 60]
  let mid_cubic = expect_float(@rive.sample(t0, 15.0))
  assert_true(mid_cubic > 50.0 && mid_cubic < 100.0)
  assert_close(expect_float(@rive.sample(t0, 45.0)), 150.0)

  // Clip 1 belongs to artboard 1 with default fps=60, duration=60, loop=0
  let c1 = clips[1]
  assert_eq(c1.artboard, 1)
  assert_eq(c1.name, "Tint")
  assert_eq(c1.fps, 60)
  assert_eq(c1.duration, 60)
  assert_eq(c1.loop_mode, 0)
  assert_eq(c1.tracks.length(), 1)
  let t1 = c1.tracks[0]
  assert_eq(t1.target, 0)
  assert_eq(t1.property, 37)
  // Color midpoint between 0xFFFF0000 and 0xFF0000FF: R=128 (0x80), B=128 (0x80)
  assert_eq(expect_color(@rive.sample(t1, 5.0)), 0xFF80_0080U)
}

///|
test "sample boundaries, hold, linear, cubic ease/value, elastic, color clamp, discrete" {
  // Empty track & NaN
  let empty : @rive.Track = { target: 0, property: 13, keys: [], }
  assert_true(@rive.sample(empty, 0.0) == None)

  // Single keyframe clamps everywhere except NaN
  let single : @rive.Track = {
    target: 0,
    property: 13,
    keys: [@rive.Key::new(10, Float32(42.0))],
  }
  assert_true(@rive.sample(single, -5.0) == Some(Float32(42.0)))
  assert_true(@rive.sample(single, 10.0) == Some(Float32(42.0)))
  assert_true(@rive.sample(single, 99.0) == Some(Float32(42.0)))
  assert_true(@rive.sample(single, 0.0 / 0.0) == None)

  // Multi-segment: [10..20] Hold, [20..40] Linear, [40..60] CubicEase default
  let multi : @rive.Track = {
    target: 1,
    property: 13,
    keys: [
      @rive.Key::new(10, Float32(10.0), interpolation=Hold),
      @rive.Key::new(20, Float32(50.0), interpolation=Linear),
      @rive.Key::new(
        40,
        Float32(90.0),
        interpolation=Cubic,
        interpolator=Some(CubicEase(x1=0.42, y1=0.0, x2=0.58, y2=1.0)),
      ),
      @rive.Key::new(60, Float32(190.0), interpolation=Hold),
    ],
  }
  // Clamping before first and after last
  assert_close(expect_float(@rive.sample(multi, 0.0)), 10.0)
  assert_close(expect_float(@rive.sample(multi, 10.0)), 10.0)
  // Hold segment stays at 10.0 up to just before 20.0, then steps at 20.0
  assert_close(expect_float(@rive.sample(multi, 19.999)), 10.0)
  assert_close(expect_float(@rive.sample(multi, 20.0)), 50.0)
  // Linear segment [20..40]: 25% -> 60, 50% -> 70, 75% -> 80
  assert_close(expect_float(@rive.sample(multi, 25.0)), 60.0)
  assert_close(expect_float(@rive.sample(multi, 30.0)), 70.0)
  assert_close(expect_float(@rive.sample(multi, 35.0)), 80.0)
  assert_close(expect_float(@rive.sample(multi, 40.0)), 90.0)
  // Symmetric ease-in-out on [40..60]: midpoint = 140, slower near ends
  assert_close(expect_float(@rive.sample(multi, 50.0)), 140.0, tol=1.0e-4)
  let q1 = expect_float(@rive.sample(multi, 45.0))
  let q3 = expect_float(@rive.sample(multi, 55.0))
  assert_true(q1 > 90.0 && q1 < 115.0)
  assert_true(q3 > 165.0 && q3 < 190.0)
  assert_close(q1 - 90.0 + (q3 - 90.0), 100.0, tol=1.0e-3)
  assert_close(expect_float(@rive.sample(multi, 60.0)), 190.0)
  assert_close(expect_float(@rive.sample(multi, 120.0)), 190.0)

  // Flat-slope cubic triggers binary subdivision fallback without NaN
  let flat_cubic : @rive.Track = {
    target: 0,
    property: 13,
    keys: [
      @rive.Key::new(
        0,
        Float32(0.0),
        interpolation=Cubic,
        interpolator=Some(CubicEase(x1=0.0, y1=0.0, x2=0.0, y2=1.0)),
      ),
      @rive.Key::new(10, Float32(100.0)),
    ],
  }
  let v_flat = expect_float(@rive.sample(flat_cubic, 5.0))
  assert_true(!v_flat.is_nan() && v_flat > 50.0 && v_flat <= 100.0)

  // CubicValue uses absolute y1/y2 control points directly in value space
  let cubic_val : @rive.Track = {
    target: 0,
    property: 13,
    keys: [
      @rive.Key::new(
        0,
        Float32(0.0),
        interpolation=Cubic,
        interpolator=Some(
          CubicValue(x1=0.333333, y1=100.0, x2=0.666667, y2=100.0),
        ),
      ),
      @rive.Key::new(10, Float32(0.0)),
    ],
  }
  // B(0.5) = 0 + 3*0.25*0.5*100 + 3*0.25*0.5*100 + 0 = 75.0
  assert_close(expect_float(@rive.sample(cubic_val, 5.0)), 75.0, tol=1.0e-3)

  // Color overshoot from cubic y > 1.0 clamps channels cleanly to [0, 255]
  let overshoot_color : @rive.Track = {
    target: 0,
    property: 37,
    keys: [
      @rive.Key::new(
        0,
        Color(0xFF00_8000U),
        interpolation=Cubic,
        interpolator=Some(CubicEase(x1=0.3, y1=-1.0, x2=0.7, y2=2.0)),
      ),
      @rive.Key::new(10, Color(0xFFFF_FFFFU)),
    ],
  }
  let c_late = expect_color(@rive.sample(overshoot_color, 8.0))
  assert_eq((c_late >> 24) & 0xFFU, 0xFFU)
  assert_eq((c_late >> 8) & 0xFFU, 0xFFU)

  // Elastic interpolator: easeOut (period=0 fallback), easeIn, easeInOut, amplitude < 1
  let elastic_out : @rive.Track = {
    target: 0,
    property: 13,
    keys: [
      @rive.Key::new(
        0,
        Float32(0.0),
        interpolation=Elastic,
        interpolator=Some(Elastic(easing=1, amplitude=1.0, period=0.0)),
      ),
      @rive.Key::new(10, Float32(100.0)),
    ],
  }
  let e_mid = expect_float(@rive.sample(elastic_out, 5.0))
  assert_true(!e_mid.is_nan())

  let elastic_in_out : @rive.Track = {
    target: 0,
    property: 13,
    keys: [
      @rive.Key::new(
        0,
        Float32(0.0),
        interpolation=Elastic,
        interpolator=Some(Elastic(easing=2, amplitude=0.5, period=0.4)),
      ),
      @rive.Key::new(10, Float32(100.0)),
    ],
  }
  let e_q1 = expect_float(@rive.sample(elastic_in_out, 2.5))
  let e_q3 = expect_float(@rive.sample(elastic_in_out, 7.5))
  assert_true(!e_q1.is_nan() && !e_q3.is_nan())

  // ±Infinity clamp cleanly to first/last keyframes
  assert_close(expect_float(@rive.sample(multi, -1.0 / 0.0)), 10.0)
  assert_close(expect_float(@rive.sample(multi, 1.0 / 0.0)), 190.0)

  // Discrete value (Flag) holds even if interpolation is Linear
  let discrete : @rive.Track = {
    target: 0,
    property: 62,
    keys: [
      @rive.Key::new(0, Flag(false), interpolation=Linear),
      @rive.Key::new(10, Flag(true)),
    ],
  }
  assert_true(@rive.sample(discrete, 5.0) == Some(Flag(false)))
  assert_true(@rive.sample(discrete, 10.0) == Some(Flag(true)))

  // Duplicate-frame keyframes: segment (10, 20) interpolates from the LAST key at frame 10
  let dup_frames : @rive.Track = {
    target: 0,
    property: 13,
    keys: [
      @rive.Key::new(0, Float32(0.0), interpolation=Linear),
      @rive.Key::new(10, Float32(10.0), interpolation=Hold),
      @rive.Key::new(10, Float32(100.0), interpolation=Linear),
      @rive.Key::new(20, Float32(200.0)),
    ],
  }
  assert_close(expect_float(@rive.sample(dup_frames, 15.0)), 150.0)
}

///|
test "resolve keyframe curves per artboard and discard only damaged keyed objects" {
  let b = BinBuilder::new()
  b.write_header(7, 0, 0UL, [])
  b.write_varuint(23)
  b.write_varuint(0)
  // File-level ElasticInterpolator (must be ignored by artboard keyframes)
  b.write_varuint(174)
  b.write_varuint(405)
  b.write_varuint(1)
  b.write_varuint(406)
  b.write_f32_le(2.0)
  b.write_varuint(407)
  b.write_f32_le(0.3)
  b.write_varuint(0)

  // Artboard (slot 0)
  b.write_varuint(1)
  b.write_varuint(7)
  b.write_f32_le(320.0)
  b.write_varuint(8)
  b.write_f32_le(120.0)
  b.write_varuint(0)
  // Slots 1..4: Shapes
  for _ in 0..<4 {
    b.write_varuint(3)
    b.write_varuint(5)
    b.write_varuint(0)
    b.write_varuint(0)
  }
  // Slot 5: Artboard ElasticInterpolator
  b.write_varuint(174)
  b.write_varuint(5)
  b.write_varuint(0)
  b.write_varuint(405)
  b.write_varuint(1)
  b.write_varuint(406)
  b.write_f32_le(1.4)
  b.write_varuint(407)
  b.write_f32_le(0.35)
  b.write_varuint(0)
  // Slot 6: ScriptedInterpolator (972)
  b.write_varuint(972)
  b.write_varuint(5)
  b.write_varuint(0)
  b.write_varuint(0)

  // Clip 0 (60fps, 60 frames)
  b.write_varuint(31)
  b.write_varuint(55)
  b.write_string("Slide")
  b.write_varuint(56)
  b.write_varuint(60)
  b.write_varuint(57)
  b.write_varuint(60)
  b.write_varuint(0)

  for target, curve in [None, Some(0), Some(5), Some(6)] {
    for word in [25, 51, target + 1, 0, 26, 53, 13, 0, 30, 67, 0, 68, 4] {
      b.write_varuint(word)
    }
    if curve is Some(id) {
      b.write_varuint(69)
      b.write_varuint(id)
    }
    b.write_varuint(70)
    b.write_f32_le(60.0)
    for word in [0, 30, 67, 60, 68, 1, 70] {
      b.write_varuint(word)
    }
    b.write_f32_le(180.0)
    b.write_varuint(0)
  }

  let file = @rive.decode(b.to_bytes())
  // Raw decode objects stay untouched (all 4 KeyedObjects still present in file.objects).
  let mut keyed_count = 0
  for obj in file.objects {
    if obj.kind == 25 {
      keyed_count += 1
    }
  }
  assert_eq(keyed_count, 4)

  let clips = @rive.animations(file)
  assert_eq(clips.length(), 1)
  // Target 2 dropped; targets 1, 3, 4 survive cleanly.
  assert_eq(clips[0].tracks.map(fn(t) { t.target }), [1, 3, 4])
  // Target 1 (#68=4 omitted #69) -> exact linear 90.0 at frame 15
  assert_true(clips[0].tracks[0].keys[0].interpolation == Linear)
  assert_close(expect_float(@rive.sample(clips[0].tracks[0], 15.0)), 90.0)
  // Target 3 (#68=4, #69=5 Elastic) -> real elastic curve (differs from linear 90.0)
  assert_true(clips[0].tracks[1].keys[0].interpolation == Elastic)
  assert_true(
    (expect_float(@rive.sample(clips[0].tracks[1], 15.0)) - 90.0).abs() > 10.0,
  )
  // Target 4 (#68=4, #69=6 ScriptedInterpolator) -> safe linear, no script execution
  assert_true(clips[0].tracks[2].keys[0].interpolation == Linear)
  assert_close(expect_float(@rive.sample(clips[0].tracks[2], 15.0)), 90.0)
}
