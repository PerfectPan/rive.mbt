///|
/// Metadata for a font asset declared under the file Backboard.
/// Font bytes are never embedded in per-frame Picture payloads; hosts fetch
/// them once by global asset `index` through `Movie::font_bytes`.
#derive(ToJson)
pub struct FontAssetInfo {
  index : Int32
  asset_id : Int32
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
/// OpenType variable font axis setting from TextStyleAxis (144).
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
  axes : Array[TextAxis]
  paints : Array[Paint]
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
  styles : Array[TextStyleDraw]
  paragraphs : Array[TextParagraphDraw]
}

///|
/// Check whether an object kind inherits from FileAsset (103) and claims a
/// slot in the Backboard's file asset table. ManifestAsset (642) sits before
/// Backboard and does not participate in Backboard's asset index table.
fn is_file_asset_kind(kind : Int32) -> Bool {
  match kind {
    103 | 105 | 141 | 406 | 529 | 971 => true
    _ => false
  }
}

///|
/// Extract global FontAsset (141) entries and their attached FileAssetContents
/// (106) payloads from objects preceding the first Artboard.
fn extract_font_assets(
  objects : Array[@rive.RivObject],
) -> (Array[FontAssetData], Map[Int32, FontAssetData]) {
  let list : Array[FontAssetData] = []
  let by_index : Map[Int32, FontAssetData] = Map([])
  let mut seen_backboard = false
  let mut asset_index = 0
  let mut current_font_pos = -1
  for obj in objects {
    if obj.kind == 1 {
      break
    }
    if obj.kind == 23 {
      seen_backboard = true
      current_font_pos = -1
      continue
    }
    if !seen_backboard {
      continue
    }
    if is_file_asset_kind(obj.kind) {
      let idx = asset_index
      asset_index += 1
      if obj.kind == 141 {
        let info : FontAssetInfo = {
          index: idx,
          asset_id: int_field(obj, 204, 0),
          name: text(obj, 203),
          embedded: false,
          byte_length: 0,
        }
        let entry : FontAssetData = { info, bytes: None, }
        current_font_pos = list.length()
        list.push(entry)
        by_index[idx] = entry
      } else {
        current_font_pos = -1
      }
    } else if obj.kind == 106 {
      if current_font_pos >= 0 {
        let raw_bytes : Bytes? = match obj.props.get(212) {
          Some(@rive.Blob(b)) if !b.is_empty() => Some(b)
          Some(@rive.Text(s)) if !s.is_empty() => Some(@utf8.encode(s[:]))
          _ => None
        }
        if raw_bytes is Some(b) {
          let prev = list[current_font_pos]
          let updated : FontAssetData = {
            info: { ..prev.info, embedded: true, byte_length: b.length(), },
            bytes: Some(b),
          }
          list[current_font_pos] = updated
          by_index[prev.info.index] = updated
        }
      }
      current_font_pos = -1
    } else {
      current_font_pos = -1
    }
  }
  (list, by_index)
}

///|
fn is_text_style_kind(kind : Int32) -> Bool {
  kind == 137 || kind == 573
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
  let raw_font = f.uint(style_id, 279, 0xFFFF_FFFFU)
  let font_asset_id = if raw_font <= 2147483647U {
    raw_font.reinterpret_as_int()
  } else {
    -1
  }
  let mut font_weight = 400.0
  let mut font_slant = 0.0
  let axes : Array[TextAxis] = []
  let paints : Array[Paint] = []
  for child in f.children[style_id] {
    match f.objects[child].kind {
      20 | 24 =>
        if f.paint(child, text_id, []) is Some(paint) {
          paints.push(paint)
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
  }
}

///|
/// Split runs across paragraph breaks (LF / CRLF) and forced soft line breaks
/// (U+2028) into structured paragraphs and lines in MoonBit.
fn split_runs_into_paragraphs(
  runs : Array[(Int32, Int32, String)],
) -> Array[TextParagraphDraw] {
  let paragraphs : Array[TextParagraphDraw] = []
  let mut cur_lines : Array[TextLineDraw] = []
  let mut cur_segs : Array[TextSegmentDraw] = []
  let buf : Array[Char] = []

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

  for entry in runs {
    let (run_id, style_idx, content) = entry
    let chars = content.to_array()
    let len = chars.length()
    let mut i = 0
    while i < len {
      let ch = chars[i]
      if ch == '\r' {
        flush_buf(buf, cur_segs, style_idx, run_id)
        cur_lines.push({ segments: cur_segs, })
        cur_segs = []
        paragraphs.push({
          direction: detect_direction(cur_lines),
          lines: cur_lines,
        })
        cur_lines = []
        if i + 1 < len && chars[i + 1] == '\n' {
          i += 2
        } else {
          i += 1
        }
      } else if ch == '\n' {
        flush_buf(buf, cur_segs, style_idx, run_id)
        cur_lines.push({ segments: cur_segs, })
        cur_segs = []
        paragraphs.push({
          direction: detect_direction(cur_lines),
          lines: cur_lines,
        })
        cur_lines = []
        i += 1
      } else if ch == '\u{2028}' {
        flush_buf(buf, cur_segs, style_idx, run_id)
        cur_lines.push({ segments: cur_segs, })
        cur_segs = []
        i += 1
      } else {
        buf.push(ch)
        i += 1
      }
    }
    flush_buf(buf, cur_segs, style_idx, run_id)
  }
  cur_lines.push({ segments: cur_segs, })
  paragraphs.push({ direction: detect_direction(cur_lines), lines: cur_lines, })
  paragraphs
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
) -> Draw? {
  let (local_world, own_alpha) = f.world_with(id, identity(), overrides)
  let opacity = own_alpha * parent_alpha
  if opacity <= 0.0 {
    return None
  }
  let transform = offset.concat(local_world)
  let styles : Array[TextStyleDraw] = []
  let style_slot : Map[Int32, Int32] = Map([])
  let run_entries : Array[(Int32, Int32, String)] = []
  let mut has_any_text = false
  let mut has_any_paint = false

  // Find a fallback style among direct children if a run references a missing styleId.
  let mut first_style_id = -1
  for child in f.children[id] {
    if is_text_style_kind(f.objects[child].kind) {
      first_style_id = child
      break
    }
  }

  for child in f.children[id] {
    if f.objects[child].kind != 135 {
      continue
    }
    let content = f.str(child, 268, "")
    if !content.is_empty() {
      has_any_text = true
    }
    let raw_style = f.uint(child, 272, 0xFFFF_FFFFU)
    let requested_style = if raw_style <= 2147483647U {
      raw_style.reinterpret_as_int()
    } else {
      -1
    }
    let resolved_style_id = if f.objects.get(requested_style) is Some(sobj) &&
      is_text_style_kind(sobj.kind) {
      requested_style
    } else {
      first_style_id
    }
    if resolved_style_id < 0 {
      continue
    }
    let slot = match style_slot.get(resolved_style_id) {
      Some(s) => s
      None => {
        let resolved = f.resolve_text_style(resolved_style_id, id)
        if !resolved.paints.is_empty() {
          has_any_paint = true
        }
        let s = styles.length()
        styles.push(resolved)
        style_slot[resolved_style_id] = s
        s
      }
    }
    run_entries.push((child, slot, content))
  }

  if !has_any_text || !has_any_paint || styles.is_empty() {
    return None
  }

  let masks = collect_masks(f, id, offset, inherited_masks, overrides)
  let paragraphs = split_runs_into_paragraphs(run_entries)
  let text_draw : TextDraw = {
    align: f.num(id, 281, 0.0).to_int(),
    vertical_align: f.num(id, 685, 0.0).to_int(),
    sizing: f.num(id, 284, 0.0).to_int(),
    overflow: f.num(id, 287, 0.0).to_int(),
    wrap: f.num(id, 683, 0.0).to_int(),
    word_break: f.num(id, 446, 0.0).to_int(),
    origin: f.num(id, 377, 0.0).to_int(),
    origin_x: f.num(id, 366, 0.0),
    origin_y: f.num(id, 367, 0.0),
    width: f.num(id, 285, 0.0),
    height: f.num(id, 286, 0.0),
    paragraph_spacing: f.num(id, 371, 0.0),
    fit_from_baseline: f.num(id, 703, 1.0) != 0.0,
    styles,
    paragraphs,
  }
  let out_id = if is_root { id } else { -1 }
  Some({
    id: out_id,
    transform,
    opacity,
    paths: [],
    paints: [],
    masks,
    text: Some(text_draw),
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
