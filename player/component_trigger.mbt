///|
/// Why: a view model rebind replaces the store and its change sequence.
/// Component triggers belong to the artboard and survive that replacement.
priv struct TriggerChanges {
  mut clock : UInt64
  latest : Map[Int32, UInt64]
}

///|
fn TriggerChanges::new() -> TriggerChanges {
  { clock: 0UL, latest: Map([]), }
}

///|
fn Frame::fire_component_trigger(self : Frame, id : Int32) -> Unit {
  self.pose[(id, 870)] = @rive.Uint(self.uint(id, 870, 0U) + 1U)
  self.triggers.clock += 1UL
  self.triggers.latest[id] = self.triggers.clock
}

///|
fn Frame::component_trigger_fired(
  self : Frame,
  id : Int32,
  baseline : UInt64,
) -> Bool {
  self.triggers.latest.get(id) is Some(at) && at > baseline
}

///|
fn Frame::find_component_trigger(self : Frame, name : String) -> Int32? {
  if name == "" {
    return None
  }
  for id in 1..<self.objects.length() {
    let obj = self.objects[id]
    if obj.kind == 613 && text(obj, 4) == name {
      return Some(id)
    }
  }
  None
}

///|
fn ComponentBindSpec::targets_component_trigger(
  self : ComponentBindSpec,
  frame : Frame,
) -> Bool {
  self.property == 870 &&
  frame.objects.get(self.target) is Some(obj) &&
  obj.kind == 613
}

///|
fn trigger_relay_sync(
  source_seq : UInt64,
  target_count : UInt32,
  step : UInt64,
) -> BindSync {
  { source_seq, target_value: @rive.Uint(target_count), inputs: [], step, }
}

///|
/// Why: the two counters may already differ at bind time. Capture both
/// baselines first and relay later changes as single pulses.
fn apply_trigger_relay(
  frame : Frame,
  store : VmStore,
  bind : ComponentBindSpec,
  inst_id : Int32,
  prop_idx : Int32,
  cell : VmCell,
  synced : BindSync?,
) -> BindSync {
  let step = store.ease_clock.step
  let mut target_count = frame.uint(bind.target, 870, 0U)
  guard synced is Some(s) else {
    return trigger_relay_sync(cell.changed_seq, target_count, step)
  }
  let to_target = ((bind.flags & 1) == 0 || (bind.flags & 2) != 0) &&
    (bind.flags & 4) == 0
  let to_source = (bind.flags & 1) == 1 || (bind.flags & 2) != 0
  let source_fired = cell.changed_seq != s.source_seq
  let target_fired = @rive.Uint(target_count) != s.target_value
  // Why: when both sides fire, bit 3 gives the model priority. Relaying
  // both ways would echo the first pulse back to its sender.
  match
    (
      to_target && source_fired,
      to_source && target_fired,
      (bind.flags & 8) == 0,
    ) {
    (true, false, _) | (true, true, false) => {
      frame.fire_component_trigger(bind.target)
      target_count = target_count + 1U
    }
    (false, true, _) | (true, true, true) =>
      store.fire_trigger_cell(inst_id, prop_idx)
    _ => ()
  }
  trigger_relay_sync(cell.changed_seq, target_count, step)
}
