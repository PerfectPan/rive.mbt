///|
const MAX_IK_CASCADE_DEPTH : Int32 = 64

///|
priv struct IkPlan {
  id : Int32
  target : Int32
  /// Constrained bones in FK order: `[tip]` for 1-bone or `[parent, tip]` for 2-bone.
  bones : Array[Int32]
}

///|
fn is_bone(kind : Int32) -> Bool {
  kind == 40 || kind == 41
}

///|
fn is_transform_target(kind : Int32) -> Bool {
  match kind {
    2 | 3 | 4 | 7 | 8 | 16 | 40 | 41 | 51 | 52 => true
    _ => false
  }
}

///|
fn is_other_constraint(kind : Int32) -> Bool {
  match kind {
    79 | 80 | 82 | 83 | 85 | 87 | 88 | 89 | 90 | 165 | 520 | 521 | 522 | 625 =>
      true
    _ => false
  }
}

///|
fn has_other_constraint_on(
  objects : Array[@rive.RivObject],
  children : Array[Array[Int32]],
  id : Int32,
) -> Bool {
  for child in children[id] {
    if is_other_constraint(objects[child].kind) {
      return true
    }
  }
  false
}

///|
fn ancestor_has_other_constraint(
  objects : Array[@rive.RivObject],
  children : Array[Array[Int32]],
  start : Int32,
) -> Bool {
  let mut at = start
  while at > 0 {
    if has_other_constraint_on(objects, children, at) {
      return true
    }
    at = int_field(objects[at], 5, 0)
  }
  false
}

///|
fn is_in_subtree(
  objects : Array[@rive.RivObject],
  node : Int32,
  bones : Array[Int32],
) -> Bool {
  let mut at = node
  while at > 0 {
    if bones.contains(at) {
      return true
    }
    at = int_field(objects[at], 5, 0)
  }
  false
}

///|
/// Validate IKConstraint (81) nodes once at load time and return them in
/// dependency topological order. Only plain 1- and 2-bone chains without
/// stacking, cyclic targets, unsupported constraint combinations or excessive
/// cross-skeleton cascade depth run; all others record an "IKConstraint"
/// warning and are skipped.
fn build_iks(
  objects : Array[@rive.RivObject],
  children : Array[Array[Int32]],
  warnings : Set[String],
) -> Array[IkPlan] {
  let candidates : Array[IkPlan] = []
  let bone_uses : Map[Int32, Int32] = Map([])
  for id in 1..<objects.length() {
    let obj = objects[id]
    if obj.kind != 81 {
      continue
    }
    let tip = int_field(obj, 5, 0)
    if tip <= 0 || !is_bone(objects[tip].kind) {
      warnings.insert("IKConstraint")
      continue
    }
    let target = int_field(obj, 173, -1)
    if target <= 0 ||
      !(objects.get(target) is Some(t_obj) && is_transform_target(t_obj.kind)) {
      warnings.insert("IKConstraint")
      // Count this bone as touched so another IK on it still sees stacking.
      bone_uses[tip] = bone_uses.get(tip).unwrap_or(0) + 1
      continue
    }
    let raw_parent_count : UInt32 = match obj.props.get(175) {
      Some(@rive.Uint(v)) => v
      _ => 0U
    }
    let rev : Array[Int32] = [tip]
    let mut cur = tip
    let mut rem = raw_parent_count
    while rem > 0U {
      let p = int_field(objects[cur], 5, 0)
      if p > 0 && is_bone(objects[p].kind) {
        rev.push(p)
        cur = p
        rem -= 1U
        if rev.length() > 2 {
          break
        }
      } else {
        break
      }
    }
    if rev.length() > 2 || (rev.length() == 2 && objects[tip].kind != 40) {
      warnings.insert("IKConstraint")
      for b in rev {
        bone_uses[b] = bone_uses.get(b).unwrap_or(0) + 1
      }
      continue
    }
    let bones = if rev.length() == 2 { [rev[1], rev[0]] } else { [rev[0]] }
    if is_in_subtree(objects, target, bones) {
      warnings.insert("IKConstraint")
      for b in bones {
        bone_uses[b] = bone_uses.get(b).unwrap_or(0) + 1
      }
      continue
    }
    for b in bones {
      bone_uses[b] = bone_uses.get(b).unwrap_or(0) + 1
    }
    candidates.push({ id, target, bones, })
  }

  // Reject stacked constraints or chains affected by unsupported constraints.
  let filtered : Array[IkPlan] = []
  for plan in candidates {
    let mut bad = ancestor_has_other_constraint(objects, children, plan.target) ||
      ancestor_has_other_constraint(
        objects,
        children,
        int_field(objects[plan.bones[0]], 5, 0),
      )
    for b in plan.bones {
      if bone_uses.get(b).unwrap_or(0) > 1 ||
        has_other_constraint_on(objects, children, b) {
        bad = true
      }
    }
    if bad {
      warnings.insert("IKConstraint")
    } else {
      filtered.push(plan)
    }
  }

  let n = filtered.length()
  if n == 0 {
    return []
  }

  // Build inter-IK dependency graph iteratively (Kahn's topological sort) so
  // deep cross-skeleton target cascades never recurse or overflow the stack.
  let owner : Map[Int32, Int32] = Map([])
  for i, plan in filtered {
    for b in plan.bones {
      owner[b] = i
    }
  }
  let dependents : Array[Array[Int32]] = Array::makei(n, fn(_) { [] })
  let indegree : Array[Int32] = Array::make(n, 0)
  for i, plan in filtered {
    let seen : Array[Int32] = []
    for start in [plan.target, int_field(objects[plan.bones[0]], 5, 0)] {
      let mut at = start
      while at > 0 {
        if owner.get(at) is Some(upstream) &&
          upstream != i &&
          !seen.contains(upstream) {
          seen.push(upstream)
          dependents[upstream].push(i)
          indegree[i] += 1
        }
        at = int_field(objects[at], 5, 0)
      }
    }
  }

  let depth : Array[Int32] = Array::make(n, 0)
  let queue : Array[Int32] = []
  for i in 0..<n {
    if indegree[i] == 0 {
      queue.push(i)
    }
  }

  let iks : Array[IkPlan] = []
  let mut head = 0
  while head < queue.length() {
    let u = queue[head]
    head += 1
    if depth[u] < MAX_IK_CASCADE_DEPTH {
      iks.push(filtered[u])
    } else {
      warnings.insert("IKConstraint")
    }
    let next_depth = depth[u] + 1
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

  // Any node that never reached indegree 0 participates in or depends on a cycle.
  if head < n {
    warnings.insert("IKConstraint")
  }
  iks
}

///|
fn clamped_acos(num : Double, den : Double) -> Double {
  if den <= 0.0 || !den.is_finite() {
    if num < 0.0 {
      @math.PI
    } else {
      0.0
    }
  } else {
    let ratio = num / den
    if !ratio.is_finite() {
      if num < 0.0 {
        @math.PI
      } else {
        0.0
      }
    } else {
      @math.acos(ratio.clamp(min=-1.0, max=1.0))
    }
  }
}

///|
fn blend_angle(from : Double, to : Double, strength : Double) -> Double {
  let two_pi = @math.PI * 2.0
  let from_a = from % two_pi
  let to_a = to % two_pi
  let mut diff = to_a - from_a
  if !diff.is_finite() {
    return from_a
  }
  while diff > @math.PI {
    diff -= two_pi
  }
  while diff < -@math.PI {
    diff += two_pi
  }
  from_a + diff * strength
}

///|
fn Frame::solve_ik(
  f : Frame,
  plan : IkPlan,
  overrides : Map[Int32, Matrix],
) -> Unit {
  let (target_world, _) = f.world_with(plan.target, identity(), overrides)
  let b1 = plan.bones[0]
  let parent1 = int_field(f.objects[b1], 5, 0)
  let (parent1_world, _) = f.world_with(parent1, identity(), overrides)
  let inv_p1 = parent1_world.invert_or_identity()
  let w1 = parent1_world.concat(f.transform(b1))
  let c1 = inv_p1.concat(w1).decompose()
  let strength = f.num(plan.id, 172, 1.0)
  if plan.bones.length() == 1 {
    let p_a = pt(w1.x, w1.y)
    let p_bt = pt(target_world.x, target_world.y)
    let to_target_local = inv_p1.apply_dir(p_a.to(p_bt))
    let r1 = @math.atan2(to_target_local.y, to_target_local.x)
    let final_r1 = if strength == 1.0 {
      r1
    } else {
      blend_angle(c1.rotation, r1, strength)
    }
    overrides[b1] = compose_rotation(c1, final_r1)
  } else {
    let b2 = plan.bones[1]
    let w2 = w1.concat(f.transform(b2))
    let inv_p2 = w1.invert_or_identity()
    let c2 = inv_p2.concat(w2).decompose()
    let p_a = inv_p1.apply(pt(w1.x, w1.y))
    let p_c = inv_p1.apply(pt(w2.x, w2.y))
    let tip2 = w2.apply(pt(f.num(b2, 89, 0), 0))
    let p_b = inv_p1.apply(tip2)
    let p_bt = inv_p1.apply(pt(target_world.x, target_world.y))
    let av = p_c.to(p_b)
    let bv = p_a.to(p_c)
    let cv = p_a.to(p_bt)
    let a = av.length()
    let b = bv.length()
    let c = cv.length()
    let ang_a = clamped_acos(-a * a + b * b + c * c, 2.0 * b * c)
    let ang_c = clamped_acos(a * a + b * b - c * c, 2.0 * a * b)
    let invert = f.num(plan.id, 174, 0.0) != 0.0
    let base = @math.atan2(cv.y, cv.x)
    let (r1, r2) = if invert {
      (base - ang_a, -ang_c + @math.PI)
    } else {
      (ang_a + base, ang_c - @math.PI)
    }
    let final_r1 = if strength == 1.0 {
      r1
    } else {
      blend_angle(c1.rotation, r1, strength)
    }
    let final_r2 = if strength == 1.0 {
      r2
    } else {
      blend_angle(c2.rotation, r2, strength)
    }
    overrides[b1] = compose_rotation(c1, final_r1)
    overrides[b2] = compose_rotation(c2, final_r2)
  }
}

///|
/// Solve all valid 1- and 2-bone IK constraints in precomputed topological
/// order into a fresh local-transform map without mutating `f.pose`.
fn Frame::solve_iks(f : Frame) -> Map[Int32, Matrix] {
  let overrides : Map[Int32, Matrix] = Map([])
  for plan in f.iks {
    f.solve_ik(plan, overrides)
  }
  overrides
}
