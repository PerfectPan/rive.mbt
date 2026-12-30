///|
fn number_value(value : @rive.RivValue) -> Double? {
  match value {
    Uint(v) => Some(v.to_double())
    Float32(v) => Some(v)
    Flag(v) => Some(if v { 1.0 } else { 0.0 })
    _ => None
  }
}

///|
fn board_starts(objects : Array[@rive.RivObject]) -> Array[Int32] {
  [
    for i, obj in objects if obj.kind == 1 => i
  ]
}

///|
fn board_bounds(
  starts : Array[Int32],
  index : Int32,
  total : Int32,
) -> (Int32, Int32) {
  let stop = if index + 1 < starts.length() { starts[index + 1] } else { total }
  (starts[index], stop)
}

///|
fn nested_cycles(boards : Int32, edges : Array[Array[Int32]]) -> Unit raise {
  let state = Array::makei(boards, fn(_) { 0 })
  for start in 0..<boards {
    if state[start] != 0 {
      continue
    }
    let nodes : Array[Int32] = [start]
    let positions : Array[Int32] = [0]
    state[start] = 1
    while nodes.length() > 0 {
      let top = nodes.length() - 1
      let at = nodes[top]
      let pos = positions[top]
      if pos < edges[at].length() {
        positions[top] = pos + 1
        let target = edges[at][pos]
        if state[target] == 1 {
          fail("nested artboard cycle")
        }
        if state[target] == 0 {
          state[target] = 1
          nodes.push(target)
          positions.push(0)
        }
      } else {
        state[at] = 2
        ignore(nodes.pop())
        ignore(positions.pop())
      }
    }
  }
}

///|
fn nested_measure(
  board : Int32,
  edges : Array[Array[Int32]],
  depth_memo : Array[Int32],
  count_memo : Array[Int32],
  level : Int32,
) -> (Int32, Int32) raise {
  guard level <= 8 else { fail("nested artboard depth limit exceeded") }
  if depth_memo[board] >= 0 {
    let depth = depth_memo[board]
    guard level + depth <= 8 else {
      fail("nested artboard depth limit exceeded")
    }
    return (depth, count_memo[board])
  }
  let mut depth = 0
  let mut count = 0
  for target in edges[board] {
    guard level < 8 else { fail("nested artboard depth limit exceeded") }
    let (child_depth, child_count) = nested_measure(
      target,
      edges,
      depth_memo,
      count_memo,
      level + 1,
    )
    depth = if child_depth + 1 > depth { child_depth + 1 } else { depth }
    count += 1 + child_count
    count = if count > 128 { 129 } else { count }
  }
  guard level + depth <= 8 else { fail("nested artboard depth limit exceeded") }
  guard count <= 128 else { fail("nested artboard instance limit exceeded") }
  depth_memo[board] = depth
  count_memo[board] = count
  (depth, count)
}

///|
/// Why: every artboard is checked before any instance is expanded. Missing or
/// unsupported nested semantics, cycles and expansion budgets reject the whole
/// file even when the bad board is not selected.
fn check_nested_graph(
  objects : Array[@rive.RivObject],
  clips : Array[@rive.Clip],
  host_edges : Array[Array[Int32]],
  parent_boards : Array[Bool],
  predecessor : Array[Int32],
  board : Int32,
  reachable : Array[Bool],
) -> Unit raise {
  let starts = board_starts(objects)
  let boards = starts.length()
  guard host_edges.length() == boards else { fail("invalid nested graph") }
  let bounds : Array[(Int32, Int32)] = Array::makei(boards, fn(i) {
    board_bounds(starts, i, objects.length())
  })
  let clip_counts = Array::makei(boards, fn(_) { 0 })
  for c in clips {
    if c.artboard >= 0 && c.artboard < boards {
      clip_counts[c.artboard] += 1
    }
  }
  let has_machine = Array::makei(boards, fn(_) { false })
  for bi, bound in bounds {
    let (start, stop) = bound
    for j = start; j < stop; j = j + 1 {
      if objects[j].kind == 53 {
        has_machine[bi] = true
      }
    }
  }
  for c in clips {
    if c.artboard >= 0 && c.artboard < boards {
      let (start, stop) = bounds[c.artboard]
      for t in c.tracks {
        if t.target >= 0 && t.target < stop - start {
          let kind = objects[start + t.target].kind
          if kind == 92 {
            guard t.property >= 13 && t.property <= 18 else {
              fail(
                dependency_board_message(
                  predecessor,
                  board,
                  reachable,
                  c.artboard,
                  "unsupported animated property \{t.property} on component \{t.target}",
                ),
              )
            }
          } else if kind == 96 {
            fail(
              dependency_board_message(
                predecessor,
                board,
                reachable,
                c.artboard,
                "unsupported animated property \{t.property} on component \{t.target}",
              ),
            )
          }
        }
      }
    }
  }
  for bi, bound in bounds {
    let (start, stop) = bound
    let is_parent = bi < parent_boards.length() && parent_boards[bi]
    fn board_error(message : String) -> String {
      dependency_board_message(predecessor, board, reachable, bi, message)
    }
    let hosts : Map[Int32, Int32] = Map([])
    let animated : Map[Int32, Bool] = Map([])
    let mut in_animations = false
    for j = start; j < stop; j = j + 1 {
      let obj = objects[j]
      let component = j - start
      if obj.kind is (31 | 53) {
        in_animations = true
      } else if obj.kind == 92 {
        guard !in_animations else {
          fail(board_error("misplaced nested artboard"))
        }
        let parent = match obj.get(5) {
          None => 0
          Some(@rive.Uint(v)) if v <= 8192U => v.reinterpret_as_int()
          _ => fail(board_error("unsupported nested parent"))
        }
        guard parent >= 0 &&
          parent < stop - start &&
          (
            objects[start + parent].kind is (1 | 2 | 3) ||
            (is_parent && objects[start + parent].kind == 147)
          ) else {
          fail(board_error("unsupported nested parent"))
        }
        let target = match obj.get(197) {
          None => fail(board_error("unassigned nested artboard"))
          Some(@rive.Uint(v)) if v == 0xFFFF_FFFFU =>
            fail(board_error("unassigned nested artboard"))
          Some(@rive.Uint(v)) if v <= 8192U && v.reinterpret_as_int() < boards =>
            v.reinterpret_as_int()
          _ => fail(board_error("invalid nested artboard reference"))
        }
        guard is_parent || !has_machine[target] else {
          fail(board_error("nested state machine is unsupported"))
        }
        match obj.get(23) {
          None => ()
          Some(@rive.Uint(v)) if v == 3U => ()
          _ => fail(board_error("unsupported nested blend mode"))
        }
        hosts[component] = target
      }
    }
    let mut animation_started = false
    for j = start; j < stop; j = j + 1 {
      let obj = objects[j]
      if obj.kind is (31 | 53) {
        animation_started = true
      } else if obj.kind == 96 {
        guard !animation_started else {
          fail(board_error("misplaced nested animation"))
        }
        let parent = match obj.get(5) {
          Some(@rive.Uint(v)) if v <= 8192U => v.reinterpret_as_int()
          _ => fail(board_error("nested animation has no host"))
        }
        guard hosts.contains(parent) else {
          fail(board_error("nested animation has no host"))
        }
        guard !animated.get_or_default(parent, false) else {
          fail(board_error("multiple nested animations"))
        }
        animated[parent] = true
        let target = hosts.get(parent).unwrap()
        let animation = match obj.get(198) {
          Some(@rive.Uint(v)) if v <= 2147483647U => v.reinterpret_as_int()
          _ => fail(board_error("invalid nested animation"))
        }
        guard animation >= 0 && animation < clip_counts[target] else {
          fail(board_error("invalid nested animation"))
        }
        let speed = match obj.get(199) {
          None => 1.0
          Some(value) =>
            if number_value(value) is Some(v) {
              v
            } else {
              fail(board_error("invalid nested speed"))
            }
        }
        guard speed.is_finite() else {
          fail(board_error("invalid nested speed"))
        }
        let mix = match obj.get(200) {
          None => 1.0
          Some(value) =>
            if number_value(value) is Some(v) {
              v
            } else {
              fail(board_error("unsupported nested mix"))
            }
        }
        guard mix == 1.0 else { fail(board_error("unsupported nested mix")) }
        match obj.get(201) {
          None => ()
          Some(@rive.Flag(_)) => ()
          Some(@rive.Uint(v)) if v == 0U || v == 1U => ()
          Some(@rive.Float32(v)) if v == 0.0 || v == 1.0 => ()
          _ => fail(board_error("invalid nested playing flag"))
        }
      }
    }
  }
  nested_cycles(boards, host_edges)
  let depth_memo = Array::makei(boards, fn(_) { -1 })
  let count_memo = Array::makei(boards, fn(_) { -1 })
  for bi in 0..<boards {
    ignore(nested_measure(bi, host_edges, depth_memo, count_memo, 0))
  }
}

///|
/// Why: keep host extraction in authored record order with multiplicity for
/// nested instance budgets; reachability visits this adjacency directly and
/// first occurrence per target gives a deterministic original-index path.
fn nested_host_edges(
  objects : Array[@rive.RivObject],
  starts : Array[Int32],
) -> Array[Array[Int32]] {
  let boards = starts.length()
  Array::makei(boards, fn(bi) {
    let (start, stop) = board_bounds(starts, bi, objects.length())
    let mut comp_stop = stop
    for j = start + 1; j < stop; j = j + 1 {
      if objects[j].kind is (31 | 53) {
        comp_stop = j
        break
      }
    }
    let targets : Array[Int32] = []
    for j = start + 1; j < comp_stop; j = j + 1 {
      let obj = objects[j]
      if obj.kind == 92 {
        match obj.get(197) {
          Some(@rive.Uint(v)) if v <= 8192U && v.reinterpret_as_int() < boards =>
            targets.push(v.reinterpret_as_int())
          _ => ()
        }
      }
    }
    targets
  })
}

///|
fn board_reachability(
  adjacency : Array[Array[Int32]],
  root : Int32,
) -> (Array[Bool], Array[Int32]) {
  let boards = adjacency.length()
  let seen = Array::makei(boards, fn(_) { false })
  let predecessor = Array::makei(boards, fn(_) { -1 })
  if root >= 0 && root < boards {
    seen[root] = true
    let queue : Array[Int32] = [root]
    let mut head = 0
    while head < queue.length() {
      let at = queue[head]
      head += 1
      for target in adjacency[at] {
        if !seen[target] {
          seen[target] = true
          predecessor[target] = at
          queue.push(target)
        }
      }
    }
  }
  (seen, predecessor)
}

///|
fn board_path(
  predecessor : Array[Int32],
  root : Int32,
  target : Int32,
) -> Array[Int32] {
  if target < 0 || target >= predecessor.length() {
    return []
  }
  let chain : Array[Int32] = []
  let mut at = target
  let mut steps = 0
  while at >= 0 && steps <= predecessor.length() {
    chain.push(at)
    if at == root {
      break
    }
    at = predecessor[at]
    steps += 1
  }
  if chain.is_empty() || chain[chain.length() - 1] != root {
    return []
  }
  let out : Array[Int32] = []
  for i in 0..<chain.length() {
    out.push(chain[chain.length() - 1 - i])
  }
  out
}

///|
fn board_path_label(path : Array[Int32]) -> String {
  if path.is_empty() {
    return "artboard"
  }
  let mut label = "artboard " + path[0].to_string()
  for i in 1..<path.length() {
    label = label + " -> " + path[i].to_string()
  }
  label
}

///|
fn board_path_message(path : Array[Int32], message : String) -> String {
  if path.is_empty() {
    message
  } else {
    board_path_label(path) + ": " + message
  }
}

///|
fn dependency_board_message(
  predecessor : Array[Int32],
  board : Int32,
  reachable : Array[Bool],
  bi : Int32,
  message : String,
) -> String {
  if bi >= 0 && bi != board && bi < reachable.length() && reachable[bi] {
    board_path_message(board_path(predecessor, board, bi), message)
  } else {
    message
  }
}

///|
fn board_index_for_object(
  starts : Array[Int32],
  total : Int32,
  index : Int32,
) -> Int32 {
  for bi, start in starts {
    let (_, stop) = board_bounds(starts, bi, total)
    if index >= start && index < stop {
      return bi
    }
  }
  -1
}

///|
fn board_index_for_kind(
  objects : Array[@rive.RivObject],
  starts : Array[Int32],
  kind : Int32,
) -> Int32 {
  for bi in 0..<starts.length() {
    let (start, stop) = board_bounds(starts, bi, objects.length())
    for j = start; j < stop; j = j + 1 {
      if objects[j].kind == kind {
        return bi
      }
    }
  }
  -1
}

///|
fn board_message(
  predecessor : Array[Int32],
  root : Int32,
  bi : Int32,
  dependency : Bool,
  message : String,
) -> String {
  if dependency {
    board_path_label(board_path(predecessor, root, bi)) + ": " + message
  } else {
    message
  }
}

///|
/// Why: nested catches must retain the authored reason without source
/// locations from the throwing site.
fn failure_reason(text : String) -> String {
  match text.split_once(" FAILED: ") {
    Some((_, reason)) => reason.to_owned()
    None => text
  }
}
