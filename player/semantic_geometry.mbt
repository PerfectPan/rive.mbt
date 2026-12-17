///|
/// Root-space bounding box for one semantic component or artboard boundary.
/// `valid` is false when width or height is non-positive (sorts after sized siblings).
priv struct SemanticBounds {
  valid : Bool
  min_x : Double
  min_y : Double
  max_x : Double
  max_y : Double
}

///|
fn empty_semantic_bounds() -> SemanticBounds {
  { valid: false, min_x: 0.0, min_y: 0.0, max_x: 0.0, max_y: 0.0, }
}

///|
priv struct PointBounds {
  mut has : Bool
  mut min_x : Double
  mut min_y : Double
  mut max_x : Double
  mut max_y : Double
}

///|
fn PointBounds::new() -> PointBounds {
  { has: false, min_x: 0.0, min_y: 0.0, max_x: 0.0, max_y: 0.0, }
}

///|
fn PointBounds::add(b : PointBounds, x : Double, y : Double) -> Unit {
  if !x.is_finite() || !y.is_finite() {
    return
  }
  if b.has {
    if x < b.min_x {
      b.min_x = x
    }
    if y < b.min_y {
      b.min_y = y
    }
    if x > b.max_x {
      b.max_x = x
    }
    if y > b.max_y {
      b.max_y = y
    }
  } else {
    b.has = true
    b.min_x = x
    b.min_y = y
    b.max_x = x
    b.max_y = y
  }
}

///|
fn PointBounds::add_mapped(
  b : PointBounds,
  m : Matrix,
  x : Double,
  y : Double,
) -> Unit {
  let p = m.apply(pt(x, y))
  b.add(p.x, p.y)
}

///|
fn PointBounds::expand(b : PointBounds, o : SemanticBounds) -> Unit {
  if o.valid {
    b.add(o.min_x, o.min_y)
    b.add(o.max_x, o.max_y)
  }
}

///|
fn PointBounds::done(b : PointBounds) -> SemanticBounds {
  if !b.has {
    return empty_semantic_bounds()
  }
  {
    valid: b.max_x > b.min_x && b.max_y > b.min_y,
    min_x: b.min_x,
    min_y: b.min_y,
    max_x: b.max_x,
    max_y: b.max_y,
  }
}

///|
fn mapped_rect(
  m : Matrix,
  x0 : Double,
  y0 : Double,
  x1 : Double,
  y1 : Double,
) -> SemanticBounds {
  let b = PointBounds::new()
  b.add_mapped(m, x0, y0)
  b.add_mapped(m, x1, y0)
  b.add_mapped(m, x1, y1)
  b.add_mapped(m, x0, y1)
  b.done()
}

///|
/// Per-artboard solved layout, collapse flags, and memoized root-space bounds
/// shared across all SemanticData nodes in one snapshot pass.
priv struct SemanticGeometry {
  frame : Frame
  media : Media
  bg_transform : Matrix
  content_transform : Matrix
  board_w : Double
  board_h : Double
  overrides : Map[Int32, Matrix]
  collapsed : Array[Bool]
  layout : LayoutSolution
  nested : Array[NestedInstance]
  nested_by_id : Map[Int32, Int32]
  lists : Array[ComponentListState]
  lists_by_id : Map[Int32, Int32]
  measured : Array[Bool]
  own_cache : Array[SemanticBounds]
  merged : Array[Bool]
  below_cache : Array[SemanticBounds]
}

///|
fn SemanticGeometry::new(
  board : Board,
  frame : Frame,
  scrolls : Array[ScrollState],
  scroll_bars : Array[ScrollBarState],
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  parent_transform : Matrix,
  is_root : Bool,
  origin_override : (Double, Double)?,
  size_override : (Double, Double)?,
  lists~ : Array[ComponentListState] = [],
  lists_by_id~ : Map[Int32, Int32] = Map([]),
  parent_is_ltr~ : Bool = true,
  layout_anim~ : LayoutAnimState? = None,
) -> SemanticGeometry {
  let collapsed = frame.compute_collapsed()
  let (w, h) = resolve_artboard_own_size(
    frame,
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
  let (ox, oy) = match origin_override {
    Some(pair) => pair
    None => (frame.num(0, 11, 0.0), frame.num(0, 12, 0.0))
  }
  let bg_transform = if is_root {
    parent_transform
  } else {
    parent_transform.concat({ ..identity(), x: -ox * w, y: -oy * h, })
  }
  let content_transform = if is_root {
    parent_transform.concat({ ..identity(), x: ox * w, y: oy * h, })
  } else {
    parent_transform
  }
  let layout = frame.solve_layout(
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
    anim=layout_anim,
  )
  let overrides = frame.solve_constraints(worlds=layout.transforms, collapsed~)
  frame.solve_list_constraints(layout, overrides, collapsed, lists)
  let n = frame.objects.length()
  {
    frame,
    media: board.media,
    bg_transform,
    content_transform,
    board_w: w,
    board_h: h,
    overrides,
    collapsed,
    layout,
    nested,
    nested_by_id,
    lists,
    lists_by_id,
    measured: Array::make(n, false),
    own_cache: Array::makei(n, fn(_) { empty_semantic_bounds() }),
    merged: Array::make(n, false),
    below_cache: Array::makei(n, fn(_) { empty_semantic_bounds() }),
  }
}

///|
fn is_layout_display_none_in_chain(f : Frame, id : Int32) -> Bool {
  let mut at = id
  let mut depth = 0
  while at > 0 && depth < 128 {
    if (f.objects[at].kind == 409 && f.read_layout_style(at).display_none) ||
      f.participant_display_none(at) {
      return true
    }
    at = int_field(f.objects[at], 5, 0)
    depth += 1
  }
  false
}

///|
fn SemanticGeometry::is_hidden(self : SemanticGeometry, id : Int32) -> Bool {
  is_collapsed(self.collapsed, id) ||
  self.layout.hidden.contains(id) ||
  is_layout_display_none_in_chain(self.frame, id) ||
  self.frame.is_hidden_in_chain(id)
}

///|
fn SemanticGeometry::world(self : SemanticGeometry, id : Int32) -> Matrix {
  let (local_world, _) = self.frame.world_with(id, identity(), self.overrides)
  self.content_transform.concat(local_world)
}

///|
fn SemanticGeometry::boundary_bounds(self : SemanticGeometry) -> SemanticBounds {
  mapped_rect(self.bg_transform, 0.0, 0.0, self.board_w, self.board_h)
}

///|
fn SemanticGeometry::text_size(
  self : SemanticGeometry,
  id : Int32,
) -> (Double, Double) {
  let f = self.frame
  let (est_w, est_h) = estimate_text_intrinsic(f, id, media=self.media)
  match self.layout.text_slots.get(id) {
    Some((slot_w, slot_h, w_scale, h_scale)) =>
      (
        if (w_scale == 0 || w_scale == 1) && slot_w > 0.0 {
          slot_w
        } else {
          est_w
        },
        if (h_scale == 0 || h_scale == 1) && slot_h > 0.0 {
          slot_h
        } else {
          est_h
        },
      )
    None => {
      let sizing = f.num(id, 284, 0.0).to_int()
      let aw = f.num(id, 285, 0.0)
      let ah = f.num(id, 286, 0.0)
      (
        if sizing >= 1 && aw > 0.0 {
          aw
        } else {
          est_w
        },
        if sizing >= 2 && ah > 0.0 {
          ah
        } else {
          est_h
        },
      )
    }
  }
}

///|
/// Own root-space box matching `Node::localBounds` for drawable/layout kinds.
fn SemanticGeometry::measure(
  self : SemanticGeometry,
  id : Int32,
) -> SemanticBounds {
  let f = self.frame
  match f.objects[id].kind {
    1 => self.boundary_bounds()
    409 => {
      let (bw, bh) = match self.layout.boxes.get(id) {
        Some((_, _, w, h)) => (w, h)
        None => (f.num(id, 7, 0.0), f.num(id, 8, 0.0))
      }
      mapped_rect(self.world(id), 0.0, 0.0, bw, bh)
    }
    3 => {
      let (local_world, _) = f.world_with(id, identity(), self.overrides)
      let draw_m = self.content_transform.concat(local_world)
      let acc = PointBounds::new()
      for
        c in f.outline(
          id,
          identity(),
          local_world.invert_or_identity(),
          self.overrides,
          self.collapsed,
          path_sizes=self.layout.path_sizes,
        ) {
        for seg in c.segments {
          if seg.length() == 2 {
            acc.add_mapped(draw_m, seg[0], seg[1])
          } else if seg.length() == 6 {
            acc.add_mapped(draw_m, seg[0], seg[1])
            acc.add_mapped(draw_m, seg[2], seg[3])
            acc.add_mapped(draw_m, seg[4], seg[5])
          }
        }
      }
      acc.done()
    }
    134 => {
      let (tw, th) = self.text_size(id)
      let left = -tw * f.num(id, 366, 0.0)
      let top = -th * f.num(id, 367, 0.0)
      mapped_rect(self.world(id), left, top, left + tw, top + th)
    }
    100 =>
      match self.media.assets.get(f.int_prop(id, 206, -1)) {
        Some(asset) if asset.info.image =>
          match self.media.meshes.get(id) {
            Some(plan) =>
              match
                f.image_mesh(
                  id,
                  plan,
                  self.media,
                  self.content_transform,
                  self.overrides,
                  slot?=layout_slot_size(self.layout, id),
                ) {
                Some((mesh, draw_m)) => {
                  let acc = PointBounds::new()
                  for pos in mesh.positions {
                    acc.add_mapped(draw_m, pos[0], pos[1])
                  }
                  acc.done()
                }
                None => empty_semantic_bounds()
              }
            None => {
              let left = -asset.info.width * f.num(id, 380, 0.5)
              let top = -asset.info.height * f.num(id, 381, 0.5)
              mapped_rect(
                self.world(id),
                left,
                top,
                left + asset.info.width,
                top + asset.info.height,
              )
            }
          }
        _ => empty_semantic_bounds()
      }
    92 | 451 | 452 =>
      match self.nested_by_id.get(id) {
        Some(idx) => {
          let inst = self.nested[idx]
          let (nested_world, _) = f.world_with(
            id,
            self.content_transform,
            self.overrides,
          )
          let (child_transform, child_origin, child_size) = resolve_nested_host_transform(
            f,
            id,
            inst,
            nested_world,
            self.layout,
          )
          let (cw, ch) = match child_size {
            Some(sz) => sz
            None => (inst.frame.num(0, 7, 0.0), inst.frame.num(0, 8, 0.0))
          }
          let (ox, oy) = match child_origin {
            Some(pair) => pair
            None => (inst.frame.num(0, 11, 0.0), inst.frame.num(0, 12, 0.0))
          }
          mapped_rect(
            child_transform.concat({ ..identity(), x: -ox * cw, y: -oy * ch, }),
            0.0,
            0.0,
            cw,
            ch,
          )
        }
        None => empty_semantic_bounds()
      }
    559 =>
      match self.lists_by_id.get(id) {
        Some(lidx) => {
          let list_state = self.lists[lidx]
          let (list_world, _) = f.world_with(
            id,
            self.content_transform,
            self.overrides,
          )
          let acc = PointBounds::new()
          for row_idx, row_opt in list_state.rows {
            guard row_opt is Some(row) else { continue }
            if self.layout.list_row_hidden.contains((id, row_idx)) {
              continue
            }
            let inst = row.inst
            let (child_transform, child_size, _) = resolve_list_row_transform(
              id,
              row_idx,
              inst,
              list_world,
              self.layout,
            )
            let (cw, ch) = match child_size {
              Some(sz) => sz
              None => (inst.frame.num(0, 7, 0.0), inst.frame.num(0, 8, 0.0))
            }
            let ox = inst.frame.num(0, 11, 0.0)
            let oy = inst.frame.num(0, 12, 0.0)
            acc.expand(
              mapped_rect(
                child_transform.concat({
                  ..identity(),
                  x: -ox * cw,
                  y: -oy * ch,
                }),
                0.0,
                0.0,
                cw,
                ch,
              ),
            )
          }
          acc.done()
        }
        None => empty_semantic_bounds()
      }
    _ => empty_semantic_bounds()
  }
}

///|
fn SemanticGeometry::own(self : SemanticGeometry, id : Int32) -> SemanticBounds {
  if !self.measured[id] {
    self.own_cache[id] = self.measure(id)
    self.measured[id] = true
  }
  self.own_cache[id]
}

///|
fn SemanticGeometry::below(
  self : SemanticGeometry,
  id : Int32,
  depth : Int32,
) -> SemanticBounds {
  if depth > MAX_SEMANTIC_DEPTH {
    return empty_semantic_bounds()
  }
  if !self.merged[id] {
    let acc = PointBounds::new()
    for child in self.frame.children[id] {
      if !self.is_hidden(child) {
        acc.expand(self.own(child))
        acc.expand(self.below(child, depth + 1))
      }
    }
    self.below_cache[id] = acc.done()
    self.merged[id] = true
  }
  self.below_cache[id]
}

///|
/// Mirrors `SemanticProvider::semanticBounds`: own box, else union of visible
/// descendants, else world translation as a zero-area point box.
fn SemanticGeometry::bounds(
  self : SemanticGeometry,
  owner_id : Int32,
) -> SemanticBounds {
  let own = self.own(owner_id)
  if own.valid {
    return own
  }
  let below = self.below(owner_id, 0)
  if below.valid {
    return below
  }
  let m = self.world(owner_id)
  if m.x.is_finite() && m.y.is_finite() {
    { valid: false, min_x: m.x, min_y: m.y, max_x: m.x, max_y: m.y, }
  } else {
    empty_semantic_bounds()
  }
}
