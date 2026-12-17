///|
priv struct DrawOrderPlan {
  drawables : Array[Int32]
  id_to_slot : Map[Int32, Int32]
  flattened_rules : Map[Int32, Int32]
  targets : Array[Int32]
  target_set : Set[Int32]
  target_drawable : Map[Int32, Int32]
}

///|
fn empty_draw_order() -> DrawOrderPlan {
  {
    drawables: [],
    id_to_slot: Map([]),
    flattened_rules: Map([]),
    targets: [],
    target_set: Set([]),
    target_drawable: Map([]),
  }
}

///|
fn is_drawable_kind(kind : Int32) -> Bool {
  kind == 3 ||
  kind == 92 ||
  kind == 100 ||
  kind == 134 ||
  kind == 409 ||
  kind == 451 ||
  kind == 452 ||
  kind == 513 ||
  kind == 559 ||
  kind == 569
}

///|
fn is_clip_source_kind(kind : Int32) -> Bool {
  match kind {
    1 | 2 | 3 | 40 | 41 | 92 | 100 | 134 | 147 | 409 | 451 | 452 | 508 => true
    _ => false
  }
}

///|
/// Build draw-rule ownership and topological DrawTarget order matching
/// Artboard::initialize. Targets pointing at missing or non-drawable IDs are
/// dropped safely; cyclic target graphs terminate without hanging.
fn build_draw_order(
  objects : Array[@rive.RivObject],
  children : Array[Array[Int32]],
  warnings : Set[String],
) -> DrawOrderPlan {
  let drawables : Array[Int32] = []
  let id_to_slot : Map[Int32, Int32] = Map([])
  let component_rules : Map[Int32, Int32] = Map([])
  let owned_pairs : Array[(Int32, Int32)] = []

  for id in 1..<objects.length() {
    let kind = objects[id].kind
    if is_drawable_kind(kind) {
      id_to_slot[id] = drawables.length()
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

  if has_layout_nodes(objects) {
    // Layout containers paint behind their contents. Use postorder for the
    // front-to-back list so a draw rule can still move a whole container.
    drawables.clear()
    fn collect(owner : Int32) -> Unit {
      for child in children[owner] {
        collect(child)
        if is_drawable_kind(objects[child].kind) {
          id_to_slot[child] = drawables.length()
          drawables.push(child)
        }
      }
    }
    collect(0)
  }
  let flattened_rules : Map[Int32, Int32] = Map([])
  if !component_rules.is_empty() {
    for d in drawables {
      let mut at = d
      let mut depth = 0
      while at >= 0 && depth < 128 {
        if component_rules.get(at) is Some(rule_id) {
          flattened_rules[d] = rule_id
          break
        }
        if at == 0 {
          break
        }
        at = int_field(objects[at], 5, 0)
        depth += 1
      }
    }
  }

  let targets : Array[Int32] = []
  let target_set : Set[Int32] = Set([])
  let target_drawable : Map[Int32, Int32] = Map([])
  if owned_pairs.is_empty() {
    return {
      drawables,
      id_to_slot,
      flattened_rules,
      targets,
      target_set,
      target_drawable,
    }
  }

  // Keep only the last DrawRules per owner, ordered by owner index.
  owned_pairs.sort_by((a, b) => a.0.compare(b.0))
  let rules_list : Array[Int32] = []
  for i in 0..<owned_pairs.length() {
    if i + 1 < owned_pairs.length() && owned_pairs[i + 1].0 == owned_pairs[i].0 {
      continue
    }
    rules_list.push(owned_pairs[i].1)
  }

  // Collect valid DrawTargets belonging to active rules.
  let root_deps : Array[Int32] = []
  let valid_targets_of_rule : Map[Int32, Array[Int32]] = Map([])
  for rule_id in rules_list {
    let list : Array[Int32] = []
    for child in children[rule_id] {
      if objects[child].kind != 48 {
        continue
      }
      let drawable_id = int_field(objects[child], 119, -1)
      if drawable_id > 0 &&
        objects.get(drawable_id) is Some(d_obj) &&
        is_drawable_kind(d_obj.kind) {
        list.push(child)
        root_deps.push(child)
        target_set.insert(child)
        target_drawable[child] = drawable_id
      }
    }
    valid_targets_of_rule[rule_id] = list
  }

  // Build DrawTarget dependency graph matching Artboard::initialize.
  let dependents : Map[Int32, Array[Int32]] = Map([])
  for t in root_deps {
    dependents[t] = []
  }
  for t in root_deps {
    guard target_drawable.get(t) is Some(d_id) else { continue }
    if flattened_rules.get(d_id) is Some(dep_rule) {
      if valid_targets_of_rule.get(dep_rule) is Some(dep_targets) {
        for dep_t in dep_targets {
          if dependents.get(dep_t) is Some(arr) {
            arr.push(t)
          }
        }
      }
    }
  }

  // Topological sort (Tarjan DFS) with cycle immunity matching DependencySorter.
  let perm : Set[Int32] = Set([])
  let temp : Set[Int32] = Set([])
  let rev_order : Array[Int32] = []
  fn visit(node : Int32) -> Bool {
    if perm.contains(node) {
      return true
    }
    if temp.contains(node) {
      return false
    }
    temp.insert(node)
    if dependents.get(node) is Some(deps) {
      for dep in deps {
        if !visit(dep) {
          temp.remove(node)
          return false
        }
      }
    }
    temp.remove(node)
    perm.insert(node)
    rev_order.push(node)
    true
  }
  for t in root_deps {
    ignore(visit(t))
  }
  // Any remaining targets skipped when a cycle short-circuited DFS are appended
  // deterministically so their rules still participate if acyclic at runtime.
  for i = rev_order.length() - 1; i >= 0; i = i - 1 {
    targets.push(rev_order[i])
  }
  let in_targets : Set[Int32] = Set::from_array(targets)
  for t in root_deps {
    if !in_targets.contains(t) {
      targets.push(t)
      in_targets.insert(t)
    }
  }

  {
    drawables,
    id_to_slot,
    flattened_rules,
    targets,
    target_set,
    target_drawable,
  }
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
    return Array::makei(n, fn(i) { plan.drawables[n - 1 - i] })
  }

  let prev : Array[Int32] = Array::make(n, -1)
  let next : Array[Int32] = Array::make(n, -1)
  let t_first : Map[Int32, Int32] = Map([])
  let t_last : Map[Int32, Int32] = Map([])
  for t in plan.targets {
    t_first[t] = -1
    t_last[t] = -1
  }

  let mut main_first : Int32 = -1
  let mut main_last : Int32 = -1
  for slot in 0..<n {
    let d = plan.drawables[slot]
    let active_target = match plan.flattened_rules.get(d) {
      Some(rule_id) => f.int_prop(rule_id, 121, -1)
      None => -1
    }
    if active_target >= 0 && plan.target_set.contains(active_target) {
      let first = t_first.get(active_target).unwrap_or(-1)
      if first < 0 {
        t_first[active_target] = slot
        t_last[active_target] = slot
      } else {
        let last = t_last.get(active_target).unwrap_or(first)
        next[last] = slot
        prev[slot] = last
        t_last[active_target] = slot
      }
    } else {
      prev[slot] = main_last
      if main_last < 0 {
        main_first = slot
        main_last = slot
      } else {
        next[main_last] = slot
        main_last = slot
      }
    }
  }

  for t in plan.targets {
    let first = t_first.get(t).unwrap_or(-1)
    if first < 0 {
      continue
    }
    let last = t_last.get(t).unwrap_or(first)
    guard plan.target_drawable.get(t) is Some(d_id) else { continue }
    guard plan.id_to_slot.get(d_id) is Some(target_slot) else { continue }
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
      if target_slot == main_first {
        main_first = first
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
    let mut has_fill = false
    for child in f.children[source_id] {
      if is_collapsed(collapsed, child) || f.objects[child].kind != 20 {
        continue
      }
      has_fill = true
      let fill_cw = f.num(child, 40, 0) == 2
      let mut trimmed : Array[Contour]? = None
      for sub in f.children[child] {
        if f.objects[sub].kind != 47 {
          continue
        }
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
    if !has_fill || needs_raw || !added_effected {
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
      for c in world_contours {
        out.push(c)
      }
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
  if id <= 0 || id >= f.objects.length() {
    return masks
  }
  let chain : Array[Int32] = []
  let mut at = id
  let mut depth = 0
  while at > 0 && depth < 128 {
    chain.push(at)
    at = int_field(f.objects[at], 5, 0)
    depth += 1
  }
  let collapsed = f.compute_collapsed()
  for i = chain.length() - 1; i >= 0; i = i - 1 {
    let owner = chain[i]
    for child in f.children[owner] {
      if is_collapsed(collapsed, child) || f.objects[child].kind != 42 {
        continue
      }
      if f.num(child, 94, 1) == 0 {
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
