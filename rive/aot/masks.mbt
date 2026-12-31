///|
const MAX_CLIP_SHAPES : Int32 = 64

///|
const MAX_CLIP_MASKS_PER_DRAW : Int32 = 8

///|
const MAX_CLIP_SOURCE_CONTOURS : Int32 = 32

///|
const MAX_CLIP_PROJECTIONS : Int32 = 4096

///|
const MAX_CLIP_DEPTH : Int32 = 96

///|
/// Why: fixed vector masks are accepted only for one ordinary root artboard.
/// Layout, constraints, rigging, nesting, Solo and interactive control scenes
/// keep their existing explicit refusal instead of approximating projections.
fn mask_blocked_scene_kind(kind : Int32) -> Bool {
  kind is (40 | 41 | 43 | 44 | 45 | 46) ||
  constraint_kind(kind) ||
  kind is (409 | 147) ||
  kind is (92 | 95 | 96 | 98 | 148) ||
  kind
  is (114 | 115 | 117 | 118 | 128 | 168 | 169 | 654 | 658 | 668 | 669 | 670)
}

///|
fn mask_scene_supported(
  objects : Array[@rive.RivObject],
  boards : Int32,
  board : Int32,
  tabs : Bool,
  string_control : Bool,
  scalar_model : Bool,
) -> Bool {
  if tabs || string_control || scalar_model || boards != 1 || board != 0 {
    return false
  }
  let mut has_mask = false
  for obj in objects {
    let kind = obj.kind
    if kind == 42 {
      has_mask = true
    }
    if mask_blocked_scene_kind(kind) {
      return false
    }
  }
  has_mask
}

///|
/// Why: a fixed mask scene may declare one empty ViewModel and one instance.
/// Any property, binding, override, manifest, duplicate definition or
/// definition after the artboard keeps the pre-mask unsupported refusal.
fn empty_model_declaration(objects : Array[@rive.RivObject]) -> Bool {
  objects.length() >= 4 &&
  objects[0].kind == 23 &&
  objects[1].kind == 435 &&
  objects[2].kind == 437 &&
  objects[3].kind == 1
}

///|
fn validate_empty_model_defs(
  defs : Array[@rive.RivObject],
  objects : Array[@rive.RivObject],
  start : Int32,
) -> (String, String) raise {
  guard start >= 0 &&
    start < objects.length() &&
    defs.length() == 2 &&
    defs[0].kind == 435 &&
    defs[1].kind == 437 else {
    fail("unsupported ViewModel declarations")
  }
  let model_name = control_text(defs[0], 557, "model name")
  guard !model_name.contains("/") else { fail("invalid model name") }
  let instance_name = control_text(defs[1], 4, "model instance name")
  guard !instance_name.contains("/") else {
    fail("invalid model instance name")
  }
  guard defs[1].get(566) is Some(@rive.Uint(0U)) else {
    fail("invalid ViewModel instance reference")
  }
  guard objects[start].get(583) is Some(@rive.Uint(0U)) else {
    fail("invalid ViewModel reference")
  }
  (model_name, instance_name)
}

///|
fn validate_empty_model_movie(
  movie : @player.Movie,
  model_name : String,
  instance_name : String,
) -> Unit raise {
  guard movie.info.view_models.length() == 1 &&
    movie.info.view_models[0].name == model_name &&
    movie.info.view_models[0].properties.is_empty() &&
    movie.info.view_models[0].instances.length() == 1 &&
    movie.info.view_models[0].instances[0] == instance_name else {
    fail("unsupported ViewModel")
  }
}

///|
fn mask_check_chain(
  parents : Array[Int32],
  id : Int32,
  frozen : Array[Bool]?,
) -> Unit raise {
  let mut at = id
  let mut steps = 0
  while at > 0 {
    steps += 1
    guard steps <= MAX_CLIP_DEPTH && at < parents.length() else {
      fail("invalid clipping hierarchy")
    }
    match frozen {
      Some(flags) => flags[at] = true
      None => ()
    }
    let parent = parents[at]
    guard parent >= 0 && parent < parents.length() else {
      fail("invalid clipping hierarchy")
    }
    at = parent
  }
}

///|
fn mask_is_ancestor(
  parents : Array[Int32],
  ancestor : Int32,
  node : Int32,
) -> Bool {
  let mut at = node
  let mut steps = 0
  while at > 0 && steps <= parents.length() {
    if at == ancestor {
      return true
    }
    let parent = parents[at]
    if parent < 0 || parent >= parents.length() {
      return false
    }
    at = parent
    steps += 1
  }
  false
}

///|
fn mask_source_contours(
  objects : Array[@rive.RivObject],
  start : Int32,
  children : Array[Array[Int32]],
  source : Int32,
  frozen : Array[Bool],
  marks : Array[Int32],
  stamp : Int32,
) -> (Int32, Int32) raise {
  let stack : Array[Int32] = [source]
  marks[source] = stamp
  frozen[source] = true
  let mut contours = 0
  let mut vertices = 0
  let mut steps = 0
  while stack.pop() is Some(id) {
    steps += 1
    guard steps <= children.length() else { fail("invalid clipping hierarchy") }
    let obj = objects[start + id]
    let kind = obj.kind
    let cost = geometry_vertex_cost(obj) catch {
      e => fail(failure_reason(e.to_string()))
    }
    vertices += cost
    let mut descend = false
    if kind == 3 {
      guard id == source else { fail("unsupported clipping source") }
      descend = true
    } else if constraint_path_kind(kind) {
      contours += 1
      guard contours <= MAX_CLIP_SOURCE_CONTOURS else {
        fail("clipping source contour limit exceeded")
      }
      if kind == 16 {
        descend = true
      } else {
        guard children[id].is_empty() else {
          fail("unsupported clipping source")
        }
      }
    } else if kind is (5 | 6 | 34 | 35) {
      guard children[id].is_empty() else { fail("unsupported clipping source") }
    } else if kind is (20 | 24 | 17 | 22) {
      descend = true
    } else if kind is (18 | 19 | 9) {
      guard children[id].is_empty() else { fail("unsupported clipping source") }
    } else {
      fail("unsupported clipping source")
    }
    if descend {
      for child in children[id] {
        guard kind != 16 || objects[start + child].kind is (5 | 6 | 34 | 35) else {
          fail("unsupported clipping source")
        }
        guard marks[child] != stamp else { fail("invalid clipping hierarchy") }
        marks[child] = stamp
        frozen[child] = true
        stack.push(child)
      }
    }
  }
  guard contours > 0 else { fail("clipping source requires a path") }
  (contours, vertices)
}

///|
fn mask_validate_cycle(
  deps : Array[Array[Int32]],
  state : Array[Int32],
  index : Int32,
  depth : Int32,
) -> Unit raise {
  guard depth <= MAX_CLIP_SHAPES else { fail("cyclic clipping masks") }
  match state[index] {
    1 => fail("cyclic clipping masks")
    2 => return
    _ => ()
  }
  state[index] = 1
  for next in deps[index] {
    mask_validate_cycle(deps, state, next, depth + 1)
  }
  state[index] = 2
}

///|
/// Why: fixed masks are validated before the player builds display geometry.
/// This bounds source contours, inherited masks and repeated vertex
/// projections, rejects animated or malformed sources and keeps the mask
/// projection within existing scenes.
fn validate_masks(
  objects : Array[@rive.RivObject],
  start : Int32,
  stop : Int32,
  clips : Array[@rive.Clip],
  mask_ids : Array[Int32],
  vertices : Int32,
  projections : Int32,
) -> Unit raise {
  guard mask_ids.length() <= MAX_CLIP_SHAPES else {
    fail("clipping shape limit exceeded")
  }
  if mask_ids.is_empty() {
    return
  }
  let mut comp_stop = stop
  for j = start + 1; j < stop; j = j + 1 {
    if objects[j].kind is (31 | 53) {
      comp_stop = j
      break
    }
  }
  let comp_len = comp_stop - start
  guard comp_len > 0 else { fail("invalid clipping hierarchy") }
  let parents : Array[Int32] = Array::makei(comp_len, fn(_) { -1 })
  let children : Array[Array[Int32]] = Array::makei(comp_len, fn(_) { [] })
  for i in 1..<comp_len {
    let parent = component_parent_id(objects[start + i], comp_len)
    guard parent >= 0 && parent < comp_len else {
      fail("invalid clipping hierarchy")
    }
    parents[i] = parent
    if parent > 0 {
      children[parent].push(i)
    }
  }
  let frozen = Array::makei(comp_len, fn(_) { false })
  let marks = Array::makei(comp_len, fn(_) { 0 })
  let owner_masks = Array::makei(comp_len, fn(_) { 0 })
  let owner_contours = Array::makei(comp_len, fn(_) { 0 })
  let owner_vertices = Array::makei(comp_len, fn(_) { 0L })
  let mask_count = mask_ids.length()
  let mask_owners = Array::makei(mask_count, fn(_) { -1 })
  let mask_sources = Array::makei(mask_count, fn(_) { -1 })
  let mut stamp = 0
  for mi, mask_id in mask_ids {
    guard mask_id > 0 && mask_id < comp_len else {
      fail("misplaced clipping shape")
    }
    let obj = objects[start + mask_id]
    guard obj.kind == 42 else { fail("misplaced clipping shape") }
    match obj.get(94) {
      None => ()
      Some(@rive.Flag(true)) => ()
      Some(@rive.Flag(false)) => fail("unsupported hidden clipping shape")
      _ => fail("invalid clipping visibility")
    }
    match obj.get(93) {
      None => ()
      Some(@rive.Uint(value)) if value <= 2U => ()
      _ => fail("invalid clipping fill rule")
    }
    let owner = component_parent_id(obj, comp_len)
    guard owner > 0 else { fail("invalid clipping owner") }
    guard objects[start + owner].kind is (2 | 3) else {
      fail("unsupported clipping owner")
    }
    let source = match obj.get(92) {
      Some(@rive.Uint(value)) if value > 0U &&
        value <= 8192U &&
        value.reinterpret_as_int() < comp_len => value.reinterpret_as_int()
      _ => fail("clipping requires a shape source")
    }
    guard objects[start + source].kind == 3 else {
      fail("clipping requires a shape source")
    }
    mask_check_chain(parents, owner, None)
    mask_check_chain(parents, source, Some(frozen))
    guard owner != source &&
      !mask_is_ancestor(parents, owner, source) &&
      !mask_is_ancestor(parents, source, owner) else {
      fail("invalid clipping hierarchy")
    }
    stamp += 1
    let (contours, source_vertices) = mask_source_contours(
      objects, start, children, source, frozen, marks, stamp,
    )
    frozen[mask_id] = true
    mask_owners[mi] = owner
    mask_sources[mi] = source
    let count = owner_masks[owner] + 1
    guard count <= MAX_CLIP_MASKS_PER_DRAW else {
      fail("clipping mask limit exceeded")
    }
    owner_masks[owner] = count
    owner_contours[owner] += contours
    owner_vertices[owner] += source_vertices.to_int64()
  }
  let deps : Array[Array[Int32]] = Array::makei(mask_count, fn(_) { [] })
  for i in 0..<mask_count {
    for j in 0..<mask_count {
      if i != j && mask_is_ancestor(parents, mask_owners[j], mask_sources[i]) {
        deps[i].push(j)
      }
    }
  }
  let state = Array::makei(mask_count, fn(_) { 0 })
  for i in 0..<mask_count {
    mask_validate_cycle(deps, state, i, 0)
  }
  for clip in clips {
    for track in clip.tracks {
      if track.target >= 0 && track.target < comp_len && frozen[track.target] {
        fail("animated clipping source is unsupported")
      }
    }
  }
  let has_shape = Array::makei(comp_len, fn(_) { false })
  let mut total_contours = 0
  let mut projected_mask_vertices = 0L
  for i in 1..<comp_len {
    if objects[start + i].kind == 3 {
      let mut at = i
      let mut steps = 0
      let mut draw_masks = 0
      let mut draw_contours = 0
      let mut draw_vertices = 0L
      while at > 0 {
        has_shape[at] = true
        draw_masks += owner_masks[at]
        draw_contours += owner_contours[at]
        draw_vertices += owner_vertices[at]
        let parent = parents[at]
        guard parent >= 0 && parent < comp_len else {
          fail("invalid clipping hierarchy")
        }
        at = parent
        steps += 1
        guard steps <= MAX_CLIP_DEPTH else {
          fail("invalid clipping hierarchy")
        }
      }
      guard draw_masks <= MAX_CLIP_MASKS_PER_DRAW else {
        fail("clipping mask limit exceeded")
      }
      total_contours += draw_contours
      guard total_contours <= MAX_CLIP_PROJECTIONS else {
        fail("clipping projection limit exceeded")
      }
      projected_mask_vertices += draw_vertices
    }
  }
  for owner in mask_owners {
    guard owner > 0 && owner < comp_len && has_shape[owner] else {
      fail("clipping shape has no display target")
    }
  }
  guard vertices.to_int64() * projections.to_int64() + projected_mask_vertices <=
    131072L else {
    fail("geometry limit exceeded")
  }
}
