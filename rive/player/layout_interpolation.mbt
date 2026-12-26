///|
/// Why: the solver needs both the target size for line breaking and the
/// current rectangle for painting, hit testing, focus and semantics.
#derive(Eq)
priv struct LayoutRect {
  x : Double
  y : Double
  w : Double
  h : Double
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
#derive(Default)
priv struct LayoutInterpConfig {
  interpolation : Int32 // 0=hold, 1=linear, 2=cubic, 3=elastic, 4=scripted
  interpolator : @rive.Interpolator?
  time : Double
}

///|
fn LayoutInterpConfig::animates(self : LayoutInterpConfig) -> Bool {
  self.interpolation != 0 && self.time.is_finite() && self.time > 0.0
}

///|
priv struct LayoutAnimEntry {
  mut current : LayoutRect
  is_participant : Bool
  mut elapsed : Double
  mut from : LayoutRect
  mut to : LayoutRect
  /// When a moving box changes target, its old tween keeps moving the
  /// starting point of the new one until either tween reaches the end.
  mut previous : InterruptedTween[LayoutRect]?
  mut cfg : LayoutInterpConfig
}

///|
/// Per-artboard-instance layout interpolation state, owned independently by each
/// `Player` and each `NestedInstance` (including mounted `559` list rows).
#derive(Default)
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
fn LayoutAnimState::reset(self : LayoutAnimState) -> Unit {
  self.host_slot = None
  self.entries.clear()
  self.initialized = false
  self.inherited_cfg = Default::default()
  self.target_size = None
}

///|
fn LayoutAnimEntry::rect(
  self : LayoutAnimEntry,
) -> (Double, Double, Double, Double) {
  let r = self.current
  (r.x, r.y, r.w, r.h)
}

///|
fn LayoutAnimState::displayed_box(
  self : LayoutAnimState,
  id : Int32,
) -> (Double, Double, Double, Double)? {
  self.entries.get(id).map(LayoutAnimEntry::rect)
}

///|
fn LayoutAnimState::displayed_host_slot(
  self : LayoutAnimState,
) -> (Double, Double, Double, Double)? {
  self.host_slot.map(LayoutAnimEntry::rect)
}

///|
fn make_snapped_anim_entry(
  rect : LayoutRect,
  cfg : LayoutInterpConfig,
  is_participant : Bool,
) -> LayoutAnimEntry {
  {
    current: rect,
    is_participant,
    elapsed: 0.0,
    from: rect,
    to: rect,
    previous: None,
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
  fn animates(key : Int32) -> Bool {
    key >= 589 && key <= 592
  }
  objects.any(obj => obj.kind == 420 && int_field(obj, 589, 0) != 0) ||
  clips.any(clip => clip.tracks.any(track => animates(track.property))) ||
  bindings.any(bind => animates(bind.property))
}

///|
/// Validate `LayoutComponentStyle (420)` animation fields (`589/590/591/592`),
/// emitting explicit warnings for out-of-range, non-finite, or scripted settings.
fn validate_layout_anim_warnings(
  objects : Array[@rive.RivObject],
  warnings : Set[String],
) -> Unit {
  for obj in objects {
    guard obj.kind == 420 else { continue }
    let anim_style_u = uint_field(obj, 589, 0U)
    if anim_style_u > 2U {
      warnings.insert("LayoutAnimation")
    }
    let interp_type_u = uint_field(obj, 590, 0U)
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
    guard anim_style_u != 0U && interp_type_u is (2U | 3U | 4U) else {
      continue
    }
    match obj.props.get(591) {
      None | Some(@rive.Uint(0xFFFF_FFFFU)) => ()
      Some(@rive.Uint(slot)) =>
        match objects.get(slot.reinterpret_as_int()) {
          Some({ kind: 972, .. }) => warnings.insert("ScriptedInterpolator")
          Some(target) if target.kind is (28 | 138 | 163 | 174) => ()
          _ => warnings.insert("LayoutAnimation")
        }
      _ => warnings.insert("LayoutAnimation")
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
  guard raw <= 2147483647U else { return None }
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
  guard sid >= 0 else { return Default::default() }
  match f.num(sid, 589, 0.0).to_int() {
    1 if parent_cfg.interpolator is Some(_) => parent_cfg
    1 =>
      { ..parent_cfg, interpolator: resolve_style_interpolator(f, board, sid), }
    2 => {
      let raw = f.num(sid, 590, 0.0).to_int()
      let interpolation = if raw is (1 | 2 | 3 | 4) { raw } else { 0 }
      {
        interpolation,
        interpolator: resolve_style_interpolator(f, board, sid),
        time: f.num(sid, 592, 0.0).max(0.0),
      }
    }
    _ => Default::default()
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
  guard f.objects.get(id) is Some(obj) && obj.kind is (1 | 409) else {
    return false
  }
  let mut cur = id
  let mut depth = 0
  while cur >= 0 && cur < f.objects.length() && depth < 96 {
    let ck = f.objects[cur].kind
    if ck is (1 | 409) {
      let sid = f.style_id_of(cur)
      guard sid >= 0 else { return false }
      let anim_style = f.num(sid, 589, 0.0).to_int()
      if anim_style == 2 {
        let interp_type = f.num(sid, 590, 0.0).to_int()
        let t = f.num(sid, 592, 0.0)
        return interp_type >= 1 && interp_type <= 4 && t.is_finite() && t > 0.0
      } else if anim_style != 1 {
        return false
      }
    }
    if cur == 0 {
      return inherited_animates
    }
    cur = f.parents[cur]
    depth += 1
  }
  false
}

///|
fn eval_interp_factor(cfg : LayoutInterpConfig, elapsed : Double) -> Double {
  let raw = if cfg.time > 0.0 {
    (elapsed / cfg.time).clamp(min=0, max=1)
  } else {
    1.0
  }
  if cfg.interpolation == 1 {
    raw
  } else {
    @rive.ease_factor(@rive.Linear, cfg.interpolator, raw)
  }
}

///|
/// Why: the reference samples the current time before adding this step.
/// Even an advance of zero can expose progress accrued on the last step.
fn step_anim_entry(entry : LayoutAnimEntry, dt : Double) -> Unit {
  let cfg = entry.cfg
  guard cfg.animates() && entry.to != entry.current else { return }
  if entry.previous is Some(previous) {
    let factor = eval_interp_factor(cfg, previous.elapsed)
    entry.from = LayoutRect::lerp(previous.from, previous.to, factor)
    if factor == 1.0 {
      entry.previous = None
    } else {
      previous.elapsed += dt
    }
  }
  if entry.elapsed >= cfg.time {
    entry.current = entry.to
    entry.previous = None
    entry.elapsed = 0.0
    return
  }
  let factor = eval_interp_factor(cfg, entry.elapsed)
  let next = LayoutRect::lerp(entry.from, entry.to, factor)
  if entry.current != next {
    entry.current = next
  }
  entry.elapsed += dt
}

///|
fn LayoutAnimState::retarget(
  self : LayoutAnimState,
  id : Int32,
  target : LayoutRect,
  cfg : LayoutInterpConfig,
  animate : Bool,
  is_participant~ : Bool,
) -> Unit {
  match self.entries.get(id) {
    Some(entry) => retarget_anim_entry(entry, target, cfg, animate)
    None =>
      self.entries[id] = make_snapped_anim_entry(target, cfg, is_participant)
  }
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
    guard new_target != entry.to else { return }
    entry.previous = if entry.elapsed != 0.0 {
      Some({ from: entry.from, to: entry.to, elapsed: entry.elapsed, })
    } else {
      None
    }
  } else {
    entry.current = new_target
    entry.previous = None
  }
  entry.from = entry.current
  entry.to = new_target
  entry.elapsed = 0.0
}

///|
/// Advance all active layout tweens in an artboard tree by `dt` seconds.
/// Called at most once per `Player::advance(dt)` before layout retargeting.
fn Scene::advance_layout_animations(
  self : Scene,
  dt : Double,
  depth~ : Int32 = 0,
) -> Unit {
  if depth > MAX_NESTED_DEPTH {
    return
  }
  let { frame: f, layout_anim: anim, .. } = self
  let collapsed = f.compute_collapsed()
  let root_display_none = f.layout_field(0, 596) == 1
  if anim.host_slot is Some(slot) && !root_display_none {
    step_anim_entry(slot, dt)
  }
  for id, entry in anim.entries {
    if !entry.is_participant &&
      (is_collapsed(collapsed, id) || f.layout_field(id, 596) == 1) {
      continue
    }
    step_anim_entry(entry, dt)
  }
  self.each_child((inst, _) => {
    if !is_collapsed(collapsed, inst.spec.id) {
      inst.scene.advance_layout_animations(dt, depth=depth + 1)
    }
  })
}

///|
fn Scene::reset_layout_animations(self : Scene, depth~ : Int32 = 0) -> Unit {
  if depth > MAX_NESTED_DEPTH {
    return
  }
  self.layout_anim.reset()
  self.each_child((inst, _) => {
    inst.scene.reset_layout_animations(depth=depth + 1)
  })
}

///|
fn NestedInstance::sync_layout_animation(
  self : NestedInstance,
  size : (Double, Double)?,
  parent_is_ltr : Bool,
  animate : Bool,
  depth : Int32,
  inherited~ : LayoutInterpConfig = Default::default(),
  slot? : LayoutRect,
) -> Unit {
  self.scene.layout_anim.inherited_cfg = inherited
  self.scene.layout_anim.target_size = size
  let cfg = resolve_layout_interp_config(
    self.scene.frame,
    self.board,
    0,
    inherited,
  )
  if slot is Some(rect) {
    match self.scene.layout_anim.host_slot {
      Some(entry) => retarget_anim_entry(entry, rect, cfg, animate)
      // Why: a newly mounted row has no previous rectangle to animate from.
      None =>
        self.scene.layout_anim.host_slot = Some(
          make_snapped_anim_entry(rect, cfg, false),
        )
    }
  }
  if self.board.has_layout_anim || cfg.animates() {
    self.scene.sync_layout_animations(
      self.board,
      size,
      parent_is_ltr,
      animate,
      depth=depth + 1,
    )
  }
}

///|
/// Solve target layout for one artboard and retarget (or snap) all layout
/// interpolation entries across the artboard and its hosted children.
fn Scene::sync_layout_animations(
  self : Scene,
  board : Board,
  size_override : (Double, Double)?,
  parent_is_ltr : Bool,
  animate : Bool,
  depth~ : Int32 = 0,
) -> Unit {
  let { frame: f, layout_anim: anim, nested, lists, .. } = self
  if depth > MAX_NESTED_DEPTH {
    return
  }
  let collapsed = f.compute_collapsed()
  let root_cfg = resolve_layout_interp_config(f, board, 0, anim.inherited_cfg)
  let visited_nested : Set[Int32] = Set([])
  let visited_rows : Set[(Int32, Int32)] = Set([])
  let size = self.own_size(size_override, collapsed, parent_is_ltr)
  let target_sol = self.layout(
    size,
    collapsed,
    parent_is_ltr,
    apply_scroll=false,
  )
  fn visit(
    container_id : Int32,
    parent_cfg : LayoutInterpConfig,
    parent_is_ltr : Bool,
  ) -> Unit {
    for item in self.layout_items(container_id, collapsed) {
      if item.row is Some((index, row)) {
        let row_key = (item.id, index)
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
        row.inst.sync_layout_animation(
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
      guard target_sol.boxes.get(cid) is Some((tx, ty, tw, th)) else {
        continue
      }
      let target_rect : LayoutRect = { x: tx, y: ty, w: tw, h: th, }
      let ck = f.objects[cid].kind
      if ck == 409 {
        let child_cfg = resolve_layout_interp_config(f, board, cid, parent_cfg)
        anim.retarget(
          cid,
          target_rect,
          child_cfg,
          animate && anim.initialized,
          is_participant=false,
        )
        let child_ltr = resolve_ltr(f.layout_field(cid, 599), parent_is_ltr)
        visit(cid, child_cfg, child_ltr)
      } else if ck == 452 {
        visited_nested.insert(cid)
        if self.nested_by_id.get(cid) is Some(nidx) {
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
          anim.retarget(
            cid,
            target_rect,
            parent_cfg,
            animate && anim.initialized,
            is_participant=true,
          )
        } else {
          anim.entries.remove(cid)
        }
      }
    }
  }
  if !target_sol.boxes.is_empty() {
    let root_ltr = resolve_ltr(f.layout_field(0, 599), parent_is_ltr)
    visit(0, root_cfg, root_ltr)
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
    let child_size = if f.objects[hid].kind == 451 {
      f.nested_size(hid, target_sol)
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
