///|
#derive(ToJson)
pub struct InputInfo {
  name : String
  kind : String
  initial : Double
  range : Array[Double]
}

///|
priv struct Condition {
  input : Int32
  op : Int32
  target : Double
  kind : Int32
}

///|
priv struct Arc {
  to : Int32
  flags : Int32
  duration : Double
  exit_time : Double
  exit_source : Int32
  conditions : Array[Condition]
  fire_actions : Array[FireAction]
  actions : Array[ListenerActionSpec]
}

///|
priv struct State {
  kind : Int32
  clip : Int32
  driver : Int32
  speed : Double
  reset : Bool
  sources : Array[BlendSource]
  edges : Array[Arc]
  fire_actions : Array[FireAction]
  actions : Array[ListenerActionSpec]
}

///|
priv struct Layer {
  states : Array[State]
  mut entry : Int32
  mut any : Int32
}

///|
#derive(ToJson)
pub struct Listener {
  target : Int32
  event : Int32
  input : Int32
  action : Int32
  value : Double
}

///|
priv struct Machine {
  name : String
  inputs : Array[InputInfo]
  layers : Array[Layer]
  mut unsupported : String
  listeners : Array[Listener]
  listener_defs : Array[ListenerDef]
  mut event : Int32
  mut target : Int32
  mut cur_listener : ListenerDef?
  mut last_component : Int32
  mut unsupported_listener : Bool
  mut has_fire_trigger : Bool
}

///|
fn Machine::new(obj : @rive.RivObject) -> Machine {
  {
    name: text(obj, 55),
    inputs: [],
    layers: [],
    unsupported: "",
    listeners: [],
    listener_defs: [],
    event: -1,
    target: -1,
    cur_listener: None,
    last_component: 0,
    unsupported_listener: false,
    has_fire_trigger: false,
  }
}

///|
fn is_supported_listener_type(kind : Int32) -> Bool {
  kind == 0 ||
  kind == 1 ||
  kind == 2 ||
  kind == 3 ||
  kind == 4 ||
  kind == 5 ||
  kind == 6
}

///|
fn Machine::read(m : Machine, obj : @rive.RivObject) -> Unit raise {
  let kind = obj.kind
  match kind {
    56 | 58 | 59 => {
      let tag = match kind {
        56 => "number"
        58 => "trigger"
        _ => "boolean"
      }
      let initial = match kind {
        56 => number(obj.props.get(140), 0)
        59 => number(obj.props.get(141), 0)
        _ => 0.0
      }
      m.inputs.push({ name: text(obj, 138), kind: tag, initial, range: [], })
    }
    57 => {
      m.layers.push({ states: [], entry: -1, any: -1, })
      m.last_component = 0
      m.cur_listener = None
    }
    61 | 62 | 63 | 64 | 73 | 76 => {
      guard m.layers.last() is Some(layer) else {
        fail("missing state machine layer")
      }
      if kind == 63 {
        layer.entry = layer.states.length()
      }
      if kind == 62 {
        layer.any = layer.states.length()
      }
      let driver = if kind == 76 {
        match obj.props.get(167) {
          None => -1
          Some(@rive.Uint(v)) if v == 0xFFFF_FFFFU => -1
          Some(@rive.Uint(v)) if v <= 2147483647U => v.reinterpret_as_int()
          _ => fail("a blend must reference a numeric input")
        }
      } else {
        int_field(obj, 167, -1)
      }
      layer.states.push({
        kind,
        clip: int_field(obj, 149, -1),
        driver,
        speed: number(obj.props.get(292), 1),
        reset: (int_field(obj, 536, 0) & 2) != 0,
        sources: [],
        edges: [],
        fire_actions: [],
        actions: [],
      })
      m.last_component = 1
      m.cur_listener = None
    }
    75 | 77 => {
      guard m.layers.last() is Some(layer) && layer.states.last() is Some(state) else {
        fail("blend source without state")
      }
      guard (state.kind == 73 && kind == 77) || (state.kind == 76 && kind == 75) else {
        fail("blend source belongs to wrong state")
      }
      let source = int_field(obj, 298, 0)
      if kind == 77 && source > 1 {
        m.unsupported = "direct data binding"
        return
      }
      let input = if kind == 77 && source == 0 {
        int_field(obj, 168, -1)
      } else {
        -1
      }
      if kind == 77 && source == 0 && input < 0 {
        fail("missing direct blend input")
      }
      let position = if kind == 75 {
        number(obj.props.get(166), 0)
      } else {
        number(obj.props.get(297), 100)
      }
      let clip = match obj.props.get(165) {
        None => -1
        Some(@rive.Uint(v)) if v == 0xFFFF_FFFFU => -1
        Some(@rive.Uint(v)) if v <= 2147483647U => v.reinterpret_as_int()
        _ => fail("invalid blend animation")
      }
      state.sources.push({ clip, input, position, })
    }
    65 | 78 => {
      guard m.layers.last() is Some(layer) && layer.states.last() is Some(state) else {
        fail("transition without state")
      }
      if int_field(obj, 349, 1) != 1 || obj.props.contains(350) {
        m.unsupported = "transition interpolation"
      }
      state.edges.push({
        to: int_field(obj, 151, -1),
        flags: int_field(obj, 152, 0),
        duration: number(obj.props.get(158), 0),
        exit_time: number(obj.props.get(160), 0),
        exit_source: int_field(obj, 171, -1),
        conditions: [],
        fire_actions: [],
        actions: [],
      })
      m.last_component = 2
      m.cur_listener = None
    }
    68 | 70 | 71 => {
      guard m.layers.last() is Some(layer) &&
        layer.states.last() is Some(state) &&
        state.edges.last() is Some(edge) else {
        fail("condition without transition")
      }
      edge.conditions.push({
        kind,
        input: int_field(obj, 155, -1),
        op: int_field(obj, 156, 0),
        target: number(obj.props.get(157), 0),
      })
    }
    169 | 614 => {
      let fa : FireAction = {
        kind,
        occurs: int_field(obj, 393, 0),
        event_id: if kind == 169 {
          int_field(obj, 392, -1)
        } else {
          -1
        },
      }
      if kind == 614 {
        m.has_fire_trigger = true
      }
      if m.layers.last() is Some(layer) && layer.states.last() is Some(state) {
        if m.last_component == 2 && state.edges.last() is Some(edge) {
          edge.fire_actions.push(fa)
        } else if m.last_component == 1 {
          state.fire_actions.push(fa)
        }
      }
    }
    114 => {
      let ev = int_field(obj, 225, 0)
      let tgt = int_field(obj, 224, -1)
      let phase = int_field(obj, 535, 0)
      let event_id = int_field(obj, 399, -1)
      m.event = ev
      m.target = tgt
      if !is_supported_listener_type(ev) ||
        tgt < 0 ||
        phase != 0 ||
        obj.props.contains(868) {
        m.unsupported_listener = true
        m.event = -1
        m.cur_listener = None
      } else {
        let def : ListenerDef = {
          target: tgt,
          triggers: [{ kind: ev, event_id, button: 0, }],
          actions: [],
        }
        m.listener_defs.push(def)
        m.cur_listener = Some(def)
      }
    }
    654 => {
      let tgt = int_field(obj, 224, -1)
      let phase = int_field(obj, 535, 0)
      m.event = -1
      m.target = tgt
      if tgt < 0 || phase != 0 {
        m.unsupported_listener = true
        m.cur_listener = None
      } else {
        let def : ListenerDef = { target: tgt, triggers: [], actions: [], }
        m.listener_defs.push(def)
        m.cur_listener = Some(def)
      }
    }
    658 | 155 | 659 =>
      match m.cur_listener {
        Some(def) =>
          if kind == 659 {
            def.triggers.push({
              kind: 5,
              event_id: int_field(obj, 962, -1),
              button: 0,
            })
          } else {
            let ev = int_field(obj, 965, 0)
            let button = if kind == 155 { int_field(obj, 468, 0) } else { 0 }
            if is_supported_listener_type(ev) {
              def.triggers.push({ kind: ev, event_id: -1, button, })
            } else {
              m.unsupported_listener = true
            }
          }
        None => m.unsupported_listener = true
      }
    660 | 665 | 666 | 669 | 973 => m.unsupported_listener = true
    115 | 117 | 118 | 168 => {
      let flags = int_field(obj, 980, 0)
      let parent_kind = (flags >> 1) & 3
      let occurs = flags & 1
      let action : ListenerActionSpec = if kind == 168 {
        {
          kind: 168,
          occurs,
          input: -1,
          nested_input: -1,
          value: 0.0,
          event_id: int_field(obj, 389, -1),
        }
      } else {
        let input = int_field(obj, 227, -1)
        let nested_input = int_field(obj, 400, -1)
        let value = match kind {
          115 => 1.0
          117 => number(obj.props.get(228), 1)
          _ => number(obj.props.get(229), 0)
        }
        { kind, occurs, input, nested_input, value, event_id: -1, }
      }
      if parent_kind == 1 {
        if m.layers.last() is Some(layer) &&
          layer.states.last() is Some(state) &&
          state.edges.last() is Some(edge) {
          edge.actions.push(action)
        }
      } else if parent_kind == 2 {
        if m.layers.last() is Some(layer) && layer.states.last() is Some(state) {
          state.actions.push(action)
        }
      } else {
        match m.cur_listener {
          Some(def) =>
            if kind == 168 {
              def.actions.push(action)
            } else if action.nested_input >= 0 {
              def.actions.push(action)
            } else {
              let expected = match kind {
                115 => "trigger"
                117 => "boolean"
                _ => "number"
              }
              if m.inputs.get(action.input) is Some(inp) && inp.kind == expected {
                def.actions.push(action)
                if m.event == 2 || m.event == 3 || m.event == 6 {
                  m.listeners.push({
                    target: m.target,
                    event: m.event,
                    input: action.input,
                    action: kind,
                    value: action.value,
                  })
                }
              } else {
                m.unsupported_listener = true
              }
            }
          None => m.unsupported_listener = true
        }
      }
    }
    126 | 487 | 646 => m.unsupported_listener = true
    _ =>
      if m.unsupported.is_empty() {
        let label = @rive.type_name(kind)
        m.unsupported = if label == "" {
          "record " + kind.to_string()
        } else {
          label
        }
      }
  }
}

///|
fn Machine::validate(m : Machine, nclips : Int32) -> Unit raise {
  if !m.unsupported.is_empty() {
    return
  }
  if m.layers.is_empty() {
    m.unsupported = "no layers"
    return
  }
  for layer in m.layers {
    if layer.entry < 0 {
      m.unsupported = "missing entry"
      return
    }
    for state in layer.states {
      // An animation state may intentionally have no timeline (empty pose).
      if state.kind == 61 && state.clip >= nclips {
        fail("animation state references a missing timeline")
      }
      state.validate_blend(m.inputs, nclips)
      for arc in state.edges {
        if arc.exit_source >= state.sources.length() {
          fail("invalid blend exit source")
        }
        if arc.to < 0 || arc.to >= layer.states.length() {
          fail("invalid transition target")
        }
        for cond in arc.conditions {
          guard m.inputs.get(cond.input) is Some(input) else {
            fail("invalid condition input")
          }
          let expected = match cond.kind {
            68 => "trigger"
            71 => "boolean"
            _ => "number"
          }
          if input.kind != expected || cond.op > 5 {
            fail("invalid input condition")
          }
        }
      }
    }
  }
}

///|
fn Condition::matches(c : Condition, values : Array[Double]) -> Bool {
  let v = values[c.input]
  if c.kind == 68 {
    return v != 0
  }
  if c.kind == 71 {
    return if c.op == 0 { v != 0 } else { v == 0 }
  }
  match c.op {
    0 => v == c.target
    1 => v != c.target
    2 => v <= c.target
    3 => v >= c.target
    4 => v < c.target
    _ => v > c.target
  }
}

///|
priv struct Cursor {
  mut selected : Int32
  mut elapsed : Double
  mut duration : Double
  mut progress : Double
  mut previous : Int32
  mut previous_time : Double
  mut hold : Bool
  mut active_transition : Arc?
  mut transition_completed : Bool
  clip_clock : ClipClock
  mut reset_pose : Map[(Int32, Int32), @rive.RivValue]
  mut last_reset : Map[(Int32, Int32), @rive.RivValue]
}

///|
fn Cursor::new(layer : Layer) -> Cursor {
  {
    selected: layer.entry,
    elapsed: 0,
    duration: 0,
    progress: 0,
    previous: -1,
    previous_time: 0,
    hold: false,
    active_transition: None,
    transition_completed: true,
    clip_clock: ClipClock::new(),
    reset_pose: Map([]),
    last_reset: Map([]),
  }
}

///|
fn arc_time(value : Double, relative : Bool, length : Double) -> Double {
  if relative {
    value * length / 100.0
  } else {
    value / 1000.0
  }
}

///|
fn Cursor::next(
  c : Cursor,
  layer : Layer,
  values : Array[Double],
  state : State,
  clips : Array[@rive.Clip],
) -> Arc? {
  for source in [layer.any, c.selected] {
    if source < 0 {
      continue
    }
    for arc in layer.states[source].edges {
      if (arc.flags & 1) != 0 || arc.to == c.selected {
        continue
      }
      if (arc.flags & 4) != 0 &&
        c.elapsed * state.speed.abs() <
        arc_time(
          arc.exit_time,
          (arc.flags & 8) != 0,
          state.length(clips, arc.exit_source),
        ) {
        continue
      }
      if arc.conditions.iter().all(cond => cond.matches(values)) {
        return Some(arc)
      }
    }
  }
  None
}

///|
fn Cursor::advance(c : Cursor, dt : Double) -> Arc? {
  c.elapsed += dt
  c.progress += dt
  if !c.hold {
    c.previous_time += dt
  }
  let mut completed : Arc? = None
  if c.progress >= c.duration {
    c.previous = -1
    if !c.transition_completed {
      c.transition_completed = true
      completed = c.active_transition
    }
  }
  completed
}

///|
fn Cursor::transition(
  c : Cursor,
  layer : Layer,
  values : Array[Double],
  clips : Array[@rive.Clip],
) -> (Int32, Arc)? {
  let old_selected = c.selected
  let state = layer.states[old_selected]
  guard c.next(layer, values, state, clips) is Some(arc) else { return None }
  if c.previous >= 0 && (arc.flags & 32) == 0 {
    return None
  }
  c.duration = arc_time(
    arc.duration,
    (arc.flags & 2) != 0,
    state.length(clips, arc.exit_source),
  )
  c.previous = if c.duration > 0 { old_selected } else { -1 }
  c.previous_time = c.elapsed
  c.progress = 0.0
  c.hold = (arc.flags & 16) != 0
  c.active_transition = Some(arc)
  c.transition_completed = c.duration <= 0.0
  c.elapsed = 0.0
  c.clip_clock.reset()
  c.selected = arc.to
  Some((old_selected, arc))
}
