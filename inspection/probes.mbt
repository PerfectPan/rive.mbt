///|
const MAX_BOUNDARIES : Int32 = 512

///|
#derive(ToJson)
priv struct Boundary {
  input : Int32
  value : Double
  object : Int32
  kind : String
}

///|
fn input_id(record : @rive.RivObject, key : Int32) -> Int32 {
  match record.get(key) {
    Some(@rive.Uint(n)) if n <= 2147483647U => n.reinterpret_as_int()
    _ => -1
  }
}

///|
fn authored_number(
  record : @rive.RivObject,
  key : Int32,
  default_value : Double,
) -> Double? {
  match record.get(key) {
    Some(@rive.Float32(x)) if x.is_finite() => Some(x)
    None => Some(default_value)
    _ => None
  }
}

///|
fn push_boundary(
  entries : Array[Boundary],
  input : Int32,
  value : Double,
  object : Int32,
  kind : String,
) -> Bool {
  if entries.length() >= MAX_BOUNDARIES {
    return false
  }
  entries.push({ input, value, object, kind, })
  true
}

///|
/// Collect authored numeric thresholds for one artboard and state machine.
/// Object indices refer to the file, input indices to the selected machine.
#export_name("numericBoundaries")
pub fn numeric_boundaries(
  data : Bytes,
  board : Int32,
  machine : Int32,
) -> String {
  let file = @rive.decode(data) catch {
    err =>
      return Json::object({ "error": @json.to_json(Show::to_string(err)) }).stringify()
  }
  let entries : Array[Boundary] = []
  let mut art = -1
  let mut selected = -1
  let mut blend = -1
  let mut truncated = false
  for index, obj in file.objects {
    if obj.kind == 1 {
      art += 1
      selected = -1
      blend = -1
      continue
    }
    if art != board {
      continue
    }
    if obj.kind == 53 {
      selected += 1
      blend = -1
      continue
    }
    if selected != machine || machine < 0 {
      continue
    }
    match obj.kind {
      76 => blend = input_id(obj, 167)
      57 | 61 | 62 | 63 | 64 | 73 | 528 => blend = -1
      70 => {
        let input = input_id(obj, 155)
        if input >= 0 {
          match authored_number(obj, 157, 0.0) {
            Some(value) =>
              if !push_boundary(entries, input, value, index, "condition") {
                truncated = true
                break
              }
            None => ()
          }
        }
      }
      75 =>
        if blend >= 0 {
          match authored_number(obj, 166, 0.0) {
            Some(value) =>
              if !push_boundary(entries, blend, value, index, "blend") {
                truncated = true
                break
              }
            None => ()
          }
        }
      _ => ()
    }
  }
  Json::object({
    "entries": @json.to_json(entries),
    "truncated": @json.to_json(truncated),
  }).stringify()
}
