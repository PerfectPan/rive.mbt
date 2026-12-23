///|
fn img_write_varuint(buf : Array[Byte], value : UInt32) -> Unit {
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
fn img_write_f32(buf : Array[Byte], value : Double) -> Unit {
  img_write_u32(buf, Float::from_double(value).reinterpret_as_uint())
}

///|
fn img_write_u32(buf : Array[Byte], value : UInt32) -> Unit {
  buf.push((value & 0xFFU).to_byte())
  buf.push(((value >> 8) & 0xFFU).to_byte())
  buf.push(((value >> 16) & 0xFFU).to_byte())
  buf.push(((value >> 24) & 0xFFU).to_byte())
}

///|
fn img_write_bytes(buf : Array[Byte], data : Bytes) -> Unit {
  img_write_varuint(buf, data.length().reinterpret_as_uint())
  for i in 0..<data.length() {
    buf.push(data[i])
  }
}

///|
fn img_write_str(buf : Array[Byte], s : String) -> Unit {
  img_write_varuint(buf, s.length().reinterpret_as_uint())
  for ch in s {
    buf.push((ch.to_int() & 0xFF).to_byte())
  }
}

///|
fn img_write_value(buf : Array[Byte], value : @rive.RivValue) -> Unit {
  match value {
    @rive.Uint(v) => img_write_varuint(buf, v)
    @rive.Float32(v) => img_write_f32(buf, v)
    @rive.Color(v) => img_write_u32(buf, v)
    @rive.Flag(v) => buf.push(if v { b'\x01' } else { b'\x00' })
    @rive.Text(s) => img_write_str(buf, s)
    @rive.Blob(b) => img_write_bytes(buf, b)
  }
}

///|
fn img_write_record(
  buf : Array[Byte],
  kind : UInt32,
  fields : Array[(Int32, @rive.RivValue)],
) -> Unit {
  img_write_varuint(buf, kind)
  for field in fields {
    img_write_varuint(buf, field.0.reinterpret_as_uint())
    img_write_value(buf, field.1)
  }
  img_write_varuint(buf, 0U)
}

///|
fn img_header(minor~ : Int32 = 0) -> Array[Byte] {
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
  // Backboard (23)
  img_write_varuint(buf, 23U)
  img_write_varuint(buf, 0U)
  buf
}

///|
fn img_add_artboard(buf : Array[Byte], w : Double, h : Double) -> Unit {
  img_write_record(buf, 1U, [(7, @rive.Float32(w)), (8, @rive.Float32(h))])
}

///|
fn img_add_rect_shape(
  buf : Array[Byte],
  parent : UInt32,
  shape_id : UInt32,
  x : Double,
  y : Double,
  w : Double,
  h : Double,
) -> Unit {
  img_write_record(buf, 3U, [
    (5, @rive.Uint(parent)),
    (13, @rive.Float32(x)),
    (14, @rive.Float32(y)),
  ])
  img_write_record(buf, 7U, [
    (5, @rive.Uint(shape_id)),
    (20, @rive.Float32(w)),
    (21, @rive.Float32(h)),
  ])
  img_write_record(buf, 20U, [(5, @rive.Uint(shape_id))])
  img_write_record(buf, 18U, [
    (5, @rive.Uint(shape_id + 2U)),
    (37, @rive.Color(0xFF336699U)),
  ])
}

///|
fn img_add_asset(
  buf : Array[Byte],
  kind : UInt32,
  name : String,
  asset_id : UInt32,
  w : Double,
  h : Double,
  payload : Bytes,
) -> Unit {
  let fields : Array[(Int32, @rive.RivValue)] = [
    (203, @rive.Text(name)),
    (204, @rive.Uint(asset_id)),
  ]
  if kind == 105U {
    fields.push((207, @rive.Float32(h)))
    fields.push((208, @rive.Float32(w)))
  }
  img_write_record(buf, kind, fields)
  if !payload.is_empty() {
    img_write_record(buf, 106U, [(212, @rive.Blob(payload))])
  }
}

///|
test "global file asset numbering counts non-images without shifting artboard component slots" {
  let buf = img_header()
  // ManifestAsset (642) + FileAssetContents must not take a slot or bleed into next asset.
  img_write_record(buf, 642U, [])
  img_write_record(buf, 106U, [(212, @rive.Blob(b"\x01\x02\x03"))])

  // Artboard (slot 0)
  img_add_artboard(buf, 200.0, 100.0)
  // Shape 1: slots 1..4 (drawn last because of reverse draw order)
  img_add_rect_shape(buf, 0U, 1U, 20.0, 20.0, 10.0, 10.0)
  // Image: slot 5, referencing global file asset slot 2 (after Font 0 and Audio 1)
  img_write_record(buf, 100U, [
    (5, @rive.Uint(0U)),
    (13, @rive.Float32(80.0)),
    (14, @rive.Float32(50.0)),
    (18, @rive.Float32(0.75)),
    (206, @rive.Uint(2U)),
    (380, @rive.Float32(0.25)),
    (381, @rive.Float32(0.75)),
  ])
  // Shape 2: slots 6..9 (drawn first)
  img_add_rect_shape(buf, 0U, 6U, 120.0, 20.0, 10.0, 10.0)

  // File assets at end of stream: Font (slot 0), Audio (slot 1), Image (slot 2), Referenced Image (slot 3)
  img_add_asset(buf, 141U, "sans.ttf", 10U, 0.0, 0.0, b"\xAA\xBB")
  img_add_asset(buf, 406U, "ping.wav", 11U, 0.0, 0.0, b"\xCC")
  let png_stub = b"\x89PNG\r\n\x1A\n\x00\x00\x00\rIHDR"
  img_add_asset(buf, 105U, "sprite.png", 42U, 32.0, 16.0, png_stub)
  img_add_asset(buf, 105U, "remote.png", 43U, 64.0, 64.0, b"")

  let movie = load(Bytes::from_array(buf))
  assert_eq(movie.info.boards[0].components, 10)
  assert_eq(movie.info.boards[0].warnings, [])
  assert_eq(movie.info.assets.length(), 4)
  assert_eq(movie.info.assets[0].image, false)
  assert_eq(movie.info.assets[1].image, false)
  assert_eq(movie.info.assets[2].image, true)
  assert_eq(movie.info.assets[2].name, "sprite.png")
  assert_eq(movie.info.assets[2].asset_id, 42U)
  assert_eq(movie.info.assets[2].width, 32.0)
  assert_eq(movie.info.assets[2].height, 16.0)
  assert_eq(movie.info.assets[2].bytes, png_stub.length())
  assert_eq(movie.info.assets[3].bytes, 0)

  assert_eq(movie.asset_bytes(0), None)
  assert_eq(movie.asset_bytes(1), None)
  assert_eq(movie.asset_bytes(2), Some(png_stub))
  assert_eq(movie.asset_bytes(3), None)
  assert_eq(movie.asset_bytes(99), None)

  let p = movie.play()
  let pic = p.picture()
  // Draw order preserves reverse component order: Shape 6 -> Image 5 -> Shape 1
  assert_eq(pic.draws.length(), 3)
  assert_eq(pic.draws[0].id, 6)
  assert_eq(pic.draws[0].image is None, true)
  assert_eq(pic.draws[1].id, 5)
  assert_eq(pic.draws[2].id, 1)
  match pic.draws[1].image {
    Some(img) => {
      assert_eq(img.asset, 2)
      assert_eq(img.width, 32.0)
      assert_eq(img.height, 16.0)
      assert_eq(img.origin_x, 0.25)
      assert_eq(img.origin_y, 0.75)
      assert_eq(pic.draws[1].opacity, 0.75)
      assert_eq(pic.draws[1].transform.x, 80.0)
      assert_eq(pic.draws[1].transform.y, 50.0)
      assert_eq(img.mesh is None, true)
    }
    None => fail("expected image draw")
  }
}

///|
test "skinned mesh deforms vertices with bones while unweighted vertices hold bind coords" {
  let buf = img_header()
  img_add_artboard(buf, 200.0, 200.0)
  // 1: RootBone at (50, 50), rotated +pi/2
  img_write_record(buf, 41U, [
    (5, @rive.Uint(0U)),
    (89, @rive.Float32(40.0)),
    (90, @rive.Float32(50.0)),
    (91, @rive.Float32(50.0)),
    (15, @rive.Float32(@math.PI / 2.0)),
  ])

  // 2: Image at (99, 99) -> ignored when skinned!
  img_write_record(buf, 100U, [
    (5, @rive.Uint(0U)),
    (13, @rive.Float32(99.0)),
    (14, @rive.Float32(99.0)),
    (206, @rive.Uint(0U)),
  ])

  // 3: Mesh under Image (2), 1 triangle [0, 1, 2]
  img_write_record(buf, 109U, [
    (5, @rive.Uint(2U)),
    (223, @rive.Blob(b"\x00\x01\x02")),
  ])

  // 4: Skin under Mesh (3), identity world transform
  img_write_record(buf, 43U, [(5, @rive.Uint(3U))])

  // 5: Tendon under Skin (4) bound to RootBone (1) at bind position (50, 50), rot 0
  img_write_record(buf, 44U, [
    (5, @rive.Uint(4U)),
    (95, @rive.Uint(1U)),
    (100, @rive.Float32(50.0)),
    (101, @rive.Float32(50.0)),
  ])

  // 6: ContourMeshVertex (111) at (70, 50), u=1, v=0 (20px right of bone bind -> rotates to (50, 70))
  img_write_record(buf, 111U, [
    (5, @rive.Uint(3U)),
    (24, @rive.Float32(70.0)),
    (25, @rive.Float32(50.0)),
    (215, @rive.Float32(1.0)),
    (216, @rive.Float32(0.0)),
  ])

  // 7: Weight under vertex 6 (100% bone slot 1)
  img_write_record(buf, 45U, [
    (5, @rive.Uint(6U)),
    (102, @rive.Uint(255U)),
    (103, @rive.Uint(1U)),
  ])

  // 8: MeshVertex (108) unweighted at (10, 20) -> holds (10, 20)
  img_write_record(buf, 108U, [
    (5, @rive.Uint(3U)),
    (24, @rive.Float32(10.0)),
    (25, @rive.Float32(20.0)),
    (215, @rive.Float32(0.0)),
    (216, @rive.Float32(0.0)),
  ])

  // 9: MeshVertex (108) unweighted at (10, 80)
  img_write_record(buf, 108U, [
    (5, @rive.Uint(3U)),
    (24, @rive.Float32(10.0)),
    (25, @rive.Float32(80.0)),
    (215, @rive.Float32(0.0)),
    (216, @rive.Float32(1.0)),
  ])

  img_add_asset(buf, 105U, "tex.png", 1U, 100.0, 100.0, b"\x89PNG\r\n\x1A\n")

  let movie = load(Bytes::from_array(buf))
  assert_eq(movie.info.boards[0].warnings, [])
  let pic = movie.play().picture()
  assert_eq(pic.draws.length(), 1)
  let draw = pic.draws[0]
  // Skinned mesh transform uses artboard content transform (identity), not Image (99, 99).
  rig_near_pair(draw.transform.x, draw.transform.y, 0.0, 0.0, 1.0e-6)
  match draw.image {
    Some({ mesh: Some(m), .. }) => {
      assert_eq(m.skinned, true)
      assert_eq(m.positions.length(), 3)
      assert_eq(m.triangles, [0, 1, 2])
      rig_near_pair(m.positions[0][0], m.positions[0][1], 50.0, 70.0, 1.0e-4)
      rig_near_pair(m.positions[1][0], m.positions[1][1], 10.0, 20.0, 1.0e-6)
    }
    _ => fail("expected skinned mesh draw")
  }
}

///|
test "invalid image asset references and bad mesh index buffers warn safely" {
  let buf = img_header()
  img_add_artboard(buf, 100.0, 100.0)
  // 1: Image pointing to non-image asset slot 0 (FontAsset)
  img_write_record(buf, 100U, [(5, @rive.Uint(0U)), (206, @rive.Uint(0U))])
  // 2: Mesh with out-of-range vertex index (5 >= 3)
  img_write_record(buf, 109U, [
    (5, @rive.Uint(1U)),
    (223, @rive.Blob(b"\x00\x01\x05")),
  ])
  // 3..5: 3 vertices
  for _ in 0..<3 {
    img_write_record(buf, 108U, [(5, @rive.Uint(2U))])
  }
  img_add_asset(buf, 141U, "font.otf", 1U, 0.0, 0.0, b"\x00\x01")

  let movie = load(Bytes::from_array(buf))
  assert_eq(movie.info.boards[0].warnings.contains("ImageAsset"), true)
  assert_eq(movie.info.boards[0].warnings.contains("Mesh"), true)
  assert_eq(movie.play().picture().draws.length(), 0)
}

///|
fn img_add_draw_rules(
  buf : Array[Byte],
  owner : UInt32,
  target : UInt32,
) -> Unit {
  img_write_record(buf, 49U, [(5, @rive.Uint(owner)), (121, @rive.Uint(target))])
}

///|
fn img_add_draw_target(
  buf : Array[Byte],
  parent : UInt32,
  drawable : UInt32,
  placement : UInt32,
) -> Unit {
  img_write_record(buf, 48U, [
    (5, @rive.Uint(parent)),
    (119, @rive.Uint(drawable)),
    (120, @rive.Uint(placement)),
  ])
}
