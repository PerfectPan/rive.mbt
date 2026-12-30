///|
/// Why: only disconnected parent boards with understood host controllers and
/// local axis/selection references may be omitted from a child export.
fn parent_clip_lists(
  clips : Array[@rive.Clip],
  boards : Int32,
) -> Array[Array[@rive.Clip]] {
  let lists : Array[Array[@rive.Clip]] = Array::makei(boards, fn(_) { [] })
  for c in clips {
    if c.artboard >= 0 && c.artboard < boards {
      lists[c.artboard].push(c)
    }
  }
  lists
}

///|
fn parent_machine_counts(
  objects : Array[@rive.RivObject],
  starts : Array[Int32],
) -> Array[Int32] {
  let boards = starts.length()
  Array::makei(boards, fn(bi) {
    let (start, stop) = board_bounds(starts, bi, objects.length())
    let mut count = 0
    for j = start; j < stop; j = j + 1 {
      if objects[j].kind == 53 {
        count += 1
      }
    }
    count
  })
}

///|
/// Why: field access during the ordinary record scan is limited to boards
/// whose host edge enters the selected closure; structural proof runs later.
fn parent_candidates(
  objects : Array[@rive.RivObject],
  starts : Array[Int32],
  host_edges : Array[Array[Int32]],
  reachable : Array[Bool],
) -> Array[Bool] {
  let boards = starts.length()
  let out = Array::makei(boards, fn(_) { false })
  for bi in 0..<boards {
    if bi < reachable.length() && reachable[bi] {
      continue
    }
    let mut incoming = false
    if bi < host_edges.length() {
      for target in host_edges[bi] {
        if target >= 0 && target < reachable.length() && reachable[target] {
          incoming = true
          break
        }
      }
    }
    if !incoming {
      continue
    }
    let (start, stop) = board_bounds(starts, bi, objects.length())
    for j = start; j < stop; j = j + 1 {
      if objects[j].kind is (95 | 98 | 148) {
        out[bi] = true
        break
      }
    }
  }
  out
}

///|
fn validate_parent_boards(
  objects : Array[@rive.RivObject],
  starts : Array[Int32],
  clips : Array[@rive.Clip],
  candidates : Array[Bool],
) -> Array[Bool] raise {
  let boards = starts.length()
  let parent_boards = Array::makei(boards, fn(_) { false })
  let clip_lists = parent_clip_lists(clips, boards)
  let machine_counts = parent_machine_counts(objects, starts)
  for bi in 0..<boards {
    if bi >= candidates.length() || !candidates[bi] {
      continue
    }
    let (start, stop) = board_bounds(starts, bi, objects.length())
    let mut comp_stop = stop
    for j = start + 1; j < stop; j = j + 1 {
      if objects[j].kind is (31 | 53) {
        comp_stop = j
        break
      }
    }
    let n = comp_stop - start
    for j = comp_stop; j < stop; j = j + 1 {
      let kind = objects[j].kind
      if kind is (95 | 98) {
        fail("misplaced nested animation")
      }
      if kind == 148 {
        fail("misplaced joystick")
      }
    }
    let children : Array[Array[Int32]] = Array::makei(n, fn(_) { [] })
    for i in 1..<n {
      let parent = component_parent_id(objects[start + i], n)
      if parent > 0 && parent < n {
        children[parent].push(i)
      }
    }
    let controller_ok : Map[Int32, Bool] = Map([])
    let mut has_remap = false
    for i in 1..<n {
      let obj = objects[start + i]
      if obj.kind != 92 {
        continue
      }
      let target = match obj.get(197) {
        None => fail("unassigned nested artboard")
        Some(@rive.Uint(v)) if v == 0xFFFF_FFFFU =>
          fail("unassigned nested artboard")
        Some(@rive.Uint(v)) if v <= 8192U && v.reinterpret_as_int() < boards =>
          v.reinterpret_as_int()
        _ => fail("invalid nested artboard reference")
      }
      let direct = children[i]
      if direct.length() == 0 {
        fail("invalid nested animation")
      }
      if direct.length() > 1 {
        fail("multiple nested animations")
      }
      let ctrl_local = direct[0]
      if ctrl_local <= i {
        fail("invalid nested animation")
      }
      let ctrl = objects[start + ctrl_local]
      if ctrl.kind == 95 {
        if !children[ctrl_local].is_empty() {
          fail("unsupported nested controller child")
        }
        let machine_index = match ctrl.get(198) {
          Some(@rive.Uint(v)) if v <= 2147483647U => v.reinterpret_as_int()
          _ => fail("invalid nested state machine")
        }
        if machine_index < 0 || machine_index >= machine_counts[target] {
          fail("invalid nested state machine")
        }
        controller_ok[ctrl_local] = true
      } else if ctrl.kind == 98 {
        if !children[ctrl_local].is_empty() {
          fail("unsupported nested controller child")
        }
        let animation_index = match ctrl.get(198) {
          Some(@rive.Uint(v)) if v <= 2147483647U => v.reinterpret_as_int()
          _ => fail("invalid nested animation")
        }
        if animation_index < 0 || animation_index >= clip_lists[target].length() {
          fail("invalid nested animation")
        }
        match ctrl.get(202) {
          None => ()
          Some(@rive.Float32(v)) =>
            if !v.is_finite() {
              fail("invalid nested remap animation")
            }
          Some(_) => fail("invalid nested remap animation")
        }
        controller_ok[ctrl_local] = true
        has_remap = true
      } else {
        fail("unsupported nested host action \{ctrl.kind}")
      }
    }
    for i in 1..<n {
      let kind = objects[start + i].kind
      if kind is (95 | 98) && !controller_ok.contains(i) {
        fail("nested animation has no host")
      }
    }
    let solo_children : Map[Int32, Map[Int32, Bool]] = Map([])
    for i in 1..<n {
      let obj = objects[start + i]
      if obj.kind != 147 {
        continue
      }
      let parent = component_parent_id(obj, n)
      if parent != 0 || objects[start].kind != 1 {
        fail("invalid Solo parent")
      }
      if !solo_opacity_ok(obj) {
        fail("unsupported Solo opacity")
      }
      let active = match obj.get(296) {
        Some(@rive.Uint(v)) if v > 0U &&
          v <= 8192U &&
          v.reinterpret_as_int() < n => v.reinterpret_as_int()
        _ => fail("invalid Solo active option")
      }
      let direct = children[i]
      if direct.length() < 2 || direct.length() > 64 {
        fail("invalid Solo option count")
      }
      let options : Map[Int32, Bool] = Map([])
      for child in direct {
        if objects[start + child].kind != 92 {
          fail("unsupported Solo child")
        }
        options[child] = true
      }
      if !options.contains(active) {
        fail("invalid Solo active option")
      }
      solo_children[i] = options
    }
    for clip in clip_lists[bi] {
      for track in clip.tracks {
        if track.target < 0 || track.target >= n {
          fail("invalid animation track")
        }
        let target_kind = objects[start + track.target].kind
        if target_kind == 98 {
          if track.property != 202 {
            fail(
              "unsupported animated property \{track.property} on component \{track.target}",
            )
          }
          for key in track.keys {
            match key.value {
              @rive.Float32(v) =>
                if !v.is_finite() {
                  fail("invalid nested remap animation")
                }
              _ => fail("invalid nested remap animation")
            }
          }
        } else if target_kind == 147 {
          if track.property != 296 {
            fail(
              "unsupported animated property \{track.property} on component \{track.target}",
            )
          }
          let options = match solo_children.get(track.target) {
            Some(options) => options
            None => fail("invalid Solo option id")
          }
          guard clip.fps > 0 &&
            clip.start_frame == 0 &&
            clip.speed == 1.0 &&
            clip.end_frame > 0 else {
            fail("unsupported Solo timeline")
          }
          if track.keys.length() == 0 {
            fail("invalid Solo keyframe")
          }
          let mut previous = -1
          for key in track.keys {
            guard key.frame >= 0 &&
              key.frame <= clip.end_frame &&
              key.frame > previous else {
              fail("invalid Solo keyframe")
            }
            previous = key.frame
            let option = match key.value {
              @rive.Uint(v) if v > 0U && v <= 8192U => v.reinterpret_as_int()
              _ => fail("invalid Solo option id")
            }
            if !options.contains(option) {
              fail("invalid Solo option id")
            }
            if !(key.interpolation is @rive.Hold) || key.interpolator is Some(_) {
              fail("unsupported Solo key interpolation")
            }
          }
        } else if target_kind is (95 | 148) {
          fail(
            "unsupported animated property \{track.property} on component \{track.target}",
          )
        }
      }
    }
    let remap_clips = Array::makei(clip_lists[bi].length(), fn(ci) {
      let clip = clip_lists[bi][ci]
      let mut ok = clip.tracks.length() > 0
      for track in clip.tracks {
        if track.target < 0 ||
          track.target >= n ||
          objects[start + track.target].kind != 98 ||
          track.property != 202 {
          ok = false
        }
      }
      ok
    })
    for i in 1..<n {
      let obj = objects[start + i]
      if obj.kind != 148 {
        continue
      }
      let parent = component_parent_id(obj, n)
      if parent < 0 ||
        parent >= n ||
        !(objects[start + parent].kind is (1 | 2 | 3 | 40 | 41)) {
        fail("invalid joystick parent")
      }
      let mut axes = 0
      for axis in [301, 302] {
        match obj.get(axis) {
          None => ()
          Some(@rive.Uint(v)) => {
            if v > 8192U ||
              v.reinterpret_as_int() >= clip_lists[bi].length() ||
              !remap_clips[v.reinterpret_as_int()] {
              fail("invalid joystick axis")
            }
            axes += 1
          }
          _ => fail("invalid joystick axis")
        }
      }
      if axes == 0 {
        fail("invalid joystick axis")
      }
      if !has_remap {
        fail("joystick requires a nested remap animation")
      }
    }
    parent_boards[bi] = true
  }
  parent_boards
}
