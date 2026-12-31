///|
fn layout_check_participant_fields(obj : @rive.RivObject) -> Unit raise {
  for key, value in obj.props {
    match key {
      4 =>
        match value {
          @rive.Text(s) if s.length() <= 4096 => ()
          _ => fail("invalid layout participant property")
        }
      5 =>
        match value {
          @rive.Uint(_) => ()
          _ => fail("invalid layout participant property")
        }
      451 =>
        match value {
          @rive.Flag(_) => ()
          _ => fail("invalid layout participant property")
        }
      500 | 501 | 502 | 503 | 1057 | 1058 | 1066 | 1067 =>
        match value {
          @rive.Float32(v) if v.is_finite() && v.abs() <= 1000000.0 => ()
          _ => fail("invalid layout participant property")
        }
      596 =>
        match value {
          @rive.Uint(v) if v <= 1U => ()
          _ => fail("invalid layout participant property")
        }
      1046 =>
        match value {
          @rive.Uint(v) if v <= 9U => ()
          _ => fail("invalid layout participant property")
        }
      655 | 656 =>
        match value {
          @rive.Uint(v) if v <= 2U => ()
          _ => fail("invalid layout participant property")
        }
      607 | 608 | 627 | 628 | 629 | 630 =>
        match value {
          @rive.Uint(v) if v <= 3U => ()
          _ => fail("invalid layout participant property")
        }
      _ => fail("unsupported layout participant property")
    }
  }
}

///|
fn layout_check_group_fields(obj : @rive.RivObject) -> Unit raise {
  for key, value in obj.props {
    match key {
      4 =>
        match value {
          @rive.Text(s) if s.length() <= 4096 => ()
          _ => fail("unsupported layout child")
        }
      5 =>
        match value {
          @rive.Uint(_) => ()
          _ => fail("unsupported layout child")
        }
      _ => fail("unsupported layout child")
    }
  }
}

///|
fn layout_check_solo_fields(obj : @rive.RivObject) -> Unit raise {
  for key, value in obj.props {
    match key {
      4 =>
        match value {
          @rive.Text(s) if s.length() <= 4096 => ()
          _ => fail("unsupported layout child")
        }
      5 | 296 =>
        match value {
          @rive.Uint(_) => ()
          _ => fail("unsupported layout child")
        }
      _ => fail("unsupported layout child")
    }
  }
}

///|
fn layout_check_interpolator_fields(obj : @rive.RivObject) -> Unit raise {
  let kind = obj.kind
  for key, value in obj.props {
    match key {
      5 =>
        match value {
          @rive.Uint(0U) => ()
          _ => fail("unsupported layout interpolator")
        }
      63 | 64 | 65 | 66 =>
        if kind is (28 | 138) {
          match value {
            @rive.Float32(v) if v.is_finite() && v.abs() <= 1000000.0 => ()
            _ => fail("unsupported layout interpolator")
          }
        } else {
          fail("unsupported layout interpolator")
        }
      405 =>
        if kind == 174 {
          match value {
            @rive.Uint(v) if v <= 2U => ()
            _ => fail("unsupported layout interpolator")
          }
        } else {
          fail("unsupported layout interpolator")
        }
      406 | 407 =>
        if kind == 174 {
          match value {
            @rive.Float32(v) if v.is_finite() && v >= 0.0 && v <= 1000000.0 =>
              ()
            _ => fail("unsupported layout interpolator")
          }
        } else {
          fail("unsupported layout interpolator")
        }
      _ => fail("unsupported layout interpolator")
    }
  }
}

///|
fn layout_check_style_interpolator(
  objects : Array[@rive.RivObject],
  start : Int32,
  comp_len : Int32,
  slot : Int32,
  refs : Array[Bool],
) -> Unit raise {
  let obj = objects[start + slot]
  match obj.get(591) {
    None => ()
    Some(@rive.Uint(v)) if v == 0xFFFF_FFFFU => ()
    Some(@rive.Uint(v)) if v > 0U &&
      v <= 8192U &&
      v.reinterpret_as_int() < comp_len => {
      let target = v.reinterpret_as_int()
      guard objects[start + target].kind is (28 | 138 | 174) else {
        fail("invalid layout style interpolator")
      }
      refs[target] = true
    }
    Some(@rive.Uint(_)) => fail("invalid layout style interpolator")
    Some(_) => fail("unsupported layout style value")
  }
}

///|
fn layout_closest_box(
  objects : Array[@rive.RivObject],
  start : Int32,
  parent_of : Array[Int32],
  slot : Int32,
) -> Int32 {
  let mut at = slot
  let mut steps = 0
  while at > 0 && steps < 8192 {
    let kind = objects[start + at].kind
    if kind == 409 {
      return at
    }
    if kind is (2 | 147) {
      at = parent_of[at]
      steps += 1
    } else {
      return 0
    }
  }
  0
}

///|
fn layout_check_solo_active(
  objects : Array[@rive.RivObject],
  start : Int32,
  slot : Int32,
  comp_len : Int32,
  parent_of : Array[Int32],
) -> Unit raise {
  match objects[start + slot].get(296) {
    Some(@rive.Uint(v)) if v > 0U &&
      v <= 8192U &&
      v.reinterpret_as_int() < comp_len => {
      let active = v.reinterpret_as_int()
      guard active > slot &&
        parent_of[active] == slot &&
        objects[start + active].kind == 3 else {
        fail("invalid layout Solo active option")
      }
    }
    _ => fail("invalid layout Solo active option")
  }
}

///|
fn layout_check_grid_tracks(
  objects : Array[@rive.RivObject],
  start : Int32,
  comp_len : Int32,
  parent_of : Array[Int32],
  box_types : Array[Int32],
) -> Array[Int32] raise {
  let track_counts : Map[(Int32, Int32), Int32] = Map([])
  let grid_tracks = Array::makei(comp_len, fn(_) { 0 })
  for slot in 1..<comp_len {
    let obj = objects[start + slot]
    if obj.kind != 1058 {
      continue
    }
    let owner = parent_of[slot]
    guard owner > 0 && owner < slot && owner < comp_len else {
      fail("invalid layout grid track owner")
    }
    guard objects[start + owner].kind == 409 else {
      fail("invalid layout grid track owner")
    }
    guard box_types[owner] == 1 else { fail("invalid layout grid track owner") }
    let collection = match obj.get(1061) {
      None => 0
      Some(@rive.Uint(v)) if v <= 3U => v.reinterpret_as_int()
      _ => fail("invalid layout grid track")
    }
    match obj.get(1062) {
      None => ()
      Some(@rive.Uint(v)) if v <= 3U => ()
      _ => fail("invalid layout grid track")
    }
    match obj.get(1063) {
      None => ()
      Some(@rive.Float32(v)) if v.is_finite() && v >= 0.0 && v <= 1000000.0 =>
        ()
      _ => fail("invalid layout grid track")
    }
    match (obj.get(1064), obj.get(1065)) {
      (None, None) => ()
      (Some(@rive.Uint(kind)), Some(@rive.Float32(value))) if kind >= 1U &&
        kind <= 4U &&
        value.is_finite() &&
        value >= 0.0 &&
        value <= 1000000.0 => ()
      _ => fail("invalid layout grid track")
    }
    let key = (owner, collection)
    let count = track_counts.get(key).unwrap_or(0) + 1
    guard count <= MAX_LAYOUT_TRACKS else {
      fail("layout grid track limit exceeded")
    }
    track_counts[key] = count
    grid_tracks[owner] += 1
  }
  for slot in 1..<comp_len {
    if box_types[slot] == 1 {
      guard grid_tracks[slot] > 0 else { fail("invalid layout grid tracks") }
    }
  }
  grid_tracks
}

///|
fn layout_check_grid_placements(
  objects : Array[@rive.RivObject],
  start : Int32,
  comp_len : Int32,
  parent_of : Array[Int32],
  box_types : Array[Int32],
  participant_of : Array[Int32],
) -> Unit raise {
  let placements = Array::makei(comp_len, fn(_) { 0 })
  for slot in 1..<comp_len {
    let obj = objects[start + slot]
    if obj.kind != 1068 {
      continue
    }
    let owner = parent_of[slot]
    guard owner > 0 && owner < slot && owner < comp_len else {
      fail("invalid layout grid placement")
    }
    let owner_kind = objects[start + owner].kind
    if owner_kind == 409 {
      let grand = parent_of[owner]
      guard grand > 0 && grand < owner else {
        fail("invalid layout grid placement")
      }
      guard objects[start + grand].kind == 409 else {
        fail("invalid layout grid placement")
      }
      guard box_types[grand] == 1 else { fail("invalid layout grid placement") }
    } else if owner_kind == 3 {
      guard participant_of[owner] != 0 else {
        fail("invalid layout grid placement")
      }
      let grid = layout_closest_box(objects, start, parent_of, parent_of[owner])
      guard grid > 0 && grid < owner && box_types[grid] == 1 else {
        fail("invalid layout grid placement")
      }
    } else {
      fail("invalid layout grid placement")
    }
    guard placements[owner] == 0 else {
      fail("duplicate layout grid placement")
    }
    placements[owner] += 1
    let mut explicit = false
    for key, value in obj.props {
      match key {
        5 => ()
        1047 | 1048 =>
          match value {
            @rive.Uint(u) => {
              explicit = true
              let line = layout_zigzag_decode(u)
              if line < -MAX_LAYOUT_LINE || line > MAX_LAYOUT_LINE {
                fail("invalid layout grid placement")
              }
            }
            _ => fail("invalid layout grid placement")
          }
        1049 | 1050 =>
          match value {
            @rive.Uint(v) if v >= 1U && v <= MAX_LAYOUT_SPAN => explicit = true
            _ => fail("invalid layout grid placement")
          }
        _ => fail("invalid layout grid placement")
      }
    }
    guard explicit else { fail("invalid layout grid placement") }
  }
}

///|
/// Why: a layout clip ends when the SDK leaves its drawable subtree. A
/// later sibling's descendants cannot re-enter the same clip.
fn layout_check_drawable_order(
  objects : Array[@rive.RivObject],
  start : Int32,
  comp_len : Int32,
  parent_of : Array[Int32],
) -> Unit raise {
  let structural : Array[Int32] = []
  for slot in 1..<comp_len {
    let kind = objects[start + slot].kind
    if kind is (409 | 3 | 2 | 147) {
      structural.push(slot)
    }
  }
  let children : Array[Array[Int32]] = Array::makei(comp_len, fn(_) { [] })
  let roots : Array[Int32] = []
  for slot in structural {
    let parent = parent_of[slot]
    if parent == 0 {
      roots.push(slot)
    } else {
      children[parent].push(slot)
    }
  }
  let stack : Array[Int32] = []
  for i = roots.length() - 1; i >= 0; i = i - 1 {
    stack.push(roots[i])
  }
  let order : Array[Int32] = []
  while stack.length() > 0 {
    match stack.pop() {
      Some(node) => {
        order.push(node)
        let kids = children[node]
        for i = kids.length() - 1; i >= 0; i = i - 1 {
          stack.push(kids[i])
        }
      }
      None => ()
    }
  }
  guard order.length() == structural.length() else {
    fail("invalid layout drawable order")
  }
  for i = 0; i < structural.length(); i = i + 1 {
    guard order[i] == structural[i] else {
      fail("disjoint layout drawable order")
    }
  }
}

///|
fn layout_style_has_intrinsic(obj : @rive.RivObject) -> Bool {
  obj.get(606) is Some(@rive.Flag(true)) ||
  obj.get(655) is Some(@rive.Uint(2U)) ||
  obj.get(656) is Some(@rive.Uint(2U)) ||
  obj.get(451) is Some(@rive.Flag(true)) ||
  [500, 501, 502, 503].any(key => obj.get(key) is Some(@rive.Float32(_)))
}
