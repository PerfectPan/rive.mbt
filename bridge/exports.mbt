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
/// Inspect without ticking. Some blend states intentionally accumulate on
/// each clock event, including an explicit zero-second update.
#export_name("currentRive")
pub fn current(h : Handle) -> String {
  guard h.active is Some(p) else { return error_json("No active artboard") }
  @json.to_json(p.picture()).stringify()
}
