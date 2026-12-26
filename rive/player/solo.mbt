///|
/// Property/metadata children attached to a Solo (constraints, clipping shapes,
/// layer masks, focus/semantic data) inherit the Solo's own collapse state
/// instead of competing as mutually exclusive options.
fn is_solo_property_child(kind : Int32) -> Bool {
  match kind {
    42
    | 79
    | 80
    | 81
    | 82
    | 83
    | 85
    | 86
    | 87
    | 88
    | 89
    | 90
    | 154
    | 165
    | 520
    | 521
    | 522
    | 625
    | 653
    | 668 => true
    _ => false
  }
}

///|
/// The pose stores a component ID. A binding selects an option by its
/// zero-based ordinal or name, and leaves the selection alone on a miss.
fn Frame::select_solo(
  self : Frame,
  id : Int32,
  value : DataVal,
  store : VmStore,
) -> Unit {
  guard self.index.solo_options.get(id) is Some(options) else { return }
  fn named(name : String) -> Int32? {
    options.iter().find_first(child => text(self.objects[child], 4) == name)
  }
  let selected = match value {
    Number(v) if v.is_finite() => {
      let n = v.round()
      if n >= 0 && n <= 2147483647.0 {
        options.get(n.to_int())
      } else {
        None
      }
    }
    UintVal(u) => options.get(u.reinterpret_as_int())
    Text(name) => named(name)
    EnumVal(idx, eid) => {
      let name = store.enum_value_name(eid, idx)
      if name.is_empty() {
        None
      } else {
        named(name)
      }
    }
    _ => None
  }
  if selected is Some(child) {
    self.pose[(id, 296)] = @rive.Uint(child.reinterpret_as_uint())
  }
}

///|
fn Frame::solo_value(
  self : Frame,
  id : Int32,
  cell : VmCell,
  store : VmStore,
) -> DataVal? {
  let active = self.uint(id, 296, 0U).reinterpret_as_int()
  let options = self.index.solo_options[id]
  let selected = options.search(active)
  if cell.kind == "number" {
    return Some(Number(selected.unwrap_or(-1).to_double()))
  }
  let name = if selected is Some(_) {
    text(self.objects[active], 4)
  } else {
    ""
  }
  match cell.kind {
    "string" => Some(Text(name))
    "enum" => {
      let index = store.find_enum_index(cell.enum_id, name)
      if index < 0 {
        None
      } else {
        Some(EnumVal(index, cell.enum_id))
      }
    }
    _ => None
  }
}

///|
fn is_collapsed(collapsed : Array[Bool], id : Int32) -> Bool {
  collapsed.get(id).unwrap_or(false)
}

///|
/// Compute per-component collapse flags for the current pose in a single
/// iterative breadth-first pass. Artboards without Solo (147) return an empty
/// array in O(1). Opacity and hidden flags never trigger collapse.
fn Frame::compute_collapsed(f : Frame) -> Array[Bool] {
  guard !f.index.solo_options.is_empty() else { return [] }
  let collapsed = Array::make(f.objects.length(), false)
  let queue : Array[Int32] = [0]
  let mut head = 0
  while head < queue.length() {
    let id = queue[head]
    head += 1
    let children = f.children[id]
    if collapsed[id] {
      for child in children {
        collapsed[child] = true
      }
    } else if f.index.solo_options.get(id) is Some(options) {
      let active = f.uint(id, 296, 0U).reinterpret_as_int()
      for child in options {
        collapsed[child] = child != active
      }
    }
    queue.append(children)
  }
  collapsed
}
