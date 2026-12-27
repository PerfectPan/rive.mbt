// Why: JS passes Handle directly. Wasm-GC passes indices, but MoonBit
// callers on both targets can refer to the public Handle type.

///|
/// A caller may load and inspect a second document before replacing a playing one.
#warnings("-missing_priv")
struct Handle {
  movie : Result[@player.Movie, String]
  mut active : @player.Player?
}

///|
fn create_handle(data : Bytes) -> Handle {
  let file = @player.load(data) catch {
    err => return { movie: Err(err.to_string()), active: None, }
  }
  { movie: Ok(file), active: None, }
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
  h.active_call(fn(p) raise {
    if seek {
      p.seek(seconds)
    } else {
      p.advance(seconds)
    }
  })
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
fn Handle::font_bytes(h : Handle, index : Int32) -> Bytes {
  h.movie_bytes(fn(movie) { movie.font_bytes(index) })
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
/// Why: Option's JSON representation wraps a present value in an array.
/// The bridge exposes a scalar or object directly and null for a miss.
fn[T : ToJson] optional_json(value : T?) -> Json {
  match value {
    Some(v) => @json.to_json(v)
    None => Json::null()
  }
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
