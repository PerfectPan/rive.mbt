///|
/// Why: the whole file crosses this boundary, including unselected boards. The
/// compiler must not inherit the player's ability to ignore unknown records.
fn fields(kind : Int32, tabs : Bool, control : Bool) -> Array[Int32] raise {
  match kind {
    23 | 62 | 63 | 64 => []
    1 =>
      if tabs {
        [4, 7, 8, 9, 10, 11, 12, 18, 23, 196, 236, 494, 583]
      } else if control {
        [4, 7, 8, 9, 10, 11, 12, 13, 14, 18, 23, 196, 236, 494, 583]
      } else {
        [4, 7, 8, 9, 10, 11, 12, 13, 14, 18, 23, 196, 236, 494]
      }
    2 => [4, 5, 13, 14, 15, 16, 17, 18]
    3 => [4, 5, 13, 14, 15, 16, 17, 18, 23]
    4 | 8 => [4, 5, 13, 14, 15, 16, 17, 20, 21, 123, 124]
    7 => [4, 5, 13, 14, 15, 16, 17, 20, 21, 31, 123, 124, 161, 162, 163, 164]
    51 | 52 => [4, 5, 13, 14, 15, 16, 17, 20, 21, 123, 124, 125, 126, 127]
    16 => [4, 5, 13, 14, 15, 16, 17, 32]
    40 => [4, 5, 15, 16, 17, 18, 89]
    41 => [4, 5, 15, 16, 17, 18, 89, 90, 91]
    43 => [4, 5, 104, 105, 106, 107, 108, 109]
    44 => [4, 5, 95, 96, 97, 98, 99, 100, 101]
    45 => [5, 102, 103]
    46 => [5, 102, 103, 110, 111, 112, 113]
    5 => [4, 5, 24, 25, 26]
    6 => [4, 5, 24, 25, 84, 85, 86, 87]
    34 => [4, 5, 24, 25, 79, 80, 81]
    35 => [4, 5, 24, 25, 82, 83]
    20 => [4, 5, 40, 41, 747]
    24 => [4, 5, 41, 47, 48, 49, 50, 747]
    17 | 22 => [4, 5, 33, 34, 35, 42, 46]
    18 => [4, 5, 37]
    19 => [4, 5, 38, 39]
    47 => [4, 5, 114, 115, 116, 117]
    31 => [55, 56, 57, 58, 59, 60, 61, 62, 376]
    25 => [51]
    26 => [53]
    28 | 138 => [5, 63, 64, 65, 66]
    30 => [67, 68, 69, 70]
    37 => [67, 68, 69, 88]
    53 => [55]
    56 => [138, 140]
    57 | 58 => [138]
    59 => [138, 141]
    61 => [149, 292]
    65 => [151, 152, 158, 160]
    68 => [155]
    70 => [155, 156, 157]
    71 => [155, 156]
    75 => [165, 166]
    76 => [167]
    174 => [5, 405, 406, 407]
    128 => if tabs { tab_fields(kind) } else { [4, 5] }
    169 => if tabs { tab_fields(kind) } else { [392, 393] }
    92 =>
      if tabs {
        tab_fields(kind)
      } else {
        [4, 5, 13, 14, 15, 16, 17, 18, 23, 197]
      }
    96 => if tabs { tab_fields(kind) } else { [4, 5, 198, 199, 200, 201] }
    420 =>
      if tabs {
        tab_fields(kind)
      } else {
        [5, 613, 614, 615, 616, 617, 618, 619, 620, 625, 626]
      }
    114 => [138, 224, 225]
    168 => [389]
    115 => [227]
    117 => [227, 228]
    118 => [227, 229]
    668 => [5, 982, 983, 984, 985, 986, 987]
    82 if !tabs && !control => [5, 173, 177, 178]
    83 | 87 | 88 | 89 | 165 if !tabs && !control => [5, 173]
    84 => [67, 181]
    654 => [138, 224]
    658 | 669 => [965]
    670 => []
    _ if tabs => tab_fields(kind)
    _ if control => control_fields(kind)
    _ => fail("unsupported record \{kind} " + @rive.type_name(kind))
  }
}

///|
fn value_json(value : @rive.RivValue) -> Json raise {
  match value {
    Uint(v) if v <= 2147483647U => @json.to_json(v)
    Color(v) => @json.to_json(v)
    Float32(v) if v.is_finite() && v.abs() <= 1000000 => @json.to_json(v)
    Text(v) if v.length() <= 4096 => @json.to_json(v)
    Flag(v) => @json.to_json(v)
    _ => fail("unsupported or out-of-range property value")
  }
}

///|
fn props_json(
  obj : @rive.RivObject,
  allowed : Array[Int32]?,
) -> Map[String, Json] raise {
  let props : Map[String, Json] = Map([])
  for k, v in obj.props {
    if allowed is Some(keys) && !keys.contains(k) {
      fail("unsupported property \{k} on " + @rive.type_name(obj.kind))
    }
    if k == 588 ||
      (obj.kind is (30 | 37) && k == 69 && v is @rive.Uint(0xFFFF_FFFFU)) {
      continue
    }
    props[k.to_string()] = if rig_weight_field(obj.kind, k) {
      rig_weight_json(v)
    } else {
      value_json(v)
    }
  }
  props
}

///|
/// Why: serialize the effective easing, not the raw interpolation enum. The
/// player ignores an interpolator when interpolation is Hold and maps a
/// non-zero mode without an interpolator to Linear. A curve is encoded as
/// [2, x1, y1, x2, y2] for CubicEase, [3, ...] for CubicValue or
/// [4, easing, amplitude, period] for Elastic; 0 is Hold and 1 is Linear.
fn key_ease(k : @rive.Key) -> Json {
  if k.interpolation is @rive.Hold {
    return @json.to_json(0)
  }
  match k.interpolator {
    Some(@rive.CubicEase(x1~, y1~, x2~, y2~)) =>
      return @json.to_json([2.0, x1, y1, x2, y2])
    Some(@rive.CubicValue(x1~, y1~, x2~, y2~)) =>
      return @json.to_json([3.0, x1, y1, x2, y2])
    Some(@rive.Elastic(easing~, amplitude~, period~)) =>
      return @json.to_json([4.0, easing.to_double(), amplitude, period])
    None => ()
  }
  // Why: read_track_key already normalizes a non-zero mode without an
  // interpolator to Linear, so no default curve can reach this branch.
  if k.interpolation is @rive.Linear {
    return @json.to_json(1)
  }
  @json.to_json(0)
}

///|
fn lower_clip(c : @rive.Clip) -> Json raise {
  let tracks : Array[Json] = []
  for t in c.tracks {
    let keys : Array[Json] = []
    for k in t.keys {
      let color = t.property == 37 || t.property == 38
      guard (color && k.value is @rive.Color(_)) ||
        (t.property == 997 && k.value is @rive.Flag(_)) ||
        (!color && t.property != 997 && k.value is @rive.Float32(_)) else {
        fail("keyframe value type does not match property \{t.property}")
      }
      if t.property is (16 | 17) &&
        k.value is @rive.Float32(scale) &&
        scale.abs() > 256 {
        fail("scale limit exceeded")
      }
      keys.push([k.frame, value_json(k.value), key_ease(k)])
    }
    tracks.push({
      "target": t.target,
      "property": t.property,
      "keys": @json.to_json(keys),
    })
  }
  {
    "name": c.name,
    "fps": c.fps,
    "start": c.start_frame,
    "end": c.end_frame,
    "mode": c.loop_mode,
    "speed": c.speed,
    "quantize": c.quantize,
    "tracks": @json.to_json(tracks),
  }
}

///|
fn clips_json(clips : Array[@rive.Clip], board : Int32) -> Array[Json] raise {
  [
    for c in clips if c.artboard == board => lower_clip(c)
  ]
}

///|
fn require_board(
  movie : @player.Movie,
  index : Int32,
) -> @player.BoardInfo raise {
  guard movie.info.boards.get(index) is Some(b) else {
    fail("unknown artboard")
  }
  guard b.width > 0 && b.height > 0 else { fail("empty artboard") }
  guard b.warnings.is_empty() else { fail("unsupported " + b.warnings[0]) }
  b
}

///|
/// Why: a root layout style only carries the editor's zero-sized margin,
/// padding and gap units. Anything that could drive layout is rejected, and
/// every artboard, selected or not, must reference its own style uniquely.
fn check_artboard_styles(
  objects : Array[@rive.RivObject],
  start : Int32,
  stop : Int32,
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
      for key in [613, 614, 615, 616, 617, 618, 619, 620, 625, 626] {
        match obj.get(key) {
          None => ()
          Some(@rive.Uint(v)) if v == 0U || v == 1U => ()
          _ => fail("unsupported layout style units")
        }
      }
    }
  }
}

///|
fn check_root_styles(source : @rive.RivFile) -> Unit raise {
  let objects = source.objects
  let starts = board_starts(objects)
  for bi, start in starts {
    let (_, stop) = board_bounds(starts, bi, objects.length())
    check_artboard_styles(objects, start, stop)
  }
}

///|
fn board_records_json(
  objects : Array[@rive.RivObject],
  start : Int32,
  stop : Int32,
) -> Array[Json] raise {
  [
    for i in start..<stop => {
      let obj = objects[i]
      { "kind": obj.kind, "props": @json.to_json(props_json(obj, None)) }
    }
  ]
}

///|
fn lower(data : Bytes, board : Int32) -> Json raise {
  guard data.length() <= 1048576 else { fail("file exceeds 1 MiB") }
  let source = @rive.decode(data)
  guard source.objects.length() <= 8192 else { fail("record limit exceeded") }
  let tabs = source.objects.any(obj => obj.kind == 438)
  let string_control = !tabs && has_string_defs(source.objects)
  let string_spec : StringControlSpec? = if string_control {
    Some(validate_string_control(source, board))
  } else {
    None
  }
  let defs : Array[@rive.RivObject] = []
  let components : Array[@rive.RivObject] = []
  let mut mask : @rive.RivObject? = None
  let mut current = -1
  let mut vertices = 0
  let mut projections = 0
  let mut tap_count = 0
  let mut in_tail = false
  let records : Array[Json] = []
  for i, obj in source.objects {
    let allowed = fields(obj.kind, tabs, string_control)
    if obj.kind is (128 | 169 | 168) && current != board {
      fail("unsupported event outside selected artboard")
    }
    if !tabs && obj.kind is (668 | 84 | 654 | 658 | 669 | 670) {
      guard current == board else {
        fail("unsupported semantic control outside selected artboard")
      }
      if obj.kind == 668 && !string_control {
        tap_count += 1
        guard tap_count <= 256 else { fail("semantic control limit exceeded") }
      }
    }
    if obj.kind == 65 && obj.get(160) is Some(_) && current != board {
      fail("unsupported exit time outside selected artboard")
    }
    let definition = obj.kind is (438 | 445 | 435 | 439 | 437 | 432) ||
      (string_control && obj.kind is (443 | 433))
    if obj.kind == 1 {
      current += 1
      in_tail = false
    } else if obj.kind == 23 {
      guard i == 0 else { fail("misplaced backboard") }
    } else if definition {
      guard current < 0 else { fail("misplaced enum definition") }
      defs.push(obj)
    } else if current < 0 {
      fail("record outside artboard")
    }
    if current == board && obj.kind is (31 | 53) {
      in_tail = true
    }
    if obj.kind == 447 && tabs {
      check_enum_binding(obj)
    }
    if obj.kind == 42 {
      guard mask is None else {
        fail("multiple clipping shapes are unsupported")
      }
      mask = Some(obj)
    }
    if obj.kind == 92 &&
      obj.get(197) is Some(@rive.Uint(v)) &&
      v == 0xFFFF_FFFFU {
      fail("unassigned nested artboard")
    }
    let props = props_json(obj, Some(allowed))
    for field in [16, 17] {
      if obj.get(field) is Some(@rive.Float32(scale)) && scale.abs() > 256 {
        fail("scale limit exceeded")
      }
    }
    if obj.kind is (30 | 37) && obj.get(68) is Some(@rive.Uint(v)) && v > 4U {
      fail("unsupported interpolation")
    }
    if obj.kind is (28 | 138 | 174) &&
      obj.get(5) is Some(@rive.Uint(v)) &&
      v != 0U {
      fail("unsupported interpolator parent")
    }
    if obj.kind is (51 | 52) {
      let sides = match obj.get(125) {
        Some(@rive.Uint(n)) if n >= 2U && n <= 512U => n.reinterpret_as_int()
        None => 5
        _ => fail("invalid polygon or star side count")
      }
      vertices += sides * 4
    } else if obj.kind is (4 | 7 | 8) {
      vertices += 8
    } else if obj.kind is (5 | 6 | 34 | 35) {
      vertices += 2
    }
    // Why: a path override can copy every contour once per paint.
    if obj.kind == 47 ||
      obj.get(40) is Some(@rive.Uint(2U)) ||
      obj.get(50) is Some(@rive.Flag(false)) {
      projections += 1
    }
    guard vertices <= 32768 && vertices * projections <= 131072 else {
      fail("geometry limit exceeded")
    }
    if current == board {
      if tabs {
        components.push(obj)
      }
      // Why: component data-bind directives do not own a component slot; the
      // player's ids and the lowered record ids must stay aligned.
      if !(string_control && !in_tail && obj.kind == 447) {
        // Why: interpolators occupy object slots and must keep their placeholder
        // so later component ids still match the player's draw and clip targets.
        records.push({ "kind": obj.kind, "props": @json.to_json(props) })
      }
    }
  }
  check_constraints(source)
  if !tabs {
    check_root_styles(source)
  }
  guard !tabs || (current == 0 && board == 0) else {
    fail("enum tabs require a single artboard")
  }
  if mask is Some(m) {
    check_mask(components, m)
  }
  let all_clips = @rive.animations(source)
  let graph_objects = match string_spec {
    Some(spec) => aligned_control_objects(source.objects, spec.directive)
    None => source.objects
  }
  let edges = check_nested_graph(graph_objects, all_clips)
  check_rig_graph(graph_objects, all_clips)
  let movie = @player.load(data)
  let b = require_board(movie, board)
  let clips = clips_json(all_clips, board)
  let definitions : Array[Json] = []
  if !tabs {
    let starts = board_starts(source.objects)
    let boards = starts.length()
    if board >= 0 && board < boards {
      let seen = Array::makei(boards, fn(_) { false })
      let queue : Array[Int32] = [board]
      seen[board] = true
      let mut cursor = 0
      while cursor < queue.length() {
        let at = queue[cursor]
        cursor += 1
        for target in edges[at] {
          if !seen[target] {
            seen[target] = true
            queue.push(target)
          }
        }
      }
      for idx in 0..<boards {
        if seen[idx] && idx != board {
          let (start, stop) = board_bounds(starts, idx, source.objects.length())
          let def_board = require_board(movie, idx)
          let def_records = board_records_json(source.objects, start, stop)
          let def_clips = clips_json(all_clips, idx)
          let def_draws = movie.vector_geometry(board=idx)
          definitions.push({
            "index": idx,
            "name": def_board.name,
            "width": def_board.width,
            "height": def_board.height,
            "records": @json.to_json(def_records),
            "clips": @json.to_json(def_clips),
            "draws": @json.to_json(def_draws),
          })
        }
      }
    }
  }
  let model = if tabs { tab_model(movie, defs) } else { Json::null() }
  let string_model = match string_spec {
    Some(spec) => {
      let options : Array[Json] = spec.options.map(fn(option) {
        ({ "id": option.id, "name": option.name } : Json)
      })
      (
        {
          "path": spec.path,
          "initial": spec.initial,
          "solo": spec.solo,
          "active": spec.active,
          "options": @json.to_json(options),
        } : Json)
    }
    None => Json::null()
  }
  let taps = if tap_count > 0 {
    guard b.machines.length() == 1 else {
      fail("input taps require one state machine")
    }
    let nodes = movie.play(board~, machine=0).semantic_nodes()
    guard nodes.length() == tap_count else {
      fail("input taps require visible semantic controls")
    }
    @json.to_json(nodes)
  } else {
    Json::null()
  }
  let draws = match string_spec {
    Some(spec) => control_draws(movie, board, spec)
    None => movie.vector_geometry(board~)
  }
  {
    "name": b.name,
    "width": b.width,
    "height": b.height,
    "defaultMachine": b.default_machine,
    "tabs": model,
    "string": string_model,
    "taps": taps,
    "records": @json.to_json(records),
    "clips": @json.to_json(clips),
    "machines": @json.to_json(b.machines),
    "draws": @json.to_json(draws),
    "definitions": @json.to_json(definitions),
  }
}

///|
/// Decode and lower a bounded vector file for the build-time ES emitter.
/// Return a JSON result or an object containing a rejection reason in `error`.
#export_name("lower")
pub fn lower_json(data : Bytes, board : Int32) -> String {
  let out = lower(data, board) catch {
    e => return ({ "error": e.to_string() } : Json).stringify()
  }
  out.stringify()
}
