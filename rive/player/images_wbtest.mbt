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
  let bits = Float::from_double(value).reinterpret_as_uint()
  buf.push((bits & 0xFFU).to_byte())
  buf.push(((bits >> 8) & 0xFFU).to_byte())
  buf.push(((bits >> 16) & 0xFFU).to_byte())
  buf.push(((bits >> 24) & 0xFFU).to_byte())
}

///|
fn img_write_prop_f32(buf : Array[Byte], prop : UInt32, value : Double) -> Unit {
  img_write_varuint(buf, prop)
  img_write_f32(buf, value)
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
fn img_header() -> Array[Byte] {
  let buf : Array[Byte] = [
    b'R', b'I', b'V', b'E', b'\x07', b'\x00', b'\x00', b'\x00',
  ]
  // Backboard (23)
  img_write_varuint(buf, 23U)
  img_write_varuint(buf, 0U)
  buf
}

///|
fn img_add_artboard(buf : Array[Byte], w : Double, h : Double) -> Unit {
  img_write_varuint(buf, 1U)
  img_write_prop_f32(buf, 7U, w)
  img_write_prop_f32(buf, 8U, h)
  img_write_varuint(buf, 0U)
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
  img_write_varuint(buf, 3U)
  img_write_varuint(buf, 5U)
  img_write_varuint(buf, parent)
  img_write_prop_f32(buf, 13U, x)
  img_write_prop_f32(buf, 14U, y)
  img_write_varuint(buf, 0U)

  img_write_varuint(buf, 7U)
  img_write_varuint(buf, 5U)
  img_write_varuint(buf, shape_id)
  img_write_prop_f32(buf, 20U, w)
  img_write_prop_f32(buf, 21U, h)
  img_write_varuint(buf, 0U)

  img_write_varuint(buf, 20U)
  img_write_varuint(buf, 5U)
  img_write_varuint(buf, shape_id)
  img_write_varuint(buf, 0U)

  img_write_varuint(buf, 18U)
  img_write_varuint(buf, 5U)
  img_write_varuint(buf, shape_id + 2U)
  img_write_varuint(buf, 37U)
  img_write_u32(buf, 0xFF336699U)
  img_write_varuint(buf, 0U)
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
  img_write_varuint(buf, kind)
  img_write_varuint(buf, 203U)
  img_write_str(buf, name)
  img_write_varuint(buf, 204U)
  img_write_varuint(buf, asset_id)
  if kind == 105U {
    img_write_prop_f32(buf, 207U, h)
    img_write_prop_f32(buf, 208U, w)
  }
  img_write_varuint(buf, 0U)
  if !payload.is_empty() {
    img_write_varuint(buf, 106U)
    img_write_varuint(buf, 212U)
    img_write_bytes(buf, payload)
    img_write_varuint(buf, 0U)
  }
}

///|
test "global file asset numbering counts non-images without shifting artboard component slots" {
  let buf = img_header()
  // ManifestAsset (642) + FileAssetContents must not take a slot or bleed into next asset.
  img_write_varuint(buf, 642U)
  img_write_varuint(buf, 0U)
  img_write_varuint(buf, 106U)
  img_write_varuint(buf, 212U)
  img_write_bytes(buf, b"\x01\x02\x03")
  img_write_varuint(buf, 0U)

  // Artboard (slot 0)
  img_add_artboard(buf, 200.0, 100.0)
  // Shape 1: slots 1..4 (drawn last because of reverse draw order)
  img_add_rect_shape(buf, 0U, 1U, 20.0, 20.0, 10.0, 10.0)
  // Image: slot 5, referencing global file asset slot 2 (after Font 0 and Audio 1)
  img_write_varuint(buf, 100U)
  img_write_varuint(buf, 5U)
  img_write_varuint(buf, 0U)
  img_write_prop_f32(buf, 13U, 80.0)
  img_write_prop_f32(buf, 14U, 50.0)
  img_write_prop_f32(buf, 18U, 0.75)
  img_write_varuint(buf, 206U)
  img_write_varuint(buf, 2U)
  img_write_prop_f32(buf, 380U, 0.25)
  img_write_prop_f32(buf, 381U, 0.75)
  img_write_varuint(buf, 0U)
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
  img_write_varuint(buf, 41U)
  img_write_varuint(buf, 5U)
  img_write_varuint(buf, 0U)
  img_write_prop_f32(buf, 89U, 40.0)
  img_write_prop_f32(buf, 90U, 50.0)
  img_write_prop_f32(buf, 91U, 50.0)
  img_write_prop_f32(buf, 15U, @math.PI / 2.0)
  img_write_varuint(buf, 0U)

  // 2: Image at (99, 99) -> ignored when skinned!
  img_write_varuint(buf, 100U)
  img_write_varuint(buf, 5U)
  img_write_varuint(buf, 0U)
  img_write_prop_f32(buf, 13U, 99.0)
  img_write_prop_f32(buf, 14U, 99.0)
  img_write_varuint(buf, 206U)
  img_write_varuint(buf, 0U)
  img_write_varuint(buf, 0U)

  // 3: Mesh under Image (2), 1 triangle [0, 1, 2]
  img_write_varuint(buf, 109U)
  img_write_varuint(buf, 5U)
  img_write_varuint(buf, 2U)
  img_write_varuint(buf, 223U)
  img_write_bytes(buf, b"\x00\x01\x02")
  img_write_varuint(buf, 0U)

  // 4: Skin under Mesh (3), identity world transform
  img_write_varuint(buf, 43U)
  img_write_varuint(buf, 5U)
  img_write_varuint(buf, 3U)
  img_write_varuint(buf, 0U)

  // 5: Tendon under Skin (4) bound to RootBone (1) at bind position (50, 50), rot 0
  img_write_varuint(buf, 44U)
  img_write_varuint(buf, 5U)
  img_write_varuint(buf, 4U)
  img_write_varuint(buf, 95U)
  img_write_varuint(buf, 1U)
  img_write_prop_f32(buf, 100U, 50.0)
  img_write_prop_f32(buf, 101U, 50.0)
  img_write_varuint(buf, 0U)

  // 6: ContourMeshVertex (111) at (70, 50), u=1, v=0 (20px right of bone bind -> rotates to (50, 70))
  img_write_varuint(buf, 111U)
  img_write_varuint(buf, 5U)
  img_write_varuint(buf, 3U)
  img_write_prop_f32(buf, 24U, 70.0)
  img_write_prop_f32(buf, 25U, 50.0)
  img_write_prop_f32(buf, 215U, 1.0)
  img_write_prop_f32(buf, 216U, 0.0)
  img_write_varuint(buf, 0U)

  // 7: Weight under vertex 6 (100% bone slot 1)
  img_write_varuint(buf, 45U)
  img_write_varuint(buf, 5U)
  img_write_varuint(buf, 6U)
  img_write_varuint(buf, 102U)
  img_write_varuint(buf, 255U)
  img_write_varuint(buf, 103U)
  img_write_varuint(buf, 1U)
  img_write_varuint(buf, 0U)

  // 8: MeshVertex (108) unweighted at (10, 20) -> holds (10, 20)
  img_write_varuint(buf, 108U)
  img_write_varuint(buf, 5U)
  img_write_varuint(buf, 3U)
  img_write_prop_f32(buf, 24U, 10.0)
  img_write_prop_f32(buf, 25U, 20.0)
  img_write_prop_f32(buf, 215U, 0.0)
  img_write_prop_f32(buf, 216U, 0.0)
  img_write_varuint(buf, 0U)

  // 9: MeshVertex (108) unweighted at (10, 80)
  img_write_varuint(buf, 108U)
  img_write_varuint(buf, 5U)
  img_write_varuint(buf, 3U)
  img_write_prop_f32(buf, 24U, 10.0)
  img_write_prop_f32(buf, 25U, 80.0)
  img_write_prop_f32(buf, 215U, 0.0)
  img_write_prop_f32(buf, 216U, 1.0)
  img_write_varuint(buf, 0U)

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
  img_write_varuint(buf, 100U)
  img_write_varuint(buf, 5U)
  img_write_varuint(buf, 0U)
  img_write_varuint(buf, 206U)
  img_write_varuint(buf, 0U)
  img_write_varuint(buf, 0U)
  // 2: Mesh with out-of-range vertex index (5 >= 3)
  img_write_varuint(buf, 109U)
  img_write_varuint(buf, 5U)
  img_write_varuint(buf, 1U)
  img_write_varuint(buf, 223U)
  img_write_bytes(buf, b"\x00\x01\x05")
  img_write_varuint(buf, 0U)
  // 3..5: 3 vertices
  for _ in 0..<3 {
    img_write_varuint(buf, 108U)
    img_write_varuint(buf, 5U)
    img_write_varuint(buf, 2U)
    img_write_varuint(buf, 0U)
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
  img_write_varuint(buf, 49U)
  img_write_varuint(buf, 5U)
  img_write_varuint(buf, owner)
  img_write_varuint(buf, 121U)
  img_write_varuint(buf, target)
  img_write_varuint(buf, 0U)
}

///|
fn img_add_draw_target(
  buf : Array[Byte],
  parent : UInt32,
  drawable : UInt32,
  placement : UInt32,
) -> Unit {
  img_write_varuint(buf, 48U)
  img_write_varuint(buf, 5U)
  img_write_varuint(buf, parent)
  img_write_varuint(buf, 119U)
  img_write_varuint(buf, drawable)
  img_write_varuint(buf, 120U)
  img_write_varuint(buf, placement)
  img_write_varuint(buf, 0U)
}
