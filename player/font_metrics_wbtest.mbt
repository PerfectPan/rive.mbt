///|
fn be16(v : Int32) -> Array[Byte] {
  [((v >> 8) & 0xFF).to_byte(), (v & 0xFF).to_byte()]
}

///|
fn be32(v : Int32) -> Array[Byte] {
  [
    ((v >> 24) & 0xFF).to_byte(),
    ((v >> 16) & 0xFF).to_byte(),
    ((v >> 8) & 0xFF).to_byte(),
    (v & 0xFF).to_byte(),
  ]
}

///|
fn put(out : Array[Byte], part : Array[Byte]) -> Unit {
  for b in part {
    out.push(b)
  }
}

///|
fn test_bytes(parts : Array[Array[Byte]]) -> Bytes {
  let out : Array[Byte] = []
  for part in parts {
    put(out, part)
  }
  Bytes::from_array(out)
}

///|
/// `left` followed by `right`.
fn test_after(left : Bytes, right : Bytes) -> Bytes {
  let out : Array[Byte] = []
  for i in 0..<left.length() {
    out.push(left[i])
  }
  for i in 0..<right.length() {
    out.push(right[i])
  }
  Bytes::from_array(out)
}

///|
fn test_tag(name : String) -> UInt32 {
  let chars = name.to_array()
  (chars[0].to_uint() << 24) |
  (chars[1].to_uint() << 16) |
  (chars[2].to_uint() << 8) |
  chars[3].to_uint()
}

///|
/// A simple glyph of one contour around a box 400 units wide whose outline
/// runs from `low` to `high`, y-up from the baseline, drawn with long
/// on-curve points. Its header declares the box `declared_low..declared_high`.
fn test_glyph(
  low : Int32,
  high : Int32,
  declared_low : Int32,
  declared_high : Int32,
) -> Bytes {
  test_bytes([
    be16(1),
    be16(0),
    be16(declared_low),
    be16(400),
    be16(declared_high),
    be16(3),
    be16(0),
    [1, 1, 1, 1],
    be16(0),
    be16(400),
    be16(0),
    be16(-400),
    be16(low),
    be16(0),
    be16(high - low),
    be16(0),
  ])
}

///|
/// An fvar table with no axes, which is all it takes to mark a font variable.
fn test_fvar() -> Bytes {
  Bytes::from_array(Array::makei(16, fn(_) { b'\x00' }))
}

///|
/// A TrueType file with 1000 units per em, ascender 800 and descender -200
/// around the tables a case supplies. Every glyph advances 500 units except
/// the last one, a space, which advances 250. `loca` picks the loca table:
/// 1 long and valid, 0 short and valid, -1 short with the entry that ends
/// glyph 8, H, pointing past glyf.
fn test_sfnt(
  tables : Array[(UInt32, Bytes)],
  glyphs : Array[Bytes],
  loca~ : Int32 = 1,
) -> Bytes {
  let count = glyphs.length()
  let head = test_bytes([
    be32(0x00010000),
    be32(0x00010000),
    be32(0),
    be32(0x5F0F3CF5),
    be16(0),
    be16(1000),
    be32(0),
    be32(0),
    be32(0),
    be32(0),
    be16(0),
    be16(-200),
    be16(800),
    be16(800),
    be16(0),
    be16(8),
    be16(2),
    be16(if loca == 1 { 1 } else { 0 }),
    be16(0),
  ])
  let hhea = test_bytes([
    be32(0x00010000),
    be16(800),
    be16(-200),
    be16(0),
    be16(500),
    be16(0),
    be16(0),
    be16(400),
    be16(1),
    be16(0),
    be16(0),
    be32(0),
    be32(0),
    be16(0),
    be16(count),
  ])
  let maxp = test_bytes([be32(0x00010000), be16(count)])
  let hmtx : Array[Byte] = []
  let loca_bytes : Array[Byte] = []
  let glyf : Array[Byte] = []
  for i, glyph in glyphs {
    put(hmtx, be16(if i + 1 == count { 250 } else { 500 }))
    put(hmtx, be16(0))
    if loca == 1 {
      put(loca_bytes, be32(glyf.length()))
    } else if loca == -1 && i == 9 {
      put(loca_bytes, be16(0xFFFF))
    } else {
      put(loca_bytes, be16(glyf.length() / 2))
    }
    for b in glyph {
      glyf.push(b)
    }
  }
  if loca == 1 {
    put(loca_bytes, be32(0))
  } else if loca == 0 {
    put(loca_bytes, be16(glyf.length() / 2))
  } else {
    put(loca_bytes, be16(0xFFFF))
  }
  let all : Array[(UInt32, Bytes)] = [
    (test_tag("head"), head),
    (test_tag("hhea"), hhea),
    (test_tag("maxp"), maxp),
    (test_tag("hmtx"), Bytes::from_array(hmtx)),
    (test_tag("loca"), Bytes::from_array(loca_bytes)),
    (test_tag("glyf"), Bytes::from_array(glyf)),
  ]
  for table in tables {
    all.push(table)
  }
  all.sort_by(fn(a, b) { a.0.compare(b.0) })
  let out : Array[Byte] = []
  put(out, be32(0x00010000))
  put(out, be16(all.length()))
  put(out, be16(0))
  put(out, be16(0))
  put(out, be16(0))
  let mut offset = 12 + all.length() * 16
  for (tag, body) in all {
    put(out, be32(tag.reinterpret_as_int()))
    put(out, be32(0))
    put(out, be32(offset))
    put(out, be32(body.length()))
    offset += body.length()
  }
  for (_, body) in all {
    for i in 0..<body.length() {
      out.push(body[i])
    }
  }
  Bytes::from_array(out)
}

///|
/// 54 glyphs for A to Z (1..26), a to z (27..52) and a space (53). Each
/// outline is drawn between `low` and `high` and declares the same box,
/// except x (50), which is 200 shorter, and g (33) and p (42), which also
/// drop 200 below the baseline.
fn test_glyphs(low : Int32, high : Int32) -> Array[Bytes] {
  Array::makei(54, fn(i) {
    if i == 53 {
      b""
    } else if i == 50 {
      test_glyph(low, high - 200, low, high - 200)
    } else if i == 33 || i == 42 {
      test_glyph(low - 200, high - 200, low - 200, high - 200)
    } else {
      test_glyph(low, high, low, high)
    }
  })
}

///|
/// The body of a format 4 subtable: one segment per `(start, end, delta)`.
/// `declared` replaces the length it reports for itself when it is not -1.
fn test_cmap4_body(
  segments : Array[(Int32, Int32, Int32)],
  declared : Int32,
) -> Bytes {
  let out : Array[Byte] = []
  put(out, be16(4))
  put(
    out,
    be16(if declared < 0 { 16 + segments.length() * 8 } else { declared }),
  )
  put(out, be16(0))
  put(out, be16(segments.length() * 2))
  put(out, be16(2))
  put(out, be16(0))
  put(out, be16(0))
  for (_, end, _) in segments {
    put(out, be16(end))
  }
  put(out, be16(0))
  for (start, _, _) in segments {
    put(out, be16(start))
  }
  for (_, _, delta) in segments {
    put(out, be16(delta))
  }
  for _ in segments {
    put(out, be16(0))
  }
  Bytes::from_array(out)
}

///|
/// The body of a format 12 subtable: one group per `(start, end, first glyph)`.
/// `declared` replaces the length it reports for itself when it is not -1.
fn test_cmap12_body(
  groups : Array[(Int32, Int32, Int32)],
  declared : Int32,
) -> Bytes {
  let out : Array[Byte] = []
  put(out, be16(12))
  put(out, be16(0))
  put(
    out,
    be32(if declared < 0 { 16 + groups.length() * 12 } else { declared }),
  )
  put(out, be32(0))
  put(out, be32(groups.length()))
  for (start, end, first) in groups {
    put(out, be32(start))
    put(out, be32(end))
    put(out, be32(first))
  }
  Bytes::from_array(out)
}

///|
/// A cmap with one encoding record per `(platform, encoding, subtable)`.
fn test_cmap_of(records : Array[(Int32, Int32, Bytes)]) -> Bytes {
  let out : Array[Byte] = []
  put(out, be16(0))
  put(out, be16(records.length()))
  let mut offset = 4 + records.length() * 8
  for (platform, encoding, body) in records {
    put(out, be16(platform))
    put(out, be16(encoding))
    put(out, be32(offset))
    offset += body.length()
  }
  for (_, _, body) in records {
    for i in 0..<body.length() {
      out.push(body[i])
    }
  }
  Bytes::from_array(out)
}

///|
/// The space, A to Z and a to z of `test_glyphs`, in a format 4 cmap.
fn test_cmap() -> Bytes {
  test_cmap_of([
    (3, 1, test_cmap4_body([(32, 32, 21), (65, 90, -64), (97, 122, -70)], -1)),
  ])
}

///|
/// A GPOS table with no scripts, one `kern` feature and one lookup of
/// `lookup_type` holding the subtable bodies in order.
fn test_gpos(lookup_type : Int32, subtables : Array[Bytes]) -> Bytes {
  let out : Array[Byte] = []
  // The script, feature and lookup lists follow the header in that order.
  put(out, be32(0x00010000))
  put(out, be16(10))
  put(out, be16(12))
  put(out, be16(26))
  put(out, be16(0))
  // One feature, whose table sits right after the list.
  put(out, be16(1))
  put(out, be32(0x6B65726E))
  put(out, be16(8))
  put(out, be16(0))
  put(out, be16(1))
  put(out, be16(0))
  // One lookup, again right after its list.
  put(out, be16(1))
  put(out, be16(4))
  put(out, be16(lookup_type))
  put(out, be16(0))
  put(out, be16(subtables.length()))
  let mut offset = 6 + subtables.length() * 2
  for body in subtables {
    put(out, be16(offset))
    offset += body.length()
  }
  for body in subtables {
    for i in 0..<body.length() {
      out.push(body[i])
    }
  }
  Bytes::from_array(out)
}

///|
/// A PairPos subtable of format 1 listing the `(second glyph, xAdvance)` pairs
/// of the one glyph it covers.
fn test_pair_pos(covered : Int32, pairs : Array[(Int32, Int32)]) -> Bytes {
  let set : Array[Byte] = []
  put(set, be16(pairs.length()))
  for (second, advance) in pairs {
    put(set, be16(second))
    put(set, be16(advance))
  }
  // The header is six 16-bit fields: the format, a coverage offset, two value
  // formats, the pair set count and one pair set offset.
  test_bytes([
    be16(1),
    be16(12 + set.length()),
    be16(4),
    be16(0),
    be16(1),
    be16(12),
    set,
    be16(1),
    be16(1),
    be16(covered),
  ])
}

///|
/// A PairPos subtable of format 2 covering glyphs 1 and 2. Glyphs 1 and 2 are
/// left classes 0 and 1, glyphs 2 and 3 are right classes 0 and 1, and
/// `records` holds class1Record[class 1][class 2] on.
fn test_pair_pos_classes(records : Array[Int32]) -> Bytes {
  let values : Array[Byte] = []
  for record in records {
    put(values, be16(record))
  }
  test_bytes([
    // The header of eight 16-bit fields, then the records right after it.
    be16(2),
    be16(44),
    be16(4),
    be16(0),
    be16(24),
    be16(34),
    be16(2),
    be16(2),
    values,
    // ClassDef format 1: a start glyph, a count and one class per glyph.
    be16(1),
    be16(1),
    be16(2),
    be16(0),
    be16(1),
    be16(1),
    be16(2),
    be16(2),
    be16(0),
    be16(1),
    be16(1),
    be16(2),
    be16(1),
    be16(2),
  ])
}

///|
/// An Extension subtable of format 1 standing for a PairPos right after it.
fn test_extension(pair_pos : Bytes) -> Bytes {
  test_after(test_bytes([be16(1), be16(2), be32(8)]), pair_pos)
}

///|
/// A font read from `tables`, a cmap included, over the glyphs
/// `test_glyphs(0, 700)` draws.
fn test_font(tables : Array[(UInt32, Bytes)]) -> SfntFont? {
  let all : Array[(UInt32, Bytes)] = [(test_tag("cmap"), test_cmap())]
  for table in tables {
    all.push(table)
  }
  parse_sfnt_font(test_sfnt(all, test_glyphs(0, 700)))
}

///|
/// The media carrying `data` as font asset 0.
fn test_font_media(data : Bytes) -> Media {
  let asset : FileAsset = {
    kind: 141,
    info: {
      asset_id: 0U,
      name: "Test",
      image: false,
      width: 0.0,
      height: 0.0,
      bytes: data.length(),
    },
    data,
    filter: 0,
    wrap_x: 0,
    wrap_y: 0,
  }
  { assets: [asset], meshes: Map([]), }
}

///|
/// The media carrying a readable font whose glyphs draw `low..high`, with a
/// cmap and whatever else `tables` adds.
fn test_media(
  low : Int32,
  high : Int32,
  tables : Array[(UInt32, Bytes)],
) -> Media {
  let all : Array[(UInt32, Bytes)] = [(test_tag("cmap"), test_cmap())]
  for table in tables {
    all.push(table)
  }
  test_font_media(test_sfnt(all, test_glyphs(low, high)))
}

///|
/// A Text of one run at 100 units per em drawn with font asset 0, with extra
/// property values of the Text and of its style.
fn test_text_frame(
  text : String,
  text_props : Array[(Int32, @rive.RivValue)],
  style_props : Array[(Int32, @rive.RivValue)],
) -> Frame {
  let text_fields : Array[(Int32, @rive.RivValue)] = [(5, @rive.Uint(0U))]
  for field in text_props {
    text_fields.push(field)
  }
  let style_fields : Array[(Int32, @rive.RivValue)] = [
    (5, @rive.Uint(1U)),
    (274, @rive.Float32(100.0)),
    (279, @rive.Uint(0U)),
  ]
  for field in style_props {
    style_fields.push(field)
  }
  txt_frame([
    txt_obj(1, [(7, @rive.Float32(500.0)), (8, @rive.Float32(500.0))]),
    txt_obj(134, text_fields),
    txt_obj(137, style_fields),
    txt_obj(135, [
      (5, @rive.Uint(1U)),
      (272, @rive.Uint(2U)),
      (268, @rive.Text(text)),
    ]),
  ])
}

///|
fn ink_of(font : SfntFont, glyph : Int32) -> (Double, Double)? {
  let budget : Ref[Int32] = Ref(SFNT_MAX_OUTLINE_PARTS)
  font.glyph_ink(glyph, budget)
}

///|
/// Why: the constant estimate multiplies, so its result is not exact.
fn near(actual : Double, expected : Double) -> Unit raise {
  if (actual - expected).abs() >= 1.0e-9 {
    fail("expected \{expected}, got \{actual}")
  }
}

///|
test "a ClassDef format 1 table starts at glyph 5 and contains two classes" {
  let table = b"\x00\x01\x00\x05\x00\x02\x00\x07\x00\x03"
  assert_eq(sfnt_class_of(table, 0, table.length(), 5), 7)
  assert_eq(sfnt_class_of(table, 0, table.length(), 6), 3)
  assert_eq(sfnt_class_of(table, 0, table.length(), 7), 0)
  assert_eq(sfnt_class_of(table, 0, 5, 5), 0)
}

///|
test "a ClassDef format 2 table classes the glyphs of its ranges only" {
  // One range: glyphs 10..20 are class 4.
  let table = b"\x00\x02\x00\x01\x00\x0a\x00\x14\x00\x04"
  assert_eq(sfnt_class_of(table, 0, table.length(), 10), 4)
  assert_eq(sfnt_class_of(table, 0, table.length(), 20), 4)
  assert_eq(sfnt_class_of(table, 0, table.length(), 21), 0)
  assert_eq(sfnt_class_of(table, 0, table.length() - 1, 15), 0)
  // A format the file does not define gives every glyph class 0.
  assert_eq(
    sfnt_class_of(b"\x00\x03\x00\x01\x00\x0a\x00\x14\x00\x04", 0, 10, 12),
    0,
  )
}

///|
test "a coverage table finds a glyph by list and by range" {
  // Format 1 lists glyphs 3, 9 and 11.
  let list = b"\x00\x01\x00\x03\x00\x03\x00\x09\x00\x0b"
  assert_eq(sfnt_coverage_index(list, 0, list.length(), 9), 1)
  assert_eq(sfnt_coverage_index(list, 0, list.length(), 10), -1)
  assert_eq(sfnt_coverage_index(list, 0, 7, 9), -1)
  // Format 2 has one range, 20..22, at coverage index 5.
  let ranges = b"\x00\x02\x00\x01\x00\x14\x00\x16\x00\x05"
  assert_eq(sfnt_coverage_index(ranges, 0, ranges.length(), 21), 6)
  assert_eq(sfnt_coverage_index(ranges, 0, ranges.length(), 23), -1)
}

///|
test "a cmap is read only within the length its subtable declares" {
  // An incomplete cmap header has no records.
  inspect(sfnt_pick_cmap(b"\x00\x00", 0, 2) is None, content="true")
  inspect(sfnt_pick_cmap(b"", 0, 0) is None, content="true")
  // One format 4 segment claiming 24 bytes in a table of 28: its body would
  // reach past the cmap table, so it is not used.
  let beyond = b"\x00\x00\x00\x01\x00\x03\x00\x01\x00\x00\x00\x0c\x00\x04\x00\x18\x00\x00\x00\x02\x00\x00\x00\x00\x00\x00\x00\xff"
  inspect(sfnt_pick_cmap(beyond, 0, beyond.length()) is None, content="true")
  let glyphs = test_glyphs(0, 700)
  // One format 4 segment needs 24 bytes and one format 12 group needs 28: a
  // subtable that declares less is passed over, and with it the font.
  for
    cmap in [
      test_cmap_of([(3, 1, test_cmap4_body([(65, 90, -64)], 14))]),
      test_cmap_of([(3, 1, test_cmap4_body([(65, 90, -64)], 23))]),
      test_cmap_of([(3, 10, test_cmap12_body([(65, 90, 1)], 16))]),
      test_cmap_of([(3, 10, test_cmap12_body([(65, 90, 1)], 27))]),
    ] {
    let font = test_sfnt([(test_tag("cmap"), cmap)], glyphs)
    inspect(parse_sfnt_font(font) is None, content="true")
  }
  for
    cmap in [
      test_cmap_of([(3, 1, test_cmap4_body([(65, 90, -64)], 24))]),
      test_cmap_of([(3, 10, test_cmap12_body([(65, 90, 1)], 28))]),
    ] {
    let font = test_sfnt([(test_tag("cmap"), cmap)], glyphs)
    inspect(parse_sfnt_font(font) is Some(_), content="true")
  }
}

///|
test "characters resolve through format 4 and format 12 and miss outside them" {
  guard test_font([(test_tag("cmap"), test_cmap())]) is Some(font) else {
    fail("unreadable font")
  }
  assert_eq(font.cmap_fmt, 4)
  assert_eq(font.char_glyph('A'.to_int()), 1)
  assert_eq(font.char_glyph('H'.to_int()), 8)
  assert_eq(font.char_glyph('Z'.to_int()), 26)
  assert_eq(font.char_glyph('a'.to_int()), 27)
  assert_eq(font.char_glyph(' '.to_int()), 53)
  assert_eq(font.char_glyph(0x4E2D), -1)
  assert_eq(font.char_glyph(-1), -1)
  assert_eq(font.glyph_advance(8), 0.5)
  assert_eq(font.glyph_advance(53), 0.25)

  // Only the format 12 group maps A to 7; what it leaves out stays unmapped.
  let wide_cmap = test_cmap_of([(3, 10, test_cmap12_body([(65, 65, 7)], -1))])
  guard test_font([(test_tag("cmap"), wide_cmap)]) is Some(wide) else {
    fail("unreadable font")
  }
  assert_eq(wide.cmap_fmt, 12)
  assert_eq(wide.char_glyph('A'.to_int()), 7)
  assert_eq(wide.char_glyph('B'.to_int()), -1)

  // A format 12 subtable covers every character, so a format 4 listed after
  // it is not read: the lower case that one maps stays unmapped.
  let both = test_cmap_of([
    (3, 10, test_cmap12_body([(65, 90, 1)], -1)),
    (3, 1, test_cmap4_body([(97, 122, -70)], -1)),
  ])
  guard test_font([(test_tag("cmap"), both)]) is Some(shadowed) else {
    fail("unreadable font")
  }
  assert_eq(shadowed.char_glyph('A'.to_int()), 1)
  assert_eq(shadowed.char_glyph('a'.to_int()), -1)
}

///|
test "cap and x height come from the H and x outlines and a space draws nothing" {
  guard test_font([(test_tag("cmap"), test_cmap())]) is Some(font) else {
    fail("unreadable font")
  }
  assert_eq(font.variable, false)
  assert_eq(font.ascent, 0.8)
  assert_eq(font.descent, 0.2)
  assert_eq(font.cap_height, 0.7)
  assert_eq(font.x_height, 0.5)
  // The outline of a glyph, y-down from its baseline.
  guard ink_of(font, 50) is Some((top, bottom)) else { fail("no ink") }
  assert_eq(top, -0.5)
  assert_eq(bottom, 0.0)
  guard ink_of(font, 33) is Some((top, bottom)) else { fail("no ink") }
  assert_eq(top, -0.5)
  assert_eq(bottom, 0.2)
  inspect(ink_of(font, 53) is None, content="true")
  inspect(ink_of(font, 999) is None, content="true")
}

///|
test "glyph records that a loca entry ends past glyf are left unread" {
  let glyphs = test_glyphs(0, 700)
  let tables : Array[(UInt32, Bytes)] = [(test_tag("cmap"), test_cmap())]
  // Short loca entries that stay inside glyf read like long ones.
  guard parse_sfnt_font(test_sfnt(tables, glyphs, loca=0)) is Some(short) else {
    fail("unreadable font")
  }
  assert_eq(short.cap_height, 0.7)
  inspect(ink_of(short, 8) is Some(_), content="true")
  // The entry that ends glyph 8 points past glyf: its record is left unread,
  // while the widths and the characters, which come from other tables, still
  // resolve and the glyphs around it keep their outlines.
  guard parse_sfnt_font(test_sfnt(tables, glyphs, loca=-1)) is Some(beyond) else {
    fail("unreadable font")
  }
  assert_eq(beyond.char_glyph('H'.to_int()), 8)
  assert_eq(beyond.glyph_advance(8), 0.5)
  inspect(ink_of(beyond, 7) is Some(_), content="true")
  inspect(ink_of(beyond, 8) is None, content="true")
  inspect(ink_of(beyond, 9) is None, content="true")
  let (span_start, span_end) = beyond.glyph_span(8)
  assert_eq(span_start, -1)
  assert_eq(span_end, -1)
  // With no outline and no OS/2 table the cap height is the ascent.
  assert_eq(beyond.cap_height, 0.8)

  // A glyph record shorter than its header of ten bytes is not read at all.
  // Here the long loca entries span one byte at the end of the file.
  guard test_font([]) is Some(font) else { fail("unreadable font") }
  let damaged : SfntFont = {
    ..font,
    data: b"\x00\x00\x00\x00\x00\x00\x00\x01\x00",
    loca_stride: 4,
    loca_off: 0,
    glyf_off: 8,
    glyf_end: 9,
    num_glyphs: 1,
    variable: true,
  }
  let (span_start, span_end) = damaged.glyph_span(0)
  assert_eq(span_start, 8)
  assert_eq(span_end, 9)
  inspect(ink_of(damaged, 0) is None, content="true")
}

///|
test "a variable font is read from its points and a static one from its header" {
  // The header of every glyph claims the box -100..900 while its points draw
  // 0..700.
  let stale = Array::makei(54, fn(i) {
    if i == 53 {
      b""
    } else {
      test_glyph(0, 700, -100, 900)
    }
  })
  let cmap : (UInt32, Bytes) = (test_tag("cmap"), test_cmap())
  let fvar : (UInt32, Bytes) = (test_tag("fvar"), test_fvar())
  guard parse_sfnt_font(test_sfnt([cmap, fvar], stale)) is Some(variable) else {
    fail("unreadable font")
  }
  assert_eq(variable.variable, true)
  // The outlines are the ones drawn, not the ones announced.
  assert_eq(variable.cap_height, 0.7)
  assert_eq(variable.x_height, 0.7)
  guard ink_of(variable, 50) is Some((top, bottom)) else { fail("no ink") }
  assert_eq(top, -0.7)
  assert_eq(bottom, 0.0)

  // The same file without fvar is static and its header box is its outline.
  guard parse_sfnt_font(test_sfnt([cmap], stale)) is Some(fixed) else {
    fail("unreadable font")
  }
  assert_eq(fixed.variable, false)
  assert_eq(fixed.cap_height, 0.9)
  assert_eq(fixed.x_height, 0.9)
}

///|
test "a variable font takes the cap and x height OS/2 declares" {
  // OS/2 version 4 with sxHeight 543 at 86 and sCapHeight 733 at 88.
  let os2 : Array[Byte] = Array::makei(96, fn(_) { b'\x00' })
  os2[1] = b'\x04'
  os2[86] = b'\x02'
  os2[87] = b'\x1f'
  os2[88] = b'\x02'
  os2[89] = b'\xdd'
  let tables : Array[(UInt32, Bytes)] = [
    (test_tag("cmap"), test_cmap()),
    (test_tag("fvar"), test_fvar()),
    (test_tag("OS/2"), Bytes::from_array(os2)),
  ]
  guard parse_sfnt_font(test_sfnt(tables, test_glyphs(0, 700))) is Some(font) else {
    fail("unreadable font")
  }
  assert_eq(font.cap_height, 0.733)
  assert_eq(font.x_height, 0.543)
}

///|
/// A composite glyph whose header declares the box `low..high` and whose
/// component records are `parts`.
fn test_composite(low : Int32, high : Int32, parts : Array[Bytes]) -> Bytes {
  let out : Array[Byte] = []
  put(out, be16(-1))
  put(out, be16(0))
  put(out, be16(low))
  put(out, be16(400))
  put(out, be16(high))
  for part in parts {
    for i in 0..<part.length() {
      out.push(part[i])
    }
  }
  Bytes::from_array(out)
}

///|
/// One component record: flags, the glyph it places and its two arguments
/// as 16-bit words or as bytes, whichever `words` picks, then a transform.
fn test_component(
  flags : Int32,
  glyph : Int32,
  words : Bool,
  x : Int32,
  y : Int32,
  transform : Array[Int32],
) -> Bytes {
  let out : Array[Byte] = []
  put(out, be16(flags))
  put(out, be16(glyph))
  if words {
    put(out, be16(x))
    put(out, be16(y))
  } else {
    out.push((x & 0xFF).to_byte())
    out.push((y & 0xFF).to_byte())
  }
  for value in transform {
    put(out, be16(value))
  }
  Bytes::from_array(out)
}

///|
fn composite_ink(
  glyphs : Array[Bytes],
  glyph : Int32,
) -> (Double, Double)? raise {
  let tables : Array[(UInt32, Bytes)] = [
    (test_tag("cmap"), test_cmap()),
    (test_tag("fvar"), test_fvar()),
  ]
  // The fvar table makes the points the outline that is read.
  guard parse_sfnt_font(test_sfnt(tables, glyphs)) is Some(font) else {
    fail("unreadable font")
  }
  ink_of(font, glyph)
}

///|
test "a composite glyph covers its components under their offsets and transforms" {
  // Flag 0x1: 16-bit arguments. Flag 0x2: they are an x and a y offset.
  // Flag 0x20: more components follow.
  let words = 0x03
  let more_words = 0x23
  // Glyph 1 is glyph 0 once moved 200 down and once moved 300 up, which
  // spans -200..1000. Its header claims -100..900.
  let glyphs = test_glyphs(0, 700)
  glyphs[1] = test_composite(-100, 900, [
    test_component(more_words, 0, true, 0, -200, []),
    test_component(words, 0, true, 0, 300, []),
  ])
  // Glyph 2 moves glyph 0 down 50 with two signed byte arguments.
  glyphs[2] = test_composite(-100, 900, [
    test_component(0x02, 0, false, 0, -50, []),
  ])
  // Glyph 3 has a two-by-two transform, xscale, scale01, scale10 and yscale
  // in that order: y' = x / 2 + y, which lifts the right edge to 900.
  glyphs[3] = test_composite(-100, 900, [
    test_component(0x82, 0, false, 0, 0, [16384, 8192, 0, 16384]),
  ])
  guard composite_ink(glyphs, 1) is Some((top, bottom)) else { fail("no ink") }
  assert_eq(top, -1.0)
  assert_eq(bottom, 0.2)
  guard composite_ink(glyphs, 2) is Some((top, bottom)) else { fail("no ink") }
  assert_eq(top, -0.65)
  assert_eq(bottom, 0.05)
  guard composite_ink(glyphs, 3) is Some((top, bottom)) else { fail("no ink") }
  assert_eq(top, -0.9)
  assert_eq(bottom, 0.0)

  // Without flag 0x2 the arguments are point numbers to match, which is not
  // read: the header box of the glyph stands in for its outline.
  let matched = test_glyphs(0, 700)
  matched[1] = test_composite(-100, 900, [
    test_component(0x00, 0, false, 1, 2, []),
  ])
  guard composite_ink(matched, 1) is Some((top, bottom)) else { fail("no ink") }
  assert_eq(top, -0.9)
  assert_eq(bottom, 0.1)

  // A composite that nests itself is given up once its parts budget is spent.
  // Its points then stay unread and its header box stands in for them.
  let nested = test_glyphs(0, 700)
  nested[1] = test_composite(0, 700, [test_component(words, 1, true, 0, 0, [])])
  guard composite_ink(nested, 1) is Some((top, bottom)) else { fail("no ink") }
  assert_eq(top, -0.7)
  assert_eq(bottom, 0.0)
}

///|
test "kerning stops at the subtable that has the pair" {
  // Both subtables cover glyph 1. The first lists only its pair with 2, so
  // the pair with 3 comes from the second.
  let gpos = test_gpos(2, [
    test_pair_pos(1, [(2, -40)]),
    test_pair_pos(1, [(3, 10)]),
  ])
  guard test_font([(test_tag("GPOS"), gpos)]) is Some(font) else {
    fail("unreadable font")
  }
  assert_eq(font.kern_pair(1, 2), -0.04)
  assert_eq(font.kern_pair(1, 3), 0.01)
  assert_eq(font.kern_pair(1, 4), 0.0)
  assert_eq(font.kern_pair(3, 2), 0.0)
  // Without a GPOS table nothing kerns.
  guard test_font([]) is Some(plain) else { fail("unreadable font") }
  assert_eq(plain.kern_pair(1, 2), 0.0)
}

///|
test "class kerning reads each ClassDef from its start glyph" {
  let gpos = test_gpos(2, [test_pair_pos_classes([0, -40, 10, 0])])
  guard test_font([(test_tag("GPOS"), gpos)]) is Some(font) else {
    fail("unreadable font")
  }
  // Glyphs 1 and 2 are left classes 0 and 1; glyphs 2 and 3 right classes 0 and 1.
  assert_eq(font.kern_pair(1, 3), -0.04)
  assert_eq(font.kern_pair(2, 2), 0.01)
  assert_eq(font.kern_pair(1, 2), 0.0)
  // Class 0 is every other glyph on the right.
  assert_eq(font.kern_pair(2, 4), 0.01)
  // A glyph outside the coverage is not positioned.
  assert_eq(font.kern_pair(3, 3), 0.0)
}

///|
test "an extension lookup reaches the pair positioning it points at" {
  let gpos = test_gpos(9, [test_extension(test_pair_pos(8, [(8, -100)]))])
  guard test_font([(test_tag("GPOS"), gpos)]) is Some(font) else {
    fail("unreadable font")
  }
  assert_eq(font.kern_pair(8, 8), -0.1)
  assert_eq(font.kern_pair(8, 1), 0.0)
}

///|
test "text with an embedded font is measured from its glyphs and trimmed" {
  let media = test_media(0, 700, [])
  // Each line is 100 tall: an ascent of 80 and a descent of 20. The packed
  // trim holds the top edge in its low byte and the bottom edge above it.
  for
    (packed, height) in [
      (0U, 200.0),
      // Cap height 70 and the alphabetic baseline take 10 and 20.
      (257U, 170.0),
      // The x height of 50 takes 30, on top of the descent of 20.
      (258U, 150.0),
      // The highest outline of Hx is the cap and the lowest of g its descent.
      (771U, 190.0),
      // The natural descent leaves a line of natural height untouched.
      (512U, 200.0),
      // Trimming only the top keeps the whole descent below.
      (1U, 190.0),
      // An edge the file did not define reads as the x height.
      (9U, 170.0),
    ] {
    let f = test_text_frame("Hx\ng", [(1026, @rive.Uint(packed))], [])
    let (width, measured) = estimate_text_intrinsic(f, 1, media~)
    assert_eq(width, 100.0)
    assert_eq(measured, height)
  }
  // A last line of only a space still loses its descent to an alphabetic trim.
  let spaces = test_text_frame("H \n ", [(1026, @rive.Uint(257U))], [])
  let (width, measured) = estimate_text_intrinsic(spaces, 1, media~)
  assert_eq(width, 50.0)
  assert_eq(measured, 170.0)
  // An edge that is animated or bound replaces its byte of the packed value.
  let f = test_text_frame("Hx\ng", [(1026, @rive.Uint(257U))], [])
  f.pose[(1, 1027)] = @rive.Uint(2U)
  let (_, measured) = estimate_text_intrinsic(f, 1, media~)
  assert_eq(measured, 150.0)
}

///|
test "the measurement follows kerning, line height, spacing, wrapping and origin" {
  let media = test_media(0, 700, [])
  let kerned = test_media(0, 700, [
    (test_tag("GPOS"), test_gpos(2, [test_pair_pos(8, [(8, -100)])])),
  ])
  // Glyphs that reach only 600: the cap height of this font is 60.
  let outlined = test_media(200, 600, [])
  let f64 = fn(v : Double) { @rive.Float32(v) }
  let u = fn(v : Int32) { @rive.Uint(v.reinterpret_as_uint()) }
  for
    (text, text_props, style_props, source, width, height) in [
      // Kerning between the two H narrows the line by a tenth of its size.
      ("HH", [], [], kerned, 90.0, 100.0),
      ("Hi", [], [], media, 100.0, 100.0),
      // A custom line height of 150 keeps the font ascent on the first line.
      ("Hx\ng", [], [(370, f64(150.0))], media, 100.0, 260.0),
      // The paragraph spacing opens between the two paragraphs.
      ("Hx\ng", [(371, f64(8.0))], [], media, 100.0, 208.0),
      // A line separator breaks the line without opening the spacing.
      ("Hx\u{2028}g", [(371, f64(8.0))], [], media, 100.0, 200.0),
      // A baseline origin measures from the first baseline down.
      ("Hx\ng", [(377, u(1))], [], media, 100.0, 120.0),
      // Letter spacing follows every character, the last one included.
      ("Hi", [], [(390, f64(10.0))], media, 120.0, 100.0),
      // An autoHeight box wraps at its width and keeps that width.
      ("Hi Hi Hi", [(284, u(1)), (285, f64(180.0))], [], media, 180.0, 300.0),
      // The same text in an autoWidth box stays on one line.
      ("Hi Hi Hi", [], [], media, 350.0, 100.0),
      // A run the font has no glyph for keeps the estimated advance.
      ("H中", [], [], media, 150.0, 100.0),
      // A trim to the cap height follows the outlines of the font.
      ("H", [(1026, u(257))], [], outlined, 50.0, 60.0),
    ] {
    let f = test_text_frame(text, text_props, style_props)
    let (measured_width, measured_height) = estimate_text_intrinsic(
      f,
      1,
      media=source,
    )
    assert_eq(measured_width, width)
    assert_eq(measured_height, height)
  }
}

///|
test "a fixed box keeps its size and an unreadable font the constant estimate" {
  let glyphs = test_glyphs(0, 700)
  let whole = test_sfnt([(test_tag("cmap"), test_cmap())], glyphs)
  // The file cut in half.
  let half : Array[Byte] = []
  for i in 0..<(whole.length() / 2) {
    half.push(whole[i])
  }
  let f = test_text_frame("Hi", [], [])
  // Why: two characters at 0.58 em and a line of 1.2 em is the estimate text
  // without a readable font has always had.
  let cut_cmap = test_cmap_of([(3, 1, test_cmap4_body([(65, 90, -64)], 14))])
  for
    unreadable in [
      b"",
      b"\x00\x01\x00\x00\x00\x00\x00\x00",
      test_sfnt([], glyphs),
      test_sfnt([(test_tag("cmap"), b"\x00\x00\x00\x00")], glyphs),
      test_sfnt([(test_tag("cmap"), cut_cmap)], glyphs),
      Bytes::from_array(half),
    ] {
    let (width, height) = estimate_text_intrinsic(
      f,
      1,
      media=test_font_media(unreadable),
    )
    near(width, 116.0)
    near(height, 120.0)
  }
  // Without any font asset the estimate is the same.
  let (width, height) = estimate_text_intrinsic(f, 1)
  near(width, 116.0)
  near(height, 120.0)
  // A fixed box reports its authored size whatever the text.
  let fixed = test_text_frame(
    "Hi",
    [
      (284, @rive.Uint(2U)),
      (285, @rive.Float32(240.0)),
      (286, @rive.Float32(80.0)),
    ],
    [],
  )
  let media = test_font_media(whole)
  let (width, height) = estimate_text_intrinsic(fixed, 1, media~)
  assert_eq(width, 240.0)
  assert_eq(height, 80.0)
}

///|
test "a final composite without scale never reads past its offsets" {
  guard test_font([]) is Some(font) else { fail("unreadable font") }
  let simple = test_glyphs(0, 700)[0]
  let composite = test_composite(-100, 900, [
    test_component(0x02, 0, false, 0, -50, []),
  ])
  // Why: any bytes from a following table would hide a read after the final
  // component. End the buffer with its signed byte offsets.
  let loca = test_bytes([
    be32(0),
    be32(simple.length()),
    be32(simple.length() + composite.length()),
  ])
  let data = test_after(loca, test_after(simple, composite))
  let isolated = {
    ..font,
    data,
    loca_stride: 4,
    loca_off: 0,
    glyf_off: loca.length(),
    glyf_end: data.length(),
    num_glyphs: 2,
    variable: true,
  }
  guard ink_of(isolated, 1) is Some((top, bottom)) else { fail("no ink") }
  assert_eq(top, -0.65)
  assert_eq(bottom, 0.05)
}

///|
fn variation_table(
  axes : Array[(String, Int32)],
  major~ : Int32 = 1,
  offset~ : Int32 = 16,
  stride~ : Int32 = 20,
  count? : Int32,
) -> Bytes {
  let out : Array[Byte] = []
  let total = count.unwrap_or(axes.length())
  for field in [major, 0, offset, 2, total, stride, 0, 4] {
    put(out, be16(field))
  }
  for _ in 16..<offset {
    out.push(b'\x00')
  }
  for (tag, value) in axes {
    put(out, be32(test_tag(tag).reinterpret_as_int()))
    put(out, be32(-2147483648))
    put(out, be32(value))
    put(out, be32(2147483647))
    put(out, be16(0))
    put(out, be16(256))
    for _ in 20..<stride {
      out.push(b'\x00')
    }
  }
  Bytes::from_array(out)
}

///|
test "font axis defaults use the signed middle coordinate and declared stride" {
  let axes = [
    ("wdth", 100 << 16),
    ("wght", 400 << 16),
    ("slnt", -32768),
    ("low.", -2147483648),
    ("hi..", 32767 << 16),
    ("half", 98304),
    ("\u{1}dth", 0),
    ("w\\th", 0),
    ("\"dth", 0),
    ("wéth", 0),
  ]
  guard test_font([
      (test_tag("fvar"), variation_table(axes, offset=20, stride=24)),
    ])
    is Some(font) else {
    fail("unreadable font")
  }
  assert_eq(font.axis_defaults.map(a => (a.tag, a.value)), [
    ("wdth", 100.0),
    ("wght", 400.0),
    ("slnt", -0.5),
    ("low.", -32768.0),
    ("hi..", 32767.0),
    ("half", 1.5),
  ])
}

///|
test "invalid font variation tables preserve base metrics without reading adjacent tables" {
  let axes = [("wdth", 100 << 16), ("wght", 400 << 16)]
  let good = variation_table(axes)
  // Why: an unreadable tag could mask a decoder that accepts records
  // overlapping the last four bytes of the header.
  let overlap = test_after(
    variation_table(axes, offset=12)[:12].to_owned(),
    good[16:].to_owned(),
  )
  for
    table in [
      test_fvar(),
      good[:15].to_owned(),
      good[:good.length() - 1].to_owned(),
      variation_table(axes, major=2),
      variation_table(axes, stride=16),
      overlap,
      variation_table(axes, count=3),
      variation_table([], count=65535, stride=65535),
      variation_table([], offset=200, count=1)[:20].to_owned(),
    ] {
    guard test_font([(test_tag("fvar"), table)]) is Some(font) else {
      fail("damaged axes invalidated the font")
    }
    assert_true(font.axis_defaults.is_empty())
    assert_eq(font.glyph_advance(0), 0.5)
  }
  let many = Array::makei(70, i => ("axis", i << 16))
  guard test_font([(test_tag("fvar"), variation_table(many))]) is Some(font) else {
    fail("unreadable font")
  }
  assert_eq(font.axis_defaults.length(), 64)
  assert_eq(font.axis_defaults[63].value, 63.0)
}
