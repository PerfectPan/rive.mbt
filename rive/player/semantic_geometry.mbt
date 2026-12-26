///|
/// Root-space bounding box for one semantic component or artboard boundary.
/// `valid` is false when width or height is non-positive (sorts after sized siblings).
#derive(Default)
priv struct SemanticBounds {
  valid : Bool
  min_x : Double
  min_y : Double
  max_x : Double
  max_y : Double
}

///|
fn mapped_rect(
  m : Matrix,
  x0 : Double,
  y0 : Double,
  x1 : Double,
  y1 : Double,
) -> SemanticBounds {
  let b : LocalAabb = Default::default()
  b.add_rect(m, x0, y0, x1, y1)
  b.semantic_bounds()
}

///|
fn LocalAabb::add_bounds(self : LocalAabb, o : SemanticBounds) -> Unit {
  if o.valid {
    self.add(o.min_x, o.min_y)
    self.add(o.max_x, o.max_y)
  }
}

///|
fn LocalAabb::semantic_bounds(self : LocalAabb) -> SemanticBounds {
  guard self.has else { return Default::default() }
  {
    valid: self.max_x > self.min_x && self.max_y > self.min_y,
    min_x: self.min_x,
    min_y: self.min_y,
    max_x: self.max_x,
    max_y: self.max_y,
  }
}

///|
/// Per-artboard solved layout, collapse flags, and memoized root-space bounds
/// shared across all SemanticData nodes in one snapshot pass.
priv struct SemanticGeometry {
  setup : ArtboardSetup
  own_cache : Array[SemanticBounds?]
  below_cache : Array[SemanticBounds?]
}

///|
fn SemanticGeometry::new(setup : ArtboardSetup) -> SemanticGeometry {
  let n = setup.frame.objects.length()
  { setup, own_cache: Array::make(n, None), below_cache: Array::make(n, None), }
}

///|
fn Placement::bounds(self : Placement, frame : Frame) -> SemanticBounds {
  let (w, h) = frame.dimensions(self.size)
  let (ox, oy) = frame.origin(self.origin)
  let top_left = self.transform.concat({ ..identity(), x: -ox * w, y: -oy * h, })
  mapped_rect(top_left, 0.0, 0.0, w, h)
}

///|
fn SemanticGeometry::world(self : SemanticGeometry, id : Int32) -> Matrix {
  let (local_world, _) = self.setup.frame.world_with(
    id,
    identity(),
    self.setup.overrides,
  )
  self.setup.content_transform.concat(local_world)
}

///|
fn SemanticGeometry::boundary_bounds(self : SemanticGeometry) -> SemanticBounds {
  mapped_rect(self.setup.bg_transform, 0.0, 0.0, self.setup.w, self.setup.h)
}

///|
fn SemanticGeometry::text_size(
  self : SemanticGeometry,
  id : Int32,
) -> (Double, Double) {
  let f = self.setup.frame
  let (est_w, est_h) = estimate_text_intrinsic(
    f,
    id,
    media=self.setup.scene.media,
  )
  match self.setup.layout.text_slots.get(id) {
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
  let { frame: f, layout, overrides, collapsed, content_transform, scene, .. } = self.setup
  let { media, nested, nested_by_id, lists, lists_by_id, .. } = scene
  match f.objects[id].kind {
    1 => self.boundary_bounds()
    409 => {
      let (bw, bh) = f.layout_size(id, layout)
      mapped_rect(self.world(id), 0.0, 0.0, bw, bh)
    }
    3 => {
      let (local_world, _) = f.world_with(id, identity(), overrides)
      let draw_m = content_transform.concat(local_world)
      let acc : LocalAabb = Default::default()
      for
        c in f.outline(
          id,
          identity(),
          local_world.invert_or_identity(),
          overrides,
          collapsed,
          path_sizes=layout.path_sizes,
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
      acc.semantic_bounds()
    }
    134 => {
      let (tw, th) = self.text_size(id)
      let left = -tw * f.num(id, 366, 0.0)
      let top = -th * f.num(id, 367, 0.0)
      mapped_rect(self.world(id), left, top, left + tw, top + th)
    }
    100 =>
      match media.assets.get(f.int_prop(id, 206, -1)) {
        Some(asset) if asset.info.image =>
          match media.meshes.get(id) {
            Some(plan) =>
              match
                f.image_mesh(
                  id,
                  plan,
                  media,
                  content_transform,
                  overrides,
                  scale?=layout.image_scales.get(id),
                ) {
                Some((mesh, draw_m)) => {
                  let acc : LocalAabb = Default::default()
                  for pos in mesh.positions {
                    acc.add_mapped(draw_m, pos[0], pos[1])
                  }
                  acc.semantic_bounds()
                }
                None => Default::default()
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
        _ => Default::default()
      }
    92 | 451 | 452 =>
      match nested_by_id.get(id) {
        Some(idx) => {
          let inst = nested[idx]
          let (nested_world, _) = f.world_with(id, content_transform, overrides)
          let child = resolve_nested_host_transform(
            f, id, inst, nested_world, layout,
          )
          child.bounds(inst.scene.frame)
        }
        None => Default::default()
      }
    559 =>
      match lists_by_id.get(id) {
        Some(lidx) => {
          let list_state = lists[lidx]
          let (list_world, _) = f.world_with(id, content_transform, overrides)
          let acc : LocalAabb = Default::default()
          for row_idx, row_opt in list_state.rows {
            guard row_opt is Some(row) else { continue }
            if layout.list_row_hidden.contains((id, row_idx)) {
              continue
            }
            let inst = row.inst
            let child = resolve_list_row_transform(
              id, row_idx, inst, list_world, layout,
            )
            acc.add_bounds(child.bounds(inst.scene.frame))
          }
          acc.semantic_bounds()
        }
        None => Default::default()
      }
    _ => Default::default()
  }
}

///|
fn SemanticGeometry::own(self : SemanticGeometry, id : Int32) -> SemanticBounds {
  if self.own_cache[id] is Some(bounds) {
    return bounds
  }
  let bounds = self.measure(id)
  self.own_cache[id] = Some(bounds)
  bounds
}

///|
fn SemanticGeometry::below(
  self : SemanticGeometry,
  id : Int32,
  depth : Int32,
) -> SemanticBounds {
  if depth > MAX_SEMANTIC_DEPTH {
    return Default::default()
  }
  if self.below_cache[id] is Some(bounds) {
    return bounds
  }
  let acc : LocalAabb = Default::default()
  for child in self.setup.frame.children[id] {
    if !self.setup.hidden_for_focus(child) {
      acc.add_bounds(self.own(child))
      acc.add_bounds(self.below(child, depth + 1))
    }
  }
  let bounds = acc.semantic_bounds()
  self.below_cache[id] = Some(bounds)
  bounds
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
    Default::default()
  }
}
