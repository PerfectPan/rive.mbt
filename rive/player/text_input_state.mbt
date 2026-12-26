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
#derive(Default)
priv struct TextInputState {
  mut source_text : String
  mut codepoints : Array[Char]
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
priv struct InputMetrics {
  multiline : Bool
  obscured : Bool
  wrap_width : Double
  align : Int32
  vertical_align : Int32
  font_size : Double
  line_height : Double
  letter_spacing : Double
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
  let out : Array[Char] = []
  if limit <= 0 {
    return out
  }
  let mut in_break = false
  for ch in s {
    if out.length() >= limit {
      break
    }
    if !multiline && (ch == '\n' || ch == '\r') {
      if !in_break {
        out.push(' ')
        in_break = true
      }
    } else {
      out.push(ch)
      in_break = false
    }
  }
  out
}

///|
fn splice_chars(
  chars : Array[Char],
  start : Int32,
  end : Int32,
  incoming : ArrayView[Char],
) -> Array[Char] {
  [..chars[:start], ..incoming, ..chars[end:]]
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
    ..(Default::default() : TextInputState),
    source_text,
    codepoints,
    blink_visible: true,
    ideal_x: -1.0,
    last_multiline: multiline,
    undo_stack: [{ text: base_text, cursor_start: 0, cursor_end: 0, }],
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
fn TextInputState::set_cursor(
  self : TextInputState,
  pos : Int32,
  select : Bool,
) -> Unit {
  if !select {
    self.cursor_start = pos
  }
  self.cursor_end = pos
  self.restart_blink()
}

///|
fn TextInputState::snapshot(self : TextInputState) -> TextInputSnapshot {
  {
    text: String::from_array(self.codepoints),
    cursor_start: self.cursor_start,
    cursor_end: self.cursor_end,
  }
}

///|
fn TextInputState::push_undo(self : TextInputState) -> Unit {
  self.undo_stack.truncate(self.undo_index + 1)
  self.undo_stack.push(self.snapshot())
  let mut total_chars = self.undo_stack.fold(init=0, (sum, entry) => {
    sum + entry.text.length()
  })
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
  let source_changed = raw_src != self.source_text
  if !source_changed && multi == self.last_multiline {
    return
  }
  self.source_text = raw_src
  self.last_multiline = multi
  self.codepoints = prepare_bounded_chars(
    raw_src,
    multi,
    MAX_TEXT_INPUT_CODEPOINTS,
  )
  self.ideal_x = -1.0
  if source_changed {
    self.cursor_start = 0
    self.cursor_end = 0
    self.caret_placed = false
    self.undo_stack.clear()
    self.undo_stack.push(self.snapshot())
    self.undo_index = 0
  } else {
    self.clamp_selection()
  }
  self.restart_blink()
}

///|
fn TextInputState::clamp_selection(self : TextInputState) -> Unit {
  let limit = self.len()
  self.cursor_start = self.cursor_start.clamp(min=0, max=limit)
  self.cursor_end = self.cursor_end.clamp(min=0, max=limit)
}

///|
fn TextInputState::commit_to_frame(
  self : TextInputState,
  f : Frame,
  id : Int32,
) -> Unit {
  let multi = f.num(id, 979, 1.0) != 0.0
  let mut next = String::from_array(self.codepoints)
  // A history entry may predate a change to single-line mode.
  if !multi && self.codepoints.any(ch => ch is ('\n' | '\r')) {
    self.codepoints = prepare_bounded_chars(
      next,
      false,
      MAX_TEXT_INPUT_CODEPOINTS,
    )
    self.clamp_selection()
    next = String::from_array(self.codepoints)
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
    self.ideal_x = -1.0
    self.set_cursor(self.len(), false)
  }
  self.caret_placed = true
  self.restart_blink()
}

///|
fn TextInputState::on_blur(self : TextInputState) -> Unit {
  self.focused = false
  self.dragging = false
  self.ideal_x = -1.0
  self.set_cursor(self.cursor_end.clamp(min=0, max=self.len()), false)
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
    if f.objects.get(id) is Some({ kind: 569, .. }) {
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
fn Scene::restore_text_inputs(self : Scene) -> Unit {
  let f = self.frame
  for id, st in self.text_inputs {
    st.dragging = false
    if f.objects.get(id) is Some({ kind: 569, .. }) {
      let authored = text(f.objects[id], 817)
      if st.source_text != authored {
        f.pose[(id, 817)] = @rive.Text(st.source_text)
      }
    }
  }
}

///|
fn Frame::input_metrics(
  f : Frame,
  id : Int32,
  wrap_width : Double,
) -> InputMetrics {
  let style = first_text_style_child(f, id)
  fn read(key : Int32, fallback : Double) -> Double {
    if style < 0 {
      fallback
    } else {
      f.num(style, key, fallback)
    }
  }
  let font_size = read(274, 12).max(1)
  let height = read(370, -1)
  {
    multiline: f.num(id, 979, 1) != 0,
    obscured: f.num(id, 1095, 0) != 0,
    wrap_width,
    align: f.num(id, 222, 0).to_int(),
    vertical_align: f.num(id, 1094, 0).to_int(),
    font_size,
    line_height: if height >= 0 {
      height
    } else {
      font_size * 1.2
    },
    letter_spacing: read(390, 0),
  }
}

///|
fn InputMetrics::advance(self : InputMetrics, ch : Char) -> Double {
  let glyph = if self.obscured { OBSCURING_BULLET } else { ch }
  let ratio = if glyph.to_int() > 0xFFFF {
    1.0
  } else {
    estimated_char_ratio(glyph)
  }
  self.font_size * ratio + self.letter_spacing
}

///|
fn text_input_is_line_break(ch : Char) -> Bool {
  is_text_line_break(ch) || ch == '\u{2029}'
}

///|
fn push_input_line(
  lines : Array[TextInputLine],
  start : Int32,
  end : Int32,
  height : Double,
  width : Double,
) -> Unit {
  lines.push({
    start,
    end,
    y: lines.length().to_double() * height,
    height,
    width,
    x_offset: 0.0,
  })
}

///|
/// Layout `chars` into ordered visual lines for cursor navigation, selection
/// rectangles, and pointer hit positioning. When `obscured` is true, every
/// non-break character is measured as `OBSCURING_BULLET` so plaintext character
/// widths never leak.
fn InputMetrics::lines(
  metrics : InputMetrics,
  chars : Array[Char],
  box? : (Double, Double),
) -> Array[TextInputLine] {
  let { multiline, obscured, wrap_width, align, vertical_align, .. } = metrics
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
      push_input_line(lines, line_start, i, lh, line_w)
      line_start = next
      line_w = 0.0
      last_space_idx = -1
      width_at_space = 0.0
      i = next
      continue
    }
    let adv = metrics.advance(ch)
    if can_wrap && line_w > 0.0 && line_w + adv > wrap_width {
      if last_space_idx > line_start {
        push_input_line(lines, line_start, last_space_idx, lh, width_at_space)
        line_start = last_space_idx + 1
        i = line_start
      } else {
        push_input_line(lines, line_start, i, lh, line_w)
        line_start = i
      }
      line_w = 0.0
      last_space_idx = -1
      width_at_space = 0.0
      continue
    }
    if !obscured && ch == ' ' {
      last_space_idx = i
      width_at_space = line_w
    }
    line_w += adv
    i += 1
  }
  push_input_line(lines, line_start, n, lh, line_w)
  guard box is Some((align_width, align_height)) else { return lines }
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
  metrics : InputMetrics,
) -> Double {
  let limit = pos.clamp(min=start, max=chars.length())
  let mut w = 0.0
  for i in start..<limit {
    w += metrics.advance(chars[i])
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
  metrics : InputMetrics,
) -> Int32 {
  let mut x = ln.x_offset
  if target_x <= x {
    return ln.start
  }
  for i in ln.start..<ln.end {
    let adv = metrics.advance(chars[i])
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
  match cls {
    8 | 16 if !sub_word => ignore(scan((16 | 8 | 2).lnot()))
    16 => {
      let stop = scan((16).lnot())
      if dir == -1 && stop == 8 && pos > 0 {
        pos -= 1
      }
    }
    8 => {
      let before = pos
      let stop = scan((8).lnot())
      if dir == 1 && stop == 16 && pos > 0 {
        pos -= 1
        if pos == before {
          ignore(scan((16).lnot()))
        }
      }
    }
    _ => ignore(scan(cls.lnot()))
  }
  pos
}

///|
fn TextInputState::replace(
  self : TextInputState,
  f : Frame,
  id : Int32,
  first : Int32,
  last : Int32,
  replacement : ArrayView[Char],
) -> Unit {
  self.codepoints = splice_chars(self.codepoints, first, last, replacement)
  self.cursor_end = first + replacement.length()
  self.cursor_start = self.cursor_end
  self.ideal_x = -1.0
  self.push_undo()
  self.commit_to_frame(f, id)
}

///|
fn TextInputState::insert_text(
  self : TextInputState,
  f : Frame,
  id : Int32,
  value : String,
  wrap_width : Double,
) -> Unit {
  let first = self.first()
  let last = self.last()
  let kept = self.len() - (last - first)
  let max_chars = uint_field_int(f.uint(id, 489, 0U), MAX_TEXT_INPUT_CODEPOINTS)
  let limit = if max_chars > 0 {
    max_chars.min(MAX_TEXT_INPUT_CODEPOINTS)
  } else {
    MAX_TEXT_INPUT_CODEPOINTS
  }
  if kept >= limit || value.is_empty() {
    return
  }
  let multi = f.num(id, 979, 1.0) != 0.0
  let incoming = prepare_bounded_chars(value, multi, limit - kept)
  let mut count = incoming.length()
  let max_lines = uint_field_int(f.uint(id, 490, 0U), MAX_TEXT_INPUT_CODEPOINTS)
  if max_lines > 0 && count > 0 {
    let metrics = f.input_metrics(id, wrap_width)
    fn fits(take : Int32) -> Bool {
      let chars = splice_chars(self.codepoints, first, last, incoming[:take])
      metrics.lines(chars).length() <= max_lines
    }
    if !fits(count) {
      guard fits(0) else { return }
      let mut lo = 0
      let mut hi = count - 1
      while lo < hi {
        let mid = (lo + hi + 1) / 2
        if fits(mid) {
          lo = mid
        } else {
          hi = mid - 1
        }
      }
      count = lo
    }
  }
  if count > 0 {
    self.replace(f, id, first, last, incoming[:count])
  }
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
  self.insert_text(f, id, value, wrap_width)
  true
}

///|
/// Movement and deletion both treat CRLF as a single stop.
fn TextInputState::adjacent(
  self : TextInputState,
  pos : Int32,
  offset : Int32,
) -> Int32 {
  let start = if offset > 0 { pos } else { pos - 2 }
  if self.codepoints.get(start) is Some('\r') &&
    self.codepoints.get(start + 1) is Some('\n') {
    pos + 2 * offset
  } else {
    (pos + offset).clamp(min=0, max=self.len())
  }
}

///|
fn TextInputState::backspace(
  self : TextInputState,
  f : Frame,
  id : Int32,
  direction : Int32,
) -> Unit {
  let mut first = self.first()
  let mut last = self.last()
  if first == last {
    if direction > 0 {
      last = self.adjacent(last, 1)
    } else {
      first = self.adjacent(first, -1)
    }
  }
  if first == last {
    self.ideal_x = -1.0
    self.restart_blink()
  } else {
    self.replace(f, id, first, last, [])
  }
}

///|
fn TextInputState::step_history(
  self : TextInputState,
  f : Frame,
  id : Int32,
  delta : Int32,
) -> Unit {
  let next = self.undo_index + delta
  guard self.undo_stack.get(next) is Some(snap) else { return }
  self.undo_index = next
  self.codepoints = prepare_bounded_chars(
    snap.text,
    true,
    MAX_TEXT_INPUT_CODEPOINTS,
  )
  self.cursor_start = snap.cursor_start
  self.cursor_end = snap.cursor_end
  self.clamp_selection()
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
  guard is_down else { return false }
  self.sync_from_frame(f, id)
  self.caret_placed = true
  let shift = (modifiers & 1) != 0
  let ctrl = (modifiers & 2) != 0
  let alt = (modifiers & 4) != 0
  let meta = (modifiers & 8) != 0
  let sys_mod = if system_modifier == 2 { 2 } else { 8 }
  let has_sys = (modifiers & sys_mod) != 0
  match key {
    90 if has_sys => self.step_history(f, id, if shift { 1 } else { -1 })
    65 if has_sys => self.select_all()
    259 | 261 => self.backspace(f, id, if key == 259 { -1 } else { 1 })
    268 | 269 | 263 | 262 => {
      let offset = if key is (268 | 263) { -1 } else { 1 }
      let boundary = if key is (268 | 269) || meta {
        2
      } else if alt && ctrl {
        4
      } else if alt {
        3
      } else {
        1
      }
      self.move_horizontal(
        offset,
        boundary,
        shift,
        f.input_metrics(id, wrap_width),
      )
    }
    265 | 264 => {
      let delta = if key == 265 { -1 } else { 1 }
      self.move_vertical(delta, shift, f.input_metrics(id, wrap_width))
    }
    257 if self.last_multiline => {
      self.insert_text(f, id, "\n", wrap_width)
      self.restart_blink()
    }
    _ => return false
  }
  true
}

///|
/// `boundary`: 1=character, 2=line, 3=word, 4=subWord.
fn TextInputState::move_horizontal(
  self : TextInputState,
  offset : Int32,
  boundary : Int32,
  select : Bool,
  metrics : InputMetrics,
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
      let lines = metrics.lines(self.codepoints)
      let li = find_line_for_index(lines, base)
      if offset < 0 {
        lines[li].start
      } else {
        lines[li].end
      }
    }
    3 | 4 =>
      self.move_word_boundary(base, offset, boundary == 4, metrics.obscured)
    _ => self.adjacent(base, offset)
  }
  self.set_cursor(next_pos, select)
}

///|
fn TextInputState::move_vertical(
  self : TextInputState,
  delta : Int32,
  select : Bool,
  metrics : InputMetrics,
) -> Unit {
  let n = self.len()
  let lines = metrics.lines(self.codepoints)
  let cur = self.cursor_end.clamp(min=0, max=n)
  let li = find_line_for_index(lines, cur)
  if self.ideal_x < 0.0 {
    self.ideal_x = lines[li].x_offset +
      measure_line_prefix(self.codepoints, lines[li].start, cur, metrics)
  }
  let next_pos = if delta < 0 && li == 0 {
    0
  } else if delta >= 0 && li + 1 >= lines.length() {
    n
  } else {
    let target = if delta < 0 { li - 1 } else { li + 1 }
    index_at_line_x(self.codepoints, lines[target], self.ideal_x, metrics)
  }
  self.set_cursor(next_pos, select)
}

///|
fn TextInputState::move_cursor_to_local(
  self : TextInputState,
  f : Frame,
  id : Int32,
  point : Point,
  box : (Double, Double),
  select : Bool,
) -> Unit {
  self.sync_from_frame(f, id)
  self.ideal_x = -1.0
  self.caret_placed = true
  let metrics = f.input_metrics(id, box.0)
  let lines = metrics.lines(self.codepoints, box~)
  let target = lines
    .search_by(line => point.y < line.y + line.height)
    .unwrap_or(lines.length() - 1)
  self.set_cursor(
    index_at_line_x(self.codepoints, lines[target], point.x, metrics),
    select,
  )
}
