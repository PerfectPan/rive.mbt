///|
/// Why: the single rooted string model is a closed authored shape. Keep it out
/// of ordinary vector compilation so malformed view models keep their previous
/// first rejection and the supported subset stays explicit.
fn string_prefix(objects : Array[@rive.RivObject]) -> Bool {
  objects.length() >= 6 &&
  objects[0].kind == 23 &&
  objects[1].kind == 435 &&
  objects[2].kind == 443 &&
  objects[3].kind == 437 &&
  objects[4].kind == 433 &&
  objects[5].kind == 1
}

///|
fn has_string_defs(objects : Array[@rive.RivObject]) -> Bool {
  guard string_prefix(objects) else { return false }
  for i = 6; i < objects.length(); i = i + 1 {
    let kind = objects[i].kind
    if kind is (31 | 53) {
      return false
    }
    if kind == 147 {
      return true
    }
  }
  false
}

///|
fn component_parent_id(obj : @rive.RivObject, n : Int32) -> Int32 {
  match obj.get(5) {
    None => 0
    Some(@rive.Uint(v)) if v <= 8192U && v.reinterpret_as_int() < n =>
      v.reinterpret_as_int()
    _ => -1
  }
}

///|
fn component_raw_ids(
  objects : Array[@rive.RivObject],
  start : Int32,
  stop : Int32,
) -> Array[Int32] {
  let out : Array[Int32] = []
  for j = start; j < stop; j = j + 1 {
    let kind = objects[j].kind
    if kind is (31 | 53) {
      break
    }
    if j > start && kind is (446 | 447 | 643) {
      continue
    }
    out.push(j)
  }
  out
}

///|
fn control_text(
  obj : @rive.RivObject,
  key : Int32,
  what : String,
) -> String raise {
  match obj.get(key) {
    Some(@rive.Text(s)) if !s.is_empty() && s.length() <= 4096 => s
    _ => fail("invalid " + what)
  }
}

///|
fn control_fields(kind : Int32) -> Array[Int32] raise {
  match kind {
    435 | 443 => [557]
    437 => [4, 566]
    433 => [554, 561]
    147 => [4, 5, 296]
    447 => [586, 587, 588]
    471 => [635]
    487 => []
    _ => fail("unsupported record \{kind} " + @rive.type_name(kind))
  }
}

///|
fn control_uint(
  obj : @rive.RivObject,
  key : Int32,
  expected : UInt32,
  what : String,
) -> Unit raise {
  match obj.get(key) {
    Some(@rive.Uint(v)) if v == expected => ()
    _ => fail("invalid " + what)
  }
}

///|
fn string_model_defs(
  objects : Array[@rive.RivObject],
  start : Int32,
) -> (String, String) raise {
  guard start == 5 && string_prefix(objects) else {
    fail("invalid string model definitions")
  }
  let model_name = control_text(objects[1], 557, "model name")
  let path = control_text(objects[2], 557, "model property name")
  let instance_name = control_text(objects[3], 4, "model instance name")
  guard !model_name.contains("/") &&
    !path.contains("/") &&
    !instance_name.contains("/") else {
    fail("invalid model path name")
  }
  control_uint(objects[3], 566, 0U, "model instance reference")
  control_uint(objects[4], 554, 0U, "model property reference")
  let initial = control_text(objects[4], 561, "model initial value")
  (path, initial)
}

///|
priv struct ControlOption {
  id : Int32
  name : String
}

///|
priv struct StringControlSpec {
  path : String
  initial : String
  solo : Int32
  active : Int32
  options : Array[ControlOption]
  directive : Int32
}

///|
fn string_binding_path(obj : @rive.RivObject) -> Unit raise {
  guard obj.get(588) == Some(@rive.Blob(b"\x00\x00")) else {
    fail("invalid string binding path")
  }
}

///|
fn validate_string_control(
  source : @rive.RivFile,
  board : Int32,
) -> StringControlSpec raise {
  let objects = source.objects
  let starts = board_starts(objects)
  guard starts.length() == 1 else {
    fail("string control requires a single artboard")
  }
  guard board == 0 else { fail("unknown artboard") }
  let start = starts[0]
  match objects[start].get(583) {
    Some(@rive.Uint(v)) if v == 0U => ()
    _ => fail("invalid string control root reference")
  }
  let stop = objects.length()
  let (path, initial) = string_model_defs(objects, start)
  let raw_ids = component_raw_ids(objects, start, stop)
  let n = raw_ids.length()
  guard n > 0 && objects[raw_ids[0]].kind == 1 else {
    fail("invalid string control artboard")
  }
  guard objects[start].get(494) is None else {
    fail("unsupported string control layout style")
  }
  let mut semantic_count = 0
  for i in 1..<n {
    let kind = objects[raw_ids[i]].kind
    guard !(kind is (40 | 41 | 43 | 44 | 45 | 46)) else {
      fail("unsupported rig component in string control")
    }
    guard !(kind is (42 | 48 | 49 | 92 | 96 | 128 | 409 | 420 | 451 | 452 | 559)) else {
      fail("unsupported string control component \{kind}")
    }
    if kind == 668 {
      semantic_count += 1
    }
  }
  guard semantic_count == 1 else {
    fail("string control requires one semantic target")
  }
  let mut solo = -1
  for i in 1..<n {
    if objects[raw_ids[i]].kind == 147 {
      guard solo < 0 else { fail("string control requires one Solo") }
      solo = i
    }
  }
  guard solo > 0 else { fail("string control requires one Solo") }
  let solo_obj = objects[raw_ids[solo]]
  let parent = component_parent_id(solo_obj, n)
  guard parent == 0 ||
    (parent > 0 && parent < n && objects[raw_ids[parent]].kind is (1 | 2 | 3)) else {
    fail("invalid Solo parent")
  }
  let mut active_id = -1
  match solo_obj.get(296) {
    Some(@rive.Uint(v)) if v <= 8192U => active_id = v.reinterpret_as_int()
    _ => fail("invalid Solo active option")
  }
  let options : Array[ControlOption] = []
  let names : Map[String, Bool] = Map([])
  for i in 1..<n {
    let obj = objects[raw_ids[i]]
    if component_parent_id(obj, n) == solo {
      guard obj.kind == 2 else { fail("unsupported Solo child \{obj.kind}") }
      let name = control_text(obj, 4, "Solo option name")
      guard !names.contains(name) else { fail("duplicate Solo option name") }
      names[name] = true
      options.push({ id: i, name, })
    }
  }
  guard options.length() >= 2 && options.length() <= 64 else {
    fail("invalid Solo option count")
  }
  let mut active = -1
  for i, option in options {
    if option.id == active_id {
      active = i
    }
  }
  guard active >= 0 else { fail("invalid Solo active option") }
  // Why: inactive option geometry is collected through static playback, so a
  // hidden option would silently lose its draws. Reject non-positive opacity.
  let parents : Array[Int32] = Array::makei(n, fn(i) {
    if i == 0 {
      0
    } else {
      component_parent_id(objects[raw_ids[i]], n)
    }
  })
  for i in 1..<n {
    let mut at = i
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
      match objects[raw_ids[i]].get(18) {
        None => ()
        Some(@rive.Float32(v)) if v.is_finite() && v > 0.0 => ()
        _ => fail("unsupported Solo option opacity")
      }
    }
  }
  // The component binding must immediately follow the Solo and must not claim
  // a component slot; machine-side binds belong to the listener action.
  let mut comp_stop = stop
  for j = start; j < stop; j = j + 1 {
    if objects[j].kind is (31 | 53) {
      comp_stop = j
      break
    }
  }
  let solo_raw = raw_ids[solo]
  let mut bindings = 0
  let mut directive = -1
  for j = start + 1; j < comp_stop; j = j + 1 {
    let obj = objects[j]
    if obj.kind is (446 | 643) {
      fail("unsupported binding record \{obj.kind}")
    }
    if obj.kind == 447 {
      bindings += 1
      guard j == solo_raw + 1 else { fail("invalid string binding placement") }
      directive = j
      control_uint(obj, 586, 296U, "string binding property")
      match obj.get(587) {
        None => ()
        Some(@rive.Uint(v)) if v == 0U => ()
        _ => fail("invalid string binding flags")
      }
      string_binding_path(obj)
    }
  }
  guard bindings == 1 && directive >= 0 else {
    fail("invalid string binding count")
  }
  let mut machines = 0
  let mut listeners = 0
  let mut values = 0
  let mut actions = 0
  let mut listener_binds = 0
  for j = comp_stop; j < stop; j = j + 1 {
    let obj = objects[j]
    match obj.kind {
      53 => machines += 1
      654 => listeners += 1
      471 => values += 1
      487 => actions += 1
      447 => {
        listener_binds += 1
        control_uint(obj, 586, 635U, "string listener binding property")
        control_uint(obj, 587, 1U, "string listener binding flags")
        string_binding_path(obj)
      }
      _ => ()
    }
  }
  guard machines == 1 &&
    listeners == 1 &&
    values == 1 &&
    actions == 1 &&
    listener_binds == 1 else {
    fail("string control requires one state machine and one listener")
  }
  { path, initial, solo, active, options, directive, }
}

///|
fn aligned_control_objects(
  objects : Array[@rive.RivObject],
  directive : Int32,
) -> Array[@rive.RivObject] {
  let out : Array[@rive.RivObject] = []
  for i, obj in objects {
    if i == directive {
      continue
    }
    out.push(obj)
  }
  out
}

///|
fn control_draw_order(a : @player.Draw, b : @player.Draw) -> Int32 {
  if a.id == b.id {
    0
  } else if a.id == 0 {
    -1
  } else if b.id == 0 {
    1
  } else {
    b.id.compare(a.id)
  }
}

///|
/// Why: vector_geometry keeps only the Solo child selected in the authored
/// pose. Static playback with a selected option collects every option draw set
/// in authored draw order. Work is bounded by the validated 64-option limit and
/// the file record limit.
fn sampled_option_draws(
  movie : @player.Movie,
  board : Int32,
  count : Int32,
  skip : Int32,
  select : (@player.Player, Int32) -> Unit raise,
) -> Array[@player.Draw] raise {
  let merged : Array[@player.Draw] = []
  let seen : Map[Int32, Bool] = Map([])
  fn merge(draws : Array[@player.Draw]) -> Unit {
    for d in draws {
      if d.id >= 0 &&
        d.text is None &&
        d.image is None &&
        d.surface is None &&
        !seen.contains(d.id) {
        seen[d.id] = true
        merged.push(d)
      }
    }
  }
  merge(movie.vector_geometry(board~))
  for index in 0..<count {
    if index == skip {
      continue
    }
    let player = movie.play_static(board~)
    select(player, index)
    player.advance(0.0)
    merge(player.picture().draws)
  }
  merged.sort_by(control_draw_order)
  merged
}

///|
fn control_draws(
  movie : @player.Movie,
  board : Int32,
  spec : StringControlSpec,
) -> Array[@player.Draw] raise {
  sampled_option_draws(movie, board, spec.options.length(), spec.active, fn(
    player,
    index,
  ) -> Unit raise {
    player.vm_set_string(spec.path, spec.options[index].name)
  })
}

///|
fn boolean_prefix(objects : Array[@rive.RivObject]) -> Bool {
  objects.length() >= 6 &&
  objects[0].kind == 23 &&
  objects[1].kind == 435 &&
  objects[2].kind == 448 &&
  objects[3].kind == 437 &&
  objects[4].kind == 449 &&
  objects[5].kind == 1
}

///|
priv struct BooleanModelSpec {
  path : String
  initial : Bool
}

///|
/// Why: direct Boolean transitions can only be modelled on the single-root
/// ordinary vector subset. Incompatible families fail here even when a mode
/// other than the state machine is selected.
fn boolean_blocked_kind(kind : Int32) -> Bool {
  constraint_kind(kind) ||
  constraint_blocked_kind(kind) ||
  kind
  is (114
  | 115
  | 117
  | 118
  | 147
  | 171
  | 446
  | 643
  | 654
  | 658
  | 669
  | 670
  | 92
  | 95
  | 96
  | 98
  | 148
  | 972)
}

///|
fn validate_boolean_model(
  source : @rive.RivFile,
  board : Int32,
) -> BooleanModelSpec raise {
  let objects = source.objects
  guard boolean_prefix(objects) else {
    fail("invalid boolean model definitions")
  }
  let starts = board_starts(objects)
  guard starts.length() == 1 else {
    fail("boolean property requires a single artboard")
  }
  guard board == 0 else { fail("unknown artboard") }
  guard starts[0] == 5 && objects[5].kind == 1 else {
    fail("invalid boolean model definitions")
  }
  let model_name = control_text(objects[1], 557, "model name")
  let path = control_text(objects[2], 557, "model property name")
  let instance_name = control_text(objects[3], 4, "model instance name")
  guard !model_name.contains("/") &&
    !path.contains("/") &&
    !instance_name.contains("/") else {
    fail("invalid model path name")
  }
  control_uint(objects[3], 566, 0U, "model instance reference")
  control_uint(objects[4], 554, 0U, "model property reference")
  guard objects[5].get(583) == Some(@rive.Uint(0U)) else {
    fail("invalid ViewModel reference")
  }
  let initial = match objects[4].get(593) {
    None => false
    Some(@rive.Flag(value)) => value
    _ => fail("invalid boolean initial value")
  }
  for obj in objects {
    let kind = obj.kind
    if boolean_blocked_kind(kind) {
      fail(
        "unsupported boolean property record \{kind} " + @rive.type_name(kind),
      )
    }
  }
  { path, initial, }
}

///|
fn check_boolean_binding(obj : @rive.RivObject) -> Unit raise {
  guard obj.get(586) == Some(@rive.Uint(634U)) else {
    fail("invalid boolean binding property")
  }
  match obj.get(587) {
    None => ()
    Some(@rive.Uint(0U)) => ()
    _ => fail("invalid boolean binding flags")
  }
  guard obj.get(588) == Some(@rive.Blob(b"\x00\x00")) else {
    fail("invalid boolean binding path")
  }
}
