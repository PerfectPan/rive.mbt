///|
/// Why: the whole file crosses this boundary, including unselected boards. The
/// compiler must not inherit the player's ability to ignore unknown records.
fn fields(
  kind : Int32,
  tabs : Bool,
  control : Bool,
  layout : Bool,
  solo : Bool,
  parent : Bool,
  masks : Bool,
  empty_model : Bool,
  boolean_model : Bool,
  scalar_model : Bool,
  scalar_timed : Bool,
  pointer_flag : Bool,
) -> Array[Int32] raise {
  match kind {
    23 => [1148]
    62 | 63 | 64 => []
    9 if !tabs && !control => [5]
    50 if !tabs && !control && solo => [67, 122]
    1 =>
      if tabs {
        [4, 7, 8, 9, 10, 11, 12, 18, 23, 196, 236, 494, 583]
      } else if control || empty_model || boolean_model || scalar_model {
        [4, 7, 8, 9, 10, 11, 12, 13, 14, 18, 23, 196, 236, 494, 583]
      } else {
        [4, 7, 8, 9, 10, 11, 12, 13, 14, 18, 23, 196, 236, 494]
      }
    2 => [4, 5, 13, 14, 15, 16, 17, 18]
    3 =>
      if pointer_flag {
        [4, 5, 13, 14, 15, 16, 17, 18, 23, 129]
      } else {
        [4, 5, 13, 14, 15, 16, 17, 18, 23]
      }
    4 | 8 => [4, 5, 13, 14, 15, 16, 17, 20, 21, 123, 124]
    7 => [4, 5, 13, 14, 15, 16, 17, 20, 21, 31, 123, 124, 161, 162, 163, 164]
    51 | 52 => [4, 5, 13, 14, 15, 16, 17, 20, 21, 123, 124, 125, 126, 127]
    16 => [4, 5, 13, 14, 15, 16, 17, 32]
    40 => [4, 5, 15, 16, 17, 18, 89]
    41 => [4, 5, 15, 16, 17, 18, 89, 90, 91]
    147 if !tabs && !control => [4, 5, 13, 14, 15, 16, 17, 18, 296]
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
    65 => [151, 152, 158, 160, 350]
    68 => [155]
    70 => [155, 156, 157]
    71 => [155, 156]
    75 => [165, 166]
    76 => [167, 536]
    174 => [5, 405, 406, 407]
    128 => if tabs { tab_fields(kind) } else { [4, 5, 396, 397] }
    169 => if tabs { tab_fields(kind) } else { [392, 393] }
    171 if !tabs && !control => [67]
    92 =>
      if tabs {
        tab_fields(kind)
      } else {
        [4, 5, 13, 14, 15, 16, 17, 18, 23, 197]
      }
    96 => if tabs { tab_fields(kind) } else { [4, 5, 198, 199, 200, 201] }
    95 if !tabs && !control && parent => [4, 5, 198]
    98 if !tabs && !control && parent => [4, 5, 198, 202]
    148 if !tabs && !control && parent => [4, 5, 301, 302]
    409 if !tabs && !control => [4, 5, 7, 8, 13, 14, 196, 494]
    420 =>
      if tabs {
        tab_fields(kind)
      } else if control {
        control_fields(kind)
      } else if layout {
        [
          5, 451, 498, 499, 500, 501, 502, 503, 508, 509, 510, 511, 512, 513, 514,
          515, 589, 590, 591, 592, 598, 604, 606, 607, 608, 613, 614, 615, 616, 617,
          618, 619, 620, 625, 626, 627, 628, 629, 630, 632, 655, 656, 1059,
        ]
      } else {
        [5, 613, 614, 615, 616, 617, 618, 619, 620, 625, 626]
      }
    1058 if !tabs && !control && layout => [5, 1061, 1062, 1063, 1064, 1065]
    1068 if !tabs && !control && layout => [5, 1047, 1048, 1049, 1050]
    1066 if !tabs && !control && layout =>
      [
        4, 5, 451, 500, 501, 502, 503, 596, 607, 608, 627, 628, 629, 630, 655, 656,
        1046, 1057, 1058, 1066, 1067,
      ]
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
    155 if !tabs && !control => [468, 965]
    658 | 669 => [965]
    670 => []
    42 if !tabs && !control && masks => [5, 92, 93, 94]
    435 if !tabs && !control && (empty_model || boolean_model || scalar_model) =>
      [557]
    437 if !tabs && !control && (empty_model || boolean_model || scalar_model) =>
      [4, 566]
    431 if scalar_model => [557]
    440 if scalar_model => [557]
    426 if scalar_model => [554, 555]
    442 if scalar_model => [554, 575]
    448 if boolean_model => [557]
    449 if boolean_model => [554, 593]
    447 if scalar_timed => [586, 587, 588, 660]
    447 if boolean_model || scalar_model => [586, 587, 588]
    534 if scalar_timed => [662, 756, 757, 758]
    472 if boolean_model => [634]
    479 if boolean_model => []
    481 if boolean_model => [647]
    482 if boolean_model => [650]
    134 => [4, 5, 13, 14]
    135 => [4, 5, 268, 272]
    137 => [4, 5, 274]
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
      (obj.kind == 420 && k == 591 && v is @rive.Uint(0xFFFF_FFFFU)) ||
      (obj.kind is (30 | 37) && k == 69 && v is @rive.Uint(0xFFFF_FFFFU)) ||
      (obj.kind == 534 && k == 758 && v is @rive.Uint(0xFFFF_FFFFU)) {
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
    if t.property == 395 {
      continue
    }
    let keys : Array[Json] = []
    for k in t.keys {
      let color = t.property == 37 || t.property == 38
      let discrete = t.property == 296
      guard (color && k.value is @rive.Color(_)) ||
        (t.property == 997 && k.value is @rive.Flag(_)) ||
        (
          discrete &&
          k.value is @rive.Uint(_) &&
          k.interpolation is @rive.Hold &&
          k.interpolator is None
        ) ||
        (
          !color &&
          t.property != 997 &&
          !discrete &&
          k.value is @rive.Float32(_)
        ) else {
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
  bindable_boards : Array[Bool],
) -> @player.BoardInfo raise {
  guard movie.info.boards.get(index) is Some(b) else {
    fail("unknown artboard")
  }
  guard b.width > 0 && b.height > 0 else { fail("empty artboard") }
  let allow_bindable = match bindable_boards.get(index) {
    Some(value) => value
    None => false
  }
  for warning in b.warnings {
    guard allow_bindable && warning == "BindableProperty" else {
      fail("unsupported " + warning)
    }
  }
  b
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
fn lower_definition(
  movie : @player.Movie,
  source : @rive.RivFile,
  start : Int32,
  stop : Int32,
  all_clips : Array[@rive.Clip],
  idx : Int32,
  bindable_boards : Array[Bool],
  path : Array[Int32],
) -> Json raise {
  let def_board = require_board(movie, idx, bindable_boards)
  let def_records = board_records_json(source.objects, start, stop)
  let def_clips = clips_json(all_clips, idx)
  let def_draws = movie.vector_geometry(board=idx)
  {
    "index": idx,
    "path": @json.to_json(path),
    "name": def_board.name,
    "width": def_board.width,
    "height": def_board.height,
    "records": @json.to_json(def_records),
    "clips": @json.to_json(def_clips),
    "draws": @json.to_json(def_draws),
  }
}

///|
/// Why: keep one vertex estimate for geometry expansion checks and masks.
fn geometry_vertex_cost(obj : @rive.RivObject) -> Int32 raise {
  let kind = obj.kind
  if kind is (51 | 52) {
    let sides = match obj.get(125) {
      Some(@rive.Uint(n)) if n >= 2U && n <= 512U => n.reinterpret_as_int()
      None => 5
      _ => fail("invalid polygon or star side count")
    }
    sides * 4
  } else if kind is (4 | 7 | 8) {
    8
  } else if kind is (5 | 6 | 34 | 35) {
    2
  } else {
    0
  }
}

///|
fn lower(data : Bytes, board : Int32) -> Json raise {
  guard data.length() <= 1048576 else { fail("file exceeds 1 MiB") }
  let source = @rive.decode(data)
  guard source.objects.length() <= 8192 else { fail("record limit exceeded") }
  let tabs = source.objects.any(obj => obj.kind == 438)
  let layout = source.objects.any(obj => obj.kind == 409)
  let solo = source.objects.any(obj => obj.kind == 147)
  let string_control = !tabs && has_string_defs(source.objects)
  let string_spec : StringControlSpec? = if string_control {
    Some(validate_string_control(source, board))
  } else {
    None
  }
  let boolean_model = !tabs && !string_control && boolean_prefix(source.objects)
  let boolean_spec : BooleanModelSpec? = if boolean_model {
    Some(validate_boolean_model(source, board))
  } else {
    None
  }
  let scalar_model = !tabs &&
    !string_control &&
    !boolean_model &&
    scalar_model_shape(source.objects)
  let scalar_timed = scalar_model &&
    source.objects.length() > 1 &&
    source.objects[1].kind == 534
  let scalar_spec : ScalarControlSpec? = if scalar_model {
    Some(validate_scalar_control(source, board))
  } else {
    None
  }
  let starts = board_starts(source.objects)
  let boards = starts.length()
  let has_callbacks = source.objects.any(obj => obj.kind == 171)
  let masks_enabled = mask_scene_supported(
    source.objects,
    boards,
    board,
    tabs,
    string_control,
    scalar_model,
  )
  let empty_model = masks_enabled && empty_model_declaration(source.objects)
  let host_edges = nested_host_edges(source.objects, starts)
  let has_nested_hosts = host_edges.any(edges => edges.length() > 0)
  let (reachable, predecessor) = board_reachability(host_edges, board)
  let candidates = if !tabs &&
    !string_control &&
    !scalar_model &&
    board >= 0 &&
    board < boards {
    parent_candidates(source.objects, starts, host_edges, reachable)
  } else {
    Array::makei(boards, fn(_) { false })
  }
  let text_boards = Array::makei(boards, fn(_) { false })
  let text_candidates = Array::makei(boards, fn(_) { false })
  for bi in 0..<boards {
    let (start, stop) = board_bounds(starts, bi, source.objects.length())
    for j = start + 1; j < stop; j = j + 1 {
      if text_component_kind(source.objects[j].kind) {
        text_candidates[bi] = true
        break
      }
    }
  }
  let defs : Array[@rive.RivObject] = []
  let components : Array[@rive.RivObject] = []
  let mut mask : @rive.RivObject? = None
  let mask_ids : Array[Int32] = []
  let mut current = -1
  let mut vertices = 0
  let mut projections = 0
  let mut tap_count = 0
  let mut in_tail = false
  let records : Array[Json] = []
  for i, obj in source.objects {
    let on_board = if obj.kind == 1 { current + 1 } else { current }
    let is_dependency = on_board >= 0 &&
      on_board < boards &&
      on_board != board &&
      reachable[on_board]
    fn record_message(message : String) -> String {
      board_message(predecessor, board, on_board, is_dependency, message)
    }
    let parent_board = on_board >= 0 &&
      on_board < boards &&
      candidates[on_board]
    let flag_ok = obj.get(129) is Some(@rive.Uint(8U))
    let pointer_flag = obj.kind == 3 &&
      !tabs &&
      !string_control &&
      !scalar_model &&
      board >= 0 &&
      board < boards &&
      current == board &&
      flag_ok
    let allowed = fields(
      obj.kind,
      tabs,
      string_control,
      layout,
      solo,
      parent_board,
      masks_enabled,
      empty_model,
      boolean_model,
      scalar_model,
      scalar_timed,
      pointer_flag,
    ) catch {
      e => fail(record_message(failure_reason(e.to_string())))
    }
    if obj.kind == 171 && boards != 1 {
      fail(record_message("timeline callbacks require a single artboard"))
    }
    if text_component_kind(obj.kind) &&
      on_board >= 0 &&
      on_board < boards &&
      (on_board == board || reachable[on_board]) {
      fail(
        record_message(
          "unsupported record \{obj.kind} " + @rive.type_name(obj.kind),
        ),
      )
    }
    if obj.kind is (128 | 169 | 168) && current != board {
      if is_dependency {
        fail(record_message("unsupported event outside selected artboard"))
      } else if current < 0 {
        fail("unsupported event outside selected artboard")
      }
    }
    if !tabs && obj.kind is (668 | 84 | 669 | 670) {
      guard current == board else {
        fail(
          record_message(
            "unsupported semantic control outside selected artboard",
          ),
        )
      }
      if obj.kind == 668 && !string_control {
        tap_count += 1
        guard tap_count <= 256 else { fail("semantic control limit exceeded") }
      }
    }
    if obj.kind == 65 && obj.get(160) is Some(_) && current != board {
      fail(record_message("unsupported exit time outside selected artboard"))
    }
    let definition = obj.kind is (438 | 445 | 435 | 439 | 437 | 432) ||
      (string_control && obj.kind is (443 | 433)) ||
      (boolean_model && obj.kind is (448 | 449)) ||
      (scalar_model && obj.kind is (431 | 440 | 426 | 442)) ||
      (scalar_timed && obj.kind == 534)
    if obj.kind == 1 {
      current += 1
      in_tail = false
    } else if obj.kind == 23 {
      guard i == 0 else { fail("misplaced backboard") }
      if obj.get(1148) is Some(_) {
        guard obj.get(1148) is Some(@rive.Uint(0U)) && !has_nested_hosts else {
          fail("unsupported property 1148 on Backboard")
        }
      }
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
    if obj.kind == 447 && boolean_model {
      check_boolean_binding(obj)
    }
    if obj.kind == 42 {
      if tabs {
        guard mask is None else {
          fail("multiple clipping shapes are unsupported")
        }
        mask = Some(obj)
      } else if masks_enabled {
        guard current == board && i >= starts[board] else {
          fail("misplaced clipping shape")
        }
        mask_ids.push(i - starts[board])
      }
    }
    if obj.kind == 92 &&
      obj.get(197) is Some(@rive.Uint(v)) &&
      v == 0xFFFF_FFFFU {
      fail(record_message("unassigned nested artboard"))
    }
    if obj.kind == 128 {
      for key in [396, 397] {
        match obj.get(key) {
          None => ()
          Some(@rive.Float32(_)) if has_callbacks => ()
          _ => fail(record_message("unsupported property \{key} on Event"))
        }
      }
    }
    let props = props_json(obj, Some(allowed)) catch {
      e => fail(record_message(failure_reason(e.to_string())))
    }
    for field in [16, 17] {
      if obj.get(field) is Some(@rive.Float32(scale)) && scale.abs() > 256 {
        fail(record_message("scale limit exceeded"))
      }
    }
    if obj.kind is (30 | 37) && obj.get(68) is Some(@rive.Uint(v)) && v > 4U {
      fail(record_message("unsupported interpolation"))
    }
    if obj.kind is (28 | 138 | 174) &&
      obj.get(5) is Some(@rive.Uint(v)) &&
      v != 0U {
      fail(record_message("unsupported interpolator parent"))
    }
    let vertex_cost = geometry_vertex_cost(obj) catch {
      e => fail(record_message(failure_reason(e.to_string())))
    }
    vertices += vertex_cost
    // Why: a path override can copy every contour once per paint.
    if obj.kind == 47 ||
      obj.get(40) is Some(@rive.Uint(2U)) ||
      obj.get(50) is Some(@rive.Flag(false)) {
      projections += 1
    }
    guard vertices <= 32768 && vertices * projections <= 131072 else {
      fail(record_message("geometry limit exceeded"))
    }
    if obj.kind == 1 &&
      on_board >= 0 &&
      on_board < boards &&
      on_board != board &&
      !reachable[on_board] &&
      text_candidates[on_board] {
      let (start, stop) = board_bounds(
        starts,
        on_board,
        source.objects.length(),
      )
      validate_text_sibling(source.objects, start, stop)
      text_boards[on_board] = true
    }
    if current == board {
      if tabs {
        components.push(obj)
      }
      // Why: component data-bind directives do not own a component slot; the
      // player's ids and the lowered record ids must stay aligned.
      if !((string_control || scalar_model) && !in_tail && obj.kind == 447) {
        // Why: interpolators occupy object slots and must keep their placeholder
        // so later component ids still match the player's draw and clip targets.
        records.push({ "kind": obj.kind, "props": @json.to_json(props) })
      }
    }
  }
  let (empty_model_name, empty_instance_name) = if empty_model {
    validate_empty_model_defs(defs, source.objects, starts[0])
  } else {
    ("", "")
  }
  let graph_source = match scalar_spec {
    Some(spec) => {
      let objects = aligned_scalar_objects(source.objects, spec.directives)
      aligned_scalar_file(source, objects)
    }
    None => source
  }
  let bindable_boards = check_bindable_slots(graph_source)
  check_constraints(graph_source) catch {
    e =>
      fail(
        dependency_board_message(
          predecessor,
          board,
          reachable,
          constraint_failure_board(graph_source.objects, starts),
          failure_reason(e.to_string()),
        ),
      )
  }
  if !tabs {
    check_root_styles(graph_source, layout) catch {
      e =>
        fail(
          dependency_board_message(
            predecessor,
            board,
            reachable,
            board_index_for_kind(source.objects, starts, 409),
            failure_reason(e.to_string()),
          ),
        )
    }
  }
  guard !tabs || (current == 0 && board == 0) else {
    fail("enum tabs require a single artboard")
  }
  if mask is Some(m) {
    check_mask(components, m)
  }
  let all_clips = @rive.animations(source)
  if masks_enabled {
    validate_masks(
      source.objects,
      starts[0],
      source.objects.length(),
      all_clips,
      mask_ids,
      vertices,
      projections,
    )
  }
  let parent_boards = if !tabs &&
    !string_control &&
    !scalar_model &&
    board >= 0 &&
    board < boards {
    validate_parent_boards(source.objects, starts, all_clips, candidates)
  } else {
    Array::makei(boards, fn(_) { false })
  }
  let mut solo_outside_parents = false
  if solo {
    for bi in 0..<boards {
      if !parent_boards[bi] {
        let (start, stop) = board_bounds(starts, bi, source.objects.length())
        for j = start; j < stop; j = j + 1 {
          if source.objects[j].kind == 147 {
            solo_outside_parents = true
          }
        }
      }
    }
  }
  let solo_spec = if string_control ||
    scalar_model ||
    layout ||
    !solo_outside_parents {
    None
  } else {
    validate_solos(source, all_clips) catch {
      e =>
        fail(
          dependency_board_message(
            predecessor,
            board,
            reachable,
            board_index_for_kind(source.objects, starts, 147),
            failure_reason(e.to_string()),
          ),
        )
    }
  }
  let graph_objects = match scalar_spec {
    Some(_) => graph_source.objects
    None =>
      match string_spec {
        Some(spec) => aligned_control_objects(source.objects, spec.directive)
        None => source.objects
      }
  }
  if !tabs && board >= 0 && board < boards {
    for bi in 0..<boards {
      if bi != board && reachable[bi] {
        let (start, stop) = board_bounds(starts, bi, source.objects.length())
        for j = start; j < stop; j = j + 1 {
          if source.objects[j].kind == 53 {
            fail(
              board_message(
                predecessor, board, bi, true, "nested state machine is unsupported",
              ),
            )
          }
        }
      }
    }
  }
  check_nested_graph(
    graph_objects, all_clips, host_edges, parent_boards, predecessor, board, reachable,
  )
  let point_scope = !tabs &&
    !string_control &&
    !scalar_model &&
    !layout &&
    !solo
  check_rig_graph(graph_objects, all_clips, point_scope)
  let movie = @player.load(data)
  if empty_model {
    validate_empty_model_movie(movie, empty_model_name, empty_instance_name)
  }
  let b = require_board(movie, board, bindable_boards)
  if empty_model && b.view_model_id != 0 {
    fail("invalid ViewModel reference")
  }
  let clips = clips_json(all_clips, board)
  let definitions : Array[Json] = []
  if !tabs && board >= 0 && board < boards {
    for idx in 0..<boards {
      if reachable[idx] && idx != board {
        let (start, stop) = board_bounds(starts, idx, source.objects.length())
        let path = board_path(predecessor, board, idx)
        let definition = lower_definition(
          movie, source, start, stop, all_clips, idx, bindable_boards, path,
        ) catch {
          e =>
            fail(board_path_label(path) + ": " + failure_reason(e.to_string()))
        }
        definitions.push(definition)
      }
    }
  }
  let validation : Array[Json] = []
  fn validation_gate(obj : @rive.RivObject) -> Bool {
    if obj.kind is (128 | 169 | 168 | 654 | 658 | 155 | 117 | 115 | 118 | 114) {
      return true
    }
    if obj.get(350) is Some(_) || obj.get(536) is Some(_) {
      return true
    }
    if obj.kind == 65 {
      match obj.get(152) {
        Some(@rive.Uint(v)) => if v == 32U { return true }
        _ => ()
      }
    }
    false
  }
  if !tabs {
    for bi in 0..<boards {
      if bi != board && !reachable[bi] && !text_boards[bi] {
        let (start, stop) = board_bounds(starts, bi, source.objects.length())
        let mut has_event_records = false
        for j = start; j < stop; j = j + 1 {
          if validation_gate(source.objects[j]) {
            has_event_records = true
            break
          }
        }
        let is_parent = bi < parent_boards.length() && parent_boards[bi]
        if has_event_records || is_parent {
          let board_info = require_board(movie, bi, bindable_boards) catch {
            e =>
              fail(
                "artboard " +
                bi.to_string() +
                ": " +
                failure_reason(e.to_string()),
              )
          }
          let val_records = board_records_json(source.objects, start, stop)
          let val_clips = clips_json(all_clips, bi)
          validation.push({
            "board": bi,
            "parent": is_parent,
            "records": @json.to_json(val_records),
            "clips": @json.to_json(val_clips),
            "machines": @json.to_json(board_info.machines),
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
  let boolean_model_json = match boolean_spec {
    Some(spec) => ({ "path": spec.path, "initial": spec.initial } : Json)
    None => Json::null()
  }
  let scalar_model_json = match scalar_spec {
    Some(spec) => {
      let bindings : Array[Json] = spec.bindings.map(fn(binding) {
        let property = if binding.property == 37 { "color" } else { "number" }
        ({ "property": property, "target": binding.target } : Json)
      })
      let number_json = if spec.number_index >= 0 {
        if spec.timed {
          (
            {
              "path": spec.number_path,
              "initial": @json.to_json(spec.number_initial),
            } : Json)
        } else {
          (
            {
              "path": spec.number_path,
              "initial": @json.to_json(spec.number_initial),
              "options": spec.option_ids.length(),
            } : Json)
        }
      } else {
        Json::null()
      }
      (
        {
          "color": (
            {
              "path": spec.color_path,
              "initial": @json.to_json(spec.color_initial),
            } : Json),
          "number": number_json,
          "timed": spec.timed,
          "bindings": @json.to_json(bindings),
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
  let draws : Json = match scalar_spec {
    Some(spec) if spec.number_index >= 0 && !spec.timed =>
      @json.to_json(scalar_draws(movie, board, spec))
    Some(_) => @json.to_json(movie.vector_geometry(board~))
    None =>
      match string_spec {
        Some(spec) => @json.to_json(control_draws(movie, board, spec))
        None =>
          match solo_spec {
            Some(spec) if spec.shape >= 0 =>
              @json.to_json(path_solo_draws(movie, board, spec))
            Some(spec) if spec.animated =>
              @json.to_json(solo_draws(movie, board, spec))
            _ => @json.to_json(movie.vector_geometry(board~))
          }
      }
  }
  let layouts = if layout {
    @json.to_json(movie.play_static(board~).picture().layouts)
  } else {
    Json::null()
  }
  {
    "name": b.name,
    "width": b.width,
    "height": b.height,
    "defaultMachine": b.default_machine,
    "tabs": model,
    "string": string_model,
    "boolean": boolean_model_json,
    "scalar": scalar_model_json,
    "taps": taps,
    "records": @json.to_json(records),
    "clips": @json.to_json(clips),
    "machines": @json.to_json(b.machines),
    "draws": draws,
    "layouts": layouts,
    "definitions": @json.to_json(definitions),
    "validation": @json.to_json(validation),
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
