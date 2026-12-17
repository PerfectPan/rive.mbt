///|
fn txt_obj(
  kind : Int32,
  props : Array[(Int32, @rive.RivValue)],
) -> @rive.RivObject {
  let map : Map[Int32, @rive.RivValue] = Map([])
  for entry in props {
    let (k, v) = entry
    map[k] = v
  }
  { kind, props: map, }
}

///|
fn txt_frame(objects : Array[@rive.RivObject]) -> Frame {
  let children : Array[Array[Int32]] = Array::makei(objects.length(), fn(_) {
    []
  })
  for i in 1..<objects.length() {
    let parent = int_field(objects[i], 5, 0)
    if parent >= 0 && parent < objects.length() {
      children[parent].push(i)
    }
  }
  {
    objects,
    children,
    pose: {},
    text_overrides: {},
    template_once: {},
    styled_runs: {},
    eases: Map([]),
    triggers: TriggerChanges::new(),
    constraints: [],
    bone_ids: [],
    has_solo: false,
    layout_sizes_box: false,
    fit_resizes_box: false,
  }
}

///|
test "extract_font_assets tracks global FileAsset indices and ignores pre-Backboard ManifestAsset" {
  let font0 = b"\x00\x01\x00\x00fontA"
  let font2 = b"OTTOfontB"
  let stream : Array[@rive.RivObject] = [
    // ManifestAsset before Backboard must not shift FileAsset indices.
    txt_obj(642, []),
    txt_obj(106, [(212, @rive.Blob(b"manifest"))]),
    txt_obj(23, []),
    // index 0: embedded FontAsset
    txt_obj(141, [(203, @rive.Text("Inter")), (204, @rive.Uint(100U))]),
    txt_obj(106, [(212, @rive.Blob(font0))]),
    // index 1: ImageAsset (consumes slot 1 in global asset table)
    txt_obj(105, [(203, @rive.Text("Hero")), (204, @rive.Uint(101U))]),
    txt_obj(106, [(212, @rive.Blob(b"\x89PNG"))]),
    // index 2: embedded FontAsset
    txt_obj(141, [(203, @rive.Text("NotoSans")), (204, @rive.Uint(102U))]),
    txt_obj(106, [(212, @rive.Blob(font2))]),
    // index 3: unembedded (CDN-only) FontAsset
    txt_obj(141, [(203, @rive.Text("RemoteOnly")), (204, @rive.Uint(103U))]),
    // Artboard stops asset scan
    txt_obj(1, [(7, @rive.Float32(200.0)), (8, @rive.Float32(100.0))]),
  ]
  let (list, by_index) = extract_font_assets(collect_assets(stream))
  inspect(list.length(), content="3")
  inspect(list[0].info.index, content="0")
  inspect(list[0].info.name, content="Inter")
  inspect(list[0].info.embedded, content="true")
  inspect(list[0].info.byte_length, content=font0.length().to_string())
  inspect(list[1].info.index, content="2")
  inspect(list[1].info.name, content="NotoSans")
  inspect(list[1].info.embedded, content="true")
  inspect(list[2].info.index, content="3")
  inspect(list[2].info.embedded, content="false")
  inspect(by_index.contains(1), content="false")
  guard by_index.get(2) is Some(entry) && entry.bytes is Some(b) else {
    fail("expected font bytes at global index 2")
  }
  inspect(b == font2, content="true")
}

///|
test "split_runs_into_paragraphs splits LF/CRLF paragraphs, U+2028 soft lines, and detects RTL" {
  let (paragraphs, scalars) = split_runs_into_paragraphs([
    (1, 0, "Hello\u{2028}世界\r\nمرحبا "),
    (2, 1, "العالم\n第三段"),
  ])
  inspect(paragraphs.length(), content="3")
  inspect(paragraphs[0].direction, content="ltr")
  inspect(paragraphs[0].lines.length(), content="2")
  inspect(paragraphs[0].lines[0].segments[0].text, content="Hello")
  inspect(paragraphs[0].lines[1].segments[0].text, content="世界")
  inspect(paragraphs[1].direction, content="rtl")
  inspect(paragraphs[1].lines.length(), content="1")
  inspect(paragraphs[1].lines[0].segments.length(), content="2")
  inspect(paragraphs[1].lines[0].segments[0].style, content="0")
  inspect(paragraphs[1].lines[0].segments[1].style, content="1")
  inspect(paragraphs[2].direction, content="ltr")
  inspect(paragraphs[2].lines[0].segments[0].text, content="第三段")
  // "Hello" + separator + 2 + CRLF + 6; then 6 + separator + 3.
  inspect(scalars.runs.length(), content="2")
  assert_eq(scalars.runs[0], (0, 16))
  assert_eq(scalars.runs[1], (16, 26))
  inspect(scalars.line_breaks.length(), content="4")
  inspect(scalars.line_breaks[0], content="0")
  inspect(scalars.line_breaks[1], content="1")
  inspect(scalars.line_breaks[2], content="3")
  inspect(scalars.line_breaks[3], content="4")
}

///|
test "modifier character counts keep surrogate pairs and separators whole" {
  let (_, scalars) = split_runs_into_paragraphs([
    (7, 0, "a🇺🇳b"),
    (8, 0, "\r\n\u{1F600}"),
    (9, 0, ""),
  ])
  inspect(scalars.runs.length(), content="3")
  assert_eq(scalars.runs[0], (0, 4))
  assert_eq(scalars.runs[1], (4, 7))
  assert_eq(scalars.runs[2], (7, 7))
  inspect(scalars.line_breaks.length(), content="2")
  inspect(scalars.line_breaks[0], content="0")
  inspect(scalars.line_breaks[1], content="2")
}

///|
test "text trim keeps animated edges independent of the packed field" {
  let f = txt_frame([txt_obj(1, []), txt_obj(134, [(1026, @rive.Uint(257U))])])
  assert_eq(f.text_trim(1), (1, 1))
  f.pose[(1, 1027)] = @rive.Uint(2U)
  assert_eq(f.text_trim(1), (2, 1))
  f.pose[(1, 1028)] = @rive.Uint(0U)
  assert_eq(f.text_trim(1), (2, 0))
  f.pose[(1, 1027)] = @rive.Uint(0x1FFU)
  assert_eq(f.text_trim(1), (255, 0))
  f.pose.clear()
  f.pose[(1, 1026)] = @rive.Uint(0x0302U)
  assert_eq(f.text_trim(1), (2, 3))
  f.pose.clear()
  f.objects[1].props.remove(1026)
  assert_eq(f.text_trim(1), (0, 0))
}

///|
test "text_draw_with resolves TextStylePaint, TextStyle(573), axes, paints, masks, opacity and bad refs" {
  let wght_tag : UInt32 = (0x77U << 24) | (0x67U << 16) | (0x68U << 8) | 0x74U
  let slnt_tag : UInt32 = (0x73U << 24) | (0x6CU << 16) | (0x6EU << 8) | 0x74U
  let f = txt_frame([
    // 0: Artboard
    txt_obj(1, [(7, @rive.Float32(400.0)), (8, @rive.Float32(300.0))]),
    // 1: Clip source Shape + Rect
    txt_obj(3, [
      (5, @rive.Uint(0U)),
      (13, @rive.Float32(50.0)),
      (14, @rive.Float32(50.0)),
    ]),
    txt_obj(7, [
      (5, @rive.Uint(1U)),
      (20, @rive.Float32(100.0)),
      (21, @rive.Float32(60.0)),
    ]),
    // 3: Text (134)
    txt_obj(134, [
      (5, @rive.Uint(0U)),
      (13, @rive.Float32(24.0)),
      (14, @rive.Float32(40.0)),
      (18, @rive.Float32(0.75)),
      (281, @rive.Uint(2U)), // center
      (284, @rive.Uint(2U)), // fixed
      (285, @rive.Float32(220.0)),
      (286, @rive.Float32(120.0)),
      (287, @rive.Uint(2U)), // clipped
      (366, @rive.Float32(0.5)),
      (367, @rive.Float32(0.5)),
      (371, @rive.Float32(10.0)),
      (377, @rive.Uint(1U)), // baseline
      (683, @rive.Uint(1U)), // noWrap
      (685, @rive.Uint(1U)), // middle
    ]),
    // 4: TextStylePaint (137)
    txt_obj(137, [
      (5, @rive.Uint(3U)),
      (274, @rive.Float32(28.0)),
      (370, @rive.Float32(36.0)),
      (390, @rive.Float32(1.5)),
      (279, @rive.Uint(0U)),
    ]),
    // 5: Fill + SolidColor for style 4
    txt_obj(20, [(5, @rive.Uint(4U))]),
    txt_obj(18, [(5, @rive.Uint(5U)), (37, @rive.Color(0xFF112233U))]),
    // 7: Stroke + SolidColor for style 4
    txt_obj(24, [(5, @rive.Uint(4U)), (47, @rive.Float32(2.5))]),
    txt_obj(18, [(5, @rive.Uint(7U)), (37, @rive.Color(0xFFCC4400U))]),
    // 9, 10: TextStyleAxis wght=700, slnt=-10
    txt_obj(144, [
      (5, @rive.Uint(4U)),
      (289, @rive.Uint(wght_tag)),
      (288, @rive.Float32(700.0)),
    ]),
    txt_obj(144, [
      (5, @rive.Uint(4U)),
      (289, @rive.Uint(slnt_tag)),
      (288, @rive.Float32(-10.0)),
    ]),
    // 11: TextStyle (573) base style with fill
    txt_obj(573, [(5, @rive.Uint(3U)), (274, @rive.Float32(16.0))]),
    txt_obj(20, [(5, @rive.Uint(11U))]),
    txt_obj(18, [(5, @rive.Uint(12U)), (37, @rive.Color(0xFF00AAFFU))]),
    // 14: Run referencing style 4
    txt_obj(135, [
      (4, @rive.Text("Title")),
      (5, @rive.Uint(3U)),
      (272, @rive.Uint(4U)),
      (268, @rive.Text("你好")),
    ]),
    // 15: Run referencing style 573 (id 11)
    txt_obj(135, [
      (4, @rive.Text("Sub")),
      (5, @rive.Uint(3U)),
      (272, @rive.Uint(11U)),
      (268, @rive.Text(" Rive")),
    ]),
    // 16: Run with out-of-bounds styleId falls back to first direct child style (4)
    txt_obj(135, [
      (4, @rive.Text("BadRef")),
      (5, @rive.Uint(3U)),
      (272, @rive.Uint(999U)),
      (268, @rive.Text("!")),
    ]),
    // 17: ClippingShape masking Text 3 with Shape 1
    txt_obj(42, [
      (5, @rive.Uint(3U)),
      (92, @rive.Uint(1U)),
      (94, @rive.Flag(true)),
    ]),
  ])
  guard f.text_draw_with(3, identity(), 0.8, [], true, {}) is Some(draw) else {
    fail("expected TextDraw")
  }
  inspect(draw.id, content="3")
  inspect((draw.opacity - 0.6).abs() < 0.0001, content="true")
  inspect(draw.masks.length(), content="1")
  guard draw.text is Some(td) else { fail("expected draw.text") }
  inspect(td.align, content="2")
  inspect(td.vertical_align, content="1")
  inspect(td.sizing, content="2")
  inspect(td.overflow, content="2")
  inspect(td.wrap, content="1")
  inspect(td.origin, content="1")
  inspect(td.styles.length(), content="2")
  inspect(td.styles[0].font_asset_id, content="0")
  inspect(td.styles[0].font_weight, content="700")
  inspect(td.styles[0].font_slant, content="-10")
  inspect(td.styles[0].paints.length(), content="2")
  inspect(td.styles[1].font_asset_id, content="-1")
  inspect(td.styles[1].font_size, content="16")
  inspect(td.paragraphs[0].lines[0].segments.length(), content="3")
  inspect(td.paragraphs[0].lines[0].segments[2].style, content="0")

  // Dynamic override clears text to empty -> emits None when all runs are empty.
  f.text_overrides[14] = ""
  f.text_overrides[15] = ""
  f.text_overrides[16] = ""
  inspect(
    f.text_draw_with(3, identity(), 1.0, [], true, {}) is None,
    content="true",
  )
}
