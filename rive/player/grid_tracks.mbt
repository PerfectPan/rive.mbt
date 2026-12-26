///|
/// Why: Grid track count, line indices and spans come from untrusted .riv
/// streams or live ViewModel bindings. Clamping to fixed bounds prevents sparse
/// coordinates or huge spans from allocating unbounded tables or looping.
const MAX_GRID_TRACKS : Int32 = 256

///|
const MAX_GRID_SPAN : Int32 = 64

///|
const MAX_GRID_LINE : Int32 = 256

///|
priv enum GridTrackKind {
  Auto
  Points(Double)
  Percent(Double)
  Fr(Double)
}

///|
fn GridTrackKind::fixed(self : GridTrackKind, basis : Double) -> Double? {
  match self {
    Points(v) => Some(v)
    Percent(p) => Some(basis * p / 100.0)
    Auto | Fr(_) => None
  }
}

///|
priv struct GridTrackDef {
  min : GridTrackKind
  max : GridTrackKind
}

///|
priv struct GridPlacement {
  col : Int32? // 0-based explicit start column (may be negative for implicit tracks), or None for auto
  row : Int32? // 0-based explicit start row (may be negative for implicit tracks), or None for auto
  col_span : Int32
  row_span : Int32
}

///|
priv struct GridPlacedItem {
  spec : ChildSpec
  mut col : Int32
  mut row : Int32
  col_span : Int32
  row_span : Int32
}

///|
/// Row-indexed merged-interval occupancy map.
/// Why: Merging overlapping/adjacent intervals per row keeps `has_overlap`
/// O(1) for contiguous auto-placed runs instead of O(n) per item, and capping
/// tracked rows at `MAX_GRID_TRACKS` prevents unbounded growth.
#derive(Default)
priv struct GridOccupancy {
  rows : Map[Int32, Array[(Int32, Int32)]]
}

///|
fn GridOccupancy::has_overlap(
  self : GridOccupancy,
  r0 : Int32,
  r1 : Int32,
  c0 : Int32,
  c1 : Int32,
) -> Bool {
  for r in r0..<r1 {
    if self.rows.get(r) is Some(intervals) {
      for iv in intervals {
        if iv.0 >= c1 {
          break
        }
        if iv.1 > c0 {
          return true
        }
      }
    }
  }
  false
}

///|
fn insert_merged_interval(
  intervals : Array[(Int32, Int32)],
  c0 : Int32,
  c1 : Int32,
) -> Array[(Int32, Int32)] {
  let out : Array[(Int32, Int32)] = []
  let mut ns = c0
  let mut ne = c1
  let mut inserted = false
  for iv in intervals {
    if iv.1 < ns {
      out.push(iv)
    } else if iv.0 > ne {
      if !inserted {
        out.push((ns, ne))
        inserted = true
      }
      out.push(iv)
    } else {
      ns = ns.min(iv.0)
      ne = ne.max(iv.1)
    }
  }
  if !inserted {
    out.push((ns, ne))
  }
  out
}

///|
fn GridOccupancy::mark(
  self : GridOccupancy,
  r0 : Int32,
  r1 : Int32,
  c0 : Int32,
  c1 : Int32,
) -> Unit {
  for r in r0..<r1 {
    match self.rows.get(r) {
      Some(intervals) =>
        self.rows[r] = insert_merged_interval(intervals, c0, c1)
      None =>
        if self.rows.length() < MAX_GRID_TRACKS {
          self.rows[r] = [(c0, c1)]
        }
    }
  }
}

///|
fn zigzag_decode_u32(u : UInt32) -> Int32 {
  let half = (u >> 1).reinterpret_as_int()
  if (u & 1U) != 0U {
    -(half + 1)
  } else {
    half
  }
}

///|
fn grid_track_kind(kind_code : Int32, val : Double) -> GridTrackKind {
  let v = if val.is_finite() && val > 0.0 { val } else { 0.0 }
  match kind_code {
    1 => Points(v)
    2 => Percent(v)
    3 => Fr(v)
    _ => Auto
  }
}

///|
fn read_grid_tracks(
  f : Frame,
  container_id : Int32,
) -> (
  Array[GridTrackDef],
  Array[GridTrackDef],
  Array[GridTrackDef],
  Array[GridTrackDef],
) {
  let collections : Array[Array[GridTrackDef]] = Array::makei(4, _ => [])
  for child in f.children[container_id] {
    guard f.objects[child].kind == 1058 else { continue }
    let index = f.num(child, 1061, 0).to_int()
    guard collections.get(index) is Some(tracks) &&
      tracks.length() < MAX_GRID_TRACKS else {
      continue
    }
    let kind = grid_track_kind(
      f.num(child, 1062, 0).to_int(),
      f.num(child, 1063, 0),
    )
    let max_type = f.num(child, 1064, 0).to_int()
    let track = if max_type > 0 {
      { min: kind, max: grid_track_kind(max_type - 1, f.num(child, 1065, 0)), }
    } else {
      { min: if kind is Fr(_) { Auto } else { kind }, max: kind, }
    }
    tracks.push(track)
  }
  (collections[0], collections[1], collections[2], collections[3])
}

///|
/// Decode a signed CoreIntType grid line property (1047/1048).
/// Wire values arrive as ZigZag-encoded UInt32 in `props`, while dynamic
/// ViewModel bindings write plain Float32 into `pose` and must not be
/// ZigZag-decoded again.
fn read_signed_grid_line(f : Frame, id : Int32, key : Int32) -> Int32 {
  let v = match f.prop(id, key) {
    Some(@rive.Float32(d)) if d.is_finite() => d.to_int()
    Some(@rive.Uint(u)) => zigzag_decode_u32(u)
    _ => 0
  }
  v.max(-MAX_GRID_LINE).min(MAX_GRID_LINE)
}

///|
/// Resolve a 1-based cell index (positive or negative) to a 0-based track index.
/// Negative indices count back from the last explicit track and may produce
/// negative indices representing implicit tracks before track 0 (matching Yoga).
fn resolve_grid_line_index(line : Int32, explicit_count : Int32) -> Int32? {
  if line == 0 {
    return None
  }
  let idx = if line > 0 { line - 1 } else { explicit_count + line }
  Some(idx.max(-MAX_GRID_TRACKS).min(MAX_GRID_TRACKS - 1))
}

///|
fn read_grid_placement(
  f : Frame,
  item_id : Int32,
  exp_cols : Int32,
  exp_rows : Int32,
) -> GridPlacement {
  guard f.children[item_id]
    .iter()
    .find_first(child => f.objects[child].kind == 1068)
    is Some(pid) else {
    return { col: None, row: None, col_span: 1, row_span: 1, }
  }
  let raw_col = read_signed_grid_line(f, pid, 1047)
  let raw_row = read_signed_grid_line(f, pid, 1048)
  let raw_cspan = f.num(pid, 1049, 1.0).to_int()
  let raw_rspan = f.num(pid, 1050, 1.0).to_int()
  let col_span = raw_cspan.max(1).min(MAX_GRID_SPAN)
  let row_span = raw_rspan.max(1).min(MAX_GRID_SPAN)
  {
    col: resolve_grid_line_index(raw_col, exp_cols),
    row: resolve_grid_line_index(raw_row, exp_rows),
    col_span,
    row_span,
  }
}

///|
/// CSS Grid / Yoga 4-step auto-placement algorithm.
/// Returns `(placed_items, min_col, max_col, min_row, max_row)` where item
/// `col`/`row` are already shifted by `(-min_col, -min_row)` into `0..count-1`.
fn place_grid_items(
  specs : Array[ChildSpec],
  placements : Array[GridPlacement],
  exp_cols : Int32,
  exp_rows : Int32,
) -> (Array[GridPlacedItem], Int32, Int32, Int32, Int32) {
  let occ : GridOccupancy = Default::default()
  let placed : Array[GridPlacedItem] = placements.mapi((i, p) => {
    spec: specs[i],
    col: p.col.unwrap_or(0),
    row: p.row.unwrap_or(0),
    col_span: p.col_span,
    row_span: p.row_span,
  })
  let mut min_col = 0
  let mut min_row = 0
  let mut max_col = exp_cols
  let mut max_row = exp_rows

  // Rows with both starts specified claim space before row-only items.
  fn lock_row(item : GridPlacedItem) -> Unit {
    let { col, row, col_span, row_span, .. } = item
    let right = col + col_span
    let bottom = row + row_span
    occ.mark(row, bottom, col, right)
    min_col = min_col.min(col)
    max_col = max_col.max(right)
    min_row = min_row.min(row)
    max_row = max_row.max(bottom)
  }
  for i, p in placements {
    if p.col is Some(_) && p.row is Some(_) {
      lock_row(placed[i])
    }
  }
  let next_col : Map[Int32, Int32] = Map([])
  for i, p in placements {
    guard p.row is Some(row) && p.col is None else { continue }
    let item = placed[i]
    item.col = next_col.get(row).unwrap_or(min_col)
    for _ in 0..<MAX_GRID_TRACKS {
      if !occ.has_overlap(
          row,
          row + p.row_span,
          item.col,
          item.col + p.col_span,
        ) {
        break
      }
      item.col += 1
    }
    lock_row(item)
    next_col[row] = item.col + p.col_span
  }

  // Step 3: Determine columns in the implicit grid before Step 4.
  let mut largest_col_span = 1
  for p in placements {
    match p.col {
      Some(c) => {
        min_col = min_col.min(c)
        max_col = max_col.max(c + p.col_span)
      }
      None => largest_col_span = largest_col_span.max(p.col_span)
    }
  }
  max_col = max_col.max(min_col + largest_col_span)

  // Step 4: Position remaining items (definite column only, or fully auto)
  // using a single monotonic auto-placement cursor `(cur_c, cur_r)`.
  let mut cur_c = min_col
  let mut cur_r = min_row
  for i, p in placements {
    if p.row is Some(_) {
      continue
    }
    if p.col is Some(col) {
      if col < cur_c {
        cur_r += 1
      }
      cur_c = col
      for _ in 0..<MAX_GRID_TRACKS {
        if !occ.has_overlap(cur_r, cur_r + p.row_span, col, col + p.col_span) {
          break
        }
        cur_r += 1
      }
    } else {
      let max_steps = MAX_GRID_TRACKS * (max_col - min_col).max(1)
      for _ in 0..<max_steps {
        if cur_c + p.col_span > max_col {
          cur_c = min_col
          cur_r += 1
        }
        if !occ.has_overlap(
            cur_r,
            cur_r + p.row_span,
            cur_c,
            cur_c + p.col_span,
          ) {
          break
        }
        cur_c += 1
      }
    }
    let c_end = cur_c + p.col_span
    let r_end = cur_r + p.row_span
    occ.mark(cur_r, r_end, cur_c, c_end)
    placed[i].col = cur_c
    placed[i].row = cur_r
    max_row = max_row.max(r_end)
    if p.col is None {
      cur_c = c_end
      if cur_c >= max_col {
        cur_c = min_col
        cur_r += 1
      }
    }
  }

  // Clamp total implicit track span to MAX_GRID_TRACKS for safety.
  max_col = max_col.min(min_col + MAX_GRID_TRACKS)
  max_row = max_row.min(min_row + MAX_GRID_TRACKS)
  max_row = max_row.max(min_row + 1)

  let total_cols = max_col - min_col
  let total_rows = max_row - min_row
  for item in placed {
    item.col = (item.col - min_col).clamp(min=0, max=total_cols - 1)
    item.row = (item.row - min_row).clamp(min=0, max=total_rows - 1)
  }
  (placed, min_col, max_col, min_row, max_row)
}
