///|
fn decode_error_json(err : @rive.DecodeError) -> String {
  Json::object({ "error": @json.to_json(Show::to_string(err)) }).stringify()
}

///|
/// Return an empty string if a local, non-scripted file can be handed to the
/// optional Web SDK. The caller keeps and loads the exact bytes checked here.
#export_name("checkOfficial")
pub fn check_official(data : Bytes) -> String {
  let file = @rive.decode(data) catch { err => return Show::to_string(err) }
  let mut boards = 0
  for index, obj in file.objects {
    let name = @rive.type_name(obj.kind)
    if name == "" {
      return "Unknown Rive type \{obj.kind} at object \{index}"
    }
    // Why: load(..., false) disables the CDN, but the Web SDK still starts
    // scripts during import. A script asset can precede any artboard.
    if name.contains("Script") || name.contains("Shader") {
      return "Unsupported \{name} at object \{index}"
    }
    if obj.kind == 1 {
      boards += 1
    }
    for key, value in obj.props {
      let field = @rive.property_name(key)
      if field == "" || field == "scriptAssetId" {
        return "Unsupported property \{key} in \{name} at object \{index}"
      }
      if value is @rive.Float32(number) && !number.is_finite() {
        return "Non-finite \{name}.\{field} at object \{index}"
      }
    }
  }
  if boards == 0 {
    return "Missing artboard"
  }
  ""
}
