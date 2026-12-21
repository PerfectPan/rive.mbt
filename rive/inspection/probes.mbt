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
fn scan_selected_machine(
  file : @rive.RivFile,
  board : Int32,
  machine : Int32,
  visit : (Int32, @rive.RivObject) -> Bool,
) -> Unit {
  let mut art = -1
  let mut selected = -1
  for index, obj in file.objects {
    if obj.kind == 1 {
      art += 1
      selected = -1
      continue
    }
    if art != board {
      continue
    }
    if obj.kind == 53 {
      selected += 1
      continue
    }
    if selected != machine || machine < 0 {
      continue
    }
    if !visit(index, obj) {
      break
    }
  }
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
  let mut blend = -1
  let mut truncated = false
  scan_selected_machine(file, board, machine, (index, obj) => {
    match obj.kind {
      76 => {
        blend = input_id(obj, 167)
        true
      }
      57 | 61 | 62 | 63 | 64 | 73 | 528 => {
        blend = -1
        true
      }
      70 => {
        let input = input_id(obj, 155)
        if input >= 0 {
          match authored_number(obj, 157, 0.0) {
            Some(value) =>
              if !push_boundary(entries, input, value, index, "condition") {
                truncated = true
                false
              } else {
                true
              }
            None => true
          }
        } else {
          true
        }
      }
      75 =>
        if blend >= 0 {
          match authored_number(obj, 166, 0.0) {
            Some(value) =>
              if !push_boundary(entries, blend, value, index, "blend") {
                truncated = true
                false
              } else {
                true
              }
            None => true
          }
        } else {
          true
        }
      _ => true
    }
  })
  Json::object({
    "entries": @json.to_json(entries),
    "truncated": @json.to_json(truncated),
  }).stringify()
}

///|
#derive(ToJson)
priv struct MutableSite {
  object : Int32
  input : Int32
  offset : Int32
  value : Double
}

///|
/// Collect encoded numeric condition thresholds whose raw Float32 value can be
/// edited in place. Missing defaults, invalid values or inputs and offsets are
/// counted rather than emitted; the source bytes are never modified here.
#export_name("mutableSites")
pub fn mutable_sites(data : Bytes, board : Int32, machine : Int32) -> String {
  let (file, offsets) = @rive.decode_with_offsets(data, kind=70) catch {
    err =>
      return Json::object({ "error": @json.to_json(Show::to_string(err)) }).stringify()
  }
  let input_kinds : Array[String] = []
  let candidates : Array[MutableSite] = []
  let mut implicit_default = 0
  let mut invalid_value = 0
  let mut invalid_input = 0
  let mut missing_offset = 0
  let mut invalid_offset = 0
  let mut truncated_count = 0
  scan_selected_machine(file, board, machine, (index, obj) => {
    match obj.kind {
      56 => {
        input_kinds.push("number")
        true
      }
      58 => {
        input_kinds.push("trigger")
        true
      }
      59 => {
        input_kinds.push("boolean")
        true
      }
      70 => {
        match obj.get(157) {
          None => implicit_default += 1
          Some(@rive.Float32(x)) if x.is_finite() =>
            match offsets.get((index, 157)) {
              None => missing_offset += 1
              Some(offset) =>
                if offset < 0 || offset + 4 > data.length() {
                  invalid_offset += 1
                } else {
                  candidates.push({
                    object: index,
                    input: input_id(obj, 155),
                    offset,
                    value: x,
                  })
                }
            }
          Some(_) => invalid_value += 1
        }
        true
      }
      _ => true
    }
  })
  let entries : Array[MutableSite] = []
  for site in candidates {
    let input = site.input
    if input < 0 ||
      input >= input_kinds.length() ||
      input_kinds[input] != "number" {
      invalid_input += 1
    } else if entries.length() >= MAX_BOUNDARIES {
      truncated_count += 1
    } else {
      entries.push(site)
    }
  }
  Json::object({
    "entries": @json.to_json(entries),
    "omitted": Json::object({
      "implicitDefault": @json.to_json(implicit_default),
      "invalidValue": @json.to_json(invalid_value),
      "invalidInput": @json.to_json(invalid_input),
      "missingOffset": @json.to_json(missing_offset),
      "invalidOffset": @json.to_json(invalid_offset),
      "truncated": @json.to_json(truncated_count),
    }),
    "truncated": @json.to_json(truncated_count > 0),
  }).stringify()
}

///|
