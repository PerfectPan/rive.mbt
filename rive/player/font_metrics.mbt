///|
/// Read-only metrics of an embedded SFNT (TrueType / OpenType) font, used on
/// demand when a layout measures text. Everything is normalized by unitsPerEm.
/// Reading is pure MoonBit with every access bounds-checked, so it behaves the
/// same on JS, Wasm-GC and Native, and a table that cannot be read makes the
/// font unusable here instead of producing a number.
priv struct SfntFont {
  data : Bytes
  upem : Double
  /// Distance from the baseline up to the ascender and down to the descender.
  ascent : Double
  descent : Double
  /// Top edge of the H and x outlines, like upstream make_lmx.
  cap_height : Double
  x_height : Double
  /// The header box of a variable font can be stale, so its outlines are read.
  variable : Bool
  /// The axes a variable font declares, each with the default its fvar record
  /// gives, in table order. Empty for a static font or an unreadable table.
  axis_defaults : Array[TextAxis]
  hmtx_off : Int32
  num_hmetrics : Int32
  num_glyphs : Int32
  /// Start, exclusive end and format of the chosen cmap subtable.
  cmap_sub : Int32
  cmap_end : Int32
  cmap_fmt : Int32
  loca_off : Int32
  /// Bytes per loca entry: 2 (short) or 4 (long); 0 without a usable glyf.
  loca_stride : Int32
  glyf_off : Int32
  glyf_end : Int32
  gpos_off : Int32
  gpos_end : Int32
  kern_lookups : Array[Int32]
}

///|
/// Glyphs one outline read may visit, so a composite nesting composites cannot
/// make measuring a line unbounded.
const SFNT_MAX_OUTLINE_PARTS : Int32 = 256

///|
/// Points of one simple glyph that are still read; a larger one falls back to
/// its header box.
const SFNT_MAX_POINTS : Int32 = 2048

///|
// Why: every varied style inspects the defaults of its font.
const SFNT_MAX_AXES : Int32 = 64

///|
fn sfnt_range_ok(off : Int32, need : Int32, limit : Int32) -> Bool {
  off >= 0 && need >= 0 && off <= limit && need <= limit - off
}

///|
fn sfnt_u16(data : Bytes, off : Int32) -> Int32 {
  (data[off].to_int() << 8) | data[off + 1].to_int()
}

///|
fn sfnt_i16(data : Bytes, off : Int32) -> Int32 {
  let v = sfnt_u16(data, off)
  if v >= 32768 {
    v - 65536
  } else {
    v
  }
}

///|
fn sfnt_u32(data : Bytes, off : Int32) -> UInt32 {
  (data[off].to_uint() << 24) |
  (data[off + 1].to_uint() << 16) |
  (data[off + 2].to_uint() << 8) |
  data[off + 3].to_uint()
}

///|
/// An unsigned table field as a length or offset, or -1 when it exceeds
/// `limit`. Table fields are read up to the file's end like a host reads them.
fn sfnt_size(u : UInt32, limit : Int32) -> Int32 {
  if u <= limit.reinterpret_as_uint() {
    u.reinterpret_as_int()
  } else {
    -1
  }
}

///|
/// The cmap subtable to read characters from: format 12 when present, else the
/// first format 4. It is read only up to the length it declares for itself
/// and never past the cmap table, and a subtable too short for what its
/// header counts is passed over.
fn sfnt_pick_cmap(
  data : Bytes,
  cmap_off : Int32,
  cmap_end : Int32,
) -> (Int32, Int32, Int32)? {
  // The version and the table count.
  if !sfnt_range_ok(cmap_off, 4, cmap_end) {
    return None
  }
  let mut chosen : (Int32, Int32, Int32)? = None
  let count = sfnt_u16(data, cmap_off + 2).min(64)
  for i in 0..<count {
    let rec = cmap_off + 4 + i * 8
    if !sfnt_range_ok(rec, 8, cmap_end) {
      break
    }
    let relative = sfnt_size(sfnt_u32(data, rec + 4), cmap_end - cmap_off)
    if relative < 0 {
      continue
    }
    let sub = cmap_off + relative
    if !sfnt_range_ok(sub, 16, cmap_end) {
      continue
    }
    let fmt = sfnt_u16(data, sub)
    let (sub_end, per_entry) = if fmt == 12 {
      // A 4-byte length, then a group of 12 bytes each.
      let declared = sfnt_size(sfnt_u32(data, sub + 4), cmap_end - sub)
      if declared < 0 {
        continue
      }
      (sub + declared, sfnt_size(sfnt_u32(data, sub + 12), 1048576) * 12)
    } else if fmt == 4 {
      // A 2-byte length, then endCode, the pad, startCode, idDelta and
      // idRangeOffset: 8 bytes per segment.
      (sub + sfnt_u16(data, sub + 2), sfnt_u16(data, sub + 6) * 4)
    } else {
      continue
    }
    // Why: the length a subtable declares is cut to the cmap table, so no
    // read follows it into whatever table lies after.
    if !sfnt_range_ok(sub + 16, per_entry, sub_end) ||
      !sfnt_range_ok(sub, sub_end - sub, cmap_end) {
      continue
    }
    if fmt == 12 {
      // Why: it covers every character, so nothing listed after it is read.
      return Some((sub, sub_end, fmt))
    }
    if chosen is None {
      chosen = Some((sub, sub_end, fmt))
    }
  }
  chosen
}

///|
/// Lookups the GPOS `kern` feature lists, in its order.
fn sfnt_kern_lookups(
  data : Bytes,
  gpos_off : Int32,
  gpos_end : Int32,
) -> Array[Int32] {
  let lookups : Array[Int32] = []
  if !sfnt_range_ok(gpos_off, 10, gpos_end) {
    return lookups
  }
  let feature_list = gpos_off + sfnt_u16(data, gpos_off + 6)
  let lookup_list = gpos_off + sfnt_u16(data, gpos_off + 8)
  if !sfnt_range_ok(feature_list, 2, gpos_end) ||
    !sfnt_range_ok(lookup_list, 2, gpos_end) {
    return lookups
  }
  let lookup_count = sfnt_u16(data, lookup_list)
  let features = sfnt_u16(data, feature_list).min(512)
  let seen : Set[Int32] = Set([])
  for i in 0..<features {
    let rec = feature_list + 2 + i * 6
    if !sfnt_range_ok(rec, 6, gpos_end) {
      break
    }
    // 'kern'
    if sfnt_u32(data, rec) != 0x6B65726EU {
      continue
    }
    let table = feature_list + sfnt_u16(data, rec + 4)
    if !sfnt_range_ok(table, 4, gpos_end) {
      continue
    }
    let count = sfnt_u16(data, table + 2).min(64)
    for j in 0..<count {
      if !sfnt_range_ok(table + 4 + j * 2, 2, gpos_end) {
        break
      }
      let lookup = sfnt_u16(data, table + 4 + j * 2)
      if lookup < lookup_count && !seen.contains(lookup) {
        seen.insert(lookup)
        lookups.push(lookup)
        if lookups.length() >= 32 {
          return lookups
        }
      }
    }
  }
  lookups
}

///|
/// Offset of a glyph's record inside glyf as `(start, end)`, or `(-1, -1)`
/// when it is empty or its loca entry is unusable.
fn SfntFont::glyph_span(self : SfntFont, glyph : Int32) -> (Int32, Int32) {
  if self.loca_stride == 0 || glyph < 0 || glyph >= self.num_glyphs {
    return (-1, -1)
  }
  let entry = self.loca_off + glyph * self.loca_stride
  let limit = self.glyf_end - self.glyf_off
  // Both offsets must land inside glyf, whatever the entry says.
  let (start, end) = if self.loca_stride == 2 {
    (sfnt_u16(self.data, entry) * 2, sfnt_u16(self.data, entry + 2) * 2)
  } else {
    (
      sfnt_size(sfnt_u32(self.data, entry), limit),
      sfnt_size(sfnt_u32(self.data, entry + 4), limit),
    )
  }
  if start >= 0 && end > start && end <= limit {
    (self.glyf_off + start, self.glyf_off + end)
  } else {
    (-1, -1)
  }
}

///|
/// The glyph a code point maps to, or -1 when the font does not have it.
fn SfntFont::char_glyph(self : SfntFont, cp : Int32) -> Int32 {
  if cp < 0 || cp > 0x10FFFF {
    return -1
  }
  let data = self.data
  let sub = self.cmap_sub
  let end = self.cmap_end
  let mut found = 0
  if self.cmap_fmt == 12 {
    let groups = sfnt_size(sfnt_u32(data, sub + 12), (end - sub - 16) / 12)
    if groups < 0 {
      return -1
    }
    let ucp = cp.reinterpret_as_uint()
    let mut lo = 0
    let mut hi = groups - 1
    while lo <= hi {
      let mid = lo + (hi - lo) / 2
      let rec = sub + 16 + mid * 12
      if ucp < sfnt_u32(data, rec) {
        hi = mid - 1
      } else if ucp > sfnt_u32(data, rec + 4) {
        lo = mid + 1
      } else {
        found = sfnt_size(
          sfnt_u32(data, rec + 8) + (ucp - sfnt_u32(data, rec)),
          self.num_glyphs - 1,
        )
        break
      }
    }
  } else if cp <= 0xFFFF {
    let segments = sfnt_u16(data, sub + 6) / 2
    let end_off = sub + 14
    let start_off = end_off + segments * 2 + 2
    let delta_off = start_off + segments * 2
    let range_off = delta_off + segments * 2
    let mut lo = 0
    let mut hi = segments - 1
    while lo <= hi {
      let mid = lo + (hi - lo) / 2
      if cp > sfnt_u16(data, end_off + mid * 2) {
        lo = mid + 1
      } else if cp < sfnt_u16(data, start_off + mid * 2) {
        hi = mid - 1
      } else {
        let delta = sfnt_i16(data, delta_off + mid * 2)
        let range = sfnt_u16(data, range_off + mid * 2)
        found = if range == 0 {
          (cp + delta) & 0xFFFF
        } else {
          let at = range_off +
            mid * 2 +
            range +
            (cp - sfnt_u16(data, start_off + mid * 2)) * 2
          if sfnt_range_ok(at, 2, end) && sfnt_u16(data, at) != 0 {
            (sfnt_u16(data, at) + delta) & 0xFFFF
          } else {
            0
          }
        }
        break
      }
    }
  }
  if found > 0 && found < self.num_glyphs {
    found
  } else {
    -1
  }
}

///|
fn sfnt_axis_defaults(
  data : Bytes,
  start : Int32,
  length : Int32,
) -> Array[TextAxis] {
  guard length >= 16 && sfnt_u16(data, start) == 1 else { return [] }
  let offset = sfnt_u16(data, start + 4)
  let count = sfnt_u16(data, start + 8)
  let stride = sfnt_u16(data, start + 10)
  // Why: the records must fit after the header, including any padding.
  // Multiplying two untrusted 16-bit sizes can overflow a signed Int32.
  guard offset >= 16 &&
    offset <= length &&
    stride >= 20 &&
    count <= (length - offset) / stride else {
    return []
  }
  let axes : Array[TextAxis] = []
  for i in 0..<count.min(SFNT_MAX_AXES) {
    let record = start + offset + i * stride
    let tag = sfnt_u32(data, record)
    if is_text_axis_tag(tag) {
      // Why: fvar stores minimum, default and maximum as signed 16.16 numbers.
      let raw = sfnt_u32(data, record + 8).reinterpret_as_int()
      axes.push({ tag: decode_tag(tag), value: raw.to_double() / 65536.0, })
    }
  }
  axes
}

///|
/// Advance width of a glyph in em.
fn SfntFont::glyph_advance(self : SfntFont, glyph : Int32) -> Double {
  if glyph < 0 || glyph >= self.num_glyphs {
    return 0.0
  }
  let at = if glyph < self.num_hmetrics { glyph } else { self.num_hmetrics - 1 }
  sfnt_u16(self.data, self.hmtx_off + at * 4).to_double() / self.upem
}

///|
/// Vertical extent a glyph's header declares, y-down from its baseline in em,
/// or `None` when it is empty.
fn SfntFont::header_ink(self : SfntFont, glyph : Int32) -> (Double, Double)? {
  let (start, end) = self.glyph_span(glyph)
  if end - start < 10 {
    return None
  }
  let low = sfnt_i16(self.data, start + 4)
  let high = sfnt_i16(self.data, start + 8)
  if high <= low {
    None
  } else {
    Some((-high.to_double() / self.upem, -low.to_double() / self.upem))
  }
}

///|
/// Lowest and highest y of a simple glyph's points, in font units.
fn SfntFont::simple_glyph_y(
  self : SfntFont,
  start : Int32,
  end : Int32,
) -> (Int32, Int32)? {
  let data = self.data
  let contours = sfnt_i16(data, start)
  // Ten bytes of header, then an end point per contour and the instruction length.
  if contours <= 0 || !sfnt_range_ok(start + 10, contours * 2 + 2, end) {
    return None
  }
  let count = sfnt_u16(data, start + 10 + (contours - 1) * 2) + 1
  if count > SFNT_MAX_POINTS {
    return None
  }
  let instructions = start + 10 + contours * 2
  if !sfnt_range_ok(instructions, 2, end) {
    return None
  }
  let mut at = instructions + 2 + sfnt_u16(data, instructions)
  let flags : Array[Int32] = Array::makei(count, fn(_) { 0 })
  let mut i = 0
  while i < count {
    if !sfnt_range_ok(at, 1, end) {
      return None
    }
    let flag = data[at].to_int()
    at += 1
    if (flag & 8) != 0 {
      if !sfnt_range_ok(at, 1, end) {
        return None
      }
      let repeat = data[at].to_int() + 1
      at += 1
      if repeat > count - i {
        return None
      }
      for k in 0..<repeat {
        flags[i + k] = flag
      }
      i += repeat
    } else {
      flags[i] = flag
      i += 1
    }
  }
  // x comes first and the y record starts wherever it ends.
  for i in 0..<count {
    let flag = flags[i]
    if (flag & 2) != 0 {
      if !sfnt_range_ok(at, 1, end) {
        return None
      }
      at += 1
    } else if (flag & 16) == 0 {
      if !sfnt_range_ok(at, 2, end) {
        return None
      }
      at += 2
    }
  }
  let mut y = 0
  let mut low = 0x7FFFFFFF
  let mut high = -0x80000000
  for i in 0..<count {
    let flag = flags[i]
    if (flag & 4) != 0 {
      if !sfnt_range_ok(at, 1, end) {
        return None
      }
      let delta = data[at].to_int()
      at += 1
      y += if (flag & 32) != 0 { delta } else { -delta }
    } else if (flag & 32) == 0 {
      if !sfnt_range_ok(at, 2, end) {
        return None
      }
      y += sfnt_i16(data, at)
      at += 2
    }
    if y < low {
      low = y
    }
    if y > high {
      high = y
    }
  }
  if high <= low {
    None
  } else {
    Some((low, high))
  }
}

///|
/// A signed 8-bit component offset.
fn sfnt_signed_byte(b : Byte) -> Double {
  let v = b.to_int()
  if v >= 128 {
    (v - 256).to_double()
  } else {
    v.to_double()
  }
}

///|
/// Outline box of a glyph in em, y-down from its baseline as
/// `(left, top, right, bottom)`. `None` when it draws nothing, its points
/// cannot be read, the read has visited too many parts, or a component is
/// placed by matching points, which is not read.
fn SfntFont::glyph_box(
  self : SfntFont,
  glyph : Int32,
  budget : Ref[Int32],
) -> (Double, Double, Double, Double)? {
  // Why: every visit spends from the budget, a part that cannot be read too,
  // so nothing a composite nests can be visited without end.
  budget.val -= 1
  if budget.val < 0 {
    return None
  }
  let (start, end) = self.glyph_span(glyph)
  // A record holds at least the contour count and the box.
  if start < 0 || end - start < 10 {
    return None
  }
  let data = self.data
  if sfnt_i16(data, start) >= 0 {
    guard self.simple_glyph_y(start, end) is Some((low, high)) else {
      return None
    }
    return Some(
      (
        sfnt_i16(data, start + 2).to_double() / self.upem,
        -high.to_double() / self.upem,
        sfnt_i16(data, start + 6).to_double() / self.upem,
        -low.to_double() / self.upem,
      ),
    )
  }
  // A composite: the union of its components' boxes, each under its own
  // offset and transform, in font units. Its records start after the header.
  let mut at = start + 10
  let mut more = true
  let mut left = 1.0e300
  // The y range is kept y-up, as the component offsets and transforms are.
  let mut low = 1.0e300
  let mut high = -1.0e300
  let mut right = -1.0e300
  while more {
    if budget.val < 0 || !sfnt_range_ok(at, 4, end) {
      return None
    }
    let flags = sfnt_u16(data, at)
    let part = sfnt_u16(data, at + 2)
    at += 4
    // Flag 0x2: the arguments are an x and a y offset. Without it they are
    // point numbers to match, which is not read.
    if (flags & 2) == 0 {
      return None
    }
    // Flag 0x1: two 16-bit offsets, else two signed 8-bit ones.
    let (dx, dy) = if (flags & 1) != 0 {
      if !sfnt_range_ok(at, 4, end) {
        return None
      }
      let pair = (
        sfnt_i16(data, at).to_double(),
        sfnt_i16(data, at + 2).to_double(),
      )
      at += 4
      pair
    } else {
      if !sfnt_range_ok(at, 2, end) {
        return None
      }
      let pair = (sfnt_signed_byte(data[at]), sfnt_signed_byte(data[at + 1]))
      at += 2
      pair
    }
    let matrix_len = if (flags & 0x80) != 0 {
      8
    } else if (flags & 0x40) != 0 {
      4
    } else if (flags & 8) != 0 {
      2
    } else {
      0
    }
    if !sfnt_range_ok(at, matrix_len, end) {
      return None
    }
    let unit = 16384.0
    let mut xscale = 1.0
    let mut scale01 = 0.0
    let mut scale10 = 0.0
    let mut yscale = 1.0
    // Why: a component without a transform ends with its arguments, which can
    // be the last bytes of the file, so the first value is read only when the
    // transform has one.
    if matrix_len == 2 {
      xscale = sfnt_i16(data, at).to_double() / unit
      yscale = xscale
    } else if matrix_len == 4 {
      xscale = sfnt_i16(data, at).to_double() / unit
      yscale = sfnt_i16(data, at + 2).to_double() / unit
    } else if matrix_len == 8 {
      // xscale, scale01, scale10, yscale, in that order.
      xscale = sfnt_i16(data, at).to_double() / unit
      scale01 = sfnt_i16(data, at + 2).to_double() / unit
      scale10 = sfnt_i16(data, at + 4).to_double() / unit
      yscale = sfnt_i16(data, at + 6).to_double() / unit
    }
    at += matrix_len
    // x' = xscale * x + scale10 * y and y' = scale01 * x + yscale * y.
    // SCALED_COMPONENT_OFFSET (0x800): the offset goes through it as well.
    let (ox, oy) = if (flags & 0x800) != 0 {
      (xscale * dx + scale10 * dy, scale01 * dx + yscale * dy)
    } else {
      (dx, dy)
    }
    if self.glyph_box(part, budget) is Some((l, t, r, b)) {
      // Why: offsets and transforms are y-up like the table, so the component
      // box is turned y-up for them and back afterwards.
      let xs = [l * self.upem, r * self.upem]
      let ys = [-b * self.upem, -t * self.upem]
      for px in xs {
        for py in ys {
          let x = xscale * px + scale10 * py + ox
          let y = scale01 * px + yscale * py + oy
          if x < left {
            left = x
          }
          if x > right {
            right = x
          }
          if y < low {
            low = y
          }
          if y > high {
            high = y
          }
        }
      }
    }
    more = (flags & 0x20) != 0
  }
  if left > right || low > high {
    None
  } else {
    Some(
      (left / self.upem, -high / self.upem, right / self.upem, -low / self.upem),
    )
  }
}

///|
/// Vertical extent of a glyph's outline, y-down from its baseline in em.
/// `None` when it draws nothing. A variable font is read from its points
/// because its header box may describe another instance; a static font's
/// header box is its outline.
fn SfntFont::glyph_ink(
  self : SfntFont,
  glyph : Int32,
  budget : Ref[Int32],
) -> (Double, Double)? {
  if !self.variable {
    if self.header_ink(glyph) is Some(header) {
      return Some(header)
    }
  }
  match self.glyph_box(glyph, budget) {
    Some((_, top, _, bottom)) if top < bottom => Some((top, bottom))
    _ => if self.variable { self.header_ink(glyph) } else { None }
  }
}

///|
fn sfnt_coverage_index(
  data : Bytes,
  cov : Int32,
  end : Int32,
  glyph : Int32,
) -> Int32 {
  if !sfnt_range_ok(cov, 4, end) {
    return -1
  }
  let fmt = sfnt_u16(data, cov)
  let count = sfnt_u16(data, cov + 2)
  if fmt == 1 {
    if !sfnt_range_ok(cov + 4, count * 2, end) {
      return -1
    }
    let mut lo = 0
    let mut hi = count - 1
    while lo <= hi {
      let mid = lo + (hi - lo) / 2
      let g = sfnt_u16(data, cov + 4 + mid * 2)
      if glyph < g {
        hi = mid - 1
      } else if glyph > g {
        lo = mid + 1
      } else {
        return mid
      }
    }
  } else if fmt == 2 && sfnt_range_ok(cov + 4, count * 6, end) {
    let mut lo = 0
    let mut hi = count - 1
    while lo <= hi {
      let mid = lo + (hi - lo) / 2
      let rec = cov + 4 + mid * 6
      if glyph < sfnt_u16(data, rec) {
        hi = mid - 1
      } else if glyph > sfnt_u16(data, rec + 2) {
        lo = mid + 1
      } else {
        return sfnt_u16(data, rec + 4) + (glyph - sfnt_u16(data, rec))
      }
    }
  }
  -1
}

///|
/// The class a ClassDef gives a glyph, 0 when the table does not list it.
fn sfnt_class_of(data : Bytes, cd : Int32, end : Int32, glyph : Int32) -> Int32 {
  if !sfnt_range_ok(cd, 6, end) {
    return 0
  }
  let fmt = sfnt_u16(data, cd)
  if fmt == 1 {
    // Format 1: startGlyphID, glyphCount, then one class per glyph from the
    // start on.
    let first = sfnt_u16(data, cd + 2)
    let count = sfnt_u16(data, cd + 4)
    if sfnt_range_ok(cd + 6, count * 2, end) &&
      glyph >= first &&
      glyph < first + count {
      return sfnt_u16(data, cd + 6 + (glyph - first) * 2)
    }
    return 0
  }
  // Format 2: classRangeCount, then start, end and class per range.
  let count = sfnt_u16(data, cd + 2)
  if fmt == 2 && sfnt_range_ok(cd + 4, count * 6, end) {
    let mut lo = 0
    let mut hi = count - 1
    while lo <= hi {
      let mid = lo + (hi - lo) / 2
      let rec = cd + 4 + mid * 6
      if glyph < sfnt_u16(data, rec) {
        hi = mid - 1
      } else if glyph > sfnt_u16(data, rec + 2) {
        lo = mid + 1
      } else {
        return sfnt_u16(data, rec + 4)
      }
    }
  }
  0
}

///|
fn sfnt_record_bytes(format : Int32) -> Int32 {
  let mut bytes = 0
  for bit in 0..<8 {
    if (format & (1 << bit)) != 0 {
      bytes += 2
    }
  }
  bytes
}

///|
/// xAdvance of a value record at `at`, 0 when the record has none.
fn sfnt_x_advance(
  data : Bytes,
  format : Int32,
  at : Int32,
  end : Int32,
) -> Int32 {
  if (format & 4) == 0 {
    return 0
  }
  let mut value = at
  if (format & 1) != 0 {
    value += 2
  }
  if (format & 2) != 0 {
    value += 2
  }
  if sfnt_range_ok(value, 2, end) {
    sfnt_i16(data, value)
  } else {
    0
  }
}

///|
/// Horizontal kerning between two glyphs from GPOS `kern` PairPos lookups, in
/// em. Within one lookup the first subtable covering the pair is the only one
/// that applies; lookups add up.
fn SfntFont::kern_pair(self : SfntFont, left : Int32, right : Int32) -> Double {
  let data = self.data
  let base = self.gpos_off
  let end = self.gpos_end
  if self.kern_lookups.is_empty() || !sfnt_range_ok(base, 10, end) {
    return 0.0
  }
  let lookup_list = base + sfnt_u16(data, base + 8)
  if !sfnt_range_ok(lookup_list, 2, end) {
    return 0.0
  }
  let lookup_count = sfnt_u16(data, lookup_list)
  let mut total = 0
  for lookup in self.kern_lookups {
    if lookup >= lookup_count ||
      !sfnt_range_ok(lookup_list + 2 + lookup * 2, 2, end) {
      continue
    }
    let at = lookup_list + sfnt_u16(data, lookup_list + 2 + lookup * 2)
    if !sfnt_range_ok(at, 6, end) {
      continue
    }
    // A PairPos lookup positions a pair directly (type 2) or through an
    // Extension lookup (type 9) whose subtables point at the PairPos.
    let lookup_type = sfnt_u16(data, at)
    if lookup_type != 2 && lookup_type != 9 {
      continue
    }
    let subtables = sfnt_u16(data, at + 4).min(64)
    for i in 0..<subtables {
      if !sfnt_range_ok(at + 6 + i * 2, 2, end) {
        break
      }
      let mut sub = at + sfnt_u16(data, at + 6 + i * 2)
      if lookup_type == 9 {
        // Extension format 1 names the lookup type it stands for and where
        // that subtable is, relative to the extension.
        if !sfnt_range_ok(sub, 8, end) ||
          sfnt_u16(data, sub) != 1 ||
          sfnt_u16(data, sub + 2) != 2 {
          continue
        }
        let to = sfnt_size(sfnt_u32(data, sub + 4), end - sub)
        if to < 0 {
          continue
        }
        sub = sub + to
      }
      // Both PairPos formats open with the format, a coverage offset and the
      // two value formats. Only an xAdvance in the first record kerns.
      if !sfnt_range_ok(sub, 10, end) {
        continue
      }
      // The subtable format is its own field: 1 lists pairs, 2 uses classes.
      let fmt = sfnt_u16(data, sub)
      let value1 = sfnt_u16(data, sub + 4)
      if (fmt != 1 && fmt != 2) || (value1 & 4) == 0 {
        continue
      }
      // Format 2 goes on with two class definition offsets and two counts.
      if fmt == 2 && !sfnt_range_ok(sub, 16, end) {
        continue
      }
      let covered = sfnt_coverage_index(
        data,
        sub + sfnt_u16(data, sub + 2),
        end,
        left,
      )
      if covered < 0 {
        continue
      }
      let value2 = sfnt_u16(data, sub + 6)
      let stride = sfnt_record_bytes(value1) + sfnt_record_bytes(value2)
      let mut kerned = false
      if fmt == 1 {
        let sets = sfnt_u16(data, sub + 8)
        if covered < sets && sfnt_range_ok(sub + 10 + covered * 2, 2, end) {
          let set = sub + sfnt_u16(data, sub + 10 + covered * 2)
          if sfnt_range_ok(set, 2, end) {
            let pairs = sfnt_u16(data, set)
            if sfnt_range_ok(set + 2, pairs * (2 + stride), end) &&
              stride + 2 > 0 {
              let mut lo = 0
              let mut hi = pairs - 1
              while lo <= hi {
                let mid = lo + (hi - lo) / 2
                let rec = set + 2 + mid * (2 + stride)
                let second = sfnt_u16(data, rec)
                if right < second {
                  hi = mid - 1
                } else if right > second {
                  lo = mid + 1
                } else {
                  total += sfnt_x_advance(data, value1, rec + 2, end)
                  kerned = true
                  break
                }
              }
            }
          }
        }
      } else if fmt == 2 {
        // Every pair of classes has a record here, so one that covers the
        // first glyph always positions the pair, even with a zero adjustment.
        kerned = true
        let class1 = sfnt_class_of(
          data,
          sub + sfnt_u16(data, sub + 8),
          end,
          left,
        )
        let class2 = sfnt_class_of(
          data,
          sub + sfnt_u16(data, sub + 10),
          end,
          right,
        )
        let count1 = sfnt_u16(data, sub + 12)
        let count2 = sfnt_u16(data, sub + 14)
        if stride > 0 && class1 < count1 && class2 < count2 {
          // Why: a row is used only when it fits before the table ends. The
          // division goes first, so class1 * count2 stays below the bytes left
          // and cannot overflow.
          if class1 < (end - sub - 16) / stride / count2 {
            let rec = sub + 16 + (class1 * count2 + class2) * stride
            if sfnt_range_ok(rec, stride, end) {
              total += sfnt_x_advance(data, value1, rec, end)
            }
          }
        }
      }
      // Why: a later subtable of the same lookup never adds to a pair an
      // earlier one already positioned.
      if kerned {
        break
      }
    }
  }
  total.to_double() / self.upem
}

///|
/// Read an embedded font. `None` when it is not an SFNT file or a table a
/// measurement needs is missing, truncated or inconsistent.
fn parse_sfnt_font(data : Bytes) -> SfntFont? {
  let total = data.length()
  if total < 28 {
    return None
  }
  let magic = sfnt_u32(data, 0)
  if magic != 0x00010000U && magic != 0x74727565U && magic != 0x4F54544FU {
    return None
  }
  let num_tables = sfnt_u16(data, 4)
  if num_tables == 0 || num_tables * 16 > total - 12 {
    return None
  }
  let mut head : (Int32, Int32) = (-1, 0)
  let mut hhea : (Int32, Int32) = (-1, 0)
  let mut maxp : (Int32, Int32) = (-1, 0)
  let mut hmtx : (Int32, Int32) = (-1, 0)
  let mut cmap : (Int32, Int32) = (-1, 0)
  let mut os2 : (Int32, Int32) = (-1, 0)
  let mut loca : (Int32, Int32) = (-1, 0)
  let mut glyf : (Int32, Int32) = (-1, 0)
  let mut gpos : (Int32, Int32) = (-1, 0)
  let mut fvar : (Int32, Int32)? = None
  for i in 0..<num_tables {
    let rec = 12 + i * 16
    let off = sfnt_size(sfnt_u32(data, rec + 8), total)
    if off < 0 {
      continue
    }
    let len = sfnt_size(sfnt_u32(data, rec + 12), total)
    if len < 0 {
      continue
    }
    let span = (off, len.min(total - off))
    match sfnt_u32(data, rec) {
      0x68656164U => head = span
      0x68686561U => hhea = span
      0x6D617870U => maxp = span
      0x686D7478U => hmtx = span
      0x636D6170U => cmap = span
      0x4F532F32U => os2 = span
      0x6C6F6361U => loca = span
      0x676C7966U => glyf = span
      0x47504F53U => gpos = span
      0x66766172U => fvar = if len >= 16 { Some(span) } else { None }
      _ => ()
    }
  }
  let (head_off, head_len) = head
  let (hhea_off, hhea_len) = hhea
  let (maxp_off, maxp_len) = maxp
  let (hmtx_off, hmtx_len) = hmtx
  let (cmap_off, cmap_len) = cmap
  if head_off < 0 ||
    head_len < 54 ||
    hhea_off < 0 ||
    hhea_len < 36 ||
    maxp_off < 0 ||
    maxp_len < 6 ||
    hmtx_off < 0 ||
    cmap_off < 0 {
    return None
  }
  let upem = sfnt_u16(data, head_off + 18).to_double()
  let num_glyphs = sfnt_u16(data, maxp_off + 4)
  let num_hmetrics = sfnt_u16(data, hhea_off + 34)
  if upem < 16.0 ||
    num_glyphs == 0 ||
    num_hmetrics == 0 ||
    !sfnt_range_ok(hmtx_off, num_hmetrics * 4, hmtx_off + hmtx_len) {
    return None
  }
  // hhea ascender and descender, which the upstream shaper reports.
  let ascent = sfnt_i16(data, hhea_off + 4).to_double() / upem
  let descent = (-sfnt_i16(data, hhea_off + 6).to_double() / upem).max(0.0)
  if !(ascent > 0.0) {
    return None
  }
  guard sfnt_pick_cmap(data, cmap_off, cmap_off + cmap_len)
    is Some((cmap_sub, cmap_end, cmap_fmt)) else {
    return None
  }
  let (loca_off, loca_len) = loca
  let (glyf_off, glyf_len) = glyf
  let entries = num_glyphs + 1
  let mut loca_stride = 0
  if glyf_off >= 0 &&
    glyf_len > 0 &&
    sfnt_i16(data, head_off + 50) == 0 &&
    sfnt_range_ok(loca_off, entries * 2, loca_off + loca_len) {
    loca_stride = 2
  } else if glyf_off >= 0 &&
    glyf_len > 0 &&
    sfnt_i16(data, head_off + 50) == 1 &&
    sfnt_range_ok(loca_off, entries * 4, loca_off + loca_len) {
    loca_stride = 4
  }
  // OS/2 version 2 and later carry the cap and x height of a font whose
  // reference glyphs cannot be read.
  let (os2_off, os2_len) = os2
  let has_os2 = os2_off >= 0 && os2_len >= 90 && sfnt_u16(data, os2_off) >= 2
  let os2_cap = if has_os2 {
    (sfnt_i16(data, os2_off + 88).to_double() / upem).max(0.0)
  } else {
    0.0
  }
  let os2_ex = if has_os2 {
    (sfnt_i16(data, os2_off + 86).to_double() / upem).max(0.0)
  } else {
    0.0
  }
  let (gpos_off, gpos_len) = gpos
  let variable = fvar is Some(_)
  let font : SfntFont = {
    data,
    upem,
    ascent,
    descent,
    cap_height: ascent,
    x_height: ascent,
    variable,
    axis_defaults: match fvar {
      Some((off, len)) => sfnt_axis_defaults(data, off, len)
      None => []
    },
    hmtx_off,
    num_hmetrics,
    num_glyphs,
    cmap_sub,
    cmap_end,
    cmap_fmt,
    loca_off,
    loca_stride,
    glyf_off,
    glyf_end: glyf_off + glyf_len,
    gpos_off,
    gpos_end: gpos_off + gpos_len,
    kern_lookups: sfnt_kern_lookups(data, gpos_off, gpos_off + gpos_len),
  }
  // Upstream takes these from the top of the H and x outlines. The outlines
  // read here are the default master of a variable font, while the file draws
  // another instance of it, so there the heights OS/2 declares for the font
  // are the closer ones. A font without the glyph keeps its ascent, which
  // makes a trim to it change nothing.
  let cap = font.outline_top(0x48)
  let ex = font.outline_top(0x78)
  Some({
    ..font,
    cap_height: if variable && os2_cap > 0.0 {
      os2_cap
    } else if cap > 0.0 {
      cap
    } else if os2_cap > 0.0 {
      os2_cap
    } else {
      ascent
    },
    x_height: if variable && os2_ex > 0.0 {
      os2_ex
    } else if ex > 0.0 {
      ex
    } else if os2_ex > 0.0 {
      os2_ex
    } else {
      ascent
    },
  })
}

///|
/// Height of the top edge of a code point's outline above the baseline in em,
/// or 0 when the font lacks the glyph or it draws nothing.
fn SfntFont::outline_top(self : SfntFont, cp : Int32) -> Double {
  let glyph = self.char_glyph(cp)
  if glyph >= 0 {
    let budget : Ref[Int32] = Ref(SFNT_MAX_OUTLINE_PARTS)
    match self.glyph_ink(glyph, budget) {
      Some((top, _)) => if top < 0.0 { return -top }
      None => ()
    }
  }
  0.0
}

///|
/// The embedded font with a file asset index, read once per cache. A font
/// that is not embedded, or not readable as SFNT, is remembered as `None`.
fn lookup_sfnt_font(
  media : Media,
  cache : Map[Int32, SfntFont?],
  font_asset_id : Int32,
) -> SfntFont? {
  if font_asset_id < 0 {
    return None
  }
  guard cache.get(font_asset_id) is Some(cached) else {
    let parsed = match media.assets.get(font_asset_id) {
      Some(asset) if asset.kind == 141 => parse_sfnt_font(asset.data)
      _ => None
    }
    cache[font_asset_id] = parsed
    return parsed
  }
  cached
}
