///|
/// Why: the whole file crosses this boundary, including unselected boards. The
/// compiler must not inherit the player's ability to ignore unknown records.
fn fields(kind : Int32, tabs : Bool) -> Array[Int32] raise {
  match kind {
    23 | 62 | 63 | 64 => []
    1 =>
      if tabs {
        [4, 7, 8, 9, 10, 11, 12, 18, 23, 196, 236, 494, 583]
      } else {
        [4, 7, 8, 9, 10, 11, 12, 18, 23, 196, 236]
      }
    2 => [4, 5, 13, 14, 15, 16, 17, 18]
    3 => [4, 5, 13, 14, 15, 16, 17, 18, 23]
    4 | 8 => [4, 5, 13, 14, 15, 16, 17, 20, 21, 123, 124]
    7 => [4, 5, 13, 14, 15, 16, 17, 20, 21, 31, 123, 124, 161, 162, 163, 164]
    51 | 52 => [4, 5, 13, 14, 15, 16, 17, 20, 21, 123, 124, 125, 126, 127]
    16 => [4, 5, 13, 14, 15, 16, 17, 32]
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
    30 => [67, 68, 70]
    37 => [67, 68, 88]
    53 => [55]
    56 => [138, 140]
    57 | 58 => [138]
    59 => [138, 141]
    61 => [149, 292]
    65 => [151, 152, 158]
    68 => [155]
    70 => [155, 156, 157]
    71 => [155, 156]
    75 => [165, 166]
    76 => [167]
    114 => [224, 225]
    115 => [227]
    117 => [227, 228]
    118 => [227, 229]
    _ if tabs => tab_fields(kind)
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
      keys.push([k.frame, value_json(k.value), k.interpolation is @rive.Linear])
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
fn lower(data : Bytes, board : Int32) -> Json raise {
  guard data.length() <= 1048576 else { fail("file exceeds 1 MiB") }
  let source = @rive.decode(data)
  guard source.objects.length() <= 8192 else { fail("record limit exceeded") }
  let tabs = source.objects.any(obj => obj.kind == 438)
  let defs : Array[@rive.RivObject] = []
  let components : Array[@rive.RivObject] = []
  let mut mask : @rive.RivObject? = None
  let mut current = -1
  let mut vertices = 0
  let mut projections = 0
  let records : Array[Json] = []
  for i, obj in source.objects {
    let allowed = fields(obj.kind, tabs)
    let definition = obj.kind is (438 | 445 | 435 | 439 | 437 | 432)
    if obj.kind == 1 {
      current += 1
    } else if obj.kind == 23 {
      guard i == 0 else { fail("misplaced backboard") }
    } else if definition {
      guard current < 0 else { fail("misplaced enum definition") }
      defs.push(obj)
    } else if current < 0 {
      fail("record outside artboard")
    }
    if obj.kind == 447 {
      check_enum_binding(obj)
    }
    if obj.kind == 42 {
      guard mask is None else {
        fail("multiple clipping shapes are unsupported")
      }
      mask = Some(obj)
    }
    let props : Map[String, Json] = Map([])
    for k, v in obj.props {
      guard allowed.contains(k) else {
        fail("unsupported property \{k} on " + @rive.type_name(obj.kind))
      }
      if k != 588 {
        props[k.to_string()] = value_json(v)
      }
    }
    for field in [16, 17] {
      if obj.get(field) is Some(@rive.Float32(scale)) && scale.abs() > 256 {
        fail("scale limit exceeded")
      }
    }
    if obj.kind is (30 | 37) && obj.get(68) is Some(@rive.Uint(v)) && v > 1U {
      fail("unsupported interpolation")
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
      records.push({ "kind": obj.kind, "props": @json.to_json(props) })
    }
  }
  guard !tabs || (current == 0 && board == 0) else {
    fail("enum tabs require a single artboard")
  }
  if mask is Some(m) {
    check_mask(components, m)
  }
  let movie = @player.load(data)
  guard movie.info.boards.get(board) is Some(b) else {
    fail("unknown artboard")
  }
  guard b.width > 0 && b.height > 0 else { fail("empty artboard") }
  guard b.warnings.is_empty() else { fail("unsupported " + b.warnings[0]) }
  let clips : Array[Json] = []
  for c in @rive.animations(source) {
    if c.artboard == board {
      clips.push(lower_clip(c))
    }
  }
  let model = if tabs { tab_model(movie, defs) } else { Json::null() }
  let draws = movie.vector_geometry(board~)
  {
    "name": b.name,
    "width": b.width,
    "height": b.height,
    "defaultMachine": b.default_machine,
    "tabs": model,
    "records": @json.to_json(records),
    "clips": @json.to_json(clips),
    "machines": @json.to_json(b.machines),
    "draws": @json.to_json(draws),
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
