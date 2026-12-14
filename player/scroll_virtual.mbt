///|
/// Bounded virtualization limits so malformed or extreme inputs cannot cause
/// unbounded allocation or runaway reveal loops.
const MAX_VIRTUAL_BUFFER : Int32 = 64

///|
const MAX_VIRTUAL_LAYOUT_ITEMS : Int32 = 65536

///|
const MAX_REVEAL_FRAMES : Int32 = 180

///|
/// Lines realized for a viewport in unwrapped line space. For an infinite
/// carousel, indices may extend below `0` or past `line_count - 1`.
/// `start..=end` includes buffered lines; `visible_start..=visible_end` is on screen.
priv struct VirtualWindow {
  mut start : Int32
  mut end : Int32
  mut visible_start : Int32
  mut visible_end : Int32
}

///|
fn VirtualWindow::empty() -> VirtualWindow {
  { start: 0, end: -1, visible_start: 0, visible_end: -1, }
}

///|
fn VirtualWindow::is_empty(self : VirtualWindow) -> Bool {
  self.end < self.start
}

///|
fn VirtualWindow::is_visible(self : VirtualWindow, line : Int32) -> Bool {
  line >= self.visible_start && line <= self.visible_end
}

///|
/// Mirrors `rive::VirtualLayout`: groups items of a virtualized scroll
/// container into lines along the scroll axis (linear, flex-wrap, or grid),
/// supporting finite and infinite windows with optional buffer lines.
priv struct VirtualLayout {
  mut item_count : Int32
  mut line_count : Int32
  mut gap : Double
  mut running : Double
  mut trailing : Double
  mut line_open : Bool
  mut line_flow_used : Double
  segment_start : Array[Int32]
  mut wraps : Bool
  mut hugs_lines : Bool
  mut flow_from_layout : Bool
  line_used : Array[Double]
  mut flow_gap : Double
  mut flow_start : Double
  mut flow_extent : Double
  /// 0=start, 1=center, 2=end, 3=spaceBetween
  mut justify : Int32
  /// 0=start, 1=center, 2=end
  mut align : Int32
  mut is_grid : Bool
  mut column_count : Int32
  mut column_gap : Double
  mut row_count : Int32
  column_starts : Array[Double]
  row_starts : Array[Double]
  column_contents : Array[Double]
  row_contents : Array[Double]
  item_extent : Array[Double]
  item_flow_extent : Array[Double]
  item_flow_offset : Array[Double]
  item_line_offset : Array[Double]
  line_start_arr : Array[Double]
  line_extent_arr : Array[Double]
  trailing_max : Array[Double]
  start_suffix_min : Array[Double]
  line_first_item_arr : Array[Int32]
}

///|
fn VirtualLayout::new() -> VirtualLayout {
  {
    item_count: 0,
    line_count: 0,
    gap: 0.0,
    running: 0.0,
    trailing: -1.0e308,
    line_open: false,
    line_flow_used: 0.0,
    segment_start: [],
    wraps: false,
    hugs_lines: false,
    flow_from_layout: true,
    line_used: [],
    flow_gap: 0.0,
    flow_start: 0.0,
    flow_extent: 0.0,
    justify: 0,
    align: 0,
    is_grid: false,
    column_count: 1,
    column_gap: 0.0,
    row_count: 0,
    column_starts: [],
    row_starts: [],
    column_contents: [],
    row_contents: [],
    item_extent: [],
    item_flow_extent: [],
    item_flow_offset: [],
    item_line_offset: [],
    line_start_arr: [],
    line_extent_arr: [],
    trailing_max: [],
    start_suffix_min: [],
    line_first_item_arr: [],
  }
}

///|
fn sanitize_virtual_dim(v : Double) -> Double {
  if v.is_finite() && v > 0.0 {
    v.min(1.0e7)
  } else {
    0.0
  }
}

///|
fn sanitize_virtual_gap(v : Double) -> Double {
  if v.is_finite() {
    v.clamp(min=-1.0e6, max=1.0e6)
  } else {
    0.0
  }
}

///|
fn wrap_virtual_index(index : Int32, count : Int32) -> Int32 {
  if count <= 0 {
    return 0
  }
  let w = index % count
  if w < 0 {
    w + count
  } else {
    w
  }
}

///|
fn VirtualLayout::begin_linear(self : VirtualLayout, gap : Double) -> Unit {
  self.item_count = 0
  self.line_count = 0
  self.gap = sanitize_virtual_gap(gap)
  self.running = 0.0
  self.trailing = -1.0e308
  self.line_open = false
  self.line_flow_used = 0.0
  self.wraps = false
  self.is_grid = false
  self.hugs_lines = false
  self.flow_from_layout = true
  self.line_used.clear()
  self.line_start_arr.clear()
  self.line_extent_arr.clear()
  self.trailing_max.clear()
  self.start_suffix_min.clear()
  self.line_first_item_arr.clear()
  self.segment_start.clear()
  self.item_extent.clear()
  self.item_flow_extent.clear()
  self.item_flow_offset.clear()
  self.item_line_offset.clear()
  self.column_starts.clear()
  self.row_starts.clear()
  self.column_contents.clear()
  self.row_contents.clear()
}

///|
fn VirtualLayout::begin_wrap(
  self : VirtualLayout,
  line_gap : Double,
  flow_gap : Double,
  flow_start : Double,
  flow_extent : Double,
  justify : Int32,
  align : Int32,
  hugs_lines~ : Bool = false,
) -> Unit {
  self.begin_linear(line_gap)
  self.wraps = true
  self.hugs_lines = hugs_lines
  self.flow_gap = sanitize_virtual_gap(flow_gap)
  self.flow_start = if flow_start.is_finite() { flow_start } else { 0.0 }
  self.flow_extent = sanitize_virtual_dim(flow_extent)
  self.justify = justify
  self.align = align
}

///|
fn VirtualLayout::begin_grid(
  self : VirtualLayout,
  row_gap : Double,
  column_count : Int32,
  align : Int32,
  column_gap~ : Double = 0.0,
  row_count~ : Int32 = 0,
) -> Unit {
  self.begin_linear(row_gap)
  self.column_gap = sanitize_virtual_gap(column_gap)
  self.wraps = true
  self.is_grid = true
  self.column_count = if column_count > 1 { column_count } else { 1 }
  self.row_count = if row_count > 0 { row_count } else { 0 }
  for _ in 0..<self.column_count {
    self.column_contents.push(0.0)
  }
  self.align = align
}

///|
fn VirtualLayout::begin_segment(self : VirtualLayout) -> Unit {
  self.segment_start.push(self.item_count)
}

///|
fn VirtualLayout::push_line(
  self : VirtualLayout,
  start : Double,
  extent : Double,
) -> Unit {
  self.line_start_arr.push(start)
  self.line_extent_arr.push(extent)
  self.line_first_item_arr.push(self.item_count)
  self.trailing_max.push(0.0)
  if self.wraps {
    self.line_used.push(0.0)
  }
  self.line_count += 1
}

///|
fn VirtualLayout::open_line(self : VirtualLayout) -> Unit {
  self.push_line(self.running, 0.0)
  self.line_open = true
  self.line_flow_used = 0.0
}

///|
fn VirtualLayout::place_line(
  self : VirtualLayout,
  line : Int32,
  extent : Double,
) -> Unit {
  let first = self.line_first_item_arr[line]
  let last = if line + 1 < self.line_first_item_arr.length() &&
    line + 1 < self.line_count {
    self.line_first_item_arr[line + 1]
  } else {
    self.item_count
  }
  let count = last - first
  let free_space = extent - self.line_used[line]
  let mut lead = 0.0
  let mut between = self.flow_gap
  match self.justify {
    1 => lead = free_space / 2.0
    2 => lead = free_space
    3 =>
      if count > 1 {
        between += free_space.max(0.0) / (count - 1).to_double()
      }
    _ => ()
  }
  let mut flow = self.flow_start + lead
  for item in first..<last {
    self.item_flow_offset[item] = flow
    flow += self.item_flow_extent[item] + between
  }
}

///|
fn VirtualLayout::close_line(self : VirtualLayout) -> Unit {
  let line = self.line_count - 1
  let first = self.line_first_item_arr[line]
  if self.is_grid {
    for item in first..<self.item_count {
      let col = item - first
      if col >= 0 && col < self.column_contents.length() {
        self.column_contents[col] = self.column_contents[col].max(
          self.item_flow_extent[item],
        )
      }
      self.item_flow_offset[item] = if col >= 0 &&
        col < self.column_starts.length() {
        self.column_starts[col]
      } else {
        0.0
      }
    }
    self.line_open = false
    return
  }
  let line_ext = self.line_extent_arr[line]
  self.line_used[line] = self.line_flow_used
  for item in first..<self.item_count {
    let slack = line_ext - self.item_extent[item]
    self.item_line_offset[item] = match self.align {
      0 => 0.0
      1 => slack / 2.0
      _ => slack
    }
  }
  if !self.hugs_lines {
    self.place_line(line, self.flow_extent)
  }
  let edge = self.line_start_arr[line] + line_ext
  self.trailing = if self.trailing < edge { edge } else { self.trailing }
  self.trailing_max[line] = self.trailing
  self.running = self.line_start_arr[line] + line_ext + self.gap
  self.line_open = false
}

///|
fn VirtualLayout::place_grid_rows(self : VirtualLayout) -> Unit {
  while self.line_count < self.row_count {
    self.push_line(0.0, 0.0)
  }
  let n = self.line_count
  self.row_contents.clear()
  for i in 0..<n {
    self.row_contents.push(self.line_extent_arr[i])
  }
  let lines = self.row_starts.length()
  self.running = 0.0
  self.trailing = -1.0e308
  for line in 0..<n {
    let mut start = self.running
    let mut extent = self.row_contents[line]
    if line + 1 < lines {
      start = self.row_starts[line] - self.row_starts[0]
      let tail_gap = if line + 2 < lines { self.gap } else { 0.0 }
      extent = self.row_starts[line + 1] - self.row_starts[line] - tail_gap
    }
    self.line_start_arr[line] = start
    self.line_extent_arr[line] = extent
    let last = if line + 1 < n {
      self.line_first_item_arr[line + 1]
    } else {
      self.item_count
    }
    for item in self.line_first_item_arr[line]..<last {
      let slack = extent - self.item_extent[item]
      self.item_line_offset[item] = if self.align == 1 {
        slack / 2.0
      } else {
        0.0
      }
    }
    let edge = start + extent
    self.trailing = if self.trailing < edge { edge } else { self.trailing }
    self.trailing_max[line] = self.trailing
    self.running = start + extent + self.gap
  }
}

///|
fn VirtualLayout::add_item(
  self : VirtualLayout,
  raw_extent : Double,
  raw_flow_extent~ : Double = 0.0,
) -> Unit {
  if self.item_count >= MAX_VIRTUAL_LAYOUT_ITEMS {
    return
  }
  let extent = sanitize_virtual_dim(raw_extent)
  let flow_extent = sanitize_virtual_dim(raw_flow_extent)
  if !self.wraps {
    self.push_line(self.running, extent)
    let edge = self.running + extent
    self.trailing = if self.trailing < edge { edge } else { self.trailing }
    self.trailing_max[self.line_count - 1] = self.trailing
    self.running += extent + self.gap
    self.item_count += 1
    return
  }
  if self.line_open {
    let should_break = if self.is_grid {
      self.item_count - self.line_first_item_arr[self.line_count - 1] >=
      self.column_count
    } else {
      self.line_flow_used + self.flow_gap + flow_extent > self.flow_extent
    }
    if should_break {
      self.close_line()
    }
  }
  if !self.line_open {
    self.open_line()
    self.line_flow_used = flow_extent
  } else {
    self.line_flow_used += self.flow_gap + flow_extent
  }
  let line = self.line_count - 1
  if extent > self.line_extent_arr[line] {
    self.line_extent_arr[line] = extent
  }
  self.item_extent.push(extent)
  self.item_flow_extent.push(flow_extent)
  self.item_flow_offset.push(0.0)
  self.item_line_offset.push(0.0)
  self.item_count += 1
}

///|
fn VirtualLayout::end(self : VirtualLayout) -> Unit {
  if self.line_open {
    self.close_line()
  }
  if self.is_grid {
    self.place_grid_rows()
  }
  self.line_first_item_arr.push(self.item_count)
  self.start_suffix_min.clear()
  for _ in 0..<self.line_count {
    self.start_suffix_min.push(0.0)
  }
  let mut lowest = 1.0e308
  for line = self.line_count - 1; line >= 0; line = line - 1 {
    if self.line_start_arr[line] < lowest {
      lowest = self.line_start_arr[line]
    }
    self.start_suffix_min[line] = lowest
  }
  if self.wraps && !self.is_grid && self.hugs_lines {
    let mut widest = 0.0
    for line in 0..<self.line_count {
      if self.line_used[line] > widest {
        widest = self.line_used[line]
      }
    }
    for line in 0..<self.line_count {
      self.place_line(line, widest)
    }
  }
}

///|
fn VirtualLayout::extent(self : VirtualLayout) -> Double {
  if self.line_count <= 0 {
    0.0
  } else {
    let last = self.line_count - 1
    self.line_start_arr[last] + self.line_extent_arr[last]
  }
}

///|
fn VirtualLayout::cycle_extent(self : VirtualLayout) -> Double {
  if self.line_count <= 0 {
    0.0
  } else {
    self.extent() + self.gap
  }
}

///|
fn VirtualLayout::wrap_line(self : VirtualLayout, line : Int32) -> Int32 {
  wrap_virtual_index(line, self.line_count)
}

///|
fn VirtualLayout::wrap_column(self : VirtualLayout, col : Int32) -> Int32 {
  wrap_virtual_index(col, if self.is_grid { self.column_count } else { 1 })
}

///|
fn VirtualLayout::line_laid_out(self : VirtualLayout, line : Int32) -> Bool {
  !self.is_grid || self.wrap_line(line) + 1 < self.row_starts.length()
}

///|
fn VirtualLayout::rows_laid_out(self : VirtualLayout) -> Bool {
  !self.is_grid || self.row_starts.length() > self.line_count
}

///|
fn VirtualLayout::line_start(self : VirtualLayout, line : Int32) -> Double {
  if self.line_count <= 0 {
    return 0.0
  }
  let wrapped = self.wrap_line(line)
  let cycle = (line - wrapped) / self.line_count
  cycle.to_double() * self.cycle_extent() + self.line_start_arr[wrapped]
}

///|
fn VirtualLayout::line_first_item(self : VirtualLayout, line : Int32) -> Int32 {
  if self.line_count <= 0 {
    return 0
  }
  self.line_first_item_arr[self.wrap_line(line)]
}

///|
fn VirtualLayout::line_last_item(self : VirtualLayout, line : Int32) -> Int32 {
  if self.line_count <= 0 {
    return -1
  }
  self.line_first_item_arr[self.wrap_line(line) + 1] - 1
}

///|
fn VirtualLayout::line_of_item(self : VirtualLayout, item : Int32) -> Int32 {
  if self.line_count <= 0 {
    return 0
  }
  let mut lo = 0
  let mut hi = self.line_count - 1
  while lo < hi {
    let mid = (lo + hi + 1) >> 1
    if self.line_first_item_arr[mid] <= item {
      lo = mid
    } else {
      hi = mid - 1
    }
  }
  lo
}

///|
fn VirtualLayout::item_flow_offset(
  self : VirtualLayout,
  item : Int32,
) -> Double {
  if self.wraps && item >= 0 && item < self.item_flow_offset.length() {
    self.item_flow_offset[item]
  } else {
    0.0
  }
}

///|
fn VirtualLayout::item_line_offset(
  self : VirtualLayout,
  item : Int32,
) -> Double {
  if self.wraps && item >= 0 && item < self.item_line_offset.length() {
    self.item_line_offset[item]
  } else {
    0.0
  }
}

///|
fn VirtualLayout::segment_of(self : VirtualLayout, item : Int32) -> Int32 {
  let n = self.segment_start.length()
  let mut lo = 0
  let mut hi = n
  while lo < hi {
    let mid = (lo + hi) >> 1
    if self.segment_start[mid] <= item {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  lo - 1
}

///|
fn VirtualLayout::last_start_before(
  self : VirtualLayout,
  value : Double,
) -> Int32 {
  let mut lo = 0
  let mut hi = self.line_count
  while lo < hi {
    let mid = (lo + hi) >> 1
    if self.start_suffix_min[mid] >= value {
      hi = mid
    } else {
      lo = mid + 1
    }
  }
  lo - 1
}

///|
fn VirtualLayout::first_trailing_past(
  self : VirtualLayout,
  value : Double,
  inclusive~ : Bool = false,
) -> Int32 {
  let mut lo = 0
  let mut hi = self.line_count
  while lo < hi {
    let mid = (lo + hi) >> 1
    let edge = self.trailing_max[mid]
    if edge > value || (inclusive && edge == value) {
      hi = mid
    } else {
      lo = mid + 1
    }
  }
  lo
}

///|
fn buffer_virtual_window(
  w : VirtualWindow,
  count : Int32,
  buffer : Int32,
  cycles : Bool,
) -> Unit {
  let start = w.visible_start
  let end = w.visible_end
  w.start = start
  w.end = end
  if buffer <= 0 || count <= 0 {
    return
  }
  let clamped_buf = buffer.min(MAX_VIRTUAL_BUFFER)
  let extra = (count - (end - start + 1)).max(0)
  let before = clamped_buf.min(if cycles { extra } else { start }).max(0)
  let after = clamped_buf
    .min(if cycles { extra - before } else { count - 1 - end })
    .max(0)
  w.start = start - before
  w.end = end + after
}

///|
fn VirtualLayout::window(
  self : VirtualLayout,
  offset : Double,
  viewport : Double,
  infinite : Bool,
  buffer : Int32,
) -> VirtualWindow {
  let n = self.line_count
  if n <= 0 {
    return VirtualWindow::empty()
  }
  let mut start = self.first_trailing_past(offset)
  if start == n {
    start = if infinite { n } else { n - 1 }
  }
  let limit = offset + viewport
  let end = if !infinite {
    start.max(self.last_start_before(limit))
  } else {
    let mut latest = -1
    let cycle = self.cycle_extent()
    if cycle > 0.0 {
      for c in 0..<=2 {
        let found = self.last_start_before(limit - c.to_double() * cycle)
        if found >= 0 {
          latest = c * n + found
        }
      }
    }
    start.max(latest).min(start + n - 1)
  }
  let w : VirtualWindow = {
    start,
    end,
    visible_start: start,
    visible_end: end,
  }
  buffer_virtual_window(w, n, buffer, infinite)
  w
}

///|
fn VirtualLayout::column_cycle_extent(self : VirtualLayout) -> Double {
  let count = if self.is_grid { self.column_count } else { 1 }
  if !self.is_grid || self.column_starts.length() < count + 1 {
    return 0.0
  }
  self.column_starts[count] - self.column_starts[0] + self.column_gap
}

///|
fn VirtualLayout::column_start(self : VirtualLayout, col : Int32) -> Double {
  let count = if self.is_grid { self.column_count } else { 1 }
  let wrapped = self.wrap_column(col)
  if wrapped < 0 || wrapped >= self.column_starts.length() {
    return 0.0
  }
  let cycle = (col - wrapped) / count
  cycle.to_double() * self.column_cycle_extent() + self.column_starts[wrapped]
}

///|
fn VirtualLayout::column_window(
  self : VirtualLayout,
  offset : Double,
  viewport : Double,
  buffer : Int32,
  infinite : Bool,
) -> VirtualWindow {
  let count = if self.is_grid { self.column_count } else { 1 }
  let w : VirtualWindow = {
    start: 0,
    end: count - 1,
    visible_start: 0,
    visible_end: count - 1,
  }
  if !self.is_grid || self.column_starts.length() < count + 1 {
    return w
  }
  let col_end = fn(c : Int32) -> Double {
    if c < count - 1 {
      self.column_starts[c + 1] - self.column_gap
    } else {
      self.column_starts[count]
    }
  }
  let cycle = if infinite { self.column_cycle_extent() } else { 0.0 }
  if cycle <= 0.0 {
    let mut start = 0
    while start < count - 1 && col_end(start) <= offset {
      start += 1
    }
    let mut end = start
    while end < count - 1 && self.column_starts[end + 1] < offset + viewport {
      end += 1
    }
    w.visible_start = start
    w.visible_end = end
    buffer_virtual_window(w, count, buffer, false)
    return w
  }
  let k = ((offset - self.column_starts[0]) / cycle).floor().to_int()
  let local_off = offset - k.to_double() * cycle
  let mut start = 0
  while start < count && col_end(start) <= local_off {
    start += 1
  }
  start += k * count
  let mut end = start
  while end < start + count - 1 &&
        self.column_start(end + 1) < offset + viewport {
    end += 1
  }
  w.visible_start = start
  w.visible_end = end
  buffer_virtual_window(w, count, buffer, true)
  w
}

///|
/// Normalize a scroll offset into virtual window space, matching
/// `ScrollVirtualizer::constrain`. For `infinite = true`, wraps into `[0, content_size)`.
fn normalize_virtual_offset(
  offset : Double,
  content_size : Double,
  infinite : Bool,
) -> Double {
  if !offset.is_finite() || !content_size.is_finite() || content_size <= 0.0 {
    return 0.0
  }
  if !infinite {
    return -offset
  }
  let neg = -offset
  let m = (neg / content_size).floor()
  let wrapped = neg - m * content_size
  if wrapped >= content_size || wrapped < 0.0 {
    0.0
  } else {
    wrapped
  }
}
