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
  col : Int32 // 0-based index into shifted track array (0..total_cols-1)
  row : Int32 // 0-based index into shifted track array (0..total_rows-1)
  col_span : Int32
  row_span : Int32
}

///|
/// Row-indexed merged-interval occupancy map.
/// Why: Merging overlapping/adjacent intervals per row keeps `has_overlap`
/// O(1) for contiguous auto-placed runs instead of O(n) per item, and capping
/// tracked rows at `MAX_GRID_TRACKS` prevents unbounded growth.
priv struct GridOccupancy {
  rows : Map[Int32, Array[(Int32, Int32)]]
}

///|
fn GridOccupancy::new() -> GridOccupancy {
  { rows: Map([]), }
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
      if iv.0 < ns {
        ns = iv.0
      }
      if iv.1 > ne {
        ne = iv.1
      }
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
fn grid_pos_mod(a : Int32, m : Int32) -> Int32 {
  let r = a % m
  if r < 0 {
    r + m
  } else {
    r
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
  let t_cols : Array[GridTrackDef] = []
  let t_rows : Array[GridTrackDef] = []
  let a_cols : Array[GridTrackDef] = []
  let a_rows : Array[GridTrackDef] = []
  for child in f.children[container_id] {
    if f.objects[child].kind != 1058 {
      continue
    }
    let coll = f.num(child, 1061, 0.0).to_int()
    let t_type = f.num(child, 1062, 0.0).to_int()
    let t_val = f.num(child, 1063, 0.0)
    let max_type = f.num(child, 1064, 0.0).to_int()
    let max_val = f.num(child, 1065, 0.0)
    let def : GridTrackDef = if max_type > 0 {
      {
        min: grid_track_kind(t_type, t_val),
        max: grid_track_kind(max_type - 1, max_val),
      }
    } else {
      let k = grid_track_kind(t_type, t_val)
      match k {
        Fr(_) => { min: Auto, max: k, }
        _ => { min: k, max: k, }
      }
    }
    match coll {
      0 => if t_cols.length() < MAX_GRID_TRACKS { t_cols.push(def) }
      1 => if t_rows.length() < MAX_GRID_TRACKS { t_rows.push(def) }
      2 => if a_cols.length() < MAX_GRID_TRACKS { a_cols.push(def) }
      3 => if a_rows.length() < MAX_GRID_TRACKS { a_rows.push(def) }
      _ => ()
    }
  }
  (t_cols, t_rows, a_cols, a_rows)
}

///|
/// Decode a signed CoreIntType grid line property (1047/1048).
/// Wire values arrive as ZigZag-encoded UInt32 in `props`, while dynamic
/// ViewModel bindings write plain Float32 into `pose` and must not be
/// ZigZag-decoded again.
fn read_signed_grid_line(f : Frame, id : Int32, key : Int32) -> Int32 {
  let raw = match f.pose.get((id, key)) {
    Some(v) => Some(v)
    None => f.objects[id].props.get(key)
  }
  let v = match raw {
    Some(@rive.Float32(d)) if d.is_finite() => d.to_int()
    Some(@rive.Uint(u)) => zigzag_decode_u32(u)
    _ => 0
  }
  if v > MAX_GRID_LINE {
    MAX_GRID_LINE
  } else if v < -MAX_GRID_LINE {
    -MAX_GRID_LINE
  } else {
    v
  }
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
  let mut pid = -1
  for child in f.children[item_id] {
    if f.objects[child].kind == 1068 {
      pid = child
      break
    }
  }
  if pid < 0 {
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
  let occ = GridOccupancy::new()
  let n = specs.length()
  let raw_col : Array[Int32] = Array::make(n, 0)
  let raw_row : Array[Int32] = Array::make(n, 0)
  let is_placed : Array[Bool] = Array::make(n, false)

  let mut min_col = 0
  let mut min_row = 0
  let mut max_col = exp_cols
  let mut max_row = exp_rows

  // Step 1: Position items with both definite column and definite row.
  for i, p in placements {
    if p.col is Some(c) && p.row is Some(r) {
      let c_end = c + p.col_span
      let r_end = r + p.row_span
      occ.mark(r, r_end, c, c_end)
      raw_col[i] = c
      raw_row[i] = r
      is_placed[i] = true
      if c < min_col {
        min_col = c
      }
      if c_end > max_col {
        max_col = c_end
      }
      if r < min_row {
        min_row = r
      }
      if r_end > max_row {
        max_row = r_end
      }
    }
  }

  // Step 2: Position items locked to a definite row only.
  let row_col_cursor : Map[Int32, Int32] = Map([])
  for i, p in placements {
    if is_placed[i] {
      continue
    }
    if p.row is Some(r) && p.col is None {
      let r_end = r + p.row_span
      let mut c = row_col_cursor.get(r).unwrap_or(min_col)
      let mut guard_steps = 0
      while guard_steps < MAX_GRID_TRACKS &&
            occ.has_overlap(r, r_end, c, c + p.col_span) {
        c += 1
        guard_steps += 1
      }
      let c_end = c + p.col_span
      occ.mark(r, r_end, c, c_end)
      row_col_cursor[r] = c_end
      raw_col[i] = c
      raw_row[i] = r
      is_placed[i] = true
      if c < min_col {
        min_col = c
      }
      if c_end > max_col {
        max_col = c_end
      }
      if r < min_row {
        min_row = r
      }
      if r_end > max_row {
        max_row = r_end
      }
    }
  }

  // Step 3: Determine columns in the implicit grid before Step 4.
  let mut largest_col_span = 1
  for p in placements {
    match p.col {
      Some(c) => {
        if c < min_col {
          min_col = c
        }
        if c + p.col_span > max_col {
          max_col = c + p.col_span
        }
      }
      None => if p.col_span > largest_col_span { largest_col_span = p.col_span }
    }
  }
  if largest_col_span > max_col - min_col {
    max_col = min_col + largest_col_span
  }
  if max_col <= min_col {
    max_col = min_col + 1
  }

  // Step 4: Position remaining items (definite column only, or fully auto)
  // using a single monotonic auto-placement cursor `(cur_c, cur_r)`.
  let mut cur_c = min_col
  let mut cur_r = min_row
  for i, p in placements {
    if is_placed[i] {
      continue
    }
    match p.col {
      Some(c) => {
        let c_end = c + p.col_span
        if c < cur_c {
          cur_r += 1
        }
        cur_c = c
        let mut guard_steps = 0
        while guard_steps < MAX_GRID_TRACKS &&
              occ.has_overlap(cur_r, cur_r + p.row_span, c, c_end) {
          cur_r += 1
          guard_steps += 1
        }
        let r_end = cur_r + p.row_span
        occ.mark(cur_r, r_end, c, c_end)
        raw_col[i] = c
        raw_row[i] = cur_r
        is_placed[i] = true
        if r_end > max_row {
          max_row = r_end
        }
      }
      None => {
        let mut guard_steps = 0
        let max_steps = MAX_GRID_TRACKS * (max_col - min_col).max(1)
        while guard_steps < max_steps {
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
          guard_steps += 1
        }
        let c_end = cur_c + p.col_span
        let r_end = cur_r + p.row_span
        occ.mark(cur_r, r_end, cur_c, c_end)
        raw_col[i] = cur_c
        raw_row[i] = cur_r
        is_placed[i] = true
        if r_end > max_row {
          max_row = r_end
        }
        cur_c = c_end
        if cur_c >= max_col {
          cur_c = min_col
          cur_r += 1
        }
      }
    }
  }

  // Clamp total implicit track span to MAX_GRID_TRACKS for safety.
  if max_col - min_col > MAX_GRID_TRACKS {
    max_col = min_col + MAX_GRID_TRACKS
  }
  if max_row - min_row > MAX_GRID_TRACKS {
    max_row = min_row + MAX_GRID_TRACKS
  }
  if max_row <= min_row {
    max_row = min_row + 1
  }

  let total_cols = max_col - min_col
  let total_rows = max_row - min_row
  let out : Array[GridPlacedItem] = Array::makei(n, fn(i) {
    let sc = (raw_col[i] - min_col).max(0).min(total_cols - 1)
    let sr = (raw_row[i] - min_row).max(0).min(total_rows - 1)
    {
      spec: specs[i],
      col: sc,
      row: sr,
      col_span: placements[i].col_span,
      row_span: placements[i].row_span,
    }
  })
  (out, min_col, max_col, min_row, max_row)
}
