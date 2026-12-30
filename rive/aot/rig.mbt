///|
/// Why: Weight and CubicWeight pack four byte channels into one UInt32. Lanes
/// may set the top bit, while ordinary component ids must stay in signed range.
fn rig_weight_field(kind : Int32, key : Int32) -> Bool {
  (kind is (45 | 46) && key is (102 | 103)) ||
  (kind == 46 && key is (110 | 111 | 112 | 113))
}

///|
fn rig_weight_json(value : @rive.RivValue) -> Json raise {
  match value {
    @rive.Uint(v) => @json.to_json(v)
    _ => fail("invalid cubic weight")
  }
}

///|
fn rig_float(
  obj : @rive.RivObject,
  key : Int32,
  fallback : Double,
  context : String,
) -> Double raise {
  match obj.get(key) {
    None => fallback
    Some(@rive.Float32(v)) if v.is_finite() && v.abs() <= 1000000.0 => v
    Some(@rive.Float32(_)) => fail("out-of-range " + context)
    _ => fail("invalid " + context)
  }
}

///|
fn rig_uint(
  obj : @rive.RivObject,
  key : Int32,
  fallback : UInt32,
) -> UInt32 raise {
  match obj.get(key) {
    None => fallback
    Some(@rive.Uint(v)) => v
    _ => fail("invalid rig property")
  }
}

///|
fn rig_parent(obj : @rive.RivObject, count : Int32) -> Int32 raise {
  let raw = match obj.get(5) {
    None => 0U
    Some(@rive.Uint(v)) => v
    _ => fail("invalid component parent")
  }
  guard raw <= 8192U && raw.reinterpret_as_int() < count else {
    fail("invalid component parent")
  }
  raw.reinterpret_as_int()
}

///|
fn rig_weight_pair(
  values : UInt32,
  indices : UInt32,
  slots : Int32,
) -> Unit raise {
  for i in 0..<4 {
    let shift = i * 8
    let w = ((values >> shift) & 0xFFU).reinterpret_as_int()
    if w != 0 {
      let idx = ((indices >> shift) & 0xFFU).reinterpret_as_int()
      guard idx <= slots else { fail("weight index out of range") }
    }
  }
}

///|
fn rig_matrix_det(
  obj : @rive.RivObject,
  a_key : Int32,
  b_key : Int32,
  c_key : Int32,
  d_key : Int32,
  x_key : Int32,
  y_key : Int32,
  context : String,
) -> Double raise {
  let a = rig_float(obj, a_key, 1.0, context)
  let b = rig_float(obj, b_key, 0.0, context)
  let c = rig_float(obj, c_key, 0.0, context)
  let d = rig_float(obj, d_key, 1.0, context)
  ignore(rig_float(obj, x_key, 0.0, context))
  ignore(rig_float(obj, y_key, 0.0, context))
  a * d - b * c
}

///|
fn point_vertex_property(kind : Int32, property : Int32) -> Bool {
  if kind == 5 {
    property is (24 | 25)
  } else if kind == 6 {
    property is (24 | 25 | 84 | 85 | 86 | 87)
  } else if kind == 34 {
    property is (24 | 25 | 79 | 80 | 81)
  } else if kind == 35 {
    property is (24 | 25 | 82 | 83)
  } else {
    false
  }
}

///|
/// Why: every artboard is checked before any board is selected or expanded.
/// Unsupported bone parents, branching chains, cycles, singular bind matrices,
/// bad weight indices, misplaced records and unsupported tracks reject the
/// whole file even when the broken artboard is not referenced.
fn check_rig_graph(
  objects : Array[@rive.RivObject],
  clips : Array[@rive.Clip],
  point_scope : Bool,
) -> Unit raise {
  let starts = board_starts(objects)
  let boards = starts.length()
  for bi in 0..<boards {
    let (start, stop) = board_bounds(starts, bi, objects.length())
    let mut comp_stop = stop
    for j = start; j < stop; j = j + 1 {
      if objects[j].kind is (31 | 53) {
        comp_stop = j
        break
      }
    }
    let n = comp_stop - start
    guard n > 0 else { fail("missing artboard component") }
    for j = comp_stop; j < stop; j = j + 1 {
      if objects[j].kind is (40 | 41 | 43 | 44 | 45 | 46) {
        fail("misplaced rig component")
      }
    }
    let is_bone = Array::makei(n, i => objects[start + i].kind is (40 | 41))
    let parents = Array::makei(n, fn(_) { 0 })
    for i in 1..<n {
      parents[i] = rig_parent(objects[start + i], n)
    }
    let bone_children = Array::makei(n, fn(_) { 0 })
    let mut bones = 0
    for i in 1..<n {
      let obj = objects[start + i]
      if obj.kind is (40 | 41) {
        bones += 1
        guard bones <= 128 else { fail("bone limit exceeded") }
        let parent = parents[i]
        let pk = objects[start + parent].kind
        if obj.kind == 40 {
          guard pk is (40 | 41) else { fail("invalid bone parent") }
        } else {
          guard pk is (1 | 2 | 40 | 41) else { fail("invalid bone parent") }
        }
        if is_bone[parent] {
          bone_children[parent] += 1
        }
        let length = rig_float(obj, 89, 0.0, "bone length")
        guard length >= 0.0 else { fail("invalid bone length") }
        ignore(rig_float(obj, 15, 0.0, "bone property"))
        ignore(rig_float(obj, 16, 1.0, "bone property"))
        ignore(rig_float(obj, 17, 1.0, "bone property"))
        ignore(rig_float(obj, 18, 1.0, "bone property"))
        if obj.kind == 41 {
          ignore(rig_float(obj, 90, 0.0, "bone property"))
          ignore(rig_float(obj, 91, 0.0, "bone property"))
        }
      }
    }
    for i in 1..<n {
      if is_bone[i] && bone_children[i] > 1 {
        fail("unsupported branching bone hierarchy")
      }
    }
    for i in 1..<n {
      if is_bone[i] {
        let seen : Map[Int32, Bool] = Map([])
        let mut at = i
        let mut chain = 0
        let mut hops = 0
        while at != 0 && hops <= n {
          if seen.get_or_default(at, false) {
            fail("bone cycle")
          }
          seen[at] = true
          if is_bone[at] {
            chain += 1
            guard chain <= 16 else { fail("bone chain limit exceeded") }
          }
          at = parents[at]
          hops += 1
        }
        guard hops <= n else { fail("bone cycle") }
      }
    }
    let skin_on_path = Array::makei(n, fn(_) { -1 })
    for i in 1..<n {
      let obj = objects[start + i]
      if obj.kind == 43 {
        let parent = parents[i]
        guard objects[start + parent].kind == 16 else {
          fail("skin requires a PointsPath")
        }
        guard skin_on_path[parent] < 0 else { fail("multiple skins on path") }
        skin_on_path[parent] = i
        let det = rig_matrix_det(
          obj, 104, 106, 105, 107, 108, 109, "skin transform",
        )
        guard det.is_finite() && det != 0.0 && (1.0 / det).is_finite() else {
          fail("singular skin transform")
        }
      }
    }
    let tendon_count = Array::makei(n, fn(_) { 0 })
    for i in 1..<n {
      let obj = objects[start + i]
      if obj.kind == 44 {
        let parent = parents[i]
        guard objects[start + parent].kind == 43 else {
          fail("tendon requires a skin")
        }
        tendon_count[parent] += 1
        guard tendon_count[parent] <= 64 else { fail("tendon limit exceeded") }
        let bone = match obj.get(95) {
          Some(@rive.Uint(v)) if v <= 8192U => v.reinterpret_as_int()
          _ => fail("invalid tendon bone")
        }
        guard bone > 0 && bone < n && is_bone[bone] else {
          fail("invalid tendon bone")
        }
        let det = rig_matrix_det(obj, 96, 98, 97, 99, 100, 101, "tendon bind")
        guard det.is_finite() && det != 0.0 && (1.0 / det).is_finite() else {
          fail("singular tendon bind")
        }
      }
    }
    let weight_count = Array::makei(n, fn(_) { 0 })
    for i in 1..<n {
      let obj = objects[start + i]
      if obj.kind is (45 | 46) {
        let parent = parents[i]
        let vertex = objects[start + parent]
        if obj.kind == 45 {
          guard vertex.kind == 5 else {
            fail("unsupported record 45 on a non-straight vertex")
          }
          guard rig_float(vertex, 26, 0.0, "corner radius") == 0.0 else {
            fail("unsupported rounded skinned vertex")
          }
        } else if vertex.kind != 6 {
          fail("unsupported cubic weight parent")
        }
        let path = parents[parent]
        guard path > 0 && path < n && objects[start + path].kind == 16 else {
          fail("weight requires a PointsPath")
        }
        guard skin_on_path[path] >= 0 else { fail("weight requires skin") }
        weight_count[parent] += 1
        guard weight_count[parent] <= 1 else {
          fail("multiple weights on vertex")
        }
        let values = rig_uint(obj, 102, 255U)
        let indices = rig_uint(obj, 103, 1U)
        let slots = tendon_count[skin_on_path[path]]
        rig_weight_pair(values, indices, slots)
        if obj.kind == 46 {
          let in_values = rig_uint(obj, 110, 255U)
          let in_indices = rig_uint(obj, 111, 1U)
          let out_values = rig_uint(obj, 112, 255U)
          let out_indices = rig_uint(obj, 113, 1U)
          rig_weight_pair(in_values, in_indices, slots)
          rig_weight_pair(out_values, out_indices, slots)
        }
      }
    }
    let shape_skinned = Array::makei(n, fn(_) { false })
    for i in 1..<n {
      if skin_on_path[i] >= 0 {
        let parent = parents[i]
        guard parent > 0 && parent < n && objects[start + parent].kind == 3 else {
          fail("skinned path requires a shape")
        }
        shape_skinned[parent] = true
      }
    }
    let vertex_count = Array::makei(n, fn(_) { 0 })
    for i in 1..<n {
      let obj = objects[start + i]
      let parent = parents[i]
      let parent_kind = objects[start + parent].kind
      if parent_kind == 43 && obj.kind != 44 {
        fail("unsupported skin child")
      }
      if parent_kind == 44 {
        fail("unsupported tendon child")
      }
      if parent_kind == 16 && skin_on_path[parent] >= 0 {
        match obj.kind {
          5 | 6 if weight_count[i] == 1 => vertex_count[parent] += 1
          6 => fail("unweighted skinned vertex")
          43 => ()
          5 | 34 | 35 => fail("unsupported skinned vertex")
          _ => fail("unsupported skinned path child")
        }
      }
      if shape_skinned[parent] {
        if obj.kind == 16 {
          guard skin_on_path[i] >= 0 else {
            fail("unsupported unskinned path in skinned shape")
          }
        } else if obj.kind is (20 | 24) {
          ()
        } else {
          fail("unsupported skinned shape")
        }
      }
    }
    for i in 1..<n {
      if skin_on_path[i] >= 0 {
        guard vertex_count[i] >= 2 else { fail("empty skinned path") }
      }
    }
    for c in clips {
      if c.artboard == bi {
        for t in c.tracks {
          if t.target >= 0 && t.target < n {
            let kind = objects[start + t.target].kind
            let ok = if kind == 40 {
              t.property == 15
            } else if kind == 41 {
              t.property == 15 || t.property == 91
            } else if kind == 16 && skin_on_path[t.target] >= 0 {
              false
            } else if kind is (5 | 6 | 34 | 35) {
              let path = parents[t.target]
              point_scope &&
              boards == 1 &&
              path > 0 &&
              path < n &&
              objects[start + path].kind == 16 &&
              skin_on_path[path] < 0 &&
              point_vertex_property(kind, t.property)
            } else {
              !(kind is (43 | 44 | 45 | 46))
            }
            guard ok else {
              fail(
                "unsupported animated property \{t.property} on component \{t.target}",
              )
            }
          }
        }
      }
    }
  }
}
