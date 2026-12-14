///|
/// Why: the solver needs both the target size for line breaking and the
/// current rectangle for painting, hit testing, focus and semantics.
priv struct LayoutRect {
  x : Double
  y : Double
  w : Double
  h : Double
}

///|
fn LayoutRect::eq(self : LayoutRect, other : LayoutRect) -> Bool {
  self.x == other.x &&
  self.y == other.y &&
  self.w == other.w &&
  self.h == other.h
}

///|
/// Why: elastic easing may overshoot. Clamping width or height here
/// would change the path of a subsequent layout transition.
fn LayoutRect::lerp(
  from : LayoutRect,
  to : LayoutRect,
  f : Double,
) -> LayoutRect {
  let fi = 1.0 - f
  {
    x: to.x * f + from.x * fi,
    y: to.y * f + from.y * fi,
    w: to.w * f + from.w * fi,
    h: to.h * f + from.h * fi,
  }
}

///|
priv struct LayoutInterpConfig {
  interpolation : Int32 // 0=hold, 1=linear, 2=cubic, 3=elastic, 4=scripted
  interpolator : @rive.Interpolator?
  time : Double
}

///|
fn default_layout_interp_config() -> LayoutInterpConfig {
  { interpolation: 0, interpolator: None, time: 0.0, }
}

///|
fn LayoutInterpConfig::animates(self : LayoutInterpConfig) -> Bool {
  self.interpolation != 0 && self.time.is_finite() && self.time > 0.0
}

///|
priv struct LayoutTweenData {
  mut elapsed : Double
  mut from : LayoutRect
  mut to : LayoutRect
}

///|
priv struct LayoutAnimEntry {
  mut current : LayoutRect
  mut is_smoothing : Bool
  is_participant : Bool
  /// Why: when a moving box changes target, the previous tween continues
  /// to supply the moving starting point of the new tween.
  previous : LayoutTweenData
  next : LayoutTweenData
  mut cfg : LayoutInterpConfig
}

///|
/// Per-artboard-instance layout interpolation state, owned independently by each
/// `Player` and each `NestedInstance` (including mounted `559` list rows).
priv struct LayoutAnimState {
  /// Host-slot interpolation when this artboard is mounted inside a
  /// `NestedArtboardLayout (452)` or `ArtboardComponentList (559)`.
  mut host_slot : LayoutAnimEntry?
  /// Per-component animation state keyed by artboard-local component ID
  /// (`409` or `1066` host ID).
  entries : Map[Int32, LayoutAnimEntry]
  /// False until the artboard completes its first layout solve (snapping initial
  /// boxes instead of animating in from zero).
  mut initialized : Bool
  /// Inherited interpolation cascaded from a hosting parent layout.
  mut inherited_cfg : LayoutInterpConfig
  /// Target root `(width, height)` solved by a hosting parent layout while this
  /// hosted artboard's displayed size is animating.
  mut target_size : (Double, Double)?
}

///|
fn LayoutAnimState::new() -> LayoutAnimState {
  {
    host_slot: None,
    entries: Map([]),
    initialized: false,
    inherited_cfg: default_layout_interp_config(),
    target_size: None,
  }
}

///|
fn LayoutAnimState::reset(self : LayoutAnimState) -> Unit {
  self.host_slot = None
  self.entries.clear()
  self.initialized = false
  self.inherited_cfg = default_layout_interp_config()
  self.target_size = None
}

///|
fn LayoutAnimState::displayed_box(
  self : LayoutAnimState,
  id : Int32,
) -> (Double, Double, Double, Double)? {
  match self.entries.get(id) {
    Some(entry) => {
      let r = entry.current
      Some((r.x, r.y, r.w, r.h))
    }
    None => None
  }
}

///|
fn LayoutAnimState::displayed_host_slot(
  self : LayoutAnimState,
) -> (Double, Double, Double, Double)? {
  match self.host_slot {
    Some(entry) => {
      let r = entry.current
      Some((r.x, r.y, r.w, r.h))
    }
    None => None
  }
}

///|
fn make_snapped_anim_entry(
  rect : LayoutRect,
  cfg : LayoutInterpConfig,
  is_participant : Bool,
) -> LayoutAnimEntry {
  {
    current: rect,
    is_smoothing: false,
    is_participant,
    previous: { elapsed: 0.0, from: rect, to: rect, },
    next: { elapsed: 0.0, from: rect, to: rect, },
    cfg,
  }
}

///|
/// Return true when a board declares any layout animation style (static,
/// timeline-keyed, or data-bound) so non-animating boards skip layout animation
/// passes completely.
fn board_declares_layout_anim(
  objects : Array[@rive.RivObject],
  clips : Array[@rive.Clip],
  bindings : Array[ComponentBindSpec],
) -> Bool {
  for obj in objects {
    if obj.kind == 420 && int_field(obj, 589, 0) != 0 {
      return true
    }
  }
  for clip in clips {
    for track in clip.tracks {
      if track.property == 589 ||
        track.property == 590 ||
        track.property == 591 ||
        track.property == 592 {
        return true
      }
    }
  }
  for bind in bindings {
    if bind.property == 589 ||
      bind.property == 590 ||
      bind.property == 591 ||
      bind.property == 592 {
      return true
    }
  }
  false
}

///|
/// Validate `LayoutComponentStyle (420)` animation fields (`589/590/591/592`),
/// emitting explicit warnings for out-of-range, non-finite, or scripted settings.
fn validate_layout_anim_warnings(
  objects : Array[@rive.RivObject],
  warnings : Set[String],
) -> Unit {
  for obj in objects {
    if obj.kind != 420 {
      continue
    }
    let anim_style_u = match obj.props.get(589) {
      Some(@rive.Uint(u)) => u
      _ => 0U
    }
    if anim_style_u > 2U {
      warnings.insert("LayoutAnimation")
    }
    let interp_type_u = match obj.props.get(590) {
      Some(@rive.Uint(u)) => u
      _ => 0U
    }
    if interp_type_u == 4U {
      warnings.insert("ScriptedInterpolator")
    } else if interp_type_u > 4U {
      warnings.insert("LayoutAnimation")
    }
    match obj.props.get(592) {
      Some(@rive.Float32(v)) if !v.is_finite() || v < 0.0 =>
        warnings.insert("LayoutAnimation")
      _ => ()
    }
    if anim_style_u != 0U &&
      (interp_type_u == 2U || interp_type_u == 3U || interp_type_u == 4U) {
      match obj.props.get(591) {
        None | Some(@rive.Uint(0xFFFF_FFFFU)) => ()
        Some(@rive.Uint(slot)) =>
          if slot <= 2147483647U {
            let idx = slot.reinterpret_as_int()
            match objects.get(idx) {
              Some(target) if target.kind == 972 =>
                warnings.insert("ScriptedInterpolator")
              Some(target) if target.kind == 28 ||
                target.kind == 138 ||
                target.kind == 163 ||
                target.kind == 174 => ()
              _ => warnings.insert("LayoutAnimation")
            }
          } else {
            warnings.insert("LayoutAnimation")
          }
        _ => warnings.insert("LayoutAnimation")
      }
    }
  }
}

///|
fn resolve_style_interpolator(
  f : Frame,
  board : Board,
  sid : Int32,
) -> @rive.Interpolator? {
  let raw = f.uint(sid, 591, 0xFFFF_FFFFU)
  if raw == 0xFFFF_FFFFU || raw > 2147483647U {
    return None
  }
  board.artboard_interpolators.get(raw.reinterpret_as_int())
}

///|
/// Resolve a `LayoutComponent` (`0` Artboard or `409`) interpolation config
/// from its own `LayoutComponentStyle (420)` and its parent's cascaded config.
fn resolve_layout_interp_config(
  f : Frame,
  board : Board,
  id : Int32,
  parent_cfg : LayoutInterpConfig,
) -> LayoutInterpConfig {
  let sid = f.style_id_of(id)
  if sid < 0 {
    return default_layout_interp_config()
  }
  let anim_style = f.num(sid, 589, 0.0).to_int()
  match anim_style {
    1 => {
      let interpolator = match parent_cfg.interpolator {
        Some(interp) => Some(interp)
        None => resolve_style_interpolator(f, board, sid)
      }
      {
        interpolation: parent_cfg.interpolation,
        interpolator,
        time: parent_cfg.time,
      }
    }
    2 => {
      let raw_type = f.num(sid, 590, 0.0).to_int()
      let interpolation = if raw_type >= 1 && raw_type <= 4 {
        raw_type
      } else {
        0
      }
      let raw_time = f.num(sid, 592, 0.0)
      let time = if raw_time.is_finite() && raw_time > 0.0 {
        raw_time
      } else {
        0.0
      }
      {
        interpolation,
        interpolator: resolve_style_interpolator(f, board, sid),
        time,
      }
    }
    _ => default_layout_interp_config()
  }
}

///|
/// Matches `LayoutComponent::overridesKeyedInterpolation`: when a layout
/// component animates, keyed `width (7)` and `height (8)` apply at full mix
/// (`1.0`) during state transitions so layout interpolation drives the motion.
fn Frame::layout_overrides_keyed_interp(
  f : Frame,
  id : Int32,
  inherited_animates~ : Bool = false,
) -> Bool {
  if id < 0 || id >= f.objects.length() {
    return false
  }
  let k = f.objects[id].kind
  if k != 409 && k != 1 {
    return false
  }
  let mut cur = id
  let mut depth = 0
  while cur >= 0 && cur < f.objects.length() && depth < 96 {
    let ck = f.objects[cur].kind
    if ck == 409 || ck == 1 {
      let sid = f.style_id_of(cur)
      if sid < 0 {
        return false
      }
      let anim_style = f.num(sid, 589, 0.0).to_int()
      if anim_style == 2 {
        let interp_type = f.num(sid, 590, 0.0).to_int()
        let t = f.num(sid, 592, 0.0)
        return interp_type >= 1 && interp_type <= 4 && t.is_finite() && t > 0.0
      } else if anim_style != 1 {
        return false
      }
      if cur == 0 {
        return inherited_animates
      }
    }
    if cur == 0 {
      return inherited_animates
    }
    cur = int_field(f.objects[cur], 5, 0)
    depth += 1
  }
  false
}

///|
fn eval_interp_factor(cfg : LayoutInterpConfig, elapsed : Double) -> Double {
  let raw = if cfg.time > 0.0 {
    let r = elapsed / cfg.time
    if r < 0.0 {
      0.0
    } else if r > 1.0 {
      1.0
    } else {
      r
    }
  } else {
    1.0
  }
  if cfg.interpolation != 1 {
    match cfg.interpolator {
      Some(interp) => @rive.ease_factor(@rive.Linear, Some(interp), raw)
      None => raw
    }
  } else {
    raw
  }
}

///|
/// Why: the reference samples the current time before adding this step.
/// Even an advance of zero can expose progress accrued on the last step.
fn step_anim_entry(entry : LayoutAnimEntry, dt : Double) -> Unit {
  let cfg = entry.cfg
  if !cfg.animates() {
    return
  }
  let cur_data = if entry.is_smoothing { entry.next } else { entry.previous }
  if cur_data.to.eq(entry.current) {
    return
  }
  if entry.is_smoothing {
    let f = eval_interp_factor(cfg, entry.previous.elapsed)
    entry.next.from = LayoutRect::lerp(
      entry.previous.from,
      entry.previous.to,
      f,
    )
    if f == 1.0 {
      entry.previous.from = entry.next.from
      entry.previous.to = entry.next.to
      entry.previous.elapsed = entry.next.elapsed
      entry.is_smoothing = false
    } else {
      entry.previous.elapsed += dt
    }
  }
  let active = if entry.is_smoothing { entry.next } else { entry.previous }
  if active.elapsed >= cfg.time {
    entry.current = active.to
    if entry.is_smoothing {
      entry.is_smoothing = false
      entry.previous.from = entry.next.from
      entry.previous.to = entry.next.to
      entry.previous.elapsed = 0.0
      entry.next.elapsed = 0.0
    } else {
      entry.previous.elapsed = 0.0
    }
    return
  }
  let f = eval_interp_factor(cfg, active.elapsed)
  let next = LayoutRect::lerp(active.from, active.to, f)
  if !entry.current.eq(next) {
    entry.current = next
  }
  active.elapsed += dt
}

///|
fn retarget_anim_entry(
  entry : LayoutAnimEntry,
  new_target : LayoutRect,
  cfg : LayoutInterpConfig,
  animate : Bool,
) -> Unit {
  entry.cfg = cfg
  if animate && cfg.animates() {
    let cur_data = if entry.is_smoothing { entry.next } else { entry.previous }
    if !new_target.eq(cur_data.to) {
      if cur_data.elapsed != 0.0 {
        if entry.is_smoothing {
          entry.previous.from = entry.next.from
          entry.previous.to = entry.next.to
          entry.previous.elapsed = entry.next.elapsed
        }
        entry.is_smoothing = true
      } else {
        entry.is_smoothing = false
      }
      let active = if entry.is_smoothing { entry.next } else { entry.previous }
      active.from = entry.current
      active.to = new_target
      active.elapsed = 0.0
    }
  } else {
    entry.current = new_target
    entry.is_smoothing = false
    entry.previous.from = new_target
    entry.previous.to = new_target
    entry.previous.elapsed = 0.0
    entry.next.elapsed = 0.0
  }
}

///|
/// Advance all active layout tweens in an artboard tree by `dt` seconds.
/// Called at most once per `Player::advance(dt)` before layout retargeting.
fn advance_layout_animations_artboard(
  f : Frame,
  nested : Array[NestedInstance],
  lists : Array[ComponentListState],
  anim : LayoutAnimState,
  dt : Double,
  depth~ : Int32 = 0,
) -> Unit {
  if depth > MAX_NESTED_DEPTH {
    return
  }
  let collapsed = f.compute_collapsed()
  let root_display_none = f.read_layout_style(0).display_none
  if anim.host_slot is Some(slot) && !root_display_none {
    step_anim_entry(slot, dt)
  }
  for id, entry in anim.entries {
    if !entry.is_participant {
      if is_collapsed(collapsed, id) || f.read_layout_style(id).display_none {
        continue
      }
    }
    step_anim_entry(entry, dt)
  }
  for inst in nested {
    if is_collapsed(collapsed, inst.spec.id) {
      continue
    }
    advance_layout_animations_artboard(
      inst.frame,
      inst.nested,
      inst.lists,
      inst.layout_anim,
      dt,
      depth=depth + 1,
    )
  }
  for ls in lists {
    if is_collapsed(collapsed, ls.spec.id) {
      continue
    }
    for row_opt in ls.rows {
      if row_opt is Some(row) {
        advance_layout_animations_artboard(
          row.inst.frame,
          row.inst.nested,
          row.inst.lists,
          row.inst.layout_anim,
          dt,
          depth=depth + 1,
        )
      }
    }
  }
}

///|
fn reset_layout_animations_tree(
  nested : Array[NestedInstance],
  lists : Array[ComponentListState],
  anim : LayoutAnimState,
  depth~ : Int32 = 0,
) -> Unit {
  if depth > MAX_NESTED_DEPTH {
    return
  }
  anim.reset()
  for inst in nested {
    reset_layout_animations_tree(
      inst.nested,
      inst.lists,
      inst.layout_anim,
      depth=depth + 1,
    )
  }
  for ls in lists {
    for row_opt in ls.rows {
      if row_opt is Some(row) {
        reset_layout_animations_tree(
          row.inst.nested,
          row.inst.lists,
          row.inst.layout_anim,
          depth=depth + 1,
        )
      }
    }
  }
}

///|
fn NestedInstance::active_layout_anim(
  self : NestedInstance,
) -> LayoutAnimState? {
  if self.layout_anim.initialized || self.board.has_layout_anim {
    Some(self.layout_anim)
  } else {
    None
  }
}

///|
fn NestedInstance::sync_layout_animation(
  self : NestedInstance,
  size : (Double, Double)?,
  parent_is_ltr : Bool,
  animate : Bool,
  depth : Int32,
  inherited~ : LayoutInterpConfig = default_layout_interp_config(),
  slot? : LayoutRect,
) -> Unit {
  self.layout_anim.inherited_cfg = inherited
  self.layout_anim.target_size = size
  let cfg = resolve_layout_interp_config(self.frame, self.board, 0, inherited)
  if slot is Some(rect) {
    match self.layout_anim.host_slot {
      Some(entry) => retarget_anim_entry(entry, rect, cfg, animate)
      // Why: a newly mounted row has no previous rectangle to animate from.
      None =>
        self.layout_anim.host_slot = Some(
          make_snapped_anim_entry(rect, cfg, false),
        )
    }
  }
  if self.board.has_layout_anim || cfg.animates() {
    sync_layout_animations_artboard(
      self.board,
      self.frame,
      self.nested,
      self.nested_by_id,
      self.scrolls,
      self.scroll_bars,
      self.lists,
      self.lists_by_id,
      self.layout_anim,
      false,
      size,
      parent_is_ltr,
      animate,
      depth=depth + 1,
    )
  }
}

///|
/// Cascade layout interpolation styles and retarget layout boxes along the
/// layout provider hierarchy of one container.
fn sync_container_layout_animations(
  f : Frame,
  board : Board,
  container_id : Int32,
  parent_cfg : LayoutInterpConfig,
  parent_is_ltr : Bool,
  target_sol : LayoutSolution,
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  collapsed : Array[Bool],
  lists : Array[ComponentListState],
  lists_by_id : Map[Int32, Int32],
  anim : LayoutAnimState,
  animate : Bool,
  visited_nested : Set[Int32],
  visited_rows : Set[(Int32, Int32)],
  depth : Int32,
) -> Unit {
  if depth > MAX_NESTED_DEPTH {
    return
  }
  let child_items : Array[LayoutChildItem] = []
  collect_layout_child_items(
    f, container_id, collapsed, lists, lists_by_id, false, child_items,
  )
  for item in child_items {
    if item.list_row_inst is Some(row_inst) {
      let row_key = (item.list_host_id, item.list_row_idx)
      visited_rows.insert(row_key)
      if target_sol.list_row_hidden.contains(row_key) {
        continue
      }
      guard target_sol.list_row_boxes.get(row_key) is Some((tx, ty, tw, th)) else {
        continue
      }
      let row_ltr = target_sol.list_row_ltr
        .get(row_key)
        .unwrap_or(parent_is_ltr)
      row_inst.sync_layout_animation(
        Some((tw, th)),
        row_ltr,
        animate && anim.initialized,
        depth,
        inherited=parent_cfg,
        slot={ x: tx, y: ty, w: tw, h: th, },
      )
      continue
    }
    let cid = item.id
    if target_sol.hidden.contains(cid) {
      continue
    }
    guard target_sol.boxes.get(cid) is Some((tx, ty, tw, th)) else { continue }
    let target_rect : LayoutRect = { x: tx, y: ty, w: tw, h: th, }
    let ck = f.objects[cid].kind
    if ck == 409 {
      let child_cfg = resolve_layout_interp_config(f, board, cid, parent_cfg)
      match anim.entries.get(cid) {
        Some(entry) =>
          retarget_anim_entry(
            entry,
            target_rect,
            child_cfg,
            animate && anim.initialized,
          )
        None =>
          anim.entries[cid] = make_snapped_anim_entry(
            target_rect, child_cfg, false,
          )
      }
      let cstyle = f.read_layout_style(cid)
      let child_ltr = match cstyle.direction {
        2 => false
        1 => true
        _ => parent_is_ltr
      }
      sync_container_layout_animations(
        f, board, cid, child_cfg, child_ltr, target_sol, nested, nested_by_id, collapsed,
        lists, lists_by_id, anim, animate, visited_nested, visited_rows, depth,
      )
    } else if ck == 452 {
      visited_nested.insert(cid)
      if nested_by_id.get(cid) is Some(nidx) {
        let inst = nested[nidx]
        inst.sync_layout_animation(
          Some((tw, th)),
          parent_is_ltr,
          animate && anim.initialized,
          depth,
          inherited=parent_cfg,
          slot=target_rect,
        )
      }
    } else if f.participant_of(cid) >= 0 {
      // Participants inherit parent layout animation; drop lazy state when
      // parent stops animating so they snap immediately.
      if parent_cfg.animates() {
        match anim.entries.get(cid) {
          Some(entry) =>
            retarget_anim_entry(
              entry,
              target_rect,
              parent_cfg,
              animate && anim.initialized,
            )
          None =>
            anim.entries[cid] = make_snapped_anim_entry(
              target_rect, parent_cfg, true,
            )
        }
      } else {
        anim.entries.remove(cid)
      }
    }
  }
}

///|
/// Solve target layout for one artboard and retarget (or snap) all layout
/// interpolation entries across the artboard and its hosted children.
fn sync_layout_animations_artboard(
  board : Board,
  f : Frame,
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  scrolls : Array[ScrollState],
  scroll_bars : Array[ScrollBarState],
  lists : Array[ComponentListState],
  lists_by_id : Map[Int32, Int32],
  anim : LayoutAnimState,
  is_root : Bool,
  size_override : (Double, Double)?,
  parent_is_ltr : Bool,
  animate : Bool,
  depth~ : Int32 = 0,
) -> Unit {
  if depth > MAX_NESTED_DEPTH {
    return
  }
  let collapsed = f.compute_collapsed()
  let root_cfg = resolve_layout_interp_config(f, board, 0, anim.inherited_cfg)
  let visited_nested : Set[Int32] = Set([])
  let visited_rows : Set[(Int32, Int32)] = Set([])
  let (w, h) = resolve_artboard_own_size(
    f,
    is_root,
    size_override,
    nested,
    nested_by_id,
    collapsed,
    board.media,
    lists,
    lists_by_id,
    parent_is_ltr,
  )
  let target_sol = if has_layout_nodes(f.objects) {
    f.solve_layout(
      w,
      h,
      nested,
      nested_by_id,
      collapsed~,
      media=board.media,
      scroll=scrolls,
      scroll_bars~,
      lists~,
      lists_by_id~,
      parent_is_ltr~,
      apply_scroll=false,
    )
  } else {
    empty_layout_solution()
  }
  if !target_sol.boxes.is_empty() {
    let root_style = f.read_layout_style(0)
    let root_ltr = match root_style.direction {
      2 => false
      1 => true
      _ => parent_is_ltr
    }
    sync_container_layout_animations(
      f, board, 0, root_cfg, root_ltr, target_sol, nested, nested_by_id, collapsed,
      lists, lists_by_id, anim, animate, visited_nested, visited_rows, depth,
    )
  }
  // Recurse into non-layout nested artboards (92 / 451) and non-layout list
  // rows that host their own internal layout animations.
  for inst in nested {
    let hid = inst.spec.id
    if visited_nested.contains(hid) ||
      is_collapsed(collapsed, hid) ||
      !inst.board.has_layout_anim {
      continue
    }
    let child_size : (Double, Double)? = if f.objects[hid].kind == 451 &&
      f.num(hid, 538, 0.0).to_int() == 7 {
      let pid = int_field(f.objects[hid], 5, 0)
      match target_sol.boxes.get(pid) {
        Some((_, _, bw, bh)) => Some((bw, bh))
        None => None
      }
    } else {
      None
    }
    inst.sync_layout_animation(child_size, true, animate, depth)
  }
  for ls in lists {
    if is_collapsed(collapsed, ls.spec.id) {
      continue
    }
    for row_idx, row_opt in ls.rows {
      if row_opt is Some(row) &&
        !visited_rows.contains((ls.spec.id, row_idx)) &&
        row.inst.board.has_layout_anim {
        row.inst.sync_layout_animation(None, true, animate, depth)
      }
    }
  }
  anim.initialized = true
}
