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
    | 625 => true
    _ => false
  }
}

///|
fn is_collapsed(collapsed : Array[Bool], id : Int32) -> Bool {
  if collapsed.is_empty() || id < 0 || id >= collapsed.length() {
    false
  } else {
    collapsed[id]
  }
}

///|
/// Compute per-component collapse flags for the current pose in a single
/// iterative breadth-first pass. Artboards without Solo (147) return an empty
/// array in O(1). Opacity and hidden flags never trigger collapse.
fn Frame::compute_collapsed(f : Frame) -> Array[Bool] {
  if !f.has_solo {
    return []
  }
  let n = f.objects.length()
  let collapsed : Array[Bool] = Array::make(n, false)
  let queue : Array[Int32] = [0]
  let mut head = 0
  while head < queue.length() {
    let u = queue[head]
    head += 1
    let u_collapsed = collapsed[u]
    if f.objects[u].kind == 147 {
      let active_id = if u_collapsed {
        -1
      } else {
        let raw = f.uint(u, 296, 0U)
        if raw <= 2147483647U {
          raw.reinterpret_as_int()
        } else {
          -1
        }
      }
      for child in f.children[u] {
        if is_solo_property_child(f.objects[child].kind) {
          collapsed[child] = u_collapsed
        } else {
          collapsed[child] = u_collapsed || child != active_id
        }
        queue.push(child)
      }
    } else {
      for child in f.children[u] {
        collapsed[child] = u_collapsed
        queue.push(child)
      }
    }
  }
  collapsed
}
