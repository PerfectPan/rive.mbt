///|
fn invert_matrix(m : Matrix) -> Matrix? {
  let det = m.a * m.d - m.b * m.c
  if !det.is_finite() || det == 0.0 {
    return None
  }
  let inv = 1.0 / det
  if !inv.is_finite() {
    return None
  }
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
fn Frame::component_xy(f : Frame, id : Int32) -> Point {
  match f.objects[id].kind {
    41 => pt(f.num(id, 90, 0.0), f.num(id, 91, 0.0))
    40 => {
      let parent = int_field(f.objects[id], 5, 0)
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
  match worlds.get(id) {
    Some(m) => m
    None => {
      let mut m = identity()
      let mut at = id
      while at > 0 {
        match worlds.get(at) {
          Some(w) => return w.concat(m)
          None => {
            m = f.transform(at).concat(m)
            at = int_field(f.objects[at], 5, 0)
          }
        }
      }
      m
    }
  }
}

///|
fn parent_world_of(
  f : Frame,
  id : Int32,
  worlds : Map[Int32, Matrix],
) -> Matrix {
  let parent = int_field(f.objects[id], 5, 0)
  world_of(f, parent, worlds)
}

///|
fn apply_translation_constraint(
  f : Frame,
  cid : Int32,
  owner : Int32,
  target : Int32,
  worlds : Map[Int32, Matrix],
) -> Unit {
  let world_a = world_of(f, owner, worlds)
  let trans_a = pt(world_a.x, world_a.y)
  let mut bx = trans_a.x
  let mut by = trans_a.y
  if target > 0 {
    let source_local = f.num(cid, 179, 0.0) == 1.0
    let dest_local = f.num(cid, 180, 0.0) == 1.0
    let does_copy_x = f.num(cid, 189, 1.0) != 0.0
    let does_copy_y = f.num(cid, 192, 1.0) != 0.0
    let use_offset = f.num(cid, 188, 0.0) != 0.0
    let local_a = if use_offset && (does_copy_x || does_copy_y) {
      f.component_xy(owner)
    } else {
      pt(0.0, 0.0)
    }
    let mut tb = world_of(f, target, worlds)
    if source_local {
      guard invert_matrix(parent_world_of(f, target, worlds)) is Some(inv) else {
        return
      }
      tb = inv.concat(tb)
    }
    bx = tb.x
    by = tb.y
    if !does_copy_x {
      bx = if dest_local { 0.0 } else { trans_a.x }
    } else {
      bx = bx * f.num(cid, 182, 1.0)
      if use_offset {
        bx += local_a.x
      }
    }
    if !does_copy_y {
      by = if dest_local { 0.0 } else { trans_a.y }
    } else {
      by = by * f.num(cid, 185, 1.0)
      if use_offset {
        by += local_a.y
      }
    }
    if dest_local {
      let p = parent_world_of(f, owner, worlds).apply(pt(bx, by))
      bx = p.x
      by = p.y
    }
  }
  let clamp_local = f.num(cid, 195, 0.0) == 1.0
  if clamp_local {
    guard invert_matrix(parent_world_of(f, owner, worlds)) is Some(inv) else {
      return
    }
    let p = inv.apply(pt(bx, by))
    bx = p.x
    by = p.y
  }
  if f.num(cid, 191, 0.0) != 0.0 {
    let max_x = f.num(cid, 184, 0.0)
    if bx > max_x {
      bx = max_x
    }
  }
  if f.num(cid, 190, 0.0) != 0.0 {
    let min_x = f.num(cid, 183, 0.0)
    if bx < min_x {
      bx = min_x
    }
  }
  if f.num(cid, 194, 0.0) != 0.0 {
    let max_y = f.num(cid, 187, 0.0)
    if by > max_y {
      by = max_y
    }
  }
  if f.num(cid, 193, 0.0) != 0.0 {
    let min_y = f.num(cid, 186, 0.0)
    if by < min_y {
      by = min_y
    }
  }
  if clamp_local {
    let p = parent_world_of(f, owner, worlds).apply(pt(bx, by))
    bx = p.x
    by = p.y
  }
  let t = f.num(cid, 172, 1.0)
  let ti = 1.0 - t
  worlds[owner] = {
    ..world_a,
    x: trans_a.x * ti + bx * t,
    y: trans_a.y * ti + by * t,
  }
}

///|
fn apply_scale_constraint(
  f : Frame,
  cid : Int32,
  owner : Int32,
  target : Int32,
  worlds : Map[Int32, Matrix],
) -> Unit {
  let world_a = world_of(f, owner, worlds)
  let comp_a = world_a.decompose()
  let mut comp_b = comp_a
  if target > 0 {
    let source_local = f.num(cid, 179, 0.0) == 1.0
    let dest_local = f.num(cid, 180, 0.0) == 1.0
    let does_copy_x = f.num(cid, 189, 1.0) != 0.0
    let does_copy_y = f.num(cid, 192, 1.0) != 0.0
    let use_offset = f.num(cid, 188, 0.0) != 0.0
    let mut tb = world_of(f, target, worlds)
    if source_local {
      guard invert_matrix(parent_world_of(f, target, worlds)) is Some(inv) else {
        return
      }
      tb = inv.concat(tb)
    }
    let raw_b = tb.decompose()
    let sx = if !does_copy_x {
      if dest_local {
        1.0
      } else {
        comp_a.scale_x
      }
    } else {
      let s = raw_b.scale_x * f.num(cid, 182, 1.0)
      if use_offset {
        s * f.num(owner, 16, 1.0)
      } else {
        s
      }
    }
    let sy = if !does_copy_y {
      if dest_local {
        1.0
      } else {
        comp_a.scale_y
      }
    } else {
      let s = raw_b.scale_y * f.num(cid, 185, 1.0)
      if use_offset {
        s * f.num(owner, 17, 1.0)
      } else {
        s
      }
    }
    comp_b = { ..raw_b, scale_x: sx, scale_y: sy, }
    if dest_local {
      let m = parent_world_of(f, owner, worlds).concat(
        compose_decomposed(comp_b),
      )
      comp_b = m.decompose()
    }
  }
  let clamp_local = f.num(cid, 195, 0.0) == 1.0
  if clamp_local {
    guard invert_matrix(parent_world_of(f, owner, worlds)) is Some(inv) else {
      return
    }
    comp_b = inv.concat(compose_decomposed(comp_b)).decompose()
  }
  let mut sx = comp_b.scale_x
  let mut sy = comp_b.scale_y
  if f.num(cid, 191, 0.0) != 0.0 {
    let max_x = f.num(cid, 184, 0.0)
    if sx > max_x {
      sx = max_x
    }
  }
  if f.num(cid, 190, 0.0) != 0.0 {
    let min_x = f.num(cid, 183, 0.0)
    if sx < min_x {
      sx = min_x
    }
  }
  if f.num(cid, 194, 0.0) != 0.0 {
    let max_y = f.num(cid, 187, 0.0)
    if sy > max_y {
      sy = max_y
    }
  }
  if f.num(cid, 193, 0.0) != 0.0 {
    let min_y = f.num(cid, 186, 0.0)
    if sy < min_y {
      sy = min_y
    }
  }
  comp_b = { ..comp_b, scale_x: sx, scale_y: sy, }
  if clamp_local {
    let m = parent_world_of(f, owner, worlds).concat(compose_decomposed(comp_b))
    comp_b = m.decompose()
  }
  let t = f.num(cid, 172, 1.0)
  let ti = 1.0 - t
  worlds[owner] = compose_decomposed({
    ..comp_a,
    scale_x: comp_a.scale_x * ti + comp_b.scale_x * t,
    scale_y: comp_a.scale_y * ti + comp_b.scale_y * t,
  })
}

///|
fn apply_rotation_constraint(
  f : Frame,
  cid : Int32,
  owner : Int32,
  target : Int32,
  worlds : Map[Int32, Matrix],
) -> Unit {
  let world_a = world_of(f, owner, worlds)
  let comp_a = world_a.decompose()
  let mut comp_b = comp_a
  if target > 0 {
    let source_local = f.num(cid, 179, 0.0) == 1.0
    let dest_local = f.num(cid, 180, 0.0) == 1.0
    let does_copy = f.num(cid, 189, 1.0) != 0.0
    let use_offset = f.num(cid, 188, 0.0) != 0.0
    let mut tb = world_of(f, target, worlds)
    if source_local {
      guard invert_matrix(parent_world_of(f, target, worlds)) is Some(inv) else {
        return
      }
      tb = inv.concat(tb)
    }
    let raw_b = tb.decompose()
    let rot = if !does_copy {
      if dest_local {
        0.0
      } else {
        comp_a.rotation
      }
    } else {
      let r = raw_b.rotation * f.num(cid, 182, 1.0)
      if use_offset {
        r + f.num(owner, 15, 0.0)
      } else {
        r
      }
    }
    comp_b = { ..raw_b, rotation: rot, }
    if dest_local {
      let m = parent_world_of(f, owner, worlds).concat(
        compose_decomposed(comp_b),
      )
      comp_b = m.decompose()
    }
  }
  let clamp_local = f.num(cid, 195, 0.0) == 1.0
  if clamp_local {
    guard invert_matrix(parent_world_of(f, owner, worlds)) is Some(inv) else {
      return
    }
    comp_b = inv.concat(compose_decomposed(comp_b)).decompose()
  }
  let has_min = f.num(cid, 190, 0.0) != 0.0
  let has_max = f.num(cid, 191, 0.0) != 0.0
  if has_min || has_max {
    let min_v = f.num(cid, 183, 0.0)
    let max_v = f.num(cid, 184, 0.0)
    let center = if has_min && has_max {
      (min_v + max_v) * 0.5
    } else if has_max {
      max_v
    } else {
      min_v
    }
    let two_pi = @math.PI * 2.0
    let mut rot = comp_b.rotation - center
    rot -= two_pi * ((rot + @math.PI) / two_pi).floor()
    rot += center
    if has_max && rot > max_v {
      rot = max_v
    }
    if has_min && rot < min_v {
      rot = min_v
    }
    comp_b = { ..comp_b, rotation: rot, }
  }
  if clamp_local {
    let m = parent_world_of(f, owner, worlds).concat(compose_decomposed(comp_b))
    comp_b = m.decompose()
  }
  let two_pi = @math.PI * 2.0
  let angle_a = comp_a.rotation % two_pi
  let angle_b = comp_b.rotation % two_pi
  let mut diff = angle_b - angle_a
  if diff > @math.PI {
    diff -= two_pi
  } else if diff < -@math.PI {
    diff += two_pi
  }
  let rot = if diff.is_finite() {
    comp_a.rotation + diff * f.num(cid, 172, 1.0)
  } else {
    comp_a.rotation
  }
  worlds[owner] = compose_rotation(comp_a, rot)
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
  let mut tb = world_of(f, target, worlds)
  if f.num(cid, 179, 0.0) == 1.0 {
    guard invert_matrix(parent_world_of(f, target, worlds)) is Some(inv) else {
      return
    }
    tb = inv.concat(tb)
  }
  if f.num(cid, 180, 0.0) == 1.0 {
    tb = parent_world_of(f, owner, worlds).concat(tb)
  }
  let comp_a = world_a.decompose()
  let comp_b = tb.decompose()
  let two_pi = @math.PI * 2.0
  let angle_a = comp_a.rotation % two_pi
  let angle_b = comp_b.rotation % two_pi
  let mut diff = angle_b - angle_a
  if diff > @math.PI {
    diff -= two_pi
  } else if diff < -@math.PI {
    diff += two_pi
  }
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
  if mode == 0 && current_dist < dist {
    return
  }
  if mode == 1 && current_dist > dist {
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
  match kind {
    81 | 82 | 83 | 87 | 88 | 89 | 165 => true
    _ => false
  }
}

///|
fn constraint_requires_target(kind : Int32) -> Bool {
  match kind {
    81 | 82 | 83 | 165 => true
    _ => false
  }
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
    if !is_supported_constraint(obj.kind) {
      continue
    }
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
      let raw_parent_count : UInt32 = match obj.props.get(175) {
        Some(@rive.Uint(v)) => v
        _ => 0U
      }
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
          match bone_ik_tips.get(b) {
            Some(tips) => if !tips.contains(u) { tips.push(u) }
            None => bone_ik_tips[b] = [u]
          }
        }
      }
    }
  }
  for u in 1..<n {
    if !is_node[u] {
      continue
    }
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
              if objects[sub].kind == 43 {
                for t in children[sub] {
                  if objects[t].kind == 44 {
                    let bid = int_field(objects[t], 95, -1)
                    if bone_ik_tips.get(bid) is Some(tips) {
                      for tip in tips {
                        add_dep_edge(dependents, indegree, tip, u)
                      }
                    }
                  }
                }
              }
            }
          } else if ck == 3 || ck == 2 || ck == 40 || ck == 41 || ck == 147 {
            for sub in children[cur] {
              let sk = objects[sub].kind
              if is_path_kind(sk) ||
                sk == 2 ||
                sk == 40 ||
                sk == 41 ||
                sk == 147 {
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
        88 => apply_scale_constraint(f, spec.id, owner, spec.target, worlds)
        89 => apply_rotation_constraint(f, spec.id, owner, spec.target, worlds)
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
