///|
fn files_with_dimensions(
  count : Int32,
  w_bits : UInt32,
  h_bits : UInt32,
) -> Bytes {
  let buf = riv_buf()
  for _ in 0..<count {
    write_varuint(buf, 1U)
    ev_u32(buf, 7U, w_bits)
    ev_u32(buf, 8U, h_bits)
    write_varuint(buf, 0U)
  }
  Bytes::from_array(buf)
}

///|
test "artboard count limit allows 512 and rejects 513" {
  let f10 : UInt32 = 0x41200000U // 10.0f
  let ok = @player.load(files_with_dimensions(512, f10, f10))
  inspect(ok.info.boards.length(), content="512")
  let err = ev_error(() => {
    ignore(@player.load(files_with_dimensions(513, f10, f10)))
  })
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
    let err = ev_error(() => {
      ignore(@player.load(files_with_dimensions(1, wb, hb)))
    })
    inspect(err.contains("artboard size"), content="true")
  }
}

///|
test "high-density total component count across artboards is rejected safely" {
  // 10 artboards x 10500 Node components = 105010 > MAX_TOTAL_COMPONENTS (100000)
  let buf = riv_buf()
  let f10 : UInt32 = 0x41200000U
  for _ in 0..<10 {
    write_varuint(buf, 1U)
    ev_u32(buf, 7U, f10)
    ev_u32(buf, 8U, f10)
    write_varuint(buf, 0U)
    for _ in 0..<10500 {
      // Minimal Node (kind=2, default parentId=0)
      ev_record(buf, 2U, [])
    }
  }
  let err = ev_error(() => ignore(@player.load(Bytes::from_array(buf))))
  inspect(err.contains("total component count"), content="true")
}
