///|
const MAX_IK_CASCADE_DEPTH : Int32 = 64

///|
fn is_bone(kind : Int32) -> Bool {
  kind == 40 || kind == 41
}

///|
/// Match rive::TransformComponent subclasses supported as constraint owners
/// and targets, excluding Artboard (1) and non-transform components.
fn is_transform_target(kind : Int32) -> Bool {
  match kind {
    2
    | 3
    | 4
    | 7
    | 8
    | 16
    | 40
    | 41
    | 51
    | 52
    | 92
    | 100
    | 134
    | 147
    | 409
    | 451
    | 452
    | 508 => true
    _ => false
  }
}

///|
/// Build an IKConstraint's bone chain in FK order (top to bottom), matching
/// Rive's IKConstraint::onAddedClean walk up parentBoneCount bone ancestors.
fn build_ik_chain(
  objects : Array[@rive.RivObject],
  tip : Int32,
  raw_parent_count : UInt32,
) -> Array[Int32] {
  let rev : Array[Int32] = [tip]
  let mut cur = tip
  let mut rem = raw_parent_count
  while rem > 0U {
    let p = int_field(objects[cur], 5, 0)
    if p > 0 && is_bone(objects[p].kind) {
      rev.push(p)
      cur = p
      rem -= 1U
    } else {
      break
    }
  }
  let n = rev.length()
  Array::makei(n, fn(i) { rev[n - 1 - i] })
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
priv struct IkLink {
  bone : Int32
  comp : Decomposed
  mut parent_world_inv : Matrix
  mut local_m : Matrix
  mut angle : Double
}

///|
fn ik_constrain_rotation(
  f : Frame,
  link : IkLink,
  rotation : Double,
  worlds : Map[Int32, Matrix],
) -> Unit {
  let m = compose_rotation(link.comp, rotation)
  link.local_m = m
  worlds[link.bone] = parent_world_of(f, link.bone, worlds).concat(m)
}

///|
fn ik_solve1(
  f : Frame,
  fk1 : IkLink,
  target_world : Point,
  worlds : Map[Int32, Matrix],
) -> Unit {
  let w1 = world_of(f, fk1.bone, worlds)
  let p_a = pt(w1.x, w1.y)
  let to_target_local = fk1.parent_world_inv.apply_dir(p_a.to(target_world))
  let r = @math.atan2(to_target_local.y, to_target_local.x)
  ik_constrain_rotation(f, fk1, r, worlds)
  fk1.angle = r
}

///|
fn ik_solve2(
  f : Frame,
  chain : Array[IkLink],
  idx1 : Int32,
  idx2 : Int32,
  target_world : Point,
  invert : Bool,
  worlds : Map[Int32, Matrix],
) -> Unit {
  let fk1 = chain[idx1]
  let first_child = chain[idx1 + 1]
  let fk2 = chain[idx2]
  let iworld = fk1.parent_world_inv
  let w1 = world_of(f, fk1.bone, worlds)
  let w_first = world_of(f, first_child.bone, worlds)
  let w2 = world_of(f, fk2.bone, worlds)
  let p_a = iworld.apply(pt(w1.x, w1.y))
  let p_c = iworld.apply(pt(w_first.x, w_first.y))
  let tip2 = w2.apply(pt(f.num(fk2.bone, 89, 0.0), 0.0))
  let p_b = iworld.apply(tip2)
  let p_bt = iworld.apply(target_world)
  let av = p_c.to(p_b)
  let bv = p_a.to(p_c)
  let cv = p_a.to(p_bt)
  let a = av.length()
  let b = bv.length()
  let c = cv.length()
  let ang_a = clamped_acos(-a * a + b * b + c * c, 2.0 * b * c)
  let ang_c = clamped_acos(a * a + b * b - c * c, 2.0 * a * b)
  let base = @math.atan2(cv.y, cv.x)
  let (r1, r2) = if idx2 != idx1 + 1 {
    let second_child = chain[idx1 + 2]
    let pc_world = pt(w_first.x, w_first.y)
    let av_local = second_child.parent_world_inv.apply_dir(pc_world.to(tip2))
    let correction = -@math.atan2(av_local.y, av_local.x)
    if invert {
      (base - ang_a, -ang_c + @math.PI + correction)
    } else {
      (ang_a + base, ang_c - @math.PI + correction)
    }
  } else if invert {
    (base - ang_a, -ang_c + @math.PI)
  } else {
    (ang_a + base, ang_c - @math.PI)
  }
  ik_constrain_rotation(f, fk1, r1, worlds)
  ik_constrain_rotation(f, first_child, r2, worlds)
  if idx1 + 1 != idx2 {
    worlds[fk2.bone] = parent_world_of(f, fk2.bone, worlds).concat(fk2.local_m)
  }
  fk1.angle = r1
  first_child.angle = r2
}

///|
/// Solve an IKConstraint of arbitrary chain length (1, 2, or N>=3 bones)
/// directly on `worlds`, preserving prior constraints on chain bones and
/// blending smoothly against the pre-IK pose.
fn apply_ik_constraint(
  f : Frame,
  cid : Int32,
  target : Int32,
  bones : Array[Int32],
  worlds : Map[Int32, Matrix],
) -> Unit {
  if bones.is_empty() || target <= 0 {
    return
  }
  let target_m = world_of(f, target, worlds)
  let target_world = pt(target_m.x, target_m.y)
  let count = bones.length()
  for b in bones {
    if !worlds.contains(b) {
      worlds[b] = world_of(f, b, worlds)
    }
  }
  let chain : Array[IkLink] = Array::makei(count, fn(i) {
    let b = bones[i]
    let p_inv = parent_world_of(f, b, worlds).invert_or_identity()
    let local_m = p_inv.concat(world_of(f, b, worlds))
    let comp = local_m.decompose()
    { bone: b, comp, parent_world_inv: p_inv, local_m, angle: 0.0, }
  })
  let invert = f.num(cid, 174, 0.0) != 0.0
  if count == 1 {
    ik_solve1(f, chain[0], target_world, worlds)
  } else if count == 2 {
    ik_solve2(f, chain, 0, 1, target_world, invert, worlds)
  } else {
    let last = count - 1
    for i in 0..<last {
      ik_solve2(f, chain, i, last, target_world, invert, worlds)
      for j in (i + 1)..<last {
        chain[j].parent_world_inv = parent_world_of(f, chain[j].bone, worlds).invert_or_identity()
      }
    }
  }
  let strength = f.num(cid, 172, 1.0)
  if strength != 1.0 {
    for fk in chain {
      let angle = blend_angle(fk.comp.rotation, fk.angle, strength)
      ik_constrain_rotation(f, fk, angle, worlds)
    }
  }
}
