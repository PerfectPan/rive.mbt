///|
/// A numeric, boolean or trigger input. A nonempty `range` describes blend
/// thresholds for controls and does not restrict numeric input.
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
/// A data bind on a transition's duration (`#158`). It is read per machine
/// instance, so one transition can mix at different speeds in different
/// players, nested artboards or list rows.
priv struct DurationBind {
  /// Index of this bind in its layer's cursors.
  slot : Int32
  once : Bool
  flags : Int32
  converter_id : Int32
  source_path : Array[Int32]
}

///|
/// The converter of one bound transition duration, as each state machine
/// instance has a clone of its machine's binds: state of its own in the layer
/// cursor, so the two directions of a toggle keep separate clocks and each
/// group item or bound parameter keeps its own node. The frame's first read
/// takes the value of the last step and then advances the chain, as upstream
/// writes the property before its layers run and advances the binds after
/// them. No bind writes a duration back to its source, so the chain keeps no
/// site of a board binding: only its source, its root node and what a later
/// read of the same step needs to tell whether to run again.
priv struct DurationEase {
  /// The cell the chain reads. Another one starts it over, as a rebind does.
  mut source : (Int32, Int32)
  /// Where the interpolators of the chain keep their state.
  root : EaseNode
  /// What the chain's `Once` binds captured in this clone of the converter.
  once : Map[(Int32, Int32, Int32), DataVal]
  /// The cells the chain's binds read last and the counters of their values.
  mut inputs : BindInputs
  /// The change counter of the source cell when the chain last ran.
  mut seq : UInt64
  /// The clock step that last ran the chain.
  mut step : UInt64
}

///|
/// The cell a bound duration reads, with the change counter and the value a
/// read found there.
priv struct DurationInput {
  mut source : (Int32, Int32)
  seq : UInt64
  value : DataVal
}

///|
/// What a layer cursor knows about its bound durations, set aside by
/// `Cursor::park_durations` while the instances they read are replaced.
priv struct DurationState {
  durations : Array[Double]
  sources : Array[(Int32, Int32)]
  eases : Array[DurationEase?]
  reads : Array[DurationRead?]
}

///|
/// What the reads of one clock step made of a bound duration's source cell.
priv struct DurationRead {
  step : UInt64
  /// The cell as the first of them found it, after the evaluation's binds.
  cell : DurationInput
  /// The same cell as the first read of the step before found it, when that
  /// read was of this cell too.
  before : DurationInput?
}

///|
priv struct Arc {
  to : Int32
  flags : Int32
  duration : Double
  mut duration_bind : DurationBind?
  exit_time : Double
  exit_source : Int32
  interpolator_id : Int32
  mut interpolator : @rive.Interpolator?
  conditions : Array[Condition]
  vm_conditions : Array[VmConditionSpec]
  focus_conditions : Array[FocusConditionSpec]
  fire_actions : Array[FireAction]
  actions : Array[ListenerActionSpec]
}

///|
priv struct State {
  kind : Int32
  clip : Int32
  driver : Int32
  driver_bindable : BindableSpec?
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
  /// The duration binds of its transitions, in the order the file writes
  /// them. A bind's `slot` is its index here, so a frame reads the bound
  /// durations without walking every state and transition.
  durations : Array[DurationBind]
}

///|
/// A direct input action for pointer down, up or click on a target component.
/// Other listener actions run inside the player.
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
  mut cur_bindable : BindableSpec?
  mut cur_vm_cond : VmConditionSpec?
  mut cur_focus_cond : FocusConditionSpec?
  mut cur_semantic_trigger : ListenerTrigger?
  mut cur_key_trigger : ListenerTrigger?
  mut cur_gamepad_trigger : ListenerTrigger?
  mut pending_bind_path : (Array[Int32], Bool)?
  mut last_component : Int32
  mut unsupported_listener : Bool
  /// A listener with no target is registered; only a text style artboard runs it.
  mut targetless_listener : Bool
  mut has_fire_trigger : Bool
  /// Counts the bindables read, to number them.
  mut bindable_sites : Int32
  /// The bindable of each condition and each blend driver or bound source
  /// that runs a converter, once each. A state machine instance steps their
  /// interpolators every frame.
  ease_bindables : Array[BindableSpec]
  /// The converters of the transition duration binds and of the bindables the
  /// conditions compare as values. One that is missing or cannot run still
  /// passes its input through, and the artboard reports it.
  converter_ids : Set[Int32]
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
    cur_bindable: None,
    cur_vm_cond: None,
    cur_focus_cond: None,
    cur_semantic_trigger: None,
    cur_key_trigger: None,
    cur_gamepad_trigger: None,
    pending_bind_path: None,
    last_component: 0,
    unsupported_listener: false,
    targetless_listener: false,
    has_fire_trigger: false,
    bindable_sites: 0,
    ease_bindables: [],
    converter_ids: Set([]),
  }
}

///|
/// A text style artboard serves its targetless listeners the runs drawn with
/// it. Elsewhere they have no hit area, so drop them and keep the warning a
/// listener without target always produced.
fn Machine::drop_targetless_listeners(m : Machine) -> Unit {
  if !m.targetless_listener {
    return
  }
  let kept : Array[ListenerDef] = []
  for def in m.listener_defs {
    if def.target >= 0 {
      kept.push(def)
    }
  }
  m.listener_defs.clear()
  for def in kept {
    m.listener_defs.push(def)
  }
  m.unsupported_listener = true
}

///|
fn is_supported_listener_type(kind : Int32) -> Bool {
  kind == 0 ||
  kind == 1 ||
  kind == 2 ||
  kind == 3 ||
  kind == 4 ||
  kind == 5 ||
  kind == 6 ||
  kind == 8 ||
  kind == 9 ||
  kind == 10 ||
  kind == 11 ||
  kind == 12 ||
  kind == 13 ||
  kind == 14 ||
  kind == 15 ||
  kind == 17
}

///|
/// Read an exact unsigned 32-bit property without truncating values above
/// `0x7FFF_FFFFU` back to a default. Returns `(value, true)` when omitted or
/// encoded as `Uint`, and `(default_val, false)` when a non-`Uint` value was
/// explicitly supplied.
fn uint_field_strict(
  obj : @rive.RivObject,
  key : Int32,
  default_val : UInt32,
) -> (UInt32, Bool) {
  match obj.props.get(key) {
    None => (default_val, true)
    Some(@rive.Uint(v)) => (v, true)
    _ => (default_val, false)
  }
}

///|
fn attach_vm_comparator(m : Machine, comp : VmComparatorSpec) -> Unit {
  if m.cur_vm_cond is Some(vc) {
    if !vc.has_left {
      vc.left = comp
      vc.has_left = true
    } else if !vc.has_right {
      vc.right = comp
      vc.has_right = true
    }
  }
}

///|
fn Machine::read(m : Machine, obj : @rive.RivObject) -> Unit raise {
  let kind = obj.kind
  if kind != 643 && kind != 614 && kind != 114 && kind != 660 {
    m.pending_bind_path = None
  }
  if is_bindable_property_kind(kind) {
    let bindable = parse_bindable_spec(obj)
    bindable.site = m.bindable_sites
    m.bindable_sites += 1
    m.cur_bindable = Some(bindable)
    m.cur_semantic_trigger = None
    return
  }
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
      m.layers.push({ states: [], entry: -1, any: -1, durations: [], })
      m.last_component = 0
      m.cur_listener = None
      m.cur_bindable = None
      m.cur_vm_cond = None
      m.cur_semantic_trigger = None
      m.cur_focus_cond = None
      m.cur_key_trigger = None
      m.cur_gamepad_trigger = None
    }
    61 | 62 | 63 | 64 | 73 | 76 | 528 => {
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
      let driver_bindable = if kind == 528 {
        match m.cur_bindable {
          Some(b) if b.kind == 590 => {
            m.unsupported = "BindablePropertyList"
            None
          }
          other => other
        }
      } else {
        None
      }
      layer.states.push({
        kind,
        clip: int_field(obj, 149, -1),
        driver,
        driver_bindable,
        speed: number(obj.props.get(292), 1),
        reset: (int_field(obj, 536, 0) & 2) != 0,
        sources: [],
        edges: [],
        fire_actions: [],
        actions: [],
      })
      m.last_component = 1
      m.cur_listener = None
      if kind != 528 {
        m.cur_bindable = None
      }
      m.cur_vm_cond = None
      m.cur_focus_cond = None
      m.cur_semantic_trigger = None
      m.cur_key_trigger = None
      m.cur_gamepad_trigger = None
    }
    75 | 77 => {
      guard m.layers.last() is Some(layer) && layer.states.last() is Some(state) else {
        fail("blend source without state")
      }
      guard (state.kind == 73 && kind == 77) ||
        ((state.kind == 76 || state.kind == 528) && kind == 75) else {
        fail("blend source belongs to wrong state")
      }
      let source = int_field(obj, 298, 0)
      if kind == 77 && source > 2 {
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
      let bindable = if kind == 77 && source == 2 {
        match m.cur_bindable {
          Some(b) if b.kind == 590 => {
            m.unsupported = "BindablePropertyList"
            None
          }
          other => other
        }
      } else {
        None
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
      state.sources.push({ clip, input, position, bindable, })
    }
    65 | 78 => {
      guard m.layers.last() is Some(layer) && layer.states.last() is Some(state) else {
        fail("transition without state")
      }
      let raw_interp = int_field(obj, 349, 1)
      if raw_interp == 5 {
        m.unsupported = "ScriptedInterpolator"
      } else if raw_interp < 0 || raw_interp > 4 {
        m.unsupported = "transition interpolation"
      }
      let interpolator_id = int_field(obj, 350, -1)
      state.edges.push({
        to: int_field(obj, 151, -1),
        flags: int_field(obj, 152, 0),
        duration: number(obj.props.get(158), 0),
        duration_bind: None,
        exit_time: number(obj.props.get(160), 0),
        exit_source: int_field(obj, 171, -1),
        interpolator_id,
        interpolator: None,
        conditions: [],
        vm_conditions: [],
        focus_conditions: [],
        fire_actions: [],
        actions: [],
      })
      m.last_component = 2
      m.cur_listener = None
      m.cur_bindable = None
      m.cur_vm_cond = None
      m.cur_focus_cond = None
      m.cur_semantic_trigger = None
      m.cur_key_trigger = None
      m.cur_gamepad_trigger = None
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
      m.cur_vm_cond = None
      m.cur_focus_cond = None
    }
    482 | 497 => {
      guard m.layers.last() is Some(layer) &&
        layer.states.last() is Some(state) &&
        state.edges.last() is Some(edge) else {
        fail("condition without transition")
      }
      let vc : VmConditionSpec = {
        op: int_field(obj, 650, 0),
        left: Unsupported,
        right: Unsupported,
        has_left: false,
        has_right: false,
      }
      edge.vm_conditions.push(vc)
      m.cur_vm_cond = Some(vc)
      m.cur_focus_cond = None
      m.cur_bindable = None
    }
    1038 => {
      guard m.layers.last() is Some(layer) &&
        layer.states.last() is Some(state) &&
        state.edges.last() is Some(edge) else {
        fail("condition without transition")
      }
      let fc : FocusConditionSpec = {
        op: int_field(obj, 650, 0),
        target_id: -1,
      }
      edge.focus_conditions.push(fc)
      m.cur_focus_cond = Some(fc)
      m.cur_vm_cond = None
      m.cur_bindable = None
    }
    479 =>
      match m.cur_bindable {
        Some(b) => {
          m.cur_bindable = None
          attach_vm_comparator(m, PropertyViewModel(b))
        }
        None => attach_vm_comparator(m, Unsupported)
      }
    484 => attach_vm_comparator(m, ValueNumber(number(obj.props.get(652), 0.0)))
    481 =>
      attach_vm_comparator(
        m,
        ValueBoolean(number(obj.props.get(647), 0.0) != 0.0),
      )
    486 => attach_vm_comparator(m, ValueString(text(obj, 654)))
    483 => {
      let c : UInt32 = match obj.props.get(651) {
        Some(@rive.Color(v)) => v
        Some(@rive.Uint(v)) => v
        _ => 0xFF000000U
      }
      attach_vm_comparator(m, ValueColor(c))
    }
    485 =>
      attach_vm_comparator(
        m,
        ValueEnum(int_field(obj, 653, 0).reinterpret_as_uint()),
      )
    505 =>
      attach_vm_comparator(
        m,
        ValueTrigger(int_field(obj, 689, 0).reinterpret_as_uint()),
      )
    593 => attach_vm_comparator(m, SelfChanged)
    667 =>
      if m.cur_focus_cond is Some(fc) {
        fc.target_id = int_field(obj, 977, -1)
      } else {
        attach_vm_comparator(
          m,
          PropertyComponent(int_field(obj, 977, -1), int_field(obj, 978, 0)),
        )
      }
    496 => attach_vm_comparator(m, PropertyArtboard(int_field(obj, 677, 0)))
    601 | 602 | 630 => attach_vm_comparator(m, Unsupported)
    446 | 447 =>
      if m.cur_bindable is Some(b) {
        if b.kind == 590 &&
          (int_field(obj, 586, -1) != 835 || (int_field(obj, 587, 0) & 1) != 0) {
          m.unsupported = "BindablePropertyList"
        } else {
          attach_bind_to_bindable(b, obj)
        }
      } else if m.last_component == 2 &&
        int_field(obj, 586, -1) == 158 &&
        m.layers.last() is Some(layer) &&
        layer.states.last() is Some(state) &&
        state.edges.last() is Some(edge) {
        // Why: a plain DataBind carries no source path, so a transition's
        // bound duration stays at the property's default of zero.
        let flags = int_field(obj, 587, 0)
        let converter_id = int_field(obj, 660, -1)
        let bind : DurationBind = {
          slot: layer.durations.length(),
          once: (flags & 4) != 0,
          flags,
          converter_id,
          source_path: if kind == 447 {
            prop_path_bytes(obj, 588)
          } else {
            []
          },
        }
        edge.duration_bind = Some(bind)
        layer.durations.push(bind)
        if converter_id >= 0 {
          m.converter_ids.insert(converter_id)
        }
      }
    643 => {
      let p = prop_path_bytes(obj, 920)
      let is_rel = number(obj.props.get(921), 0.0) != 0.0
      if !p.is_empty() {
        m.pending_bind_path = Some((p, is_rel))
      } else {
        m.pending_bind_path = None
      }
    }
    169 | 614 => {
      let mut vm_path = if kind == 614 { prop_path_bytes(obj, 871) } else { [] }
      let mut vm_path_relative = false
      if kind == 614 && vm_path.is_empty() {
        if m.pending_bind_path is Some((p, is_rel)) {
          vm_path = p
          vm_path_relative = is_rel
        }
      }
      m.pending_bind_path = None
      let fa : FireAction = {
        kind,
        occurs: int_field(obj, 393, 0),
        event_id: if kind == 169 {
          int_field(obj, 392, -1)
        } else {
          -1
        },
        vm_path,
        vm_path_relative,
      }
      if kind == 614 && vm_path.is_empty() {
        m.has_fire_trigger = true
      }
      m.cur_semantic_trigger = None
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
      let flags = int_field(obj, 1137, 0)
      let event_id = int_field(obj, 399, -1)
      let mut vm_path = prop_path_bytes(obj, 868)
      let mut vm_path_relative = false
      if ev == 11 && vm_path.is_empty() {
        if m.pending_bind_path is Some((p, is_rel)) {
          vm_path = p
          vm_path_relative = is_rel
        }
      }
      m.pending_bind_path = None
      m.event = ev
      m.target = tgt
      m.cur_bindable = None
      m.cur_semantic_trigger = None
      m.cur_key_trigger = None
      m.cur_gamepad_trigger = None
      let phase_ok = phase == 0 || (phase == 1 && ev == 2 && flags == 0)
      if !is_supported_listener_type(ev) || !phase_ok || flags != 0 {
        m.unsupported_listener = true
        m.event = -1
        m.cur_listener = None
      } else {
        let tr : ListenerTrigger = {
          kind: ev,
          event_id,
          button: 0,
          vm_path,
          vm_path_relative,
          keys: [],
          semantic_actions: [],
          gamepads: [],
        }
        let def : ListenerDef = {
          target: tgt,
          phase,
          triggers: [tr],
          actions: [],
        }
        m.listener_defs.push(def)
        m.cur_listener = Some(def)
        if tgt < 0 {
          // A listener with no target: inert here unless a text style serves
          // it its runs (see TextStyles). board_from drops it elsewhere. The
          // direct-input summary lists targeted listeners only.
          m.targetless_listener = true
          m.event = -1
        }
        m.cur_key_trigger = if ev == 15 { Some(tr) } else { None }
        m.cur_gamepad_trigger = if ev == 17 { Some(tr) } else { None }
      }
    }
    654 => {
      let tgt = int_field(obj, 224, -1)
      let phase = int_field(obj, 535, 0)
      let flags = int_field(obj, 1137, 0)
      m.event = -1
      m.target = tgt
      m.cur_bindable = None
      m.cur_semantic_trigger = None
      m.cur_key_trigger = None
      m.cur_gamepad_trigger = None
      if (phase != 0 && phase != 1) || flags != 0 {
        m.unsupported_listener = true
        m.cur_listener = None
      } else {
        let def : ListenerDef = {
          target: tgt,
          phase,
          triggers: [],
          actions: [],
        }
        m.listener_defs.push(def)
        m.cur_listener = Some(def)
        if tgt < 0 {
          // A listener with no target: inert here unless a text style serves
          // it its runs (see TextStyles). board_from drops it elsewhere.
          m.targetless_listener = true
        }
      }
    }
    658 | 155 | 659 | 660 => {
      m.cur_semantic_trigger = None
      m.cur_key_trigger = None
      m.cur_gamepad_trigger = None
      match m.cur_listener {
        Some(def) =>
          if def.phase != 0 && (kind == 659 || kind == 660) {
            m.unsupported_listener = true
          } else if kind == 659 {
            def.triggers.push({
              kind: 5,
              event_id: int_field(obj, 962, -1),
              button: 0,
              vm_path: [],
              vm_path_relative: false,
              semantic_actions: [],
              keys: [],
              gamepads: [],
            })
          } else if kind == 660 {
            let mut vm_path = prop_path_bytes(obj, 963)
            let mut vm_path_relative = false
            if vm_path.is_empty() {
              if m.pending_bind_path is Some((p, is_rel)) {
                vm_path = p
                vm_path_relative = is_rel
              }
            }
            m.pending_bind_path = None
            let tr : ListenerTrigger = {
              kind: 11,
              event_id: -1,
              button: 0,
              vm_path,
              vm_path_relative,
              semantic_actions: [],
              keys: [],
              gamepads: [],
            }
            def.triggers.push(tr)
          } else {
            let ev = int_field(obj, 965, 0)
            let (raw_btn, btn_ok) = if kind == 155 {
              uint_field_strict(obj, 468, 0U)
            } else {
              (0U, true)
            }
            let button_ok = btn_ok && raw_btn <= 2U
            let button = if button_ok {
              raw_btn.reinterpret_as_int()
            } else {
              -1
            }
            let phase_ok = def.phase == 0 || (def.phase == 1 && ev == 2)
            if is_supported_listener_type(ev) && phase_ok && button_ok {
              def.triggers.push({
                kind: ev,
                event_id: -1,
                button,
                vm_path: [],
                vm_path_relative: false,
                keys: [],
                semantic_actions: [],
                gamepads: [],
              })
            } else {
              m.unsupported_listener = true
            }
          }
        None => m.unsupported_listener = true
      }
    }
    669 => {
      m.cur_gamepad_trigger = None
      m.cur_key_trigger = None
      m.cur_bindable = None
      m.cur_semantic_trigger = None
      match m.cur_listener {
        Some(def) => {
          let ev = int_field(obj, 965, 0)
          if ev == 16 && def.phase == 0 {
            let tr : ListenerTrigger = {
              kind: 16,
              event_id: -1,
              button: 0,
              vm_path: [],
              vm_path_relative: false,
              semantic_actions: [],
              keys: [],
              gamepads: [],
            }
            def.triggers.push(tr)
            m.cur_semantic_trigger = Some(tr)
          } else {
            m.unsupported_listener = true
          }
        }
        None => m.unsupported_listener = true
      }
    }
    670 =>
      match m.cur_semantic_trigger {
        Some(tr) =>
          match obj.props.get(1010) {
            None =>
              if !tr.semantic_actions.contains(0) {
                tr.semantic_actions.push(0)
              }
            Some(@rive.Uint(v)) if v <= 2U => {
              let code = v.reinterpret_as_int()
              if !tr.semantic_actions.contains(code) {
                tr.semantic_actions.push(code)
              }
            }
            _ => {
              // Preserve non-empty constraint so unknown action types never
              // degrade into wildcard matching.
              if !tr.semantic_actions.contains(-1) {
                tr.semantic_actions.push(-1)
              }
              m.unsupported_listener = true
            }
          }
        None => m.unsupported_listener = true
      }
    665 => {
      m.cur_semantic_trigger = None
      m.cur_gamepad_trigger = None
      match m.cur_listener {
        Some(def) => {
          let tr : ListenerTrigger = {
            kind: 15,
            event_id: -1,
            button: 0,
            vm_path: [],
            vm_path_relative: false,
            keys: [],
            semantic_actions: [],
            gamepads: [],
          }
          def.triggers.push(tr)
          m.cur_key_trigger = Some(tr)
        }
        None => {
          m.unsupported_listener = true
          m.cur_key_trigger = None
        }
      }
    }
    664 => {
      let (key_type, key_ok) = uint_field_strict(obj, 971, KEY_TYPE_WILDCARD)
      let (raw_phase, phase_ok) = uint_field_strict(obj, 972, 0U)
      let (modifiers, mod_ok) = uint_field_strict(obj, 973, 0U)
      let invalid_key = key_type != KEY_TYPE_WILDCARD &&
        (key_type == 0U || key_type > 0xFFFFU)
      let invalid_phase = raw_phase > 7U
      let invalid_mod = modifiers > 15U
      if !key_ok ||
        !phase_ok ||
        !mod_ok ||
        invalid_key ||
        invalid_phase ||
        invalid_mod {
        m.unsupported_listener = true
      }
      // Always retain the filter entry (never drop it to an empty wildcard
      // list); out-of-range explicit values remain unmatchable while sibling
      // valid filters on the same listener continue to work.
      let spec : KeyboardInputSpec = if !key_ok || !phase_ok || !mod_ok {
        { key_type: 0U, key_phase: 0U, modifiers: 0xFFFF_FFFFU, }
      } else {
        {
          key_type,
          key_phase: if invalid_phase {
            0U
          } else {
            raw_phase
          },
          modifiers,
        }
      }
      match m.cur_key_trigger {
        Some(tr) => tr.keys.push(spec)
        None => m.unsupported_listener = true
      }
    }
    973 => {
      m.cur_semantic_trigger = None
      m.cur_key_trigger = None
      match m.cur_listener {
        Some(def) =>
          if def.phase != 0 {
            m.unsupported_listener = true
            m.cur_gamepad_trigger = None
          } else {
            let tr : ListenerTrigger = {
              kind: 17,
              event_id: -1,
              button: 0,
              vm_path: [],
              vm_path_relative: false,
              keys: [],
              gamepads: [],
              semantic_actions: [],
            }
            def.triggers.push(tr)
            m.cur_gamepad_trigger = Some(tr)
          }
        None => {
          m.unsupported_listener = true
          m.cur_gamepad_trigger = None
        }
      }
    }
    974 => {
      let (gp_kind, kind_ok) = uint_field_strict(obj, 1021, 0U)
      let (mapping, map_ok) = uint_field_strict(obj, 1018, 0U)
      let (input_index, idx_ok) = uint_field_strict(obj, 1019, 0U)
      let (raw_phase, phase_ok) = uint_field_strict(obj, 1020, 1U)
      let invalid_kind = gp_kind > 3U
      let invalid_mapping = mapping > 1U
      let invalid_phase = raw_phase > 3U
      let invalid_index = if gp_kind == 0U {
        let max_btn = if mapping == 0U { 16U } else { 31U }
        input_index > max_btn
      } else if gp_kind == 1U {
        let max_axis = if mapping == 0U { 5U } else { 15U }
        input_index > max_axis
      } else {
        false
      }
      if !kind_ok ||
        !map_ok ||
        !idx_ok ||
        !phase_ok ||
        invalid_kind ||
        invalid_mapping ||
        invalid_index ||
        invalid_phase {
        m.unsupported_listener = true
      }
      // Retain invalid filter entries as unmatchable specs instead of dropping
      // them, so a bad filter never empties the list into an "any gamepad" wildcard.
      let spec : GamepadInputSpec = if !kind_ok ||
        !map_ok ||
        !idx_ok ||
        !phase_ok {
        {
          kind: 0xFFFF_FFFFU,
          mapping: 0xFFFF_FFFFU,
          input_index: 0xFFFF_FFFFU,
          button_phase: 0U,
        }
      } else {
        {
          kind: gp_kind,
          mapping,
          input_index,
          button_phase: if invalid_phase {
            0U
          } else {
            raw_phase
          },
        }
      }
      match m.cur_gamepad_trigger {
        Some(tr) => tr.gamepads.push(spec)
        None => m.unsupported_listener = true
      }
    }
    666 => {
      m.cur_semantic_trigger = None
      m.cur_key_trigger = None
      m.cur_gamepad_trigger = None
      match m.cur_listener {
        Some(def) => {
          let ev = int_field(obj, 965, 8)
          if ev == 8 {
            def.triggers.push({
              kind: 8,
              event_id: -1,
              button: 0,
              vm_path: [],
              vm_path_relative: false,
              keys: [],
              semantic_actions: [],
              gamepads: [],
            })
          } else {
            m.unsupported_listener = true
          }
        }
        None => m.unsupported_listener = true
      }
    }
    115 | 117 | 118 | 126 | 168 | 487 | 652 | 672 | 1037 => {
      m.cur_semantic_trigger = None
      m.cur_key_trigger = None
      let flags = int_field(obj, 980, 0)
      let parent_kind = (flags >> 1) & 3
      let occurs = flags & 1
      let action : ListenerActionSpec = if kind == 126 {
        {
          kind: 126,
          occurs,
          input: -1,
          nested_input: -1,
          value: 0.0,
          event_id: -1,
          bindable: None,
          input_value: 0U,
          input_value_index: 0U,
          focus_target: -1,
          traversal_kind: 0,
          align_target: int_field(obj, 240, -1),
          preserve_offset: number(obj.props.get(541), 0.0) != 0.0,
        }
      } else if kind == 168 {
        {
          kind: 168,
          occurs,
          input: -1,
          nested_input: -1,
          value: 0.0,
          event_id: int_field(obj, 389, -1),
          bindable: None,
          input_value: 0U,
          input_value_index: 0U,
          focus_target: -1,
          traversal_kind: 0,
          align_target: -1,
          preserve_offset: false,
        }
      } else if kind == 487 {
        let b = m.cur_bindable
        m.cur_bindable = None
        if b is Some(spec) && spec.kind == 590 {
          m.unsupported_listener = true
        }
        let (raw_iv, iv_ok) = uint_field_strict(obj, 453, 0U)
        let (raw_ivi, ivi_ok) = uint_field_strict(obj, 454, 0U)
        let input_value = if iv_ok { raw_iv } else { 0xFFFF_FFFFU }
        let input_value_index = if ivi_ok { raw_ivi } else { 0xFFFF_FFFFU }
        if !iv_ok ||
          !ivi_ok ||
          input_value > 11U ||
          (
            (input_value == 8U || input_value == 9U || input_value == 10U) &&
            input_value_index >= 64U
          ) {
          m.unsupported_listener = true
        }
        {
          kind: 487,
          occurs,
          input: -1,
          nested_input: -1,
          value: 0.0,
          event_id: -1,
          bindable: b,
          input_value,
          input_value_index,
          focus_target: -1,
          traversal_kind: 0,
          align_target: -1,
          preserve_offset: false,
        }
      } else if kind == 652 {
        {
          kind: 652,
          occurs,
          input: -1,
          nested_input: -1,
          value: 0.0,
          event_id: -1,
          bindable: None,
          input_value: 0U,
          input_value_index: 0U,
          focus_target: int_field(obj, 952, -1),
          traversal_kind: 0,
          align_target: -1,
          preserve_offset: false,
        }
      } else if kind == 672 {
        {
          kind: 672,
          occurs,
          input: -1,
          nested_input: -1,
          value: 0.0,
          event_id: -1,
          bindable: None,
          input_value: 0U,
          input_value_index: 0U,
          focus_target: -1,
          traversal_kind: int_field(obj, 1011, 0),
          align_target: -1,
          preserve_offset: false,
        }
      } else if kind == 1037 {
        {
          kind: 1037,
          occurs,
          input: -1,
          nested_input: -1,
          value: 0.0,
          event_id: -1,
          bindable: None,
          input_value: 0U,
          input_value_index: 0U,
          focus_target: -1,
          traversal_kind: 0,
          align_target: -1,
          preserve_offset: false,
        }
      } else {
        let input = int_field(obj, 227, -1)
        let nested_input = int_field(obj, 400, -1)
        let value = match kind {
          115 => 1.0
          117 => number(obj.props.get(228), 1)
          _ => number(obj.props.get(229), 0)
        }
        {
          kind,
          occurs,
          input,
          nested_input,
          value,
          event_id: -1,
          bindable: None,
          input_value: 0U,
          input_value_index: 0U,
          focus_target: -1,
          traversal_kind: 0,
          align_target: -1,
          preserve_offset: false,
        }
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
            if kind == 126 ||
              kind == 168 ||
              kind == 487 ||
              kind == 652 ||
              kind == 672 ||
              kind == 1037 {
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
    646 => {
      m.cur_semantic_trigger = None
      m.unsupported_listener = true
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
/// Resolve transition `#350` interpolator references strictly against the owning
/// artboard's component table (matching `StateTransition::onAddedDirty`). Missing
/// or non-interpolator IDs fall back to linear mixing without hitting unrelated
/// objects; `ScriptedInterpolator (972)` stays explicitly unsupported.
fn Machine::resolve_interpolators(
  m : Machine,
  objects : Array[@rive.RivObject],
  artboard_interpolators : Map[Int32, @rive.Interpolator],
) -> Unit {
  if !m.unsupported.is_empty() {
    return
  }
  for layer in m.layers {
    for state in layer.states {
      for arc in state.edges {
        let id = arc.interpolator_id
        if id < 0 {
          continue
        }
        match artboard_interpolators.get(id) {
          Some(interp) => arc.interpolator = Some(interp)
          None =>
            if objects.get(id) is Some(obj) && obj.kind == 972 {
              m.unsupported = "ScriptedInterpolator"
              return
            }
        }
      }
    }
  }
}

///|
/// A bindable that a transition condition or a blend state reads as a value
/// runs its converter once per state machine instance, whether or not the
/// state is active, so the instance steps it every frame and the artboard
/// reports a converter that is missing or cannot run.
///
/// Why: a trigger and a list bindable compare without running their converter,
/// which serves another purpose there.
fn Machine::register_bindable(
  m : Machine,
  b : BindableSpec,
  seen : Set[Int32],
) -> Unit {
  if b.kind == 503 || b.kind == 590 {
    return
  }
  if b.to_target_conv >= 0 {
    m.converter_ids.insert(b.to_target_conv)
  }
  if b.site >= 0 &&
    !seen.contains(b.site) &&
    b.to_target_conv >= 0 &&
    !b.to_target_path.is_empty() {
    seen.insert(b.site)
    m.ease_bindables.push(b)
  }
}

///|
fn Machine::validate(m : Machine, nclips : Int32) -> Unit raise {
  if !m.unsupported.is_empty() {
    return
  }
  let seen : Set[Int32] = Set([])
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
      // A blend state reads its driver and its bound sources the same way.
      for b in state.value_bindables() {
        m.register_bindable(b, seen)
      }
      for arc in state.edges {
        if arc.exit_source >= state.sources.length() {
          fail("invalid blend exit source")
        }
        if arc.to < 0 || arc.to >= layer.states.length() {
          fail("invalid transition target")
        }
        // A condition of any state eases through its own converter, whether or
        // not that state is active; each state machine instance steps them all.
        for vc in arc.vm_conditions {
          for comp in [vc.left, vc.right] {
            if comp is PropertyViewModel(b) {
              m.register_bindable(b, seen)
            }
          }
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
fn Condition::matches(
  c : Condition,
  values : Array[Double],
  used_triggers : Set[Int32],
) -> Bool {
  let v = values[c.input]
  if c.kind == 68 {
    return v != 0 && !used_triggers.contains(c.input)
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
  /// The same clock, added step by step in single precision as the reference
  /// runtime's animation instance adds it. It is too imprecise to sample from,
  /// but at a whole frame it says which side of a key the reference is on.
  mut elapsed32 : Float
  /// How far the selected state's animation has played, in clip seconds and in
  /// single precision as the reference's animation instance adds it: after and
  /// before its last advance with time. An exit time is met in a frame only
  /// when the former reaches the exit point of the loop the latter is in.
  mut travel : Float
  mut travel_before : Float
  /// Seconds the active transition takes to mix. A data-bound duration is
  /// read again at the start of every evaluation, so it can change mid-transition.
  mut duration : Double
  /// How far the selected state has mixed over the departing one, 0 to 1.
  mut mix : Double
  mut previous : Int32
  mut previous_time : Double
  mut previous_time32 : Float
  mut hold : Bool
  mut mix_from : Double
  mut active_transition : Arc?
  mut transition_completed : Bool
  clip_clock : ClipClock
  vm_consumed : Map[(Int32, Int32), UInt64]
  /// Why: a blocked layer can miss a pulse. Each layer tracks its own
  /// last search, sharing a baseline across settle passes in one step.
  mut trigger_baseline : UInt64
  mut trigger_searched : UInt64
  mut trigger_step : UInt64
  mut reset_pose : Map[(Int32, Int32), @rive.RivValue]
  mut last_reset : Map[(Int32, Int32), @rive.RivValue]
  mut transition_reset : Map[(Int32, Int32), @rive.RivValue]
  /// Resolved durations in milliseconds of this layer's bound transitions
  /// and the source cell each was last read from, indexed by `DurationBind::slot`.
  bound_durations : Array[Double]
  bound_sources : Array[(Int32, Int32)]
  /// The converter state of each bound duration, indexed by `DurationBind::slot`.
  bound_eases : Array[DurationEase?]
  /// What the reads of the clock step found in each bound duration's source
  /// cell, and what the step before found there.
  bound_reads : Array[DurationRead?]
  /// What `park_durations` set aside, until `unpark_durations` takes it back.
  mut parked : DurationState?
  /// Time beyond the end of the selected state's clip left by its last
  /// `advance`, offered to the next state by `transition`. Cleared by every
  /// advance, as `StateMachineLayerInstance::advance` clears it per frame.
  mut spilled : Double
  focus : FocusManager
  focus_scope : Int32
  /// Interpolator sites of the bound keyframes the selected state's animation
  /// instance samples. Entering a state makes a new instance, which starts
  /// over, as `StateInstance::restart` does.
  mut keys : Map[(Int32, Int32, Int32, Int32), EaseSite]
  /// Those of the state being mixed from, which live until the mix ends.
  mut prev_keys : Map[(Int32, Int32, Int32, Int32), EaseSite]
  /// Interpolator sites of the bindables this state machine instance reads,
  /// its view model conditions among them. Every layer of the instance shares
  /// the table, as a state machine instance clones each bind once.
  eases : Map[(Int32, Int32, Int32, Int32), EaseSite]
}

///|
fn Cursor::new(
  layer : Layer,
  focus~ : FocusManager = FocusManager::new(),
  scope~ : Int32 = 0,
  eases~ : Map[(Int32, Int32, Int32, Int32), EaseSite] = Map([]),
  changes~ : UInt64 = 0UL,
) -> Cursor {
  {
    selected: layer.entry,
    elapsed: 0,
    elapsed32: Float::from_double(0.0),
    travel: Float::from_double(0.0),
    travel_before: Float::from_double(0.0),
    duration: 0,
    mix: 1.0,
    previous: -1,
    previous_time: 0,
    previous_time32: Float::from_double(0.0),
    hold: false,
    mix_from: 1.0,
    active_transition: None,
    transition_completed: true,
    clip_clock: ClipClock::new(),
    vm_consumed: Map([]),
    trigger_baseline: changes,
    trigger_searched: changes,
    trigger_step: 0UL,
    reset_pose: Map([]),
    last_reset: Map([]),
    transition_reset: Map([]),
    bound_durations: Array::makei(layer.durations.length(), fn(_) { 0.0 }),
    bound_sources: Array::makei(layer.durations.length(), fn(_) { (-1, -1) }),
    bound_eases: Array::makei(layer.durations.length(), fn(_) { None }),
    bound_reads: Array::makei(layer.durations.length(), fn(_) { None }),
    parked: None,
    spilled: 0.0,
    focus,
    focus_scope: scope,
    keys: Map([]),
    prev_keys: Map([]),
    eases,
  }
}

///|
/// `resolvedDuration`: a bound value rounds to whole milliseconds and a
/// negative one is zero. Values a 32-bit unsigned duration cannot hold clamp
/// to its range instead of wrapping.
fn bound_duration_ms(value : Double) -> Double {
  let rounded = value.round()
  if !(rounded >= 0.0) {
    0.0
  } else if rounded >= 4294967296.0 {
    4294967295.0
  } else {
    rounded
  }
}

///|
/// Read this layer's bound transition durations for the current view-model
/// context. A `Once` bind keeps the value it took when its source first
/// resolved. A bind whose source does not resolve writes nothing, which leaves
/// the previous value, or the default of zero before any write.
///
/// A converter chain runs once per clock step: the read comes first and shows
/// the value of the last step, then the chain advances by the step's time. The
/// transition searches, a settling pass and a re-read of the frame all answer
/// that one value. A source or parameter that changes within the step, as an
/// action of an earlier transition can change it, runs the chain again without
/// advancing, as upstream converts a bind its own advance dirtied.
///
/// `deferred` lists the cells that a sync from the host wrote into the local
/// view models in this evaluation, with their change counters. Such a cell is
/// read with the value of the frame before, as `Cursor::duration_input`
/// explains.
fn Cursor::refresh_durations(
  c : Cursor,
  layer : Layer,
  store : VmStore,
  context : Array[Int32],
  deferred~ : HostSyncs = [],
) -> Unit {
  for bind in layer.durations {
    let slot = bind.slot
    guard slot < c.bound_durations.length() else { continue }
    // Why: a bind toward the source only never writes its target property.
    if (bind.flags & 1) == 1 && (bind.flags & 2) == 0 {
      continue
    }
    guard store.resolve_bind_path(context, bind.source_path, bind.flags)
      is Some((inst_id, prop_idx)) else {
      // Why: upstream unbinds a bind whose source is gone, and its converter
      // starts over when a source resolves again.
      c.bound_eases[slot] = None
      c.bound_reads[slot] = None
      continue
    }
    if bind.once && c.bound_sources[slot] == (inst_id, prop_idx) {
      continue
    }
    let cell = store.instances[inst_id].cells[prop_idx]
    let source = (inst_id, prop_idx)
    let found : DurationInput = {
      source,
      seq: cell.changed_seq,
      value: read_cell_data_val(cell, inst_id, prop_idx),
    }
    let (input, seq) = c.duration_input(slot, found, store, deferred~)
    if bind.converter_id < 0 {
      // Only a number can be written to the duration property.
      if input is Number(v) {
        if bind.once {
          c.bound_sources[slot] = (inst_id, prop_idx)
        }
        c.bound_durations[slot] = bound_duration_ms(v)
      }
      continue
    }
    let kept : DurationEase? = match c.bound_eases[slot] {
      Some(ease) if ease.source == source => Some(ease)
      _ => None
    }
    let ease = match kept {
      Some(ease) => ease
      // Why: a bind that now reads another cell starts over, as on a rebind.
      None => {
        let fresh : DurationEase = {
          source,
          root: { leaf: None, items: Map([]), },
          once: Map([]),
          inputs: [],
          seq: 0UL,
          step: 0UL,
        }
        c.bound_eases[slot] = Some(fresh)
        fresh
      }
    }
    let clock = store.ease_clock
    let first = kept is None || ease.step != clock.step
    if !first && ease.seq == seq && bind_inputs_current(store, ease.inputs) {
      continue
    }
    let scope : ConverterScope = {
      once: Some(ease.once),
      site: slot,
      budget: MAX_CONVERTER_WORK,
      path: [],
      inputs: Some([]),
      ease: Some({
        node: ease.root,
        site: None,
        clock,
        // Why: the first read of a step shows the value before its advance,
        // as a bound keyframe does. A later one must not advance or read a
        // bound duration again; it shows the stepped value, as a condition does.
        order: if first {
          EASE_KEYFRAME
        } else {
          EASE_CONDITION
        },
        to_source: false,
      }),
    }
    let converted = convert_bind_val(
      store,
      context,
      bind.converter_id,
      input,
      bind.flags,
      is_main=(bind.flags & 1) == 0,
      scope=Some(scope),
    )
    ease.inputs = scope.read_cells()
    ease.seq = seq
    if first {
      ease.step = clock.step
    }
    // Only a number can be written to the duration property.
    if converted is Number(v) {
      if bind.once {
        c.bound_sources[slot] = source
      }
      c.bound_durations[slot] = bound_duration_ms(v)
    }
  }
}

///|
/// The value a bound duration takes from its source cell in this read, with
/// the change counter that tells a converter chain whether it ran on it.
///
/// Why: a sync from the host wrote the cell earlier in the evaluation.
/// Upstream the write comes after the machine's read, so the read takes the
/// cell as the frame before left it and the next frame takes the new value. A
/// cell changed in any other way, a bind that has not read its cell before and
/// one that read another cell last are taken as they are. The reads of one
/// clock step share an answer, and a cell written again within the step is
/// read anew.
fn Cursor::duration_input(
  c : Cursor,
  slot : Int32,
  found : DurationInput,
  store : VmStore,
  deferred~ : HostSyncs,
) -> (DataVal, UInt64) {
  let step = store.ease_clock.step
  // Why: another cell can carry the same counter, an instance that was just
  // made among them, so the step alone does not tell that this is the read.
  let read : DurationRead = match c.bound_reads[slot] {
    Some(read) if read.step == step &&
      read.cell.source == found.source &&
      read.cell.seq == found.seq => read
    _ => {
      let before = match c.bound_reads[slot] {
        Some(last) if last.cell.source == found.source => Some(last.cell)
        _ => None
      }
      let fresh : DurationRead = { step, cell: found, before, }
      c.bound_reads[slot] = Some(fresh)
      fresh
    }
  }
  if deferred.exists(fn(sync) {
      sync.cell == found.source && sync.seq == found.seq
    }) {
    match read.before {
      Some(before) => (before.value, before.seq)
      None => (found.value, found.seq)
    }
  } else {
    (found.value, found.seq)
  }
}

///|
/// A fresh store reuses instance IDs, so a `Once` bind would otherwise keep
/// the value it took from another instance.
fn Cursor::forget_durations(c : Cursor) -> Unit {
  for i, _ in c.bound_durations {
    c.bound_durations[i] = 0.0
    c.bound_sources[i] = (-1, -1)
    c.bound_eases[i] = None
    c.bound_reads[i] = None
  }
}

///|
/// Keep what this cursor knows about its bound durations for
/// `unpark_durations`, and start over as on a first bind.
fn Cursor::park_durations(c : Cursor) -> Unit {
  if c.bound_durations.is_empty() {
    return
  }
  let state : DurationState = {
    durations: c.bound_durations.copy(),
    sources: c.bound_sources.copy(),
    eases: c.bound_eases.copy(),
    reads: c.bound_reads.copy(),
  }
  c.forget_durations()
  c.parked = Some(state)
}

///|
/// Take back what `park_durations` kept, for the durations whose source cell
/// is on an instance `remap` carries from its old number to its new one.
///
/// Why: a host that rebinds replaces its view model instances, but the local
/// models an artboard instance keeps for its machines survive it upstream.
/// Their binds keep their source and their converters their progress, and the
/// values the new host supplies arrive a frame later, as any write of a host
/// does, after the value the frame before had not read yet. A duration whose
/// source was replaced outright, the host's own model or a list item's, is not
/// in `remap` and starts over.
fn Cursor::unpark_durations(
  c : Cursor,
  state : DurationState,
  remap : Array[(Int32, Int32)],
) -> Unit {
  let moved = fn(inst : Int32) -> Int32 {
    for pair in remap {
      if pair.0 == inst {
        return pair.1
      }
    }
    -1
  }
  for i, ease in state.eases {
    let inst = match state.reads[i] {
      Some(read) => read.cell.source.0
      None =>
        match ease {
          Some(kept) => kept.source.0
          None => -1
        }
    }
    let to = moved(inst)
    if to < 0 {
      continue
    }
    c.bound_durations[i] = state.durations[i]
    c.bound_sources[i] = (to, state.sources[i].1)
    match ease {
      Some(kept) => {
        kept.source = (to, kept.source.1)
        // Change counters of the replaced store tell nothing here.
        kept.inputs = []
        c.bound_eases[i] = Some(kept)
      }
      None => ()
    }
    match state.reads[i] {
      Some(read) => {
        read.cell.source = (to, read.cell.source.1)
        match read.before {
          Some(before) => before.source = (to, before.source.1)
          None => ()
        }
        c.bound_reads[i] = Some(read)
      }
      None => ()
    }
  }
}

///|
/// The animation a state plays, in seconds, in the reference's single
/// precision. Only an animation state has one; a blend state has none.
fn State::animation_seconds(self : State, clips : Array[@rive.Clip]) -> Float {
  if self.kind != 61 ||
    self.sources.length() != 0 ||
    clips.get(self.clip) is None ||
    clips[self.clip].fps <= 0 {
    return Float::from_double(0.0)
  }
  let clip = clips[self.clip]
  let fps = Float::from_double(clip.fps.to_double())
  Float::from_double(clip.end_frame.to_double()) / fps -
  Float::from_double(clip.start_frame.to_double()) / fps
}

///|
/// `resolvedMixTime`, computed in single precision as the reference does:
/// whole milliseconds, or a percentage of the departing animation's duration.
fn mix_seconds(
  milliseconds : Double,
  percentage : Bool,
  animation : Float,
) -> Double {
  let duration = Float::from_double(milliseconds)
  let time = if percentage {
    duration / Float::from_double(100.0) * animation
  } else {
    duration / Float::from_double(1000.0)
  }
  time.to_double()
}

///|
/// `resolvedDuration` in milliseconds: the value of this instance's data bind,
/// or the authored duration.
fn Cursor::duration_ms(c : Cursor, arc : Arc) -> Double {
  match arc.duration_bind {
    Some(bind) if bind.slot < c.bound_durations.length() =>
      c.bound_durations[bind.slot]
    _ => arc.duration
  }
}

///|
/// Start every interpolator of this layer over, as a rebind does for each bind
/// that reads a new instance.
fn Cursor::restart_eases(self : Cursor) -> Unit {
  self.keys = Map([])
  self.prev_keys = Map([])
  self.eases.clear()
}

///|
/// The keyframe interpolator sites of the animation `clip` the layer plays,
/// from its selected state or from the one it is mixed from.
fn Cursor::keys_for(self : Cursor, previous~ : Bool, clip~ : Int32) -> KeyEases {
  { site: 0, clip, states: if previous { self.prev_keys } else { self.keys }, }
}

///|
/// Why: exit times use distance travelled in the clip, including its
/// authored speed. A blend state has no single clip clock.
fn State::playback_rate(self : State, clips : Array[@rive.Clip]) -> Double {
  if self.sources.is_empty() && clips.get(self.clip) is Some(clip) {
    (self.speed * clip.speed).abs()
  } else {
    self.speed.abs()
  }
}

///|
/// Only the step that crosses a boundary can carry time into the next
/// state. An animation waiting at its end must not accumulate time.
fn cursor_spilled_time(
  elapsed : Double,
  dt : Double,
  state : State,
  clips : Array[@rive.Clip],
) -> Double {
  guard dt > 0.0 &&
    state.sources.is_empty() &&
    clips.get(state.clip) is Some(clip) else {
    return 0.0
  }
  let span = clip.duration_seconds()
  let rate = state.playback_rate(clips)
  guard span > 0.0 && rate > 0.0 && rate.is_finite() else { return 0.0 }
  // Why: measuring from the start of the active interval handles work
  // areas and reverse playback with the same distance calculation.
  let previous = elapsed * rate
  let step = dt * rate
  guard previous.is_finite() && step.is_finite() else { return 0.0 }
  if clip.loop_mode == 0 {
    if previous >= span || previous + step <= span {
      return 0.0
    }
    return (previous + step - span) / clip.speed.abs()
  }
  let distance = previous % span + step
  if distance < span {
    return 0.0
  }
  // Why: LinearAnimationInstance reports the last reflection in clip
  // seconds for ping-pong, and rescales the final wrap for a loop.
  let tail = distance % span
  if clip.loop_mode == 2 {
    tail
  } else {
    tail / clip.speed.abs()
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
/// `LinearAnimationInstance::advance`: the distance a step of `dt` seconds
/// adds to an animation instance's total time, in clip seconds and in the
/// reference's single precision.
fn state_travel_step(dt : Double, state : State, clip : @rive.Clip) -> Float {
  (Float::from_double(dt) *
  Float::from_double(state.speed) *
  Float::from_double(clip.speed)).abs()
}

///|
/// `StateTransition::allowed`, for the exit time of `arc`: whether the
/// selected state's animation reached that point in its last advance.
///
/// Why: a looping animation has its exit point once per loop, in the loop its
/// time before the advance was in. A transition held back at that moment, by
/// a mix it cannot interrupt or by another of its conditions, waits for the
/// next loop instead of leaving as soon as whatever held it gives way. A
/// one-shot animation, or a point past the whole clip, is reached once and
/// stays reached.
fn Cursor::crossed_exit_time(
  c : Cursor,
  arc : Arc,
  state : State,
  clips : Array[@rive.Clip],
) -> Bool {
  let percentage = (arc.flags & 8) != 0
  let span = state.animation_seconds(clips)
  // A state without an animation of its own has no instance to time an exit.
  if span == Float::from_double(0.0) {
    return c.elapsed * state.playback_rate(clips) >=
      arc_time(arc.exit_time, percentage, state.length(clips, arc.exit_source))
  }
  let point = if percentage {
    Float::from_double(arc.exit_time) / Float::from_double(100.0) * span
  } else {
    Float::from_double(arc.exit_time) / Float::from_double(1000.0)
  }
  let boundary = if point <= span && clips[state.clip].loop_mode != 0 {
    point + (c.travel_before / span).floor() * span
  } else {
    point
  }
  !(c.travel < boundary)
}

///|
fn Cursor::next(
  c : Cursor,
  board : Board,
  frame : Frame,
  layer : Layer,
  values : Array[Double],
  state : State,
  clips : Array[@rive.Clip],
  store : VmStore,
  vm_context : Array[Int32],
  used_triggers~ : Set[Int32] = Set([]),
) -> (Arc, Array[(Int32, Int32, UInt64)])? {
  if c.trigger_step != store.ease_clock.step {
    c.trigger_step = store.ease_clock.step
    c.trigger_baseline = c.trigger_searched
  }
  c.trigger_searched = frame.triggers.clock
  for source in [layer.any, c.selected] {
    if source < 0 {
      continue
    }
    for arc in layer.states[source].edges {
      if (arc.flags & 1) != 0 || arc.to == c.selected {
        continue
      }
      if (arc.flags & 4) != 0 && !c.crossed_exit_time(arc, state, clips) {
        continue
      }
      if !arc.conditions.iter().all(cond => cond.matches(values, used_triggers)) {
        continue
      }
      let all_touched : Array[(Int32, Int32, UInt64)] = []
      let mut vm_ok = true
      for vc in arc.vm_conditions {
        let (ok, touched) = eval_vm_condition(
          vc,
          board,
          frame,
          store,
          vm_context,
          c.vm_consumed,
          eases=Some(c.eases),
          trigger_baseline=c.trigger_baseline,
        )
        if !ok {
          vm_ok = false
          break
        }
        for t in touched {
          all_touched.push(t)
        }
      }
      let mut focus_ok = true
      for fc in arc.focus_conditions {
        if fc.target_id < 0 {
          focus_ok = false
          break
        }
        let focused = c.focus.has_focus_at(c.focus_scope, fc.target_id)
        let matched = if fc.op == 0 { focused } else { !focused }
        if !matched {
          focus_ok = false
          break
        }
      }
      if !focus_ok {
        continue
      }
      if vm_ok {
        return Some((arc, all_touched))
      }
    }
  }
  None
}

///|
fn Cursor::advance(
  c : Cursor,
  dt : Double,
  state~ : State,
  clips~ : Array[@rive.Clip],
) -> Arc? {
  c.spilled = cursor_spilled_time(c.elapsed, dt, state, clips)
  c.elapsed += dt
  c.elapsed32 = c.elapsed32 + Float::from_double(dt)
  // Why: the reference leaves both totals alone on an advance without time,
  // so a later search in the same frame still sees the exit it crossed.
  if dt != 0.0 &&
    state.sources.is_empty() &&
    clips.get(state.clip) is Some(clip) {
    c.travel_before = c.travel
    c.travel = c.travel + state_travel_step(dt, state, clip)
  }
  if !c.hold {
    c.previous_time += dt
    c.previous_time32 = c.previous_time32 + Float::from_double(dt)
  }
  let mut completed : Arc? = None
  if c.previous >= 0 {
    if c.duration > 0.0 {
      // Why: the reference adds each step's share to the mix it has, all in
      // single precision, and completes only on exactly 1. A duration that
      // changes mid-transition then rescales just the remaining mix, and the
      // frame a mix ends on is the reference's even when the last share
      // lands just short of 1.
      let one = Float::from_double(1.0)
      let mut next = Float::from_double(c.mix) +
        Float::from_double(dt) / Float::from_double(c.duration)
      if next > one {
        next = one
      } else if next < Float::from_double(0.0) {
        next = Float::from_double(0.0)
      }
      c.mix = next.to_double()
      if c.mix == 1.0 && !c.transition_completed {
        c.previous = -1
        c.mix_from = 1.0
        c.transition_reset.clear()
        c.prev_keys = Map([])
        c.transition_completed = true
        completed = c.active_transition
      }
    } else {
      // Why: a duration that becomes zero ends the mix without firing the
      // transition's end. That waits for a duration that completes it.
      c.mix = 1.0
    }
  }
  completed
}

///|
/// A scrub places the selected state `seconds` into its animation. Until a
/// frame with time follows, an exit time counts from the start of the clip,
/// as it does for a state that has just been entered.
fn Cursor::seek_travel(
  c : Cursor,
  seconds : Double,
  state : State,
  clips : Array[@rive.Clip],
) -> Unit {
  c.travel_before = Float::from_double(0.0)
  c.travel = Float::from_double(seconds * state.playback_rate(clips))
}

///|
/// Why: `updateState` blocks a search only while a mix that cannot exit
/// early is in progress. The flag of the incoming transition says whether
/// the mix it starts can later be cut short, not whether this one can.
fn Cursor::can_interrupt(c : Cursor) -> Bool {
  if c.previous < 0 || c.mix >= 1.0 || c.duration <= 0.0 {
    return true
  }
  match c.active_transition {
    Some(active) => (active.flags & 32) != 0
    None => true
  }
}

///|
/// Re-read the active transition's mix time. Its duration can be data-bound,
/// so it is resolved again for the current view-model context.
fn Cursor::refresh_transition(
  c : Cursor,
  layer : Layer,
  clips : Array[@rive.Clip],
  store : VmStore,
  context : Array[Int32],
  deferred~ : HostSyncs = [],
) -> Unit {
  c.refresh_durations(layer, store, context, deferred~)
  c.duration = match c.active_transition {
    Some(arc) if c.previous >= 0 =>
      mix_seconds(
        c.duration_ms(arc),
        (arc.flags & 2) != 0,
        layer.states[c.previous].animation_seconds(clips),
      )
    _ => 0.0
  }
}

///|
fn Cursor::transition(
  c : Cursor,
  board : Board,
  frame : Frame,
  layer : Layer,
  values : Array[Double],
  clips : Array[@rive.Clip],
  store : VmStore,
  vm_context : Array[Int32],
  used_triggers~ : Set[Int32] = Set([]),
) -> (Int32, Arc)? {
  let old_selected = c.selected
  let state = layer.states[old_selected]
  guard c.next(
      board,
      frame,
      layer,
      values,
      state,
      clips,
      store,
      vm_context,
      used_triggers~,
    )
    is Some((arc, touched)) else {
    return None
  }
  if !c.can_interrupt() {
    return None
  }
  for cond in arc.conditions {
    if cond.kind == 68 {
      used_triggers.insert(cond.input)
    }
  }
  let was_mixing = !c.transition_completed && c.mix < 1.0
  for t in touched {
    c.vm_consumed[(t.0, t.1)] = t.2
  }
  let milliseconds = c.duration_ms(arc)
  c.duration = mix_seconds(
    milliseconds,
    (arc.flags & 2) != 0,
    state.animation_seconds(clips),
  )
  c.previous = old_selected
  c.previous_time = c.elapsed
  c.previous_time32 = c.elapsed32
  c.mix = 0.0
  c.hold = (arc.flags & 16) != 0
  c.active_transition = Some(arc)
  c.transition_completed = milliseconds == 0.0
  c.mix_from = if !c.transition_completed && was_mixing { 0.0 } else { 1.0 }
  // Why: `updateMix` takes a mix time of zero straight to a full mix without
  // completing the transition, which is what a percentage of a state that
  // has no animation comes to.
  if c.duration == 0.0 {
    c.mix = 1.0
  }
  // Why: one step can cross several short states before the pose is read.
  let spill = c.spilled
  c.elapsed = spill
  c.elapsed32 = Float::from_double(spill)
  c.clip_clock.reset()
  c.selected = arc.to
  c.spilled = cursor_spilled_time(0.0, spill, layer.states[arc.to], clips)
  // The new state's instance starts with the time the last one left over.
  c.travel_before = Float::from_double(0.0)
  c.travel = if layer.states[arc.to].sources.is_empty() &&
    clips.get(layer.states[arc.to].clip) is Some(clip) {
    state_travel_step(spill, layer.states[arc.to], clip)
  } else {
    Float::from_double(0.0)
  }
  // Each entry makes a new animation instance. The state mixed from keeps its
  // own until the mix ends.
  if c.duration > 0.0 {
    c.prev_keys = c.keys
  }
  c.keys = Map([])
  Some((old_selected, arc))
}
