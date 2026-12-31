///|
/// Why: scalar view-model bindings support only one root color property and an
/// optional number property bound to a Solo. Keep the authored model header a
/// closed shape so unrelated view models keep their earlier rejection and the
/// direct scalar subset stays explicit.
fn scalar_model_shape(objects : Array[@rive.RivObject]) -> Bool {
  guard objects.length() >= 6 && objects[0].kind == 23 else { return false }
  let mut i = 1
  if i < objects.length() && objects[i].kind == 534 {
    i += 1
  }
  guard i < objects.length() && objects[i].kind == 435 else { return false }
  i += 1
  let mut colors = 0
  let mut numbers = 0
  for _ in 0..<2 {
    if i < objects.length() && objects[i].kind is (431 | 440) {
      if objects[i].kind == 440 {
        colors += 1
      } else {
        numbers += 1
      }
      i += 1
    }
  }
  guard colors == 1 &&
    numbers <= 1 &&
    i < objects.length() &&
    objects[i].kind == 437 else {
    return false
  }
  i += 1
  let mut color_values = 0
  let mut number_values = 0
  for _ in 0..<2 {
    if i < objects.length() && objects[i].kind is (426 | 442) {
      if objects[i].kind == 426 {
        color_values += 1
      } else {
        number_values += 1
      }
      i += 1
    }
  }
  guard color_values == 1 &&
    number_values == numbers &&
    i < objects.length() &&
    objects[i].kind == 1 else {
    return false
  }
  true
}

///|
priv struct ScalarBinding {
  property : Int32
  target : Int32
}

///|
priv struct ScalarControlSpec {
  color_path : String
  color_initial : UInt32
  number_path : String
  number_initial : Double
  number_index : Int32
  timed : Bool
  bindings : Array[ScalarBinding]
  directives : Array[Int32]
  option_ids : Array[Int32]
}

///|
fn scalar_blocked_kind(kind : Int32) -> Bool {
  constraint_kind(kind) ||
  constraint_blocked_kind(kind) ||
  kind
  is (9
  | 40
  | 41
  | 42
  | 43
  | 44
  | 45
  | 46
  | 50
  | 92
  | 95
  | 96
  | 98
  | 114
  | 115
  | 117
  | 118
  | 128
  | 148
  | 155
  | 168
  | 169
  | 409
  | 431
  | 432
  | 433
  | 435
  | 437
  | 438
  | 439
  | 440
  | 442
  | 443
  | 445
  | 446
  | 448
  | 449
  | 471
  | 472
  | 474
  | 479
  | 481
  | 482
  | 485
  | 487
  | 534
  | 643
  | 654
  | 658
  | 668
  | 669
  | 670
  | 972)
}

///|
fn scalar_path_ok(obj : @rive.RivObject, index : Int32) -> Bool {
  if index == 0 {
    obj.get(588) == Some(@rive.Blob(b"\x00\x00"))
  } else if index == 1 {
    obj.get(588) == Some(@rive.Blob(b"\x00\x01"))
  } else {
    false
  }
}

///|
fn scalar_binding_flags_ok(obj : @rive.RivObject) -> Bool {
  match obj.get(587) {
    None => true
    Some(@rive.Uint(v)) => v == 0U
    _ => false
  }
}

///|
fn scalar_solo_default_ok(value : Double) -> Bool {
  value >= 0.0 && value <= 2147483647.0 && value.floor() == value
}

///|
fn validate_scalar_control(
  source : @rive.RivFile,
  board : Int32,
) -> ScalarControlSpec raise {
  let objects = source.objects
  let starts = board_starts(objects)
  guard starts.length() == 1 else {
    fail("scalar control requires a single artboard")
  }
  guard board == 0 else { fail("unknown artboard") }
  let start = starts[0]
  guard objects[start].get(583) == Some(@rive.Uint(0U)) else {
    fail("invalid scalar control root reference")
  }
  guard objects[start].kind == 1 else {
    fail("invalid scalar control artboard")
  }
  let timed = objects[1].kind == 534
  if timed {
    let converter = objects[1]
    for key, value in converter.props {
      match key {
        662 =>
          match value {
            @rive.Text(name) if name.length() <= 4096 => ()
            _ => fail("invalid scalar converter name")
          }
        756 =>
          match value {
            @rive.Float32(seconds) if seconds == 1.0 => ()
            _ => fail("unsupported scalar converter duration")
          }
        757 =>
          match value {
            @rive.Uint(1U) => ()
            _ => fail("unsupported scalar converter interpolation")
          }
        758 =>
          match value {
            @rive.Uint(v) if v == 0xFFFF_FFFFU => ()
            _ => fail("unsupported scalar converter easing")
          }
        _ => fail("unsupported scalar converter property")
      }
    }
  }
  let model_at = if timed { 2 } else { 1 }
  let mut i = if timed { 3 } else { 2 }
  let mut color_index = -1
  let mut number_index = -1
  let mut color_path = ""
  let mut number_path = ""
  let model_name = control_text(objects[model_at], 557, "model name")
  guard !model_name.contains("/") else { fail("invalid model path name") }
  let mut property_count = 0
  while i < start && objects[i].kind is (431 | 440) {
    let kind = objects[i].kind
    let path = control_text(objects[i], 557, "model property name")
    guard !path.contains("/") else { fail("invalid model path name") }
    if kind == 440 {
      guard color_index < 0 else { fail("duplicate scalar color property") }
      color_index = property_count
      color_path = path
    } else {
      guard number_index < 0 else { fail("duplicate scalar number property") }
      number_index = property_count
      number_path = path
    }
    property_count += 1
    i += 1
  }
  guard i < start && objects[i].kind == 437 else {
    fail("invalid scalar model instance")
  }
  let instance = objects[i]
  match instance.get(4) {
    None => ()
    Some(@rive.Text(name)) if name.length() <= 4096 && !name.contains("/") => ()
    _ => fail("invalid model instance name")
  }
  control_uint(instance, 566, 0U, "model instance reference")
  guard property_count >= 1 && property_count <= 2 && color_index >= 0 else {
    fail("scalar control requires one color property")
  }
  guard !timed || number_index >= 0 else {
    fail("timed scalar control requires one number property")
  }
  guard number_index < 0 || number_path != color_path else {
    fail("duplicate model property name")
  }
  i += 1
  let mut color_initial = 0xFF000000U
  let mut number_initial = 0.0
  let mut seen_color = false
  let mut seen_number = false
  while i < start && objects[i].kind is (426 | 442) {
    let obj = objects[i]
    if obj.kind == 426 {
      guard !seen_color else { fail("duplicate scalar color instance") }
      let reference = match obj.get(554) {
        Some(@rive.Uint(v)) if v <= 8192U => v.reinterpret_as_int()
        _ => fail("invalid scalar color property reference")
      }
      guard reference == color_index else {
        fail("invalid scalar color property reference")
      }
      color_initial = match obj.get(555) {
        None => 0xFF000000U
        Some(@rive.Color(v)) => v
        Some(@rive.Uint(v)) => v
        _ => fail("invalid scalar color initial value")
      }
      seen_color = true
    } else {
      guard number_index >= 0 else { fail("unexpected scalar number instance") }
      guard !seen_number else { fail("duplicate scalar number instance") }
      let reference = match obj.get(554) {
        Some(@rive.Uint(v)) if v <= 8192U => v.reinterpret_as_int()
        _ => fail("invalid scalar number property reference")
      }
      guard reference == number_index else {
        fail("invalid scalar number property reference")
      }
      number_initial = match obj.get(575) {
        None => 0.0
        Some(@rive.Float32(v)) if v.is_finite() => v
        Some(@rive.Uint(v)) => v.to_double()
        Some(@rive.Color(v)) => v.to_double()
        Some(@rive.Flag(v)) => if v { 1.0 } else { 0.0 }
        _ => fail("invalid scalar number initial value")
      }
      guard number_initial.is_finite() else {
        fail("invalid scalar number initial value")
      }
      seen_number = true
    }
    i += 1
  }
  guard i == start && seen_color && (number_index < 0 || seen_number) else {
    fail("invalid scalar model instance values")
  }
  if number_index >= 0 && !timed && !scalar_solo_default_ok(number_initial) {
    fail("invalid Solo number default")
  }
  let stop = objects.length()
  for j = start + 1; j < stop; j = j + 1 {
    let kind = objects[j].kind
    if kind == 447 {
      continue
    }
    if scalar_blocked_kind(kind) {
      fail("unsupported scalar record \{kind} " + @rive.type_name(kind))
    }
  }
  let raw_ids = component_raw_ids(objects, start, stop)
  let n = raw_ids.length()
  guard n > 0 && objects[raw_ids[0]].kind == 1 else {
    fail("invalid scalar control artboard")
  }
  let compact_of_raw : Map[Int32, Int32] = Map([])
  for idx, raw in raw_ids {
    compact_of_raw[raw] = idx
  }
  let mut solo = -1
  for idx = 1; idx < n; idx = idx + 1 {
    if objects[raw_ids[idx]].kind == 147 {
      guard solo < 0 else { fail("scalar control requires one Solo") }
      solo = idx
    }
  }
  let option_ids : Array[Int32] = []
  if timed {
    guard solo < 0 else { fail("unsupported scalar Solo") }
  } else if number_index >= 0 {
    guard solo > 0 else { fail("scalar number property requires one Solo") }
    let solo_obj = objects[raw_ids[solo]]
    let parent = component_parent_id(solo_obj, n)
    guard parent >= 0 &&
      (
        parent == 0 ||
        (parent < n && objects[raw_ids[parent]].kind is (1 | 2 | 3))
      ) else {
      fail("invalid Solo parent")
    }
    let active_id = match solo_obj.get(296) {
      Some(@rive.Uint(v)) if v > 0U && v <= 8192U && v.reinterpret_as_int() < n =>
        v.reinterpret_as_int()
      _ => fail("invalid Solo active option")
    }
    for idx = 1; idx < n; idx = idx + 1 {
      let obj = objects[raw_ids[idx]]
      if component_parent_id(obj, n) == solo {
        guard obj.kind == 3 else { fail("unsupported Solo child \{obj.kind}") }
        option_ids.push(idx)
      }
    }
    guard option_ids.length() >= 2 && option_ids.length() <= 64 else {
      fail("invalid Solo option count")
    }
    guard option_ids.contains(active_id) else {
      fail("invalid Solo active option")
    }
    let parents : Array[Int32] = Array::makei(n, fn(idx) {
      if idx == 0 {
        0
      } else {
        component_parent_id(objects[raw_ids[idx]], n)
      }
    })
    for idx = 1; idx < n; idx = idx + 1 {
      let mut at = idx
      let mut in_solo = false
      for _ in 0..<128 {
        if at <= 0 {
          break
        }
        if at == solo || component_parent_id(objects[raw_ids[at]], n) == solo {
          in_solo = true
          break
        }
        at = parents[at]
        if at < 0 {
          break
        }
      }
      if in_solo {
        match objects[raw_ids[idx]].get(18) {
          None => ()
          Some(@rive.Float32(v)) if v.is_finite() && v > 0.0 => ()
          _ => fail("unsupported Solo option opacity")
        }
      }
    }
  } else {
    guard solo < 0 else { fail("unsupported scalar Solo") }
  }
  let mut comp_stop = stop
  for j = start; j < stop; j = j + 1 {
    if objects[j].kind is (31 | 53) {
      comp_stop = j
      break
    }
  }
  let bindings : Array[ScalarBinding] = []
  let directives : Array[Int32] = []
  let color_targets : Map[Int32, Bool] = Map([])
  let number_targets : Map[Int32, Bool] = Map([])
  for j = start + 1; j < comp_stop; j = j + 1 {
    let obj = objects[j]
    if obj.kind != 447 {
      continue
    }
    directives.push(j)
    guard scalar_binding_flags_ok(obj) else {
      fail("invalid scalar binding flags")
    }
    match obj.get(660) {
      Some(@rive.Uint(0U)) if timed => ()
      None if !timed => ()
      _ => fail("unsupported scalar binding converter")
    }
    guard j > start + 1 else { fail("invalid scalar binding placement") }
    let target_raw = j - 1
    let target_obj = objects[target_raw]
    let target = match compact_of_raw.get(target_raw) {
      Some(value) => value
      None => fail("invalid scalar binding target")
    }
    match obj.get(586) {
      Some(@rive.Uint(37U)) => {
        guard target_obj.kind == 18 else {
          fail("invalid scalar color binding target")
        }
        guard scalar_path_ok(obj, color_index) else {
          fail("invalid scalar binding path")
        }
        guard !color_targets.contains(target) else {
          fail("duplicate scalar color binding")
        }
        color_targets[target] = true
        bindings.push({ property: 37, target, })
      }
      Some(@rive.Uint(296U)) => {
        guard !timed else { fail("invalid scalar binding property") }
        guard number_index >= 0 else {
          fail("unexpected scalar number binding")
        }
        guard target_obj.kind == 147 && target == solo else {
          fail("invalid scalar number binding target")
        }
        guard scalar_path_ok(obj, number_index) else {
          fail("invalid scalar binding path")
        }
        guard !number_targets.contains(target) else {
          fail("duplicate scalar number binding")
        }
        number_targets[target] = true
        bindings.push({ property: 296, target, })
      }
      Some(@rive.Uint(13U)) if timed => {
        guard number_index >= 0 else {
          fail("unexpected scalar number binding")
        }
        guard target_obj.kind == 3 else {
          fail("invalid scalar number binding target")
        }
        guard scalar_path_ok(obj, number_index) else {
          fail("invalid scalar binding path")
        }
        guard !number_targets.contains(target) else {
          fail("duplicate scalar number binding")
        }
        number_targets[target] = true
        bindings.push({ property: 13, target, })
      }
      _ => fail("invalid scalar binding property")
    }
  }
  for j = comp_stop; j < stop; j = j + 1 {
    if objects[j].kind == 447 {
      fail("unsupported scalar machine binding")
    }
  }
  let color_count = bindings
    .filter(fn(binding) { binding.property == 37 })
    .length()
  let number_count = bindings
    .filter(fn(binding) { binding.property != 37 })
    .length()
  if timed {
    guard color_count == 1 && number_count == 1 else {
      fail("timed scalar control requires one color and one number binding")
    }
  } else {
    guard color_count > 0 else { fail("scalar color requires a binding") }
    if number_index >= 0 {
      guard number_count == 1 else {
        fail("scalar number requires one Solo binding")
      }
    } else {
      guard number_count == 0 else { fail("unexpected scalar number binding") }
    }
  }
  let clips = @rive.animations(source)
  for clip in clips {
    for track in clip.tracks {
      for binding in bindings {
        if binding.property == 37 &&
          track.target == binding.target &&
          track.property == 37 {
          fail("unsupported scalar color animation")
        }
        if binding.property == 296 &&
          track.target == binding.target &&
          track.property == 296 {
          fail("unsupported scalar Solo animation")
        }
        if binding.property == 13 &&
          track.target == binding.target &&
          track.property == 13 {
          fail("unsupported scalar number animation")
        }
      }
    }
  }
  {
    color_path,
    color_initial,
    number_path,
    number_initial,
    number_index,
    timed,
    bindings,
    directives,
    option_ids,
  }
}

///|
fn aligned_scalar_objects(
  objects : Array[@rive.RivObject],
  directives : Array[Int32],
) -> Array[@rive.RivObject] {
  let skipped : Map[Int32, Bool] = Map([])
  for directive in directives {
    skipped[directive] = true
  }
  [
    for i, obj in objects if !skipped.contains(i) => obj
  ]
}

///|
fn aligned_scalar_file(
  source : @rive.RivFile,
  objects : Array[@rive.RivObject],
) -> @rive.RivFile {
  {
    major: source.major,
    minor: source.minor,
    file_id: source.file_id,
    toc: source.toc,
    objects,
  }
}

///|
fn scalar_draws(
  movie : @player.Movie,
  board : Int32,
  spec : ScalarControlSpec,
) -> Array[@player.Draw] raise {
  sampled_option_draws(movie, board, spec.option_ids.length(), -1, fn(
    player,
    ordinal,
  ) -> Unit raise {
    player.vm_set_number(spec.number_path, ordinal.to_double())
  })
}
