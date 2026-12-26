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
#derive(Default)
priv struct MeasuredLine {
  /// Advance up to the last character that is not a space.
  mut width : Double
  /// Advance up to the end of the line, the trailing space included. Upstream
  /// ends a line after that space, so this is the width a box takes from it.
  mut advance : Double
  /// The ascent the first line of the text uses, which ignores a custom line height.
  mut real_ascent : Double
  mut ascent : Double
  mut descent : Double
  /// The largest cap, x height and natural descent of the styles on the line.
  mut cap : Double
  mut ex : Double
  mut natural_descent : Double
  /// The highest and lowest outline on the line, y-down from its baseline.
  mut ink_top : Double
  mut ink_bottom : Double
  /// False for a line that holds nothing, not even a space.
  mut has_chunk : Bool
}

///|
fn MeasuredLine::empty() -> MeasuredLine {
  {
    ..(Default::default() : MeasuredLine),
    ink_top: 1.0e300,
    ink_bottom: -1.0e300,
  }
}

///|
/// Spaces also contribute to the line height, cap height and x height.
fn MeasuredLine::add_run(
  self : MeasuredLine,
  run : MeasuredRun,
  width : Double,
) -> Unit {
  self.has_chunk = true
  self.advance += width
  self.real_ascent = self.real_ascent.max(run.natural_ascent)
  self.ascent = self.ascent.max(run.ascent)
  self.descent = self.descent.max(run.descent)
  self.cap = self.cap.max(run.cap)
  self.ex = self.ex.max(run.ex)
  self.natural_descent = self.natural_descent.max(run.natural_descent)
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
  media~ : Media = Default::default(),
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
    return estimate_text_legacy(f, text_id, sizing, authored_w, authored_h)
  }
  let break_width = measured_break_width(f, text_id, sizing, authored_w)
  let fitted = f.resizes_fitted_text(text_id) &&
    measured.proportional &&
    avail_w > 0.0 &&
    avail_w.is_finite()
  let scale = if fitted {
    // Why: the fit runs against what the layout offers now. The slot of a
    // previous solve is either the authored size or already shrunk, and
    // fitting to it again would shrink the text a second time.
    let box_w = if sizing == 1 && authored_w > 0.0 {
      authored_w
    } else {
      avail_w
    }
    let box_h = if avail_h.is_finite() { Some(avail_h.max(0.0)) } else { None }
    measured.fit_scale(f, text_id, break_width, box_w, box_h)
  } else {
    1.0
  }
  let lines = measured.lines_at(f, text_id, break_width, scale)
  let spacing = f.num(text_id, 371, 0.0).clamp(min=0.0, max=1.0e6) * scale
  let (width, height) = measured.extent(
    f,
    text_id,
    lines,
    spacing,
    intrinsic=!fitted,
  )
  let height = if fitted &&
    f.num(text_id, 377, 0.0).to_int() == 1 &&
    lines.get(0) is Some(first) {
    (height - first.real_ascent).max(0.0)
  } else {
    height
  }
  (if sizing == 0 { width } else { authored_w }, height)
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
  guard measured else { return None }
  let (line_tokens, paragraphs) = measure_text_tokens(texts)
  Some({ runs, texts, line_tokens, paragraphs, proportional, })
}

///|
/// Why: since 7.4 a fitted text can use its fitted size during layout.
fn Frame::resizes_fitted_text(f : Frame, text_id : Int32) -> Bool {
  f.file_minor >= 4 &&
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
  // the slot and the text disagree by a size. Files before 7.3 keep the box
  // the content gives the text, so no slot sizes it.
  if f.file_minor < 3 ||
    (width_boxed && height_boxed) ||
    f.num(text_id, 287, 0.0).to_int() != 5 {
    return None
  }
  guard measure_text(f, text_id, media, fonts) is Some(measured) else {
    return None
  }
  guard measured.proportional else { return None }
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
  let runs = self.runs.map(run => run.scaled(scale))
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
/// Intrinsic sizing excludes hanging spaces and shifts the origin before
/// trimming. A fitted box includes spaces, trims first and only shifts the
/// final result. The fit search tests the unshifted box.
fn MeasuredText::extent(
  self : MeasuredText,
  f : Frame,
  text_id : Int32,
  lines : Array[MeasuredLine],
  paragraph_spacing : Double,
  intrinsic~ : Bool = false,
) -> (Double, Double) {
  let mut advance = 0.0
  let mut height = paragraph_spacing * (self.paragraphs - 1).to_double()
  for index, line in lines {
    let width = if intrinsic { line.width } else { line.advance }
    if width > advance {
      advance = width
    }
    let ascent = if index == 0 { line.real_ascent } else { line.ascent }
    height += ascent + line.descent
  }
  if intrinsic &&
    f.num(text_id, 377, 0.0).to_int() == 1 &&
    lines.get(0) is Some(first) {
    height -= first.real_ascent
  }
  (advance, measured_trimmed_height(f, text_id, lines, height))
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
  let size = style_num(f, style_id, 274, 12.0).clamp(
    min=0.5,
    max=MAX_MEASURED_FONT_SIZE,
  )
  let raw_line_height = style_num(f, style_id, 370, -1.0)
  let line_height = if raw_line_height >= 0.0 {
    raw_line_height.clamp(min=0.0, max=1.0e6)
  } else {
    -1.0
  }
  let raw_font = if style_id >= 0 {
    f.uint(style_id, 279, 0xFFFF_FFFFU)
  } else {
    0xFFFF_FFFFU
  }
  let font = lookup_sfnt_font(media, fonts, uint_field_int(raw_font, -1))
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
    letter_spacing: style_num(f, style_id, 390, 0.0).clamp(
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
    guard f.objects[child].kind == 135 else { continue }
    let requested = uint_field_int(f.uint(child, 272, 0xFFFF_FFFFU), -1)
    let style = match f.objects.get(requested) {
      Some(sobj) if is_text_style_kind(sobj.kind) => requested
      _ => first_style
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
  let first_out = out.length()
  let budget = Ref(SFNT_MAX_OUTLINE_PARTS)
  let mut line = MeasuredLine::empty()
  let mut trailing = 0.0
  let mut has_word = false

  fn finish() -> Unit {
    if has_word {
      line.width = (line.advance - trailing).max(0.0)
    } else {
      // Even a line of only spaces takes its ascent and descent from run 0.
      line.real_ascent = runs[0].natural_ascent
      line.ascent = runs[0].ascent
      line.descent = runs[0].descent
    }
    line.advance = line.advance.max(0.0)
    out.push(line)
    line = MeasuredLine::empty()
    trailing = 0.0
    has_word = false
    budget.val = SFNT_MAX_OUTLINE_PARTS
  }

  fn word(
    run : MeasuredRun,
    text : Array[Char],
    start : Int32,
    end : Int32,
    width : Double,
  ) -> Unit {
    line.add_run(run, width)
    trailing = 0.0
    has_word = true
    if ink {
      for i in start..<end {
        if run.char_ink(run.char_glyph(text[i]), budget) is Some((top, bottom)) {
          line.ink_top = line.ink_top.min(top)
          line.ink_bottom = line.ink_bottom.max(bottom)
        }
      }
    }
  }

  for tok in tokens {
    let run = runs[tok.run]
    let text = chars[tok.run]
    let width = run.span_advance(text, tok.start, tok.end)
    if tok.is_space {
      // A wrapped line starts at its first word, not the preceding space.
      if line.has_chunk || out.length() == first_out {
        line.add_run(run, width)
        trailing += width
      }
      continue
    }
    if !wraps || line.advance + width <= max_width {
      word(run, text, tok.start, tok.end, width)
      continue
    }
    // BreakAll fills the current line. Other modes first try the next line.
    if word_break != 2 {
      if line.has_chunk {
        finish()
      }
      if word_break == 1 || width <= max_width {
        word(run, text, tok.start, tok.end, width)
        continue
      }
    }
    for i in tok.start..<tok.end {
      let ch = text[i]
      let advance = run.char_advance(run.char_glyph(ch), ch)
      if line.has_chunk && line.advance + advance > max_width {
        finish()
      }
      word(run, text, i, i + 1, advance)
    }
  }
  if line.has_chunk || out.length() == first_out {
    finish()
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
    let mut last = lines.length() - 1
    while last >= 0 && !lines[last].has_chunk {
      last -= 1
    }
    if last >= 0 {
      let line = lines[last]
      let band = line.descent
      // Bottom: 1 = alphabetic, 2 = natural descent, 3 = lowest outline.
      if trim_bottom == 1 {
        bottom_trim = band.max(0.0)
      } else if trim_bottom == 3 {
        if line.ink_top < line.ink_bottom {
          bottom_trim = band - line.ink_bottom
        }
      } else {
        bottom_trim = (band - line.natural_descent).max(0.0)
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

  for run_index, chars in texts {
    let count = chars.length()
    let mut i = 0
    while i < count {
      let ch = chars[i]
      if is_text_line_break(ch) {
        line_tokens.push(tokens)
        tokens = []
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
fn estimate_text_legacy(
  f : Frame,
  text_id : Int32,
  sizing : Int32,
  authored_w : Double,
  authored_h : Double,
) -> (Double, Double) {
  let para_spacing = f.num(text_id, 371, 0.0).max(0.0)
  let mut max_line_w = 0.0
  let mut cur_line_w = 0.0
  let mut cur_line_h = 0.0
  let mut total_h = 0.0
  let mut has_text = false

  fn add_run(
    content : String,
    size : Double,
    height : Double,
    letter_spacing : Double,
  ) -> Unit {
    guard !content.is_empty() else { return }
    let font_size = size.max(1.0)
    let line_h = if height >= 0.0 { height } else { font_size * 1.2 }
    has_text = true
    if line_h > cur_line_h {
      cur_line_h = line_h
    }
    let chars = content.to_array()
    let len = chars.length()
    let mut i = 0
    while i < len {
      let ch = chars[i]
      if is_text_line_break(ch) {
        if cur_line_w > max_line_w {
          max_line_w = cur_line_w
        }
        total_h += if ch == '\u{2028}' {
          cur_line_h
        } else {
          cur_line_h + para_spacing
        }
        cur_line_w = 0.0
        cur_line_h = line_h
        i += if ch == '\r' && i + 1 < len && chars[i + 1] == '\n' {
          2
        } else {
          1
        }
      } else {
        cur_line_w += estimated_char_advance(ch, font_size, letter_spacing)
        i += 1
      }
    }
  }
  // Global runs already carry the values of their style instance.
  match f.styled_runs.get(text_id) {
    Some(runs) =>
      for run in runs {
        let style = run.style
        add_run(
          run.text,
          style.font_size,
          style.line_height,
          style.letter_spacing,
        )
      }
    None =>
      for (id, sid) in f.text_run_styles(text_id) {
        add_run(
          f.str(id, 268, ""),
          style_num(f, sid, 274, 12.0),
          style_num(f, sid, 370, -1.0),
          style_num(f, sid, 390, 0.0),
        )
      }
  }
  guard has_text else { return (authored_w, authored_h) }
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

///|
fn style_num(
  f : Frame,
  style_id : Int32,
  attr : Int32,
  fallback : Double,
) -> Double {
  if style_id >= 0 {
    f.num(style_id, attr, fallback)
  } else {
    fallback
  }
}

///|
fn measured_trimmed_height(
  f : Frame,
  text_id : Int32,
  lines : Array[MeasuredLine],
  height : Double,
) -> Double {
  let (trim_top, trim_bottom) = f.text_trim(text_id)
  let (top_trim, bottom_trim) = measured_vertical_trim(
    trim_top, trim_bottom, lines,
  )
  (height - top_trim - bottom_trim).max(0.0)
}
