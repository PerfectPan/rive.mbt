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
  Remap(initial_time~ : Double)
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
priv struct NestedSimpleState {
  clip_index : Int32
  clock : ClipClock
}

///|
priv enum NestedAnimRuntime {
  Machine(MachineInstance)
  Simple(NestedSimpleState)
  Remap(NestedRemapState)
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
  scene : Scene
  animations : Array[NestedAnimState]
  host_vm_spec : NestedHostVmSpec?
  data_bind_path_relative : Bool
  mut local_active_vm : NestedVmRuntime?
  local_global_vms : Array[NestedVmRuntime]
  mut vm_inst_id : Int32
  list_row_key : Int32
  /// A bound instance runs the selected board's first machine even if the
  /// same board was already present as a static child.
  bound : Bool
  mut cumulated_seconds : Double
  /// Why: freshly created virtualized rows have not run a layout pass when
  /// same-frame focus reveal queries their bounds, whereas rows taking a
  /// recycled pool slot already had solved bounds. Clearing this until end of
  /// first frame matches upstream timing without reusing dirty row instances.
  mut layout_ready : Bool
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
    if bind.property == 197 && bind.source.writes_target() {
      artboard_bound.insert(bind.target)
    }
  }
  for id in 1..<objects.length() {
    let obj = objects[id]
    guard is_nested_host_kind(obj.kind) else { continue }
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
              123 | 124 | 122 => {
                let prop = match sub.kind {
                  123 => 238
                  124 => 239
                  _ => 401
                }
                inputs.push({
                  id: sub_id,
                  kind: sub.kind,
                  input_id: int_field(sub, 237, -1),
                  prop,
                })
              }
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
        96 | 98 => {
          let kind : NestedAnimKind = if child.kind == 96 {
            Simple
          } else {
            Remap(initial_time=number(child.props.get(202), 0.0))
          }
          animations.push({
            id: child_id,
            kind,
            animation_id: int_field(child, 198, -1),
            inputs: [],
          })
        }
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
/// Check input types against the selected child's machine. Trigger inputs
/// participate in validation but do not push a scalar value every frame.
fn NestedInputSpec::matches(self : NestedInputSpec, machine : Machine) -> Bool {
  guard machine.inputs.get(self.input_id) is Some(info) else { return false }
  match self.kind {
    122 => info.kind == "trigger"
    123 => info.kind == "boolean"
    124 => info.kind == "number"
    _ => false
  }
}

///|
/// Validate the authored animations and report whether this host can play
/// the child. A remap samples its clip without advancing a clock.
fn NestedSpec::check_animations(
  self : NestedSpec,
  host : Frame,
  target : Board,
  warnings : Array[String],
) -> Bool {
  let mut playing = false
  for anim in self.animations {
    match anim.kind {
      StateMachine => {
        guard target.machines.get(anim.animation_id) is Some(machine) else {
          warnings.push("NestedStateMachine")
          continue
        }
        if !machine.unsupported.is_empty() {
          warnings.push(machine.unsupported)
          continue
        }
        playing = true
        for input in anim.inputs {
          if !input.matches(machine) {
            warnings.push(
              if input.kind == 122 {
                "NestedTrigger"
              } else {
                "NestedInput"
              },
            )
          }
        }
      }
      Simple | Remap(_) =>
        if target.clips.get(anim.animation_id) is None {
          warnings.push("NestedAnimation")
        } else if anim.kind is Simple &&
          number(host.objects[anim.id].props.get(201), 0) != 0 {
          playing = true
        }
    }
  }
  playing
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
  // The lists of static edges are private to this import. Unassigned hosts
  // and the independent list of swappable slots must never be pruned here.
  for i, board in boards {
    let before = board.nested.length()
    board.nested.retain(spec => {
      spec.artboard_id >= 0 && spec.artboard_id < count
    })
    if before != board.nested.length() {
      extra_warnings[i].push("NestedArtboardMissing")
    }
  }
  // Tarjan's SCC over artboard reference graph: an edge (u -> v) lies on a
  // cycle (self-loop or mutual cycle) iff u and v belong to the same SCC.
  let disc : Array[Int32] = Array::make(count, -1)
  let low : Array[Int32] = Array::make(count, 0)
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
    for spec in boards[v].nested {
      let w = spec.artboard_id
      if disc[w] < 0 {
        strongconnect(w)
        low[v] = low[v].min(low[w])
      } else if scc[w] < 0 {
        low[v] = low[v].min(disc[w])
      }
    }
    if low[v] == disc[v] {
      let cid = next_scc.val
      next_scc.val += 1
      while stack.pop() is Some(w) {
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
  for i, board in boards {
    let before = board.nested.length()
    board.nested.retain(spec => scc[i] != scc[spec.artboard_id])
    if before != board.nested.length() {
      extra_warnings[i].push("NestedArtboardCycle")
    }
  }

  let visiting : Array[Bool] = Array::make(count, false)
  let memo : Array[(Int32, Int32)?] = Array::make(count, None)
  // An unassigned slot can start a child machine after selection.
  let animated = boards.map(b => !b.swaps.is_empty())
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
    let board = boards[board_idx]
    for spec in board.nested {
      let target = spec.artboard_id
      let (sub_total, sub_height) = dfs(target, depth + 1)
      height = height.max(1 + sub_height)
      let playing = spec.check_animations(
        board.frame,
        boards[target],
        extra_warnings[board_idx],
      )
      if playing || animated[target] {
        animated[board_idx] = true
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
    while stack.pop() is Some(cur) {
      let nested_list = boards[cur].nested
      edges += nested_list.length()
      for spec in nested_list {
        let target = spec.artboard_id
        if !seen[target] {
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
      // Each declared edge belongs to one of at most MAX_TOTAL_COMPONENTS
      // records. The hard cap is already enforced during expansion above.
      let linear_cap = decl_edges * MAX_NESTED_EXPANSION_RATIO
      guard total <= linear_cap else {
        fail("nested artboard instance limit exceeded")
      }
    }
  }
  (animated, extra_warnings)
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
  text_styles~ : TextStyles = Default::default(),
) -> NestedInstance {
  let machines : Array[MachineInstance] = []
  let animations : Array[NestedAnimState] = []
  for anim_spec in spec.animations {
    let runtime = match anim_spec.kind {
      StateMachine =>
        match target_board.machines.get(anim_spec.animation_id) {
          Some(m) if m.unsupported == "" => {
            let sm = m.instantiate(focus~, scope=focus_scope_id)
            machines.push(sm)
            Machine(sm)
          }
          _ => Inactive
        }
      Simple =>
        if target_board.clips.get(anim_spec.animation_id) is Some(_) {
          Simple({
            clip_index: anim_spec.animation_id,
            clock: ClipClock::new(),
          })
        } else {
          Inactive
        }
      Remap(initial_time~) =>
        if target_board.clips.get(anim_spec.animation_id) is Some(_) {
          Remap({
            before_keys: initial_time,
            time: initial_time,
            pending: Unapplied,
            moved: true,
          })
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
    scene: target_board.new_scene(
      children,
      children_by_id,
      machines,
      text_styles,
      scope=focus_scope_id,
    ),
    animations,
    host_vm_spec,
    data_bind_path_relative,
    local_active_vm: None,
    local_global_vms: [],
    vm_inst_id,
    list_row_key,
    bound,
    cumulated_seconds: 0.0,
    layout_ready: true,
  }
}

///|
/// Scope and row identifiers belong to one player. Its root board is free.
/// All descendants, including the ones introduced by swaps, spend one slot.
priv struct Mounts {
  boards : Array[Board]
  focus : FocusManager
  mut used : Int32
  mut next_scope : Int32
  mut next_row_key : Int32
}

///|
fn Mounts::new(boards : Array[Board], focus : FocusManager) -> Mounts {
  { boards, focus, used: 0, next_scope: 1, next_row_key: 1, }
}

///|
priv enum MountSite {
  Slot(Board, bound~ : Bool)
  Row(vm~ : Int32, key~ : Int32)
}

///|
fn Mounts::children(
  self : Mounts,
  host : Board,
  depth : Int32,
  ancestors : Array[Int32],
) -> (Array[NestedInstance], Map[Int32, Int32]) raise {
  let by_id : Map[Int32, Int32] = Map([])
  let children = host.nested.mapi((i, spec) => {
    by_id[spec.id] = i
    self.build(spec, Slot(host, bound=false), depth, ancestors)
  })
  (children, by_id)
}

///|
/// A row uses the board's designated default. A replacement always requests
/// machine zero. An unsupported or missing machine leaves the new board static.
fn Board::hosted_animations(
  self : Board,
  machine : Int32,
) -> Array[NestedAnimSpec] {
  guard self.machines.get(machine) is Some(m) && m.unsupported == "" else {
    return []
  }
  [{ id: -1, kind: StateMachine, animation_id: machine, inputs: [], }]
}

///|
fn Mounts::build(
  self : Mounts,
  spec : NestedSpec,
  site : MountSite,
  depth : Int32,
  ancestors : Array[Int32],
) -> NestedInstance raise {
  guard depth < MAX_NESTED_DEPTH else {
    fail("nested artboard depth limit exceeded")
  }
  guard self.used < MAX_NESTED_INSTANCES_HARD else {
    fail("nested artboard instance limit exceeded")
  }
  self.used += 1
  let scope = self.next_scope
  self.next_scope += 1
  guard self.boards.get(spec.artboard_id) is Some(target) else {
    fail("nested artboard reference out of range")
  }
  let chain = [..ancestors, spec.artboard_id]
  // Why: a row begins a fresh chain for its children. The row's own text
  // styles still need to exclude the board providing that row.
  let lineage = if site is Row(..) { [] } else { chain }
  let (children, by_id) = self.children(target, depth + 1, lineage)
  let text_styles = TextStyles::new(self.boards, ancestors=chain, board=target)
  match site {
    Row(vm~, key~) =>
      make_nested_instance(
        {
          ..spec,
          animations: target.hosted_animations(
            target.info.default_machine.max(0),
          ),
        },
        target.info.name,
        target,
        children,
        by_id,
        self.focus,
        scope,
        vm_inst_id=vm,
        list_row_key=key,
        text_styles~,
      )
    Slot(host, bound~) => {
      // Why: only a matching replacement borrows the local child. A different
      // model takes its own defaults while retaining the host's global overrides.
      let host_vm_spec = match host.nested_vms.get(spec.id) {
        Some(hs) if bound &&
          hs.active is Some(child) &&
          child.vm_id != target.view_model_id => Some({ ..hs, active: None, })
        vm => vm
      }
      let mounted = if bound {
        { ..spec, animations: target.hosted_animations(0), }
      } else {
        spec
      }
      make_nested_instance(
        mounted,
        text(host.frame.objects[spec.id], 4),
        target,
        children,
        by_id,
        self.focus,
        scope,
        host_vm_spec~,
        bound~,
        text_styles~,
        data_bind_path_relative=host.nested_path_relative.contains(spec.id),
      )
    }
  }
}

///|
/// Why: loading an authored tree reports a failure, while a failed dynamic
/// mount leaves the current tree live. Roll back the entire attempted subtree,
/// including its focus scopes. A row key names an attempt and is never reused.
fn Mounts::try_build(
  self : Mounts,
  spec : NestedSpec,
  site : MountSite,
  depth : Int32,
  ancestors : Array[Int32],
) -> NestedInstance? {
  // A saturated list can request many more rows in the same pass.
  guard self.used < MAX_NESTED_INSTANCES_HARD else { return None }
  let used = self.used
  let next = self.next_scope
  let child = self.build(spec, site, depth, ancestors) catch {
    _ => {
      self.used = used
      self.next_scope = next
      return None
    }
  }
  Some(child)
}

///|
fn Mounts::release(self : Mounts, inst : NestedInstance) -> Unit {
  self.used = (self.used - count_instance_tree(inst)).max(0)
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
fn sync_nested_inputs(
  parent_frame : Frame,
  spec : NestedAnimSpec,
  sm : MachineInstance,
) -> Unit {
  for inp in spec.inputs {
    guard inp.kind != 122 && inp.matches(sm.machine) else { continue }
    let raw = parent_frame.num(inp.id, inp.prop, 0.0)
    let val = match inp.kind {
      123 => if raw != 0.0 { 1.0 } else { 0.0 }
      _ => raw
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
  } else if self.borrows_child() {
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
    let parent_has = parent_ctx.any(id => {
      store.get_inst(id) is Some(vm) && vm.vm_id == self.board.view_model_id
    })
    if !parent_has {
      if self.vm_inst_id < 0 {
        self.vm_inst_id = store.instantiate_default(self.board.view_model_id)
      }
      if self.vm_inst_id >= 0 {
        ctx.push(self.vm_inst_id)
      }
    }
  }
  if self.list_row_key < 0 {
    for g in self.local_global_vms {
      if g.inst_id >= 0 && !ctx.contains(g.inst_id) {
        ctx.push(g.inst_id)
      }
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
fn NestedInstance::local_time(
  self : NestedInstance,
  host : Frame,
  seconds : Double,
  seek~ : Bool = false,
) -> Double? {
  let speed = host.num(self.spec.id, 907, 1)
  let delta = if speed >= 0 { seconds * speed } else { seconds }
  let rate = host.num(self.spec.id, 908, -1)
  if rate < 0 {
    return Some(delta)
  }
  let elapsed = if seek { delta } else { self.cumulated_seconds + delta }
  self.cumulated_seconds = elapsed
  if seek && rate == 0 {
    return None
  }
  let step = 1.0 / rate
  // Why: an exact boundary remains in the accumulator for the next update.
  if elapsed > step {
    let dt = (elapsed / step).floor() * step
    self.cumulated_seconds -= dt
    if dt != 0 {
      return Some(dt)
    }
  }
  None
}

///|
/// Why: replaying the pose must not advance the clock or emit a callback.
fn NestedInstance::apply_simple_pose(
  self : NestedInstance,
  parent_frame : Frame,
  spec : NestedAnimSpec,
  simple : NestedSimpleState,
  store : VmStore,
  vm_context : Array[Int32],
) -> Unit {
  let board = self.board
  let frame = self.scene.frame
  let clip = board.clips[simple.clip_index]
  let mix = parent_frame.num(spec.id, 200, 1.0).clamp(min=0.0, max=1.0)
  guard mix > 0.0 else { return }
  let position = simple.clock.position(clip)
  let at = match position {
    Some(p) => p.frame()
    None => frame_time(0.0, clip, false, parent_frame.num(spec.id, 199, 1.0))
  }
  frame.apply_clip(
    clip,
    at,
    mix,
    position?,
    key_binds?=board.clip_key_binds.get(simple.clip_index),
    store~,
    vm_context~,
    eases=Some(frame.key_eases(nested_ease_site(spec.id), simple.clip_index)),
  )
}

///|
/// Settle can leave Entry while the frame clock is quantized. It samples
/// neither a new time nor a new joystick position. A zero tick does both.
priv enum NestedStep {
  Settle
  Advance(Double, settle~ : Bool, deferred~ : HostSyncs)
  Seek(Double, settle~ : Bool)
}

///|
/// Why: a host writes local model cells after its children's duration reads
/// upstream. Pass the cells written this step down the direct chain only.
fn NestedInstance::duration_syncs(
  self : NestedInstance,
  step : UInt64,
  inherited : HostSyncs,
) -> HostSyncs {
  let syncs = inherited.copy()
  if self.local_active_vm is Some(active) {
    active.host_syncs(step, syncs)
  }
  for runtime in self.local_global_vms {
    runtime.host_syncs(step, syncs)
  }
  syncs
}

///|
fn NestedInstance::settle_machines(
  self : NestedInstance,
  host : Frame,
  events : EventPass,
  store : VmStore,
  ctx : Array[Int32],
) -> MachineInstance? {
  self.adopt_remap_time(host)
  let first = self.reapply_start(host)
  let mut active = None
  for anim in self.animations {
    if anim.runtime is Machine(sm) {
      active = Some(sm)
      sync_nested_inputs(host, anim.spec, sm)
      let step = events.machine(sm, store, ctx)
      if step.can_transition() {
        step.advance_hosted(0)
      }
    }
  }
  if first is Some(index) {
    self.replay_from(host, index, store, ctx)
  }
  active
}

///|
/// Every pass reads its own VM context. Descendants finish before writeback,
/// then binding and text resolution can see what the children changed.
fn NestedInstance::evaluate(
  self : NestedInstance,
  host : Frame,
  path : String,
  store : VmStore,
  parent_ctx : Array[Int32],
  queue : EventQueue?,
  step : NestedStep,
) -> Array[EventRecord] {
  if host.num(self.spec.id, 895, 0.0) != 0.0 {
    return []
  }
  let { scene, board, .. } = self
  let { frame, nested, lists, text_inputs, .. } = scene
  self.sync_local_vms(host, store)
  let syncs = match step {
    Advance(_, deferred~, ..) =>
      self.duration_syncs(store.ease_clock.step, deferred)
    _ => []
  }
  let ctx = self.effective_vm_context(store, parent_ctx)
  frame.apply_bindings(board, store, ctx)
  let seek = step is Seek(_, ..)
  let live = step is Advance(_, ..)
  if !seek {
    sync_text_inputs(frame, text_inputs)
  }
  if live {
    stage_nested_remaps(nested, frame)
  }
  let previous = queue.map(q => q.enter_focus(self.scene.scope_id))
  let source = if seek { "" } else { self.source_path(path) }
  let events = EventPass::new(board, frame, nested, source, queue)
  let mut sampled : JoystickSample? = None
  match step {
    Settle => {
      let active = self.settle_machines(host, events, store, ctx)
      ignore(
        events.run_children(
          lists,
          active,
          SettleChildren,
          frame.compute_collapsed(),
          store,
          ctx,
        ),
      )
    }
    Advance(time, ..) | Seek(time, ..) => {
      let sequence = store.seq
      if self.local_time(host, time, seek~) is Some(dt) {
        if live && dt > 0.0 {
          advance_text_inputs_blink(text_inputs, dt)
        }
        let active = self.sample_animations(
          host,
          events,
          dt,
          store,
          ctx,
          seek~,
          deferred=syncs,
        )
        sampled = scene.sample_joysticks(
          board,
          store,
          ctx,
          sequence,
          stage=live,
        )
        let flags = frame.compute_collapsed()
        if seek {
          scene.seek_children(dt, active is Some(_), flags, store, ctx)
        } else {
          ignore(
            events.run_children(
              lists,
              active,
              AdvanceChildren(dt, syncs),
              flags,
              store,
              ctx,
            ),
          )
        }
      }
    }
  }
  if queue is Some(q) && previous is Some(scope) {
    q.restore_focus(scope)
  }
  self.flush_writebacks(store, ctx)
  scene.finish_bindings(board, store, ctx, sampled, refresh_remaps=!live)
  let settle_after = match step {
    Seek(_, settle~) | Advance(_, settle~, ..) => settle
    Settle => false
  }
  if live && !board.joysticks.is_empty() {
    settle_joystick_remaps(
      frame,
      nested,
      board.joystick_remaps,
      store,
      ctx,
      settle=settle_after,
    )
  }
  sync_text_inputs(frame, text_inputs)
  if settle_after {
    let extra = self.evaluate(host, path, store, parent_ctx, queue, Settle)
    events.bubble_out.append(extra)
  } else {
    if live {
      self.adopt_remap_time(host)
    }
    frame.update_text_paths(board.media)
  }
  events.bubble_out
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
  for sm in self.scene.machines {
    for c in sm.cursors {
      c.park_durations()
    }
  }
  by_scope[self.scene.scope_id] = { active, globals, }
  for child in self.scene.nested {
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
  guard by_scope.get(self.scene.scope_id) is Some(kept) else { return }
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
  for sm in self.scene.machines {
    for c in sm.cursors {
      c.unpark_durations(remap)
    }
  }
  for child in self.scene.nested {
    child.restore_durations(store, by_scope)
  }
}

///|
fn NestedInstance::reset(self : NestedInstance) -> Unit {
  self.scene.clear_pose_for_seek(self.board)
  // A restarted instance binds anew, which starts every interpolator over.
  self.scene.frame.eases.clear()
  self.scene.restore_joystick_overrides()
  self.scene.pointer_state.clear()
  self.scene.clear_scroll_input(0.0)
  self.scene.restore_text_inputs()
  self.scene.layout_anim.reset()
  self.cumulated_seconds = 0.0
  for anim in self.animations {
    match anim.runtime {
      Machine(sm) => {
        for i, layer in sm.machine.layers {
          let current = sm.cursors[i]
          current.restart_eases()
          sm.cursors[i] = Cursor::new(
            layer,
            focus=current.focus,
            scope=current.focus_scope,
            eases=current.eases,
            changes=self.scene.frame.triggers.clock,
          )
        }
        for i, inp in sm.machine.inputs {
          sm.values[i] = inp.initial
        }
        sm.synced_inputs.clear()
      }
      Simple(simple) => simple.clock.reset()
      Remap(_) | Inactive => ()
    }
  }
  self.scene.each_child((child, _) => child.reset())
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
/// Resolve child transform, origin override and layout size override for a
/// NestedArtboard (92), NestedArtboardLeaf (451), or NestedArtboardLayout (452).
fn resolve_nested_host_transform(
  f : Frame,
  id : Int32,
  inst : NestedInstance,
  nested_world : Matrix,
  layout : LayoutSolution,
) -> Placement {
  let kind = f.objects[id].kind
  let child_origin = if inst.spec.origin_override >= 0 {
    let oid = inst.spec.origin_override
    Some((f.num(oid, 1040, 0), f.num(oid, 1041, 0)))
  } else {
    None
  }
  let (ox, oy) = inst.scene.frame.origin(child_origin)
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
    let parent_id = f.parents[id]
    let fit = f.num(id, 538, 0.0).to_int()
    let ax = f.num(id, 644, 0.0)
    let ay = f.num(id, 645, 0.0)
    let cw = inst.scene.frame.num(0, 7, 0.0)
    let ch = inst.scene.frame.num(0, 8, 0.0)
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
  {
    transform: child_transform,
    origin: child_origin,
    size: child_size,
    ltr: true,
  }
}

///|
fn DisplayList::new(store : VmStore?) -> DisplayList {
  { draws: [], bones: [], layouts: [], store, }
}

///|
fn ArtboardSetup::draw_host(
  setup : ArtboardSetup,
  id : Int32,
  board_alpha : Double,
  masks : Array[ClipPath],
  target : DisplayList,
) -> Unit {
  let { frame: f, content_transform, overrides, layout, .. } = setup
  let { media, lists, lists_by_id, nested, nested_by_id, .. } = setup.scene
  let is_list = f.objects[id].kind == 559
  let lookup = if is_list { lists_by_id } else { nested_by_id }
  guard lookup.get(id) is Some(idx) else { return }
  if is_list && lists[idx].rows.is_empty() {
    return
  }
  let (world, alpha) = f.world_with(id, content_transform, overrides)
  let combined_alpha = board_alpha * alpha
  if combined_alpha <= 0 {
    return
  }
  let child_masks = f.ancestor_masks(id, content_transform, masks, overrides)
  if is_list {
    let list = lists[idx]
    for i in ordered_list_row_indices(list, target.store) {
      guard list.rows[i] is Some(row) &&
        !layout.list_row_hidden.contains((id, i)) else {
        continue
      }
      let place = resolve_list_row_transform(
        id,
        i,
        row.inst,
        world,
        layout,
        apply_row_rotation=true,
      )
      row.inst.scene.draw(
        target,
        place~,
        parent_alpha=combined_alpha,
        parent_masks=child_masks,
      )
    }
    return
  }
  let inst = nested[idx]
  let child = resolve_nested_host_transform(f, id, inst, world, layout)
  guard media.meshes.get(id) is Some(plan) else {
    inst.scene.draw(
      target,
      place=child,
      parent_alpha=combined_alpha,
      parent_masks=child_masks,
    )
    return
  }
  guard f.hosted_mesh(
      id,
      inst,
      plan,
      media,
      content_transform,
      overrides,
      child.size,
      child.origin,
    )
    is Some(placement) &&
    !placement.mesh.triangles.is_empty() else {
    return
  }
  let (w, h) = placement.size
  let (ox, oy) = placement.origin
  let offset = pt(ox * w, oy * h)
  let surface = DisplayList::new(target.store)
  let surface_place = {
    ..child,
    transform: { ..identity(), x: offset.x, y: offset.y, },
  }
  inst.scene.draw(surface, place=surface_place)
  // Why: repeated tiles have no unique projected joint or layout position.
  // Keep debug overlays in the same root space as the undeformed board.
  let to_parent = child.transform.concat({
    ..identity(),
    x: -offset.x,
    y: -offset.y,
  })
  for bone in surface.bones {
    let at = to_parent.apply(pt(bone.x, bone.y))
    let tip = to_parent.apply(pt(bone.tip_x, bone.tip_y))
    target.bones.push({ x: at.x, y: at.y, tip_x: tip.x, tip_y: tip.y, })
  }
  for box in surface.layouts {
    let at = to_parent.apply(pt(box.x, box.y))
    target.layouts.push({ ..box, x: at.x, y: at.y, })
  }
  if !surface.draws.is_empty() {
    target.draws.push({
      masks: child_masks,
      id: -1,
      transform: placement.transform,
      opacity: combined_alpha,
      paths: [],
      paints: [],
      text: None,
      image: None,
      surface: Some({
        width: w,
        height: h,
        mesh: placement.mesh,
        blend: f.num(id, 23, 3).to_int(),
        draws: surface.draws,
      }),
    })
  }
}

///|
fn Scene::draw(
  self : Scene,
  target : DisplayList,
  place~ : Placement = Placement::root(),
  parent_alpha~ : Double = 1.0,
  parent_masks~ : Array[ClipPath] = [],
) -> Unit {
  let board_alpha = parent_alpha * self.frame.num(0, 18, 1).clamp(min=0, max=1)
  if board_alpha <= 0.0 {
    return
  }
  let setup = self.setup(place)
  let { frame: f, layout, overrides, collapsed, content_transform, .. } = setup
  let { is_root, order, .. } = self
  let { bones: bones_out, layouts: layouts_out, .. } = target
  f.collect_bones(
    content_transform, board_alpha, overrides, collapsed, bones_out,
  )
  if !layout.boxes.is_empty() {
    for id in 1..<f.objects.length() {
      let k = f.objects[id].kind
      guard (is_layout_provider_kind(k) || is_participant_host_kind(k)) &&
        !layout.hidden.contains(id) &&
        !is_collapsed(collapsed, id) &&
        layout.boxes.get(id) is Some((bx, by, bw, bh)) else {
        continue
      }
      let (lx, ly) = if is_layout_provider_kind(k) {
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
  let effective_masks = setup.masks(parent_masks)
  setup.draw_element(
    0,
    board_alpha,
    effective_masks,
    target,
    sized_root=place.size is Some(_),
  )
  for id in f.ordered_drawables(order) {
    if is_collapsed(collapsed, id) ||
      layout.hidden.contains(id) ||
      (int_field(f.objects[id], 129, 0) & 1) != 0 {
      continue
    }
    setup.draw_element(id, board_alpha, effective_masks, target)
  }
}

///|
fn EventQueue::enter_focus(self : EventQueue, scope : Int32) -> Int32 {
  let prev = self.focus.active_scope
  self.focus.active_scope = scope
  prev
}

///|
fn EventQueue::restore_focus(self : EventQueue, prev : Int32) -> Unit {
  self.focus.active_scope = prev
}

///|
fn NestedInstance::source_path(
  self : NestedInstance,
  parent_path : String,
) -> String {
  if self.list_row_key >= 0 {
    parent_path
  } else {
    join_source_path(parent_path, nested_path_label(self))
  }
}

///|
fn NestedInstance::flush_writebacks(
  self : NestedInstance,
  store : VmStore,
  context : Array[Int32],
) -> Unit {
  if self.board.has_nested_vm_writeback &&
    (!self.scene.nested.is_empty() || !self.scene.lists.is_empty()) {
    ignore(self.scene.flush_writebacks(store, context))
  }
}

///|
fn NestedInstance::sample_animations(
  self : NestedInstance,
  host : Frame,
  events : EventPass,
  time : Double,
  store : VmStore,
  context : Array[Int32],
  seek~ : Bool = false,
  deferred~ : HostSyncs = [],
) -> MachineInstance? {
  let board = self.board
  let mut active = None
  for anim in self.animations {
    let spec = anim.spec
    match anim.runtime {
      Machine(sm) => {
        active = Some(sm)
        sync_nested_inputs(host, spec, sm)
        let step = events.machine(sm, store, context)
        if seek {
          // Why: entry transitions resolve at zero before positioning the active states.
          step.advance_hosted(0, scrubbing=true)
          if time > 0 {
            step.advance_hosted(time, scrubbing=true)
          }
        } else {
          step.advance_hosted(time, deferred~)
        }
      }
      Simple(simple) => {
        guard board.clips.get(simple.clip_index) is Some(_) else { continue }
        let playing = host.num(spec.id, 201, 0) != 0
        let speed = host.num(spec.id, 199, 1)
        let dt = if playing { time } else { 0.0 }
        events.advance_clip(
          simple.clock,
          simple.clip_index,
          dt,
          speed,
          nested_simple=true,
        )
        self.apply_simple_pose(host, spec, simple, store, context)
      }
      Remap(state) =>
        if seek || store.ease_clock.live() || state.pending is Unapplied {
          let keyed = host.num(spec.id, 202, 0)
          if seek || keyed != state.before_keys {
            state.time = keyed
          }
          self.apply_remap(host, spec, state, store, context)
        }
      Inactive => ()
    }
  }
  active
}

///|
/// A trigger lookup skips same-name values. Reads and writes take the first
/// declared input of any kind.
fn NestedInstance::input_named(
  self : NestedInstance,
  name : String,
  trigger_only~ : Bool = false,
) -> (MachineInstance, NestedAnimSpec, Int32)? {
  for anim in self.animations {
    guard anim.runtime is Machine(sm) else { continue }
    for i, info in sm.machine.inputs {
      if info.name == name && (!trigger_only || info.kind == "trigger") {
        return Some((sm, anim.spec, i))
      }
    }
  }
  None
}
