///|
fn check_layout_style_units(obj : @rive.RivObject) -> Unit raise {
  for key in [613, 614, 615, 616, 617, 618, 619, 620, 625, 626] {
    match obj.get(key) {
      None => ()
      Some(@rive.Uint(v)) if v == 0U || v == 1U => ()
      _ => fail("unsupported layout style units")
    }
  }
}

///|
/// Why: fixed layout boxes accept static root layout options within the
/// player's layout enums; callers only receive these keys when fixed layout
/// is present.
fn check_layout_root_style(obj : @rive.RivObject) -> Unit raise {
  match obj.get(498) {
    None => ()
    Some(@rive.Float32(v)) if v.is_finite() && v >= 0.0 => ()
    _ => fail("unsupported layout style value")
  }
  match obj.get(598) {
    None => ()
    Some(@rive.Uint(v)) if v <= 3U => ()
    _ => fail("unsupported layout style value")
  }
  match obj.get(604) {
    None => ()
    Some(@rive.Uint(v)) if v <= 2U => ()
    _ => fail("unsupported layout style value")
  }
  match obj.get(632) {
    None => ()
    Some(@rive.Uint(v)) if v <= 11U => ()
    _ => fail("unsupported layout style value")
  }
}

///|
/// Why: a layout style belongs either to its artboard root or to one owned
/// LayoutComponent. Every style and box, including unselected boards, pairs
/// uniquely; fixed boxes sit directly under the board and hold painted shapes.
fn check_legacy_layout_styles(
  objects : Array[@rive.RivObject],
  start : Int32,
  stop : Int32,
  allow_layout : Bool,
) -> Unit raise {
  let style_index : Int32 = match objects[start].get(494) {
    None => -1
    Some(@rive.Uint(v)) => {
      guard v <= 8192U else { fail("invalid layout style reference") }
      let target = start + v.reinterpret_as_int()
      guard target > start && target < stop && objects[target].kind == 420 else {
        fail("invalid layout style reference")
      }
      target
    }
    Some(_) => fail("invalid layout style reference")
  }
  if !allow_layout {
    let mut in_animations = false
    for i = start + 1; i < stop; i = i + 1 {
      let obj = objects[i]
      if obj.kind is (31 | 53) {
        in_animations = true
      } else if obj.kind == 420 {
        guard !in_animations else { fail("misplaced layout style") }
        guard style_index == i else { fail("unmatched layout style") }
        guard obj.get(5) is Some(@rive.Uint(0U)) else {
          fail("unsupported layout style parent")
        }
        check_layout_style_units(obj)
      }
    }
    return
  }
  let mut comp_stop = stop
  for i = start + 1; i < stop; i = i + 1 {
    if objects[i].kind is (31 | 53) {
      comp_stop = i
      break
    }
  }
  let comp_len = comp_stop - start
  let shape_children = Array::makei(comp_len, fn(_) { 0 })
  let painted = Array::makei(comp_len, fn(_) { false })
  let has_path = Array::makei(comp_len, fn(_) { false })
  let mut has_box = false
  for i = start + 1; i < comp_stop; i = i + 1 {
    let child = objects[i]
    if child.kind == 409 {
      has_box = true
    }
    let parent = component_parent_id(child, comp_len)
    if parent > 0 {
      let parent_obj = objects[start + parent]
      if parent_obj.kind == 409 {
        if child.kind == 420 {
          ()
        } else if child.kind == 3 {
          shape_children[parent] += 1
        } else {
          fail("unsupported layout child")
        }
      } else if parent_obj.kind == 3 {
        let grand = component_parent_id(parent_obj, comp_len)
        if grand > 0 && objects[start + grand].kind == 409 {
          if child.kind is (20 | 24) {
            painted[grand] = true
          } else if child.kind is (4 | 7 | 8 | 16 | 51 | 52) {
            has_path[grand] = true
          }
        }
      }
    }
  }
  guard !has_box || style_index >= 0 else { fail("missing layout style") }
  for i = start + 1; i < comp_stop; i = i + 1 {
    let obj = objects[i]
    if obj.kind == 420 {
      check_layout_style_units(obj)
      if style_index == i {
        guard obj.get(5) is Some(@rive.Uint(0U)) else {
          fail("unsupported layout style parent")
        }
        check_layout_root_style(obj)
      } else {
        let style_record = i - start
        let parent_local = match obj.get(5) {
          Some(@rive.Uint(v)) if v > 0U && v <= 8192U => v.reinterpret_as_int()
          Some(@rive.Uint(0U)) => fail("unmatched layout style")
          _ => fail("unsupported layout style parent")
        }
        guard parent_local < comp_len else {
          fail("unsupported layout style parent")
        }
        let owner = start + parent_local
        guard objects[owner].kind == 409 else {
          fail("unsupported layout style parent")
        }
        match objects[owner].get(494) {
          Some(@rive.Uint(v)) if v.reinterpret_as_int() == style_record => ()
          _ => fail("unmatched layout style")
        }
        for key in [498, 598, 604, 632] {
          guard obj.get(key) is None else {
            fail("unsupported layout style property")
          }
        }
      }
    }
  }
  for i = start + 1; i < comp_stop; i = i + 1 {
    let obj = objects[i]
    if obj.kind != 409 {
      continue
    }
    let box_record = i - start
    match obj.get(5) {
      Some(@rive.Uint(0U)) => ()
      _ => fail("unsupported layout parent")
    }
    for key in [7, 8] {
      match obj.get(key) {
        Some(@rive.Float32(v)) if v.is_finite() && v > 0.0 => ()
        _ => fail("invalid layout dimensions")
      }
    }
    let style_local = match obj.get(494) {
      Some(@rive.Uint(v)) if v > 0U &&
        v <= 8192U &&
        v.reinterpret_as_int() < comp_len => v.reinterpret_as_int()
      _ => fail("invalid layout style reference")
    }
    let style_target = start + style_local
    guard objects[style_target].kind == 420 else {
      fail("invalid layout style reference")
    }
    match objects[style_target].get(5) {
      Some(@rive.Uint(v)) if v.reinterpret_as_int() == box_record => ()
      _ => fail("invalid layout style reference")
    }
    guard shape_children[box_record] > 0 else { fail("empty layout box") }
    guard has_path[box_record] else { fail("empty layout box") }
    guard painted[box_record] else { fail("unpainted layout box") }
  }
  for i = comp_stop; i < stop; i = i + 1 {
    if objects[i].kind == 420 {
      fail("misplaced layout style")
    }
    if objects[i].kind == 409 {
      fail("misplaced layout component")
    }
  }
}

///|
/// Why: fixed layout accepts independent layout-only boards and validated
/// nested/grid/stack/flex geometry; ordinary single-board fixed boxes keep
/// their earlier strict checks, while mixed and unsupported scenes refuse.
fn check_root_styles(source : @rive.RivFile, has_layout : Bool) -> Unit raise {
  let objects = source.objects
  let starts = board_starts(objects)
  if has_layout {
    let mut layout_boards = 0
    for bi, start in starts {
      let (_, stop) = board_bounds(starts, bi, objects.length())
      for j = start + 1; j < stop; j = j + 1 {
        if objects[j].kind == 409 {
          layout_boards += 1
          break
        }
      }
    }
    guard starts.length() > 0 && layout_boards == starts.length() else {
      fail("layout requires a single artboard")
    }
    for obj in objects {
      if (constraint_track_kind(obj.kind) && !(obj.kind is (28 | 138 | 174))) ||
        obj.kind is (29 | 50 | 142 | 170 | 175) {
        fail("unsupported animated layout scene")
      }
      if obj.kind is (40 | 41 | 43 | 44 | 45 | 46 | 92 | 96) ||
        text_component_kind(obj.kind) {
        fail("unsupported layout scene feature " + @rive.type_name(obj.kind))
      }
    }
  }
  for bi, start in starts {
    let (_, stop) = board_bounds(starts, bi, objects.length())
    if !has_layout {
      check_legacy_layout_styles(objects, start, stop, false)
    } else if layout_board_extended(objects, start, stop) {
      check_extended_layout_board(objects, start, stop)
    } else {
      check_legacy_layout_styles(objects, start, stop, true)
    }
  }
}

///|
fn layout_comp_stop(
  objects : Array[@rive.RivObject],
  start : Int32,
  stop : Int32,
) -> Int32 {
  for i = start + 1; i < stop; i = i + 1 {
    if objects[i].kind is (31 | 53) {
      return i
    }
  }
  stop
}

///|
fn layout_board_extended(
  objects : Array[@rive.RivObject],
  start : Int32,
  stop : Int32,
) -> Bool {
  let comp_stop = layout_comp_stop(objects, start, stop)
  let comp_len = comp_stop - start
  for i = start + 1; i < comp_stop; i = i + 1 {
    let obj = objects[i]
    let kind = obj.kind
    if kind is (1058 | 1068 | 1066 | 2 | 147) {
      return true
    }
    if kind == 409 {
      if component_parent_id(obj, comp_len) != 0 {
        return true
      }
      for key, _ in obj.props {
        if !(key is (4 | 5 | 7 | 8 | 494)) {
          return true
        }
      }
    }
    if kind == 420 {
      for key, _ in obj.props {
        if !(key
          is (5
          | 498
          | 598
          | 604
          | 613
          | 614
          | 615
          | 616
          | 617
          | 618
          | 619
          | 620
          | 625
          | 626
          | 632)) {
          return true
        }
      }
    }
    if kind is (20 | 24) {
      let parent = component_parent_id(obj, comp_len)
      if parent > 0 && parent < comp_len && objects[start + parent].kind == 409 {
        return true
      }
    }
  }
  for i = start + 1; i < stop; i = i + 1 {
    if objects[i].kind is (28 | 138 | 174) {
      return true
    }
  }
  false
}

///|
const MAX_LAYOUT_LINE : Int32 = 256

///|
const MAX_LAYOUT_TRACKS : Int32 = 256

///|
const MAX_LAYOUT_SPAN : UInt32 = 64U

///|
fn layout_zigzag_decode(u : UInt32) -> Int32 {
  let half = (u >> 1).reinterpret_as_int()
  if (u & 1U) != 0U {
    -(half + 1)
  } else {
    half
  }
}

///|
fn layout_box_style_local(
  obj : @rive.RivObject,
  comp_len : Int32,
) -> Int32 raise {
  match obj.get(494) {
    Some(@rive.Uint(v)) if v > 0U &&
      v <= 8192U &&
      v.reinterpret_as_int() < comp_len => v.reinterpret_as_int()
    _ => fail("invalid layout style reference")
  }
}

///|
fn layout_check_box_fields(
  obj : @rive.RivObject,
  objects : Array[@rive.RivObject],
  start : Int32,
  slot : Int32,
  parent : Int32,
) -> Unit raise {
  guard parent == 0 ||
    (parent > 0 && parent < slot && objects[start + parent].kind == 409) else {
    fail("unsupported layout parent")
  }
  for key, value in obj.props {
    match key {
      4 =>
        match value {
          @rive.Text(s) if s.length() <= 4096 => ()
          _ => fail("invalid layout property")
        }
      5 => ()
      7 | 8 =>
        match value {
          @rive.Float32(v) if v.is_finite() && v > 0.0 && v.abs() <= 1000000.0 =>
            ()
          _ => fail("invalid layout dimensions")
        }
      13 | 14 =>
        match value {
          @rive.Float32(v) if v.is_finite() && v.abs() <= 1000000.0 => ()
          _ => fail("invalid layout transform")
        }
      196 =>
        match value {
          @rive.Flag(_) => ()
          _ => fail("invalid layout clip")
        }
      494 =>
        match value {
          @rive.Uint(_) => ()
          _ => fail("invalid layout style reference")
        }
      _ => fail("unsupported layout property")
    }
  }
}

///|
fn layout_check_style_fields(obj : @rive.RivObject) -> Unit raise {
  for key, value in obj.props {
    match key {
      5 =>
        match value {
          @rive.Uint(_) => ()
          _ => fail("unsupported layout style parent")
        }
      498 | 499 | 508 | 509 | 510 | 511 | 512 | 513 | 514 | 515 =>
        match value {
          @rive.Float32(v) if v.is_finite() && v.abs() <= 1000000.0 => ()
          _ => fail("unsupported layout style value")
        }
      598 =>
        match value {
          @rive.Uint(v) if v <= 3U => ()
          _ => fail("unsupported layout style value")
        }
      604 =>
        match value {
          @rive.Uint(v) if v <= 2U => ()
          _ => fail("unsupported layout style value")
        }
      606 =>
        match value {
          @rive.Flag(_) => ()
          _ => fail("unsupported layout style value")
        }
      607 | 608 =>
        match value {
          @rive.Uint(v) if v <= 3U => ()
          _ => fail("unsupported layout style value")
        }
      613 | 614 | 615 | 616 | 617 | 618 | 619 | 620 | 625 | 626 =>
        match value {
          @rive.Uint(v) if v <= 2U => ()
          _ => fail("unsupported layout style units")
        }
      632 =>
        match value {
          @rive.Uint(v) if v <= 11U => ()
          _ => fail("unsupported layout style value")
        }
      451 =>
        match value {
          @rive.Flag(_) => ()
          _ => fail("unsupported layout style value")
        }
      500 | 501 | 502 | 503 =>
        match value {
          @rive.Float32(v) if v.is_finite() && v.abs() <= 1000000.0 => ()
          _ => fail("unsupported layout style value")
        }
      589 =>
        match value {
          @rive.Uint(v) if v <= 2U => ()
          _ => fail("unsupported layout style value")
        }
      590 =>
        match value {
          @rive.Uint(v) if v <= 3U => ()
          _ => fail("unsupported layout style value")
        }
      591 =>
        match value {
          @rive.Uint(_) => ()
          _ => fail("unsupported layout style value")
        }
      592 =>
        match value {
          @rive.Float32(v) if v.is_finite() && v >= 0.0 && v <= 1000000.0 => ()
          _ => fail("unsupported layout style value")
        }
      627 | 628 | 629 | 630 =>
        match value {
          @rive.Uint(v) if v <= 3U => ()
          _ => fail("unsupported layout style value")
        }
      655 | 656 =>
        match value {
          @rive.Uint(v) if v <= 2U => ()
          _ => fail("unsupported layout style value")
        }
      1059 =>
        match value {
          @rive.Uint(v) if v <= 2U => ()
          _ => fail("unsupported layout style value")
        }
      _ => fail("unsupported layout style property")
    }
  }
}

///|
fn check_extended_layout_board(
  objects : Array[@rive.RivObject],
  start : Int32,
  stop : Int32,
) -> Unit raise {
  let comp_stop = layout_comp_stop(objects, start, stop)
  let comp_len = comp_stop - start
  let artboard_style : Int32 = match objects[start].get(494) {
    None => -1
    Some(@rive.Uint(v)) if v > 0U &&
      v <= 8192U &&
      v.reinterpret_as_int() < comp_len => {
      let slot = v.reinterpret_as_int()
      if objects[start + slot].kind != 420 {
        fail("invalid layout style reference")
      }
      slot
    }
    Some(_) => fail("invalid layout style reference")
  }
  let parent_of = Array::makei(comp_len, fn(_) { 0 })
  for slot in 1..<comp_len {
    let obj = objects[start + slot]
    parent_of[slot] = match obj.get(5) {
      None => 0
      Some(@rive.Uint(v)) if v <= 8192U && v.reinterpret_as_int() < comp_len =>
        v.reinterpret_as_int()
      _ => fail("invalid layout parent")
    }
  }
  let state = Array::makei(comp_len, fn(_) { 0 })
  state[0] = 2
  for slot in 1..<comp_len {
    if state[slot] != 0 {
      continue
    }
    let path : Array[Int32] = []
    let mut at = slot
    while at > 0 && state[at] == 0 {
      state[at] = 1
      path.push(at)
      at = parent_of[at]
    }
    if at > 0 && state[at] == 1 {
      fail("invalid layout parent cycle")
    }
    for node in path {
      state[node] = 2
    }
  }
  let box_styles = Array::makei(comp_len, fn(_) { -1 })
  for slot in 1..<comp_len {
    let obj = objects[start + slot]
    if obj.kind != 409 {
      continue
    }
    layout_check_box_fields(obj, objects, start, slot, parent_of[slot])
    let style_local = layout_box_style_local(obj, comp_len)
    if objects[start + style_local].kind != 420 {
      fail("invalid layout style reference")
    }
    box_styles[slot] = style_local
  }
  let interpolator_refs = Array::makei(comp_len, fn(_) { false })
  for slot in 1..<comp_len {
    let obj = objects[start + slot]
    if obj.kind != 420 {
      continue
    }
    layout_check_style_fields(obj)
    layout_check_style_interpolator(
      objects, start, comp_len, slot, interpolator_refs,
    )
    let owner = parent_of[slot]
    if slot == artboard_style {
      if owner != 0 {
        fail("unmatched layout style")
      }
    } else if owner == 0 {
      fail("unmatched layout style")
    } else {
      if owner >= comp_len || objects[start + owner].kind != 409 {
        fail("unsupported layout style parent")
      }
      match objects[start + owner].get(494) {
        Some(@rive.Uint(v)) if v.reinterpret_as_int() == slot => ()
        _ => fail("unmatched layout style")
      }
    }
  }
  for slot in 1..<comp_len {
    let style_local = box_styles[slot]
    if style_local < 0 {
      continue
    }
    match objects[start + style_local].get(5) {
      Some(@rive.Uint(v)) if v.reinterpret_as_int() == slot => ()
      _ => fail("unmatched layout style")
    }
  }
  let box_types = Array::makei(comp_len, fn(_) { -1 })
  for slot in 1..<comp_len {
    let style_local = box_styles[slot]
    if style_local < 0 {
      continue
    }
    box_types[slot] = match objects[start + style_local].get(1059) {
      None => 0
      Some(@rive.Uint(v)) if v <= 2U => v.reinterpret_as_int()
      _ => fail("unsupported layout style value")
    }
  }
  for slot in 1..<comp_len {
    let obj = objects[start + slot]
    if obj.kind == 2 {
      layout_check_group_fields(obj)
    } else if obj.kind == 147 {
      // Why: a Solo outside the layout tree still follows the ordinary Solo
      // restrictions, even when its artboard also has a fixed layout.
      guard layout_closest_box(objects, start, parent_of, parent_of[slot]) > 0 else {
        let conflict = if artboard_style > 0 { 420 } else { 409 }
        fail("unsupported Solo feature " + @rive.type_name(conflict))
      }
      layout_check_solo_fields(obj)
    } else if obj.kind == 1066 {
      layout_check_participant_fields(obj)
    } else if obj.kind is (28 | 138 | 174) {
      guard interpolator_refs[slot] else {
        fail("unsupported layout scene feature " + @rive.type_name(obj.kind))
      }
      layout_check_interpolator_fields(obj)
    }
  }
  let box_content = Array::makei(comp_len, fn(_) { false })
  let nested_boxes = Array::makei(comp_len, fn(_) { false })
  for slot in 1..<comp_len {
    if objects[start + slot].kind == 409 {
      let parent = parent_of[slot]
      if parent > 0 {
        nested_boxes[parent] = true
      }
    }
  }
  let participant_of = Array::makei(comp_len, fn(_) { 0 })
  let has_child = Array::makei(comp_len, fn(_) { false })
  let under_wrapper = Array::makei(comp_len, fn(_) { false })
  let has_path = Array::makei(comp_len, fn(_) { false })
  let has_paint = Array::makei(comp_len, fn(_) { false })
  let paint_sources = Array::makei(comp_len, fn(_) { 0 })
  let paint_kind = Array::makei(comp_len, fn(_) { -1 })
  for slot in 1..<comp_len {
    let kind = objects[start + slot].kind
    if kind is (409 | 420 | 28 | 138 | 174) {
      continue
    }
    let parent = parent_of[slot]
    if parent == 0 {
      guard kind is (20 | 24) else { fail("unsupported layout child") }
    } else if kind == 1066 {
      let parent_kind = objects[start + parent].kind
      guard parent_kind == 3 else { fail("invalid layout participant owner") }
      guard parent < slot else { fail("invalid layout parent") }
      guard participant_of[parent] == 0 else {
        fail("duplicate layout participant")
      }
      guard layout_closest_box(objects, start, parent_of, parent_of[parent]) > 0 else {
        fail("invalid layout participant owner")
      }
      participant_of[parent] = slot
      has_child[parent] = true
    } else {
      let parent_kind = objects[start + parent].kind
      if parent_kind == 409 {
        guard kind is (3 | 2 | 147 | 20 | 24 | 1058 | 1068) else {
          fail("unsupported layout child")
        }
        if kind is (3 | 2 | 147 | 1058 | 1068) && parent >= slot {
          fail("invalid layout parent")
        }
        if kind is (3 | 2 | 147 | 20 | 24) {
          box_content[parent] = true
        }
        has_child[parent] = true
      } else if parent_kind == 2 {
        guard kind is (3 | 2 | 147) else { fail("unsupported layout child") }
        guard parent < slot else { fail("invalid layout parent") }
        has_child[parent] = true
      } else if parent_kind == 147 {
        guard kind == 3 else { fail("unsupported layout child") }
        guard parent < slot else { fail("invalid layout parent") }
        under_wrapper[slot] = true
        has_child[parent] = true
      } else if parent_kind == 3 {
        guard kind is (4 | 7 | 8 | 16 | 20 | 24 | 51 | 52 | 1068) else {
          fail("unsupported layout child")
        }
        if kind == 1068 {
          guard parent < slot else { fail("invalid layout parent") }
        } else if kind is (20 | 24) {
          has_paint[parent] = true
        } else {
          has_path[parent] = true
        }
        has_child[parent] = true
      } else if parent_kind is (20 | 24) {
        guard kind is (17 | 18 | 22 | 47) else {
          fail("unsupported layout child")
        }
        if kind != 47 {
          paint_sources[parent] += 1
          paint_kind[parent] = kind
        }
      } else if parent_kind is (17 | 22) {
        guard kind == 19 else { fail("unsupported layout child") }
      } else if parent_kind is (4 | 7 | 8 | 16 | 51 | 52) {
        guard kind is (5 | 6 | 34 | 35) else {
          fail("unsupported layout child")
        }
      } else {
        fail("unsupported layout child")
      }
    }
  }
  for slot in 1..<comp_len {
    let kind = objects[start + slot].kind
    if kind is (2 | 147) {
      guard has_child[slot] else { fail("unsupported layout child") }
      if kind == 147 {
        layout_check_solo_active(objects, start, slot, comp_len, parent_of)
      }
    } else if kind == 3 {
      guard has_path[slot] else { fail("invalid layout shape") }
      if !has_paint[slot] && participant_of[slot] == 0 && !under_wrapper[slot] {
        let parent = parent_of[slot]
        guard parent > 0 &&
          objects[start + parent].kind == 409 &&
          box_styles[parent] >= 0 &&
          layout_style_has_intrinsic(objects[start + box_styles[parent]]) else {
          fail("invalid layout shape")
        }
      }
    } else if kind is (20 | 24) {
      guard paint_sources[slot] == 1 else { fail("invalid layout paint") }
      guard paint_kind[slot] is (17 | 18 | 22) else {
        fail("invalid layout paint")
      }
    }
  }
  let grid_tracks = layout_check_grid_tracks(
    objects, start, comp_len, parent_of, box_types,
  )
  for slot in 1..<comp_len {
    if objects[start + slot].kind == 409 && parent_of[slot] == 0 {
      guard box_content[slot] || nested_boxes[slot] || grid_tracks[slot] > 0 else {
        fail("empty layout box")
      }
    }
  }
  layout_check_grid_placements(
    objects, start, comp_len, parent_of, box_types, participant_of,
  )
  layout_check_drawable_order(objects, start, comp_len, parent_of)
  for i = comp_stop; i < stop; i = i + 1 {
    if objects[i].kind == 420 {
      fail("misplaced layout style")
    }
    if objects[i].kind is (409 | 1058 | 1068 | 28 | 138 | 174) {
      fail("misplaced layout component")
    }
  }
}
