///|
fn invert_matrix(m : Matrix) -> Matrix? {
  let det = matrix_det(m)
  guard det.is_finite() && det != 0.0 else { return None }
  let inv = 1.0 / det
  guard inv.is_finite() else { return None }
  Some({
    a: m.d * inv,
    b: -m.b * inv,
    c: -m.c * inv,
    d: m.a * inv,
    x: (m.c * m.y - m.d * m.x) * inv,
    y: (m.b * m.x - m.a * m.y) * inv,
  })
}

///|
fn compose_decomposed(c : Decomposed) -> Matrix {
  compose_rotation(c, c.rotation)
}

///|
// Why: X keys are min 183/max 184 and Y 186/187; each enables at limit + 7
// (190/191 and 193/194).
fn clamp_axis(f : Frame, cid : Int32, v : Double, min_key : Int32) -> Double {
  let max_key = min_key + 1
  let mut out = v
  if f.num(cid, max_key + 7, 0.0) != 0.0 {
    let limit = f.num(cid, max_key, 0.0)
    if out > limit {
      out = limit
    }
  }
  if f.num(cid, min_key + 7, 0.0) != 0.0 {
    let limit = f.num(cid, min_key, 0.0)
    if out < limit {
      out = limit
    }
  }
  out
}

///|
fn shortest_diff(from : Double, to : Double) -> Double {
  let two_pi = @math.PI * 2.0
  let mut diff = to - from
  if diff > @math.PI {
    diff -= two_pi
  } else if diff < -@math.PI {
    diff += two_pi
  }
  diff
}

///|
fn Frame::component_xy(f : Frame, id : Int32) -> Point {
  match f.objects[id].kind {
    41 => pt(f.num(id, 90, 0.0), f.num(id, 91, 0.0))
    40 => {
      let parent = f.parents[id]
      let px = if parent > 0 &&
        f.objects.get(parent) is Some(p) &&
        is_bone(p.kind) {
        f.num(parent, 89, 0.0)
      } else {
        0.0
      }
      pt(px, 0.0)
    }
    _ => pt(f.num(id, 13, 0.0), f.num(id, 14, 0.0))
  }
}

///|
fn world_of(f : Frame, id : Int32, worlds : Map[Int32, Matrix]) -> Matrix {
  if id <= 0 {
    return identity()
  }
  if worlds.get(id) is Some(world) {
    return world
  }
  let mut at = id
  let mut m = identity()
  while at > 0 {
    m = f.transform(at).concat(m)
    at = f.parents[at]
    if at > 0 && worlds.get(at) is Some(parent) {
      return parent.concat(m)
    }
  }
  m
}

///|
fn parent_world_of(
  f : Frame,
  id : Int32,
  worlds : Map[Int32, Matrix],
) -> Matrix {
  let parent = f.parents[id]
  world_of(f, parent, worlds)
}

///|
fn constraint_target_world(
  f : Frame,
  cid : Int32,
  target : Int32,
  worlds : Map[Int32, Matrix],
) -> Matrix? {
  let tb = world_of(f, target, worlds)
  if f.num(cid, 179, 0.0) != 1.0 {
    return Some(tb)
  }
  guard invert_matrix(parent_world_of(f, target, worlds)) is Some(inv) else {
    return None
  }
  Some(inv.concat(tb))
}

///|
fn apply_translation_constraint(
  f : Frame,
  cid : Int32,
  owner : Int32,
  target : Int32,
  worlds : Map[Int32, Matrix],
) -> Unit {
  let world = world_of(f, owner, worlds)
  let mut pos = pt(world.x, world.y)
  if target > 0 {
    guard constraint_target_world(f, cid, target, worlds) is Some(source) else {
      return
    }
    let dest_local = f.num(cid, 180, 0) == 1
    let offset = f.num(cid, 188, 0) != 0
    let origin = if offset { f.component_xy(owner) } else { pt(0, 0) }
    fn copy_axis(
      key : Int32,
      original : Double,
      value : Double,
      shift : Double,
    ) -> Double {
      if f.num(cid, key + 7, 1) == 0 {
        return if dest_local { 0.0 } else { original }
      }
      let scaled = value * f.num(cid, key, 1)
      if offset {
        scaled + shift
      } else {
        scaled
      }
    }
    pos = pt(
      copy_axis(182, world.x, source.x, origin.x),
      copy_axis(185, world.y, source.y, origin.y),
    )
    if dest_local {
      pos = parent_world_of(f, owner, worlds).apply(pos)
    }
  }
  let clamp_local = f.num(cid, 195, 0) == 1
  if clamp_local {
    guard invert_matrix(parent_world_of(f, owner, worlds)) is Some(inv) else {
      return
    }
    pos = inv.apply(pos)
  }
  pos = pt(clamp_axis(f, cid, pos.x, 183), clamp_axis(f, cid, pos.y, 186))
  if clamp_local {
    pos = parent_world_of(f, owner, worlds).apply(pos)
  }
  let t = f.num(cid, 172, 1)
  let ti = 1.0 - t
  worlds[owner] = {
    ..world,
    x: world.x * ti + pos.x * t,
    y: world.y * ti + pos.y * t,
  }
}

///|
fn clamp_rotation(f : Frame, cid : Int32, rotation : Double) -> Double {
  let has_min = f.num(cid, 190, 0) != 0
  let has_max = f.num(cid, 191, 0) != 0
  guard has_min || has_max else { return rotation }
  let min_v = f.num(cid, 183, 0)
  let max_v = f.num(cid, 184, 0)
  let center = match (has_min, has_max) {
    (true, true) => (min_v + max_v) * 0.5
    (false, true) => max_v
    _ => min_v
  }
  let two_pi = @math.PI * 2.0
  let mut rot = rotation - center
  rot -= two_pi * ((rot + @math.PI) / two_pi).floor()
  rot += center
  if has_max && rot > max_v {
    rot = max_v
  }
  if has_min && rot < min_v {
    rot = min_v
  }
  rot
}

///|
/// Why: scale and rotation both decompose after converting the target to
/// world space and again on each side of a local clamp. Even adjacent inverse
/// transforms cannot cancel here when the parent reflects or skews.
fn ConstraintSpec::apply_scale_or_rotation(
  self : ConstraintSpec,
  f : Frame,
  owner : Int32,
  worlds : Map[Int32, Matrix],
) -> Unit {
  let { id: cid, target, .. } = self
  let rotation = self.kind == 89
  let original = world_of(f, owner, worlds).decompose()
  let mut result = original
  if target > 0 {
    guard constraint_target_world(f, cid, target, worlds) is Some(source) else {
      return
    }
    let raw = source.decompose()
    let dest_local = f.num(cid, 180, 0) == 1
    let offset = f.num(cid, 188, 0) != 0
    fn copy_axis(
      key : Int32,
      current : Double,
      value : Double,
      local_key : Int32,
    ) -> Double {
      if f.num(cid, key + 7, 1) == 0 {
        return if !dest_local { current } else if rotation { 0.0 } else { 1.0 }
      }
      let scaled = value * f.num(cid, key, 1)
      if !offset {
        scaled
      } else if rotation {
        scaled + f.num(owner, local_key, 0)
      } else {
        scaled * f.num(owner, local_key, 1)
      }
    }
    result = if rotation {
      { ..raw, rotation: copy_axis(182, original.rotation, raw.rotation, 15), }
    } else {
      {
        ..raw,
        scale_x: copy_axis(182, original.scale_x, raw.scale_x, 16),
        scale_y: copy_axis(185, original.scale_y, raw.scale_y, 17),
      }
    }
    if dest_local {
      result = parent_world_of(f, owner, worlds)
        .concat(compose_decomposed(result))
        .decompose()
    }
  }
  let clamp_local = f.num(cid, 195, 0) == 1
  if clamp_local {
    guard invert_matrix(parent_world_of(f, owner, worlds)) is Some(inv) else {
      return
    }
    result = inv.concat(compose_decomposed(result)).decompose()
  }
  result = if rotation {
    { ..result, rotation: clamp_rotation(f, cid, result.rotation), }
  } else {
    {
      ..result,
      scale_x: clamp_axis(f, cid, result.scale_x, 183),
      scale_y: clamp_axis(f, cid, result.scale_y, 186),
    }
  }
  if clamp_local {
    result = parent_world_of(f, owner, worlds)
      .concat(compose_decomposed(result))
      .decompose()
  }
  let t = f.num(cid, 172, 1)
  worlds[owner] = if rotation {
    let cycle = @math.PI * 2.0
    let diff = shortest_diff(original.rotation % cycle, result.rotation % cycle)
    let angle = if diff.is_finite() {
      original.rotation + diff * t
    } else {
      original.rotation
    }
    compose_rotation(original, angle)
  } else {
    let ti = 1.0 - t
    compose_decomposed({
      ..original,
      scale_x: original.scale_x * ti + result.scale_x * t,
      scale_y: original.scale_y * ti + result.scale_y * t,
    })
  }
}

///|
fn apply_transform_constraint(
  f : Frame,
  cid : Int32,
  owner : Int32,
  target : Int32,
  worlds : Map[Int32, Matrix],
) -> Unit {
  if target <= 0 {
    return
  }
  let world_a = world_of(f, owner, worlds)
  guard constraint_target_world(f, cid, target, worlds) is Some(world_b) else {
    return
  }
  let tb = if f.num(cid, 180, 0.0) == 1.0 {
    parent_world_of(f, owner, worlds).concat(world_b)
  } else {
    world_b
  }
  let comp_a = world_a.decompose()
  let comp_b = tb.decompose()
  let angle_a = comp_a.rotation % (@math.PI * 2.0)
  let diff = shortest_diff(angle_a, comp_b.rotation % (@math.PI * 2.0))
  let t = f.num(cid, 172, 1.0)
  let ti = 1.0 - t
  let rot = if diff.is_finite() { angle_a + diff * t } else { comp_a.rotation }
  worlds[owner] = compose_decomposed({
    x: comp_a.x * ti + comp_b.x * t,
    y: comp_a.y * ti + comp_b.y * t,
    scale_x: comp_a.scale_x * ti + comp_b.scale_x * t,
    scale_y: comp_a.scale_y * ti + comp_b.scale_y * t,
    rotation: rot,
    skew: comp_a.skew * ti + comp_b.skew * t,
  })
}

///|
fn apply_distance_constraint(
  f : Frame,
  cid : Int32,
  owner : Int32,
  target : Int32,
  worlds : Map[Int32, Matrix],
) -> Unit {
  if target <= 0 {
    return
  }
  let world_a = world_of(f, owner, worlds)
  let world_t = world_of(f, target, worlds)
  let our = pt(world_a.x, world_a.y)
  let tgt = pt(world_t.x, world_t.y)
  let to_target = tgt.to(our)
  let current_dist = to_target.length()
  let dist = f.num(cid, 177, 100.0)
  let mode = f.num(cid, 178, 0.0).to_int()
  if (mode == 0 && current_dist < dist) || (mode == 1 && current_dist > dist) {
    return
  }
  if current_dist < 0.001 || !current_dist.is_finite() {
    return
  }
  let scale = dist / current_dist
  let pos_x = tgt.x + to_target.x * scale
  let pos_y = tgt.y + to_target.y * scale
  let t = f.num(cid, 172, 1.0)
  let ti = 1.0 - t
  worlds[owner] = {
    ..world_a,
    x: our.x * ti + pos_x * t,
    y: our.y * ti + pos_y * t,
  }
}

///|
priv struct ConstraintSpec {
  id : Int32
  kind : Int32
  target : Int32
  bones : Array[Int32]
}

///|
priv struct ConstraintStep {
  owner : Int32
  constraints : Array[ConstraintSpec]
}

///|
fn is_supported_constraint(kind : Int32) -> Bool {
  kind is (81 | 82 | 83 | 87 | 88 | 89 | 165)
}

///|
fn constraint_requires_target(kind : Int32) -> Bool {
  kind is (81 | 82 | 83 | 165)
}

///|
fn is_in_subtree(
  objects : Array[@rive.RivObject],
  node : Int32,
  roots : Array[Int32],
) -> Bool {
  let mut at = node
  while at > 0 {
    if roots.contains(at) {
      return true
    }
    at = int_field(objects[at], 5, 0)
  }
  false
}

///|
fn add_dep_edge(
  dependents : Array[Array[Int32]],
  indegree : Array[Int32],
  from : Int32,
  to : Int32,
) -> Unit {
  if from == to || dependents[from].contains(to) {
    return
  }
  dependents[from].push(to)
  indegree[to] += 1
}

///|
/// Validate supported constraints (81 IK, 82 Distance, 83 Transform,
/// 87 Translation, 88 Scale, 89 Rotation) once at load time and order owning
/// components iteratively with Kahn's topological sort. Invalid references,
/// cycles and excessive cascade depth record their constraint type warning and
/// are skipped safely without recursion.
fn build_constraints(
  objects : Array[@rive.RivObject],
  children : Array[Array[Int32]],
  warnings : Set[String],
) -> Array[ConstraintStep] {
  let n = objects.length()
  let by_owner : Array[Array[ConstraintSpec]] = Array::makei(n, fn(_) { [] })
  let mut valid_count = 0
  for id in 1..<n {
    let obj = objects[id]
    guard is_supported_constraint(obj.kind) else { continue }
    let kind = obj.kind
    let warn_name = @rive.type_name(kind)
    let owner = int_field(obj, 5, 0)
    let owner_ok = if kind == 81 {
      owner > 0 && is_bone(objects[owner].kind)
    } else {
      owner > 0 && is_transform_target(objects[owner].kind)
    }
    if !owner_ok {
      warnings.insert(warn_name)
      continue
    }
    let target : Int32 = match obj.props.get(173) {
      None | Some(@rive.Uint(4294967295U)) =>
        if constraint_requires_target(kind) {
          warnings.insert(warn_name)
          continue
        } else {
          -1
        }
      Some(@rive.Uint(v)) if v <= 2147483647U => {
        let tid = v.reinterpret_as_int()
        if tid > 0 &&
          objects.get(tid) is Some(t_obj) &&
          is_transform_target(t_obj.kind) {
          tid
        } else {
          warnings.insert(warn_name)
          continue
        }
      }
      _ => {
        warnings.insert(warn_name)
        continue
      }
    }
    let bones : Array[Int32] = if kind == 81 {
      let raw_parent_count = uint_field(obj, 175, 0U)
      build_ik_chain(objects, owner, raw_parent_count)
    } else {
      []
    }
    if target > 0 {
      let roots = if kind == 81 { bones } else { [owner] }
      if is_in_subtree(objects, target, roots) {
        warnings.insert(warn_name)
        continue
      }
    }
    by_owner[owner].push({ id, kind, target, bones, })
    valid_count += 1
  }
  if valid_count == 0 {
    return []
  }

  let is_node : Array[Bool] = Array::makei(n, fn(i) {
    i > 0 && is_transform_target(objects[i].kind)
  })
  let dependents : Array[Array[Int32]] = Array::makei(n, fn(_) { [] })
  let indegree : Array[Int32] = Array::make(n, 0)
  let bone_ik_tips : Map[Int32, Array[Int32]] = Map([])
  for u in 1..<n {
    for spec in by_owner[u] {
      if spec.kind == 81 {
        for b in spec.bones {
          let tips = bone_ik_tips.get_or_init(b, () => [])
          if !tips.contains(u) {
            tips.push(u)
          }
        }
      }
    }
  }
  for u in 1..<n {
    guard is_node[u] else { continue }
    let p = int_field(objects[u], 5, 0)
    if p > 0 && is_node[p] {
      add_dep_edge(dependents, indegree, p, u)
    }
    for spec in by_owner[u] {
      if spec.target > 0 && is_node[spec.target] {
        add_dep_edge(dependents, indegree, spec.target, u)
      }
      if spec.kind == 165 && spec.target > 0 {
        add_follow_path_deps(
          objects,
          children,
          spec.target,
          u,
          is_node,
          dependents,
          indegree,
        )
        // Ensure skinned target paths wait for any IK tip influencing their bones.
        let q : Array[Int32] = [spec.target]
        let mut qh = 0
        while qh < q.length() {
          let cur = q[qh]
          qh += 1
          let ck = objects[cur].kind
          if ck == 16 {
            for sub in children[cur] {
              guard objects[sub].kind == 43 else { continue }
              for t in children[sub] {
                guard objects[t].kind == 44 else { continue }
                let bid = int_field(objects[t], 95, -1)
                if bone_ik_tips.get(bid) is Some(tips) {
                  for tip in tips {
                    add_dep_edge(dependents, indegree, tip, u)
                  }
                }
              }
            }
          } else if ck is (3 | 2 | 40 | 41 | 147) {
            for sub in children[cur] {
              let sk = objects[sub].kind
              if is_path_kind(sk) || sk is (2 | 40 | 41 | 147) {
                q.push(sub)
              }
            }
          }
        }
      }
      if spec.kind == 81 && spec.bones.length() > 1 {
        let last = spec.bones.length() - 1
        for i in 0..<last {
          let ancestor = spec.bones[i]
          let chain_child = spec.bones[i + 1]
          for child in children[ancestor] {
            if child != chain_child && is_node[child] {
              add_dep_edge(dependents, indegree, u, child)
            }
          }
        }
      }
    }
  }

  let depth : Array[Int32] = Array::make(n, 0)
  let queue : Array[Int32] = []
  for u in 1..<n {
    if is_node[u] && indegree[u] == 0 {
      queue.push(u)
    }
  }

  let steps : Array[ConstraintStep] = []
  let mut head = 0
  while head < queue.length() {
    let u = queue[head]
    head += 1
    let has_c = !by_owner[u].is_empty()
    if has_c {
      if depth[u] < MAX_IK_CASCADE_DEPTH {
        steps.push({ owner: u, constraints: by_owner[u], })
      } else {
        for spec in by_owner[u] {
          warnings.insert(@rive.type_name(spec.kind))
        }
      }
    }
    let next_depth = if has_c { depth[u] + 1 } else { depth[u] }
    for v in dependents[u] {
      if next_depth > depth[v] {
        depth[v] = next_depth
      }
      indegree[v] -= 1
      if indegree[v] == 0 {
        queue.push(v)
      }
    }
  }

  for u in 1..<n {
    if is_node[u] && indegree[u] > 0 {
      for spec in by_owner[u] {
        warnings.insert(@rive.type_name(spec.kind))
      }
    }
  }
  steps
}

///|
/// Solve all valid constraints in precomputed topological order into a fresh
/// world-transform map (artboard content space) without mutating `f.pose`.
/// Collapsed owners and constraints targeting collapsed components are skipped.
fn Frame::solve_constraints(
  f : Frame,
  collapsed? : Array[Bool],
  worlds~ : Map[Int32, Matrix] = Map([]),
) -> Map[Int32, Matrix] {
  let col = match collapsed {
    Some(c) => c
    None => f.compute_collapsed()
  }
  if f.constraints.is_empty() {
    return worlds
  }
  for step in f.constraints {
    let owner = step.owner
    if is_collapsed(col, owner) {
      continue
    }
    if !worlds.contains(owner) {
      worlds[owner] = parent_world_of(f, owner, worlds).concat(
        f.transform(owner),
      )
    }
    for spec in step.constraints {
      if spec.target > 0 && is_collapsed(col, spec.target) {
        continue
      }
      match spec.kind {
        81 => apply_ik_constraint(f, spec.id, spec.target, spec.bones, worlds)
        82 => apply_distance_constraint(f, spec.id, owner, spec.target, worlds)
        83 => apply_transform_constraint(f, spec.id, owner, spec.target, worlds)
        87 =>
          apply_translation_constraint(f, spec.id, owner, spec.target, worlds)
        88 | 89 => spec.apply_scale_or_rotation(f, owner, worlds)
        165 =>
          apply_follow_path_constraint(
            f,
            spec.id,
            owner,
            spec.target,
            worlds,
            col,
          )
        _ => ()
      }
    }
  }
  worlds
}
