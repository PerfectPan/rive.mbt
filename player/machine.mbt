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
  mut event : Int32
  mut target : Int32
  mut unsupported_listener : Bool
}

///|
fn Machine::new(obj : @rive.RivObject) -> Machine {
  {
    name: text(obj, 55),
    inputs: [],
    layers: [],
    unsupported: "",
    listeners: [],
    event: -1,
    target: -1,
    unsupported_listener: false,
  }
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
    57 => m.layers.push({ states: [], entry: -1, any: -1, })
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
      layer.states.push({
        kind,
        clip: int_field(obj, 149, -1),
        driver: int_field(obj, 167, -1),
        speed: number(obj.props.get(292), 1),
        reset: (int_field(obj, 536, 0) & 2) != 0,
        sources: [],
        edges: [],
      })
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
      state.sources.push({ clip: int_field(obj, 165, -1), input, position, })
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
      })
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
    114 => {
      m.event = int_field(obj, 225, 0)
      m.target = int_field(obj, 224, -1)
      if (m.event != 2 && m.event != 3 && m.event != 6) ||
        m.target < 0 ||
        int_field(obj, 535, 0) != 0 {
        m.unsupported_listener = true
        m.event = -1
      }
    }
    115 | 117 | 118 => {
      let i = int_field(obj, 227, -1)
      let expected = match kind {
        115 => "trigger"
        117 => "boolean"
        _ => "number"
      }
      if m.event >= 0 &&
        m.inputs.get(i) is Some(input) &&
        input.kind == expected &&
        !obj.props.contains(400) {
        let value = match kind {
          115 => 1.0
          117 => number(obj.props.get(228), 1)
          _ => number(obj.props.get(229), 0)
        }
        m.listeners.push({
          target: m.target,
          event: m.event,
          input: i,
          action: kind,
          value,
        })
      } else {
        m.unsupported_listener = true
      }
    }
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
fn Cursor::advance(c : Cursor, dt : Double) -> Unit {
  c.elapsed += dt
  c.progress += dt
  if !c.hold {
    c.previous_time += dt
  }
  if c.progress >= c.duration {
    c.previous = -1
  }
}

///|
fn Cursor::transition(
  c : Cursor,
  layer : Layer,
  values : Array[Double],
  clips : Array[@rive.Clip],
) -> Bool {
  let state = layer.states[c.selected]
  guard c.next(layer, values, state, clips) is Some(arc) else { return false }
  if c.previous >= 0 && (arc.flags & 32) == 0 {
    return false
  }
  c.duration = arc_time(
    arc.duration,
    (arc.flags & 2) != 0,
    state.length(clips, arc.exit_source),
  )
  c.previous = if c.duration > 0 { c.selected } else { -1 }
  c.previous_time = c.elapsed
  c.progress = 0.0
  c.hold = (arc.flags & 16) != 0
  c.elapsed = 0.0
  c.selected = arc.to
  true
}
