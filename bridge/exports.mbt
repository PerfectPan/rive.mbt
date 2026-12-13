///|
/// A caller may load and inspect a second document before replacing a playing one.
pub struct Handle {
  priv movie : Result[@player.Movie, String]
  priv mut active : @player.Player?
}

///|
#export_name("loadRive")
pub fn load_rive(data : Bytes) -> Handle {
  let file = @player.load(data) catch {
    err => return { movie: Err(err.to_string()), active: None, }
  }
  { movie: Ok(file), active: None, }
}

///|
fn error_json(message : String) -> String {
  ({ "error": message } : Json).stringify()
}

///|
#export_name("describeRive")
pub fn describe(h : Handle) -> String {
  match h.movie {
    Ok(movie) => @json.to_json(movie.info).stringify()
    Err(message) => error_json(message)
  }
}

///|
#export_name("selectRive")
pub fn select_player(
  h : Handle,
  board : Int32,
  clip : Int32,
  machine : Int32,
) -> String {
  guard h.movie is Ok(movie) else { return "No movie" }
  let next = movie.play(
    board~,
    clip?=if clip >= 0 { Some(clip) } else { None },
    machine?=if machine >= 0 { Some(machine) } else { None },
  ) catch {
    e => return e.to_string()
  }
  h.active = Some(next)
  ""
}

///|
#export_name("frameRive")
pub fn render(h : Handle, seconds : Double, seek : Bool) -> String {
  guard h.active is Some(p) else { return error_json("No active artboard") }
  try {
    if seek {
      p.seek(seconds)
    } else {
      p.advance(seconds)
    }
  } catch {
    e => return error_json(e.to_string())
  }
  @json.to_json(p.picture()).stringify()
}

///|
#export_name("inputRive")
pub fn set_value(h : Handle, id : Int32, value : Double) -> String {
  guard h.active is Some(p) else { return "No active artboard" }
  p.input(id, value) catch {
    err => return err.to_string()
  }
  ""
}

///|
#export_name("pointerRive")
pub fn pointer(h : Handle, id : Int32, event : Int32) -> Bool {
  guard h.active is Some(p) else { return false }
  p.pointer(id, event)
}

///|
/// Return raw in-band bytes for an image asset once at load time (empty when
/// absent or non-image) so hosts decode binary directly without per-frame Base64.
#export_name("assetBytesRive")
pub fn asset_bytes(h : Handle, index : Int32) -> Bytes {
  match h.movie {
    Ok(movie) =>
      match movie.asset_bytes(index) {
        Some(data) => data
        None => b""
      }
    Err(_) => b""
  }
}

///|
/// Inspect without ticking. Some blend states intentionally accumulate on
/// each clock event, including an explicit zero-second update.
#export_name("currentRive")
pub fn current(h : Handle) -> String {
  guard h.active is Some(p) else { return error_json("No active artboard") }
  @json.to_json(p.picture()).stringify()
}

///|
#export_name("eventsRive")
pub fn events(h : Handle) -> String {
  guard h.active is Some(p) else { return error_json("No active artboard") }
  @json.to_json(p.events()).stringify()
}

///|
#export_name("takeEventsRive")
pub fn take_events(h : Handle) -> String {
  guard h.active is Some(p) else { return error_json("No active artboard") }
  @json.to_json(p.take_events()).stringify()
}

///|
#export_name("pointerDownRive")
pub fn pointer_down(h : Handle, x : Double, y : Double, button : Int32) -> Bool {
  guard h.active is Some(p) else { return false }
  p.pointer_down(x, y, button~)
}

///|
#export_name("pointerUpRive")
pub fn pointer_up(h : Handle, x : Double, y : Double, button : Int32) -> Bool {
  guard h.active is Some(p) else { return false }
  p.pointer_up(x, y, button~)
}

///|
#export_name("pointerMoveRive")
pub fn pointer_move(h : Handle, x : Double, y : Double) -> Bool {
  guard h.active is Some(p) else { return false }
  p.pointer_move(x, y)
}

///|
#export_name("pointerExitRive")
pub fn pointer_exit(h : Handle, x : Double, y : Double) -> Bool {
  guard h.active is Some(p) else { return false }
  p.pointer_exit(x, y)
}

///|
#export_name("nestedInputRive")
pub fn nested_input(h : Handle, path : String, name : String) -> String {
  guard h.active is Some(p) else { return error_json("No active artboard") }
  match p.nested_input(path, name) {
    Some(v) => ({ "value": v } : Json).stringify()
    None => ({ "value": Json::null() } : Json).stringify()
  }
}

///|
#export_name("setNestedInputRive")
pub fn set_nested_input(
  h : Handle,
  path : String,
  name : String,
  value : Double,
) -> String {
  guard h.active is Some(p) else { return "No active artboard" }
  p.set_nested_input(path, name, value) catch {
    err => return err.to_string()
  }
  ""
}

///|
#export_name("fireNestedTriggerRive")
pub fn fire_nested_trigger(h : Handle, path : String, name : String) -> String {
  guard h.active is Some(p) else { return "No active artboard" }
  p.fire_nested_trigger(path, name) catch {
    err => return err.to_string()
  }
  ""
}

///|
/// Fetch raw embedded font bytes once by global FileAsset index.
/// Returns empty bytes when the index does not reference an embedded FontAsset.
#export_name("fontBytesRive")
pub fn font_bytes(h : Handle, index : Int32) -> Bytes {
  guard h.movie is Ok(movie) else { return b"" }
  match movie.font_bytes(index) {
    Some(b) => b
    None => b""
  }
}

///|
fn parse_nested_path(raw : String) -> Array[String] {
  if raw.is_empty() {
    return []
  }
  let parsed = @json.parse(raw) catch { _ => return [raw] }
  match parsed {
    Array(items) => {
      let out : Array[String] = []
      for item in items {
        if item is String(s) {
          out.push(s)
        }
      }
      out
    }
    String(s) => if s.is_empty() { [] } else { [s] }
    _ => []
  }
}

///|
#export_name("textRunRive")
pub fn text_run(h : Handle, name : String, path : String) -> String {
  guard h.active is Some(p) else { return error_json("No active artboard") }
  let segments = parse_nested_path(path)
  match p.text_run(name, path=segments) {
    Some(value) => ({ "found": true, "value": value } : Json).stringify()
    None => ({ "found": false } : Json).stringify()
  }
}

///|
#export_name("setTextRunRive")
pub fn set_text_run(
  h : Handle,
  name : String,
  value : String,
  path : String,
) -> Bool {
  guard h.active is Some(p) else { return false }
  let segments = parse_nested_path(path)
  p.set_text_run(name, value, path=segments)
}

///|
#export_name("setTextRunByIdRive")
pub fn set_text_run_by_id(h : Handle, id : Int32, value : String) -> Bool {
  guard h.active is Some(p) else { return false }
  p.set_text_run_by_id(id, value)
}

///|
#export_name("textRunsByIdsRive")
pub fn text_runs_by_ids(h : Handle, ids_json : String) -> String {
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
#export_name("vmPropertiesRive")
pub fn vm_properties(h : Handle, path : String) -> String {
  guard h.active is Some(p) else { return error_json("No active artboard") }
  @json.to_json(p.vm_properties(path~)).stringify()
}

///|
#export_name("vmGetRive")
pub fn vm_get(h : Handle, path : String) -> String {
  guard h.active is Some(p) else { return error_json("No active artboard") }
  match p.vm_get(path) {
    Some(v) => ({ "value": @json.to_json(v) } : Json).stringify()
    None => ({ "value": Json::null() } : Json).stringify()
  }
}

///|
#export_name("vmSetNumberRive")
pub fn vm_set_number(h : Handle, path : String, value : Double) -> String {
  guard h.active is Some(p) else { return "No active artboard" }
  p.vm_set_number(path, value) catch {
    err => return err.to_string()
  }
  ""
}

///|
#export_name("vmSetStringRive")
pub fn vm_set_string(h : Handle, path : String, value : String) -> String {
  guard h.active is Some(p) else { return "No active artboard" }
  p.vm_set_string(path, value) catch {
    err => return err.to_string()
  }
  ""
}

///|
#export_name("vmSetBooleanRive")
pub fn vm_set_boolean(h : Handle, path : String, value : Bool) -> String {
  guard h.active is Some(p) else { return "No active artboard" }
  p.vm_set_boolean(path, value) catch {
    err => return err.to_string()
  }
  ""
}

///|
#export_name("vmSetColorRive")
pub fn vm_set_color(h : Handle, path : String, argb : UInt32) -> String {
  guard h.active is Some(p) else { return "No active artboard" }
  p.vm_set_color(path, argb) catch {
    err => return err.to_string()
  }
  ""
}

///|
#export_name("vmSetEnumRive")
pub fn vm_set_enum(h : Handle, path : String, index : Int32) -> String {
  guard h.active is Some(p) else { return "No active artboard" }
  p.vm_set_enum(path, index) catch {
    err => return err.to_string()
  }
  ""
}

///|
#export_name("vmSetEnumNameRive")
pub fn vm_set_enum_name(h : Handle, path : String, name : String) -> String {
  guard h.active is Some(p) else { return "No active artboard" }
  p.vm_set_enum_name(path, name) catch {
    err => return err.to_string()
  }
  ""
}

///|
#export_name("vmTriggerRive")
pub fn vm_trigger(h : Handle, path : String) -> String {
  guard h.active is Some(p) else { return "No active artboard" }
  p.vm_trigger(path) catch {
    err => return err.to_string()
  }
  ""
}

///|
#export_name("resetViewModelRive")
pub fn reset_view_model(h : Handle, name : String, blank : Bool) -> String {
  guard h.active is Some(p) else { return "No active artboard" }
  p.reset_view_model(name~, blank~) catch {
    err => return err.to_string()
  }
  ""
}

///|
#export_name("componentPropRive")
pub fn component_prop(
  h : Handle,
  name : String,
  property : Int32,
  path : String,
) -> String {
  guard h.active is Some(p) else { return error_json("No active artboard") }
  ({ "value": p.component_prop_json(name, property, path~) } : Json).stringify()
}
