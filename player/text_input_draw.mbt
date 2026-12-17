///|
/// Resolve the scrolling viewport `LayoutComponent` (409) owning a `TextInput`
/// (569), mirroring `TextInput::onAddedClean` and `TextInput::fieldViewport` in
/// `src/text/text_input.cpp`:
/// `TextInput -> parent -> content (409 with ScrollConstraint 521) -> viewport (409)`.
fn Frame::text_input_field_viewport(f : Frame, id : Int32) -> Int32? {
  if id <= 0 || id >= f.objects.length() {
    return None
  }
  let parent = int_field(f.objects[id], 5, -1)
  if parent <= 0 || parent >= f.objects.length() {
    return None
  }
  let content = int_field(f.objects[parent], 5, -1)
  if content <= 0 ||
    content >= f.objects.length() ||
    f.objects[content].kind != 409 {
    return None
  }
  let mut has_scroll = false
  for child in f.children[content] {
    if f.objects[child].kind == 521 {
      has_scroll = true
      break
    }
  }
  if !has_scroll {
    return None
  }
  let viewport = int_field(f.objects[content], 5, -1)
  if viewport <= 0 ||
    viewport >= f.objects.length() ||
    f.objects[viewport].kind != 409 {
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
) -> (Double, Double) {
  if f.text_input_field_viewport(id) is Some(vp_id) {
    let (vp_w, vp_h) = match layout.boxes.get(vp_id) {
      Some((_, _, w, h)) => (w, h)
      None => (f.num(vp_id, 7, 0.0), f.num(vp_id, 8, 0.0))
    }
    let st = f.read_layout_style(vp_id)
    let pad_l = resolve_unit(st.pad_l, st.pad_l_units, vp_w)
    let pad_r = resolve_unit(st.pad_r, st.pad_r_units, vp_w)
    let pad_t = resolve_unit(st.pad_t, st.pad_t_units, vp_h)
    let pad_b = resolve_unit(st.pad_b, st.pad_b_units, vp_h)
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
  let metrics = text_input_style_metrics(f, id)
  let multi = f.num(id, 979, 1.0) != 0.0
  let obscured = f.num(id, 1095, 0.0) != 0.0
  let raw = f.str(id, 817, "")
  let chars = prepare_bounded_chars(raw, multi, MAX_TEXT_INPUT_CODEPOINTS)
  let lines = layout_text_input_lines(
    chars, metrics, multi, obscured, 0.0, 0, 0, 0.0, 0.0,
  )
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
  if !multi {
    return 0.0
  }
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
          match to_display {
            Some(m) => p.project_feather(m)
            None => p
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
  if count <= 0 {
    return ""
  }
  let capped = count.min(MAX_TEXT_INPUT_CODEPOINTS)
  let buf = StringBuilder()
  for _ in 0..<capped {
    buf.write_char(OBSCURING_BULLET)
  }
  buf.to_string()
}

///|
/// Emit display-list draws for a `TextInput` (569) in back-to-front visual
/// order: `TextInputSelection (574)`, `TextInputText (572)`, then
/// `TextInputCursor (571)`. Reuses existing `Draw`/`TextDraw`/`Contour`
/// structures and never mutates `TextInputState`.
fn Frame::text_input_draws(
  f : Frame,
  id : Int32,
  state_opt : TextInputState?,
  offset : Matrix,
  parent_alpha : Double,
  inherited_masks : Array[ClipPath],
  is_root : Bool,
  overrides : Map[Int32, Matrix],
  collapsed : Array[Bool],
  layout : LayoutSolution,
  out : Array[Draw],
) -> Unit {
  let (local_world, own_alpha) = f.world_with(id, identity(), overrides)
  let base_opacity = own_alpha * parent_alpha
  if base_opacity <= 0.0 {
    return
  }
  let transform = offset.concat(local_world)
  let masks = f.ancestor_masks(id, offset, inherited_masks, overrides)
  let out_id = if is_root { id } else { -1 }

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

  let multi = f.num(id, 979, 1.0) != 0.0
  let obscured = f.num(id, 1095, 0.0) != 0.0
  let align = f.num(id, 222, 0.0).to_int()
  let v_align = f.num(id, 1094, 0.0).to_int()
  let metrics = text_input_style_metrics(f, id)
  let (slot_w, slot_h) = f.text_input_align_box(id, layout)
  let wrap_w = f.text_input_wrap_width(id, layout)
  let raw_source = f.str(id, 817, "")
  let chars = match state_opt {
    Some(st) if st.source_text == raw_source && st.last_multiline == multi =>
      st.codepoints
    _ => prepare_bounded_chars(raw_source, multi, MAX_TEXT_INPUT_CODEPOINTS)
  }
  let lines = layout_text_input_lines(
    chars, metrics, multi, obscured, wrap_w, align, v_align, slot_w, slot_h,
  )

  // 1. Selection highlight (574)
  if selection_drawable >= 0 &&
    !f.is_hidden_in_chain(selection_drawable) &&
    state_opt is Some(st) &&
    st.focused &&
    st.has_selection() {
    let sel_alpha = base_opacity *
      f.num(selection_drawable, 18, 1.0).clamp(min=0.0, max=1.0)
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
          measure_line_prefix(chars, ln.start, seg_start, metrics, obscured)
        let mut x1 = ln.x_offset +
          measure_line_prefix(chars, ln.start, seg_end, metrics, obscured)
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
          out.push({
            id: out_id,
            transform,
            opacity: sel_alpha,
            paths: rects,
            paints,
            masks,
            image: None,
            text: None,
            surface: None,
          })
        }
      }
    }
  }

  // 2. Text glyphs (572) — strictly obscured when property 1095 is true.
  if text_drawable >= 0 &&
    !f.is_hidden_in_chain(text_drawable) &&
    !chars.is_empty() {
    let text_alpha = base_opacity *
      f.num(text_drawable, 18, 1.0).clamp(min=0.0, max=1.0)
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
        out.push({
          id: out_id,
          transform,
          opacity: text_alpha,
          paths: [],
          paints: [],
          masks,
          image: None,
          text: Some(text_draw),
          surface: None,
        })
      }
    }
  }

  // 3. Caret (571)
  if cursor_drawable >= 0 &&
    !f.is_hidden_in_chain(cursor_drawable) &&
    state_opt is Some(st) &&
    st.is_cursor_visible() {
    let cur_alpha = base_opacity *
      f.num(cursor_drawable, 18, 1.0).clamp(min=0.0, max=1.0)
    if cur_alpha > 0.0 {
      let caret_idx = st.cursor_end.clamp(min=0, max=chars.length())
      let li = find_line_for_index(lines, caret_idx)
      let ln = lines[li]
      let cx = ln.x_offset +
        measure_line_prefix(chars, ln.start, caret_idx, metrics, obscured)
      let caret_paths = [rect_contour(cx, ln.y, cx + 1.0, ln.y + ln.height)]
      let paints = f.collect_child_paints(
        cursor_drawable,
        caret_paths,
        collapsed,
        to_display=offset,
      )
      if !paints.is_empty() {
        out.push({
          id: out_id,
          transform,
          opacity: cur_alpha,
          paths: caret_paths,
          paints,
          masks,
          image: None,
          text: None,
          surface: None,
        })
      }
    }
  }
}

///|
/// Map a root-space pointer coordinate into a `TextInput`'s local space,
/// clamping to the field's scroll viewport during drag when present, mirroring
/// `TextInput::worldToLocalWithViewport`.
fn Frame::text_input_world_to_local(
  f : Frame,
  id : Int32,
  content_transform : Matrix,
  overrides : Map[Int32, Matrix],
  layout : LayoutSolution,
  world_pt : Point,
  clamp_to_viewport : Bool,
) -> (Point, Double, Double)? {
  let mut mapped_world = world_pt
  if clamp_to_viewport && f.text_input_field_viewport(id) is Some(vp_id) {
    let (vp_w, vp_h) = match layout.boxes.get(vp_id) {
      Some((_, _, w, h)) => (w, h)
      None => (f.num(vp_id, 7, 0.0), f.num(vp_id, 8, 0.0))
    }
    if vp_w > 0.0 && vp_h > 0.0 {
      let (vp_local, _) = f.world_with(vp_id, identity(), overrides)
      let vp_world = content_transform.concat(vp_local)
      let vp_det = vp_world.a * vp_world.d - vp_world.b * vp_world.c
      if vp_det.is_finite() && vp_det.abs() >= 1.0e-12 {
        let vp_p = vp_world.invert_or_identity().apply(world_pt)
        let clamped_x = vp_p.x.clamp(min=0.0, max=vp_w)
        let clamped_y = vp_p.y.clamp(min=0.0, max=vp_h)
        mapped_world = vp_world.apply(pt(clamped_x, clamped_y))
      }
    }
  }
  let (local_world, _) = f.world_with(id, identity(), overrides)
  let draw_transform = content_transform.concat(local_world)
  let det = draw_transform.a * draw_transform.d -
    draw_transform.b * draw_transform.c
  if !det.is_finite() || det.abs() < 1.0e-12 {
    return None
  }
  let local_p = draw_transform.invert_or_identity().apply(mapped_world)
  let (align_w, align_h) = f.text_input_align_box(id, layout)
  Some((local_p, align_w, align_h))
}

///|
/// Hit-test a `TextInput` (569) in root artboard coordinates, mirroring
/// `TextInput::hitTestPoint`: when hosted inside a `ScrollConstraint` viewport,
/// the entire viewport takes presses (including empty space past the hugging
/// text container); otherwise uses the input's own box. Honors clipping masks
/// and `ClippingShape` ancestors in both cases.
fn Frame::hit_text_input(
  f : Frame,
  id : Int32,
  content_transform : Matrix,
  effective_masks : Array[ClipPath],
  overrides : Map[Int32, Matrix],
  layout : LayoutSolution,
  world_pt : Point,
) -> (Point, Double, Double)? {
  match f.text_input_field_viewport(id) {
    Some(vp_id) => {
      let vp_layout_masks = f.layout_masks(
        vp_id, content_transform, effective_masks, overrides, layout,
      )
      let masks = f.ancestor_masks(
        id, content_transform, vp_layout_masks, overrides,
      )
      if !point_in_masks(world_pt, masks) {
        return None
      }
      let (vp_w, vp_h) = match layout.boxes.get(vp_id) {
        Some((_, _, w, h)) => (w, h)
        None => (f.num(vp_id, 7, 0.0), f.num(vp_id, 8, 0.0))
      }
      if vp_w <= 0.0 || vp_h <= 0.0 {
        return None
      }
      let (vp_local, _) = f.world_with(vp_id, identity(), overrides)
      let vp_world = content_transform.concat(vp_local)
      let vp_det = vp_world.a * vp_world.d - vp_world.b * vp_world.c
      if !vp_det.is_finite() || vp_det.abs() < 1.0e-12 {
        return None
      }
      if f.num(vp_id, 196, 0.0) != 0.0 {
        let contour = layout_box_contour(f, vp_id, vp_w, vp_h, vp_world)
        if !point_in_contours(world_pt, [contour], false) {
          return None
        }
      } else {
        let vp_p = vp_world.invert_or_identity().apply(world_pt)
        if vp_p.x < 0.0 || vp_p.x > vp_w || vp_p.y < 0.0 || vp_p.y > vp_h {
          return None
        }
      }
      f.text_input_world_to_local(
        id, content_transform, overrides, layout, world_pt, false,
      )
    }
    None => {
      let own_layout_masks = f.layout_masks(
        id, content_transform, effective_masks, overrides, layout,
      )
      let masks = f.ancestor_masks(
        id, content_transform, own_layout_masks, overrides,
      )
      if !point_in_masks(world_pt, masks) {
        return None
      }
      let (local_world, _) = f.world_with(id, identity(), overrides)
      let draw_transform = content_transform.concat(local_world)
      let det = draw_transform.a * draw_transform.d -
        draw_transform.b * draw_transform.c
      if !det.is_finite() || det.abs() < 1.0e-12 {
        return None
      }
      let local_p = draw_transform.invert_or_identity().apply(world_pt)
      let (bw, bh) = f.text_input_box(id, layout)
      if bw <= 0.0 || bh <= 0.0 {
        return None
      }
      if local_p.x >= 0.0 &&
        local_p.x <= bw &&
        local_p.y >= 0.0 &&
        local_p.y <= bh {
        let (align_w, align_h) = f.text_input_align_box(id, layout)
        Some((local_p, align_w, align_h))
      } else {
        None
      }
    }
  }
}
