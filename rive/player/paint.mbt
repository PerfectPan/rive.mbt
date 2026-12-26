///|
#derive(Default)
priv struct DrawOrderPlan {
  drawables : Array[Int32]
  flattened_rules : Map[Int32, Int32]
  targets : Array[Int32]
  /// Valid DrawTarget IDs in dependency discovery order, with the slot
  /// of the referenced drawable in the front-to-back list.
  target_slots : Map[Int32, Int32]
}

///|
fn is_drawable_kind(kind : Int32) -> Bool {
  kind is (3 | 92 | 100 | 134 | 409 | 451 | 452 | 513 | 559 | 569)
}

///|
fn is_clip_source_kind(kind : Int32) -> Bool {
  kind is (1 | 2 | 3 | 40 | 41 | 92 | 100 | 134 | 147 | 409 | 451 | 452 | 508)
}

///|
/// Build draw-rule ownership and topological DrawTarget order matching
/// Artboard::initialize. Targets pointing at missing or non-drawable IDs are
/// dropped safely; cyclic target graphs terminate without hanging.
fn Frame::build_draw_order(
  self : Frame,
  warnings : Set[String],
) -> DrawOrderPlan {
  let { objects, children, index, .. } = self
  let plan : DrawOrderPlan = Default::default()
  let { drawables, flattened_rules, targets, target_slots, } = plan
  let component_rules : Map[Int32, Int32] = Map([])
  let owned_pairs : Array[(Int32, Int32)] = []

  for id in 1..<objects.length() {
    let kind = objects[id].kind
    if !index.has_layout && is_drawable_kind(kind) {
      drawables.push(id)
    } else if kind == 49 {
      let owner = int_field(objects[id], 5, -1)
      if owner >= 0 && owner < objects.length() {
        component_rules[owner] = id
        owned_pairs.push((owner, id))
      } else {
        warnings.insert("DrawRules")
      }
    } else if kind == 48 {
      let parent = int_field(objects[id], 5, -1)
      if !(objects.get(parent) is Some(p) && p.kind == 49) {
        warnings.insert("DrawTarget")
      }
    }
  }

  if index.has_layout {
    // Layout containers paint behind their contents. Use postorder for the
    // front-to-back list so a draw rule can still move a whole container.
    fn collect(owner : Int32) -> Unit {
      for child in children[owner] {
        collect(child)
        if is_drawable_kind(objects[child].kind) {
          drawables.push(child)
        }
      }
    }
    collect(0)
  }
  guard !owned_pairs.is_empty() else { return plan }
  let slots : Map[Int32, Int32] = Map([])
  for slot, drawable in drawables {
    slots[drawable] = slot
    let mut at = drawable
    for _ in 0..<128 {
      if component_rules.get(at) is Some(rule_id) {
        flattened_rules[drawable] = rule_id
        break
      }
      if at <= 0 {
        break
      }
      at = self.parents[at]
    }
  }

  // Keep the original owner sort and skip all but the last rule of each
  // group. Discovery order also decides the fallback order for cycles.
  owned_pairs.sort_by((a, b) => a.0.compare(b.0))
  let by_rule : Map[Int32, Array[Int32]] = Map([])
  let dependents : Map[Int32, Array[Int32]] = Map([])
  for i, (owner, rule) in owned_pairs {
    if owned_pairs.get(i + 1) is Some((next, _)) && next == owner {
      continue
    }
    for child in children[rule] {
      let obj = objects[child]
      guard obj.kind == 48 && slots.get(int_field(obj, 119, -1)) is Some(slot) else {
        continue
      }
      target_slots[child] = slot
      by_rule.get_or_init(rule, () => []).push(child)
      dependents[child] = []
    }
  }
  for target, slot in target_slots {
    guard flattened_rules.get(drawables[slot]) is Some(rule) &&
      by_rule.get(rule) is Some(deps) else {
      continue
    }
    for dep in deps {
      dependents[dep].push(target)
    }
  }

  // False marks the active DFS path. A cycle abandons only its unfinished
  // branch so a later root can still visit the remaining dependencies.
  let visited : Map[Int32, Bool] = Map([])
  fn visit(node : Int32) -> Bool {
    if visited.get(node) is Some(done) {
      return done
    }
    visited[node] = false
    for dep in dependents[node] {
      guard visit(dep) else {
        visited.remove(node)
        return false
      }
    }
    visited[node] = true
    targets.push(node)
    true
  }
  for target, _ in target_slots {
    ignore(visit(target))
  }
  targets.rev_in_place()
  for target, _ in target_slots {
    if !visited.contains(target) {
      targets.push(target)
    }
  }

  plan
}

///|
/// Resolve draw order for the current frame, applying active DrawRules/DrawTarget
/// splicing with cycle protection. Returns component IDs in back-to-front draw order.
fn Frame::ordered_drawables(f : Frame, plan : DrawOrderPlan) -> Array[Int32] {
  let n = plan.drawables.length()
  if n == 0 {
    let fallback : Array[Int32] = []
    for id = f.objects.length() - 1; id >= 1; id = id - 1 {
      if is_drawable_kind(f.objects[id].kind) {
        fallback.push(id)
      }
    }
    return fallback
  }
  if plan.targets.is_empty() {
    return plan.drawables.rev()
  }

  let prev : Array[Int32] = Array::make(n, -1)
  let next : Array[Int32] = Array::make(n, -1)
  let chains : Map[Int32, (Int32, Int32)] = Map([])
  let mut main_last : Int32 = -1
  for slot in 0..<n {
    let d = plan.drawables[slot]
    let active_target = match plan.flattened_rules.get(d) {
      Some(rule_id) => f.int_prop(rule_id, 121, -1)
      None => -1
    }
    if plan.target_slots.contains(active_target) {
      match chains.get(active_target) {
        Some((first, last)) => {
          next[last] = slot
          prev[slot] = last
          chains[active_target] = (first, slot)
        }
        None => chains[active_target] = (slot, slot)
      }
    } else {
      prev[slot] = main_last
      if main_last >= 0 {
        next[main_last] = slot
      }
      main_last = slot
    }
  }

  for t in plan.targets {
    guard chains.get(t) is Some((first, last)) else { continue }
    let target_slot = plan.target_slots[t]
    // Guard against splicing a chain onto a member of itself (runtime cycle).
    let mut in_chain = false
    let mut scan = first
    let mut steps = 0
    while scan >= 0 && steps <= n {
      if scan == target_slot {
        in_chain = true
        break
      }
      if scan == last {
        break
      }
      scan = next[scan]
      steps += 1
    }
    if in_chain {
      continue
    }
    let placement = f.int_prop(t, 120, 0)
    if placement == 0 {
      // DrawTargetPlacement::before
      let p = prev[target_slot]
      if p >= 0 {
        next[p] = first
        prev[first] = p
      }
      prev[target_slot] = last
      next[last] = target_slot
    } else {
      // DrawTargetPlacement::after
      let nx = next[target_slot]
      if nx >= 0 {
        prev[nx] = last
        next[last] = nx
      }
      if target_slot == main_last {
        main_last = last
      }
      next[target_slot] = first
      prev[first] = target_slot
    }
  }

  // Walk from main_last backwards through prev (back-to-front draw order),
  // guarding with visited bits so a malformed cycle can never loop forever.
  let out : Array[Int32] = []
  let visited : Array[Bool] = Array::make(n, false)
  let mut cur = main_last
  while cur >= 0 && !visited[cur] {
    visited[cur] = true
    out.push(plan.drawables[cur])
    cur = prev[cur]
  }
  out
}

///|
/// Collect world-space clipping contours from a ClippingShape's source subtree.
/// Supports both single Shape sources and Node/group sources containing multiple Shapes.
fn Frame::collect_clip_source(
  f : Frame,
  source_id : Int32,
  offset : Matrix,
  overrides : Map[Int32, Matrix],
  out : Array[Contour],
  collapsed : Array[Bool],
  clockwise : Bool,
) -> Unit {
  if is_collapsed(collapsed, source_id) ||
    source_id <= 0 ||
    source_id >= f.objects.length() {
    return
  }
  let kind = f.objects[source_id].kind
  if kind == 3 {
    let (local_world, _) = f.world_with(source_id, identity(), overrides)
    let inv_world = local_world.invert_or_identity()
    let matrix = offset.concat(local_world)
    let turn_around = clockwise && matrix_det(local_world) < 0.0
    let local_raw = f.outline(
      source_id,
      identity(),
      inv_world,
      overrides,
      collapsed,
    )
    let mut local_cw : Array[Contour]? = None
    // If the source shape has Fill(s) with TrimPath effects, trim in shape space
    // then map to root artboard space (matching ClippingShape::addFillPaths).
    let mut added_effected = false
    let mut needs_raw = false
    for child in f.children[source_id] {
      if is_collapsed(collapsed, child) || f.objects[child].kind != 20 {
        continue
      }
      let fill_cw = f.num(child, 40, 0) == 2
      let mut trimmed : Array[Contour]? = None
      for sub in f.children[child] {
        guard f.objects[sub].kind == 47 else { continue }
        let mode = int_field(f.objects[sub], 117, 0)
        if mode != 1 && mode != 2 {
          continue
        }
        let before = match trimmed {
          Some(c) => c
          None =>
            if fill_cw {
              match local_cw {
                Some(cw) => cw
                None => {
                  let cw = f.outline(
                    source_id,
                    identity(),
                    inv_world,
                    overrides,
                    collapsed,
                    clockwise_turn=false,
                    shape_inv=inv_world,
                  )
                  local_cw = Some(cw)
                  cw
                }
              }
            } else {
              local_raw
            }
        }
        trimmed = Some(
          trim_contours(
            before,
            f.num(sub, 114, 0),
            f.num(sub, 115, 0),
            f.num(sub, 116, 0),
            mode,
            true,
          ),
        )
      }
      match trimmed {
        Some(effected) => {
          added_effected = true
          for c in effected {
            let mapped = transform_contour(c, matrix)
            out.push(if turn_around { reverse_contour(mapped) } else { mapped })
          }
        }
        None => needs_raw = true
      }
    }
    if !added_effected || needs_raw {
      let world_contours = if clockwise {
        f.outline(
          source_id,
          matrix,
          offset,
          overrides,
          collapsed,
          clockwise_turn=turn_around,
          shape_inv=inv_world,
        )
      } else {
        f.outline(source_id, matrix, offset, overrides, collapsed)
      }
      out.append(world_contours)
    }
  }
  for child in f.children[source_id] {
    if is_clip_source_kind(f.objects[child].kind) {
      f.collect_clip_source(child, offset, overrides, out, collapsed, clockwise)
    }
  }
}

///|
/// Collect all ClippingShapes attached to `id` and every ancestor up to the
/// artboard root so nodes, groups, reordered drawables and nested artboards
/// inherit ancestor masks consistently for both rendering and hit testing.
fn Frame::ancestor_masks(
  f : Frame,
  id : Int32,
  offset : Matrix,
  inherited : Array[ClipPath],
  overrides : Map[Int32, Matrix],
) -> Array[ClipPath] {
  let masks : Array[ClipPath] = inherited.copy()
  if id <= 0 ||
    id >= f.objects.length() ||
    (f.clip_sources is Some(sources) && sources.is_empty()) {
    return masks
  }
  let chain : Array[Int32] = []
  let mut at = id
  let mut depth = 0
  while at > 0 && depth < 128 {
    chain.push(at)
    at = f.parents[at]
    depth += 1
  }
  let collapsed = f.compute_collapsed()
  for i = chain.length() - 1; i >= 0; i = i - 1 {
    let owner = chain[i]
    for child in f.children[owner] {
      if is_collapsed(collapsed, child) ||
        f.objects[child].kind != 42 ||
        f.num(child, 94, 1) == 0 {
        continue
      }
      let source = int_field(f.objects[child], 92, -1)
      if source > 0 &&
        f.objects.get(source) is Some(src_obj) &&
        is_clip_source_kind(src_obj.kind) {
        let fill_rule = f.num(child, 93, 0).to_int()
        let paths : Array[Contour] = []
        f.collect_clip_source(
          source,
          offset,
          overrides,
          paths,
          collapsed,
          fill_rule == 2,
        )
        masks.push({ paths, evenodd: fill_rule == 1, })
      }
    }
  }
  masks
}
