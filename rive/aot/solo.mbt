///|
/// Why: only fixed nested Solo trees and one plain keyed Solo are supported.
/// Everything else keeps the previous explicit failure instead of inheriting
/// player features the AOT projection cannot reproduce.
fn solo_blocked_kind(kind : Int32) -> Bool {
  kind is (9 | 40 | 41 | 43 | 44 | 45 | 46) ||
  kind is (92 | 96) ||
  kind is (82 | 83 | 87 | 88 | 89 | 165) ||
  kind is (409 | 420) ||
  kind is (435 | 437 | 439 | 443 | 433 | 432 | 438 | 445) ||
  kind is (446 | 447 | 643) ||
  kind
  is (114 | 115 | 117 | 118 | 128 | 168 | 169 | 654 | 658 | 669 | 670 | 668) ||
  kind is (56 | 58 | 59 | 60 | 68 | 70 | 71 | 73 | 75 | 76 | 78 | 482)
}

///|
fn solo_opacity_ok(obj : @rive.RivObject) -> Bool {
  match obj.get(18) {
    None => true
    Some(value) =>
      match number_value(value) {
        Some(n) => n.is_finite() && n > 0.0
        None => false
      }
  }
}

///|
fn solo_positive_dim(obj : @rive.RivObject, key : Int32) -> Bool {
  match obj.get(key) {
    Some(value) =>
      match number_value(value) {
        Some(n) => n.is_finite() && n > 0.0
        None => false
      }
    None => false
  }
}

///|
priv struct SoloSpec {
  animated : Bool
  options : Array[Int32]
  keys : Array[(Int32, Int32)]
  fps : Double
  shape : Int32
  clip : Int32
}

///|
fn solo_path_mode(objects : Array[@rive.RivObject]) -> Bool {
  let starts = board_starts(objects)
  if starts.length() != 1 {
    return false
  }
  let start = starts[0]
  let stop = objects.length()
  let mut comp_stop = stop
  for i = start + 1; i < stop; i = i + 1 {
    if objects[i].kind is (31 | 53) {
      comp_stop = i
      break
    }
  }
  let comp_len = comp_stop - start
  for i = start + 1; i < comp_stop; i = i + 1 {
    if objects[i].kind is (4 | 7) {
      let parent = component_parent_id(objects[i], comp_len)
      if parent > 0 && objects[start + parent].kind == 147 {
        return true
      }
    }
  }
  false
}

///|
fn validate_solos(
  source : @rive.RivFile,
  clips : Array[@rive.Clip],
) -> SoloSpec? raise {
  let objects = source.objects
  if !objects.any(obj => obj.kind == 147) {
    return None
  }
  if solo_path_mode(objects) {
    return Some(validate_path_solo(source, clips))
  }
  for obj in objects {
    if solo_blocked_kind(obj.kind) {
      fail("unsupported Solo feature " + @rive.type_name(obj.kind))
    }
    if obj.get(23) is Some(@rive.Uint(v)) && v != 3U {
      fail("unsupported Solo blend")
    }
    if obj.get(747) is Some(_) {
      fail("unsupported Solo blend")
    }
  }
  let starts = board_starts(objects)
  guard starts.length() == 1 else { fail("Solo requires a single artboard") }
  guard clips.length() <= 1 else { fail("unsupported Solo timelines") }
  let start = starts[0]
  let stop = objects.length()
  let mut comp_stop = stop
  for i = start + 1; i < stop; i = i + 1 {
    if objects[i].kind is (31 | 53) {
      comp_stop = i
      break
    }
  }
  let comp_len = comp_stop - start
  let children : Array[Array[Int32]] = Array::makei(comp_len, fn(_) { [] })
  for i = start + 1; i < comp_stop; i = i + 1 {
    let child = objects[i]
    let parent = component_parent_id(child, comp_len)
    if parent >= 0 && parent < comp_len {
      children[parent].push(i - start)
    }
  }
  let solo_options : Map[Int32, Array[Int32]] = Map([])
  let solo_parents : Map[Int32, Int32] = Map([])
  let mut solo_count = 0
  for i = start + 1; i < comp_stop; i = i + 1 {
    let obj = objects[i]
    if obj.kind != 147 {
      continue
    }
    let solo_id = i - start
    solo_count += 1
    guard solo_opacity_ok(obj) else { fail("unsupported Solo opacity") }
    let parent = match obj.get(5) {
      Some(@rive.Uint(v)) if v <= 8192U && v.reinterpret_as_int() < comp_len =>
        v.reinterpret_as_int()
      _ => fail("invalid Solo parent")
    }
    if parent > 0 {
      guard objects[start + parent].kind == 3 else {
        fail("invalid Solo parent")
      }
      let grand = component_parent_id(objects[start + parent], comp_len)
      guard grand >= 0 && objects[start + grand].kind == 147 else {
        fail("invalid Solo parent")
      }
    } else {
      guard objects[start].kind == 1 else { fail("invalid Solo parent") }
    }
    solo_parents[solo_id] = parent
    let active = match obj.get(296) {
      Some(@rive.Uint(v)) if v > 0U &&
        v <= 8192U &&
        v.reinterpret_as_int() < comp_len => v.reinterpret_as_int()
      _ => fail("invalid Solo active option")
    }
    guard objects[start + active].kind == 3 &&
      component_parent_id(objects[start + active], comp_len) == solo_id else {
      fail("invalid Solo active option")
    }
    let options : Array[Int32] = []
    for child in children[solo_id] {
      let child_obj = objects[start + child]
      guard child_obj.kind == 3 else { fail("unsupported Solo child") }
      guard solo_opacity_ok(child_obj) else {
        fail("unsupported Solo option opacity")
      }
      options.push(child)
    }
    guard options.length() >= 2 && options.length() <= 64 else {
      fail("invalid Solo option count")
    }
    guard options.contains(active) else { fail("invalid Solo active option") }
    for option in options {
      let mut path = -1
      let mut fill = -1
      let mut nested = 0
      for child in children[option] {
        let child_obj = objects[start + child]
        match child_obj.kind {
          4 | 7 => {
            guard path < 0 else { fail("unsupported Solo option geometry") }
            guard solo_positive_dim(child_obj, 20) &&
              solo_positive_dim(child_obj, 21) &&
              children[child].is_empty() else {
              fail("unsupported Solo option geometry")
            }
            path = child
          }
          20 => {
            guard fill < 0 else { fail("unsupported Solo option paints") }
            fill = child
          }
          147 => {
            nested += 1
            guard nested <= 1 else { fail("unsupported Solo option child") }
          }
          _ => fail("unsupported Solo option child")
        }
      }
      guard path >= 0 else { fail("unsupported Solo option geometry") }
      guard fill >= 0 else { fail("unsupported Solo option paints") }
      let sources = children[fill]
      guard sources.length() == 1 else {
        fail("unsupported Solo option paints")
      }
      let source = sources[0]
      guard objects[start + source].kind == 18 && children[source].is_empty() else {
        fail("unsupported Solo option paints")
      }
    }
    solo_options[solo_id] = options
  }
  let mut track_count = 0
  let mut animated_solo = -1
  let mut keys : Array[(Int32, Int32)] = []
  let mut fps = 60.0
  for clip in clips {
    for track in clip.tracks {
      track_count += 1
      guard track_count == 1 else { fail("unsupported Solo animation") }
      guard track.property == 296 else { fail("unsupported Solo animation") }
      guard track.target >= 0 &&
        track.target < comp_len &&
        objects[start + track.target].kind == 147 else {
        fail("unsupported Solo animation")
      }
      let target_solo = track.target
      match solo_parents.get(target_solo) {
        Some(0) => ()
        _ => fail("unsupported Solo animation")
      }
      let options = match solo_options.get(target_solo) {
        Some(options) => options
        None => fail("unsupported Solo animation")
      }
      guard clip.fps > 0 &&
        clip.start_frame == 0 &&
        clip.speed == 1.0 &&
        clip.end_frame > 0 else {
        fail("unsupported Solo timeline")
      }
      let sorted : Array[(Int32, Int32)] = []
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
          _ => fail("invalid Solo key type")
        }
        guard options.contains(option) else { fail("invalid Solo option id") }
        guard key.interpolation is @rive.Hold && key.interpolator is None else {
          fail("unsupported Solo key interpolation")
        }
        sorted.push((key.frame, option))
      }
      guard sorted.length() > 0 else { fail("invalid Solo keyframe") }
      animated_solo = target_solo
      keys = sorted
      fps = clip.fps.to_double()
    }
  }
  if track_count > 0 {
    guard solo_count == 1 else { fail("unsupported Solo animation") }
    let options = match solo_options.get(animated_solo) {
      Some(options) => options
      None => fail("unsupported Solo animation")
    }
    return Some({ animated: true, options, keys, fps, shape: -1, clip: 0, })
  }
  Some({ animated: false, options: [], keys: [], fps, shape: -1, clip: 0, })
}

///|
/// Why: one keyed Solo draws only its active option at a time, so the compiler
/// gathers each option's geometry at exact authored key frames. Seeking never
/// samples arbitrary intervals, and the intended option draw must be present.
fn solo_draws(
  movie : @player.Movie,
  board : Int32,
  spec : SoloSpec,
) -> Array[@player.Draw] raise {
  let merged : Array[@player.Draw] = []
  let seen : Map[Int32, Bool] = Map([])
  for d in movie.vector_geometry(board~) {
    if d.id >= 0 &&
      d.text is None &&
      d.image is None &&
      d.surface is None &&
      !seen.contains(d.id) {
      seen[d.id] = true
      merged.push(d)
    }
  }
  let player = movie.play(board~, clip=0)
  for option in spec.options {
    let mut frame = -1
    for key in spec.keys {
      if key.1 == option && frame < 0 {
        frame = key.0
      }
    }
    if frame < 0 {
      continue
    }
    player.seek(frame.to_double() / spec.fps)
    let picture = player.picture()
    let mut found = 0
    for d in picture.draws {
      if d.id == option &&
        d.text is None &&
        d.image is None &&
        d.surface is None {
        found += 1
        if !seen.contains(d.id) {
          seen[d.id] = true
          merged.push(d)
        }
      }
    }
    guard found == 1 else { fail("unsupported Solo option geometry") }
  }
  merged.sort_by(control_draw_order)
  merged
}

///|
fn validate_path_solo(
  source : @rive.RivFile,
  clips : Array[@rive.Clip],
) -> SoloSpec raise {
  let objects = source.objects
  for obj in objects {
    if solo_blocked_kind(obj.kind) && !(obj.kind is (59 | 71 | 114 | 117)) {
      fail("unsupported Solo feature " + @rive.type_name(obj.kind))
    }
    if obj.get(23) is Some(@rive.Uint(v)) && v != 3U {
      fail("unsupported Solo blend")
    }
    if obj.get(747) is Some(_) {
      fail("unsupported Solo blend")
    }
  }
  let starts = board_starts(objects)
  guard starts.length() == 1 else { fail("Solo requires a single artboard") }
  let start = starts[0]
  let stop = objects.length()
  let mut comp_stop = stop
  for i = start + 1; i < stop; i = i + 1 {
    if objects[i].kind is (31 | 53) {
      comp_stop = i
      break
    }
  }
  let comp_len = comp_stop - start
  let children : Array[Array[Int32]] = Array::makei(comp_len, fn(_) { [] })
  for i = start + 1; i < comp_stop; i = i + 1 {
    let parent = component_parent_id(objects[i], comp_len)
    if parent >= 0 && parent < comp_len {
      children[parent].push(i - start)
    }
  }
  let solos : Array[Int32] = []
  for i = start + 1; i < comp_stop; i = i + 1 {
    if objects[i].kind == 147 {
      solos.push(i - start)
    }
  }
  guard solos.length() == 1 else { fail("unsupported Solo animation") }
  let solo_id = solos[0]
  let solo = objects[start + solo_id]
  guard solo_opacity_ok(solo) else { fail("unsupported Solo opacity") }
  let parent = match solo.get(5) {
    Some(@rive.Uint(v)) if v > 0U &&
      v <= 8192U &&
      v.reinterpret_as_int() < comp_len => v.reinterpret_as_int()
    _ => fail("invalid Solo parent")
  }
  guard objects[start + parent].kind == 3 else { fail("invalid Solo parent") }
  let mut at = parent
  let mut steps = 0
  let mut parent_ok = false
  while steps <= comp_len {
    steps += 1
    let p = component_parent_id(objects[start + at], comp_len)
    guard p >= 0 else { fail("invalid Solo parent") }
    if p == 0 {
      parent_ok = true
      break
    }
    guard objects[start + p].kind == 2 else { fail("invalid Solo parent") }
    at = p
  }
  guard parent_ok else { fail("invalid Solo parent") }
  let active = match solo.get(296) {
    Some(@rive.Uint(v)) if v > 0U &&
      v <= 8192U &&
      v.reinterpret_as_int() < comp_len => v.reinterpret_as_int()
    _ => fail("invalid Solo active option")
  }
  guard objects[start + active].kind is (4 | 7) &&
    component_parent_id(objects[start + active], comp_len) == solo_id else {
    fail("invalid Solo active option")
  }
  let options : Array[Int32] = []
  for child in children[solo_id] {
    let child_obj = objects[start + child]
    guard child_obj.kind is (4 | 7) else { fail("unsupported Solo child") }
    guard children[child].is_empty() &&
      solo_positive_dim(child_obj, 20) &&
      solo_positive_dim(child_obj, 21) else {
      fail("unsupported Solo option geometry")
    }
    options.push(child)
  }
  guard options.length() >= 2 && options.length() <= 64 else {
    fail("invalid Solo option count")
  }
  guard options.contains(active) else { fail("invalid Solo active option") }
  let mut fill = -1
  for child in children[parent] {
    match objects[start + child].kind {
      20 => {
        guard fill < 0 else { fail("unsupported Solo option paints") }
        fill = child
      }
      147 => {
        guard child == solo_id else { fail("unsupported Solo option child") }
      }
      _ => fail("unsupported Solo option child")
    }
  }
  guard fill >= 0 else { fail("unsupported Solo option paints") }
  let fill_sources = children[fill]
  guard fill_sources.length() == 1 else {
    fail("unsupported Solo option paints")
  }
  guard objects[start + fill_sources[0]].kind == 18 &&
    children[fill_sources[0]].is_empty() else {
    fail("unsupported Solo option paints")
  }
  let mut selector_clip = -1
  let mut keys : Array[(Int32, Int32)] = []
  let mut fps = 60.0
  for clip_index, clip in clips {
    for track in clip.tracks {
      if track.property == 296 {
        guard selector_clip < 0 &&
          track.target == solo_id &&
          clip.fps > 0 &&
          clip.start_frame == 0 &&
          clip.speed == 1.0 &&
          clip.end_frame > 0 else {
          fail("unsupported Solo animation")
        }
        guard track.keys.length() > 0 else { fail("invalid Solo keyframe") }
        let sorted : Array[(Int32, Int32)] = []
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
            _ => fail("invalid Solo key type")
          }
          guard options.contains(option) else { fail("invalid Solo option id") }
          guard key.interpolation is @rive.Hold && key.interpolator is None else {
            fail("unsupported Solo key interpolation")
          }
          sorted.push((key.frame, option))
        }
        guard sorted.length() > 0 else { fail("invalid Solo keyframe") }
        selector_clip = clip_index
        keys = sorted
        fps = clip.fps.to_double()
      } else {
        guard track.property == 37 &&
          track.target >= 0 &&
          track.target < comp_len &&
          objects[start + track.target].kind == 18 else {
          fail("unsupported Solo animation")
        }
      }
    }
  }
  guard selector_clip >= 0 else { fail("unsupported Solo animation") }
  { animated: true, options, keys, fps, shape: parent, clip: selector_clip, }
}

///|
fn draw_with_solo_paths(d : @player.Draw, variants : Array[Json]) -> Json {
  (
    {
      "masks": @json.to_json(d.masks),
      "id": @json.to_json(d.id),
      "transform": @json.to_json(d.transform),
      "opacity": @json.to_json(d.opacity),
      "paths": @json.to_json(d.paths),
      "paints": @json.to_json(d.paints),
      "text": @json.to_json(d.text),
      "image": @json.to_json(d.image),
      "surface": @json.to_json(d.surface),
      "soloPaths": @json.to_json(variants),
    } : Json)
}

///|
fn path_solo_draws(
  movie : @player.Movie,
  board : Int32,
  spec : SoloSpec,
) -> Array[Json] raise {
  let base = movie.vector_geometry(board~)
  let mut found_base = false
  for d in base {
    if d.id == spec.shape &&
      d.text is None &&
      d.image is None &&
      d.surface is None {
      guard !found_base else { fail("unsupported Solo option geometry") }
      found_base = true
    }
  }
  guard found_base else { fail("unsupported Solo option geometry") }
  let player = movie.play(board~, clip=spec.clip)
  let variants : Array[Json] = []
  let seen : Map[Int32, Bool] = Map([])
  for option in spec.options {
    let mut frame = -1
    for key in spec.keys {
      if key.1 == option && frame < 0 {
        frame = key.0
      }
    }
    if frame < 0 {
      continue
    }
    player.seek(frame.to_double() / spec.fps)
    let picture = player.picture()
    let mut found : @player.Draw? = None
    for d in picture.draws {
      if d.id == spec.shape &&
        d.text is None &&
        d.image is None &&
        d.surface is None {
        guard found is None else { fail("unsupported Solo option geometry") }
        found = Some(d)
      }
    }
    let d = match found {
      Some(d) => d
      None => fail("unsupported Solo option geometry")
    }
    guard d.paths.length() > 0 else { fail("unsupported Solo option geometry") }
    if !seen.contains(option) {
      seen[option] = true
      variants.push({
        "value": @json.to_json(option),
        "paths": @json.to_json(d.paths),
      })
    }
  }
  guard variants.length() > 0 else { fail("unsupported Solo option geometry") }
  let out : Array[Json] = []
  for d in base {
    if d.id == spec.shape &&
      d.text is None &&
      d.image is None &&
      d.surface is None {
      out.push(draw_with_solo_paths(d, variants))
    } else {
      out.push(@json.to_json(d))
    }
  }
  out
}
