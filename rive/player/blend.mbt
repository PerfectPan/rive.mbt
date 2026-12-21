///|
priv struct BlendSource {
  clip : Int32
  // 1D uses a threshold. Direct uses a percentage, numeric input, or VM bindable.
  position : Double
  input : Int32
  bindable : BindableSpec?
}

///|
/// One sampled source in a state-machine layer. Direct blends apply weights in
/// order and need not sum to one.
#derive(ToJson)
pub struct Contribution {
  layer : Int32
  clip : Int32
  weight : Double
  frame : Double
}

///|
fn extend_range(
  inputs : Array[InputInfo],
  id : Int32,
  v : Double,
) -> Unit raise {
  guard inputs.get(id) is Some(input) && input.kind == "number" else {
    fail("a blend must reference a numeric input")
  }
  if input.range.is_empty() {
    input.range.push(v)
    input.range.push(v)
  } else {
    input.range[0] = input.range[0].min(v)
    input.range[1] = input.range[1].max(v)
  }
}

///|
fn State::validate_blend(
  self : State,
  inputs : Array[InputInfo],
  nclips : Int32,
) -> Unit raise {
  if self.kind != 73 && self.kind != 76 && self.kind != 528 {
    return
  }
  // An empty blend is a valid pass-through state, used by the exporter.
  // A BlendAnimation with omitted 165 (clip == -1) stands for Rive's empty
  // animation: it participates in weights without indexing a real clip.
  // A BlendState1DInput with omitted 167 (driver == -1) evaluates at 0.0.
  if self.kind == 76 && self.driver >= 0 {
    guard inputs.get(self.driver) is Some(input) && input.kind == "number" else {
      fail("a blend must reference a numeric input")
    }
  }
  for s in self.sources {
    guard s.clip == -1 || (s.clip >= 0 && s.clip < nclips) else {
      fail("invalid blend animation")
    }
    if self.kind == 76 && self.driver >= 0 {
      extend_range(inputs, self.driver, s.position)
    } else if self.kind == 73 && s.input >= 0 {
      extend_range(inputs, s.input, 0)
      extend_range(inputs, s.input, 100)
    }
  }
}

///|
/// The bindables a blend state reads as values: the driver of a view model 1D
/// blend and the sources of a direct blend that are bound to one.
fn State::value_bindables(self : State) -> Array[BindableSpec] {
  let out : Array[BindableSpec] = []
  match self.driver_bindable {
    Some(b) => out.push(b)
    None => ()
  }
  for source in self.sources {
    match source.bindable {
      Some(b) => out.push(b)
      None => ()
    }
  }
  out
}

///|
fn State::length(
  self : State,
  clips : Array[@rive.Clip],
  source : Int32,
) -> Double {
  let index = match self.sources.get(source) {
    Some(child) => child.clip
    None => self.clip
  }
  match clips.get(index) {
    Some(clip) => clip.duration_seconds()
    None => 0.0
  }
}

///|
fn bindable_number(dv : DataVal) -> Double {
  match dv {
    Number(v) if v.is_finite() => v
    UintVal(u) => u.to_double()
    _ => 0.0
  }
}

///|
/// Animation order is observable. Equal thresholds select every child at that
/// threshold, so never sort or deduplicate the authored source list here.
///
/// A bindable driver or source reads the clone its state machine instance
/// keeps of it, in `sites`, rather than the cell it is bound to. `order` is
/// the side of the frame's advance it shows, as in `read_stored_bindable`.
fn State::weights(
  self : State,
  values : Array[Double],
  store : VmStore,
  vm_context : Array[Int32],
  sites~ : Map[(Int32, Int32, Int32, Int32), EaseSite]? = None,
  order~ : Int32 = EASE_KEYFRAME,
) -> Array[Double] {
  if self.sources.is_empty() {
    return []
  }
  if self.kind == 73 {
    return self.sources.map(s => {
      let value = if s.bindable is Some(b) {
        bindable_number(
          read_stored_bindable(b, store, vm_context, sites, order~),
        )
      } else if s.input >= 0 {
        match values.get(s.input) {
          Some(v) if v.is_finite() => v
          _ => 0.0
        }
      } else {
        s.position
      }
      if value.is_finite() {
        (value / 100.0).clamp(min=0, max=1)
      } else {
        0.0
      }
    })
  }
  let v = if self.kind == 528 {
    match self.driver_bindable {
      Some(b) =>
        bindable_number(
          read_stored_bindable(b, store, vm_context, sites, order~),
        )
      None => 0.0
    }
  } else if self.driver < 0 {
    0.0
  } else {
    match values.get(self.driver) {
      Some(x) if x.is_finite() => x
      _ => return Array::make(self.sources.length(), 0.0)
    }
  }
  let mut low = 0
  let mut high = self.sources.length() - 1
  while low <= high {
    let mid = low + (high - low) / 2
    let p = self.sources[mid].position
    if p == v {
      low = mid
      break
    }
    if p < v {
      low = mid + 1
    } else {
      high = mid - 1
    }
  }
  let left = self.sources.get(low - 1)
  let right = self.sources.get(low)
  let t = match (left, right) {
    (Some(a), Some(b)) if a.position != b.position => {
      let raw = (v - a.position) / (b.position - a.position)
      if raw.is_finite() {
        raw.clamp(min=0, max=1)
      } else {
        0.0
      }
    }
    (Some(_), None) => 0.0
    _ => 1.0
  }
  self.sources.map(s => {
    if right is Some(r) && s.position == r.position {
      t
    } else if left is Some(l) && s.position == l.position {
      1.0 - t
    } else {
      0.0
    }
  })
}

///|
/// A reset state restores the first source's first keys. Other keyed
/// properties retain their values at entry, not the values on the last tick.
fn enter_state_pose(
  board : Board,
  frame : Frame,
  state : State,
  cur : Cursor,
  store : VmStore,
  vm_context : Array[Int32],
) -> Unit {
  cur.last_reset = cur.reset_pose
  cur.reset_pose = Map([])
  if !state.reset {
    return
  }
  for i, src in state.sources {
    guard board.clips.get(src.clip) is Some(clip) else { continue }
    let kb = board.clip_key_binds.get(src.clip)
    for ti, track in clip.tracks {
      let key = (track.target, track.property)
      if cur.reset_pose.contains(key) {
        continue
      }
      if i == 0 && track.keys.get(0) is Some(first) {
        cur.reset_pose[key] = resolve_track_key_value(
          kb,
          ti,
          0,
          first.value,
          Some(store),
          vm_context,
          eases=Some(cur.keys_for(previous=false, clip=src.clip)),
        )
      } else {
        cur.reset_pose[key] = frame.value(track.target, track.property)
      }
    }
  }
}

///|
/// Omitted properties on the wire have authored defaults. Starting a mix
/// from the first supplied key instead of these values causes a visible jump.
fn Frame::value(self : Frame, id : Int32, prop : Int32) -> @rive.RivValue {
  if self.pose.get((id, prop)) is Some(v) {
    return v
  }
  if self.objects[id].props.get(prop) is Some(v) {
    return v
  }
  match prop {
    37 => @rive.Color(0xff747474U)
    38 => @rive.Color(0xffffffffU)
    555 => @rive.Color(0xff000000U)
    561 => @rive.Text("")
    593 => @rive.Flag(false)
    16 | 17 | 18 | 46 | 47 | 96 | 99 | 104 | 107 | 172 => @rive.Float32(1)
    123 | 124 | 127 | 307 | 308 => @rive.Float32(0.5)
    305 | 306 => @rive.Float32(100)
    102 | 110 | 112 => @rive.Uint(255U)
    103 | 111 | 113 => @rive.Uint(1U)
    _ =>
      custom_prop_initial(self.objects[id].kind, prop).unwrap_or(
        @rive.Float32(0),
      )
  }
}

///|
/// Snapshot the live blended pose of all properties keyed by the departing and
/// entering states so an interrupted early-exit transition mixes continuously
/// from the exact mid-blend pose without jumping.
fn snapshot_transition_reset(
  board : Board,
  frame : Frame,
  from_state : State,
  to_state : State,
  cur : Cursor,
) -> Unit {
  let snap : Map[(Int32, Int32), @rive.RivValue] = Map([])
  for st in [from_state, to_state] {
    if st.sources.is_empty() {
      if board.clips.get(st.clip) is Some(clip) {
        for track in clip.tracks {
          let key = (track.target, track.property)
          if !snap.contains(key) {
            snap[key] = frame.value(track.target, track.property)
          }
        }
      }
    } else {
      for src in st.sources {
        if board.clips.get(src.clip) is Some(clip) {
          for track in clip.tracks {
            let key = (track.target, track.property)
            if !snap.contains(key) {
              snap[key] = frame.value(track.target, track.property)
            }
          }
        }
      }
    }
  }
  cur.transition_reset = snap
}

///|
fn transition_ease(arc : Arc, factor : Double) -> Double {
  match arc.interpolator {
    Some(interp) => @rive.ease_factor(@rive.Linear, Some(interp), factor)
    None => factor
  }
}

///|
fn paint_state_pose(
  board : Board,
  frame : Frame,
  values : Array[Double],
  scrubbing : Bool,
  state : State,
  time : Double,
  mix : Double,
  layer : Int32,
  base : Map[(Int32, Int32), @rive.RivValue],
  contributions : Array[Contribution]?,
  store : VmStore,
  vm_context : Array[Int32],
  clock~ : Float? = None,
  clip_clock? : ClipClock,
  eases~ : KeyEases? = None,
  sites~ : Map[(Int32, Int32, Int32, Int32), EaseSite]? = None,
  order~ : Int32 = EASE_KEYFRAME,
) -> (Int32, Double) {
  let clips = board.clips
  if state.sources.is_empty() {
    guard clips.get(state.clip) is Some(c) else { return (-1, 0) }
    let position = match clip_clock {
      Some(active) if !scrubbing => active.position(c)
      _ => None
    }
    let precise = frame_time(time, c, scrubbing, state.speed, reference=clock)
    let at = match position {
      Some(p) => p.frame(precise~)
      None => precise
    }
    if mix != 0.0 {
      frame.apply_clip(
        c,
        at,
        mix,
        position?,
        key_binds?=board.clip_key_binds.get(state.clip),
        store~,
        vm_context~,
        eases~,
      )
    }
    return (state.clip, at)
  }
  let weights = state.weights(values, store, vm_context, sites~, order~)
  if state.reset && mix != 0.0 {
    for k, v in base {
      frame.pose[k] = v
    }
  }
  let mut best = -1.0
  let mut selected = (-1, 0.0)
  for i, child in state.sources {
    guard clips.get(child.clip) is Some(clip) else { continue }
    let at = frame_time(time, clip, scrubbing, state.speed, reference=clock)
    let weight = weights[i] * mix
    if weight != 0.0 {
      // Each source of a blend is an animation instance of its own only in its
      // clip; the state's instance keeps one table.
      let child_eases : KeyEases? = match eases {
        Some(k) => Some(k.for_clip(child.clip))
        None => None
      }
      frame.apply_clip(
        clip,
        at,
        weight,
        key_binds?=board.clip_key_binds.get(child.clip),
        store~,
        vm_context~,
        eases=child_eases,
      )
    }
    if contributions is Some(list) {
      list.push({ layer, clip: child.clip, weight, frame: at, })
    }
    if weights[i] > best {
      best = weights[i]
      selected = (child.clip, at)
    }
  }
  selected
}

///|
fn evaluate_layer_pose(
  board : Board,
  frame : Frame,
  values : Array[Double],
  scrubbing : Bool,
  layer : Layer,
  cur : Cursor,
  i : Int32,
  contributions : Array[Contribution]?,
  store : VmStore,
  vm_context : Array[Int32],
  order~ : Int32 = EASE_KEYFRAME,
) -> (Int32, Double) {
  let mut mix = 1.0
  // Why: the values captured when a mix starts are restored until its
  // transition completes, also after a duration of zero has ended the mix.
  for k, v in cur.transition_reset {
    frame.pose[k] = v
  }
  if cur.previous >= 0 &&
    cur.mix < 1.0 &&
    layer.states.get(cur.previous) is Some(prev) {
    let (from_mix, eased_mix) = match cur.active_transition {
      Some(arc) =>
        (
          if cur.mix_from == 0.0 {
            // Zero stays zero: elastic curves can map 0 slightly above it.
            0.0
          } else {
            transition_ease(arc, cur.mix_from)
          },
          transition_ease(arc, cur.mix),
        )
      None => (cur.mix_from, cur.mix)
    }
    if from_mix != 0.0 {
      ignore(
        paint_state_pose(
          board,
          frame,
          values,
          scrubbing,
          prev,
          cur.previous_time,
          from_mix,
          i,
          cur.last_reset,
          contributions,
          store,
          vm_context,
          clock=Some(cur.previous_time32),
          eases=Some(cur.keys_for(previous=true, clip=prev.clip)),
          sites=Some(cur.eases),
          order~,
        ),
      )
    }
    mix = eased_mix
  }
  paint_state_pose(
    board,
    frame,
    values,
    scrubbing,
    layer.states[cur.selected],
    cur.elapsed,
    mix,
    i,
    cur.reset_pose,
    contributions,
    store,
    vm_context,
    clock=Some(cur.elapsed32),
    clip_clock=cur.clip_clock,
    eases=Some(
      cur.keys_for(previous=false, clip=layer.states[cur.selected].clip),
    ),
    sites=Some(cur.eases),
    order~,
  )
}

///|
fn evaluate_machine_pose(
  board : Board,
  frame : Frame,
  m : Machine,
  cursors : Array[Cursor],
  values : Array[Double],
  nested : Array[NestedInstance],
  source_path : String,
  scrubbing : Bool,
  tick : Double?,
  active_clips : Array[Int32]?,
  active_frames : Array[Double]?,
  contributions : Array[Contribution]?,
  store : VmStore,
  vm_context : Array[Int32],
  queue : EventQueue?,
  local_pending : Array[EventRecord],
  bubble_out : Array[EventRecord],
  held~ : HeldEvents,
  deferred~ : HostSyncs = [],
) -> Unit {
  if !m.ease_bindables.is_empty() {
    // The layers of a state machine instance share one table of bindable
    // sites, so each table is swept once, not once per layer.
    let mut swept : Map[(Int32, Int32, Int32, Int32), EaseSite] = Map([])
    for cur in cursors {
      if !physical_equal(cur.eases, swept) {
        ease_sweep(cur.eases, store, vm_context, m.ease_bindables)
        swept = cur.eases
      }
    }
  }
  // Why: upstream's blend states read each bindable while its layers advance,
  // before the frame advances their binds, and read them again only when the
  // transition search after that advance changes a state.
  let driver_order = if tick is Some(dt) && dt > 0.0 {
    EASE_KEYFRAME
  } else {
    EASE_CONDITION
  }
  for i, layer in m.layers {
    let cur = cursors[i]
    let before = match contributions {
      Some(list) => list.length()
      None => 0
    }
    if tick is Some(dt) {
      cur.refresh_transition(layer, board.clips, store, vm_context, deferred~)
      if cur.advance(dt, state=layer.states[cur.selected], clips=board.clips)
        is Some(done_arc) &&
        !scrubbing {
        if queue is Some(q) {
          execute_fire_actions(
            board,
            frame,
            m,
            values,
            nested,
            source_path,
            1,
            done_arc.fire_actions,
            done_arc.actions,
            store,
            vm_context,
            q,
            local_pending,
            bubble_out,
            held~,
          )
        }
      }
      let active = layer.states[cur.selected]
      if dt > 0.0 &&
        active.sources.is_empty() &&
        board.clips.get(active.clip) is Some(clip) {
        if scrubbing {
          cur.clip_clock.seek(clip, cur.elapsed, active.speed)
        } else {
          advance_clip_clock_callbacks(
            cur.clip_clock,
            board,
            frame,
            nested,
            source_path,
            active.clip,
            dt,
            active.speed,
            queue,
            local_pending,
            bubble_out,
          )
        }
      }
    }
    // The departing state applies once at its last frame. The new state
    // can depend on that pose even for a zero-duration transition.
    let mut result = evaluate_layer_pose(
      board,
      frame,
      values,
      scrubbing,
      layer,
      cur,
      i,
      contributions,
      store,
      vm_context,
      order=driver_order,
    )
    if tick is Some(_) {
      // The reference layer checks its zero-based iteration counter after
      // applying a transition. Stop after index 100 even for a cyclic graph.
      let used_triggers : Set[Int32] = Set([])
      for _ in 0..<101 {
        // Why: actions of a transition taken earlier in this frame can change
        // the bound duration of the next one.
        cur.refresh_transition(layer, board.clips, store, vm_context, deferred~)
        guard cur.transition(
            board,
            frame,
            layer,
            values,
            board.clips,
            store,
            vm_context,
            used_triggers~,
          )
          is Some((from_idx, arc)) else {
          break
        }
        let from_state = layer.states[from_idx]
        let to_state = layer.states[cur.selected]
        if !cur.transition_completed {
          snapshot_transition_reset(board, frame, from_state, to_state, cur)
        } else {
          cur.transition_reset.clear()
        }
        if !scrubbing {
          if queue is Some(q) {
            execute_fire_actions(
              board,
              frame,
              m,
              values,
              nested,
              source_path,
              1,
              from_state.fire_actions,
              from_state.actions,
              store,
              vm_context,
              q,
              local_pending,
              bubble_out,
              held~,
            )
            execute_fire_actions(
              board,
              frame,
              m,
              values,
              nested,
              source_path,
              0,
              to_state.fire_actions,
              to_state.actions,
              store,
              vm_context,
              q,
              local_pending,
              bubble_out,
              held~,
            )
            execute_fire_actions(
              board,
              frame,
              m,
              values,
              nested,
              source_path,
              0,
              arc.fire_actions,
              arc.actions,
              store,
              vm_context,
              q,
              local_pending,
              bubble_out,
              held~,
            )
            if cur.transition_completed {
              execute_fire_actions(
                board,
                frame,
                m,
                values,
                nested,
                source_path,
                1,
                arc.fire_actions,
                arc.actions,
                store,
                vm_context,
                q,
                local_pending,
                bubble_out,
                held~,
              )
            }
            // Why: report keys crossed on entry before another transition
            // can replace this state and reset its callback clock.
            if cur.elapsed > 0.0 &&
              to_state.sources.is_empty() &&
              to_state.clip >= 0 {
              advance_clip_clock_callbacks(
                cur.clip_clock,
                board,
                frame,
                nested,
                source_path,
                to_state.clip,
                cur.elapsed,
                to_state.speed,
                Some(q),
                local_pending,
                bubble_out,
              )
            }
          }
        }
        if contributions is Some(list) {
          list.truncate(before)
        }
        enter_state_pose(board, frame, to_state, cur, store, vm_context)
        result = evaluate_layer_pose(
          board,
          frame,
          values,
          scrubbing,
          layer,
          cur,
          i,
          contributions,
          store,
          vm_context,
          order=driver_order,
        )
        // Why: `updateState` keeps searching within one frame only while the
        // mix just started allows an early exit.
        if !cur.can_interrupt() {
          break
        }
      }
    }
    let (id, at) = result
    if active_clips is Some(clips_out) {
      clips_out.push(id)
    }
    if active_frames is Some(frames_out) {
      frames_out.push(at)
    }
  }
}

///|
fn machine_can_transition(
  board : Board,
  frame : Frame,
  m : Machine,
  cursors : Array[Cursor],
  values : Array[Double],
  clips : Array[@rive.Clip],
  store : VmStore,
  vm_context : Array[Int32],
) -> Bool {
  for i, layer in m.layers {
    let cur = cursors[i]
    let state = layer.states[cur.selected]
    if cur.next(board, frame, layer, values, state, clips, store, vm_context)
      is Some(_) {
      if cur.can_interrupt() {
        return true
      }
    }
  }
  false
}
