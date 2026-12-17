///|
/// Why: the initial zero-time evaluation must show the authored pose. An
/// input-only evaluation between frames must not mix that pose in again.
priv enum RemapPending {
  Unapplied
  Changed
  Applied
}

///|
priv struct NestedRemapState {
  mut before_keys : Double
  mut time : Double
  mut pending : RemapPending
  mut moved : Bool
}

///|
/// Why: keyed numeric values blend at single precision. Whether the result
/// changed determines if the joystick needs another update pass.
fn NestedRemapState::mix_value(
  self : NestedRemapState,
  property : Int32,
  current : @rive.RivValue,
  value : @rive.RivValue,
  weight : Double,
) -> @rive.RivValue {
  match (current, value) {
    (@rive.Float32(x), @rive.Float32(y)) => {
      let w = Float::from_double(weight)
      let before = Float::from_double(x)
      let after = before * (1.0 - w) + Float::from_double(y) * w
      if property is (13 | 14 | 15 | 16 | 17) && before != after {
        self.moved = true
      }
      @rive.Float32(after.to_double())
    }
    _ => crossfade(current, value, weight)
  }
}

///|
/// Why: bindings and joysticks run earlier here than in the native update
/// pass. Snapshot their writes so a later key from the parent timeline can
/// still take effect during the advance.
fn stage_nested_remaps(
  nested : Array[NestedInstance],
  host_frame : Frame,
  ids? : Set[Int32],
) -> Unit {
  if ids is Some(set) && set.is_empty() {
    return
  }
  for inst in nested {
    for anim in inst.animations {
      guard anim.runtime is Remap(state) else { continue }
      if ids is Some(set) && !set.contains(anim.spec.id) {
        continue
      }
      state.before_keys = host_frame.num(anim.spec.id, 202, 0.0)
    }
  }
}

///|
fn NestedInstance::apply_remap(
  self : NestedInstance,
  host : Frame,
  spec : NestedAnimSpec,
  state : NestedRemapState,
  store : VmStore,
  vm_context : Array[Int32],
) -> Unit {
  state.moved = state.pending is Unapplied
  state.pending = Applied
  let mix = host.num(spec.id, 200, 1.0).clamp(min=0.0, max=1.0)
  guard mix > 0.0 else { return }
  let index = spec.animation_id
  let clip = self.board.clips[index]
  let seconds = global_to_local_seconds(
    clip,
    clip.duration_seconds() * state.time,
  )
  let frame = seconds * clip.fps.to_double()
  self.frame.apply_clip(
    clip,
    if clip.quantize {
      frame.floor()
    } else {
      frame
    },
    mix,
    key_binds?=self.board.clip_key_binds.get(index),
    store~,
    vm_context~,
    eases=Some(
      self.frame.key_eases(nested_ease_site(spec.id, remap=true), index),
    ),
    remap=state,
  )
}

///|
fn NestedInstance::adopt_remap_time(
  self : NestedInstance,
  host : Frame,
) -> Unit {
  for anim in self.animations {
    guard anim.runtime is Remap(state) else { continue }
    let time = host.num(anim.spec.id, 202, 0.0)
    if time != state.time {
      state.time = time
      state.pending = Changed
    }
  }
}

///|
/// Why: replaying a state machine would advance it, and a partial mix would
/// count twice. An earlier remap must wait too, or it would win out of order.
fn NestedInstance::reapply_start(self : NestedInstance, host : Frame) -> Int32? {
  let mut first = None
  for i = self.animations.length() - 1; i >= 0; i = i - 1 {
    let anim = self.animations[i]
    if anim.spec.kind is StateMachine {
      break
    }
    let mix = host.num(anim.spec.id, 200, 1.0)
    if mix != 0.0 && mix != 1.0 {
      break
    }
    if anim.runtime is Remap({ pending: Changed, .. }) {
      first = Some(i)
    }
  }
  first
}

///|
fn NestedInstance::replay_from(
  self : NestedInstance,
  parent_frame : Frame,
  start : Int32,
  store : VmStore,
  vm_context : Array[Int32],
) -> Unit {
  for i in start..<self.animations.length() {
    let anim = self.animations[i]
    match anim.runtime {
      Remap(state) =>
        self.apply_remap(parent_frame, anim.spec, state, store, vm_context)
      Simple(simple) =>
        apply_nested_simple_pose(
          self.board,
          self.frame,
          parent_frame,
          anim.spec,
          simple,
          self.board.clips[simple.clip_index],
          store~,
          vm_context~,
        )
      Machine(_) | Inactive => ()
    }
  }
}

///|
/// Why: a joystick can change a remap that drives a second one. Upstream's
/// StateMachineInstance::advanceAndApply bounds those updates at five.
const MAX_REMAP_SETTLE_PASSES : Int32 = 5

///|
fn settle_joystick_remaps(
  host_frame : Frame,
  nested : Array[NestedInstance],
  keyed : Set[Int32],
  store : VmStore,
  vm_context : Array[Int32],
  settle~ : Bool = true,
) -> Unit {
  if keyed.is_empty() {
    return
  }
  let collapsed = host_frame.compute_collapsed()
  for _ in 0..<MAX_REMAP_SETTLE_PASSES {
    let mut replayed = false
    for inst in nested {
      if !is_collapsed(collapsed, inst.spec.id) &&
        inst.settle_remap_chain(host_frame, keyed, settle, store, vm_context) {
        replayed = true
      }
    }
    if !replayed {
      break
    }
  }
}

///|
/// Why: process the dependent animations together and descend once per child.
/// Following every keyed track separately multiplies work at each level.
fn NestedInstance::settle_remap_chain(
  self : NestedInstance,
  parent_frame : Frame,
  keyed : Set[Int32],
  settle : Bool,
  store : VmStore,
  parent_ctx : Array[Int32],
) -> Bool {
  if parent_frame.num(self.spec.id, 895, 0.0) != 0.0 {
    return false
  }
  let vm_context = self.effective_vm_context(store, parent_ctx)
  self.adopt_remap_time(parent_frame)
  let mut applied = false
  let mut repeat = false
  for anim in self.animations {
    if anim.runtime is Remap(state) && keyed.contains(anim.spec.id) {
      // Why: a direct joystick update reaches the child even at partial
      // weight. If it first dirtied a clean transform after the advance,
      // the host still needs a pass to propagate that change.
      let was_dirty = state.moved
      self.apply_remap(parent_frame, anim.spec, state, store, vm_context)
      repeat = repeat || (settle && !was_dirty && state.moved)
      applied = true
    }
  }
  if settle && self.reapply_start(parent_frame) is Some(first) {
    self.replay_from(parent_frame, first, store, vm_context)
    repeat = true
    applied = true
  }
  if !applied {
    return false
  }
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
      vm_context,
      self.applied_once,
      self.bind_sync,
      refresh_remaps=false,
    )
  }
  let collapsed = self.frame.compute_collapsed()
  for child in self.nested {
    if !is_collapsed(collapsed, child.spec.id) &&
      child.settle_remap_chain(
        self.frame,
        self.board.joystick_remaps,
        settle,
        store,
        vm_context,
      ) {
      repeat = true
    }
  }
  repeat
}
