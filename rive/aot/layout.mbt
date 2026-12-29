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
fn check_artboard_styles(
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
/// Why: static fixed layout is limited to single-board vector scenes without
/// tracks, rigs or nested hosts; existing enum and string-control paths keep
/// their own validation.
fn check_root_styles(source : @rive.RivFile, has_layout : Bool) -> Unit raise {
  let objects = source.objects
  let starts = board_starts(objects)
  if has_layout {
    guard starts.length() == 1 else {
      fail("layout requires a single artboard")
    }
    for obj in objects {
      if constraint_track_kind(obj.kind) {
        fail("unsupported animated layout scene")
      }
      if obj.kind is (40 | 41 | 43 | 44 | 45 | 46 | 92 | 96) {
        fail("unsupported layout scene feature " + @rive.type_name(obj.kind))
      }
    }
  }
  for bi, start in starts {
    let (_, stop) = board_bounds(starts, bi, objects.length())
    check_artboard_styles(objects, start, stop, has_layout)
  }
}
