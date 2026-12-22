///|
/// Metadata for a font asset declared under the file Backboard.
/// Font bytes are never embedded in per-frame Picture payloads; hosts fetch
/// them once by global asset `index` through `Movie::font_bytes`.
#derive(ToJson)
pub struct FontAssetInfo {
  index : Int32
  asset_id : UInt32
  name : String
  embedded : Bool
  byte_length : Int32
}

///|
priv struct FontAssetData {
  info : FontAssetInfo
  bytes : Bytes?
}

///|
/// Metadata for a TextValueRun (135) inside an artboard.
#derive(ToJson)
pub struct TextRunInfo {
  id : Int32
  text_id : Int32
  name : String
  text : String
}

///|
/// An OpenType axis coordinate, such as the width axis `wdth`.
#derive(ToJson)
pub struct TextAxis {
  tag : String
  value : Double
}

///|
/// Resolved text style for one frame, including paints and variable axes.
#derive(ToJson)
pub struct TextStyleDraw {
  id : Int32
  /// Global FileAsset index (matching FontAssetInfo.index), or -1 if unset.
  font_asset_id : Int32
  font_size : Double
  /// Negative values select automatic line height from font metrics.
  line_height : Double
  letter_spacing : Double
  font_weight : Double
  font_slant : Double
  /// Authored coordinates followed by embedded font defaults for axes
  /// changed by a modifier but absent from this style.
  axes : Array[TextAxis]
  /// Paints of the style's glyphs.
  paints : Array[Paint]
  /// Absent if no background paint is visible.
  background : TextBackgroundDraw?
  /// Visible lines in declaration order.
  decorations : Array[TextDecorationDraw]
}

///|
/// A single styled run slice within an explicit line.
#derive(ToJson)
pub struct TextSegmentDraw {
  text : String
  style : Int32
  run_id : Int32
}

///|
/// Explicit line separated by U+2028 (Line Separator) within a paragraph.
#derive(ToJson)
pub struct TextLineDraw {
  segments : Array[TextSegmentDraw]
}

///|
/// Paragraph separated by LF / CRLF, carrying detected base direction.
#derive(ToJson)
pub struct TextParagraphDraw {
  direction : String
  lines : Array[TextLineDraw]
}

///|
/// Renderer-independent text layout & styling payload attached to Draw.text.
#derive(ToJson)
pub struct TextDraw {
  /// 0=left, 1=right, 2=center, 3=justify
  align : Int32
  /// 0=top, 1=middle, 2=bottom
  vertical_align : Int32
  /// 0=autoWidth, 1=autoHeight, 2=fixed
  sizing : Int32
  /// 0=visible, 1=hidden, 2=clipped, 3=ellipsis, 4=fit, 5=fitFontSize
  overflow : Int32
  /// 0=wrap, 1=noWrap
  wrap : Int32
  /// 0=breakWord, 1=normal, 2=breakAll
  word_break : Int32
  /// 0=top, 1=baseline
  origin : Int32
  origin_x : Double
  origin_y : Double
  width : Double
  height : Double
  paragraph_spacing : Double
  fit_from_baseline : Bool
  /// Upper edge of an auto-sized box. Zero keeps the natural ascent.
  /// Values 1, 2 and 3 use the cap height, x-height or first line's ink.
  vertical_trim_top : Int32
  /// Lower edge of an auto-sized box. Zero keeps the full line.
  /// Values 1, 2 and 3 use the baseline, natural descent or last line's ink.
  vertical_trim_bottom : Int32
  /// Scale of the font a layout slot already fitted this text to, as a
  /// fraction of the authored size. It is present when the text asks for
  /// fitFontSize and hugs on an axis: the slot was measured from the same
  /// fit, so the host draws at this scale instead of fitting again. Absent
  /// for free text and for boxes the host fits itself.
  fit_font_scale : Double?
  styles : Array[TextStyleDraw]
  paragraphs : Array[TextParagraphDraw]
  /// Range modifiers that can change a character in this frame. Absent when the
  /// text has none, or when they all leave every character as laid out.
  modifiers : TextModifiersDraw?
}

///|
/// Images, fonts, audio, scripts and other assets use the same global indices.
fn extract_font_assets(
  assets : Array[FileAsset],
) -> (Array[FontAssetData], Map[Int32, FontAssetData]) {
  let list : Array[FontAssetData] = []
  let by_index : Map[Int32, FontAssetData] = Map([])
  for index, asset in assets {
    if asset.kind != 141 {
      continue
    }
    let info : FontAssetInfo = {
      index,
      asset_id: asset.info.asset_id,
      name: asset.info.name,
      embedded: !asset.data.is_empty(),
      byte_length: asset.data.length(),
    }
    let entry : FontAssetData = {
      info,
      bytes: if info.embedded {
        Some(asset.data)
      } else {
        None
      },
    }
    list.push(entry)
    by_index[index] = entry
  }
  (list, by_index)
}

///|
/// Read an unsigned object field as a nonnegative Int32, or `fallback` when it
/// exceeds Int32.
fn uint_field_int(raw : UInt32, fallback : Int32) -> Int32 {
  if raw <= 2147483647U {
    raw.reinterpret_as_int()
  } else {
    fallback
  }
}

///|
fn is_text_style_kind(kind : Int32) -> Bool {
  kind == 137 || kind == 573
}

///|
fn is_text_style_ref_kind(kind : Int32) -> Bool {
  is_text_style_kind(kind) || kind == 1101
}

///|
/// The first local text style among a Text's direct children, or -1.
fn first_text_style_child(f : Frame, text_id : Int32) -> Int32 {
  for child in f.children[text_id] {
    if is_text_style_kind(f.objects[child].kind) {
      return child
    }
  }
  -1
}

///|
/// Decode an OpenType 4-byte tag uint32 into a 4-character ASCII string.
fn decode_tag(tag : UInt32) -> String {
  let chars : Array[Char] = []
  for shift in [24, 16, 8, 0] {
    let byte = ((tag >> shift) & 0xFFU).reinterpret_as_int()
    if byte >= 32 && byte <= 126 {
      chars.push(Int32::unsafe_to_char(byte))
    } else {
      chars.push('?')
    }
  }
  String::from_array(chars)
}

///|
// Why: hosts quote an axis tag as a CSS string. Reject malformed bytes
// before decode_tag can substitute a printable question mark for them.
fn is_text_axis_tag(tag : UInt32) -> Bool {
  for shift in [24, 16, 8, 0] {
    let byte = ((tag >> shift) & 0xFFU).reinterpret_as_int()
    if byte < 32 || byte > 126 || byte == 34 || byte == 92 {
      return false
    }
  }
  true
}

///|
fn TextStyleDraw::with_axis_defaults(
  self : TextStyleDraw,
  varied : Set[String],
  media : Media,
  fonts : Map[Int32, SfntFont?],
) -> TextStyleDraw {
  guard lookup_sfnt_font(media, fonts, self.font_asset_id) is Some(font) else {
    return self
  }
  // Why: a global style can serve other texts. Add defaults only to this
  // draw, iterating the bounded font table instead of every modifier.
  let axes = self.axes.copy()
  for axis in font.axis_defaults {
    if varied.contains(axis.tag) && !axes.exists(own => own.tag == axis.tag) {
      axes.push(axis)
    }
  }
  if axes.length() == self.axes.length() {
    self
  } else {
    { ..self, axes, }
  }
}

///|
/// Simple Unicode UAX #9 strong-character heuristic for paragraph base direction.
fn detect_direction(lines : Array[TextLineDraw]) -> String {
  for line in lines {
    for seg in line.segments {
      for ch in seg.text {
        let cp = ch.to_int()
        // Hebrew (0590-05FF), Arabic (0600-06FF, 0750-077F, 08A0-08FF, FB50-FDFF, FE70-FEFF),
        // Syriac/Thaana/NKo (0700-07FF), RLM (200F)
        if (cp >= 0x0590 && cp <= 0x08FF) ||
          (cp >= 0xFB1D && cp <= 0xFDFF) ||
          (cp >= 0xFE70 && cp <= 0xFEFF) ||
          cp == 0x200F {
          return "rtl"
        }
        // Basic Latin letters, Latin-1/Extended, Greek, Cyrillic, CJK, Kana, Hangul, LRM
        if (cp >= 0x0041 && cp <= 0x005A) ||
          (cp >= 0x0061 && cp <= 0x007A) ||
          (cp >= 0x00C0 && cp <= 0x02AF) ||
          (cp >= 0x0370 && cp <= 0x052F) ||
          (cp >= 0x3040 && cp <= 0x9FFF) ||
          (cp >= 0xAC00 && cp <= 0xD7AF) ||
          cp == 0x200E {
          return "ltr"
        }
      }
    }
  }
  "ltr"
}

///|
/// Collect TextValueRun metadata for BoardInfo inspection and host editors.
fn collect_text_runs(
  objects : Array[@rive.RivObject],
) -> (Int32, Int32, Array[TextRunInfo]) {
  let mut texts = 0
  let mut styles = 0
  let runs : Array[TextRunInfo] = []
  for id in 1..<objects.length() {
    let obj = objects[id]
    if obj.kind == 134 {
      texts += 1
    } else if is_text_style_kind(obj.kind) {
      styles += 1
    } else if obj.kind == 135 {
      runs.push({
        id,
        text_id: int_field(obj, 5, -1),
        name: text(obj, 4),
        text: text(obj, 268),
      })
    }
  }
  (texts, styles, runs)
}

///|
fn Frame::resolve_text_style(
  f : Frame,
  style_id : Int32,
  text_id : Int32,
) -> TextStyleDraw {
  let font_size = f.num(style_id, 274, 12.0).max(0.0)
  let line_height = f.num(style_id, 370, -1.0)
  let letter_spacing = f.num(style_id, 390, 0.0)
  let font_asset_id = uint_field_int(f.uint(style_id, 279, 0xFFFF_FFFFU), -1)
  let mut font_weight = 400.0
  let mut font_slant = 0.0
  let axes : Array[TextAxis] = []
  let paints : Array[Paint] = []
  let mut background : TextBackgroundDraw? = None
  let decorations : Array[TextDecorationDraw] = []
  // Why: only TextStylePaint owns adornments. Its last background wins.
  let adorned = f.objects[style_id].kind == 137
  for child in f.children[style_id] {
    match f.objects[child].kind {
      20 | 24 =>
        // Why: a glyph paint reports an outline effect as present but empty
        // `paths`. The host draws such a paint once, at the highest opacity.
        if f.paint(child, text_id, []) is Some(paint) {
          paints.push(paint)
        }
      1069 if adorned => background = f.text_background(child, text_id)
      207 if adorned =>
        if f.text_decoration(child, text_id) is Some(decoration) {
          decorations.push(decoration)
        }
      144 => {
        let tag_raw = f.uint(child, 289, 0U)
        let tag = decode_tag(tag_raw)
        let value = f.num(child, 288, 0.0)
        axes.push({ tag, value, })
        if tag == "wght" && value > 0.0 {
          font_weight = value
        } else if tag == "slnt" {
          font_slant = value
        } else if tag == "ital" && value > 0.0 && font_slant == 0.0 {
          font_slant = -12.0 * value
        }
      }
      _ => ()
    }
  }
  {
    id: style_id,
    font_asset_id,
    font_size,
    line_height,
    letter_spacing,
    font_weight,
    font_slant,
    axes,
    paints,
    background,
    decorations,
  }
}

///|
/// Split runs across paragraph breaks (LF / CRLF) and forced soft line breaks
/// (U+2028) into structured paragraphs and lines in MoonBit. Also locates every
/// character for the range modifiers.
fn split_runs_into_paragraphs(
  runs : Array[(Int32, Int32, String)],
) -> (Array[TextParagraphDraw], TextScalarMap) {
  let paragraphs : Array[TextParagraphDraw] = []
  let run_spans : Array[(Int32, Int32)] = []
  let line_breaks : Array[Int32] = []
  let mut cur_lines : Array[TextLineDraw] = []
  let mut cur_segs : Array[TextSegmentDraw] = []
  let buf : Array[Char] = []
  let mut scalars = 0
  let mut breaks = 0

  fn flush_buf(
    buf : Array[Char],
    cur_segs : Array[TextSegmentDraw],
    style_idx : Int32,
    run_id : Int32,
  ) -> Unit {
    if !buf.is_empty() {
      cur_segs.push({ text: String::from_array(buf), style: style_idx, run_id, })
      buf.clear()
    }
  }

  for (run_id, style_idx, content) in runs {
    let run_start = scalars
    let chars = content.to_array()
    let len = chars.length()
    let mut i = 0
    while i < len {
      let ch = chars[i]
      if ch == '\r' || ch == '\n' || ch == '\u{2028}' {
        flush_buf(buf, cur_segs, style_idx, run_id)
        cur_lines.push({ segments: cur_segs, })
        line_breaks.push(breaks)
        cur_segs = []
        // A CRLF is one break of two separators.
        let width = if ch == '\r' && i + 1 < len && chars[i + 1] == '\n' {
          2
        } else {
          1
        }
        scalars += width
        breaks += width
        if ch == '\u{2028}' {
          i += 1
        } else {
          paragraphs.push({
            direction: detect_direction(cur_lines),
            lines: cur_lines,
          })
          cur_lines = []
          i += width
        }
      } else {
        buf.push(ch)
        scalars += 1
        i += 1
      }
    }
    flush_buf(buf, cur_segs, style_idx, run_id)
    run_spans.push((run_start, scalars))
  }
  cur_lines.push({ segments: cur_segs, })
  line_breaks.push(breaks)
  paragraphs.push({ direction: detect_direction(cur_lines), lines: cur_lines, })
  (paragraphs, { runs: run_spans, line_breaks, })
}

///|
// Why: bindings and keyframes can override either byte without replacing
// the other edge of the packed trim value.
fn Frame::text_trim(f : Frame, id : Int32) -> (Int32, Int32) {
  let packed = f.uint(id, 1026, 0U)
  let top = f.uint(id, 1027, packed & 0xFFU) & 0xFFU
  let bottom = f.uint(id, 1028, (packed >> 8) & 0xFFU) & 0xFFU
  (top.reinterpret_as_int(), bottom.reinterpret_as_int())
}

///|
/// Build a Draw command for a Text (134) node, preserving transforms, opacity,
/// nesting and ClippingShape masks.
fn Frame::text_draw_with(
  f : Frame,
  id : Int32,
  offset : Matrix,
  parent_alpha : Double,
  inherited_masks : Array[ClipPath],
  is_root : Bool,
  overrides : Map[Int32, Matrix],
  layout_slot? : (Double, Double, Int32, Int32),
  path_sizes? : Map[Int32, (Double, Double)],
  media~ : Media = empty_media(),
  fonts~ : Map[Int32, SfntFont?] = Map([]),
) -> Draw? {
  let (local_world, own_alpha) = f.world_with(id, identity(), overrides)
  let opacity = own_alpha * parent_alpha
  if opacity <= 0.0 {
    return None
  }
  let transform = offset.concat(local_world)
  let styles : Array[TextStyleDraw] = []
  let style_slot : Map[Int32, Int32] = Map([])
  let run_style_ids : Array[(Int32, Int32, String)] = []
  let used_style_ids : Set[Int32] = Set([])
  let drawn_style_ids : Set[Int32] = Set([])
  let mut has_any_text = false
  let mut has_any_paint = false

  let style_draws : Map[Int32, TextStyleDraw] = Map([])
  if f.styled_runs.get(id) is Some(styled) {
    for run in styled {
      if !run.text.is_empty() {
        has_any_text = true
        drawn_style_ids.insert(run.key)
      }
      used_style_ids.insert(run.key)
      style_draws[run.key] = run.style
      run_style_ids.push((run.run_id, run.key, run.text))
    }
  } else {
    for (child, resolved_style_id) in f.text_run_styles(id) {
      let content = f.str(child, 268, "")
      if resolved_style_id < 0 {
        continue
      }
      if !content.is_empty() {
        has_any_text = true
        drawn_style_ids.insert(resolved_style_id)
      }
      used_style_ids.insert(resolved_style_id)
      run_style_ids.push((child, resolved_style_id, content))
    }
  }

  if !has_any_text || used_style_ids.is_empty() {
    return None
  }

  // Why: Text::draw paints direct child styles' backgrounds and decorations in
  // style child order before any non-child (global) styles, regardless of the
  // order runs reference them.
  let ordered_style_ids : Array[Int32] = []
  for child in f.children[id] {
    if used_style_ids.contains(child) && !style_slot.contains(child) {
      style_slot[child] = ordered_style_ids.length()
      ordered_style_ids.push(child)
    }
  }
  for (_, sid, _) in run_style_ids {
    if !style_slot.contains(sid) {
      style_slot[sid] = ordered_style_ids.length()
      ordered_style_ids.push(sid)
    }
  }
  for sid in ordered_style_ids {
    let resolved = match style_draws.get(sid) {
      Some(style) => style
      None => f.resolve_text_style(sid, id)
    }
    if drawn_style_ids.contains(sid) && text_style_draws(resolved) {
      has_any_paint = true
    }
    styles.push(resolved.project_feathers(offset))
  }

  if !has_any_paint || styles.is_empty() {
    return None
  }

  let run_entries : Array[(Int32, Int32, String)] = []
  for (run_id, sid, content) in run_style_ids {
    if style_slot.get(sid) is Some(slot) {
      run_entries.push((run_id, slot, content))
    }
  }

  let masks = f.ancestor_masks(id, offset, inherited_masks, overrides)
  let (paragraphs, scalars) = split_runs_into_paragraphs(run_entries)
  let modifiers = f.text_modifiers(
    id,
    run_entries,
    scalars,
    local_world,
    overrides,
    path_sizes?,
  )
  if modifiers is Some(groups) {
    let varied = groups.varied_axes()
    if !varied.is_empty() {
      for i, style in styles {
        styles[i] = style.with_axis_defaults(varied, media, fonts)
      }
    }
  }
  let authored_sizing = f.num(id, 284, 0.0).to_int()
  let authored_w = f.num(id, 285, 0.0)
  let authored_h = f.num(id, 286, 0.0)
  let (w_boxed, h_boxed) = match layout_slot {
    Some((_, _, w_scale, h_scale)) =>
      (w_scale == 0 || w_scale == 1, h_scale == 0 || h_scale == 1)
    None => (false, false)
  }
  let (effective_sizing, effective_w, effective_h) = match layout_slot {
    Some((slot_w, slot_h, _, _)) => {
      let s = if w_boxed && h_boxed {
        2
      } else if w_boxed {
        1
      } else {
        authored_sizing
      }
      (s, slot_w, slot_h)
    }
    None => (authored_sizing, authored_w, authored_h)
  }
  let (trim_top, trim_bottom) = f.text_trim(id)
  let text_draw : TextDraw = {
    align: f.num(id, 281, 0.0).to_int(),
    vertical_align: f.num(id, 685, 0.0).to_int(),
    sizing: effective_sizing,
    overflow: f.num(id, 287, 0.0).to_int(),
    wrap: f.num(id, 683, 0.0).to_int(),
    word_break: f.num(id, 446, 0.0).to_int(),
    origin: f.num(id, 377, 0.0).to_int(),
    origin_x: f.num(id, 366, 0.0),
    origin_y: f.num(id, 367, 0.0),
    width: effective_w,
    height: effective_h,
    paragraph_spacing: f.num(id, 371, 0.0),
    fit_from_baseline: f.num(id, 703, 1.0) != 0.0,
    vertical_trim_top: trim_top,
    vertical_trim_bottom: trim_bottom,
    fit_font_scale: match layout_slot {
      Some((slot_w, slot_h, _, _)) =>
        f.slot_text_fit(id, slot_w, slot_h, w_boxed, h_boxed, media, fonts)
      None => None
    },
    styles,
    paragraphs,
    modifiers,
  }
  let out_id = if is_root { id } else { -1 }
  Some({
    id: out_id,
    transform,
    opacity,
    paths: [],
    paints: [],
    masks,
    image: None,
    text: Some(text_draw),
    surface: None,
  })
}

///|
fn find_text_run_in_frame(f : Frame, name : String) -> Int32? {
  if name.is_empty() {
    return None
  }
  for id in 1..<f.objects.length() {
    let obj = f.objects[id]
    if obj.kind == 135 && text(obj, 4) == name {
      return Some(id)
    }
  }
  None
}

///|
fn resolve_nested_frame(
  root_frame : Frame,
  root_nested : Array[NestedInstance],
  path : Array[String],
) -> Frame? {
  let mut cur_frame = root_frame
  let mut cur_nested = root_nested
  for segment in path {
    let mut found : NestedInstance? = None
    for inst in cur_nested {
      if text(cur_frame.objects[inst.spec.id], 4) == segment {
        found = Some(inst)
        break
      }
    }
    match found {
      Some(inst) => {
        cur_frame = inst.frame
        cur_nested = inst.nested
      }
      None => return None
    }
  }
  Some(cur_frame)
}

///|
/// Return the embedded font bytes for a global FileAsset index, if present.
pub fn Movie::font_bytes(self : Movie, index : Int32) -> Bytes? {
  match self.font_assets.get(index) {
    Some(entry) => entry.bytes
    None => None
  }
}

///|
/// Read the current text of a named TextValueRun (135) on the root artboard or
/// along a NestedArtboard name path (independent per nested instance).
pub fn Player::text_run(
  self : Player,
  name : String,
  path~ : Array[String] = [],
) -> String? {
  guard resolve_nested_frame(self.frame, self.nested, path) is Some(frame) else {
    return None
  }
  guard find_text_run_in_frame(frame, name) is Some(run_id) else { return None }
  Some(frame.str(run_id, 268, ""))
}

///|
/// Override the text of an existing named TextValueRun (135) on the root
/// artboard or along a NestedArtboard name path. Returns false if no matching
/// run or nested instance path exists.
pub fn Player::set_text_run(
  self : Player,
  name : String,
  value : String,
  path~ : Array[String] = [],
) -> Bool {
  guard resolve_nested_frame(self.frame, self.nested, path) is Some(frame) else {
    return false
  }
  guard find_text_run_in_frame(frame, name) is Some(run_id) else {
    return false
  }
  frame.text_overrides[run_id] = value
  true
}

///|
/// Override an existing TextValueRun (135) on the root artboard by component ID.
/// Useful for hosts / preview UI editing unnamed runs.
pub fn Player::set_text_run_by_id(
  self : Player,
  id : Int32,
  value : String,
) -> Bool {
  guard self.frame.objects.get(id) is Some(obj) && obj.kind == 135 else {
    return false
  }
  self.frame.text_overrides[id] = value
  true
}

///|
/// Read an existing TextValueRun (135) on the root artboard by component ID.
pub fn Player::text_run_by_id(self : Player, id : Int32) -> String? {
  guard self.frame.objects.get(id) is Some(obj) && obj.kind == 135 else {
    return None
  }
  Some(self.frame.str(id, 268, ""))
}
