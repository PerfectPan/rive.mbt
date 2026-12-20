///|
test "half blocks use the next pixel row, blend straight alpha, and reset per line" {
  let rgba : Bytes = [
    255, 0, 0, 255, 255, 255, 255, 0, 0, 0, 255, 255, 0, 0, 0, 0, 255, 255, 255,
    128, 0, 0, 0, 255, 0, 0, 0, 255, 0, 0, 0, 255,
  ]
  let grid = @tui.Grid::new(rgba, 2, 2, background=0).unwrap()
  assert_eq(grid.cell(0, 0), Some((0xFF0000, 0x0000FF)))
  assert_eq(grid.cell(0, 1), Some((0x808080, 0)))
  assert_eq(grid.cell(1, 0), Some((0, 0)))
  assert_eq(grid.cell(2, 0), None)
  assert_eq(grid.cell(0, -1), None)
  assert_eq(grid.lines(), [
    "\u001b[48;2;0;0;255m\u001b[38;2;255;0;0m▀\u001b[48;2;0;0;0m \u001b[0m", "\u001b[48;2;0;0;0m\u001b[38;2;128;128;128m▀ \u001b[0m",
  ])
  assert_eq(@tui.ansi_frame(rgba, 2, 2, 0), grid.lines().join("\n"))
}

///|
test "invalid grid dimensions, buffers and colors fail before indexing" {
  let pair : Bytes = [0, 0, 0, 0, 0, 0, 0, 0]
  assert_true(@tui.Grid::new(pair, 0, 1) is None)
  assert_true(@tui.Grid::new(pair, 1, 0) is None)
  assert_true(@tui.Grid::new(pair, -1, 1) is None)
  assert_true(@tui.Grid::new(pair, 1, -1) is None)
  assert_true(@tui.Grid::new(pair, 513, 1) is None)
  assert_true(@tui.Grid::new(pair, 1, 257) is None)
  assert_true(@tui.Grid::new(pair, 0x7fffffff, 0x7fffffff) is None)
  assert_true(@tui.Grid::new(pair, 1, 1, background=-1) is None)
  assert_true(@tui.Grid::new(pair, 1, 1, background=0x1000000) is None)
  assert_true(@tui.Grid::new(pair[:7].to_owned(), 1, 1) is None)
  assert_true(@tui.Grid::new([..pair, 0], 1, 1) is None)
  assert_eq(@tui.ansi_frame(pair, 1, 2, 0), "")
}

///|
test "straight alpha blends against the packed background per channel" {
  // Two rows of one column: a half-transparent top pixel and an opaque bottom.
  let rgba : Bytes = [200, 100, 50, 128, 10, 20, 30, 255]
  let grid = @tui.Grid::new(rgba, 1, 1, background=0x102030).unwrap()
  assert_eq(grid.cell(0, 0), Some((0x6C4231, 0x0A141E)))
  let clear = @tui.Grid::new(
    [0, 0, 0, 0, 0, 0, 0, 0],
    1,
    1,
    background=0xABCDEF,
  ).unwrap()
  assert_eq(clear.cell(0, 0), Some((0xABCDEF, 0xABCDEF)))
}

///|
test "grid bounds cover the last cell and reject positions outside the frame" {
  let rgba : Bytes = [1, 2, 3, 255, 4, 5, 6, 255, 7, 8, 9, 255, 10, 11, 12, 255]
  let grid = @tui.Grid::new(rgba, 2, 1).unwrap()
  assert_eq(grid.cell(0, 0), Some((0x010203, 0x070809)))
  assert_eq(grid.cell(1, 0), Some((0x040506, 0x0A0B0C)))
  assert_eq(grid.cell(-1, 0), None)
  assert_eq(grid.cell(2, 0), None)
  assert_eq(grid.cell(0, 1), None)
  assert_eq(grid.cell(0, -1), None)
}
