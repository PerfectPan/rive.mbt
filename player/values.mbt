///|
priv struct Frame {
  objects : Array[@rive.RivObject]
  children : Array[Array[Int32]]
  pose : Map[(Int32, Int32), @rive.RivValue]
}

///|
fn number(raw : @rive.RivValue?, fallback : Double) -> Double {
  match raw {
    Some(@rive.Float32(v)) if v.is_finite() => v
    Some(@rive.Uint(v)) | Some(@rive.Color(v)) => v.to_double()
    Some(@rive.Flag(v)) => if v { 1.0 } else { 0.0 }
    _ => fallback
  }
}

///|
fn text(obj : @rive.RivObject, key : Int32) -> String {
  match obj.props.get(key) {
    Some(@rive.Text(name)) => name
    _ => ""
  }
}

///|
fn int_field(obj : @rive.RivObject, key : Int32, fallback : Int32) -> Int32 {
  match obj.props.get(key) {
    Some(@rive.Uint(v)) if v <= 2147483647U => v.reinterpret_as_int()
    _ => fallback
  }
}

///|
fn Frame::num(f : Frame, id : Int32, key : Int32, fallback : Double) -> Double {
  let value = match f.pose.get((id, key)) {
    Some(v) => Some(v)
    None => f.objects[id].props.get(key)
  }
  number(value, fallback)
}
