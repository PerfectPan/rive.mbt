///|
/// A caller may load and inspect a second document before replacing a playing one.
pub struct Handle {
  priv movie : Result[@player.Movie, String]
  priv mut active : @player.Player?
}

///|
fn create_handle(data : Bytes) -> Handle {
  let file = @player.load(data) catch {
    err => return { movie: Err(err.to_string()), active: None, }
  }
  { movie: Ok(file), active: None, }
}

///|
fn Handle::describe(h : Handle) -> String {
  match h.movie {
    Ok(movie) => @json.to_json(movie.info).stringify()
    Err(message) => error_json(message)
  }
}

///|
fn Handle::select_player(
  h : Handle,
  board : Int32,
  clip : Int32,
  machine : Int32,
  still~ : Bool = false,
) -> String {
  guard h.movie is Ok(movie) else { return "No movie" }
  let next = try {
    if still {
      movie.play_static(board~)
    } else {
      movie.play(
        board~,
        clip?=if clip >= 0 { Some(clip) } else { None },
        machine?=if machine >= 0 { Some(machine) } else { None },
      )
    }
  } catch {
    e => return e.to_string()
  }
  h.active = Some(next)
  ""
}

///|
fn Handle::step(h : Handle, seconds : Double, seek : Bool) -> String {
  guard h.active is Some(p) else { return "No active artboard" }
  try {
    if seek {
      p.seek(seconds)
    } else {
      p.advance(seconds)
    }
  } catch {
    e => return e.to_string()
  }
  ""
}

///|
fn Handle::render(h : Handle, seconds : Double, seek : Bool) -> String {
  let error = h.step(seconds, seek)
  if error != "" {
    return error_json(error)
  }
  h.current()
}

///|
fn Handle::inputs(h : Handle) -> String {
  h.active_json(fn(p) { @json.to_json(p.input_values()) })
}

///|
fn Handle::set_value(h : Handle, id : Int32, value : Double) -> String {
  h.active_call(fn(p) raise { p.input(id, value) })
}

///|
fn Handle::pointer(h : Handle, id : Int32, event : Int32) -> Bool {
  h.active is Some(p) && p.pointer(id, event)
}

///|
fn Handle::asset_bytes(h : Handle, index : Int32) -> Bytes {
  h.movie_bytes(fn(movie) { movie.asset_bytes(index) })
}

///|
fn Handle::current(h : Handle) -> String {
  h.active_json(fn(p) { @json.to_json(p.picture()) })
}

///|
fn Handle::events(h : Handle) -> String {
  h.active_json(fn(p) { @json.to_json(p.events()) })
}

///|
fn Handle::take_events(h : Handle) -> String {
  h.active_json(fn(p) { @json.to_json(p.take_events()) })
}

///|
fn Handle::pointer_down(
  h : Handle,
  x : Double,
  y : Double,
  button : Int32,
) -> Bool {
  h.active is Some(p) && p.pointer_down(x, y, button~)
}

///|
fn Handle::pointer_up(
  h : Handle,
  x : Double,
  y : Double,
  button : Int32,
) -> Bool {
  h.active is Some(p) && p.pointer_up(x, y, button~)
}

///|
fn Handle::pointer_move(h : Handle, x : Double, y : Double) -> Bool {
  h.active is Some(p) && p.pointer_move(x, y)
}

///|
fn Handle::pointer_exit(h : Handle, x : Double, y : Double) -> Bool {
  h.active is Some(p) && p.pointer_exit(x, y)
}

///|
fn Handle::scroll(
  h : Handle,
  x : Double,
  y : Double,
  dx : Double,
  dy : Double,
) -> Bool {
  h.active is Some(p) && p.scroll(x, y, dx, dy)
}

///|
fn Handle::nested_input(h : Handle, path : String, name : String) -> String {
  guard h.active is Some(p) else { return error_json("No active artboard") }
  match p.nested_input(path, name) {
    Some(v) => ({ "value": v } : Json).stringify()
    None => ({ "value": Json::null() } : Json).stringify()
  }
}

///|
fn Handle::set_nested_input(
  h : Handle,
  path : String,
  name : String,
  value : Double,
) -> String {
  h.active_call(fn(p) raise { p.set_nested_input(path, name, value) })
}

///|
fn Handle::fire_nested_trigger(
  h : Handle,
  path : String,
  name : String,
) -> String {
  h.active_call(fn(p) raise { p.fire_nested_trigger(path, name) })
}

///|
fn Handle::fire_component_trigger(
  h : Handle,
  name : String,
  path : String,
) -> String {
  h.active_call(fn(p) raise { p.fire_component_trigger(name, path~) })
}

///|
fn Handle::font_bytes(h : Handle, index : Int32) -> Bytes {
  h.movie_bytes(fn(movie) { movie.font_bytes(index) })
}

///|
fn Handle::text_run(h : Handle, name : String, path : String) -> String {
  guard h.active is Some(p) else { return error_json("No active artboard") }
  let segments = parse_nested_path(path)
  match p.text_run(name, path=segments) {
    Some(value) => ({ "found": true, "value": value } : Json).stringify()
    None => ({ "found": false } : Json).stringify()
  }
}

///|
fn Handle::set_text_run(
  h : Handle,
  name : String,
  value : String,
  path : String,
) -> Bool {
  h.active is Some(p) &&
  p.set_text_run(name, value, path=parse_nested_path(path))
}

///|
fn Handle::set_text_run_by_id(h : Handle, id : Int32, value : String) -> Bool {
  h.active is Some(p) && p.set_text_run_by_id(id, value)
}

///|
fn Handle::text_runs_by_ids(h : Handle, ids_json : String) -> String {
  guard h.active is Some(p) else { return error_json("No active artboard") }
  let parsed = @json.parse(ids_json) catch { _ => return "[]" }
  guard parsed is Array(items) else { return "[]" }
  let out : Array[Json] = []
  for item in items {
    let entry : Json = match item {
      Number(n, ..) if n >= 0 && n <= 2147483647 && n.to_int().to_double() == n =>
        match p.text_run_by_id(n.to_int()) {
          Some(text) => @json.to_json(text)
          None => Json::null()
        }
      _ => Json::null()
    }
    out.push(entry)
  }
  @json.to_json(out).stringify()
}

///|
fn Handle::vm_properties(h : Handle, path : String) -> String {
  h.active_json(fn(p) { @json.to_json(p.vm_properties(path~)) })
}

///|
fn Handle::vm_get(h : Handle, path : String) -> String {
  guard h.active is Some(p) else { return error_json("No active artboard") }
  match p.vm_get(path) {
    Some(v) => ({ "value": @json.to_json(v) } : Json).stringify()
    None => ({ "value": Json::null() } : Json).stringify()
  }
}

///|
fn Handle::vm_set_image(h : Handle, path : String, index : Int32) -> String {
  h.active_call(fn(p) raise {
    let selection : Int32? = if index == -1 { None } else { Some(index) }
    p.vm_set_image(path, selection)
  })
}

///|
fn Handle::vm_set_number(h : Handle, path : String, value : Double) -> String {
  h.active_call(fn(p) raise { p.vm_set_number(path, value) })
}

///|
fn Handle::vm_set_string(h : Handle, path : String, value : String) -> String {
  h.active_call(fn(p) raise { p.vm_set_string(path, value) })
}

///|
fn Handle::vm_set_boolean(h : Handle, path : String, value : Bool) -> String {
  h.active_call(fn(p) raise { p.vm_set_boolean(path, value) })
}

///|
fn Handle::vm_set_color(h : Handle, path : String, argb : UInt32) -> String {
  h.active_call(fn(p) raise { p.vm_set_color(path, argb) })
}

///|
fn Handle::vm_set_enum(h : Handle, path : String, index : Int32) -> String {
  h.active_call(fn(p) raise { p.vm_set_enum(path, index) })
}

///|
fn Handle::vm_set_enum_name(h : Handle, path : String, name : String) -> String {
  h.active_call(fn(p) raise { p.vm_set_enum_name(path, name) })
}

///|
fn Handle::vm_set_artboard(h : Handle, path : String, index : Int32) -> String {
  h.active_call(fn(p) raise { p.vm_set_artboard(path, index) })
}

///|
fn Handle::vm_trigger(h : Handle, path : String) -> String {
  h.active_call(fn(p) raise { p.vm_trigger(path) })
}

///|
fn Handle::vm_list_length(h : Handle, path : String) -> String {
  guard h.active is Some(p) else { return error_json("No active artboard") }
  match p.vm_list_length(path) {
    Some(len) => ({ "length": len } : Json).stringify()
    None => ({ "length": Json::null() } : Json).stringify()
  }
}

///|
fn Handle::vm_list_insert(
  h : Handle,
  path : String,
  index : Int32,
  model : String,
  instance : String,
) -> String {
  h.list_action(fn(p) raise { p.vm_list_insert(path, index, model, instance~) })
}

///|
fn Handle::vm_list_remove(h : Handle, path : String, index : Int32) -> String {
  h.list_action(fn(p) raise { p.vm_list_remove(path, index) })
}

///|
fn Handle::vm_list_swap(
  h : Handle,
  path : String,
  first : Int32,
  second : Int32,
) -> String {
  h.list_action(fn(p) raise { p.vm_list_swap(path, first, second) })
}

///|
fn Handle::reset_view_model(h : Handle, name : String, blank : Bool) -> String {
  h.active_call(fn(p) raise { p.reset_view_model(name~, blank~) })
}

///|
fn Handle::component_prop(
  h : Handle,
  name : String,
  property : Int32,
  path : String,
) -> String {
  h.active_json(fn(p) {
    { "value": p.component_prop_json(name, property, path~) }
  })
}

///|
fn Handle::semantic_nodes(h : Handle) -> String {
  h.active_json(fn(p) { @json.to_json(p.semantic_nodes()) })
}

///|
fn Handle::semantic_action(h : Handle, key : String, action : String) -> Bool {
  h.active is Some(p) && p.semantic_action(key, action)
}

///|
fn Handle::focus_semantic(h : Handle, key : String) -> Bool {
  h.active is Some(p) && p.focus_semantic(key)
}

///|
fn Handle::focus_next(h : Handle) -> Bool {
  h.active is Some(p) && p.focus_next()
}

///|
fn Handle::focus_previous(h : Handle) -> Bool {
  h.active is Some(p) && p.focus_previous()
}

///|
fn Handle::clear_focus(h : Handle) -> Unit {
  if h.active is Some(p) {
    p.clear_focus()
  }
}

///|
fn Handle::has_focus(h : Handle) -> Bool {
  h.active is Some(p) && p.has_focus()
}

///|
fn Handle::has_focus_nodes(h : Handle) -> Bool {
  h.active is Some(p) && p.has_focus_nodes()
}

///|
fn Handle::focus_target(h : Handle, target : Int32, path : String) -> Bool {
  h.active is Some(p) && p.focus_target(target, path~)
}

///|
fn Handle::focus_bounds(h : Handle) -> String {
  guard h.active is Some(p) else { return error_json("No active artboard") }
  let b = p.focus_bounds()
  let bounds : Json = if b.length() == 4 {
    @json.to_json(b)
  } else {
    Json::null()
  }
  ({ "bounds": bounds } : Json).stringify()
}

///|
fn Handle::key_input(
  h : Handle,
  key : Int32,
  modifiers : Int32,
  is_down : Bool,
  repeat : Bool,
) -> Bool {
  h.active is Some(p) && p.key_input(key, modifiers~, is_down~, repeat~)
}

///|
fn Handle::key_input_with_system(
  h : Handle,
  key : Int32,
  modifiers : Int32,
  is_down : Bool,
  repeat : Bool,
  system_modifier : Int32,
) -> Bool {
  h.active is Some(p) &&
  p.key_input(key, modifiers~, is_down~, repeat~, system_modifier~)
}

///|
fn Handle::text_input(h : Handle, text : String) -> Bool {
  h.active is Some(p) && p.text_input(text)
}

///|
fn Handle::set_joystick(
  h : Handle,
  id : Int32,
  x : Double,
  y : Double,
  path : String,
) -> Bool {
  h.active is Some(p) && p.set_joystick(id, x, y, path~)
}

///|
fn Handle::submit_gamepads(h : Handle, data : Bytes) -> Bool {
  h.active is Some(p) && p.submit_gamepads(data)
}

///|
fn error_json(message : String) -> String {
  ({ "error": message } : Json).stringify()
}

///|
fn Handle::active_call(
  h : Handle,
  run : (@player.Player) -> Unit raise,
) -> String {
  guard h.active is Some(p) else { return "No active artboard" }
  run(p) catch {
    err => return err.to_string()
  }
  ""
}

///|
fn Handle::active_json(h : Handle, run : (@player.Player) -> Json) -> String {
  guard h.active is Some(p) else { return error_json("No active artboard") }
  run(p).stringify()
}

///|
fn Handle::list_action(
  h : Handle,
  run : (@player.Player) -> Bool raise,
) -> String {
  guard h.active is Some(p) else { return error_json("No active artboard") }
  let ok = run(p) catch { err => return error_json(err.to_string()) }
  ({ "ok": ok } : Json).stringify()
}

///|
fn Handle::movie_bytes(h : Handle, pick : (@player.Movie) -> Bytes?) -> Bytes {
  match h.movie {
    Ok(movie) => pick(movie).unwrap_or(b"")
    Err(_) => b""
  }
}

///|
fn parse_nested_path(raw : String) -> Array[String] {
  if raw.is_empty() {
    return []
  }
  let parsed = @json.parse(raw) catch { _ => return [raw] }
  match parsed {
    Array(items) => [ for item in items if item is String(s) => s ]
    String(s) => if s.is_empty() { [] } else { [s] }
    _ => []
  }
}
