///|
#derive(ToJson)
priv struct LayoutField {
  index : Int32
  name : String
  property : String
  offset : Int32
  value : Double
}

///|
/// Return the nonzero, authored LayoutComponent coordinates with the location
/// of their little-endian Float32 values, in file order.
#export_name("layoutProperties")
pub fn layout_properties(data : Bytes) -> String {
  let (file, offsets) = @rive.decode_with_offsets(data, kind=409) catch {
    err =>
      return Json::object({ "error": @json.to_json(Show::to_string(err)) }).stringify()
  }
  let fields : Array[LayoutField] = []
  for index, obj in file.objects {
    if obj.kind != 409 {
      continue
    }
    let name = match obj.get(4) {
      Some(@rive.Text(text)) => text
      _ => ""
    }
    for key in [13, 14] {
      if obj.get(key) is Some(@rive.Float32(value)) &&
        value != 0.0 &&
        value.is_finite() &&
        offsets.get((index, key)) is Some(offset) {
        fields.push({
          index,
          name,
          property: @rive.property_name(key),
          offset,
          value,
        })
      }
    }
  }
  @json.to_json(fields).stringify()
}
