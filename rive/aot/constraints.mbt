///|
fn constraint_kind(kind : Int32) -> Bool {
  kind is (82 | 83 | 87 | 88 | 89 | 165)
}

///|
fn constraint_track_kind(kind : Int32) -> Bool {
  kind is (25 | 26 | 28 | 30 | 37 | 84 | 138 | 174)
}

///|
fn constraint_path_kind(kind : Int32) -> Bool {
  kind is (4 | 7 | 8 | 16 | 51 | 52)
}

///|
/// Why: the first cut accepts one fixed constraint on an ordinary node/shape
/// artboard. Other component families can change projection or move the target
/// before the constant draw transform is captured.
fn constraint_blocked_kind(kind : Int32) -> Bool {
  kind
  is (40
  | 41
  | 42
  | 43
  | 44
  | 45
  | 46
  | 47
  | 92
  | 96
  | 128
  | 168
  | 169
  | 409
  | 668)
}

///|
fn constraint_chain(
  objects : Array[@rive.RivObject],
  start : Int32,
  limit : Int32,
  from : Int32,
) -> Array[Int32] raise {
  let chain : Array[Int32] = []
  let mut at = from
  let mut steps = 0
  while at > 0 {
    steps += 1
    guard steps <= 96 && at < limit else {
      fail("invalid constraint hierarchy")
    }
    let obj = objects[start + at]
    let parent = component_parent_id(obj, limit)
    guard parent >= 0 else { fail("invalid constraint component parent") }
    chain.push(at)
    at = parent
  }
  chain
}

///|
/// Why: follow-path targets must be one PointsPath with at least two distinct
/// vertices; empty or collapsed paths have no geometry to measure.
fn constraint_check_path(
  objects : Array[@rive.RivObject],
  start : Int32,
  limit : Int32,
  path_local : Int32,
) -> Unit raise {
  let mut vertices = 0
  let mut first_x = 0.0
  let mut first_y = 0.0
  let mut second_x = 0.0
  let mut second_y = 0.0
  for i in 1..<limit {
    let obj = objects[start + i]
    if component_parent_id(obj, limit) == path_local {
      guard obj.kind is (5 | 6 | 34 | 35) else {
        fail("invalid constraint path child")
      }
      let x = rig_float(obj, 24, 0.0, "constraint path vertex")
      let y = rig_float(obj, 25, 0.0, "constraint path vertex")
      if vertices == 0 {
        first_x = x
        first_y = y
      } else if vertices == 1 {
        second_x = x
        second_y = y
      }
      vertices += 1
    }
  }
  guard vertices >= 2 else { fail("degenerate constraint path") }
  let dx = second_x - first_x
  let dy = second_y - first_y
  guard dx * dx + dy * dy > 0.000001 else { fail("degenerate constraint path") }
}

///|
fn constraint_check_scale(obj : @rive.RivObject) -> Unit raise {
  for key in [16, 17] {
    match obj.get(key) {
      None => ()
      Some(@rive.Float32(v)) if v == 1.0 => ()
      _ => fail("unsupported constraint target scale")
    }
  }
}

///|
fn constraint_descends_from(
  objects : Array[@rive.RivObject],
  start : Int32,
  limit : Int32,
  ancestor : Int32,
  node : Int32,
) -> Bool raise {
  let mut at = node
  let mut steps = 0
  while at > 0 && steps <= 96 {
    if at == ancestor {
      return true
    }
    let parent = component_parent_id(objects[start + at], limit)
    guard parent >= 0 else { fail("invalid constraint component parent") }
    at = parent
    steps += 1
  }
  false
}

///|
/// Why: validate whole-file constraint structure after per-record field checks
/// and before loading the player. The constraint is baked into draw transforms
/// by the existing static scene, so animated, rigged, nested, clipped or
/// otherwise transformed scenes are rejected. Tail records are validated by the
/// existing AOT planner machine/timeline parser.
fn check_constraints(source : @rive.RivFile) -> Unit raise {
  let objects = source.objects
  let mut count = 0
  let mut cid = -1
  for i, obj in objects {
    if constraint_kind(obj.kind) {
      count += 1
      cid = i
    }
  }
  if count == 0 {
    return
  }
  guard count == 1 else { fail("constraints require one record") }
  let starts = board_starts(objects)
  guard starts.length() == 1 else {
    fail("constraints require a single artboard")
  }
  let start = starts[0]
  let stop = objects.length()
  let mut comp_stop = stop
  for i = start + 1; i < stop; i = i + 1 {
    if objects[i].kind is (31 | 53) {
      comp_stop = i
      break
    }
  }
  guard cid > start && cid < comp_stop else { fail("misplaced constraint") }
  for obj in objects {
    if constraint_track_kind(obj.kind) {
      fail("unsupported animated constraint scene")
    }
    if constraint_blocked_kind(obj.kind) {
      fail("unsupported constraint scene feature " + @rive.type_name(obj.kind))
    }
  }
  let constraint = objects[cid]
  let kind = constraint.kind
  if kind == 82 {
    match constraint.get(177) {
      None => ()
      Some(@rive.Float32(v)) if v >= 0.0 => ()
      _ => fail("invalid constraint distance")
    }
    match constraint.get(178) {
      None => ()
      Some(@rive.Uint(v)) if v <= 2U => ()
      _ => fail("invalid constraint distance mode")
    }
  }
  let comp_len = comp_stop - start
  let owner = component_parent_id(constraint, comp_len)
  guard owner > 0 else { fail("invalid constraint owner") }
  guard objects[start + owner].kind == 3 else {
    fail("constraint owner must be a shape")
  }
  let target = match constraint.get(173) {
    Some(@rive.Uint(v)) if v > 0U &&
      v <= 8192U &&
      v.reinterpret_as_int() < comp_len => v.reinterpret_as_int()
    _ => fail("invalid constraint target")
  }
  let owner_chain = constraint_chain(objects, start, comp_len, owner)
  for index in owner_chain {
    match objects[start + index].get(18) {
      None => ()
      Some(value) =>
        match number_value(value) {
          Some(n) if n.is_finite() && n > 0.0 => ()
          _ => fail("hidden constraint owner")
        }
    }
  }
  let target_kind = objects[start + target].kind
  let target_chain = if kind == 165 {
    if target_kind == 16 {
      constraint_check_path(objects, start, comp_len, target)
    } else if target_kind == 3 {
      let mut path = -1
      for i in 1..<comp_len {
        let obj = objects[start + i]
        if constraint_path_kind(obj.kind) &&
          constraint_descends_from(objects, start, comp_len, target, i) {
          guard path < 0 &&
            component_parent_id(obj, comp_len) == target &&
            obj.kind == 16 else {
            fail("constraint target requires one points path")
          }
          path = i
        }
      }
      guard path >= 0 else {
        fail("constraint target requires one points path")
      }
      constraint_check_path(objects, start, comp_len, path)
      constraint_check_scale(objects[start + path])
    } else {
      fail("constraint target requires one points path")
    }
    let chain = constraint_chain(objects, start, comp_len, target)
    for index in chain {
      constraint_check_scale(objects[start + index])
    }
    chain
  } else {
    guard target_kind == 2 || target_kind == 3 else {
      fail("constraint target must be a node or shape")
    }
    constraint_chain(objects, start, comp_len, target)
  }
  if owner_chain.contains(target) || target_chain.contains(owner) {
    fail("dependent constraint target")
  }
}

///|
fn constraint_failure_board(
  objects : Array[@rive.RivObject],
  starts : Array[Int32],
) -> Int32 {
  let mut count = 0
  let mut cid = -1
  for i, obj in objects {
    if constraint_kind(obj.kind) {
      count += 1
      cid = i
    }
  }
  if count != 1 {
    return -1
  }
  board_index_for_object(starts, objects.length(), cid)
}
