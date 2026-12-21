///|
/// Hard cap on code points retained in a single TextInput buffer to prevent
/// unbounded allocation from untrusted host or file strings.
const MAX_TEXT_INPUT_CODEPOINTS : Int32 = 65536

///|
/// Hard cap on per-TextInput undo/redo journal snapshots.
const MAX_TEXT_INPUT_UNDO : Int32 = 128

///|
/// Hard cap on cumulative UTF-16 code units stored across one TextInput's undo
/// snapshots so large edits cannot grow memory without bound.
const MAX_TEXT_INPUT_UNDO_CHARS : Int32 = 262144

///|
/// Caret blink half-period in seconds, matching `kCursorBlinkSeconds` in
/// `src/text/text_input.cpp`.
const CURSOR_BLINK_SECONDS : Double = 0.5

///|
/// Replacement glyph rendered for obscured (password) fields, matching
/// `obscuringBullet = 8226` in `src/text/raw_text_input.cpp`.
const OBSCURING_BULLET : Char = '\u{2022}'

///|
priv struct TextInputSnapshot {
  text : String
  cursor_start : Int32
  cursor_end : Int32
}

///|
/// Per-player, per-nested-instance editing state for one `TextInput` (569).
/// Stores text as Unicode scalar values (`Array[Char]`) so cursor movement and
/// editing always fall on code-point boundaries and never split surrogate pairs.
priv struct TextInputState {
  mut source_text : String
  codepoints : Array[Char]
  mut cursor_start : Int32
  mut cursor_end : Int32
  mut focused : Bool
  mut caret_placed : Bool
  mut blink_seconds : Double
  mut blink_visible : Bool
  mut ideal_x : Double
  mut dragging : Bool
  mut last_multiline : Bool
  mut wrap_width : Double
  undo_stack : Array[TextInputSnapshot]
  mut undo_index : Int32
}

///|
priv struct TextInputLine {
  start : Int32
  end : Int32
  y : Double
  height : Double
  width : Double
  x_offset : Double
}

///|
priv struct TextInputStyleMetrics {
  font_size : Double
  line_height : Double
  letter_spacing : Double
}

///|
/// Collapse any contiguous run of CR/LF characters into a single ASCII space,
/// matching `TextInput::strippedLineBreaks`.
fn stripped_line_breaks(s : String) -> String {
  let out = StringBuilder()
  let mut in_break = false
  for ch in s {
    if ch == '\n' || ch == '\r' {
      if !in_break {
        out.write_char(' ')
        in_break = true
      }
    } else {
      out.write_char(ch)
      in_break = false
    }
  }
  out.to_string()
}

///|
fn string_to_bounded_chars(s : String, limit : Int32) -> Array[Char] {
  let out : Array[Char] = []
  if limit <= 0 {
    return out
  }
  let mut count = 0
  for ch in s {
    if count >= limit {
      break
    }
    out.push(ch)
    count += 1
  }
  out
}

///|
/// Convert `s` into at most `limit` Unicode scalar values in one pass,
/// collapsing CR/LF runs into a single space when `multiline` is false.
/// Stops scanning as soon as `limit` is reached so huge pastes cannot cause
/// unbounded intermediate allocations.
fn prepare_bounded_chars(
  s : String,
  multiline : Bool,
  limit : Int32,
) -> Array[Char] {
  if multiline {
    return string_to_bounded_chars(s, limit)
  }
  let out : Array[Char] = []
  if limit <= 0 {
    return out
  }
  let mut count = 0
  let mut in_break = false
  for ch in s {
    if ch == '\n' || ch == '\r' {
      if !in_break {
        if count >= limit {
          break
        }
        out.push(' ')
        count += 1
        in_break = true
      }
    } else {
      if count >= limit {
        break
      }
      out.push(ch)
      count += 1
      in_break = false
    }
  }
  out
}

///|
fn TextInputState::new(
  source_text : String,
  multiline : Bool,
) -> TextInputState {
  let codepoints = prepare_bounded_chars(
    source_text,
    multiline,
    MAX_TEXT_INPUT_CODEPOINTS,
  )
  let base_text = String::from_array(codepoints)
  {
    source_text,
    codepoints,
    cursor_start: 0,
    cursor_end: 0,
    focused: false,
    caret_placed: false,
    blink_seconds: 0.0,
    blink_visible: true,
    ideal_x: -1.0,
    dragging: false,
    last_multiline: multiline,
    wrap_width: 0.0,
    undo_stack: [{ text: base_text, cursor_start: 0, cursor_end: 0, }],
    undo_index: 0,
  }
}

///|
fn build_text_input_states(f : Frame) -> Map[Int32, TextInputState] {
  let states : Map[Int32, TextInputState] = Map([])
  for id in 1..<f.objects.length() {
    if f.objects[id].kind == 569 {
      let src = f.str(id, 817, "")
      let multi = f.num(id, 979, 1.0) != 0.0
      states[id] = TextInputState::new(src, multi)
    }
  }
  states
}

///|
fn TextInputState::len(self : TextInputState) -> Int32 {
  self.codepoints.length()
}

///|
fn TextInputState::first(self : TextInputState) -> Int32 {
  self.cursor_start.min(self.cursor_end).clamp(min=0, max=self.len())
}

///|
fn TextInputState::last(self : TextInputState) -> Int32 {
  self.cursor_start.max(self.cursor_end).clamp(min=0, max=self.len())
}

///|
fn TextInputState::has_selection(self : TextInputState) -> Bool {
  self.first() != self.last()
}

///|
fn TextInputState::restart_blink(self : TextInputState) -> Unit {
  self.blink_seconds = 0.0
  self.blink_visible = true
}

///|
fn TextInputState::is_cursor_visible(self : TextInputState) -> Bool {
  self.focused && !self.has_selection() && self.blink_visible
}

///|
fn TextInputState::select_all(self : TextInputState) -> Unit {
  self.ideal_x = -1.0
  self.cursor_start = 0
  self.cursor_end = self.len()
  self.restart_blink()
}

///|
fn TextInputState::move_cursor_to_end(self : TextInputState) -> Unit {
  self.ideal_x = -1.0
  let end = self.len()
  self.cursor_start = end
  self.cursor_end = end
  self.restart_blink()
}

///|
fn TextInputState::clear_selection(self : TextInputState) -> Unit {
  self.ideal_x = -1.0
  let pos = self.cursor_end.clamp(min=0, max=self.len())
  self.cursor_start = pos
  self.cursor_end = pos
}

///|
fn TextInputState::set_chars_from_string(
  self : TextInputState,
  s : String,
) -> Unit {
  self.codepoints.clear()
  let mut count = 0
  for ch in s {
    if count >= MAX_TEXT_INPUT_CODEPOINTS {
      break
    }
    self.codepoints.push(ch)
    count += 1
  }
}

///|
fn TextInputState::reset_undo(self : TextInputState) -> Unit {
  self.undo_stack.clear()
  self.undo_stack.push({
    text: String::from_array(self.codepoints),
    cursor_start: self.cursor_start,
    cursor_end: self.cursor_end,
  })
  self.undo_index = 0
}

///|
fn TextInputState::push_undo(self : TextInputState) -> Unit {
  while self.undo_stack.length() > self.undo_index + 1 {
    ignore(self.undo_stack.pop())
  }
  let snap : TextInputSnapshot = {
    text: String::from_array(self.codepoints),
    cursor_start: self.cursor_start,
    cursor_end: self.cursor_end,
  }
  self.undo_stack.push(snap)
  let mut total_chars = 0
  for entry in self.undo_stack {
    total_chars += entry.text.length()
  }
  while self.undo_stack.length() > 1 &&
        (
          self.undo_stack.length() > MAX_TEXT_INPUT_UNDO ||
          total_chars > MAX_TEXT_INPUT_UNDO_CHARS
        ) {
    let removed = self.undo_stack.remove(0)
    total_chars -= removed.text.length()
  }
  self.undo_index = self.undo_stack.length() - 1
}

///|
fn TextInputState::sync_from_frame(
  self : TextInputState,
  f : Frame,
  id : Int32,
) -> Unit {
  let raw_src = f.str(id, 817, "")
  let multi = f.num(id, 979, 1.0) != 0.0
  if raw_src != self.source_text {
    self.source_text = raw_src
    self.last_multiline = multi
    let next_chars = prepare_bounded_chars(
      raw_src,
      multi,
      MAX_TEXT_INPUT_CODEPOINTS,
    )
    self.codepoints.clear()
    for ch in next_chars {
      self.codepoints.push(ch)
    }
    self.cursor_start = 0
    self.cursor_end = 0
    self.caret_placed = false
    self.ideal_x = -1.0
    self.reset_undo()
    self.restart_blink()
  } else if multi != self.last_multiline {
    self.last_multiline = multi
    let next_chars = prepare_bounded_chars(
      raw_src,
      multi,
      MAX_TEXT_INPUT_CODEPOINTS,
    )
    self.codepoints.clear()
    for ch in next_chars {
      self.codepoints.push(ch)
    }
    let limit = self.len()
    self.cursor_start = self.cursor_start.clamp(min=0, max=limit)
    self.cursor_end = self.cursor_end.clamp(min=0, max=limit)
    self.ideal_x = -1.0
    self.restart_blink()
  }
}

///|
fn TextInputState::commit_to_frame(
  self : TextInputState,
  f : Frame,
  id : Int32,
) -> Unit {
  let multi = f.num(id, 979, 1.0) != 0.0
  let mut next = String::from_array(self.codepoints)
  if !multi {
    let stripped = stripped_line_breaks(next)
    if stripped != next {
      self.set_chars_from_string(stripped)
      let limit = self.len()
      self.cursor_start = self.cursor_start.clamp(min=0, max=limit)
      self.cursor_end = self.cursor_end.clamp(min=0, max=limit)
      next = stripped
    }
  }
  self.source_text = next
  self.last_multiline = multi
  f.pose[(id, 817)] = @rive.Text(next)
  self.restart_blink()
}

///|
fn TextInputState::on_focus(
  self : TextInputState,
  f : Frame,
  id : Int32,
  by_traversal : Bool,
) -> Unit {
  self.sync_from_frame(f, id)
  self.focused = true
  let select_all_on_focus = f.num(id, 1099, 0.0) != 0.0
  if select_all_on_focus || by_traversal {
    self.select_all()
  } else if !self.caret_placed {
    self.move_cursor_to_end()
  }
  self.caret_placed = true
  self.restart_blink()
}

///|
fn TextInputState::on_blur(self : TextInputState) -> Unit {
  self.focused = false
  self.dragging = false
  self.clear_selection()
  self.restart_blink()
}

///|
fn TextInputState::advance_blink(self : TextInputState, dt : Double) -> Unit {
  if !self.focused {
    self.restart_blink()
    return
  }
  if !dt.is_finite() || dt <= 0.0 {
    return
  }
  self.blink_seconds += dt
  if self.blink_seconds >= CURSOR_BLINK_SECONDS {
    let phases = (self.blink_seconds / CURSOR_BLINK_SECONDS).floor()
    self.blink_seconds = self.blink_seconds - phases * CURSOR_BLINK_SECONDS
    if phases.to_int() % 2 != 0 {
      self.blink_visible = !self.blink_visible
    }
  }
}

///|
fn sync_text_inputs(f : Frame, states : Map[Int32, TextInputState]) -> Unit {
  for id, st in states {
    if id >= 0 && id < f.objects.length() && f.objects[id].kind == 569 {
      st.sync_from_frame(f, id)
    }
  }
}

///|
fn advance_text_inputs_blink(
  states : Map[Int32, TextInputState],
  dt : Double,
) -> Unit {
  for _, st in states {
    st.advance_blink(dt)
  }
}

///|
/// Preserve edited TextInput strings across `Player::seek` after `pose.clear()`
/// so two-way ViewModel bindings do not overwrite user text with authored defaults.
fn restore_text_inputs_pose(
  f : Frame,
  states : Map[Int32, TextInputState],
) -> Unit {
  for id, st in states {
    if id >= 0 && id < f.objects.length() && f.objects[id].kind == 569 {
      let authored = text(f.objects[id], 817)
      if st.source_text != authored {
        f.pose[(id, 817)] = @rive.Text(st.source_text)
      }
    }
  }
}

///|
fn text_input_style_metrics(f : Frame, id : Int32) -> TextInputStyleMetrics {
  let mut style_id = -1
  for child in f.children[id] {
    if is_text_style_kind(f.objects[child].kind) {
      style_id = child
      break
    }
  }
  let font_size = if style_id >= 0 {
    f.num(style_id, 274, 12.0).max(1.0)
  } else {
    12.0
  }
  let raw_lh = if style_id >= 0 { f.num(style_id, 370, -1.0) } else { -1.0 }
  let line_height = if raw_lh >= 0.0 { raw_lh } else { font_size * 1.2 }
  let letter_spacing = if style_id >= 0 {
    f.num(style_id, 390, 0.0)
  } else {
    0.0
  }
  { font_size, line_height, letter_spacing, }
}

///|
fn text_input_char_advance(
  ch : Char,
  metrics : TextInputStyleMetrics,
) -> Double {
  let cp = ch.to_int()
  let ratio = if cp == 0x20 {
    0.32
  } else if cp == 0x2022 {
    0.58
  } else if (cp >= 0x2E80 && cp <= 0x9FFF) ||
    (cp >= 0xAC00 && cp <= 0xD7AF) ||
    (cp >= 0xFF00 && cp <= 0xFFEF) ||
    cp > 0xFFFF {
    1.0
  } else {
    0.58
  }
  metrics.font_size * ratio + metrics.letter_spacing
}

///|
fn text_input_is_line_break(ch : Char) -> Bool {
  ch == '\n' || ch == '\r' || ch == '\u{2028}' || ch == '\u{2029}'
}

///|
/// Layout `chars` into ordered visual lines for cursor navigation, selection
/// rectangles, and pointer hit positioning. When `obscured` is true, every
/// non-break character is measured as `OBSCURING_BULLET` so plaintext character
/// widths never leak.
fn layout_text_input_lines(
  chars : Array[Char],
  metrics : TextInputStyleMetrics,
  multiline : Bool,
  obscured : Bool,
  wrap_width : Double,
  align : Int32,
  vertical_align : Int32,
  align_width : Double,
  align_height : Double,
) -> Array[TextInputLine] {
  let lines : Array[TextInputLine] = []
  let n = chars.length()
  let lh = metrics.line_height
  let can_wrap = multiline && wrap_width > 0.0
  let mut line_start = 0
  let mut line_w = 0.0
  let mut last_space_idx = -1
  let mut width_at_space = 0.0
  let mut i = 0
  while i < n {
    let ch = chars[i]
    if multiline && text_input_is_line_break(ch) {
      let next = if ch == '\r' && i + 1 < n && chars[i + 1] == '\n' {
        i + 2
      } else {
        i + 1
      }
      lines.push({
        start: line_start,
        end: i,
        y: lines.length().to_double() * lh,
        height: lh,
        width: line_w,
        x_offset: 0.0,
      })
      line_start = next
      line_w = 0.0
      last_space_idx = -1
      width_at_space = 0.0
      i = next
      continue
    }
    let measured = if obscured { OBSCURING_BULLET } else { ch }
    let adv = text_input_char_advance(measured, metrics)
    if can_wrap && line_w > 0.0 && line_w + adv > wrap_width {
      if last_space_idx > line_start {
        lines.push({
          start: line_start,
          end: last_space_idx,
          y: lines.length().to_double() * lh,
          height: lh,
          width: width_at_space,
          x_offset: 0.0,
        })
        line_start = last_space_idx + 1
        i = line_start
        line_w = 0.0
        last_space_idx = -1
        width_at_space = 0.0
        continue
      } else {
        lines.push({
          start: line_start,
          end: i,
          y: lines.length().to_double() * lh,
          height: lh,
          width: line_w,
          x_offset: 0.0,
        })
        line_start = i
        line_w = 0.0
        last_space_idx = -1
        width_at_space = 0.0
        continue
      }
    }
    if !obscured && ch == ' ' {
      last_space_idx = i
      width_at_space = line_w
    }
    line_w += adv
    i += 1
  }
  lines.push({
    start: line_start,
    end: n,
    y: lines.length().to_double() * lh,
    height: lh,
    width: line_w,
    x_offset: 0.0,
  })
  let total_h = lines.length().to_double() * lh
  let y_shift = if align_height > total_h {
    match vertical_align {
      1 => (align_height - total_h) * 0.5
      2 => align_height - total_h
      _ => 0.0
    }
  } else {
    0.0
  }
  for idx in 0..<lines.length() {
    let ln = lines[idx]
    let x_off = if align_width > ln.width {
      match align {
        1 => align_width - ln.width
        2 => (align_width - ln.width) * 0.5
        _ => 0.0
      }
    } else {
      0.0
    }
    lines[idx] = { ..ln, y: ln.y + y_shift, x_offset: x_off, }
  }
  lines
}

///|
fn measure_line_prefix(
  chars : Array[Char],
  start : Int32,
  pos : Int32,
  metrics : TextInputStyleMetrics,
  obscured : Bool,
) -> Double {
  let limit = pos.clamp(min=start, max=chars.length())
  let mut w = 0.0
  for i in start..<limit {
    let ch = if obscured { OBSCURING_BULLET } else { chars[i] }
    w += text_input_char_advance(ch, metrics)
  }
  w
}

///|
fn find_line_for_index(lines : Array[TextInputLine], index : Int32) -> Int32 {
  let count = lines.length()
  if count == 0 {
    return 0
  }
  for i in 0..<count {
    let ln = lines[i]
    if index <= ln.end {
      return i
    }
    if i + 1 < count && index < lines[i + 1].start {
      return i
    }
  }
  count - 1
}

///|
fn index_at_line_x(
  chars : Array[Char],
  ln : TextInputLine,
  target_x : Double,
  metrics : TextInputStyleMetrics,
  obscured : Bool,
) -> Int32 {
  let mut x = ln.x_offset
  if target_x <= x {
    return ln.start
  }
  for i in ln.start..<ln.end {
    let ch = if obscured { OBSCURING_BULLET } else { chars[i] }
    let adv = text_input_char_advance(ch, metrics)
    if target_x < x + adv * 0.5 {
      return i
    }
    x += adv
  }
  ln.end
}

///|
/// Character classes mirroring `RawTextInput::Delineator` for word and sub-word
/// cursor movement.
fn classify_word_char(ch : Char) -> Int32 {
  let cp = ch.to_int()
  if cp == 0x20 ||
    cp == 0x09 ||
    cp == 0x0A ||
    cp == 0x0D ||
    cp == 0x0B ||
    cp == 0x0C ||
    cp == 0x2028 ||
    cp == 0x2029 {
    return 1 // whitespace
  }
  if cp == 95 {
    return 2 // underscore
  }
  if cp < 48 ||
    (cp >= 58 && cp <= 64) ||
    (cp >= 91 && cp <= 96) ||
    (cp >= 123 && cp <= 127) {
    return 4 // symbol
  }
  if cp >= 65 && cp <= 90 {
    return 8 // uppercase
  }
  16 // lowercase / other letters & digits
}

///|
fn TextInputState::classify_at(
  self : TextInputState,
  idx : Int32,
  obscured : Bool,
) -> Int32 {
  if idx < 0 || idx >= self.len() {
    return 1
  }
  if obscured {
    classify_word_char(OBSCURING_BULLET)
  } else {
    classify_word_char(self.codepoints[idx])
  }
}

///|
fn TextInputState::move_word_boundary(
  self : TextInputState,
  start_pos : Int32,
  dir : Int32,
  sub_word : Bool,
  obscured : Bool,
) -> Int32 {
  let n = self.len()
  let mut pos = start_pos.clamp(min=0, max=n)
  fn scan(mask : Int32) -> Int32 {
    let mut last_cls = 0
    while true {
      let next = (pos + dir).clamp(min=0, max=n)
      if next == pos {
        break
      }
      pos = next
      let probe = if dir < 0 { next - 1 } else { next }
      last_cls = self.classify_at(probe, obscured)
      if (last_cls & mask) != 0 {
        break
      }
    }
    last_cls
  }
  let mut cls = self.classify_at(if dir < 0 { pos - 1 } else { pos }, obscured)
  if cls == 1 || cls == 2 {
    cls = scan(cls.lnot())
  }
  if cls == 4 {
    ignore(scan(cls.lnot()))
  } else if cls == 16 {
    if sub_word {
      let stop = scan((16).lnot())
      if dir == -1 && stop == 8 && pos > 0 {
        pos -= 1
      }
    } else {
      ignore(scan((16 | 8 | 2).lnot()))
    }
  } else if cls == 8 {
    if sub_word {
      let before = pos
      let stop = scan((8).lnot())
      if dir == 1 && stop == 16 && pos > 0 {
        pos -= 1
        if pos == before {
          ignore(scan((16).lnot()))
        }
      }
    } else {
      ignore(scan((16 | 8 | 2).lnot()))
    }
  } else {
    ignore(scan(cls.lnot()))
  }
  pos
}

///|
fn count_lines_after_insert(
  chars : Array[Char],
  first : Int32,
  last : Int32,
  incoming : Array[Char],
  take : Int32,
  metrics : TextInputStyleMetrics,
  multiline : Bool,
  obscured : Bool,
  wrap_width : Double,
) -> Int32 {
  let candidate : Array[Char] = []
  for i in 0..<first {
    candidate.push(chars[i])
  }
  for i in 0..<take {
    candidate.push(incoming[i])
  }
  for i in last..<chars.length() {
    candidate.push(chars[i])
  }
  layout_text_input_lines(
    candidate, metrics, multiline, obscured, wrap_width, 0, 0, 0.0, 0.0,
  ).length()
}

///|
fn TextInputState::insert_chars(
  self : TextInputState,
  f : Frame,
  id : Int32,
  incoming : Array[Char],
  wrap_width : Double,
) -> Bool {
  if incoming.is_empty() {
    return false
  }
  let first = self.first()
  let last = self.last()
  let kept = self.len() - (last - first)
  let hard_room = (MAX_TEXT_INPUT_CODEPOINTS - kept).max(0)
  let mut count = incoming.length().min(hard_room)
  let max_chars_u = f.uint(id, 489, 0U)
  if max_chars_u > 0U && count > 0 {
    let max_chars = if max_chars_u <= 2147483647U {
      max_chars_u.reinterpret_as_int()
    } else {
      MAX_TEXT_INPUT_CODEPOINTS
    }
    let room = (max_chars - kept).max(0)
    count = count.min(room)
  }
  let max_lines_u = f.uint(id, 490, 0U)
  if max_lines_u > 0U && count > 0 {
    let max_lines = if max_lines_u <= 2147483647U {
      max_lines_u.reinterpret_as_int()
    } else {
      MAX_TEXT_INPUT_CODEPOINTS
    }
    let multi = f.num(id, 979, 1.0) != 0.0
    let obscured = f.num(id, 1095, 0.0) != 0.0
    let metrics = text_input_style_metrics(f, id)
    if count_lines_after_insert(
        self.codepoints,
        first,
        last,
        incoming,
        count,
        metrics,
        multi,
        obscured,
        wrap_width,
      ) >
      max_lines {
      if count_lines_after_insert(
          self.codepoints,
          first,
          last,
          incoming,
          0,
          metrics,
          multi,
          obscured,
          wrap_width,
        ) >
        max_lines {
        count = 0
      } else {
        let mut lo = 0
        let mut hi = count - 1
        while lo < hi {
          let mid = (lo + hi + 1) / 2
          if count_lines_after_insert(
              self.codepoints,
              first,
              last,
              incoming,
              mid,
              metrics,
              multi,
              obscured,
              wrap_width,
            ) <=
            max_lines {
            lo = mid
          } else {
            hi = mid - 1
          }
        }
        count = lo
      }
    }
  }
  if count == 0 {
    return false
  }
  let next_chars : Array[Char] = []
  for i in 0..<first {
    next_chars.push(self.codepoints[i])
  }
  for i in 0..<count {
    next_chars.push(incoming[i])
  }
  for i in last..<self.len() {
    next_chars.push(self.codepoints[i])
  }
  self.codepoints.clear()
  for ch in next_chars {
    self.codepoints.push(ch)
  }
  let caret = first + count
  self.cursor_start = caret
  self.cursor_end = caret
  self.ideal_x = -1.0
  self.push_undo()
  self.commit_to_frame(f, id)
  true
}

///|
fn TextInputState::apply_text(
  self : TextInputState,
  f : Frame,
  id : Int32,
  value : String,
  wrap_width : Double,
) -> Bool {
  self.sync_from_frame(f, id)
  self.caret_placed = true
  if value.is_empty() {
    return true
  }
  let multi = f.num(id, 979, 1.0) != 0.0
  let kept = self.len() - (self.last() - self.first())
  let hard_room = (MAX_TEXT_INPUT_CODEPOINTS - kept).max(0)
  if hard_room == 0 {
    return true
  }
  let incoming = prepare_bounded_chars(value, multi, hard_room)
  if incoming.is_empty() {
    return true
  }
  ignore(self.insert_chars(f, id, incoming, wrap_width))
  true
}

///|
fn TextInputState::erase_selection(self : TextInputState) -> Bool {
  let first = self.first()
  let last = self.last()
  if first == last {
    return false
  }
  let next_chars : Array[Char] = []
  for i in 0..<first {
    next_chars.push(self.codepoints[i])
  }
  for i in last..<self.len() {
    next_chars.push(self.codepoints[i])
  }
  self.codepoints.clear()
  for ch in next_chars {
    self.codepoints.push(ch)
  }
  self.cursor_start = first
  self.cursor_end = first
  self.ideal_x = -1.0
  true
}

///|
fn TextInputState::backspace(
  self : TextInputState,
  f : Frame,
  id : Int32,
  direction : Int32,
) -> Unit {
  if self.erase_selection() {
    self.push_undo()
    self.commit_to_frame(f, id)
    return
  }
  self.ideal_x = -1.0
  let pos = self.cursor_end.clamp(min=0, max=self.len())
  if direction > 0 {
    if pos >= self.len() {
      self.restart_blink()
      return
    }
    // Delete forward: remove CR+LF together or a single Unicode scalar value.
    let del_count = if self.codepoints[pos] == '\r' &&
      pos + 1 < self.len() &&
      self.codepoints[pos + 1] == '\n' {
      2
    } else {
      1
    }
    let next_chars : Array[Char] = []
    for i in 0..<pos {
      next_chars.push(self.codepoints[i])
    }
    for i in (pos + del_count)..<self.len() {
      next_chars.push(self.codepoints[i])
    }
    self.codepoints.clear()
    for ch in next_chars {
      self.codepoints.push(ch)
    }
    self.cursor_start = pos
    self.cursor_end = pos
  } else {
    if pos <= 0 {
      self.restart_blink()
      return
    }
    let del_start = if pos >= 2 &&
      self.codepoints[pos - 1] == '\n' &&
      self.codepoints[pos - 2] == '\r' {
      pos - 2
    } else {
      pos - 1
    }
    let next_chars : Array[Char] = []
    for i in 0..<del_start {
      next_chars.push(self.codepoints[i])
    }
    for i in pos..<self.len() {
      next_chars.push(self.codepoints[i])
    }
    self.codepoints.clear()
    for ch in next_chars {
      self.codepoints.push(ch)
    }
    self.cursor_start = del_start
    self.cursor_end = del_start
  }
  self.push_undo()
  self.commit_to_frame(f, id)
}

///|
fn TextInputState::undo(self : TextInputState, f : Frame, id : Int32) -> Unit {
  if self.undo_index <= 0 {
    return
  }
  self.undo_index -= 1
  let snap = self.undo_stack[self.undo_index]
  self.set_chars_from_string(snap.text)
  let limit = self.len()
  self.cursor_start = snap.cursor_start.clamp(min=0, max=limit)
  self.cursor_end = snap.cursor_end.clamp(min=0, max=limit)
  self.ideal_x = -1.0
  self.commit_to_frame(f, id)
}

///|
fn TextInputState::redo(self : TextInputState, f : Frame, id : Int32) -> Unit {
  if self.undo_index + 1 >= self.undo_stack.length() {
    return
  }
  self.undo_index += 1
  let snap = self.undo_stack[self.undo_index]
  self.set_chars_from_string(snap.text)
  let limit = self.len()
  self.cursor_start = snap.cursor_start.clamp(min=0, max=limit)
  self.cursor_end = snap.cursor_end.clamp(min=0, max=limit)
  self.ideal_x = -1.0
  self.commit_to_frame(f, id)
}

///|
/// Handle a keyboard event on a `TextInput` (569), matching `TextInput::keyInput`
/// in `src/text/text_input.cpp`. `system_modifier` selects the active platform
/// shortcut modifier (`2` = Ctrl on Windows, `8` = Meta elsewhere) so non-system
/// shortcuts pass through to listeners and the host with original `modifiers`.
fn TextInputState::handle_key(
  self : TextInputState,
  f : Frame,
  id : Int32,
  key : Int32,
  modifiers : Int32,
  is_down : Bool,
  wrap_width : Double,
  system_modifier~ : Int32 = 8,
) -> Bool {
  if !is_down {
    return false
  }
  self.sync_from_frame(f, id)
  self.caret_placed = true
  let shift = (modifiers & 1) != 0
  let ctrl = (modifiers & 2) != 0
  let alt = (modifiers & 4) != 0
  let meta = (modifiers & 8) != 0
  let sys_mod = if system_modifier == 2 { 2 } else { 8 }
  let has_sys = (modifiers & sys_mod) != 0
  let multi = f.num(id, 979, 1.0) != 0.0
  let obscured = f.num(id, 1095, 0.0) != 0.0
  let metrics = text_input_style_metrics(f, id)

  match key {
    // Key::z (90)
    90 =>
      if (modifiers & (sys_mod | 1)) == (sys_mod | 1) {
        self.redo(f, id)
        true
      } else if has_sys {
        self.undo(f, id)
        true
      } else {
        false
      }
    // Key::a (65)
    65 =>
      if has_sys {
        self.select_all()
        true
      } else {
        false
      }
    // Key::home (268)
    268 => {
      self.move_horizontal(-1, 2, shift, metrics, multi, obscured, wrap_width)
      true
    }
    // Key::end (269)
    269 => {
      self.move_horizontal(1, 2, shift, metrics, multi, obscured, wrap_width)
      true
    }
    // Key::backspace (259)
    259 => {
      self.backspace(f, id, -1)
      true
    }
    // Key::deleteKey (261)
    261 => {
      self.backspace(f, id, 1)
      true
    }
    // Key::left (263)
    263 => {
      let boundary = if meta {
        2
      } else if alt && ctrl {
        4
      } else if alt {
        3
      } else {
        1
      }
      self.move_horizontal(
        -1, boundary, shift, metrics, multi, obscured, wrap_width,
      )
      true
    }
    // Key::right (262)
    262 => {
      let boundary = if meta {
        2
      } else if alt && ctrl {
        4
      } else if alt {
        3
      } else {
        1
      }
      self.move_horizontal(
        1, boundary, shift, metrics, multi, obscured, wrap_width,
      )
      true
    }
    // Key::up (265)
    265 => {
      self.move_vertical(-1, shift, metrics, multi, obscured, wrap_width)
      true
    }
    // Key::down (264)
    264 => {
      self.move_vertical(1, shift, metrics, multi, obscured, wrap_width)
      true
    }
    // Key::enter (257)
    257 =>
      if !multi {
        false
      } else {
        ignore(self.insert_chars(f, id, ['\n'], wrap_width))
        self.restart_blink()
        true
      }
    _ => false
  }
}

///|
/// `boundary`: 1=character, 2=line, 3=word, 4=subWord.
fn TextInputState::move_horizontal(
  self : TextInputState,
  offset : Int32,
  boundary : Int32,
  select : Bool,
  metrics : TextInputStyleMetrics,
  multiline : Bool,
  obscured : Bool,
  wrap_width : Double,
) -> Unit {
  self.ideal_x = -1.0
  let n = self.len()
  let base = if !select && offset < 0 && self.has_selection() {
    self.first()
  } else {
    self.cursor_end.clamp(min=0, max=n)
  }
  let next_pos = match boundary {
    2 => {
      let lines = layout_text_input_lines(
        self.codepoints,
        metrics,
        multiline,
        obscured,
        wrap_width,
        0,
        0,
        0.0,
        0.0,
      )
      let li = find_line_for_index(lines, base)
      if offset < 0 {
        lines[li].start
      } else {
        lines[li].end
      }
    }
    3 => self.move_word_boundary(base, offset, false, obscured)
    4 => self.move_word_boundary(base, offset, true, obscured)
    _ => {
      let mut target = (base + offset).clamp(min=0, max=n)
      // Treat CR+LF as a single step so caret never lands between '\r' and '\n'.
      if offset > 0 &&
        base < n &&
        self.codepoints[base] == '\r' &&
        base + 1 < n &&
        self.codepoints[base + 1] == '\n' {
        target = (base + 2).clamp(min=0, max=n)
      } else if offset < 0 &&
        base >= 2 &&
        self.codepoints[base - 1] == '\n' &&
        self.codepoints[base - 2] == '\r' {
        target = base - 2
      }
      target
    }
  }
  if select {
    self.cursor_end = next_pos
  } else {
    self.cursor_start = next_pos
    self.cursor_end = next_pos
  }
  self.restart_blink()
}

///|
fn TextInputState::move_vertical(
  self : TextInputState,
  delta : Int32,
  select : Bool,
  metrics : TextInputStyleMetrics,
  multiline : Bool,
  obscured : Bool,
  wrap_width : Double,
) -> Unit {
  let n = self.len()
  let lines = layout_text_input_lines(
    self.codepoints,
    metrics,
    multiline,
    obscured,
    wrap_width,
    0,
    0,
    0.0,
    0.0,
  )
  let cur = self.cursor_end.clamp(min=0, max=n)
  let li = find_line_for_index(lines, cur)
  if self.ideal_x < 0.0 {
    self.ideal_x = lines[li].x_offset +
      measure_line_prefix(
        self.codepoints,
        lines[li].start,
        cur,
        metrics,
        obscured,
      )
  }
  let next_pos = if delta < 0 {
    if li == 0 {
      0
    } else {
      index_at_line_x(
        self.codepoints,
        lines[li - 1],
        self.ideal_x,
        metrics,
        obscured,
      )
    }
  } else if li + 1 >= lines.length() {
    n
  } else {
    index_at_line_x(
      self.codepoints,
      lines[li + 1],
      self.ideal_x,
      metrics,
      obscured,
    )
  }
  if select {
    self.cursor_end = next_pos
  } else {
    self.cursor_start = next_pos
    self.cursor_end = next_pos
  }
  self.restart_blink()
}

///|
fn TextInputState::move_cursor_to_local(
  self : TextInputState,
  f : Frame,
  id : Int32,
  local_x : Double,
  local_y : Double,
  select : Bool,
  box_w : Double,
  box_h : Double,
) -> Unit {
  self.sync_from_frame(f, id)
  self.ideal_x = -1.0
  self.caret_placed = true
  let multi = f.num(id, 979, 1.0) != 0.0
  let obscured = f.num(id, 1095, 0.0) != 0.0
  let align = f.num(id, 222, 0.0).to_int()
  let v_align = f.num(id, 1094, 0.0).to_int()
  let metrics = text_input_style_metrics(f, id)
  let wrap_w = if multi && box_w > 0.0 { box_w } else { 0.0 }
  let lines = layout_text_input_lines(
    self.codepoints,
    metrics,
    multi,
    obscured,
    wrap_w,
    align,
    v_align,
    box_w,
    box_h,
  )
  let mut target_line = lines.length() - 1
  for i, ln in lines {
    if local_y < ln.y + ln.height || i + 1 == lines.length() {
      target_line = i
      break
    }
  }
  let pos = index_at_line_x(
    self.codepoints,
    lines[target_line],
    local_x,
    metrics,
    obscured,
  )
  if select {
    self.cursor_end = pos
  } else {
    self.cursor_start = pos
    self.cursor_end = pos
  }
  self.restart_blink()
}
