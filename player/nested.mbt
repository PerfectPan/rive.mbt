///|
/// Maximum nesting depth, hard expanded instance cap, and linear expansion
/// multiplier enforced before allocation. Legitimate wide layout grids with
/// many declared nested components stay under the hard cap, while small-file
/// exponential DAG bombs (e.g. 10-layer binary DAG: 18 edges -> 1022 instances)
/// are rejected by `max(BASE, reachable_decl_edges * RATIO)`.
const MAX_NESTED_DEPTH : Int32 = 16

///|
const MAX_NESTED_INSTANCES_BASE : Int32 = 256

///|
const MAX_NESTED_INSTANCES_HARD : Int32 = 4096

///|
const MAX_NESTED_EXPANSION_RATIO : Int32 = 32

///|
priv enum NestedAnimKind {
  StateMachine
  Simple
  Remap
}

///|
priv struct NestedInputSpec {
  id : Int32
  kind : Int32
  input_id : Int32
  prop : Int32
}

///|
priv struct NestedAnimSpec {
  id : Int32
  kind : NestedAnimKind
  animation_id : Int32
  inputs : Array[NestedInputSpec]
}

///|
priv struct NestedSpec {
  id : Int32
  artboard_id : Int32
  origin_override : Int32
  data_bind_path : Array[Int32]
  animations : Array[NestedAnimSpec]
}

///|
priv struct NestedMachineState {
  machine : Machine
  cursors : Array[Cursor]
  values : Array[Double]
  vm_listener_consumed : Map[(Int32, Int32), UInt64]
  synced_inputs : Map[Int32, Double]
}

///|
priv struct NestedSimpleState {
  clip_index : Int32
  mut time : Double
  mut direction : Int32
  mut initialized : Bool
  clock : ClipClock
}

///|
priv enum NestedAnimRuntime {
  Machine(NestedMachineState)
  Simple(NestedSimpleState)
  Remap(Int32)
  Inactive
}

///|
priv struct NestedAnimState {
  spec : NestedAnimSpec
  runtime : NestedAnimRuntime
}

///|
priv struct NestedInstance {
  spec : NestedSpec
  name : String
  board : Board
  frame : Frame
  pointer_state : PointerState
  nested : Array[NestedInstance]
  nested_by_id : Map[Int32, Int32]
  lists : Array[ComponentListState]
  lists_by_id : Map[Int32, Int32]
  animations : Array[NestedAnimState]
  scrolls : Array[ScrollState]
  scroll_bars : Array[ScrollBarState]
  text_inputs : Map[Int32, TextInputState]
  joystick_overrides : Map[Int32, (Double, Double)]
  host_vm_spec : NestedHostVmSpec?
  data_bind_path_relative : Bool
  mut local_active_vm : NestedVmRuntime?
  local_global_vms : Array[NestedVmRuntime]
  held_vms : Map[Int32, HeldVms]
  mut vm_inst_id : Int32
  list_row_key : Int32
  /// A bound instance runs the selected board's first machine even if the
  /// same board was already present as a static child.
  bound : Bool
  applied_once : Set[Int32]
  bind_sync : Map[Int32, BindSync]
  mut cumulated_seconds : Double
  focus_scope_id : Int32
  focus : FocusManager
  /// Why: freshly created virtualized rows have not run a layout pass when
  /// same-frame focus reveal queries their bounds, whereas rows taking a
  /// recycled pool slot already had solved bounds. Clearing this until end of
  /// first frame matches upstream timing without reusing dirty row instances.
  mut layout_ready : Bool
  layout_anim : LayoutAnimState
  text_styles : TextStyles
}

///|
fn extract_nested(
  objects : Array[@rive.RivObject],
  children : Array[Array[Int32]],
  nested_paths : Map[Int32, Array[Int32]],
  nested_vms : Map[Int32, NestedHostVmSpec],
  bindings : Array[ComponentBindSpec],
  warnings : Set[String],
) -> (Array[NestedSpec], Array[NestedSpec]) {
  let specs : Array[NestedSpec] = []
  let swaps : Array[NestedSpec] = []
  let artboard_bound : Set[Int32] = Set([])
  for bind in bindings {
    if bind.property == 197 && bind.writes_target() {
      artboard_bound.insert(bind.target)
    }
  }
  for id in 1..<objects.length() {
    let obj = objects[id]
    if !is_nested_host_kind(obj.kind) {
      continue
    }
    let data_bind_path = match nested_paths.get(id) {
      Some(p) => p
      None => prop_path_bytes(obj, 582)
    }
    if nested_vms.get(id) is Some(hs) && hs.extra_standard {
      warnings.insert("ViewModelInstance")
    }
    let bound = artboard_bound.contains(id)
    if number(obj.props.get(1014), 0) != 0 {
      let (has_local_active, extra_standard) = match nested_vms.get(id) {
        Some(hs) => (hs.active is Some(_), hs.extra_standard)
        None => (false, false)
      }
      // Why: a bound host can create the target's default model on demand.
      if extra_standard || !(bound || has_local_active) {
        warnings.insert("StatefulNestedArtboard")
      }
    }
    let blend = int_field(obj, 23, 3)
    if blend != 3 {
      warnings.insert("NestedBlendMode")
    }
    let unassigned = !obj.props.contains(197) ||
      obj.props.get(197) is Some(@rive.Uint(EMPTY_ARTBOARD))
    let artboard_id = int_field(obj, 197, -1)
    let mut origin_override = -1
    let animations : Array[NestedAnimSpec] = []
    for child_id in children[id] {
      let child = objects[child_id]
      match child.kind {
        1039 => if origin_override < 0 { origin_override = child_id }
        95 => {
          let inputs : Array[NestedInputSpec] = []
          for sub_id in children[child_id] {
            let sub = objects[sub_id]
            match sub.kind {
              123 =>
                inputs.push({
                  id: sub_id,
                  kind: 123,
                  input_id: int_field(sub, 237, -1),
                  prop: 238,
                })
              124 =>
                inputs.push({
                  id: sub_id,
                  kind: 124,
                  input_id: int_field(sub, 237, -1),
                  prop: 239,
                })
              122 =>
                inputs.push({
                  id: sub_id,
                  kind: 122,
                  input_id: int_field(sub, 237, -1),
                  prop: 401,
                })
              _ => ()
            }
          }
          animations.push({
            id: child_id,
            kind: StateMachine,
            animation_id: int_field(child, 198, -1),
            inputs,
          })
        }
        96 =>
          animations.push({
            id: child_id,
            kind: Simple,
            animation_id: int_field(child, 198, -1),
            inputs: [],
          })
        98 =>
          animations.push({
            id: child_id,
            kind: Remap,
            animation_id: int_field(child, 198, -1),
            inputs: [],
          })
        _ => ()
      }
    }
    let spec : NestedSpec = {
      id,
      artboard_id,
      origin_override,
      data_bind_path,
      animations,
    }
    if bound {
      swaps.push(spec)
    }
    if !unassigned {
      specs.push(spec)
    }
  }
  (specs, swaps)
}

///|
/// Isolate explicit out-of-range NestedArtboard references (`artboard_id >= count`)
/// before graph traversal or any board-array read, matching BackboardImporter's
/// skip-when-missing lookup without fabricating content or mapping to board 0.
/// Unassigned slots have no edge and were excluded during extraction.
fn filter_missing_nested_refs(
  boards : Array[Board],
  extra_warnings : Array[Array[String]],
) -> Unit {
  let count = boards.length()
  for i in 0..<count {
    let nested = boards[i].nested
    if nested.is_empty() {
      continue
    }
    let valid : Array[NestedSpec] = []
    let mut missing = false
    for spec in nested {
      if spec.artboard_id < 0 || spec.artboard_id >= count {
        missing = true
      } else {
        valid.push(spec)
      }
    }
    if missing {
      extra_warnings[i].push("NestedArtboardMissing")
      boards[i] = { ..boards[i], nested: valid, }
    }
  }
}

///|
/// Validate nested artboard references across all artboards in a movie before
/// allocating any runtime instances. Isolates missing artboard indices and
/// self-loops and mutual cycles by pruning edges inside each strongly
/// connected component (with a warning) while keeping non-cyclic references
/// intact, and enforces depth and total expanded instance count limits.
fn validate_nesting(
  boards : Array[Board],
) -> (Array[Bool], Array[Array[String]]) raise {
  let count = boards.length()
  let extra_warnings : Array[Array[String]] = Array::makei(count, fn(_) { [] })
  filter_missing_nested_refs(boards, extra_warnings)
  for i in 0..<count {
    for spec in boards[i].nested {
      let target = spec.artboard_id
      guard target >= 0 && target < count else {
        fail("nested artboard reference out of range")
      }
    }
  }
  // Tarjan's SCC over artboard reference graph: an edge (u -> v) lies on a
  // cycle (self-loop or mutual cycle) iff u and v belong to the same SCC.
  let disc : Array[Int32] = Array::make(count, -1)
  let low : Array[Int32] = Array::make(count, 0)
  let on_stack : Array[Bool] = Array::make(count, false)
  let stack : Array[Int32] = []
  let scc : Array[Int32] = Array::make(count, -1)
  let next_disc : Ref[Int32] = Ref(0)
  let next_scc : Ref[Int32] = Ref(0)
  fn strongconnect(v : Int32) -> Unit {
    let idx = next_disc.val
    next_disc.val += 1
    disc[v] = idx
    low[v] = idx
    stack.push(v)
    on_stack[v] = true
    for spec in boards[v].nested {
      let w = spec.artboard_id
      if disc[w] < 0 {
        strongconnect(w)
        if low[w] < low[v] {
          low[v] = low[w]
        }
      } else if on_stack[w] {
        if disc[w] < low[v] {
          low[v] = disc[w]
        }
      }
    }
    if low[v] == disc[v] {
      let cid = next_scc.val
      next_scc.val += 1
      while true {
        guard stack.pop() is Some(w) else { break }
        on_stack[w] = false
        scc[w] = cid
        if w == v {
          break
        }
      }
    }
  }
  for i in 0..<count {
    if disc[i] < 0 {
      strongconnect(i)
    }
  }
  for i in 0..<count {
    let kept : Array[NestedSpec] = []
    let mut pruned = false
    for spec in boards[i].nested {
      if scc[i] == scc[spec.artboard_id] {
        pruned = true
      } else {
        kept.push(spec)
      }
    }
    if pruned {
      extra_warnings[i].push("NestedArtboardCycle")
      boards[i] = { ..boards[i], nested: kept, }
    }
  }

  let visiting : Array[Bool] = Array::make(count, false)
  let memo : Array[(Int32, Int32)?] = Array::make(count, None)
  let animated : Array[Bool?] = Array::make(count, None)
  fn dfs(board_idx : Int32, depth : Int32) -> (Int32, Int32) raise {
    guard depth <= MAX_NESTED_DEPTH else {
      fail("nested artboard depth limit exceeded")
    }
    guard !visiting[board_idx] else { fail("nested artboard cycle detected") }
    if memo[board_idx] is Some((cached_total, cached_height)) {
      guard depth + cached_height <= MAX_NESTED_DEPTH else {
        fail("nested artboard depth limit exceeded")
      }
      return (cached_total, cached_height)
    }
    visiting[board_idx] = true
    let mut total = 0
    let mut height = 0
    for spec in boards[board_idx].nested {
      let target = spec.artboard_id
      guard target >= 0 && target < count else {
        fail("nested artboard reference out of range")
      }
      guard !visiting[target] else { fail("nested artboard cycle detected") }
      let (sub_total, sub_height) = dfs(target, depth + 1)
      let branch_height = 1 + sub_height
      if branch_height > height {
        height = branch_height
      }
      guard depth + height <= MAX_NESTED_DEPTH else {
        fail("nested artboard depth limit exceeded")
      }
      guard sub_total < MAX_NESTED_INSTANCES_HARD &&
        total <= MAX_NESTED_INSTANCES_HARD - 1 - sub_total else {
        fail("nested artboard instance limit exceeded")
      }
      total += 1 + sub_total
    }
    visiting[board_idx] = false
    memo[board_idx] = Some((total, height))
    (total, height)
  }
  fn count_reachable_decl_edges(root : Int32) -> Int32 {
    let seen : Array[Bool] = Array::make(count, false)
    let stack : Array[Int32] = [root]
    seen[root] = true
    let mut edges = 0
    while !stack.is_empty() {
      let cur = stack.unsafe_pop()
      let nested_list = boards[cur].nested
      edges += nested_list.length()
      for spec in nested_list {
        let target = spec.artboard_id
        if target >= 0 && target < count && !seen[target] {
          seen[target] = true
          stack.push(target)
        }
      }
    }
    edges
  }
  for i in 0..<count {
    let (total, _) = dfs(i, 0)
    if total > MAX_NESTED_INSTANCES_BASE {
      let decl_edges = count_reachable_decl_edges(i)
      let linear_cap = if decl_edges >
        MAX_NESTED_INSTANCES_HARD / MAX_NESTED_EXPANSION_RATIO {
        MAX_NESTED_INSTANCES_HARD
      } else {
        (decl_edges * MAX_NESTED_EXPANSION_RATIO).max(MAX_NESTED_INSTANCES_BASE)
      }
      guard total <= linear_cap else {
        fail("nested artboard instance limit exceeded")
      }
    }
  }
  for i in 0..<count {
    let host = boards[i]
    for spec in host.nested {
      let target_board = boards[spec.artboard_id]
      for anim in spec.animations {
        match anim.kind {
          StateMachine =>
            match target_board.machines.get(anim.animation_id) {
              Some(m) if m.unsupported == "" =>
                for inp in anim.inputs {
                  match m.inputs.get(inp.input_id) {
                    Some(info) =>
                      if inp.kind == 122 {
                        if info.kind != "trigger" {
                          extra_warnings[i].push("NestedTrigger")
                        }
                      } else {
                        let ok = (inp.kind == 123 && info.kind == "boolean") ||
                          (inp.kind == 124 && info.kind == "number")
                        if !ok {
                          extra_warnings[i].push("NestedInput")
                        }
                      }
                    None =>
                      if inp.kind == 122 {
                        extra_warnings[i].push("NestedTrigger")
                      } else {
                        extra_warnings[i].push("NestedInput")
                      }
                  }
                }
              Some(m) => extra_warnings[i].push(m.unsupported)
              None => extra_warnings[i].push("NestedStateMachine")
            }
          Simple | Remap =>
            if target_board.clips.get(anim.animation_id) is None {
              extra_warnings[i].push("NestedAnimation")
            }
        }
      }
    }
  }
  fn check_animated(board_idx : Int32) -> Bool {
    if animated[board_idx] is Some(v) {
      return v
    }
    let board = boards[board_idx]
    // Why: an unassigned slot can start a child machine after selection.
    let mut has_anim = !board.swaps.is_empty()
    for spec in board.nested {
      let target_board = boards[spec.artboard_id]
      for anim in spec.animations {
        match anim.kind {
          StateMachine =>
            if target_board.machines.get(anim.animation_id) is Some(m) &&
              m.unsupported == "" {
              has_anim = true
            }
          Simple =>
            if target_board.clips.get(anim.animation_id) is Some(_) &&
              number(board.frame.objects[anim.id].props.get(201), 0) != 0 {
              has_anim = true
            }
          Remap => ()
        }
      }
      if check_animated(spec.artboard_id) {
        has_anim = true
      }
    }
    animated[board_idx] = Some(has_anim)
    has_anim
  }
  (Array::makei(count, fn(i) { check_animated(i) }), extra_warnings)
}

///|
fn make_nested_instance(
  spec : NestedSpec,
  name : String,
  target_board : Board,
  children : Array[NestedInstance],
  children_by_id : Map[Int32, Int32],
  focus : FocusManager,
  focus_scope_id : Int32,
  host_vm_spec~ : NestedHostVmSpec? = None,
  data_bind_path_relative~ : Bool = false,
  vm_inst_id~ : Int32 = -1,
  list_row_key~ : Int32 = -1,
  bound~ : Bool = false,
  text_styles~ : TextStyles = empty_text_styles(),
) -> NestedInstance {
  let frame : Frame = {
    ..target_board.frame,
    pose: {},
    text_overrides: {},
    template_once: Map([]),
    styled_runs: {},
    eases: Map([]),
    triggers: TriggerChanges::new(),
  }
  let (lists, lists_by_id) = build_component_list_states(target_board)
  let animations : Array[NestedAnimState] = []
  for anim_spec in spec.animations {
    let runtime = match anim_spec.kind {
      StateMachine =>
        match target_board.machines.get(anim_spec.animation_id) {
          Some(m) if m.unsupported == "" => {
            // Every layer of the state machine instance shares the interpolators
            // of its bindables.
            let eases : Map[(Int32, Int32, Int32, Int32), EaseSite] = Map([])
            Machine({
              machine: m,
              cursors: m.layers.map(layer => {
                Cursor::new(layer, focus~, scope=focus_scope_id, eases~)
              }),
              values: m.inputs.map(input => input.initial),
              vm_listener_consumed: Map([]),
              synced_inputs: Map([]),
            })
          }
          _ => Inactive
        }
      Simple =>
        if target_board.clips.get(anim_spec.animation_id) is Some(_) {
          Simple({
            clip_index: anim_spec.animation_id,
            time: 0.0,
            direction: 1,
            initialized: false,
            clock: ClipClock::new(),
          })
        } else {
          Inactive
        }
      Remap =>
        if target_board.clips.get(anim_spec.animation_id) is Some(_) {
          Remap(anim_spec.animation_id)
        } else {
          Inactive
        }
    }
    animations.push({ spec: anim_spec, runtime, })
  }
  {
    spec,
    name,
    board: target_board,
    frame,
    pointer_state: PointerState::new(),
    nested: children,
    nested_by_id: children_by_id,
    lists,
    lists_by_id,
    animations,
    scrolls: build_scroll_states(target_board),
    scroll_bars: build_scroll_bar_states(target_board),
    text_inputs: build_text_input_states(frame),
    joystick_overrides: Map([]),
    host_vm_spec,
    data_bind_path_relative,
    local_active_vm: None,
    local_global_vms: [],
    held_vms: Map([]),
    vm_inst_id,
    list_row_key,
    bound,
    applied_once: Set([]),
    bind_sync: Map([]),
    cumulated_seconds: 0.0,
    focus_scope_id,
    focus,
    layout_ready: true,
    layout_anim: LayoutAnimState::new(),
    text_styles,
  }
}

///|
/// Why: list rows and bound artboards can exhaust the budget partway
/// through a subtree. Neither the reservation nor any scope can leak on failure.
fn mount_subtree(
  boards : Array[Board],
  target_board : Board,
  depth : Int32,
  budget : Ref[Int32],
  focus : FocusManager,
  next_scope : Ref[Int32],
  ancestors~ : Array[Int32] = [],
) -> (Int32, Array[NestedInstance], Map[Int32, Int32])? {
  if depth >= MAX_NESTED_DEPTH || budget.val >= MAX_NESTED_INSTANCES_HARD {
    return None
  }
  let saved_budget = budget.val
  let saved_scope = next_scope.val
  budget.val += 1
  let focus_scope_id = next_scope.val
  next_scope.val += 1
  let (children, children_by_id) = build_nested_instances(
    boards,
    target_board,
    depth + 1,
    budget,
    focus,
    next_scope,
    ancestors~,
  ) catch {
    _ => {
      budget.val = saved_budget
      next_scope.val = saved_scope
      return None
    }
  }
  Some((focus_scope_id, children, children_by_id))
}

///|
fn build_nested_instances(
  boards : Array[Board],
  host_board : Board,
  depth : Int32,
  budget : Ref[Int32],
  focus : FocusManager,
  next_scope : Ref[Int32],
  ancestors~ : Array[Int32] = [],
) -> (Array[NestedInstance], Map[Int32, Int32]) raise {
  let instances : Array[NestedInstance] = []
  let by_id : Map[Int32, Int32] = Map([])
  for spec in host_board.nested {
    guard depth < MAX_NESTED_DEPTH else {
      fail("nested artboard depth limit exceeded")
    }
    guard budget.val < MAX_NESTED_INSTANCES_HARD else {
      fail("nested artboard instance limit exceeded")
    }
    budget.val += 1
    let focus_scope_id = next_scope.val
    next_scope.val += 1
    guard boards.get(spec.artboard_id) is Some(target_board) else {
      fail("nested artboard reference out of range")
    }
    let chain : Array[Int32] = ancestors.copy()
    chain.push(spec.artboard_id)
    let (children, children_by_id) = build_nested_instances(
      boards,
      target_board,
      depth + 1,
      budget,
      focus,
      next_scope,
      ancestors=chain,
    )
    let idx = instances.length()
    instances.push(
      make_nested_instance(
        spec,
        text(host_board.frame.objects[spec.id], 4),
        target_board,
        children,
        children_by_id,
        focus,
        focus_scope_id,
        host_vm_spec=host_board.nested_vms.get(spec.id),
        data_bind_path_relative=host_board.nested_path_relative.contains(
          spec.id,
        ),
        text_styles=TextStyles::new(boards, ancestors=chain, board=target_board),
      ),
    )
    by_id[spec.id] = idx
  }
  (instances, by_id)
}

///|
fn positive_mod(value : Double, range : Double) -> Double {
  if range <= 0.0 {
    return 0.0
  }
  let m = value % range
  if m < 0.0 {
    m + range
  } else {
    m
  }
}

///|
fn clip_start_seconds(clip : @rive.Clip) -> Double {
  clip.start_frame.to_double() / clip.fps.to_double()
}

///|
fn clip_end_seconds(clip : @rive.Clip) -> Double {
  clip.end_frame.to_double() / clip.fps.to_double()
}

///|
fn global_to_local_seconds(clip : @rive.Clip, seconds : Double) -> Double {
  let start_sec = clip_start_seconds(clip)
  let end_sec = clip_end_seconds(clip)
  let span = (end_sec - start_sec).abs()
  if span <= 0.0 {
    return start_sec
  }
  match clip.loop_mode {
    1 => positive_mod(seconds, span) + start_sec
    2 => {
      let local_time = positive_mod(seconds, span)
      let turns = (seconds / span).floor().to_int()
      if turns % 2 == 0 {
        local_time + start_sec
      } else {
        end_sec - local_time
      }
    }
    _ => seconds + start_sec
  }
}

///|
fn advance_simple_state(
  state : NestedSimpleState,
  clip : @rive.Clip,
  delta : Double,
) -> Double {
  let fps = clip.fps.to_double()
  let start = clip.start_frame.to_double()
  let end = clip.end_frame.to_double()
  let range = end - start
  let mut frames = if !state.initialized {
    let initial = if clip.speed >= 0.0 { start } else { end }
    state.time = initial / fps
    state.direction = 1
    state.initialized = true
    initial
  } else {
    state.time * fps
  }
  if range <= 0.0 {
    return start
  }
  let step = delta * clip.speed * state.direction.to_double()
  if step != 0.0 {
    state.time += step
    frames = state.time * fps
    let direction = if step < 0.0 { -1 } else { 1 }
    match clip.loop_mode {
      0 =>
        if direction == 1 && frames > end {
          frames = end
        } else if direction == -1 && frames < start {
          frames = start
        }
      1 =>
        if direction == 1 && frames >= end {
          frames = start + (frames - start) % range
        } else if direction == -1 && frames <= start {
          frames = end - (start - frames) % range
        }
      2 => {
        // Closed-form mirror fold matching LinearAnimationInstance::advance's
        // ping-pong reflection loop in O(1) for arbitrarily large time steps.
        let period = range * 2.0
        if direction == 1 && frames >= end {
          let r = (frames - start) % period
          if r == 0.0 {
            frames = start
            state.direction = -state.direction
          } else if r >= range {
            frames = start + (period - r)
            state.direction = -state.direction
          } else {
            frames = start + r
          }
        } else if direction == -1 && frames < start {
          let r = (start - frames) % period
          if r == 0.0 {
            frames = start
          } else if r >= range {
            frames = start + (period - r)
          } else {
            frames = start + r
            state.direction = -state.direction
          }
        }
        frames = frames.clamp(min=start, max=end)
      }
      _ => frames = frames.clamp(min=start, max=end)
    }
    state.time = frames / fps
  }
  if clip.quantize {
    frames.floor()
  } else {
    frames
  }
}

///|
fn sync_nested_inputs(
  parent_frame : Frame,
  spec : NestedAnimSpec,
  sm : NestedMachineState,
) -> Unit {
  for inp in spec.inputs {
    guard sm.machine.inputs.get(inp.input_id) is Some(info) else { continue }
    let matches = (inp.kind == 123 && info.kind == "boolean") ||
      (inp.kind == 124 && info.kind == "number")
    if !matches {
      continue
    }
    let raw = parent_frame.num(inp.id, inp.prop, 0.0)
    let val = if inp.kind == 123 {
      if raw != 0.0 {
        1.0
      } else {
        0.0
      }
    } else {
      raw
    }
    // Only push parent NestedBool/NestedNumber into the child machine on initial
    // mount or when the parent value actually changes, so child-internal pointer
    // or event listeners are not clobbered back on the next tick.
    match sm.synced_inputs.get(inp.id) {
      Some(prev) if prev == val => ()
      _ => {
        sm.values[inp.input_id] = val
        sm.synced_inputs[inp.id] = val
      }
    }
  }
}

///|
fn NestedInstance::effective_vm_context(
  self : NestedInstance,
  store : VmStore,
  parent_ctx : Array[Int32],
) -> Array[Int32] {
  let ctx : Array[Int32] = []
  if self.list_row_key >= 0 {
    if self.vm_inst_id >= 0 {
      ctx.push(self.vm_inst_id)
    }
    for cid in parent_ctx {
      if !ctx.contains(cid) {
        ctx.push(cid)
      }
    }
    return ctx
  }
  if self.borrows_child() {
    if self.local_active_vm is Some(active) && active.inst_id >= 0 {
      ctx.push(active.inst_id)
    }
  } else if !self.spec.data_bind_path.is_empty() {
    let resolved = store.resolve_bind_instance_path(
      parent_ctx,
      self.spec.data_bind_path,
      self.data_bind_path_relative,
    )
    if resolved >= 0 {
      ctx.push(resolved)
    }
  } else if self.board.view_model_id >= 0 {
    let mut parent_has = false
    for cid in parent_ctx {
      if store.get_inst(cid) is Some(ci) && ci.vm_id == self.board.view_model_id {
        parent_has = true
        break
      }
    }
    if !parent_has {
      if self.vm_inst_id < 0 {
        self.vm_inst_id = store.instantiate_default(self.board.view_model_id)
      }
      if self.vm_inst_id >= 0 {
        ctx.push(self.vm_inst_id)
      }
    }
  }
  for g in self.local_global_vms {
    if g.inst_id >= 0 && !ctx.contains(g.inst_id) {
      ctx.push(g.inst_id)
    }
  }
  for cid in parent_ctx {
    if !ctx.contains(cid) {
      ctx.push(cid)
    }
  }
  ctx
}

///|
fn evaluate_nested_machine(
  board : Board,
  frame : Frame,
  sm : NestedMachineState,
  nested : Array[NestedInstance],
  source_path : String,
  tick : Double?,
  scrubbing : Bool,
  store : VmStore,
  vm_context : Array[Int32],
  queue : EventQueue?,
  local_pending : Array[EventRecord],
  bubble_out : Array[EventRecord],
  deferred~ : HostSyncs = [],
) -> Unit {
  if tick is Some(_) && !scrubbing {
    if queue is Some(q) {
      ignore(
        check_vm_listeners(
          board,
          frame,
          sm.machine,
          sm.values,
          nested,
          source_path,
          store,
          vm_context,
          sm.vm_listener_consumed,
          q,
          local_pending,
          bubble_out,
        ),
      )
    }
  }
  evaluate_machine_pose(
    board,
    frame,
    sm.machine,
    sm.cursors,
    sm.values,
    nested,
    source_path,
    scrubbing,
    tick,
    None,
    None,
    None,
    store,
    vm_context,
    queue,
    local_pending,
    bubble_out,
    deferred~,
  )
  if tick is Some(_) {
    if queue is Some(q) && !scrubbing {
      ignore(
        apply_local_events(
          board,
          frame,
          sm.machine,
          sm.values,
          nested,
          source_path,
          store,
          vm_context,
          q,
          local_pending,
          bubble_out,
        ),
      )
    }
    for i, input in sm.machine.inputs {
      if input.kind == "trigger" {
        sm.values[i] = 0.0
      }
    }
  }
}

///|
fn NestedInstance::calculate_local_dt(
  self : NestedInstance,
  parent_frame : Frame,
  dt : Double,
) -> (Double, Bool) {
  let host_speed = parent_frame.num(self.spec.id, 907, 1.0)
  let mult = if host_speed >= 0.0 { host_speed } else { 1.0 }
  let mut local_dt = dt * mult
  let quantize = parent_frame.num(self.spec.id, 908, -1.0)
  if quantize >= 0.0 {
    self.cumulated_seconds += local_dt
    let quantized_seconds = 1.0 / quantize
    if self.cumulated_seconds > quantized_seconds {
      local_dt = (self.cumulated_seconds / quantized_seconds).floor() *
        quantized_seconds
      self.cumulated_seconds -= local_dt
    } else {
      local_dt = 0.0
    }
    if local_dt == 0.0 {
      return (0.0, true)
    }
  }
  (local_dt, false)
}

///|
fn apply_nested_simple(
  board : Board,
  frame : Frame,
  parent_frame : Frame,
  nested : Array[NestedInstance],
  source_path : String,
  spec : NestedAnimSpec,
  simple : NestedSimpleState,
  local_dt : Double,
  queue : EventQueue?,
  local_pending : Array[EventRecord],
  bubble_out : Array[EventRecord],
  store? : VmStore,
  vm_context~ : Array[Int32] = [],
) -> Unit {
  if board.clips.get(simple.clip_index) is Some(clip) {
    let is_playing = parent_frame.num(spec.id, 201, 0.0) != 0.0
    let anim_speed = parent_frame.num(spec.id, 199, 1.0)
    let mix = parent_frame.num(spec.id, 200, 1.0).clamp(min=0.0, max=1.0)
    let delta = if is_playing { local_dt * anim_speed } else { 0.0 }
    if is_playing && local_dt > 0.0 {
      if queue is Some(q) {
        advance_clip_clock_callbacks(
          simple.clock,
          board,
          frame,
          nested,
          source_path,
          simple.clip_index,
          local_dt,
          anim_speed,
          q,
          local_pending,
          bubble_out,
        )
      }
    }
    let at = advance_simple_state(simple, clip, delta)
    if mix > 0.0 {
      frame.apply_clip(
        clip,
        at,
        mix,
        key_binds?=board.clip_key_binds.get(simple.clip_index),
        store?,
        vm_context~,
        eases=Some(
          frame.key_eases(nested_ease_site(spec.id), simple.clip_index),
        ),
      )
    }
  }
}

///|
fn apply_nested_remap(
  board : Board,
  frame : Frame,
  parent_frame : Frame,
  spec : NestedAnimSpec,
  clip_index : Int32,
  store? : VmStore,
  vm_context~ : Array[Int32] = [],
) -> Unit {
  if board.clips.get(clip_index) is Some(clip) {
    let remap_time = parent_frame.num(spec.id, 202, 0.0)
    let mix = parent_frame.num(spec.id, 200, 1.0).clamp(min=0.0, max=1.0)
    if mix > 0.0 {
      let duration_sec = clip.duration_seconds()
      let local_sec = global_to_local_seconds(clip, duration_sec * remap_time)
      let raw_frame = local_sec * clip.fps.to_double()
      let at = if clip.quantize { raw_frame.floor() } else { raw_frame }
      frame.apply_clip(
        clip,
        at,
        mix,
        key_binds?=board.clip_key_binds.get(clip_index),
        store?,
        vm_context~,
        eases=Some(
          frame.key_eases(nested_ease_site(spec.id, remap=true), clip_index),
        ),
      )
    }
  }
}

///|
/// Mirror StateMachineInstance::advanceAndApply's non-NewFrame settle pass:
/// advance nested state machines only when a state transition is ready (such as
/// leaving Entry on frame 0 even when quantization suppressed the NewFrame pass).
fn NestedInstance::settle(
  self : NestedInstance,
  parent_frame : Frame,
  parent_path : String,
  store : VmStore,
  parent_ctx : Array[Int32],
  queue : EventQueue?,
) -> Array[EventRecord] {
  let bubble_out : Array[EventRecord] = []
  if parent_frame.num(self.spec.id, 895, 0.0) != 0.0 {
    return bubble_out
  }
  self.sync_local_vms(parent_frame, store)
  let child_ctx = self.effective_vm_context(store, parent_ctx)
  apply_board_bindings(
    self.board,
    self.frame,
    store,
    child_ctx,
    self.applied_once,
    self.bind_sync,
  )
  sync_text_inputs(self.frame, self.text_inputs)
  let prev_scope = match queue {
    Some(q) => {
      let prev = q.focus.active_scope
      q.focus.active_scope = self.focus_scope_id
      prev
    }
    None => 0
  }
  let my_path = if self.list_row_key >= 0 {
    parent_path
  } else {
    join_source_path(parent_path, nested_path_label(self))
  }
  let local_pending : Array[EventRecord] = []
  let mut active_sm : NestedMachineState? = None
  for anim in self.animations {
    if anim.runtime is Machine(sm) {
      active_sm = Some(sm)
      sync_nested_inputs(parent_frame, anim.spec, sm)
      if machine_can_transition(
          self.board,
          self.frame,
          sm.machine,
          sm.cursors,
          sm.values,
          self.board.clips,
          store,
          child_ctx,
        ) {
        evaluate_nested_machine(
          self.board,
          self.frame,
          sm,
          self.nested,
          my_path,
          Some(0.0),
          false,
          store,
          child_ctx,
          queue,
          local_pending,
          bubble_out,
        )
      }
    }
  }
  let own_collapsed = self.frame.compute_collapsed()
  for child in self.nested {
    if is_collapsed(own_collapsed, child.spec.id) {
      continue
    }
    let child_bubble = child.settle(
      self.frame,
      my_path,
      store,
      child_ctx,
      queue,
    )
    if !child_bubble.is_empty() {
      if active_sm is Some(sm) && queue is Some(q) {
        if notify_event_listeners(
            self.board,
            self.frame,
            sm.machine,
            sm.values,
            self.nested,
            my_path,
            child_bubble,
            child.spec.id,
            store,
            child_ctx,
            q,
            local_pending,
            bubble_out,
          ) {
          ignore(
            apply_local_events(
              self.board,
              self.frame,
              sm.machine,
              sm.values,
              self.nested,
              my_path,
              store,
              child_ctx,
              q,
              local_pending,
              bubble_out,
            ),
          )
        }
      }
    }
  }
  let (sm_opt, sm_vals) = match active_sm {
    Some(sm) => (Some(sm.machine), sm.values)
    None => (None, [])
  }
  settle_component_lists(
    self.board,
    self.frame,
    sm_opt,
    sm_vals,
    self.nested,
    self.lists,
    my_path,
    own_collapsed,
    store,
    child_ctx,
    queue,
    local_pending,
    bubble_out,
  )
  if queue is Some(q) {
    q.focus.active_scope = prev_scope
  }
  if self.board.has_nested_vm_writeback &&
    (!self.nested.is_empty() || !self.lists.is_empty()) {
    ignore(
      flush_nested_local_vm_writebacks_tree(
        self.frame,
        self.nested,
        self.lists,
        store,
        child_ctx,
      ),
    )
  }
  apply_board_bindings(
    self.board,
    self.frame,
    store,
    child_ctx,
    self.applied_once,
    self.bind_sync,
  )
  if !self.board.joysticks.is_empty() {
    apply_board_joysticks(
      self.board,
      self.frame,
      self.nested,
      self.nested_by_id,
      self.scrolls,
      self.scroll_bars,
      self.lists,
      self.lists_by_id,
      store,
      child_ctx,
      self.applied_once,
      self.bind_sync,
      refresh_remaps=true,
    )
    apply_board_bindings(
      self.board,
      self.frame,
      store,
      child_ctx,
      self.applied_once,
      self.bind_sync,
    )
  }
  sync_text_inputs(self.frame, self.text_inputs)
  bubble_out
}

///|
fn NestedInstance::advance(
  self : NestedInstance,
  parent_frame : Frame,
  parent_path : String,
  dt : Double,
  settle : Bool,
  store : VmStore,
  parent_ctx : Array[Int32],
  queue : EventQueue?,
  deferred~ : HostSyncs = [],
) -> Array[EventRecord] {
  let bubble_out : Array[EventRecord] = []
  let is_paused = parent_frame.num(self.spec.id, 895, 0.0) != 0.0
  if is_paused {
    return bubble_out
  }
  // Why: upstream takes the host's values into an artboard's local view
  // models in the host's update pass, after the machines the artboard hosts
  // have read their durations. The cells a sync wrote in this evaluation
  // join those the hosts passed down, for this artboard's machine and for
  // all it hosts.
  let syncs : HostSyncs = deferred.copy()
  self.sync_local_vms(parent_frame, store)
  let step = store.ease_clock.step
  match self.local_active_vm {
    Some(runtime) => runtime.host_syncs(step, syncs)
    None => ()
  }
  for runtime in self.local_global_vms {
    runtime.host_syncs(step, syncs)
  }
  let child_ctx = self.effective_vm_context(store, parent_ctx)
  apply_board_bindings(
    self.board,
    self.frame,
    store,
    child_ctx,
    self.applied_once,
    self.bind_sync,
  )
  sync_text_inputs(self.frame, self.text_inputs)
  let prev_scope = match queue {
    Some(q) => {
      let prev = q.focus.active_scope
      q.focus.active_scope = self.focus_scope_id
      prev
    }
    None => 0
  }
  let my_path = if self.list_row_key >= 0 {
    parent_path
  } else {
    join_source_path(parent_path, nested_path_label(self))
  }
  let local_pending : Array[EventRecord] = []
  let seq_before_joysticks = store.seq
  let mut axes_after_first : Array[(Double, Double)] = []
  let (local_dt, quantized_skip) = self.calculate_local_dt(parent_frame, dt)
  if !quantized_skip {
    if local_dt > 0.0 {
      advance_text_inputs_blink(self.text_inputs, local_dt)
    }
    let mut has_machine = false
    let mut active_sm : NestedMachineState? = None
    for anim in self.animations {
      match anim.runtime {
        Machine(sm) => {
          has_machine = true
          active_sm = Some(sm)
          sync_nested_inputs(parent_frame, anim.spec, sm)
          evaluate_nested_machine(
            self.board,
            self.frame,
            sm,
            self.nested,
            my_path,
            Some(local_dt),
            false,
            store,
            child_ctx,
            queue,
            local_pending,
            bubble_out,
            deferred=syncs,
          )
        }
        Simple(simple) =>
          apply_nested_simple(
            self.board,
            self.frame,
            parent_frame,
            self.nested,
            my_path,
            anim.spec,
            simple,
            local_dt,
            queue,
            local_pending,
            bubble_out,
            store~,
            vm_context=child_ctx,
          )
        Remap(clip_index) =>
          apply_nested_remap(
            self.board,
            self.frame,
            parent_frame,
            anim.spec,
            clip_index,
            store~,
            vm_context=child_ctx,
          )
        Inactive => ()
      }
    }
    apply_board_joysticks(
      self.board,
      self.frame,
      self.nested,
      self.nested_by_id,
      self.scrolls,
      self.scroll_bars,
      self.lists,
      self.lists_by_id,
      store,
      child_ctx,
      self.applied_once,
      self.bind_sync,
      refresh_remaps=false,
    )
    if !self.board.joysticks.is_empty() {
      axes_after_first = snapshot_joystick_axes(self.board, self.frame)
    }
    let own_collapsed = self.frame.compute_collapsed()
    for child in self.nested {
      if is_collapsed(own_collapsed, child.spec.id) {
        continue
      }
      let child_bubble = child.advance(
        self.frame,
        my_path,
        local_dt,
        has_machine,
        store,
        child_ctx,
        queue,
        deferred=syncs,
      )
      if !child_bubble.is_empty() {
        if active_sm is Some(sm) && queue is Some(q) {
          if notify_event_listeners(
              self.board,
              self.frame,
              sm.machine,
              sm.values,
              self.nested,
              my_path,
              child_bubble,
              child.spec.id,
              store,
              child_ctx,
              q,
              local_pending,
              bubble_out,
            ) {
            ignore(
              apply_local_events(
                self.board,
                self.frame,
                sm.machine,
                sm.values,
                self.nested,
                my_path,
                store,
                child_ctx,
                q,
                local_pending,
                bubble_out,
              ),
            )
          }
        }
      }
    }
    let (sm_opt, sm_vals) = match active_sm {
      Some(sm) => (Some(sm.machine), sm.values)
      None => (None, [])
    }
    ignore(
      advance_component_lists(
        self.board,
        self.frame,
        sm_opt,
        sm_vals,
        self.nested,
        self.lists,
        my_path,
        local_dt,
        has_machine,
        own_collapsed,
        store,
        child_ctx,
        queue,
        local_pending,
        bubble_out,
      ),
    )
  }
  if queue is Some(q) {
    q.focus.active_scope = prev_scope
  }
  if self.board.has_nested_vm_writeback &&
    (!self.nested.is_empty() || !self.lists.is_empty()) {
    ignore(
      flush_nested_local_vm_writebacks_tree(
        self.frame,
        self.nested,
        self.lists,
        store,
        child_ctx,
      ),
    )
  }
  apply_board_bindings(
    self.board,
    self.frame,
    store,
    child_ctx,
    self.applied_once,
    self.bind_sync,
  )
  if !self.board.joysticks.is_empty() &&
    (
      quantized_skip ||
      store.seq != seq_before_joysticks ||
      !self.board.joysticks_before_update ||
      joystick_axes_changed(self.board, self.frame, axes_after_first)
    ) {
    apply_board_joysticks(
      self.board,
      self.frame,
      self.nested,
      self.nested_by_id,
      self.scrolls,
      self.scroll_bars,
      self.lists,
      self.lists_by_id,
      store,
      child_ctx,
      self.applied_once,
      self.bind_sync,
      refresh_remaps=true,
    )
    apply_board_bindings(
      self.board,
      self.frame,
      store,
      child_ctx,
      self.applied_once,
      self.bind_sync,
    )
  }
  sync_text_inputs(self.frame, self.text_inputs)
  if settle {
    let settled = self.settle(
      parent_frame, parent_path, store, parent_ctx, queue,
    )
    for ev in settled {
      bubble_out.push(ev)
    }
  }
  bubble_out
}

///|
priv struct KeptDurations {
  active : Int32
  globals : Array[Int32]
}

///|
fn NestedInstance::keep_durations(
  self : NestedInstance,
  by_scope : Map[Int32, KeptDurations],
) -> Unit {
  let active = match self.local_active_vm {
    Some(runtime) => runtime.inst_id
    None => -1
  }
  let globals = self.local_global_vms.map(fn(runtime) { runtime.inst_id })
  for anim in self.animations {
    if anim.runtime is Machine(sm) {
      for c in sm.cursors {
        c.park_durations()
      }
    }
  }
  by_scope[self.focus_scope_id] = { active, globals, }
  for child in self.nested {
    child.keep_durations(by_scope)
  }
}

///|
fn NestedInstance::restore_durations(
  self : NestedInstance,
  store : VmStore,
  by_scope : Map[Int32, KeptDurations],
) -> Unit {
  // Why: rebinding may replace, add or remove a sibling. Only a surviving
  // instance keeps its focus scope and its in-progress transitions.
  guard by_scope.get(self.focus_scope_id) is Some(kept) else { return }
  let remap : Array[(Int32, Int32)] = []
  let step = store.ease_clock.step
  // Why: each model is paired with what it was by its role. By position, an
  // active instance that could not be made again, as when the store is full,
  // would pass the first global one off as its successor.
  if kept.active >= 0 {
    match self.local_active_vm {
      Some(runtime) => {
        remap.push((kept.active, runtime.inst_id))
        runtime.rebound(step)
      }
      None => ()
    }
  }
  for i, runtime in self.local_global_vms {
    if i < kept.globals.length() {
      remap.push((kept.globals[i], runtime.inst_id))
      runtime.rebound(step)
    }
  }
  for anim in self.animations {
    if anim.runtime is Machine(sm) {
      for c in sm.cursors {
        match c.parked {
          Some(state) => {
            c.unpark_durations(state, remap)
            c.parked = None
          }
          None => ()
        }
      }
    }
  }
  for child in self.nested {
    child.restore_durations(store, by_scope)
  }
}

///|
fn NestedInstance::reset(self : NestedInstance) -> Unit {
  clear_pose_for_seek(
    self.board,
    self.frame,
    self.nested,
    self.applied_once,
    self.bind_sync,
  )
  // A restarted instance binds anew, which starts every interpolator over.
  self.frame.eases.clear()
  restore_joystick_overrides(self.frame, self.joystick_overrides)
  self.pointer_state.clear()
  for scroll in self.scrolls {
    scroll.clear_gesture(self.frame, 0.0)
  }
  for bar in self.scroll_bars {
    bar.clear_gesture()
  }
  for _, st in self.text_inputs {
    st.dragging = false
  }
  restore_text_inputs_pose(self.frame, self.text_inputs)
  self.layout_anim.reset()
  self.cumulated_seconds = 0.0
  for anim in self.animations {
    match anim.runtime {
      Machine(sm) => {
        for i, layer in sm.machine.layers {
          sm.cursors[i].restart_eases()
          sm.cursors[i] = Cursor::new(
            layer,
            focus=self.focus,
            scope=self.focus_scope_id,
            eases=sm.cursors[i].eases,
            changes=self.frame.triggers.clock,
          )
        }
        for i, inp in sm.machine.inputs {
          sm.values[i] = inp.initial
        }
        sm.vm_listener_consumed.clear()
        sm.synced_inputs.clear()
      }
      Simple(simple) => {
        simple.time = 0.0
        simple.direction = 1
        simple.initialized = false
        simple.clock.reset()
      }
      Remap(_) | Inactive => ()
    }
  }
  for child in self.nested {
    child.reset()
  }
  reset_component_lists(self.lists)
}

///|
// Why: a fresh store reuses instance IDs and change counters. Old bindings
// could read another instance or suppress the first trigger after a rebind.
fn NestedInstance::release_view_models(
  self : NestedInstance,
  budget : Ref[Int32],
  parent_frame~ : Frame? = None,
) -> Unit {
  if self.local_active_vm is Some(rt) && parent_frame is Some(pf) {
    clear_nested_vm_parent_writebacks(rt, pf)
  }
  self.vm_inst_id = -1
  self.local_active_vm = None
  self.local_global_vms.clear()
  self.held_vms.clear()
  self.applied_once.clear()
  self.bind_sync.clear()
  self.frame.template_once.clear()
  self.frame.eases.clear()
  for anim in self.animations {
    if anim.runtime is Machine(sm) {
      sm.vm_listener_consumed.clear()
      for c in sm.cursors {
        c.vm_consumed.clear()
        c.forget_durations()
        c.restart_eases()
      }
    }
  }
  for child in self.nested {
    child.release_view_models(budget, parent_frame=Some(self.frame))
  }
  self.text_styles.release()
  self.frame.styled_runs.clear()
  release_component_lists_view_models(self.lists, budget)
}

///|
/// Repeatable seek for nested artboards: reset to a clean baseline and evaluate
/// deterministically at `seconds`, preserving the quantization remainder in
/// `cumulated_seconds` so subsequent `advance` calls resume seamlessly.
fn NestedInstance::seek(
  self : NestedInstance,
  parent_frame : Frame,
  seconds : Double,
  settle : Bool,
  parent_collapsed : Array[Bool],
  store : VmStore,
  parent_ctx : Array[Int32],
) -> Unit {
  self.reset()
  if is_collapsed(parent_collapsed, self.spec.id) {
    return
  }
  let is_paused = parent_frame.num(self.spec.id, 895, 0.0) != 0.0
  if is_paused {
    return
  }
  self.sync_local_vms(parent_frame, store)
  let child_ctx = self.effective_vm_context(store, parent_ctx)
  apply_board_bindings(
    self.board,
    self.frame,
    store,
    child_ctx,
    self.applied_once,
    self.bind_sync,
  )
  let host_speed = parent_frame.num(self.spec.id, 907, 1.0)
  let mult = if host_speed >= 0.0 { host_speed } else { 1.0 }
  let raw_sec = seconds * mult
  let mut local_sec = raw_sec
  let mut quantized_skip = false
  let quantize = parent_frame.num(self.spec.id, 908, -1.0)
  if quantize > 0.0 {
    let step = 1.0 / quantize
    if raw_sec > step {
      local_sec = (raw_sec / step).floor() * step
      self.cumulated_seconds = raw_sec - local_sec
    } else {
      local_sec = 0.0
      self.cumulated_seconds = raw_sec
      quantized_skip = true
    }
  } else if quantize == 0.0 {
    local_sec = 0.0
    self.cumulated_seconds = raw_sec
    quantized_skip = true
  }
  let mut axes_after_first : Array[(Double, Double)] = []
  let seq_before_joysticks = store.seq
  if !quantized_skip {
    let mut has_machine = false
    let empty_pending : Array[EventRecord] = []
    let empty_bubble : Array[EventRecord] = []
    for anim in self.animations {
      match anim.runtime {
        Machine(sm) => {
          has_machine = true
          sync_nested_inputs(parent_frame, anim.spec, sm)
          // Resolve entry transitions at t=0, then position active states at local_sec.
          evaluate_nested_machine(
            self.board,
            self.frame,
            sm,
            self.nested,
            "",
            Some(0.0),
            true,
            store,
            child_ctx,
            None,
            empty_pending,
            empty_bubble,
          )
          if local_sec > 0.0 {
            evaluate_nested_machine(
              self.board,
              self.frame,
              sm,
              self.nested,
              "",
              Some(local_sec),
              true,
              store,
              child_ctx,
              None,
              empty_pending,
              empty_bubble,
            )
          }
        }
        Simple(simple) =>
          apply_nested_simple(
            self.board,
            self.frame,
            parent_frame,
            self.nested,
            "",
            anim.spec,
            simple,
            local_sec,
            None,
            empty_pending,
            empty_bubble,
            store~,
            vm_context=child_ctx,
          )
        Remap(clip_index) =>
          apply_nested_remap(
            self.board,
            self.frame,
            parent_frame,
            anim.spec,
            clip_index,
            store~,
            vm_context=child_ctx,
          )
        Inactive => ()
      }
    }
    apply_board_joysticks(
      self.board,
      self.frame,
      self.nested,
      self.nested_by_id,
      self.scrolls,
      self.scroll_bars,
      self.lists,
      self.lists_by_id,
      store,
      child_ctx,
      self.applied_once,
      self.bind_sync,
      refresh_remaps=false,
    )
    if !self.board.joysticks.is_empty() {
      axes_after_first = snapshot_joystick_axes(self.board, self.frame)
    }
    let own_collapsed = self.frame.compute_collapsed()
    for child in self.nested {
      child.seek(
        self.frame,
        local_sec,
        has_machine,
        own_collapsed,
        store,
        child_ctx,
      )
    }
    seek_component_lists(
      self.frame,
      self.lists,
      local_sec,
      has_machine,
      own_collapsed,
      store,
      child_ctx,
    )
  }
  if self.board.has_nested_vm_writeback &&
    (!self.nested.is_empty() || !self.lists.is_empty()) {
    ignore(
      flush_nested_local_vm_writebacks_tree(
        self.frame,
        self.nested,
        self.lists,
        store,
        child_ctx,
      ),
    )
  }
  apply_board_bindings(
    self.board,
    self.frame,
    store,
    child_ctx,
    self.applied_once,
    self.bind_sync,
  )
  if !self.board.joysticks.is_empty() &&
    (
      quantized_skip ||
      store.seq != seq_before_joysticks ||
      !self.board.joysticks_before_update ||
      joystick_axes_changed(self.board, self.frame, axes_after_first)
    ) {
    apply_board_joysticks(
      self.board,
      self.frame,
      self.nested,
      self.nested_by_id,
      self.scrolls,
      self.scroll_bars,
      self.lists,
      self.lists_by_id,
      store,
      child_ctx,
      self.applied_once,
      self.bind_sync,
      refresh_remaps=true,
    )
    apply_board_bindings(
      self.board,
      self.frame,
      store,
      child_ctx,
      self.applied_once,
      self.bind_sync,
    )
  }
  sync_text_inputs(self.frame, self.text_inputs)
  if settle {
    ignore(self.settle(parent_frame, "", store, parent_ctx, None))
  }
}

///|
fn transform_contour(c : Contour, m : Matrix) -> Contour {
  let segments : Array[Array[Double]] = []
  for seg in c.segments {
    if seg.length() == 2 {
      let p = m.apply(pt(seg[0], seg[1]))
      segments.push([p.x, p.y])
    } else if seg.length() == 6 {
      let p1 = m.apply(pt(seg[0], seg[1]))
      let p2 = m.apply(pt(seg[2], seg[3]))
      let p3 = m.apply(pt(seg[4], seg[5]))
      segments.push([p1.x, p1.y, p2.x, p2.y, p3.x, p3.y])
    }
  }
  { segments, closed: c.closed, }
}

///|
fn clip_rect(w : Double, h : Double, m : Matrix) -> ClipPath {
  let rect : Contour = {
    segments: [[0.0, 0.0], [w, 0.0], [w, h], [0.0, h]],
    closed: true,
  }
  { paths: [transform_contour(rect, m)], evenodd: false, }
}

///|

///|
/// Resolve child transform, origin override and layout size override for a
/// NestedArtboard (92), NestedArtboardLeaf (451), or NestedArtboardLayout (452).
/// Shared between `display_nested_host` and `dispatch_pointer_artboard` so
/// rendered geometry and pointer hit coordinates stay identical.
fn resolve_nested_host_transform(
  f : Frame,
  id : Int32,
  inst : NestedInstance,
  nested_world : Matrix,
  layout : LayoutSolution,
) -> (Matrix, (Double, Double)?, (Double, Double)?) {
  let kind = f.objects[id].kind
  let child_origin = if inst.spec.origin_override >= 0 {
    let oid = inst.spec.origin_override
    Some((f.num(oid, 1040, 0), f.num(oid, 1041, 0)))
  } else {
    None
  }
  let (ox, oy) = match child_origin {
    Some(pair) => pair
    None => (inst.frame.num(0, 11, 0), inst.frame.num(0, 12, 0))
  }
  let mut child_transform = nested_world
  let mut child_size : (Double, Double)? = None
  if kind == 452 {
    if layout.nested_sizes.get(id) is Some((sw, sh)) {
      child_size = Some((sw, sh))
      child_transform = nested_world.concat({
        ..identity(),
        x: ox * sw,
        y: oy * sh,
      })
    }
  } else if kind == 451 {
    let parent_id = int_field(f.objects[id], 5, 0)
    let fit = f.num(id, 538, 0.0).to_int()
    let ax = f.num(id, 644, 0.0)
    let ay = f.num(id, 645, 0.0)
    let cw = inst.frame.num(0, 7, 0.0)
    let ch = inst.frame.num(0, 8, 0.0)
    let (pw, ph) = match layout.boxes.get(parent_id) {
      Some((_, _, bw, bh)) => (bw, bh)
      None => (cw, ch)
    }
    if fit == 7 {
      child_size = Some((pw, ph))
      child_transform = nested_world.concat({
        ..identity(),
        x: ox * pw,
        y: oy * ph,
      })
    } else {
      let align_m = compute_leaf_alignment(fit, ax, ay, pw, ph, cw, ch)
      child_transform = nested_world
        .concat(align_m)
        .concat({ ..identity(), x: ox * cw, y: oy * ch, })
    }
  }
  (child_transform, child_origin, child_size)
}

///|
fn display_nested_host(
  f : Frame,
  id : Int32,
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  content_transform : Matrix,
  board_alpha : Double,
  effective_masks : Array[ClipPath],
  overrides : Map[Int32, Matrix],
  layout : LayoutSolution,
  vm_store : VmStore?,
  out : Array[Draw],
  bones_out : Array[Bone],
  layouts_out : Array[LayoutBox],
) -> Unit {
  guard nested_by_id.get(id) is Some(idx) else { return }
  let inst = nested[idx]
  let (nested_world, nested_alpha) = f.world_with(
    id, content_transform, overrides,
  )
  let combined_alpha = board_alpha * nested_alpha
  if combined_alpha <= 0.0 {
    return
  }
  let child_masks = f.ancestor_masks(
    id, content_transform, effective_masks, overrides,
  )
  let (child_transform, child_origin, child_size) = resolve_nested_host_transform(
    f, id, inst, nested_world, layout,
  )
  display_artboard(
    inst.frame,
    inst.nested,
    inst.nested_by_id,
    child_transform,
    combined_alpha,
    child_masks,
    false,
    child_origin,
    out,
    bones_out,
    media=inst.board.media,
    order=inst.board.order,
    size_override?=child_size,
    scroll=inst.scrolls,
    scroll_bars=inst.scroll_bars,
    text_inputs=inst.text_inputs,
    lists=inst.lists,
    lists_by_id=inst.lists_by_id,
    vm_store?,
    layouts_out~,
    layout_anim=inst.active_layout_anim(),
  )
}

///|
fn display_component_list_host(
  f : Frame,
  id : Int32,
  lists : Array[ComponentListState],
  lists_by_id : Map[Int32, Int32],
  content_transform : Matrix,
  board_alpha : Double,
  effective_masks : Array[ClipPath],
  overrides : Map[Int32, Matrix],
  layout : LayoutSolution,
  vm_store : VmStore?,
  out : Array[Draw],
  bones_out : Array[Bone],
  layouts_out : Array[LayoutBox],
) -> Unit {
  guard lists_by_id.get(id) is Some(lidx) else { return }
  let list_state = lists[lidx]
  if list_state.rows.is_empty() {
    return
  }
  let (list_world, list_alpha) = f.world_with(id, content_transform, overrides)
  let combined_alpha = board_alpha * list_alpha
  if combined_alpha <= 0.0 {
    return
  }
  let list_masks = f.ancestor_masks(
    id, content_transform, effective_masks, overrides,
  )
  for row_idx in ordered_list_row_indices(list_state, vm_store) {
    guard list_state.rows[row_idx] is Some(row) else { continue }
    if layout.list_row_hidden.contains((id, row_idx)) {
      continue
    }
    let (child_transform, child_size, row_ltr) = resolve_list_row_transform(
      id,
      row_idx,
      row.inst,
      list_world,
      layout,
      apply_row_rotation=true,
    )
    display_artboard(
      row.inst.frame,
      row.inst.nested,
      row.inst.nested_by_id,
      child_transform,
      combined_alpha,
      list_masks,
      false,
      None,
      out,
      bones_out,
      media=row.inst.board.media,
      order=row.inst.board.order,
      size_override?=child_size,
      scroll=row.inst.scrolls,
      scroll_bars=row.inst.scroll_bars,
      text_inputs=row.inst.text_inputs,
      lists=row.inst.lists,
      lists_by_id=row.inst.lists_by_id,
      parent_is_ltr=row_ltr,
      vm_store?,
      layouts_out~,
      layout_anim=row.inst.active_layout_anim(),
    )
  }
}

///|
fn display_artboard(
  f : Frame,
  nested : Array[NestedInstance],
  nested_by_id : Map[Int32, Int32],
  parent_transform : Matrix,
  parent_alpha : Double,
  parent_masks : Array[ClipPath],
  is_root : Bool,
  origin_override : (Double, Double)?,
  out : Array[Draw],
  bones_out : Array[Bone],
  media~ : Media = empty_media(),
  order~ : DrawOrderPlan = empty_draw_order(),
  size_override? : (Double, Double),
  scroll~ : Array[ScrollState] = [],
  scroll_bars~ : Array[ScrollBarState] = [],
  text_inputs~ : Map[Int32, TextInputState] = Map([]),
  lists~ : Array[ComponentListState] = [],
  lists_by_id~ : Map[Int32, Int32] = Map([]),
  parent_is_ltr~ : Bool = true,
  vm_store? : VmStore,
  layouts_out~ : Array[LayoutBox] = [],
  layout_anim~ : LayoutAnimState? = None,
) -> Unit {
  let board_alpha = parent_alpha * f.num(0, 18, 1).clamp(min=0, max=1)
  if board_alpha <= 0.0 {
    return
  }
  let collapsed = f.compute_collapsed()
  let (w, h) = resolve_artboard_own_size(
    f, is_root, size_override, nested, nested_by_id, collapsed, media, lists, lists_by_id,
    parent_is_ltr,
  )
  let (ox, oy) = match origin_override {
    Some(pair) => pair
    None => (f.num(0, 11, 0), f.num(0, 12, 0))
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
  let layout = f.solve_layout(
    w,
    h,
    nested,
    nested_by_id,
    collapsed~,
    media~,
    scroll~,
    scroll_bars~,
    lists~,
    lists_by_id~,
    parent_is_ltr~,
    anim=layout_anim,
  )
  let overrides = f.solve_constraints(worlds=layout.transforms, collapsed~)
  f.solve_list_constraints(layout, overrides, collapsed, lists)
  f.collect_bones(
    content_transform, board_alpha, overrides, collapsed, bones_out,
  )
  if !layout.boxes.is_empty() {
    for id in 1..<f.objects.length() {
      let k = f.objects[id].kind
      if (k == 409 || k == 452 || is_participant_host_kind(k)) &&
        !layout.hidden.contains(id) &&
        !is_collapsed(collapsed, id) {
        if layout.boxes.get(id) is Some((bx, by, bw, bh)) {
          let (lx, ly) = if k == 409 || k == 452 {
            let (world_m, _) = f.world_with(id, content_transform, overrides)
            (world_m.x, world_m.y)
          } else {
            let slot = match layout.slot_origins.get(id) {
              Some(p) => p
              None => parent_world_of(f, id, overrides).apply(pt(bx, by))
            }
            let tl = content_transform.apply(slot)
            (tl.x, tl.y)
          }
          layouts_out.push({
            id: if is_root {
              id
            } else {
              -1
            },
            name: text(f.objects[id], 4),
            x: lx,
            y: ly,
            width: bw,
            height: bh,
          })
        }
      }
    }
  }
  let effective_masks = parent_masks.copy()
  if !is_root && w > 0.0 && h > 0.0 && f.num(0, 196, 1) != 0 {
    effective_masks.push(clip_rect(w, h, bg_transform))
  }
  let bg_draw = if size_override is Some(_) {
    f.layout_draw_with(
      0, w, h, bg_transform, board_alpha, effective_masks, is_root, overrides,
    )
  } else {
    f.draw_with(
      0, bg_transform, board_alpha, effective_masks, is_root, overrides, collapsed,
    )
  }
  if bg_draw is Some(bg) {
    out.push(bg)
  }
  for id in f.ordered_drawables(order) {
    if is_collapsed(collapsed, id) ||
      layout.hidden.contains(id) ||
      (int_field(f.objects[id], 129, 0) & 1) != 0 {
      continue
    }
    let masks = f.layout_masks(
      id, content_transform, effective_masks, overrides, layout,
    )
    let draw = match f.objects[id].kind {
      3 =>
        f.draw_with(
          id,
          content_transform,
          board_alpha,
          masks,
          is_root,
          overrides,
          collapsed,
          path_sizes=layout.path_sizes,
        )
      100 =>
        f.image_draw(
          id,
          content_transform,
          board_alpha,
          masks,
          is_root,
          media,
          overrides,
          slot?=layout_slot_size(layout, id),
        )
      134 =>
        f.text_draw_with(
          id,
          content_transform,
          board_alpha,
          masks,
          is_root,
          overrides,
          layout_slot?=layout.text_slots.get(id),
          media~,
          fonts=layout.font_tables,
        )
      409 => {
        let (bw, bh) = match layout.boxes.get(id) {
          Some((_, _, bw, bh)) => (bw, bh)
          None => (f.num(id, 7, 0.0), f.num(id, 8, 0.0))
        }
        f.layout_draw_with(
          id, bw, bh, content_transform, board_alpha, masks, is_root, overrides,
        )
      }
      513 => {
        let parent_id = int_field(f.objects[id], 5, -1)
        if parent_id <= 0 ||
          parent_id >= f.objects.length() ||
          f.objects[parent_id].kind != 409 ||
          is_collapsed(collapsed, parent_id) ||
          layout.hidden.contains(parent_id) {
          None
        } else {
          let (bw, bh) = match layout.boxes.get(parent_id) {
            Some((_, _, bw, bh)) => (bw, bh)
            None => (f.num(parent_id, 7, 0.0), f.num(parent_id, 8, 0.0))
          }
          let anc_masks = f.layout_masks(
            parent_id, content_transform, effective_masks, overrides, layout,
          )
          f.layout_draw_with(
            parent_id,
            bw,
            bh,
            content_transform,
            board_alpha,
            anc_masks,
            is_root,
            overrides,
            paint_source=id,
          )
        }
      }
      569 => {
        f.text_input_draws(
          id,
          text_inputs.get(id),
          content_transform,
          board_alpha,
          masks,
          is_root,
          overrides,
          collapsed,
          layout,
          out,
        )
        None
      }
      92 | 451 | 452 => {
        display_nested_host(
          f, id, nested, nested_by_id, content_transform, board_alpha, masks, overrides,
          layout, vm_store, out, bones_out, layouts_out,
        )
        None
      }
      559 => {
        display_component_list_host(
          f, id, lists, lists_by_id, content_transform, board_alpha, masks, overrides,
          layout, vm_store, out, bones_out, layouts_out,
        )
        None
      }
      _ => None
    }
    if draw is Some(item) {
      out.push(item)
    }
  }
}
