///|
/// One styled run while measuring text for a layout.
priv struct MeasuredRun {
  font : SfntFont?
  size : Double
  /// Cap and x height in pixels, or 0 without a readable font.
  cap : Double
  ex : Double
  /// Ascent (positive up) and descent from the font, before a custom line height.
  natural_ascent : Double
  natural_descent : Double
  /// Ascent and descent of a line the run sits on, after a custom line height.
  ascent : Double
  descent : Double
  letter_spacing : Double
}

///|
/// A stretch of a run a line breaks around: whitespace, one ideograph, or a
/// word that stays together unless it has to be cut.
priv struct TextToken {
  run : Int32
  start : Int32
  end : Int32
  is_space : Bool
}

///|
/// One visual line of measured text.
priv struct MeasuredLine {
  /// Advance up to the last character that is not a space.
  width : Double
  /// The ascent the first line of the text uses, which ignores a custom line height.
  real_ascent : Double
  ascent : Double
  descent : Double
  /// The largest cap, x height and natural descent of the styles on the line.
  cap : Double
  ex : Double
  natural_descent : Double
  /// The highest and lowest outline on the line, y-down from its baseline.
  ink_top : Double
  ink_bottom : Double
  /// False for a line that holds nothing, not even a space.
  has_chunk : Bool
}

///|
/// The line being filled while text is broken into lines.
priv struct LineFill {
  /// Whether a trim edge asks for the outlines, which are the only reason to
  /// read them glyph by glyph.
  ink : Bool
  /// Glyphs left to visit in the outlines of the line.
  budget : Ref[Int32]
  mut cursor : Double
  mut trailing : Double
  mut chunks : Int32
  mut words : Int32
  mut real_ascent : Double
  mut ascent : Double
  mut descent : Double
  mut cap : Double
  mut ex : Double
  mut natural_descent : Double
  mut ink_top : Double
  mut ink_bottom : Double
}

///|
fn LineFill::start(ink : Bool) -> LineFill {
  {
    ink,
    budget: Ref(SFNT_MAX_OUTLINE_PARTS),
    cursor: 0.0,
    trailing: 0.0,
    chunks: 0,
    words: 0,
    real_ascent: 0.0,
    ascent: 0.0,
    descent: 0.0,
    cap: 0.0,
    ex: 0.0,
    natural_descent: 0.0,
    ink_top: 1.0e300,
    ink_bottom: -1.0e300,
  }
}

///|
fn LineFill::add_space(
  self : LineFill,
  run : MeasuredRun,
  width : Double,
) -> Unit {
  self.cursor += width
  self.trailing += width
  self.chunks += 1
  // A space sits on the line like any glyph, so its style counts for the
  // line's metrics and for a trim to the cap or x height.
  if run.natural_ascent > self.real_ascent {
    self.real_ascent = run.natural_ascent
  }
  if run.ascent > self.ascent {
    self.ascent = run.ascent
  }
  if run.descent > self.descent {
    self.descent = run.descent
  }
  if run.cap > self.cap {
    self.cap = run.cap
  }
  if run.ex > self.ex {
    self.ex = run.ex
  }
  if run.natural_descent > self.natural_descent {
    self.natural_descent = run.natural_descent
  }
}

///|
fn LineFill::add_word(
  self : LineFill,
  run : MeasuredRun,
  chars : Array[Char],
  start : Int32,
  end : Int32,
  width : Double,
) -> Unit {
  self.cursor += width
  self.trailing = 0.0
  self.chunks += 1
  self.words += 1
  if run.natural_ascent > self.real_ascent {
    self.real_ascent = run.natural_ascent
  }
  if run.ascent > self.ascent {
    self.ascent = run.ascent
  }
  if run.descent > self.descent {
    self.descent = run.descent
  }
  if run.cap > self.cap {
    self.cap = run.cap
  }
  if run.ex > self.ex {
    self.ex = run.ex
  }
  if run.natural_descent > self.natural_descent {
    self.natural_descent = run.natural_descent
  }
  if self.ink {
    for i in start..<end {
      match run.char_ink(run.char_glyph(chars[i]), self.budget) {
        Some((top, bottom)) => {
          if top < self.ink_top {
            self.ink_top = top
          }
          if bottom > self.ink_bottom {
            self.ink_bottom = bottom
          }
        }
        None => ()
      }
    }
  }
}

///|
/// The line so far, then start the next one. Trailing spaces hang past a line
/// and a line of only spaces takes the height of the first style.
fn LineFill::finish(
  self : LineFill,
  runs : Array[MeasuredRun],
  out : Array[MeasuredLine],
) -> Unit {
  let empty = self.words == 0
  out.push({
    width: if empty {
      0.0
    } else {
      (self.cursor - self.trailing).max(0.0)
    },
    real_ascent: if empty {
      runs[0].natural_ascent
    } else {
      self.real_ascent
    },
    ascent: if empty {
      runs[0].ascent
    } else {
      self.ascent
    },
    descent: if empty {
      runs[0].descent
    } else {
      self.descent
    },
    cap: self.cap,
    ex: self.ex,
    natural_descent: self.natural_descent,
    ink_top: self.ink_top,
    ink_bottom: self.ink_bottom,
    has_chunk: self.chunks > 0,
  })
  self.cursor = 0.0
  self.trailing = 0.0
  self.chunks = 0
  self.words = 0
  self.real_ascent = 0.0
  self.ascent = 0.0
  self.descent = 0.0
  self.cap = 0.0
  self.ex = 0.0
  self.natural_descent = 0.0
  self.ink_top = 1.0e300
  self.ink_bottom = -1.0e300
  self.budget.val = SFNT_MAX_OUTLINE_PARTS
}

///|
/// Intrinsic size of a Text (134): the laid-out content for an auto-sized box,
/// or the authored box for a fixed one. Runs that draw with an embedded font
/// are measured from its tables the way the host lays them out, so a slot
/// that hugs the text is the size it is drawn at. Text without a readable
/// embedded font keeps the constant estimate it always had.
fn estimate_text_intrinsic(
  f : Frame,
  text_id : Int32,
  media~ : Media = empty_media(),
  fonts~ : Map[Int32, SfntFont?] = Map([]),
) -> (Double, Double) {
  let sizing = f.num(text_id, 284, 0.0).to_int()
  let authored_w = f.num(text_id, 285, 0.0).max(0.0)
  let authored_h = f.num(text_id, 286, 0.0).max(0.0)
  if sizing == 2 && authored_w > 0.0 && authored_h > 0.0 {
    return (authored_w, authored_h)
  }
  if f.styled_runs.contains(text_id) {
    return estimate_text_legacy(f, text_id)
  }
  let runs : Array[MeasuredRun] = []
  let texts : Array[Array[Char]] = []
  let mut measured = false
  for (run_id, style_id) in f.text_run_styles(text_id) {
    let content = f.str(run_id, 268, "")
    if content.is_empty() {
      continue
    }
    let run = measure_text_run(f, style_id, media, fonts)
    if run.font is Some(_) {
      measured = true
    }
    runs.push(run)
    texts.push(content.to_array())
  }
  if !measured {
    return estimate_text_legacy(f, text_id)
  }
  measure_text_runs(f, text_id, runs, texts, sizing, authored_w)
}

///|
fn measure_text_run(
  f : Frame,
  style_id : Int32,
  media : Media,
  fonts : Map[Int32, SfntFont?],
) -> MeasuredRun {
  let has_style = style_id >= 0
  let size = (if has_style { f.num(style_id, 274, 12.0) } else { 12.0 }).clamp(
    min=0.5,
    max=1.0e6,
  )
  let raw_line_height = if has_style {
    f.num(style_id, 370, -1.0)
  } else {
    -1.0
  }
  let line_height = if raw_line_height >= 0.0 {
    raw_line_height.clamp(min=0.0, max=1.0e6)
  } else {
    -1.0
  }
  let raw_font = if has_style {
    f.uint(style_id, 279, 0xFFFF_FFFFU)
  } else {
    0xFFFF_FFFFU
  }
  let font = lookup_sfnt_font(
    media,
    fonts,
    if raw_font <= 2147483647U {
      raw_font.reinterpret_as_int()
    } else {
      -1
    },
  )
  let (natural_ascent, natural_descent, cap, ex) = match font {
    Some(font) =>
      (
        font.ascent * size,
        font.descent * size,
        font.cap_height * size,
        font.x_height * size,
      )
    None => (0.95 * size, 0.25 * size, 0.0, 0.0)
  }
  let (ascent, descent) = if line_height >= 0.0 {
    let total = natural_ascent + natural_descent
    let ascent = if total > 0.0 {
      natural_ascent / total * line_height
    } else {
      line_height
    }
    (ascent, line_height - ascent)
  } else {
    (natural_ascent, natural_descent)
  }
  {
    font,
    size,
    cap,
    ex,
    natural_ascent,
    natural_descent,
    ascent,
    descent,
    letter_spacing: (if has_style { f.num(style_id, 390, 0.0) } else { 0.0 }).clamp(
      min=-1.0e6,
      max=1.0e6,
    ),
  }
}

///|
/// Each TextValueRun (135) of a Text with the style it draws with: the text
/// style it names, else the Text's first style, else none (-1).
fn Frame::text_run_styles(f : Frame, id : Int32) -> Array[(Int32, Int32)] {
  let first_style = first_text_style_child(f, id)
  let out : Array[(Int32, Int32)] = []
  for child in f.children[id] {
    if f.objects[child].kind != 135 {
      continue
    }
    let raw_style = f.uint(child, 272, 0xFFFF_FFFFU)
    let requested = if raw_style <= 2147483647U {
      raw_style.reinterpret_as_int()
    } else {
      -1
    }
    let style = if f.objects.get(requested) is Some(sobj) &&
      is_text_style_kind(sobj.kind) {
      requested
    } else {
      first_style
    }
    out.push((child, style))
  }
  out
}

///|
/// Linefeed, carriage return and the line separator end a line; every other
/// character the host treats as whitespace is a space token.
fn is_text_line_break(ch : Char) -> Bool {
  ch == '\r' || ch == '\n' || ch == '\u{2028}'
}

///|
fn is_text_space(ch : Char) -> Bool {
  if is_text_line_break(ch) {
    return false
  }
  let cp = ch.to_int()
  cp <= 0x20 ||
  cp == 0x0085 ||
  cp == 0x1680 ||
  (cp >= 0x2000 && cp <= 0x200b && cp != 0x2007) ||
  cp == 0x2029 ||
  cp == 0x205f ||
  cp == 0x3000
}

///|
fn is_text_breakable(ch : Char) -> Bool {
  let cp = ch.to_int()
  (cp >= 0x2e80 && cp <= 0x9fff) ||
  (cp >= 0xf900 && cp <= 0xfaff) ||
  (cp >= 0xfe30 && cp <= 0xfe4f) ||
  (cp >= 0xff00 && cp <= 0xffef) ||
  (cp >= 0x20000 && cp <= 0x2fa1f)
}

///|
/// The advance a run without a readable font assumes for a character, as a
/// fraction of its font size.
fn estimated_char_ratio(ch : Char) -> Double {
  let cp = ch.to_int()
  if cp == 0x20 {
    0.32
  } else if (cp >= 0x2E80 && cp <= 0x9FFF) ||
    (cp >= 0xAC00 && cp <= 0xD7AF) ||
    (cp >= 0xFF00 && cp <= 0xFFEF) {
    1.0
  } else {
    0.58
  }
}

///|
/// The glyph a run's font holds for a character, or -1 when it has none.
fn MeasuredRun::char_glyph(self : MeasuredRun, ch : Char) -> Int32 {
  match self.font {
    Some(font) => font.char_glyph(ch.to_int())
    None => -1
  }
}

///|
fn MeasuredRun::char_advance(
  self : MeasuredRun,
  glyph : Int32,
  ch : Char,
) -> Double {
  let base = match self.font {
    Some(font) if glyph >= 0 => font.glyph_advance(glyph) * self.size
    _ => estimated_char_ratio(ch) * self.size
  }
  base + self.letter_spacing
}

///|
/// Advance of the characters `start..<end` of a run, with the kerning its font
/// applies between neighbours.
fn MeasuredRun::span_advance(
  self : MeasuredRun,
  chars : Array[Char],
  start : Int32,
  end : Int32,
) -> Double {
  let mut width = 0.0
  let mut previous = -1
  for i in start..<end {
    let ch = chars[i]
    let glyph = self.char_glyph(ch)
    if previous >= 0 && glyph >= 0 {
      match self.font {
        Some(font) => width += font.kern_pair(previous, glyph) * self.size
        None => ()
      }
    }
    width += self.char_advance(glyph, ch)
    previous = glyph
  }
  width
}

///|
/// Vertical extent of a character's outline in pixels, y-down from its
/// baseline, or `None` when the font has no glyph for it or it draws nothing.
fn MeasuredRun::char_ink(
  self : MeasuredRun,
  glyph : Int32,
  budget : Ref[Int32],
) -> (Double, Double)? {
  guard glyph >= 0 && self.font is Some(font) else { return None }
  match font.glyph_ink(glyph, budget) {
    Some((top, bottom)) => Some((top * self.size, bottom * self.size))
    None => None
  }
}

///|
/// The visual lines one explicit line breaks into, laid out the way the host
/// draws it. A `max_width` that is not positive never wraps. The outlines are
/// read only for `ink`.
fn break_measured_tokens(
  tokens : Array[TextToken],
  runs : Array[MeasuredRun],
  chars : Array[Array[Char]],
  max_width : Double,
  word_break : Int32,
  out : Array[MeasuredLine],
  ink~ : Bool,
) -> Unit {
  let wraps = max_width > 0.0 && max_width.is_finite()
  let fill = LineFill::start(ink)
  let first_out = out.length()

  // A token that has to be cut is placed character by character, each one on
  // the line it still fits on.
  fn cut(
    fill : LineFill,
    run : MeasuredRun,
    text : Array[Char],
    start : Int32,
    end : Int32,
  ) -> Unit {
    for i in start..<end {
      let ch = text[i]
      let width = run.char_advance(run.char_glyph(ch), ch)
      if wraps && fill.chunks > 0 && fill.cursor + width > max_width {
        fill.finish(runs, out)
      }
      fill.add_word(run, text, i, i + 1, width)
    }
  }

  for index in 0..<tokens.length() {
    let tok = tokens[index]
    let run = runs[tok.run]
    let width = run.span_advance(chars[tok.run], tok.start, tok.end)
    if tok.is_space {
      // A line broken here starts at its next word, so the space before it goes.
      if fill.chunks == 0 && out.length() > first_out {
        continue
      }
      fill.add_space(run, width)
      continue
    }
    if !wraps || fill.cursor + width <= max_width {
      fill.add_word(run, chars[tok.run], tok.start, tok.end, width)
      continue
    }
    // The token does not fit: 0 = breakWord, 1 = normal, 2 = breakAll.
    if word_break == 2 {
      cut(fill, run, chars[tok.run], tok.start, tok.end)
      continue
    }
    if fill.chunks > 0 {
      fill.finish(runs, out)
      if width <= max_width || word_break == 1 {
        fill.add_word(run, chars[tok.run], tok.start, tok.end, width)
      } else {
        cut(fill, run, chars[tok.run], tok.start, tok.end)
      }
    } else if word_break == 1 {
      fill.add_word(run, chars[tok.run], tok.start, tok.end, width)
    } else {
      cut(fill, run, chars[tok.run], tok.start, tok.end)
    }
  }
  if fill.chunks > 0 || out.length() == first_out {
    fill.finish(runs, out)
  }
}

///|
/// Space an auto-sized box loses above its first line and below its last, as
/// upstream Text::computeVerticalTrim takes it. The first line's trim edge is
/// what lines up with the box top.
fn measured_vertical_trim(
  trim_top : Int32,
  trim_bottom : Int32,
  lines : Array[MeasuredLine],
) -> (Double, Double) {
  let mut top_trim = 0.0
  let mut bottom_trim = 0.0
  if lines.is_empty() || (trim_top == 0 && trim_bottom == 0) {
    return (top_trim, bottom_trim)
  }
  let first = lines[0]
  // Top: 1 = cap height, 2 = x height, 3 = highest outline. An edge the file
  // did not define reads as the x height, like upstream. A line of only spaces
  // has no outline to trim to but keeps its style's cap and x height.
  if trim_top != 0 && first.has_chunk {
    if trim_top == 3 {
      if first.ink_top < first.ink_bottom {
        top_trim = first.real_ascent + first.ink_top
      }
    } else {
      top_trim = (first.real_ascent -
      (if trim_top == 1 { first.cap } else { first.ex })).max(0.0)
    }
  }
  if trim_bottom != 0 {
    // The last line that holds anything at all, a space included.
    let mut last = -1
    let mut i = lines.length() - 1
    while i >= 0 {
      if lines[i].has_chunk {
        last = i
        break
      }
      i -= 1
    }
    if last >= 0 {
      let band = lines[last].descent
      // Bottom: 1 = alphabetic, 2 = natural descent, 3 = lowest outline.
      if trim_bottom == 1 {
        bottom_trim = band.max(0.0)
      } else if trim_bottom == 3 {
        if lines[last].ink_top < lines[last].ink_bottom {
          bottom_trim = band - lines[last].ink_bottom
        }
      } else {
        bottom_trim = (band - lines[last].natural_descent).max(0.0)
      }
    }
  }
  (top_trim, bottom_trim)
}

///|
fn measure_text_runs(
  f : Frame,
  text_id : Int32,
  runs : Array[MeasuredRun],
  texts : Array[Array[Char]],
  sizing : Int32,
  authored_w : Double,
) -> (Double, Double) {
  let lines : Array[MeasuredLine] = []
  let tokens : Array[TextToken] = []
  // Only a box with a width of its own wraps: not autoWidth, with wrap on.
  let max_width = if sizing != 0 &&
    authored_w > 0.0 &&
    f.num(text_id, 683, 0.0).to_int() != 1 {
    authored_w
  } else {
    -1.0
  }
  let word_break = f.num(text_id, 446, 0.0).to_int()
  // Only an edge at an outline needs the outlines read.
  let (trim_top, trim_bottom) = f.text_trim(text_id)
  let ink = trim_top == 3 || trim_bottom == 3

  fn flush_line() -> Unit {
    break_measured_tokens(
      tokens,
      runs,
      texts,
      max_width,
      word_break,
      lines,
      ink~,
    )
    tokens.clear()
  }

  // Every paragraph after the first opens with the paragraph spacing.
  let paragraph_spacing = f.num(text_id, 371, 0.0).clamp(min=0.0, max=1.0e6)
  let mut paragraphs = 1
  for run_index, chars in texts {
    let count = chars.length()
    let mut i = 0
    while i < count {
      let ch = chars[i]
      if is_text_line_break(ch) {
        flush_line()
        if ch != '\u{2028}' {
          paragraphs += 1
        }
        if ch == '\r' && i + 1 < count && chars[i + 1] == '\n' {
          i += 2
        } else {
          i += 1
        }
        continue
      }
      if is_text_space(ch) {
        let mut j = i + 1
        while j < count && is_text_space(chars[j]) {
          j += 1
        }
        tokens.push({ run: run_index, start: i, end: j, is_space: true, })
        i = j
        continue
      }
      if is_text_breakable(ch) {
        tokens.push({ run: run_index, start: i, end: i + 1, is_space: false, })
        i += 1
        continue
      }
      let mut j = i + 1
      while j < count &&
            !is_text_line_break(chars[j]) &&
            !is_text_space(chars[j]) &&
            !is_text_breakable(chars[j]) {
        j += 1
      }
      tokens.push({ run: run_index, start: i, end: j, is_space: false, })
      i = j
    }
  }
  flush_line()

  let mut max_line_w = 0.0
  let mut height = paragraph_spacing * (paragraphs - 1).to_double()
  for index, line in lines {
    if line.width > max_line_w {
      max_line_w = line.width
    }
    let ascent = if index == 0 { line.real_ascent } else { line.ascent }
    height += ascent + line.descent
  }
  // A baseline origin puts the origin on the first baseline, so the height the
  // layout sees starts there, as upstream Text::measure reports it.
  if f.num(text_id, 377, 0.0).to_int() == 1 && lines.length() > 0 {
    height -= lines[0].real_ascent
  }
  let (top_trim, bottom_trim) = measured_vertical_trim(
    trim_top, trim_bottom, lines,
  )
  let height = (height - top_trim - bottom_trim).max(0.0)
  if sizing == 0 {
    (max_line_w, height)
  } else {
    (authored_w, height)
  }
}

///|
/// The constant estimate for text without a readable embedded font.
fn estimate_text_legacy(f : Frame, text_id : Int32) -> (Double, Double) {
  let sizing = f.num(text_id, 284, 0.0).to_int()
  let authored_w = f.num(text_id, 285, 0.0).max(0.0)
  let authored_h = f.num(text_id, 286, 0.0).max(0.0)
  if sizing == 2 && authored_w > 0.0 && authored_h > 0.0 {
    return (authored_w, authored_h)
  }
  let para_spacing = f.num(text_id, 371, 0.0).max(0.0)
  let mut max_line_w = 0.0
  let mut cur_line_w = 0.0
  let mut cur_line_h = 0.0
  let mut total_h = 0.0
  let mut has_text = false

  // A Text whose runs reach another artboard is measured by its resolved runs.
  let styled : Array[(String, Double, Double, Double)] = match
    f.styled_runs.get(text_id) {
    Some(runs) =>
      runs
      .filter(run => !run.text.is_empty())
      .map(run => {
        let size = run.style.font_size.max(1.0)
        let line_h = if run.style.line_height >= 0.0 {
          run.style.line_height
        } else {
          size * 1.2
        }
        (run.text, size, line_h, run.style.letter_spacing)
      })
    None => {
      let mut first_style = -1
      for child in f.children[text_id] {
        if is_text_style_kind(f.objects[child].kind) {
          first_style = child
          break
        }
      }
      let own : Array[(String, Double, Double, Double)] = []
      for child in f.children[text_id] {
        if f.objects[child].kind != 135 {
          continue
        }
        let content = f.str(child, 268, "")
        if content.is_empty() {
          continue
        }
        let raw_style = f.uint(child, 272, 0xFFFF_FFFFU)
        let sid = if raw_style <= 2147483647U {
          let cand = raw_style.reinterpret_as_int()
          if f.objects.get(cand) is Some(sobj) && is_text_style_kind(sobj.kind) {
            cand
          } else {
            first_style
          }
        } else {
          first_style
        }
        let font_size = if sid >= 0 {
          f.num(sid, 274, 12.0).max(1.0)
        } else {
          12.0
        }
        let raw_lh = if sid >= 0 { f.num(sid, 370, -1.0) } else { -1.0 }
        let line_h = if raw_lh >= 0.0 { raw_lh } else { font_size * 1.2 }
        let letter_spacing = if sid >= 0 { f.num(sid, 390, 0.0) } else { 0.0 }
        own.push((content, font_size, line_h, letter_spacing))
      }
      own
    }
  }

  for entry in styled {
    let (content, font_size, line_h, letter_spacing) = entry
    has_text = true
    if line_h > cur_line_h {
      cur_line_h = line_h
    }
    let chars = content.to_array()
    let len = chars.length()
    let mut i = 0
    while i < len {
      let ch = chars[i]
      if ch == '\r' || ch == '\n' {
        if cur_line_w > max_line_w {
          max_line_w = cur_line_w
        }
        total_h += cur_line_h + para_spacing
        cur_line_w = 0.0
        cur_line_h = line_h
        if ch == '\r' && i + 1 < len && chars[i + 1] == '\n' {
          i += 2
        } else {
          i += 1
        }
      } else if ch == '\u{2028}' {
        if cur_line_w > max_line_w {
          max_line_w = cur_line_w
        }
        total_h += cur_line_h
        cur_line_w = 0.0
        cur_line_h = line_h
        i += 1
      } else {
        cur_line_w += estimated_char_advance(ch, font_size, letter_spacing)
        i += 1
      }
    }
  }
  if !has_text {
    return (authored_w, authored_h)
  }
  if cur_line_w > max_line_w {
    max_line_w = cur_line_w
  }
  total_h += cur_line_h
  if sizing == 1 && authored_w > 0.0 {
    let wrapped_lines = (max_line_w / authored_w).ceil().max(1.0)
    let est_h = (total_h * wrapped_lines).max(authored_h)
    return (authored_w, est_h)
  }
  (max_line_w.max(authored_w), total_h.max(authored_h))
}
