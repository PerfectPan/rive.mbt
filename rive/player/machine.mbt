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
/// Per-cursor state of one bound transition duration. A rebind preserves
/// the whole slot only when its source model survives the replacement.
priv struct DurationSlot {
  mut ms : Double
  mut once_source : (Int32, Int32)
  mut ease : DurationEase?
  mut read : DurationRead?
}

///|
fn DurationSlot::new() -> DurationSlot {
  { ms: 0.0, once_source: (-1, -1), ease: None, read: None, }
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
#derive(Default)
priv struct Arc {
  to : Int32
  flags : Int32
  duration : Double
  mut duration_slot : Int32?
  exit_time : Double
  exit_source : Int32
  interpolator_id : Int32
  mut interpolator : @rive.Interpolator?
  conditions : Array[Condition]
  vm_conditions : Array[VmConditionSpec]
  focus_conditions : Array[FocusConditionSpec]
  fire_actions : Array[FireAction]
  actions : Array[TimedAction]
}

///|
#derive(Default)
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
  actions : Array[TimedAction]
}

///|
priv struct Layer {
  states : Array[State]
  mut entry : Int32
  mut any : Int32
  /// The duration binds of its transitions, in the order the file writes
  /// them. A bind's `slot` is its index here, so a frame reads the bound
  /// durations without walking every state and transition.
  durations : Array[BindSource]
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
#derive(Default)
priv struct Machine {
  name : String
  inputs : Array[InputInfo]
  layers : Array[Layer]
  mut unsupported : String
  listeners : Array[Listener]
  listener_defs : Array[ListenerDef]
  pointers : PointerPlan
  mut event : Int32
  mut cur_listener : ListenerDef?
  mut cur_bindable : BindableSpec?
  mut cur_vm_cond : VmConditionSpec?
  mut cur_focus_cond : FocusConditionSpec?
  mut cur_filter : ListenerTrigger?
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
  { ..(Default::default() : Machine), name: text(obj, 55), event: -1, }
}

///|
/// A text style artboard serves its targetless listeners the runs drawn with
/// it. Elsewhere they have no hit area, so drop them and keep the warning a
/// listener without target always produced.
fn Machine::drop_targetless_listeners(m : Machine) -> Unit {
  guard m.targetless_listener else { return }
  m.listener_defs.retain(def => def.target >= 0)
  m.unsupported_listener = true
}

///|
fn is_supported_listener_type(kind : Int32) -> Bool {
  match kind {
    0 | 1 | 2 | 3 | 4 | 5 | 6 | 8 | 9 | 10 | 11 | 12 | 13 | 14 | 15 | 17 => true
    _ => false
  }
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
fn Machine::clear_conditions(m : Machine) -> Unit {
  m.cur_vm_cond = None
  m.cur_focus_cond = None
}

///|
fn Machine::reset_flow(m : Machine) -> Unit {
  m.cur_listener = None
  m.cur_bindable = None
  m.clear_conditions()
  m.cur_filter = None
}

///|
fn listener_trigger(
  kind : Int32,
  event_id~ : Int32 = -1,
  button~ : Int32 = 0,
  vm_path~ : Array[Int32] = [],
  vm_path_relative~ : Bool = false,
) -> ListenerTrigger {
  {
    kind,
    event_id,
    button,
    vm_path,
    vm_path_relative,
    keys: [],
    semantic_actions: [],
    gamepads: [],
  }
}

///|
fn Machine::current_state(
  m : Machine,
  message : String,
) -> (Layer, State) raise {
  guard m.layers.last() is Some(layer) && layer.states.last() is Some(state) else {
    fail(message)
  }
  (layer, state)
}

///|
fn Machine::current_edge(
  m : Machine,
  message : String,
) -> (Layer, State, Arc) raise {
  guard m.current_state(message) is (layer, state) &&
    state.edges.last() is Some(edge) else {
    fail(message)
  }
  (layer, state, edge)
}

///|
fn Machine::take_bindable(m : Machine) -> BindableSpec? {
  match m.cur_bindable {
    Some(b) if b.kind == 590 => {
      m.unsupported = "BindablePropertyList"
      None
    }
    other => other
  }
}

///|
fn int_sentinel_field(
  obj : @rive.RivObject,
  key : Int32,
  message : String,
) -> Int32 raise {
  match obj.props.get(key) {
    None => -1
    Some(@rive.Uint(v)) if v == 0xFFFF_FFFFU => -1
    Some(@rive.Uint(v)) if v <= 2147483647U => v.reinterpret_as_int()
    _ => fail(message)
  }
}

///|
fn Machine::read_comparator(m : Machine, obj : @rive.RivObject) -> Unit {
  let comp : VmComparatorSpec = match obj.kind {
    479 => {
      let binding = m.cur_bindable
      m.cur_bindable = None
      match binding {
        Some(b) => PropertyViewModel(b)
        None => Unsupported
      }
    }
    484 => Literal(Number(number(obj.props.get(652), 0.0)))
    481 => Literal(Boolean(number(obj.props.get(647), 0.0) != 0.0))
    486 => Literal(Text(text(obj, 654)))
    483 => Literal(Color(color_argb(obj.props.get(651))))
    485 => Literal(EnumVal(int_field(obj, 653, 0), -1))
    505 => Literal(Trigger(int_field(obj, 689, 0).reinterpret_as_uint()))
    593 => SelfChanged
    667 => {
      let id = int_field(obj, 977, -1)
      if m.cur_focus_cond is Some(fc) {
        fc.target_id = id
        return
      }
      PropertyComponent(id, int_field(obj, 978, 0))
    }
    496 => PropertyArtboard(int_field(obj, 677, 0))
    602 => ValueAsset(uint_field(obj, 653, EMPTY_ASSET_ID))
    _ => Unsupported
  }
  if m.cur_vm_cond is Some(vc) && vc.operands.length() < 2 {
    vc.operands.push(comp)
  }
}

///|
fn Machine::take_path(
  m : Machine,
  obj : @rive.RivObject,
  key : Int32,
  fallback~ : Bool = true,
) -> (Array[Int32], Bool) {
  let path = prop_path_bytes(obj, key)
  let pending = m.pending_bind_path
  m.pending_bind_path = None
  if fallback && path.is_empty() && pending is Some(pair) {
    pair
  } else {
    (path, false)
  }
}

///|
fn Machine::read_listener(m : Machine, obj : @rive.RivObject) -> Unit {
  let target = int_field(obj, 224, -1)
  let phase = int_field(obj, 535, 0)
  let flags = int_field(obj, 1137, 0)
  m.cur_listener = None
  m.cur_bindable = None
  m.cur_filter = None
  m.event = -1
  let def : ListenerDef = { target, phase, triggers: [], actions: [], }
  if obj.kind == 114 {
    let event = int_field(obj, 225, 0)
    let (vm_path, vm_path_relative) = m.take_path(
      obj,
      868,
      fallback=event == 11,
    )
    if flags != 0 ||
      !is_supported_listener_type(event) ||
      !(phase == 0 || (phase == 1 && event == 2)) {
      m.unsupported_listener = true
      return
    }
    let tr = listener_trigger(
      event,
      event_id=int_field(obj, 399, -1),
      vm_path~,
      vm_path_relative~,
    )
    def.triggers.push(tr)
    if event is (15 | 17) {
      m.cur_filter = Some(tr)
    }
    if target >= 0 {
      m.event = event
    }
  } else if flags != 0 || !(phase is (0 | 1)) {
    m.unsupported_listener = true
    return
  }
  if target < 0 {
    m.targetless_listener = true
  }
  m.listener_defs.push(def)
  m.cur_listener = Some(def)
}

///|
fn Machine::read_trigger(m : Machine, obj : @rive.RivObject) -> Bool {
  let kind = obj.kind
  m.cur_filter = None
  if kind == 669 {
    m.cur_bindable = None
  }
  guard m.cur_listener is Some(def) else { return false }
  if def.phase != 0 && kind is (659 | 660 | 669 | 973) {
    return false
  }
  let tr = match kind {
    659 => listener_trigger(5, event_id=int_field(obj, 962, -1))
    660 => {
      let (vm_path, vm_path_relative) = m.take_path(obj, 963)
      listener_trigger(11, vm_path~, vm_path_relative~)
    }
    669 => {
      guard int_field(obj, 965, 0) == 16 else { return false }
      listener_trigger(16)
    }
    665 => listener_trigger(15)
    973 => listener_trigger(17)
    666 => {
      guard int_field(obj, 965, 8) == 8 else { return false }
      listener_trigger(8)
    }
    _ => {
      let event = int_field(obj, 965, 0)
      let (raw, valid) = if kind == 155 {
        uint_field_strict(obj, 468, 0U)
      } else {
        (0U, true)
      }
      guard valid &&
        raw <= 2U &&
        is_supported_listener_type(event) &&
        (def.phase == 0 || (def.phase == 1 && event == 2)) else {
        return false
      }
      listener_trigger(event, button=raw.reinterpret_as_int())
    }
  }
  def.triggers.push(tr)
  if kind is (669 | 665 | 973) {
    m.cur_filter = Some(tr)
  }
  true
}

///|
/// Why: an empty filter accepts any input. Keep malformed entries inert and
/// retain valid siblings, including a valid phase with an out-of-range key.
fn Machine::read_filter(m : Machine, obj : @rive.RivObject) -> Unit {
  guard m.cur_filter is Some(tr) else {
    m.unsupported_listener = true
    return
  }
  match (tr.kind, obj.kind) {
    (16, 670) => {
      let code = match obj.props.get(1010) {
        None => 0
        Some(@rive.Uint(v)) if v <= 2U => v.reinterpret_as_int()
        _ => {
          m.unsupported_listener = true
          -1
        }
      }
      if !tr.semantic_actions.contains(code) {
        tr.semantic_actions.push(code)
      }
    }
    (15, 664) => {
      let (key_type, key_ok) = uint_field_strict(obj, 971, KEY_TYPE_WILDCARD)
      let (phase, phase_ok) = uint_field_strict(obj, 972, 0U)
      let (modifiers, mod_ok) = uint_field_strict(obj, 973, 0U)
      guard key_ok && phase_ok && mod_ok else {
        m.unsupported_listener = true
        tr.keys.push({ key_type: 0U, key_phase: 0U, modifiers: 0xffff_ffffU, })
        return
      }
      if (
          key_type != KEY_TYPE_WILDCARD &&
          (key_type == 0U || key_type > 0xffffU)
        ) ||
        phase > 7U ||
        modifiers > 15U {
        m.unsupported_listener = true
      }
      let key_phase = if phase > 7U { 0U } else { phase }
      tr.keys.push({ key_type, key_phase, modifiers, })
    }
    (17, 974) => {
      let (kind, kind_ok) = uint_field_strict(obj, 1021, 0U)
      let (mapping, map_ok) = uint_field_strict(obj, 1018, 0U)
      let (input_index, idx_ok) = uint_field_strict(obj, 1019, 0U)
      let (phase, phase_ok) = uint_field_strict(obj, 1020, 1U)
      guard kind_ok && map_ok && idx_ok && phase_ok else {
        m.unsupported_listener = true
        tr.gamepads.push({
          kind: 0xffff_ffffU,
          mapping: 0xffff_ffffU,
          input_index: 0xffff_ffffU,
          button_phase: 0U,
        })
        return
      }
      let max_index = match kind {
        0U => if mapping == 0U { 16U } else { 31U }
        1U => if mapping == 0U { 5U } else { 15U }
        _ => 0xffff_ffffU
      }
      if kind > 3U || mapping > 1U || input_index > max_index || phase > 3U {
        m.unsupported_listener = true
      }
      let button_phase = if phase > 3U { 0U } else { phase }
      tr.gamepads.push({ kind, mapping, input_index, button_phase, })
    }
    _ => m.unsupported_listener = true
  }
}

///|
fn Machine::read_action(m : Machine, obj : @rive.RivObject) -> Unit {
  let kind = obj.kind
  let flags = int_field(obj, 980, 0)
  let action : ListenerAction = match kind {
    126 => Align(int_field(obj, 240, -1), number(obj.props.get(541), 0) != 0)
    168 => Report(int_field(obj, 389, -1))
    487 => {
      let binding = m.cur_bindable
      m.cur_bindable = None
      let (raw, valid) = uint_field_strict(obj, 453, 0U)
      let (index, valid_index) = uint_field_strict(obj, 454, 0U)
      if binding is Some({ kind: 590, .. }) ||
        !valid ||
        !valid_index ||
        raw > 11U ||
        (raw is (8U | 9U | 10U) && index >= 64U) {
        m.unsupported_listener = true
      }
      let input = if valid { raw } else { 0xffff_ffffU }
      let slot = if valid_index { index } else { 0xffff_ffffU }
      ChangeModel(binding, input, slot)
    }
    652 => Focus(int_field(obj, 952, -1))
    672 => Request(Traverse(int_field(obj, 1011, 0)))
    1037 => Request(ClearFocus)
    _ =>
      Input({
        kind,
        input: int_field(obj, 227, -1),
        nested_input: int_field(obj, 400, -1),
        value: match kind {
          115 => 1.0
          117 => number(obj.props.get(228), 1)
          _ => number(obj.props.get(229), 0)
        },
      })
  }
  let parent = (flags >> 1) & 3
  if parent is (1 | 2) {
    guard m.layers.last() is Some(layer) && layer.states.last() is Some(state) else {
      return
    }
    let timed = { occurs: flags & 1, action, }
    if parent == 2 {
      state.actions.push(timed)
    } else if state.edges.last() is Some(edge) {
      edge.actions.push(timed)
    }
    return
  }
  guard m.cur_listener is Some(def) else {
    m.unsupported_listener = true
    return
  }
  if action is Input(change) && change.nested_input < 0 {
    let expected = match kind {
      115 => "trigger"
      117 => "boolean"
      _ => "number"
    }
    guard m.inputs.get(change.input) is Some(input) && input.kind == expected else {
      m.unsupported_listener = true
      return
    }
    if m.event is (2 | 3 | 6) {
      m.listeners.push({
        target: def.target,
        event: m.event,
        input: change.input,
        action: kind,
        value: change.value,
      })
    }
  }
  def.actions.push(action)
}

///|
fn Machine::read(m : Machine, obj : @rive.RivObject) -> Unit raise {
  let kind = obj.kind
  if !(kind is (643 | 614 | 114 | 660)) {
    m.pending_bind_path = None
  }
  if parse_bindable_spec(obj) is Some(bindable) {
    bindable.site = m.bindable_sites
    m.bindable_sites += 1
    m.cur_bindable = Some(bindable)
    if m.cur_filter is Some({ kind: 16, .. }) {
      m.cur_filter = None
    }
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
      m.reset_flow()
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
        int_sentinel_field(obj, 167, "a blend must reference a numeric input")
      } else {
        int_field(obj, 167, -1)
      }
      let driver_bindable = if kind == 528 { m.take_bindable() } else { None }
      layer.states.push({
        ..(Default::default() : State),
        kind,
        clip: int_field(obj, 149, -1),
        driver,
        driver_bindable,
        speed: number(obj.props.get(292), 1),
        reset: (int_field(obj, 536, 0) & 2) != 0,
      })
      m.last_component = 1
      m.cur_listener = None
      if kind != 528 {
        m.cur_bindable = None
      }
      m.clear_conditions()
      m.cur_filter = None
    }
    75 | 77 => {
      let (_, state) = m.current_state("blend source without state")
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
        m.take_bindable()
      } else {
        None
      }
      let position = if kind == 75 {
        number(obj.props.get(166), 0)
      } else {
        number(obj.props.get(297), 100)
      }
      let clip = int_sentinel_field(obj, 165, "invalid blend animation")
      state.sources.push({ clip, input, position, bindable, })
    }
    65 | 78 => {
      let (_, state) = m.current_state("transition without state")
      let raw_interp = int_field(obj, 349, 1)
      if raw_interp == 5 {
        m.unsupported = "ScriptedInterpolator"
      } else if raw_interp < 0 || raw_interp > 4 {
        m.unsupported = "transition interpolation"
      }
      let interpolator_id = int_field(obj, 350, -1)
      state.edges.push({
        ..(Default::default() : Arc),
        to: int_field(obj, 151, -1),
        flags: int_field(obj, 152, 0),
        duration: number(obj.props.get(158), 0),
        exit_time: number(obj.props.get(160), 0),
        exit_source: int_field(obj, 171, -1),
        interpolator_id,
      })
      m.last_component = 2
      m.reset_flow()
    }
    68 | 70 | 71 => {
      let (_, _, edge) = m.current_edge("condition without transition")
      edge.conditions.push({
        kind,
        input: int_field(obj, 155, -1),
        op: int_field(obj, 156, 0),
        target: number(obj.props.get(157), 0),
      })
      m.clear_conditions()
    }
    482 | 497 => {
      let (_, _, edge) = m.current_edge("condition without transition")
      let vc : VmConditionSpec = { op: int_field(obj, 650, 0), operands: [], }
      edge.vm_conditions.push(vc)
      m.cur_vm_cond = Some(vc)
      m.cur_focus_cond = None
      m.cur_bindable = None
    }
    1038 => {
      let (_, _, edge) = m.current_edge("condition without transition")
      let fc : FocusConditionSpec = {
        op: int_field(obj, 650, 0),
        target_id: -1,
      }
      edge.focus_conditions.push(fc)
      m.cur_focus_cond = Some(fc)
      m.cur_vm_cond = None
      m.cur_bindable = None
    }
    479
    | 484
    | 481
    | 486
    | 483
    | 485
    | 505
    | 593
    | 667
    | 496
    | 602
    | 601
    | 630 => m.read_comparator(obj)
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
        let bind = BindSource::read(obj, read_path=kind == 447)
        edge.duration_slot = Some(layer.durations.length())
        layer.durations.push(bind)
        if bind.converter_id >= 0 {
          m.converter_ids.insert(bind.converter_id)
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
      let (vm_path, vm_path_relative) = if kind == 614 {
        m.take_path(obj, 871)
      } else {
        ([], false)
      }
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
      if m.cur_filter is Some({ kind: 16, .. }) {
        m.cur_filter = None
      }
      if m.layers.last() is Some(layer) && layer.states.last() is Some(state) {
        if m.last_component == 2 && state.edges.last() is Some(edge) {
          edge.fire_actions.push(fa)
        } else if m.last_component == 1 {
          state.fire_actions.push(fa)
        }
      }
    }
    114 | 654 => m.read_listener(obj)
    658 | 155 | 659 | 660 | 669 | 665 | 973 | 666 =>
      if !m.read_trigger(obj) {
        m.unsupported_listener = true
      }
    670 | 664 | 974 => m.read_filter(obj)
    115 | 117 | 118 | 126 | 168 | 487 | 652 | 672 | 1037 => {
      // Why: a gamepad filter may continue after a listener action.
      if m.cur_filter is Some(tr) && tr.kind != 17 {
        m.cur_filter = None
      }
      m.read_action(obj)
    }
    646 => {
      if m.cur_filter is Some({ kind: 16, .. }) {
        m.cur_filter = None
      }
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
  guard m.unsupported.is_empty() else { return }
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
  if b.to_target.converter_id >= 0 {
    m.converter_ids.insert(b.to_target.converter_id)
  }
  if b.site >= 0 &&
    !seen.contains(b.site) &&
    b.to_target.converter_id >= 0 &&
    !b.to_target.path.is_empty() {
    seen.insert(b.site)
    m.ease_bindables.push(b)
  }
}

///|
fn Machine::validate(m : Machine, nclips : Int32) -> Unit raise {
  guard m.unsupported.is_empty() else { return }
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
          for comp in vc.operands {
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
  /// Timing reference for blend sources and the outgoing state. Single
  /// animations use the position of their clip clock while active.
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
  /// Indexed by the transition's slot in `Layer::durations`.
  durations : Array[DurationSlot]
  mut parked : Array[DurationSlot]?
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
priv struct MachineInstance {
  machine : Machine
  cursors : Array[Cursor]
  values : Array[Double]
  vm_listener_consumed : Ref[UInt64]
  synced_inputs : Map[Int32, Double]
  held_events : HeldEvents
}

///|
/// Why: each machine owns a single set of interpolators shared by all its
/// layers. A style machine without a host focus manager keeps per-layer focus.
fn Machine::instantiate(
  self : Machine,
  focus? : FocusManager,
  scope~ : Int32 = 0,
) -> MachineInstance {
  let eases : Map[(Int32, Int32, Int32, Int32), EaseSite] = Map([])
  let cursors = self.layers.map(layer => {
    match focus {
      Some(manager) => Cursor::new(layer, focus=manager, scope~, eases~)
      None => Cursor::new(layer, eases~)
    }
  })
  {
    machine: self,
    cursors,
    values: self.inputs.map(input => input.initial),
    vm_listener_consumed: Ref(0UL),
    synced_inputs: Map([]),
    held_events: Default::default(),
  }
}

///|
fn MachineInstance::clear_triggers(self : MachineInstance) -> Unit {
  for i, input in self.machine.inputs {
    if input.kind == "trigger" {
      self.values[i] = 0.0
    }
  }
}

///|
fn MachineInstance::reset_bindings(self : MachineInstance) -> Unit {
  self.vm_listener_consumed.val = 0UL
  for cur in self.cursors {
    cur.vm_consumed.clear()
    cur.forget_durations()
    cur.restart_eases()
  }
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
    durations: layer.durations.map(_ => DurationSlot::new()),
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
/// read with the value of the frame before, as `DurationSlot::input`
/// explains.
fn Cursor::refresh_durations(
  c : Cursor,
  layer : Layer,
  store : VmStore,
  context : Array[Int32],
  deferred~ : HostSyncs = [],
) -> Unit {
  for slot, bind in layer.durations {
    guard bind.writes_target() && c.durations.get(slot) is Some(state) else {
      continue
    }
    guard bind.resolve(store, context) is Some((inst_id, prop_idx, cell)) else {
      // Why: upstream unbinds a bind whose source is gone, and its converter
      // starts over when a source resolves again.
      state.ease = None
      state.read = None
      continue
    }
    let once = (bind.flags & 4) != 0
    let source = (inst_id, prop_idx)
    if once && state.once_source == source {
      continue
    }
    let found : DurationInput = {
      source,
      seq: cell.changed_seq,
      value: read_cell_data_val(cell, inst_id, prop_idx),
    }
    let (input, seq) = state.input(found, store, deferred~)
    let converted = if bind.converter_id < 0 {
      input
    } else {
      let clock = store.ease_clock
      let (ease, first) = match state.ease {
        Some(ease) if ease.source == source => (ease, ease.step != clock.step)
        _ => {
          // A bind reading a different cell starts over, as on a rebind.
          let ease : DurationEase = {
            source,
            root: { leaf: None, items: Map([]), },
            once: Map([]),
            inputs: [],
            seq: 0UL,
            step: 0UL,
          }
          state.ease = Some(ease)
          (ease, true)
        }
      }
      if !first && ease.seq == seq && bind_inputs_current(store, ease.inputs) {
        continue
      }
      let scope = ConverterScope::new(slot, Some(ease.once), Some([]))
      // A later read sees the stepped value without advancing the chain.
      scope.ease = Some({
        node: ease.root,
        site: None,
        clock,
        order: if first {
          EASE_KEYFRAME
        } else {
          EASE_CONDITION
        },
        to_source: false,
      })
      let value = bind.convert(
        store,
        context,
        input,
        is_main=(bind.flags & 1) == 0,
        scope=Some(scope),
      )
      ease.inputs = scope.read_cells()
      ease.seq = seq
      if first {
        ease.step = clock.step
      }
      value
    }
    // Only a number can be written to the duration property.
    if converted is Number(v) {
      if once {
        state.once_source = source
      }
      state.ms = bound_duration_ms(v)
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
fn DurationSlot::input(
  self : DurationSlot,
  found : DurationInput,
  store : VmStore,
  deferred~ : HostSyncs,
) -> (DataVal, UInt64) {
  let step = store.ease_clock.step
  // Why: another cell can carry the same counter, an instance that was just
  // made among them, so the step alone does not tell that this is the read.
  let read : DurationRead = match self.read {
    Some(read) if read.step == step &&
      read.cell.source == found.source &&
      read.cell.seq == found.seq => read
    _ => {
      let before = match self.read {
        Some(last) if last.cell.source == found.source => Some(last.cell)
        _ => None
      }
      let fresh : DurationRead = { step, cell: found, before, }
      self.read = Some(fresh)
      fresh
    }
  }
  if read.before is Some(before) &&
    deferred.any(sync => sync.cell == found.source && sync.seq == found.seq) {
    (before.value, before.seq)
  } else {
    (found.value, found.seq)
  }
}

///|
/// A fresh store reuses instance IDs, so a `Once` bind would otherwise keep
/// the value it took from another instance.
fn Cursor::forget_durations(c : Cursor) -> Unit {
  c.durations.map_in_place(_ => DurationSlot::new())
}

///|
/// Keep what this cursor knows about its bound durations for
/// `unpark_durations`, and start over as on a first bind.
fn Cursor::park_durations(c : Cursor) -> Unit {
  guard !c.durations.is_empty() else { return }
  c.parked = Some(c.durations.copy())
  c.forget_durations()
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
fn Cursor::unpark_durations(c : Cursor, remap : Array[(Int32, Int32)]) -> Unit {
  guard c.parked is Some(slots) else { return }
  c.parked = None
  for i, slot in slots {
    let inst = match (slot.read, slot.ease) {
      (Some(read), _) => read.cell.source.0
      (_, Some(ease)) => ease.source.0
      _ => continue
    }
    guard remap.iter().find_first(pair => pair.0 == inst) is Some((_, to)) &&
      to >= 0 else {
      continue
    }
    slot.once_source = (to, slot.once_source.1)
    if slot.ease is Some(ease) {
      ease.source = (to, ease.source.1)
      // Change counters of the replaced store tell nothing here.
      ease.inputs = []
    }
    if slot.read is Some(read) {
      read.cell.source = (to, read.cell.source.1)
      if read.before is Some(before) {
        before.source = (to, before.source.1)
      }
    }
    c.durations[i] = slot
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
  if arc.duration_slot is Some(idx) && c.durations.get(idx) is Some(slot) {
    slot.ms
  } else {
    arc.duration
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
/// Why: even a transition that cannot interrupt the current mix observes
/// trigger changes. Check interruptibility only after the edge matches.
fn Cursor::ready_transition(
  c : Cursor,
  ctx : MachineContext,
  layer : Layer,
  used_triggers~ : Set[Int32] = Set([]),
) -> (Arc, Array[(Int32, Int32, UInt64)])? {
  let { store, vm_context, events, instance, } = ctx
  let { board, frame, .. } = events
  let state = layer.states[c.selected]
  let values = instance.values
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
      if (arc.flags & 4) != 0 && !c.crossed_exit_time(arc, state, board.clips) {
        continue
      }
      if !arc.conditions.iter().all(cond => cond.matches(values, used_triggers)) {
        continue
      }
      let reads : TriggerReads = { consumed: c.vm_consumed, touched: [], }
      guard arc.vm_conditions
        .iter()
        .all(vc => {
          eval_vm_condition(
            vc,
            board,
            frame,
            store,
            vm_context,
            reads,
            eases=Some(c.eases),
            trigger_baseline=c.trigger_baseline,
          )
        }) else {
        continue
      }
      if arc.focus_conditions
        .iter()
        .all(fc => {
          fc.target_id >= 0 &&
          c.focus.has_focus_at(c.focus_scope, fc.target_id) == (fc.op == 0)
        }) {
        return if c.can_interrupt() { Some((arc, reads.touched)) } else { None }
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
  ctx : MachineContext,
  deferred : HostSyncs,
) -> Unit {
  c.refresh_durations(layer, ctx.store, ctx.vm_context, deferred~)
  let clips = ctx.events.board.clips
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
  ctx : MachineContext,
  layer : Layer,
  used_triggers : Set[Int32],
) -> (Int32, Arc)? {
  guard c.ready_transition(ctx, layer, used_triggers~) is Some((arc, touched)) else {
    return None
  }
  let clips = ctx.events.board.clips
  let old_selected = c.selected
  let state = layer.states[old_selected]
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
