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
  /// Advance up to the end of the line, the trailing space included. Upstream
  /// ends a line after that space, so this is the width a box takes from it.
  advance : Double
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
    advance: self.cursor.max(0.0),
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
/// A fitFontSize text that resizes its box is measured at the size that fits
/// the space a layout offers, `avail_w` by `avail_h`. An offer without a
/// finite positive width bounds nothing.
fn estimate_text_intrinsic(
  f : Frame,
  text_id : Int32,
  media~ : Media = empty_media(),
  fonts~ : Map[Int32, SfntFont?] = Map([]),
  avail_w~ : Double = -1.0,
  avail_h~ : Double = -1.0,
) -> (Double, Double) {
  let sizing = f.num(text_id, 284, 0.0).to_int()
  let authored_w = f.num(text_id, 285, 0.0).max(0.0)
  let authored_h = f.num(text_id, 286, 0.0).max(0.0)
  if sizing == 2 && authored_w > 0.0 && authored_h > 0.0 {
    return (authored_w, authored_h)
  }
  guard measure_text(f, text_id, media, fonts) is Some(measured) else {
    return estimate_text_legacy(f, text_id)
  }
  let break_width = measured_break_width(f, text_id, sizing, authored_w)
  if f.resizes_fitted_text(text_id) &&
    measured.proportional &&
    avail_w > 0.0 &&
    avail_w.is_finite() {
    // Why: the fit runs against what the layout offers now. The slot of a
    // previous solve is either the authored size or already shrunk, and
    // fitting to it again would shrink the text a second time.
    let box_w = if sizing == 1 && authored_w > 0.0 {
      authored_w
    } else {
      avail_w
    }
    let box_h = if avail_h.is_finite() { Some(avail_h.max(0.0)) } else { None }
    return measured.fitted_extent(
      f, text_id, break_width, box_w, box_h, sizing, authored_w,
    )
  }
  measured.intrinsic_size(f, text_id, sizing, authored_w)
}

///|
/// A Text's runs with the font each draws with, ready to be laid out.
priv struct MeasuredText {
  runs : Array[MeasuredRun]
  texts : Array[Array[Char]]
  /// The tokens of each explicit line, in order.
  line_tokens : Array[Array[TextToken]]
  paragraphs : Int32
  /// False when a font size lies outside the range its run measures it at,
  /// so the laid-out text is not in fixed proportion to the authored one.
  proportional : Bool
}

///|
/// The runs of a Text, or `None` when they reach a text style artboard or
/// none of them draws with a readable embedded font.
fn measure_text(
  f : Frame,
  text_id : Int32,
  media : Media,
  fonts : Map[Int32, SfntFont?],
) -> MeasuredText? {
  if f.styled_runs.contains(text_id) {
    return None
  }
  let runs : Array[MeasuredRun] = []
  let texts : Array[Array[Char]] = []
  let mut measured = false
  let mut proportional = true
  for (run_id, style_id) in f.text_run_styles(text_id) {
    let content = f.str(run_id, 268, "")
    if content.is_empty() {
      continue
    }
    if style_id >= 0 && f.num(style_id, 274, 12.0) > MAX_MEASURED_FONT_SIZE {
      proportional = false
    }
    let run = measure_text_run(f, style_id, media, fonts)
    if run.font is Some(_) {
      measured = true
    }
    runs.push(run)
    texts.push(content.to_array())
  }
  if !measured {
    return None
  }
  let (line_tokens, paragraphs) = measure_text_tokens(texts)
  Some({ runs, texts, line_tokens, paragraphs, proportional, })
}

///|
/// Whether a layout measures this Text at the size that fits its box: it asks
/// for fitFontSize, the file is since 7.4 and the author left
/// fitFontSizeResizesBox on.
fn Frame::resizes_fitted_text(f : Frame, text_id : Int32) -> Bool {
  f.fit_resizes_box &&
  f.num(text_id, 287, 0.0).to_int() == 5 &&
  f.num(text_id, 315, 1.0) != 0.0
}

///|
/// The scale a layout slot fits a fitFontSize text to, or `None` when the
/// host has to find the size itself: the slot does not size the text's box,
/// the file keeps that box from the authored size, the text does not ask for
/// the fit, or no embedded font can be measured.
fn Frame::slot_text_fit(
  f : Frame,
  text_id : Int32,
  slot_w : Double,
  slot_h : Double,
  width_boxed : Bool,
  height_boxed : Bool,
  media : Media,
  fonts : Map[Int32, SfntFont?],
) -> Double? {
  // Why: a box the layout fixes on both axes is fitted by the host, whose
  // font engine shapes the text. A hug axis is measured from the core's own
  // reading of the font, so the size has to come from the same reading or
  // the slot and the text disagree by a size.
  if !f.layout_sizes_box ||
    (width_boxed && height_boxed) ||
    f.num(text_id, 287, 0.0).to_int() != 5 {
    return None
  }
  guard measure_text(f, text_id, media, fonts) is Some(measured) else {
    return None
  }
  if !measured.proportional {
    return None
  }
  let authored_w = f.num(text_id, 285, 0.0).max(0.0)
  let break_width = measured_break_width(
    f,
    text_id,
    f.num(text_id, 284, 0.0).to_int(),
    authored_w,
  )
  Some(
    measured.fit_scale(
      f,
      text_id,
      break_width,
      slot_w.max(0.0),
      Some(slot_h.max(0.0)),
    ),
  )
}

///|
/// The width a line breaks at: only a box with a width of its own wraps, and
/// only with wrap on.
fn measured_break_width(
  f : Frame,
  text_id : Int32,
  sizing : Int32,
  authored_w : Double,
) -> Double {
  if sizing != 0 && authored_w > 0.0 && f.num(text_id, 683, 0.0).to_int() != 1 {
    authored_w
  } else {
    -1.0
  }
}

///|
/// The lines of the text with every run at `scale` times its font size.
fn MeasuredText::lines_at(
  self : MeasuredText,
  f : Frame,
  text_id : Int32,
  break_width : Double,
  scale : Double,
) -> Array[MeasuredLine] {
  let runs : Array[MeasuredRun] = []
  for run in self.runs {
    runs.push(run.scaled(scale))
  }
  let (trim_top, trim_bottom) = f.text_trim(text_id)
  measured_text_lines(
    self.line_tokens,
    runs,
    self.texts,
    break_width,
    f.num(text_id, 446, 0.0).to_int(),
    ink=trim_top == 3 || trim_bottom == 3,
  )
}

///|
/// The advance of the widest line, up to its trailing space, and the height
/// of laid-out lines without the space a trim takes off.
fn MeasuredText::extent(
  self : MeasuredText,
  f : Frame,
  text_id : Int32,
  lines : Array[MeasuredLine],
  paragraph_spacing : Double,
) -> (Double, Double) {
  let mut advance = 0.0
  let mut height = paragraph_spacing * (self.paragraphs - 1).to_double()
  for index, line in lines {
    if line.advance > advance {
      advance = line.advance
    }
    let ascent = if index == 0 { line.real_ascent } else { line.ascent }
    height += ascent + line.descent
  }
  let (trim_top, trim_bottom) = f.text_trim(text_id)
  let (top_trim, bottom_trim) = measured_vertical_trim(
    trim_top, trim_bottom, lines,
  )
  (advance, (height - top_trim - bottom_trim).max(0.0))
}

///|
/// How far the text may reach past the box, in pixels, and still fit.
const FIT_BOX_SLACK : Double = 1.0e-6

///|
/// The scale of the largest integer font size whose laid-out text fits
/// `box_w` and the height `box_h`, when it has one, as upstream
/// Text::fitFontScale searches for it: the authored size first, then halving
/// the range down to 1. Text grows with its font, so a size that does not fit
/// rules out every size above it.
fn MeasuredText::fit_scale(
  self : MeasuredText,
  f : Frame,
  text_id : Int32,
  break_width : Double,
  box_w : Double,
  box_h : Double?,
) -> Double {
  let mut max_size = 0.0
  for index, chars in self.texts {
    if !chars.is_empty() && self.runs[index].size > max_size {
      max_size = self.runs[index].size
    }
  }
  if max_size <= 1.0 {
    return 1.0
  }
  let spacing = f.num(text_id, 371, 0.0).clamp(min=0.0, max=1.0e6)

  fn fits(top : Int32) -> Bool {
    let scale = top.to_double() / max_size
    let lines = self.lines_at(f, text_id, break_width, scale)
    let (advance, height) = self.extent(f, text_id, lines, spacing * scale)
    // Why: a hug slot is this same advance and height once the layout has
    // added and removed its padding. Without a slack the round-off of that
    // trip would drop the text one size below the one the slot was made for.
    advance <= box_w + FIT_BOX_SLACK &&
    (box_h is None || height <= box_h.unwrap() + FIT_BOX_SLACK)
  }

  // Above 2^24 a float skips integers, so the search never goes past it.
  let top = max_size.floor().min(16_777_216.0).to_int()
  if fits(top) {
    return top.to_double() / max_size
  }
  let mut lo = 1
  let mut hi = top - 1
  let mut best = 1
  while lo <= hi {
    let mid = lo + (hi - lo) / 2
    if fits(mid) {
      best = mid
      lo = mid + 1
    } else {
      hi = mid - 1
    }
  }
  best.to_double() / max_size
}

///|
/// The size of the text at the scale that fits the box. It comes from the
/// same layout the fit judged, so a slot that hugs it holds the text exactly.
fn MeasuredText::fitted_extent(
  self : MeasuredText,
  f : Frame,
  text_id : Int32,
  break_width : Double,
  box_w : Double,
  box_h : Double?,
  sizing : Int32,
  authored_w : Double,
) -> (Double, Double) {
  let scale = self.fit_scale(f, text_id, break_width, box_w, box_h)
  let lines = self.lines_at(f, text_id, break_width, scale)
  let spacing = f.num(text_id, 371, 0.0).clamp(min=0.0, max=1.0e6) * scale
  let (advance, height) = self.extent(f, text_id, lines, spacing)
  let height = text_height_from_origin(f, text_id, lines, height)
  if sizing == 0 {
    (advance, height)
  } else {
    (authored_w, height)
  }
}

///|
/// The height a layout sees: from the top of the first line, or from its
/// baseline when the origin is the baseline, as upstream Text::measure
/// reports it.
fn text_height_from_origin(
  f : Frame,
  text_id : Int32,
  lines : Array[MeasuredLine],
  height : Double,
) -> Double {
  if f.num(text_id, 377, 0.0).to_int() == 1 && lines.length() > 0 {
    (height - lines[0].real_ascent).max(0.0)
  } else {
    height
  }
}

///|
/// The size of the text as authored: the widest line up to its last
/// character that is not a space, and its height. A box with a width of its
/// own keeps that width.
fn MeasuredText::intrinsic_size(
  self : MeasuredText,
  f : Frame,
  text_id : Int32,
  sizing : Int32,
  authored_w : Double,
) -> (Double, Double) {
  let lines = self.lines_at(
    f,
    text_id,
    measured_break_width(f, text_id, sizing, authored_w),
    1.0,
  )
  let paragraph_spacing = f.num(text_id, 371, 0.0).clamp(min=0.0, max=1.0e6)
  let mut max_line_w = 0.0
  let mut height = paragraph_spacing * (self.paragraphs - 1).to_double()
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
  let (trim_top, trim_bottom) = f.text_trim(text_id)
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
/// The largest font size a run is measured at. Above it the laid-out text
/// is no longer in proportion to the authored one, so no scale taken from
/// the measurement describes the text a host draws.
const MAX_MEASURED_FONT_SIZE : Double = 1.0e6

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
    max=MAX_MEASURED_FONT_SIZE,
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
/// The run at `scale` times its font size. A custom line height and letter
/// spacing are absolute values that scale with the font, as upstream
/// makeStyled scales them, so the layout stays a uniform scale of the
/// authored one.
fn MeasuredRun::scaled(self : MeasuredRun, scale : Double) -> MeasuredRun {
  {
    ..self,
    size: self.size * scale,
    cap: self.cap * scale,
    ex: self.ex * scale,
    natural_ascent: self.natural_ascent * scale,
    natural_descent: self.natural_descent * scale,
    ascent: self.ascent * scale,
    descent: self.descent * scale,
    letter_spacing: self.letter_spacing * scale,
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
/// The visual lines of each explicit line in `line_tokens`, laid out the way
/// the host draws it. `break_width` is the width a line may wrap at; a width
/// that is not positive never wraps. The outlines are read only for an ink
/// trim.
fn measured_text_lines(
  line_tokens : Array[Array[TextToken]],
  runs : Array[MeasuredRun],
  texts : Array[Array[Char]],
  break_width : Double,
  word_break : Int32,
  ink~ : Bool,
) -> Array[MeasuredLine] {
  let lines : Array[MeasuredLine] = []
  for tokens in line_tokens {
    break_measured_tokens(
      tokens,
      runs,
      texts,
      break_width,
      word_break,
      lines,
      ink~,
    )
  }
  lines
}

///|
/// The tokens of each explicit line of `texts`, and how many paragraphs the
/// lines form.
fn measure_text_tokens(
  texts : Array[Array[Char]],
) -> (Array[Array[TextToken]], Int32) {
  let line_tokens : Array[Array[TextToken]] = []
  let mut tokens : Array[TextToken] = []
  let mut paragraphs = 1

  fn flush_line(
    line_tokens : Array[Array[TextToken]],
    tokens : Array[TextToken],
  ) -> Array[TextToken] {
    line_tokens.push(tokens)
    []
  }

  for run_index, chars in texts {
    let count = chars.length()
    let mut i = 0
    while i < count {
      let ch = chars[i]
      if is_text_line_break(ch) {
        tokens = flush_line(line_tokens, tokens)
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
  line_tokens.push(tokens)
  (line_tokens, paragraphs)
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
