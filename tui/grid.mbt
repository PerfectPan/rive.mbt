///|
/// An immutable view of a tightly packed RGBA8 image, two pixels per cell.
/// Each terminal row represents the upper and lower pixel row in that order.
pub struct Grid {
  columns : Int32
  rows : Int32
  priv pixels : Bytes
  priv background : Int32
}

///|
/// Wrap a non-premultiplied frame up to 512 columns by 256 rows. The packed
/// background is 0xRRGGBB. Invalid dimensions, size or color return None.
pub fn Grid::new(
  pixels : Bytes,
  columns : Int32,
  rows : Int32,
  background~ : Int32 = 0x101822,
) -> Grid? {
  guard columns > 0 &&
    columns <= 512 &&
    rows > 0 &&
    rows <= 256 &&
    pixels.length() == 8 * columns * rows &&
    background >= 0 &&
    background <= 0xFFFFFF else {
    return None
  }
  Some({ columns, rows, pixels, background, })
}

///|
fn Grid::color(self : Grid, offset : Int32) -> Int32 {
  let alpha = self.pixels[offset + 3].to_int()
  if alpha == 0 {
    return self.background
  }
  let mut color = 0
  for i in 0..<3 {
    let bg = (self.background >> (16 - 8 * i)) & 255
    let channel = self.pixels[offset + i].to_int()
    color = (color << 8) | ((channel * alpha + bg * (255 - alpha) + 127) / 255)
  }
  color
}

///|
/// Foreground and background RGB for the upper half block at a zero-based
/// position. A host that owns a cell buffer can use these without ANSI.
pub fn Grid::cell(self : Grid, column : Int32, row : Int32) -> (Int32, Int32)? {
  guard column >= 0 && column < self.columns && row >= 0 && row < self.rows else {
    return None
  }
  let offset = (row * 2 * self.columns + column) * 4
  Some((self.color(offset), self.color(offset + self.columns * 4)))
}

///|
fn ink(buf : StringBuilder, code : Int32, color : Int32) -> Unit {
  buf.write_string(
    "\u001b[\{code};2;\{color >> 16};\{(color >> 8) & 255};\{color & 255}m",
  )
}

///|
/// Return independent truecolor lines. Each line resets styling. No cursor
/// movement, screen management, trailing newline or input handling is added.
pub fn Grid::lines(self : Grid) -> Array[String] {
  Array::makei(self.rows, fn(y) {
    let buf = StringBuilder()
    let mut fg = -1
    let mut bg = -1
    for x in 0..<self.columns {
      let offset = (y * 2 * self.columns + x) * 4
      let top = self.color(offset)
      let bottom = self.color(offset + self.columns * 4)
      if bg != bottom {
        ink(buf, 48, bottom)
        bg = bottom
      }
      if top == bottom {
        buf.write_char(' ')
      } else {
        if fg != top {
          ink(buf, 38, top)
          fg = top
        }
        buf.write_char('▀')
      }
    }
    buf.write_string("\u001b[0m")
    buf.to_string()
  })
}

///|
/// Encode a truecolor frame with LF separators. An empty string indicates
/// invalid dimensions, byte length or background color.
#export_name("ansiFrame")
pub fn ansi_frame(
  pixels : Bytes,
  columns : Int32,
  rows : Int32,
  background : Int32,
) -> String {
  match Grid::new(pixels, columns, rows, background~) {
    Some(grid) => grid.lines().join("\n")
    None => ""
  }
}
