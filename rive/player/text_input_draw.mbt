///|
/// Resolve the scrolling viewport `LayoutComponent` (409) owning a `TextInput`
/// (569), mirroring `TextInput::onAddedClean` and `TextInput::fieldViewport` in
/// `src/text/text_input.cpp`:
/// `TextInput -> parent -> content (409 with ScrollConstraint 521) -> viewport (409)`.
fn Frame::text_input_field_viewport(f : Frame, id : Int32) -> Int32? {
  guard id > 0 && id < f.objects.length() else { return None }
  let parent = int_field(f.objects[id], 5, -1)
  guard parent > 0 && parent < f.objects.length() else { return None }
  let content = int_field(f.objects[parent], 5, -1)
  guard content > 0 &&
    content < f.objects.length() &&
    f.objects[content].kind == 409 else {
    return None
  }
  guard f.children[content].any(child => f.objects[child].kind == 521) else {
    return None
  }
  let viewport = int_field(f.objects[content], 5, -1)
  guard viewport > 0 &&
    viewport < f.objects.length() &&
    f.objects[viewport].kind == 409 else {
    return None
  }
  Some(viewport)
}

///|
/// Resolve the alignment content box `(width, height)` for a `TextInput` (569).
/// Inside a scroll viewport, uses the viewport's padded content box (mirroring
/// `TextInput::updateAlignment`); otherwise uses the layout slot.
fn Frame::text_input_align_box(
  f : Frame,
  id : Int32,
  layout : LayoutSolution,
  viewport : Int32?,
) -> (Double, Double) {
  if viewport is Some(vp_id) {
    let (vp_w, vp_h) = f.layout_size(vp_id, layout)
    let st = f.read_layout_style(vp_id)
    let (pad_l, pad_r, pad_t, pad_b) = st.padding.resolve(vp_w, vp_h, true)
    return ((vp_w - pad_l - pad_r).max(0.0), (vp_h - pad_t - pad_b).max(0.0))
  }
  match layout.text_slots.get(id) {
    Some((w, h, _, _)) => (w.max(0.0), h.max(0.0))
    None => (0.0, 0.0)
  }
}

///|
/// Resolve the effective display box `(width, height)` for a `TextInput` (569)
/// from its parent layout slot or intrinsic measurement.
fn Frame::text_input_box(
  f : Frame,
  id : Int32,
  layout : LayoutSolution,
) -> (Double, Double) {
  let (est_w, est_h) = estimate_text_input_intrinsic(f, id)
  match layout.text_slots.get(id) {
    Some((slot_w, slot_h, _, _)) => (slot_w.max(est_w), slot_h.max(est_h))
    None => {
      let parent = int_field(f.objects[id], 5, -1)
      match layout.boxes.get(parent) {
        Some((_, _, pw, ph)) => (pw.max(est_w), ph.max(est_h))
        None => (est_w, est_h)
      }
    }
  }
}

///|
/// Estimate the intrinsic `(width, height)` of a `TextInput` (569) so hugging
/// layout containers keep a non-zero height even when empty and align text
/// vertically inside the field box.
fn estimate_text_input_intrinsic(f : Frame, id : Int32) -> (Double, Double) {
  let metrics = f.input_metrics(id, 0.0)
  let chars = prepare_bounded_chars(
    f.str(id, 817, ""),
    metrics.multiline,
    MAX_TEXT_INPUT_CODEPOINTS,
  )
  let lines = metrics.lines(chars)
  let mut max_w = 1.0
  for ln in lines {
    if ln.width > max_w {
      max_w = ln.width
    }
  }
  let total_h = (lines.length().to_double() * metrics.line_height).max(
    metrics.line_height,
  )
  (max_w, total_h)
}

///|
fn Frame::text_input_wrap_width(
  f : Frame,
  id : Int32,
  layout : LayoutSolution,
) -> Double {
  let multi = f.num(id, 979, 1.0) != 0.0
  guard multi else { return 0.0 }
  match layout.text_slots.get(id) {
    Some((slot_w, _, _, _)) if slot_w > 0.0 => slot_w
    _ => {
      let parent = int_field(f.objects[id], 5, -1)
      match layout.boxes.get(parent) {
        Some((_, _, pw, _)) if pw > 0.0 => pw
        _ => 0.0
      }
    }
  }
}

///|
fn rect_contour(x0 : Double, y0 : Double, x1 : Double, y1 : Double) -> Contour {
  { segments: [[x0, y0], [x1, y0], [x1, y1], [x0, y1]], closed: true, }
}

///|
fn Frame::collect_child_paints(
  f : Frame,
  owner_id : Int32,
  paths : Array[Contour],
  collapsed : Array[Bool],
  to_display? : Matrix,
) -> Array[Paint] {
  let paints : Array[Paint] = []
  for child in f.children[owner_id] {
    if is_collapsed(collapsed, child) {
      continue
    }
    let k = f.objects[child].kind
    if k == 20 || k == 24 {
      if f.paint(child, owner_id, paths) is Some(p) {
        paints.push(
          if to_display is Some(m) {
            p.project_feather(m)
          } else {
            p
          },
        )
      }
    }
  }
  paints
}

///|
/// Build a masked string of `OBSCURING_BULLET` characters matching `count`
/// code points so obscured `TextInput` fields never leak plaintext into `Draw`.
fn obscured_bullet_string(count : Int32) -> String {
  OBSCURING_BULLET
  .to_string()
  .repeat(count.clamp(min=0, max=MAX_TEXT_INPUT_CODEPOINTS))
}

///|
fn drawable_alpha(f : Frame, drawable : Int32, base : Double) -> Double {
  base * f.num(drawable, 18, 1.0).clamp(min=0.0, max=1.0)
}

///|
/// Emit display-list draws for a `TextInput` (569) in back-to-front visual
/// order: `TextInputSelection (574)`, `TextInputText (572)`, then
/// `TextInputCursor (571)`. Reuses existing `Draw`/`TextDraw`/`Contour`
/// structures and never mutates `TextInputState`.
fn DrawContext::text_input_draws(
  self : DrawContext,
  state_opt : TextInputState?,
  out : Array[Draw],
) -> Unit {
  let { setup, id, offset, opacity: base_opacity, .. } = self
  let { frame: f, collapsed, layout, .. } = setup
  let masks = self.masks()
  let mut style_id = -1
  let mut text_drawable = -1
  let mut selection_drawable = -1
  let mut cursor_drawable = -1
  for child in f.children[id] {
    if is_collapsed(collapsed, child) {
      continue
    }
    match f.objects[child].kind {
      573 | 137 => if style_id < 0 { style_id = child }
      572 => if text_drawable < 0 { text_drawable = child }
      574 => if selection_drawable < 0 { selection_drawable = child }
      571 => if cursor_drawable < 0 { cursor_drawable = child }
      _ => ()
    }
  }

  let metrics = f.input_metrics(id, f.text_input_wrap_width(id, layout))
  let { multiline: multi, obscured, align, vertical_align: v_align, .. } = metrics
  let (slot_w, slot_h) = f.text_input_align_box(
    id,
    layout,
    f.text_input_field_viewport(id),
  )
  let raw_source = f.str(id, 817, "")
  let chars = match state_opt {
    Some(st) if st.source_text == raw_source && st.last_multiline == multi =>
      st.codepoints
    _ => prepare_bounded_chars(raw_source, multi, MAX_TEXT_INPUT_CODEPOINTS)
  }
  let lines = metrics.lines(chars, box=(slot_w, slot_h))

  // 1. Selection highlight (574)
  if selection_drawable >= 0 &&
    !f.is_hidden_in_chain(selection_drawable) &&
    state_opt is Some(st) &&
    st.focused &&
    st.has_selection() {
    let sel_alpha = drawable_alpha(f, selection_drawable, base_opacity)
    if sel_alpha > 0.0 {
      let first = st.first()
      let last = st.last()
      let rects : Array[Contour] = []
      for ln in lines {
        if last <= ln.start || (first >= ln.end && first != ln.start) {
          continue
        }
        let seg_start = first.max(ln.start)
        let seg_end = last.min(ln.end)
        if seg_end < seg_start {
          continue
        }
        let x0 = ln.x_offset +
          measure_line_prefix(chars, ln.start, seg_start, metrics)
        let mut x1 = ln.x_offset +
          measure_line_prefix(chars, ln.start, seg_end, metrics)
        // Selected empty line (newline-only) still gets a visible sliver.
        if seg_end == seg_start && last > ln.end {
          x1 = x0 + metrics.font_size * 0.32
        }
        if x1 > x0 {
          rects.push(rect_contour(x0, ln.y, x1, ln.y + ln.height))
        }
      }
      if !rects.is_empty() {
        let paints = f.collect_child_paints(
          selection_drawable,
          rects,
          collapsed,
          to_display=offset,
        )
        if !paints.is_empty() {
          out.push(self.command(masks, opacity=sel_alpha, paths=rects, paints~))
        }
      }
    }
  }

  // 2. Text glyphs (572) — strictly obscured when property 1095 is true.
  if text_drawable >= 0 &&
    !f.is_hidden_in_chain(text_drawable) &&
    !chars.is_empty() {
    let text_alpha = drawable_alpha(f, text_drawable, base_opacity)
    if text_alpha > 0.0 {
      let paints = f.collect_child_paints(text_drawable, [], collapsed)
      if !paints.is_empty() {
        let base_style = if style_id >= 0 {
          f.resolve_text_style(style_id, id)
        } else {
          {
            id: -1,
            font_asset_id: -1,
            font_size: metrics.font_size,
            line_height: metrics.line_height,
            letter_spacing: metrics.letter_spacing,
            font_weight: 400.0,
            font_slant: 0.0,
            axes: [],
            paints: [],
            background: None,
            decorations: [],
          }
        }
        let style_draw : TextStyleDraw = { ..base_style, paints, }.project_feathers(
          offset,
        )
        let display_str = if obscured {
          obscured_bullet_string(chars.length())
        } else {
          String::from_array(chars)
        }
        let (paragraphs, _) = split_runs_into_paragraphs([(id, 0, display_str)])
        let effective_sizing = if multi && slot_w > 0.0 { 1 } else { 0 }
        let text_draw : TextDraw = {
          align,
          vertical_align: v_align,
          sizing: effective_sizing,
          overflow: 0,
          wrap: if multi {
            0
          } else {
            1
          },
          word_break: 0,
          origin: 0,
          origin_x: 0.0,
          origin_y: 0.0,
          width: slot_w,
          height: slot_h,
          paragraph_spacing: 0.0,
          fit_from_baseline: false,
          vertical_trim_top: 0,
          vertical_trim_bottom: 0,
          fit_font_scale: None,
          styles: [style_draw],
          paragraphs,
          modifiers: None,
        }
        out.push(self.command(masks, opacity=text_alpha, text=text_draw))
      }
    }
  }

  // 3. Caret (571)
  if cursor_drawable >= 0 &&
    !f.is_hidden_in_chain(cursor_drawable) &&
    state_opt is Some(st) &&
    st.is_cursor_visible() {
    let cur_alpha = drawable_alpha(f, cursor_drawable, base_opacity)
    if cur_alpha > 0.0 {
      let caret_idx = st.cursor_end.clamp(min=0, max=chars.length())
      let li = find_line_for_index(lines, caret_idx)
      let ln = lines[li]
      let cx = ln.x_offset +
        measure_line_prefix(chars, ln.start, caret_idx, metrics)
      let caret_paths = [rect_contour(cx, ln.y, cx + 1.0, ln.y + ln.height)]
      let paints = f.collect_child_paints(
        cursor_drawable,
        caret_paths,
        collapsed,
        to_display=offset,
      )
      if !paints.is_empty() {
        out.push(
          self.command(masks, opacity=cur_alpha, paths=caret_paths, paints~),
        )
      }
    }
  }
}

///|
/// A press must pass the field's masks and land within its viewport (or
/// within its own box without a viewport). A drag stays captured outside
/// those masks and clips its position to the viewport when invertible.
fn HitTest::text_input_position(
  hit : HitTest,
  id : Int32,
  drag~ : Bool,
) -> (Point, (Double, Double))? {
  let { world_pt, setup, .. } = hit
  let { frame: f, layout, content_transform, overrides, .. } = setup
  let viewport = f.text_input_field_viewport(id)
  if !drag && !point_in_masks(world_pt, hit.masks(id, owner?=viewport)) {
    return None
  }
  let mut mapped = world_pt
  if viewport is Some(vp) {
    let (w, h) = f.layout_size(vp, layout)
    if !drag && (w <= 0 || h <= 0) {
      return None
    }
    let (matrix, _) = f.world_with(vp, identity(), overrides)
    let world = content_transform.concat(matrix)
    if drag {
      if w > 0 && h > 0 && transform_point(world, world_pt) is Some(p) {
        mapped = world.apply(
          pt(p.x.clamp(min=0, max=w), p.y.clamp(min=0, max=h)),
        )
      }
    } else {
      guard transform_point(world, world_pt) is Some(p) else { return None }
      if f.num(vp, 196, 0) != 0 {
        let contour = layout_box_contour(f, vp, w, h, world)
        if !point_in_contours(world_pt, [contour], false) {
          return None
        }
      } else if p.x < 0 || p.x > w || p.y < 0 || p.y > h {
        return None
      }
    }
  }
  let (matrix, _) = f.world_with(id, identity(), overrides)
  guard transform_point(content_transform.concat(matrix), mapped) is Some(p) else {
    return None
  }
  if !drag && viewport is None {
    let (w, h) = f.text_input_box(id, layout)
    guard w > 0 && h > 0 && p.in_box(w, h) else { return None }
  }
  Some((p, f.text_input_align_box(id, layout, viewport)))
}
