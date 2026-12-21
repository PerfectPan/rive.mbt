///|
fn files_with_dimensions(
  count : Int32,
  w_bits : UInt32,
  h_bits : UInt32,
) -> Bytes {
  let buf : Array[Byte] = [
    b'R', b'I', b'V', b'E', b'\x07', b'\x00', b'\x00', b'\x00',
  ]
  write_varuint(buf, 23U)
  write_varuint(buf, 0U)
  for _ in 0..<count {
    write_varuint(buf, 1U)
    write_varuint(buf, 7U)
    write_u32(buf, w_bits)
    write_varuint(buf, 8U)
    write_u32(buf, h_bits)
    write_varuint(buf, 0U)
  }
  Bytes::from_array(buf)
}

///|
test "artboard count limit allows 512 and rejects 513" {
  let f10 : UInt32 = 0x41200000U // 10.0f
  let ok = @player.load(files_with_dimensions(512, f10, f10))
  inspect(ok.info.boards.length(), content="512")
  let err = try {
    ignore(@player.load(files_with_dimensions(513, f10, f10)))
    ""
  } catch {
    e => e.to_string()
  }
  inspect(err.contains("artboard count"), content="true")
}

///|
test "0x0 asset artboard loads while negative, NaN, Inf and oversized artboards fail" {
  let zero = @player.load(files_with_dimensions(1, 0U, 0U))
  inspect(zero.info.boards[0].width, content="0")
  inspect(zero.info.boards[0].height, content="0")
  let p = zero.play(board=0)
  inspect(p.picture().draws.length(), content="0")

  let f10 : UInt32 = 0x41200000U
  let bad_cases : Array[(UInt32, UInt32)] = [
    (0xBF800000U, f10), // -1.0f
    (f10, 0xBF800000U), // -1.0f
    (0x7FC00000U, f10), // NaN
    (f10, 0x7F800000U), // +Inf
    (0x47800080U, f10), // 65537.0f
  ]
  for entry in bad_cases {
    let (wb, hb) = entry
    let err = try {
      ignore(@player.load(files_with_dimensions(1, wb, hb)))
      ""
    } catch {
      e => e.to_string()
    }
    inspect(err.contains("artboard size"), content="true")
  }
}

///|
test "high-density total component count across artboards is rejected safely" {
  // 10 artboards x 10500 Node components = 105010 > MAX_TOTAL_COMPONENTS (100000)
  let buf : Array[Byte] = [
    b'R', b'I', b'V', b'E', b'\x07', b'\x00', b'\x00', b'\x00',
  ]
  write_varuint(buf, 23U)
  write_varuint(buf, 0U)
  let f10 : UInt32 = 0x41200000U
  for _ in 0..<10 {
    write_varuint(buf, 1U)
    write_varuint(buf, 7U)
    write_u32(buf, f10)
    write_varuint(buf, 8U)
    write_u32(buf, f10)
    write_varuint(buf, 0U)
    for _ in 0..<10500 {
      // Minimal Node (kind=2, default parentId=0)
      write_varuint(buf, 2U)
      write_varuint(buf, 0U)
    }
  }
  let err = try {
    ignore(@player.load(Bytes::from_array(buf)))
    ""
  } catch {
    e => e.to_string()
  }
  inspect(err.contains("total component count"), content="true")
}
