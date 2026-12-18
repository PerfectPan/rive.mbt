///|
/// Maximum nesting depth when resolving ViewModel paths or cloning instances.
const MAX_VM_DEPTH : Int32 = 16

///|
/// Maximum ViewModel instances allocated in a single player's store.
const MAX_VM_INSTANCES : Int32 = 512

///|
/// A property declaration. Enum names are in index order. For a nested model,
/// `ref_view_model` identifies its definition in the file.
#derive(ToJson)
pub struct ViewModelPropInfo {
  name : String
  kind : String
  enum_values : Array[String]
  ref_view_model : Int32
}

///|
/// The properties and named instances declared by a model. Read current property
/// values from a player bound to an instance.
#derive(ToJson)
pub struct ViewModelInfo {
  name : String
  properties : Array[ViewModelPropInfo]
  instances : Array[String]
}

///|
/// A snapshot tagged by `kind`. For enums, read the index and resolved name. For
/// triggers, compare counts to observe new pulses. An image property holds
/// a file asset index. If cleared, `image` is None and omitted from JSON.
#derive(ToJson)
pub struct VmValue {
  kind : String
  number : Double
  text : String
  boolean : Bool
  color : UInt32
  enum_index : Int32
  enum_value : String
  trigger_count : UInt32
  image : Int32?
}

///|
/// One property of the requested instance. Join the instance path and `name` with
/// a slash to address the property from the root.
#derive(ToJson)
pub struct VmPropertyEntry {
  name : String
  kind : String
  value : VmValue
}

///|
priv struct VmEnumDef {
  values : Array[String]
}

///|
/// A `DataBind` (446/447) record written after a file-level converter, on one
/// of its properties or on an argument of its template or a value token of
/// its formula. `target` is -1 for the converter itself, otherwise the
/// argument's or token's index.
priv struct ConverterBindSpec {
  target : Int32
  property : Int32
  flags : Int32
  mut converter_id : Int32
  source_path : Array[Int32]
}

///|
priv struct StringTemplateArgDef {
  kind : Int32
  name : String
  number_val : Double
  text_val : String
}

///|
/// `DataConverterStringTemplate (177)`: its delimiters and arguments in file
/// order.
priv struct StringTemplateDef {
  open_delimiter : String
  close_delimiter : String
  args : Array[StringTemplateArgDef]
}

///|
priv struct VmConverterDef {
  kind : Int32
  op_type : Int32
  op_value : Double
  flags : Int32
  decimals : Int32
  color_format : String
  trim_type : Int32
  pad_length : Int32
  pad_text : String
  pad_type : Int32
  min_in : Double
  max_in : Double
  min_out : Double
  max_out : Double
  interpolation_type : Int32
  interpolator_id : Int32
  view_model_id : Int32
  group_items : Array[Int32]
  source_path : Array[Int32]
  template : StringTemplateDef?
  /// Binds on the converter's properties, or on its arguments and value
  /// tokens. A `DataConverterInterpolator` keeps the bind on its duration
  /// (756) among them.
  binds : Array[ConverterBindSpec]
  /// `DataConverterFormula (536)`: its tokens reduced to a program.
  mut formula : FormulaDef?
  /// Evaluating this converter reaches a string template, a formula, a group
  /// or a converter with binds. Only those chains keep evaluation state: a
  /// work budget shared by the whole chain and the converters being
  /// evaluated, which cuts a path that returns to one.
  mut needs_scope : Bool
  /// The chain reaches a converter that is missing, unsupported or calls
  /// random. A bind that uses it still runs, and its board reports it.
  mut chain_unsupported : Bool
  /// `DataConverterInterpolator (534)`: its seconds and its file interpolator
  /// slot.
  duration : Double
  ease_interpolator : Int32
  /// Whether evaluating this converter can reach an interpolator, through
  /// group items or the converters its binds use, so only those chains keep
  /// easing state.
  mut reaches_ease : Bool
  /// The chain reaches an interpolator whose slot only a script can ease
  /// with. The value then passes through as before the converter was
  /// supported.
  mut ease_unsupported : Bool
}

///|
priv struct VmPropDef {
  name : String
  kind : Int32
  enum_id : Int32
  ref_vm : Int32
  symbol_type : Int32
  /// The property's direction marks it an input (`ViewModelProperty::isInput`).
  input : Bool
}

///|
priv struct VmTemplateListItem {
  vm_id : Int32
  inst_idx : Int32
}

///|
priv struct VmTemplateVal {
  prop_id : Int32
  kind : Int32
  number : Double
  text : String
  boolean : Bool
  color : UInt32
  uint_val : UInt32
  list_items : Array[VmTemplateListItem]
  mut truncated : Bool
}

///|
priv struct VmInstanceTemplate {
  name : String
  values : Array[VmTemplateVal]
}

///|
priv struct VmModelDef {
  name : String
  properties : Array[VmPropDef]
  instances : Array[VmInstanceTemplate]
}

///|
priv struct VmCatalog {
  enums : Array[VmEnumDef]
  converters : Array[VmConverterDef]
  interpolators : Array[@rive.Interpolator?]
  models : Array[VmModelDef]
}

///|
priv struct VmCell {
  name : String
  kind : String
  prop_kind : Int32
  enum_id : Int32
  ref_vm : Int32
  symbol_type : Int32
  mut present : Bool
  mut number : Double
  mut text : String
  mut boolean : Bool
  mut color : UInt32
  mut enum_index : Int32
  mut trigger_count : UInt32
  mut symbol_index : UInt32
  mut image : Int32?
  mut ref_inst : Int32
  list_items : Array[VmListItem]
  mut changed_seq : UInt64
  // Why: the latest sequence suffices for conditions. Listeners also need
  // earlier writes to the same cell, including a burst just after a rebind.
  mut earlier_changes : Array[UInt64]?
  /// The latest change, while a state or a transition reported it. That number
  /// counts for conditions and relays; the listeners read the number
  /// `VmStore::release_state_reports` gives the report instead.
  mut state_seq : UInt64
}

///|
priv struct VmInstanceRuntime {
  vm_id : Int32
  cells : Array[VmCell]
  live : Bool
  mut vertex_symbols : Map[Int32, VmCell]?
}

///|
priv struct VmStore {
  catalog : VmCatalog
  global_vm_ids : Array[Int32]
  manifest : Manifest
  assets : Array[FileAsset]
  instances : Array[VmInstanceRuntime]
  free_slots : Array[Int32]
  mut live_count : Int32
  mut seq : UInt64
  mut listener_floor : UInt64
  mut next_list_item_id : UInt64
  /// Set while the states and transitions of a machine run their actions in a
  /// new frame. Upstream reports what they write to the listeners of the next
  /// frame, after it has advanced the machine.
  mut state_reports : Bool
  /// The cells states and transitions wrote in the frame being advanced, in
  /// the order of their reports. A listener pass of a later frame releases
  /// them.
  state_reported : Array[VmCell]
  /// The clock step of the latest report in `state_reported`.
  mut report_step : UInt64
  /// The evaluation in progress. Each player has a store of its own, and every
  /// artboard instance of it reaches the store.
  ease_clock : EaseClock
}

///|
priv struct InstLimits {
  strict : Bool
  mut error : String
}

///|
fn empty_vm_catalog() -> VmCatalog {
  { enums: [], converters: [], interpolators: [], models: [], }
}

///|
/// Decode a packed sequence of varuint32 IDs stored in a `Blob` property
/// (`sourcePathIds=588`, `dataBindPathIds=582`, `viewModelPathIds=871/963`, `path=920`).
/// Rejects truncated, overflowing, or over-deep blobs cleanly instead of
/// returning a truncated prefix that could bind to the wrong property.
fn decode_varuint_path(bytes : Bytes) -> Array[Int32] {
  let out : Array[Int32] = []
  let len = bytes.length()
  let mut pos = 0
  while pos < len {
    if out.length() >= MAX_VM_DEPTH + 2 {
      return []
    }
    let mut val : UInt64 = 0UL
    let mut shift = 0
    let mut ok = false
    while pos < len && shift < 35 {
      let b = bytes[pos].to_int().to_uint64()
      pos += 1
      val = val | ((b & 0x7FUL) << shift)
      if (b & 0x80UL) == 0UL {
        ok = true
        break
      }
      shift += 7
    }
    if !ok || val > 2147483647UL {
      return []
    }
    out.push(val.to_int())
  }
  out
}

///|
fn prop_path_bytes(obj : @rive.RivObject, key : Int32) -> Array[Int32] {
  match obj.props.get(key) {
    Some(@rive.Blob(bytes)) => decode_varuint_path(bytes)
    _ => []
  }
}

///|
/// Why: a name-based DataBindContext can carry extra IDs after its
/// manifest path ID. Decode the entire blob before discarding the tail
/// so a malformed varuint still rejects the whole reference.
fn data_bind_source_path(obj : @rive.RivObject, flags : Int32) -> Array[Int32] {
  let ids = prop_path_bytes(obj, 588)
  match ids {
    [path_id, ..] if obj.kind == 447 && (flags & 16) != 0 => [path_id]
    _ => ids
  }
}

///|
fn vm_prop_kind_label(kind : Int32) -> String {
  match kind {
    431 => "number"
    443 => "string"
    448 => "boolean"
    440 => "color"
    439 | 509 | 511 => "enum"
    502 => "trigger"
    436 => "viewModel"
    434 => "list"
    563 | 564 => "symbol"
    585 => "image"
    584 | 1034 | 1043 => "asset"
    598 => "artboard"
    _ => "unknown"
  }
}

///|
/// Whether a property's componentProps (957) marks it an input: direction bits
/// 0-1 are input (1) or both (3) (`ViewModelProperty::isInput`).
fn is_vm_input_direction(component_props : Int32) -> Bool {
  let direction = component_props & 3
  direction == 1 || direction == 3
}

///|
fn is_vm_property_kind(kind : Int32) -> Bool {
  kind == 430 ||
  kind == 431 ||
  kind == 434 ||
  kind == 436 ||
  kind == 439 ||
  kind == 440 ||
  kind == 443 ||
  kind == 448 ||
  kind == 502 ||
  kind == 509 ||
  kind == 511 ||
  kind == 563 ||
  kind == 564 ||
  kind == 584 ||
  kind == 585 ||
  kind == 598 ||
  kind == 1034 ||
  kind == 1043
}

///|
fn is_vm_instance_value_kind(kind : Int32) -> Bool {
  kind == 426 ||
  kind == 427 ||
  kind == 428 ||
  kind == 432 ||
  kind == 433 ||
  kind == 441 ||
  kind == 442 ||
  kind == 444 ||
  kind == 449 ||
  kind == 501 ||
  kind == 565 ||
  kind == 566 ||
  kind == 586 ||
  kind == 587 ||
  kind == 599 ||
  kind == 1035 ||
  kind == 1044
}

///|
fn is_data_converter_kind(kind : Int32) -> Bool {
  kind == 177 ||
  kind == 488 ||
  kind == 489 ||
  kind == 490 ||
  kind == 499 ||
  kind == 500 ||
  kind == 504 ||
  kind == 514 ||
  kind == 515 ||
  kind == 516 ||
  kind == 517 ||
  kind == 519 ||
  kind == 530 ||
  kind == 531 ||
  kind == 532 ||
  kind == 534 ||
  kind == 535 ||
  kind == 536 ||
  kind == 568 ||
  kind == 591 ||
  kind == 617 ||
  kind == 629
}

///|
fn parse_converter(obj : @rive.RivObject) -> VmConverterDef {
  let default_op_type = match obj.kind {
    514 => 2 // multiply
    515 => 3 // divide
    _ => 0
  }
  let default_op_val = match obj.kind {
    514 => @math.PI / 180.0
    515 => 100.0
    _ => 1.0
  }
  let open_delimiter = match obj.props.get(485) {
    Some(@rive.Text(s)) => s
    _ => "${"
  }
  let close_delimiter = match obj.props.get(486) {
    Some(@rive.Text(s)) => s
    _ => "}"
  }
  let template : StringTemplateDef? = if obj.kind == 177 {
    Some({ open_delimiter, close_delimiter, args: [], })
  } else {
    None
  }
  {
    kind: obj.kind,
    op_type: int_field(obj, 682, default_op_type),
    op_value: number(obj.props.get(681), default_op_val),
    flags: int_field(obj, 764, int_field(obj, 715, 0)),
    decimals: int_field(obj, 765, int_field(obj, 669, 0)),
    color_format: text(obj, 766),
    trim_type: int_field(obj, 746, 1),
    pad_length: int_field(obj, 743, 1),
    pad_text: text(obj, 744),
    pad_type: int_field(obj, 745, 0),
    min_in: number(obj.props.get(716), 1.0),
    max_in: number(obj.props.get(717), 1.0),
    min_out: number(obj.props.get(718), 1.0),
    max_out: number(obj.props.get(719), 1.0),
    interpolation_type: int_field(obj, 713, 1),
    interpolator_id: int_field(obj, 714, -1),
    view_model_id: int_field(obj, 816, -1),
    group_items: [],
    source_path: prop_path_bytes(obj, 711),
    template,
    binds: [],
    formula: None,
    needs_scope: false,
    chain_unsupported: false,
    duration: number(obj.props.get(756), 1.0),
    ease_interpolator: int_field(obj, 758, -1),
    reaches_ease: false,
    ease_unsupported: false,
  }
}

///|
/// A formula token record as the compiler reads it. Upstream defaults a
/// value token to 1 and an operation or a function to its first kind.
fn formula_token(obj : @rive.RivObject) -> FormulaToken {
  match obj.kind {
    543 => TokenValue(number(obj.props.get(777), 1.0))
    541 => TokenOperation(int_field(obj, 775, 0))
    542 => TokenFunction(int_field(obj, 776, 0))
    545 => TokenInput
    544 => TokenOpen
    540 => TokenClose
    _ => TokenSeparator
  }
}

///|
fn is_formula_token_kind(kind : Int32) -> Bool {
  kind == 538 ||
  kind == 540 ||
  kind == 541 ||
  kind == 542 ||
  kind == 543 ||
  kind == 544 ||
  kind == 545
}

///|
fn VmConverterDef::is_unsupported(self : VmConverterDef) -> Bool {
  if !is_supported_converter_kind(self.kind) {
    true
  } else {
    match self.formula {
      Some(formula) => formula.unsupported
      None => false
    }
  }
}

///|
/// Visits the backward searches for cyclic converter binds may make in total;
/// past it the evaluation's own path check remains the guard.
const MAX_CONVERTER_GRAPH_WORK : Int32 = 16384

///|
fn link_predecessors(
  predecessors : Array[Array[Int32]],
  to : Int32,
  from : Int32,
) -> Unit {
  if to >= 0 && to < predecessors.length() {
    predecessors[to].push(from)
  }
}

///|
/// Mark `start` and every converter that can reach it.
fn sweep_predecessors(
  predecessors : Array[Array[Int32]],
  start : Int32,
  marked : Array[Bool],
) -> Unit {
  if start < 0 || start >= marked.length() || marked[start] {
    return
  }
  let pending : Array[Int32] = [start]
  marked[start] = true
  while pending.length() > 0 {
    guard pending.pop() is Some(id) else { break }
    for before in predecessors[id] {
      if !marked[before] {
        marked[before] = true
        pending.push(before)
      }
    }
  }
}

///|
fn references_missing_converter(conv : VmConverterDef, count : Int32) -> Bool {
  conv.group_items.exists(fn(item) { item >= count }) ||
  conv.binds.exists(fn(bind) { bind.converter_id >= count })
}

///|
/// Mirror `resolveConverterDataBinds` and give every converter what a bind
/// only needs to ask its own converter for. The graph is walked once per file:
///
/// - a bind whose converter leads back to the converter it is written on is
///   left without one, since each bind clones the converter it uses;
/// - `needs_scope` marks the chains that reach a string template, a formula,
///   a group or a converter with binds. Each of them can call another
///   converter, so a chain of groups fans out by its depth alone. Only those
///   chains pay for evaluation state;
/// - `chain_unsupported` marks the chains that reach a missing or unsupported
///   converter, so a group cannot hide one;
/// - `reaches_ease` marks the chains that reach an interpolator, so only they
///   keep easing state, and `ease_unsupported` those that reach one whose
///   interpolator slot only a script can ease with.
fn resolve_converter_binds(
  converters : Array[VmConverterDef],
  interpolators : Array[@rive.Interpolator?],
) -> Unit {
  let count = converters.length()
  // Edges run from a converter to its group items and to the converters its
  // binds use; `predecessors` holds them backwards.
  let predecessors : Array[Array[Int32]] = Array::makei(count, fn(_) { [] })
  let scoped : Array[Int32] = []
  let eases : Array[Int32] = []
  let scripted : Array[Int32] = []
  let mut has_unsupported = false
  for i, conv in converters {
    for item in conv.group_items {
      link_predecessors(predecessors, item, i)
    }
    for bind in conv.binds {
      link_predecessors(predecessors, bind.converter_id, i)
    }
    if conv.kind == 177 ||
      conv.kind == 499 ||
      conv.kind == 536 ||
      !conv.binds.is_empty() {
      scoped.push(i)
    }
    if conv.kind == 534 {
      eases.push(i)
      if conv.ease_interpolator >= 0 &&
        interpolators.get(conv.ease_interpolator) is Some(None) {
        conv.ease_unsupported = true
        scripted.push(i)
      }
    }
    if conv.is_unsupported() || references_missing_converter(conv, count) {
      has_unsupported = true
    }
  }
  if scoped.is_empty() && eases.is_empty() && !has_unsupported {
    return
  }
  let reaches : Array[Bool] = Array::makei(count, fn(_) { false })
  for id in scoped {
    sweep_predecessors(predecessors, id, reaches)
  }
  let broken : Array[Bool] = Array::makei(count, fn(_) { false })
  for i, conv in converters {
    if conv.is_unsupported() || references_missing_converter(conv, count) {
      sweep_predecessors(predecessors, i, broken)
    }
  }
  let eased : Array[Bool] = Array::makei(count, fn(_) { false })
  for id in eases {
    sweep_predecessors(predecessors, id, eased)
  }
  let unsound : Array[Bool] = Array::makei(count, fn(_) { false })
  for id in scripted {
    sweep_predecessors(predecessors, id, unsound)
  }
  // Only a converter with binds can lead back to one.
  let mut work = MAX_CONVERTER_GRAPH_WORK
  for i, conv in converters {
    let uses_bound_converter = conv.binds.exists(fn(bind) {
      bind.converter_id >= 0 &&
      bind.converter_id < count &&
      reaches[bind.converter_id]
    })
    if !uses_bound_converter {
      continue
    }
    // Every converter from which this one can be reached.
    let leads_back : Set[Int32] = Set([])
    let queue : Array[Int32] = [i]
    leads_back.insert(i)
    let mut exhausted = false
    while queue.length() > 0 {
      if work <= 0 {
        exhausted = true
        break
      }
      work -= 1
      guard queue.pop() is Some(id) else { break }
      for before in predecessors[id] {
        if !leads_back.contains(before) {
          leads_back.insert(before)
          queue.push(before)
        }
      }
    }
    if exhausted {
      break
    }
    for bind in conv.binds {
      if bind.converter_id >= 0 && leads_back.contains(bind.converter_id) {
        bind.converter_id = -1
      }
    }
  }
  for i, conv in converters {
    conv.needs_scope = reaches[i]
    conv.chain_unsupported = broken[i]
    conv.reaches_ease = eased[i]
    conv.ease_unsupported = conv.ease_unsupported || unsound[i]
  }
}

///|
fn extract_vm_catalog(objects : Array[@rive.RivObject]) -> VmCatalog {
  let enums : Array[VmEnumDef] = []
  let converters : Array[VmConverterDef] = []
  let interpolators : Array[@rive.Interpolator?] = []
  let models : Array[VmModelDef] = []
  let mut cur_enum : VmEnumDef? = None
  let mut cur_group : VmConverterDef? = None
  // The converter read last, and what was read last on it. A bind record
  // belongs to the argument or value token written before it, or to the
  // converter itself.
  let mut cur_conv : VmConverterDef? = None
  let mut cur_conv_target : Int32 = -1
  let mut cur_tokens : Array[FormulaToken] = []
  let mut cur_value_count : Int32 = 0
  let mut cur_model : VmModelDef? = None
  let mut cur_inst : VmInstanceTemplate? = None
  let mut cur_list_val : VmTemplateVal? = None
  let mut in_artboard = false
  let mut seen_artboard = false

  for obj in objects {
    let kind = obj.kind
    // Tokens, arguments and binds are written after their converter. Any
    // other record ends it, after which a formula is compiled.
    let on_converter = if in_artboard {
      false
    } else if cur_conv is Some(conv) {
      (conv.kind == 536 && is_formula_token_kind(kind)) ||
      (conv.template is Some(_) && (kind == 176 || kind == 157)) ||
      kind == 446 ||
      kind == 447
    } else {
      false
    }
    if !on_converter {
      if cur_conv is Some(conv) && conv.kind == 536 {
        conv.formula = Some(compile_formula(cur_tokens))
      }
      cur_conv = None
    }
    if kind == 1 {
      in_artboard = true
      seen_artboard = true
      cur_enum = None
      cur_group = None
      cur_model = None
      cur_inst = None
      cur_list_val = None
      continue
    }
    if !seen_artboard {
      if kind == 28 || kind == 138 || kind == 174 {
        interpolators.push(@rive.parse_interpolator(obj))
        continue
      }
      if kind == 972 {
        // ScriptedInterpolator still claims a file-level slot in BackboardImporter.
        interpolators.push(None)
        continue
      }
    }
    if is_data_converter_kind(kind) {
      let conv = parse_converter(obj)
      converters.push(conv)
      cur_group = if kind == 499 { Some(conv) } else { None }
      cur_conv = Some(conv)
      cur_conv_target = -1
      cur_tokens = []
      cur_value_count = 0
      // Why: converters belong to the file, as in `load`. Without this an
      // artboard read earlier kept the flag set, and the tokens, arguments and
      // binds written after the converter were taken for the artboard's and
      // skipped.
      in_artboard = false
      continue
    }
    if kind == 498 {
      if cur_group is Some(g) {
        g.group_items.push(int_field(obj, 679, -1))
      }
      continue
    }
    if cur_conv is Some(conv) {
      if conv.kind == 536 && is_formula_token_kind(kind) {
        cur_tokens.push(formula_token(obj))
        if kind == 543 {
          cur_conv_target = cur_value_count
          cur_value_count += 1
        } else {
          cur_conv_target = -1
        }
        continue
      }
      if kind == 176 || kind == 157 {
        if conv.template is Some(tpl) {
          tpl.args.push({
            kind,
            name: text(obj, 481),
            number_val: number(obj.props.get(483), 0.0),
            text_val: text(obj, 482),
          })
          cur_conv_target = tpl.args.length() - 1
        }
        continue
      }
      // A bind right after the converter, or after anything but a value
      // token, can only write a property of the converter itself.
      let flags = int_field(obj, 587, 0)
      conv.binds.push({
        target: cur_conv_target,
        property: int_field(obj, 586, -1),
        flags,
        converter_id: int_field(obj, 660, -1),
        source_path: data_bind_source_path(obj, flags),
      })
      continue
    }
    if kind == 438 {
      in_artboard = false
      let def : VmEnumDef = { values: [], }
      enums.push(def)
      cur_enum = Some(def)
      cur_group = None
      cur_model = None
      cur_inst = None
      cur_list_val = None
      continue
    }
    if kind == 445 {
      if cur_enum is Some(e) {
        let v = text(obj, 579)
        let k = text(obj, 578)
        e.values.push(if v != "" { v } else { k })
      }
      continue
    }
    if kind == 435 {
      in_artboard = false
      let def : VmModelDef = {
        name: text(obj, 557),
        properties: [],
        instances: [],
      }
      models.push(def)
      cur_model = Some(def)
      cur_group = None
      cur_inst = None
      cur_list_val = None
      cur_enum = None
      continue
    }
    if !in_artboard {
      if is_vm_property_kind(kind) {
        if cur_model is Some(m) {
          m.properties.push({
            name: text(obj, 557),
            kind,
            enum_id: int_field(obj, 574, -1),
            ref_vm: int_field(obj, 565, -1),
            symbol_type: int_field(obj, 875, 0),
            input: is_vm_input_direction(int_field(obj, 957, 0)),
          })
        }
        cur_list_val = None
        continue
      }
      if kind == 437 {
        let vm_id = int_field(obj, 566, models.length() - 1)
        let inst : VmInstanceTemplate = { name: text(obj, 4), values: [], }
        cur_list_val = None
        if models.get(vm_id) is Some(m) {
          m.instances.push(inst)
          cur_inst = Some(inst)
        } else if cur_model is Some(m) {
          m.instances.push(inst)
          cur_inst = Some(inst)
        } else {
          cur_inst = None
        }
        continue
      }
      if kind == 427 {
        if cur_list_val is Some(lv) {
          if lv.list_items.length() < MAX_VM_LIST_ITEMS {
            lv.list_items.push({
              vm_id: int_field(obj, 549, -1),
              inst_idx: int_field(obj, 550, -1),
            })
          } else {
            lv.truncated = true
          }
        }
        continue
      }
      if is_vm_instance_value_kind(kind) {
        cur_list_val = None
        if cur_inst is Some(inst) {
          let prop_id = int_field(obj, 554, -1)
          let num_v = match kind {
            442 => number(obj.props.get(575), 0.0)
            599 => int_field(obj, 846, -1).to_double()
            _ => 0.0
          }
          let str_v = match kind {
            433 => text(obj, 561)
            _ => ""
          }
          let bool_v = match kind {
            449 => number(obj.props.get(593), 0.0) != 0.0
            _ => false
          }
          let col_v : UInt32 = match kind {
            426 =>
              match obj.props.get(555) {
                Some(@rive.Color(c)) => c
                Some(@rive.Uint(c)) => c
                _ => 0xFF000000U
              }
            _ => 0xFF000000U
          }
          let u_v : UInt32 = match kind {
            432 => int_field(obj, 560, 0).reinterpret_as_uint()
            444 => int_field(obj, 577, 0).reinterpret_as_uint()
            501 => int_field(obj, 687, 0).reinterpret_as_uint()
            566 => int_field(obj, 814, 0).reinterpret_as_uint()
            587 => uint_field(obj, 824, EMPTY_ASSET_ID)
            _ => 0U
          }
          let tv : VmTemplateVal = {
            prop_id,
            kind,
            number: num_v,
            text: str_v,
            boolean: bool_v,
            color: col_v,
            uint_val: u_v,
            list_items: [],
            truncated: false,
          }
          inst.values.push(tv)
          if kind == 441 {
            cur_list_val = Some(tv)
          }
        }
        continue
      }
    }
  }
  if cur_conv is Some(conv) && conv.kind == 536 {
    conv.formula = Some(compile_formula(cur_tokens))
  }
  resolve_converter_binds(converters, interpolators)
  { enums, converters, interpolators, models, }
}

///|
fn VmCatalog::to_info(self : VmCatalog) -> Array[ViewModelInfo] {
  self.models.map(fn(m) {
    {
      name: m.name,
      properties: m.properties.map(fn(p) {
        let enum_values = if p.enum_id >= 0 && p.enum_id < self.enums.length() {
          self.enums[p.enum_id].values.copy()
        } else {
          []
        }
        {
          name: p.name,
          kind: vm_prop_kind_label(p.kind),
          enum_values,
          ref_view_model: p.ref_vm,
        }
      }),
      instances: m.instances.map(fn(inst) { inst.name }),
    }
  })
}

///|
/// Return file-level global ViewModel indices (`ViewModel::viewModelType == 2`)
/// in file definition order.
fn extract_global_vm_ids(objects : Array[@rive.RivObject]) -> Array[Int32] {
  let out : Array[Int32] = []
  let mut vm_idx = 0
  for obj in objects {
    if obj.kind == 435 {
      if int_field(obj, 981, 0) == 2 {
        out.push(vm_idx)
      }
      vm_idx += 1
    }
  }
  out
}

///|
fn VmStore::new(
  catalog : VmCatalog,
  global_vm_ids~ : Array[Int32] = [],
  manifest~ : Manifest = empty_manifest(),
  assets~ : Array[FileAsset] = [],
) -> VmStore {
  {
    catalog,
    global_vm_ids,
    manifest,
    assets,
    instances: [],
    free_slots: [],
    live_count: 0,
    seq: 0UL,
    listener_floor: 0UL,
    next_list_item_id: 1UL,
    state_reports: false,
    state_reported: [],
    report_step: 0UL,
    ease_clock: {
      step: 0UL,
      frame: 0L,
      dt: 0.0,
      settling: false,
      reading: true,
    },
  }
}

///|
fn VmStore::alloc_list_item_id(self : VmStore) -> UInt64 {
  let id = self.next_list_item_id
  self.next_list_item_id += 1UL
  id
}

///|
fn VmStore::get_inst(self : VmStore, id : Int32) -> VmInstanceRuntime? {
  match self.instances.get(id) {
    Some(inst) if inst.live => Some(inst)
    _ => None
  }
}

///|
fn VmStore::alloc_inst(
  self : VmStore,
  vm_id : Int32,
  cells : Array[VmCell],
) -> Int32 {
  if self.live_count >= MAX_VM_INSTANCES {
    return -1
  }
  let inst : VmInstanceRuntime = {
    vm_id,
    cells,
    live: true,
    vertex_symbols: None,
  }
  self.live_count += 1
  match self.free_slots.pop() {
    Some(slot) => {
      self.instances[slot] = inst
      slot
    }
    None => {
      let slot = self.instances.length()
      self.instances.push(inst)
      slot
    }
  }
}

///|
/// A cell took a new value. It takes the store's next sequence number, which
/// conditions and relays read at once. Its notification joins the cell's
/// history, where the changes of one cell written in a row are each kept.
fn VmStore::cell_changed(self : VmStore, cell : VmCell) -> Unit {
  let previous = cell.changed_seq
  // Why: a write a state or a transition makes in a new frame is a report to
  // the listeners of the next frame, as upstream applies a machine's events
  // before it advances the machine. The number stays for conditions; the
  // listeners read the one `release_state_reports` gives the report instead.
  let reported = self.state_reports
  let was_reported = cell.state_seq == previous
  self.seq += 1UL
  cell.changed_seq = self.seq
  cell.state_seq = if reported { self.seq } else { 0UL }
  if reported {
    if self.state_reported.length() >= MAX_EVENT_QUEUE {
      ignore(self.state_reported.remove(0))
    }
    self.state_reported.push(cell)
    self.report_step = self.ease_clock.step
  }
  match cell.earlier_changes {
    Some(changes) if changes.get(0) is Some(first) &&
      first <= self.listener_floor =>
      changes.retain(n => n > self.listener_floor)
    _ => ()
  }
  // Why: a change any pass may have read was delivered as it stood, so a
  // later change of the same cell starts another. The number of a reported
  // change notifies no one by itself.
  if previous <= self.listener_floor || was_reported {
    return
  }
  // Why: a busy property cannot displace notifications on another one.
  // Keep only sequence numbers, in the same order as the host event queue.
  let changes = cell.earlier_changes.unwrap_or([])
  if changes.length() < MAX_EVENT_QUEUE {
    changes.push(previous)
  }
  cell.earlier_changes = Some(changes)
}

///|
/// Lets listener passes read the writes states and transitions reported in an
/// earlier frame. Each takes a new number, past every cursor that read the
/// changes written after it, so every listener still hears it.
///
/// A listener pass of a new frame calls this without `cell`, once the frame
/// that reported is over. With `cell` it releases that cell's reports at
/// once, for a machine that is about to be discarded and gets no new frame.
fn VmStore::release_state_reports(self : VmStore, cell? : VmCell) -> Unit {
  if self.state_reported.is_empty() {
    return
  }
  if cell is None {
    if !self.ease_clock.live() || self.report_step == self.ease_clock.step {
      return
    }
    for reported in self.state_reported {
      self.release_report(reported)
    }
    self.state_reported.clear()
    return
  }
  let mut kept = 0
  for reported in self.state_reported {
    if physical_equal(reported, cell.unwrap()) {
      self.release_report(reported)
    } else {
      self.state_reported[kept] = reported
      kept += 1
    }
  }
  self.state_reported.truncate(kept)
}

///|
/// Gives one report its number as a notification, which orders it after the
/// changes written since. The cell's own number stays what conditions read.
fn VmStore::release_report(self : VmStore, cell : VmCell) -> Unit {
  self.seq += 1UL
  let changes = cell.earlier_changes.unwrap_or([])
  if changes.length() < MAX_EVENT_QUEUE {
    changes.push(self.seq)
  }
  cell.earlier_changes = Some(changes)
}

///|
fn VmStore::enum_value_name(
  self : VmStore,
  enum_id : Int32,
  index : Int32,
) -> String {
  if self.catalog.enums.get(enum_id) is Some(e) {
    match e.values.get(index) {
      Some(s) => s
      None => ""
    }
  } else {
    ""
  }
}

///|
fn VmStore::cell_to_value(self : VmStore, cell : VmCell) -> VmValue {
  {
    kind: cell.kind,
    number: if cell.kind == "symbol" {
      cell.symbol_index.to_double()
    } else {
      cell.number
    },
    text: cell.text,
    boolean: cell.boolean,
    color: cell.color,
    enum_index: cell.enum_index,
    enum_value: if cell.kind == "enum" {
      self.enum_value_name(cell.enum_id, cell.enum_index)
    } else {
      ""
    },
    trigger_count: cell.trigger_count,
    image: cell.image,
  }
}

///|
fn VmStore::make_blank_cells(
  model : VmModelDef,
  present~ : Bool = true,
) -> Array[VmCell] {
  model.properties.map(fn(p) {
    {
      name: p.name,
      kind: vm_prop_kind_label(p.kind),
      prop_kind: p.kind,
      enum_id: p.enum_id,
      ref_vm: p.ref_vm,
      symbol_type: p.symbol_type,
      present,
      number: if p.kind == 598 {
        -1.0
      } else {
        0.0
      },
      text: "",
      boolean: false,
      color: 0xFF000000U,
      enum_index: 0,
      trigger_count: 0U,
      symbol_index: 0U,
      image: None,
      ref_inst: -1,
      list_items: [],
      changed_seq: 0UL,
      earlier_changes: None,
      state_seq: 0UL,
    }
  })
}

///|
fn VmStore::instantiate_blank_inner(
  self : VmStore,
  vm_id : Int32,
  depth : Int32,
  creating : Array[Int32],
  heights : Map[Int32, Int32],
  limits : InstLimits,
) -> Int32 {
  if depth > MAX_VM_DEPTH {
    if limits.strict && limits.error == "" {
      limits.error = "view model nesting depth exceeded"
    }
    return -1
  }
  if self.live_count >= MAX_VM_INSTANCES {
    if limits.strict && limits.error == "" {
      limits.error = "view model instance limit exceeded"
    }
    return -1
  }
  guard self.catalog.models.get(vm_id) is Some(model) else { return -1 }
  let cells = VmStore::make_blank_cells(model)
  let inst_id = self.alloc_inst(vm_id, cells)
  if inst_id < 0 {
    if limits.strict && limits.error == "" {
      limits.error = "view model instance limit exceeded"
    }
    return -1
  }
  creating.push(vm_id)
  let mut max_child_h = -1
  for cell in cells {
    if cell.kind == "viewModel" && cell.ref_vm >= 0 {
      if creating.contains(cell.ref_vm) {
        continue
      }
      cell.ref_inst = self.instantiate_blank_inner(
        cell.ref_vm,
        depth + 1,
        creating,
        heights,
        limits,
      )
      if limits.strict && limits.error != "" {
        ignore(creating.pop())
        return -1
      }
      if cell.ref_inst >= 0 {
        let ch = match heights.get(cell.ref_inst) {
          Some(h) => h
          None => 0
        }
        if ch > max_child_h {
          max_child_h = ch
        }
      }
    }
  }
  ignore(creating.pop())
  heights[inst_id] = max_child_h + 1
  inst_id
}

///|
fn VmStore::instantiate_template_inner(
  self : VmStore,
  vm_id : Int32,
  inst_idx : Int32,
  depth : Int32,
  memo : Map[(Int32, Int32), Int32],
  heights : Map[Int32, Int32],
  limits : InstLimits,
) -> Int32 {
  if depth > MAX_VM_DEPTH {
    if limits.strict && limits.error == "" {
      limits.error = "view model nesting depth exceeded"
    }
    return -1
  }
  guard self.catalog.models.get(vm_id) is Some(model) else { return -1 }
  let key = (vm_id, inst_idx)
  // Why: check memo before live_count so reusing a completed shared/diamond
  // instance succeeds even when the store is already at MAX_VM_INSTANCES.
  // Memoized DAG heights keep depth verification O(1) on shared subgraphs.
  if memo.get(key) is Some(existing) {
    if existing >= 0 && limits.strict {
      let h = match heights.get(existing) {
        Some(v) => v
        None => 0
      }
      if depth + h > MAX_VM_DEPTH {
        if limits.error == "" {
          limits.error = "view model nesting depth exceeded"
        }
        return -1
      }
    }
    return existing
  }
  if self.live_count >= MAX_VM_INSTANCES {
    if limits.strict && limits.error == "" {
      limits.error = "view model instance limit exceeded"
    }
    return -1
  }
  let cells = VmStore::make_blank_cells(model)
  let runtime_id = self.alloc_inst(vm_id, cells)
  if runtime_id < 0 {
    if limits.strict && limits.error == "" {
      limits.error = "view model instance limit exceeded"
    }
    return -1
  }
  // Why: reserve the key with -1 while completing children so a cyclic back-edge
  // drops instead of wiring a self-cycle, while completed diamonds still share.
  memo[key] = -1
  let explicit_vm_props : Set[Int32] = Set([])
  let mut max_child_h = -1
  if model.instances.get(inst_idx) is Some(tmpl) {
    for tv in tmpl.values {
      guard cells.get(tv.prop_id) is Some(cell) else { continue }
      match tv.kind {
        442 | 599 => cell.number = tv.number
        433 => cell.text = tv.text
        449 => cell.boolean = tv.boolean
        426 => cell.color = tv.color
        432 => cell.enum_index = tv.uint_val.reinterpret_as_int()
        501 => cell.trigger_count = tv.uint_val
        566 => cell.symbol_index = tv.uint_val
        587 => self.assign_image(cell, self.image_slot(tv.uint_val), Initialize)
        444 =>
          if cell.ref_vm >= 0 {
            explicit_vm_props.insert(tv.prop_id)
            let ref_idx = tv.uint_val.reinterpret_as_int()
            cell.ref_inst = self.instantiate_template_inner(
              cell.ref_vm,
              ref_idx,
              depth + 1,
              memo,
              heights,
              limits,
            )
            if limits.strict && limits.error != "" {
              memo.remove(key)
              return -1
            }
            if cell.ref_inst >= 0 {
              let ch = match heights.get(cell.ref_inst) {
                Some(h) => h
                None => 0
              }
              if ch > max_child_h {
                max_child_h = ch
              }
            }
          }
        441 =>
          if cell.kind == "list" {
            if tv.truncated && limits.strict {
              if limits.error == "" {
                limits.error = "view model list item limit exceeded"
              }
              memo.remove(key)
              return -1
            }
            for item_spec in tv.list_items {
              if cell.list_items.length() >= MAX_VM_LIST_ITEMS {
                if limits.strict {
                  if limits.error == "" {
                    limits.error = "view model list item limit exceeded"
                  }
                  memo.remove(key)
                  return -1
                }
                break
              }
              let item_inst = if item_spec.vm_id >= 0 &&
                item_spec.inst_idx >= 0 &&
                self.catalog.models.get(item_spec.vm_id) is Some(item_model) &&
                item_spec.inst_idx < item_model.instances.length() {
                let id = self.instantiate_template_inner(
                  item_spec.vm_id,
                  item_spec.inst_idx,
                  depth + 1,
                  memo,
                  heights,
                  limits,
                )
                if limits.strict && limits.error != "" {
                  memo.remove(key)
                  return -1
                }
                id
              } else {
                -1
              }
              if item_inst >= 0 {
                let ch = match heights.get(item_inst) {
                  Some(h) => h
                  None => 0
                }
                if ch > max_child_h {
                  max_child_h = ch
                }
              }
              cell.list_items.push({
                item_id: self.alloc_list_item_id(),
                inst_id: item_inst,
              })
            }
            self.sync_list_indices(runtime_id, tv.prop_id, 0, false)
          }
        _ => ()
      }
    }
  }
  // Any unset nested ViewModel property falls back to its default instance if present.
  for prop_idx, cell in cells {
    if cell.kind == "viewModel" &&
      cell.ref_inst < 0 &&
      cell.ref_vm >= 0 &&
      !explicit_vm_props.contains(prop_idx) {
      if self.catalog.models.get(cell.ref_vm) is Some(ref_model) &&
        !ref_model.instances.is_empty() {
        cell.ref_inst = self.instantiate_template_inner(
          cell.ref_vm,
          0,
          depth + 1,
          memo,
          heights,
          limits,
        )
      } else {
        cell.ref_inst = self.instantiate_blank_inner(
          cell.ref_vm,
          depth + 1,
          [vm_id],
          heights,
          limits,
        )
      }
      if limits.strict && limits.error != "" {
        memo.remove(key)
        return -1
      }
      if cell.ref_inst >= 0 {
        let ch = match heights.get(cell.ref_inst) {
          Some(h) => h
          None => 0
        }
        if ch > max_child_h {
          max_child_h = ch
        }
      }
    }
  }
  heights[runtime_id] = max_child_h + 1
  memo[key] = runtime_id
  runtime_id
}

///|
fn VmStore::instantiate_default(self : VmStore, vm_id : Int32) -> Int32 {
  guard self.catalog.models.get(vm_id) is Some(model) else { return -1 }
  let limits : InstLimits = { strict: false, error: "", }
  let heights : Map[Int32, Int32] = Map([])
  if model.instances.is_empty() {
    self.instantiate_blank_inner(vm_id, 0, [], heights, limits)
  } else {
    let memo : Map[(Int32, Int32), Int32] = Map([])
    self.instantiate_template_inner(vm_id, 0, 0, memo, heights, limits)
  }
}

///|
fn VmStore::instantiate_named(
  self : VmStore,
  vm_id : Int32,
  name : String,
) -> Int32 {
  guard self.catalog.models.get(vm_id) is Some(model) else { return -1 }
  let limits : InstLimits = { strict: false, error: "", }
  let heights : Map[Int32, Int32] = Map([])
  for i, inst in model.instances {
    if inst.name == name {
      let memo : Map[(Int32, Int32), Int32] = Map([])
      return self.instantiate_template_inner(vm_id, i, 0, memo, heights, limits)
    }
  }
  -1
}

///|
fn VmStore::instantiate_blank(self : VmStore, vm_id : Int32) -> Int32 {
  let limits : InstLimits = { strict: false, error: "", }
  let heights : Map[Int32, Int32] = Map([])
  self.instantiate_blank_inner(vm_id, 0, [], heights, limits)
}

///|
/// Instantiate one default instance per global ViewModel (`viewModelType == 2`)
/// in file definition order for this player's store, bounded by the store's
/// instance and depth caps.
fn VmStore::instantiate_globals(
  self : VmStore,
  skip_vm_id~ : Int32 = -1,
) -> Array[Int32] {
  let globals : Array[Int32] = []
  for vm_id in self.global_vm_ids {
    if vm_id != skip_vm_id {
      let id = self.instantiate_default(vm_id)
      if id >= 0 {
        globals.push(id)
      }
    }
  }
  globals
}

///|
/// Allocate a sparse artboard-local `437` ViewModelInstance whose cells are only
/// marked `present` for explicitly overridden property indices, allowing omitted
/// sibling properties to fall through to ancestor or global instances.
fn VmStore::instantiate_sparse_override(
  self : VmStore,
  vm_id : Int32,
  present_props : Array[Int32],
) -> Int32 {
  guard self.catalog.models.get(vm_id) is Some(model) else { return -1 }
  if self.live_count >= MAX_VM_INSTANCES {
    return -1
  }
  let cells = VmStore::make_blank_cells(model, present=false)
  for pid in present_props {
    if cells.get(pid) is Some(cell) {
      cell.present = true
    }
  }
  self.alloc_inst(vm_id, cells)
}

///|
/// Resolve a binary ViewModel path `[vmId, prop0, ..., propN]` against a
/// context stack of runtime instances (closest first, matching `DataContext`).
fn VmStore::resolve_id_path(
  self : VmStore,
  context : Array[Int32],
  path : Array[Int32],
) -> (Int32, Int32)? {
  if path.length() < 2 {
    return None
  }
  let target_vm_id = path[0]
  for root_id in context {
    guard self.get_inst(root_id) is Some(root_inst) else { continue }
    if root_inst.vm_id != target_vm_id {
      continue
    }
    let mut cur_id = root_id
    let mut ok = true
    let last_idx = path.length() - 1
    for i in 1..<last_idx {
      if i > MAX_VM_DEPTH {
        ok = false
        break
      }
      guard self.get_inst(cur_id) is Some(cur) else {
        ok = false
        break
      }
      guard cur.cells.get(path[i]) is Some(cell) else {
        ok = false
        break
      }
      if !cell.present || cell.kind != "viewModel" || cell.ref_inst < 0 {
        ok = false
        break
      }
      cur_id = cell.ref_inst
    }
    if ok {
      let prop_idx = path[last_idx]
      if self.get_inst(cur_id) is Some(final_inst) &&
        final_inst.cells.get(prop_idx) is Some(leaf_cell) &&
        leaf_cell.present {
        return Some((cur_id, prop_idx))
      }
    }
  }
  None
}

///|
/// Resolve a manifest name path `[seg0, ..., leaf]` against a context stack of
/// runtime instances (closest local scope, ancestors, then root and globals).
fn VmStore::resolve_relative_name_path(
  self : VmStore,
  context : Array[Int32],
  names : Array[String],
) -> (Int32, Int32)? {
  if names.is_empty() || names.length() > MAX_VM_DEPTH + 1 {
    return None
  }
  let last_idx = names.length() - 1
  for root_id in context {
    let mut cur_id = root_id
    let mut ok = true
    for i in 0..<last_idx {
      guard self.get_inst(cur_id) is Some(cur) else {
        ok = false
        break
      }
      let seg = names[i]
      let mut next_id = -1
      for cell in cur.cells {
        if cell.present &&
          cell.name == seg &&
          cell.kind == "viewModel" &&
          cell.ref_inst >= 0 {
          next_id = cell.ref_inst
          break
        }
      }
      if next_id < 0 {
        ok = false
        break
      }
      cur_id = next_id
    }
    if ok {
      guard self.get_inst(cur_id) is Some(final_inst) else { continue }
      let leaf = names[last_idx]
      for idx, cell in final_inst.cells {
        if cell.present && cell.name == leaf {
          return Some((cur_id, idx))
        }
      }
    }
  }
  None
}

///|
/// Resolve either a name-based (`flags & 16 != 0`, via Manifest path ID) or
/// numeric (`flags & 16 == 0`) DataBind path. Invalid name-based paths return
/// `None` and never fall back to numeric `[vm_id, prop_idx]` lookup.
fn VmStore::resolve_bind_path(
  self : VmStore,
  context : Array[Int32],
  path : Array[Int32],
  flags : Int32,
) -> (Int32, Int32)? {
  if (flags & 16) != 0 {
    guard path.length() == 1 else { return None }
    guard self.manifest.resolve_path(path[0]) is Some(names) else {
      return None
    }
    return self.resolve_relative_name_path(context, names)
  }
  self.resolve_id_path(context, path)
}

///|
/// Resolve a `NestedArtboard` data-bind path to a target ViewModel instance ID,
/// supporting both numeric (`[vm_id, prop0, ...]`) and relative Manifest name
/// paths (`DataBindPath::isRelative == true`).
fn VmStore::resolve_bind_instance_path(
  self : VmStore,
  context : Array[Int32],
  path : Array[Int32],
  is_relative : Bool,
) -> Int32 {
  if is_relative {
    guard path.length() == 1 else { return -1 }
    guard self.manifest.resolve_path(path[0]) is Some(names) else { return -1 }
    if names.is_empty() || names.length() > MAX_VM_DEPTH {
      return -1
    }
    for root_id in context {
      let mut cur_id = root_id
      let mut ok = true
      for seg in names {
        guard self.get_inst(cur_id) is Some(cur) else {
          ok = false
          break
        }
        let mut next_id = -1
        for cell in cur.cells {
          if cell.present &&
            cell.name == seg &&
            cell.kind == "viewModel" &&
            cell.ref_inst >= 0 {
            next_id = cell.ref_inst
            break
          }
        }
        if next_id < 0 {
          ok = false
          break
        }
        cur_id = next_id
      }
      if ok && self.get_inst(cur_id) is Some(_) {
        return cur_id
      }
    }
    return -1
  }
  if path.is_empty() {
    return -1
  }
  if path.length() == 1 {
    let target_vm_id = path[0]
    for root_id in context {
      if self.get_inst(root_id) is Some(root_inst) &&
        root_inst.vm_id == target_vm_id {
        return root_id
      }
    }
    return -1
  }
  match self.resolve_id_path(context, path) {
    Some((iid, pid)) =>
      if self.get_inst(iid) is Some(inst) &&
        inst.cells.get(pid) is Some(cell) &&
        cell.present &&
        cell.kind == "viewModel" &&
        cell.ref_inst >= 0 {
        cell.ref_inst
      } else {
        -1
      }
    None => -1
  }
}

///|
/// Resolve a slash-separated property name path (e.g. `"width"`, `"child1/label"`,
/// or `"menu/0/label"`), returning `(inst_id, prop_idx, hop_depth)`.
fn VmStore::resolve_name_path_with_depth(
  self : VmStore,
  root_inst_id : Int32,
  path : String,
) -> (Int32, Int32, Int32)? {
  if root_inst_id < 0 || path == "" {
    return None
  }
  let parts : Array[String] = []
  for seg in path.split("/") {
    parts.push(seg.to_owned())
  }
  if parts.is_empty() || parts.length() > MAX_VM_DEPTH * 2 + 2 {
    return None
  }
  let mut cur_id = root_inst_id
  let mut i = 0
  let mut depth = 0
  while i < parts.length() - 1 {
    if depth >= MAX_VM_DEPTH {
      return None
    }
    guard self.get_inst(cur_id) is Some(cur) else { return None }
    let seg = parts[i]
    let mut found : VmCell? = None
    for cell in cur.cells {
      if cell.name == seg {
        found = Some(cell)
        break
      }
    }
    guard found is Some(cell) else { return None }
    if cell.kind == "viewModel" {
      if cell.ref_inst < 0 {
        return None
      }
      cur_id = cell.ref_inst
      i += 1
      depth += 1
    } else if cell.kind == "list" {
      // A list element itself is an instance, so another segment must name its property.
      if i + 2 >= parts.length() {
        return None
      }
      guard parse_list_index_segment(parts[i + 1]) is Some(item_idx) else {
        return None
      }
      guard cell.list_items.get(item_idx) is Some(item) && item.inst_id >= 0 else {
        return None
      }
      cur_id = item.inst_id
      i += 2
      depth += 1
    } else {
      return None
    }
  }
  guard self.get_inst(cur_id) is Some(final_inst) else { return None }
  let leaf = parts[parts.length() - 1]
  for idx, cell in final_inst.cells {
    if cell.name == leaf {
      return Some((cur_id, idx, depth))
    }
  }
  None
}

///|
/// Resolve a slash-separated property name path (e.g. `"width"`, `"child1/label"`,
/// or `"menu/0/label"`).
fn VmStore::resolve_name_path(
  self : VmStore,
  root_inst_id : Int32,
  path : String,
) -> (Int32, Int32)? {
  match self.resolve_name_path_with_depth(root_inst_id, path) {
    Some((inst_id, prop_idx, _)) => Some((inst_id, prop_idx))
    None => None
  }
}

///|
fn VmStore::resolve_instance_path(
  self : VmStore,
  root_inst_id : Int32,
  path : String,
) -> Int32 {
  if root_inst_id < 0 {
    return -1
  }
  if path == "" {
    return if self.get_inst(root_inst_id) is Some(_) {
      root_inst_id
    } else {
      -1
    }
  }
  let parts : Array[String] = []
  for seg in path.split("/") {
    parts.push(seg.to_owned())
  }
  if parts.is_empty() || parts.length() > MAX_VM_DEPTH * 2 + 2 {
    return -1
  }
  let mut cur_id = root_inst_id
  let mut i = 0
  let mut depth = 0
  while i < parts.length() {
    if depth >= MAX_VM_DEPTH {
      return -1
    }
    guard self.get_inst(cur_id) is Some(cur) else { return -1 }
    let seg = parts[i]
    let mut found : VmCell? = None
    for cell in cur.cells {
      if cell.name == seg {
        found = Some(cell)
        break
      }
    }
    guard found is Some(cell) else { return -1 }
    if cell.kind == "viewModel" {
      if cell.ref_inst < 0 {
        return -1
      }
      cur_id = cell.ref_inst
      i += 1
      depth += 1
    } else if cell.kind == "list" {
      if i + 1 >= parts.length() {
        return -1
      }
      guard parse_list_index_segment(parts[i + 1]) is Some(item_idx) else {
        return -1
      }
      guard cell.list_items.get(item_idx) is Some(item) && item.inst_id >= 0 else {
        return -1
      }
      cur_id = item.inst_id
      i += 2
      depth += 1
    } else {
      return -1
    }
  }
  if self.get_inst(cur_id) is Some(_) {
    cur_id
  } else {
    -1
  }
}

///|
fn VmStore::list_properties(
  self : VmStore,
  root_inst_id : Int32,
  path : String,
) -> Array[VmPropertyEntry] {
  let target_id = self.resolve_instance_path(root_inst_id, path)
  guard self.get_inst(target_id) is Some(inst) else { return [] }
  inst.cells.map(fn(cell) {
    { name: cell.name, kind: cell.kind, value: self.cell_to_value(cell), }
  })
}

///|
fn VmStore::get_value(
  self : VmStore,
  root_inst_id : Int32,
  path : String,
) -> VmValue? {
  guard self.resolve_name_path(root_inst_id, path) is Some((inst_id, prop_idx)) else {
    return None
  }
  Some(self.cell_to_value(self.instances[inst_id].cells[prop_idx]))
}

///|
fn VmStore::set_number(
  self : VmStore,
  root_inst_id : Int32,
  path : String,
  value : Double,
) -> Unit raise {
  guard value.is_finite() else { fail("invalid view model number") }
  guard self.resolve_name_path(root_inst_id, path) is Some((inst_id, prop_idx)) else {
    fail("unknown view model property: " + path)
  }
  let cell = self.instances[inst_id].cells[prop_idx]
  guard cell.kind == "number" else {
    fail("view model property is not a number: " + path)
  }
  if cell.number != value {
    cell.number = value
    self.cell_changed(cell)
  }
}

///|
fn VmStore::set_string(
  self : VmStore,
  root_inst_id : Int32,
  path : String,
  value : String,
) -> Unit raise {
  guard self.resolve_name_path(root_inst_id, path) is Some((inst_id, prop_idx)) else {
    fail("unknown view model property: " + path)
  }
  let cell = self.instances[inst_id].cells[prop_idx]
  guard cell.kind == "string" else {
    fail("view model property is not a string: " + path)
  }
  if cell.text != value {
    cell.text = value
    self.cell_changed(cell)
  }
}

///|
fn VmStore::set_boolean(
  self : VmStore,
  root_inst_id : Int32,
  path : String,
  value : Bool,
) -> Unit raise {
  guard self.resolve_name_path(root_inst_id, path) is Some((inst_id, prop_idx)) else {
    fail("unknown view model property: " + path)
  }
  let cell = self.instances[inst_id].cells[prop_idx]
  guard cell.kind == "boolean" else {
    fail("view model property is not a boolean: " + path)
  }
  if cell.boolean != value {
    cell.boolean = value
    self.cell_changed(cell)
  }
}

///|
fn VmStore::set_color(
  self : VmStore,
  root_inst_id : Int32,
  path : String,
  argb : UInt32,
) -> Unit raise {
  guard self.resolve_name_path(root_inst_id, path) is Some((inst_id, prop_idx)) else {
    fail("unknown view model property: " + path)
  }
  let cell = self.instances[inst_id].cells[prop_idx]
  guard cell.kind == "color" else {
    fail("view model property is not a color: " + path)
  }
  if cell.color != argb {
    cell.color = argb
    self.cell_changed(cell)
  }
}

///|
fn VmStore::set_enum_index(
  self : VmStore,
  root_inst_id : Int32,
  path : String,
  index : Int32,
) -> Unit raise {
  guard self.resolve_name_path(root_inst_id, path) is Some((inst_id, prop_idx)) else {
    fail("unknown view model property: " + path)
  }
  let cell = self.instances[inst_id].cells[prop_idx]
  guard cell.kind == "enum" else {
    fail("view model property is not an enum: " + path)
  }
  if self.catalog.enums.get(cell.enum_id) is Some(e) {
    guard index >= 0 && index < e.values.length() else {
      fail("enum index out of range")
    }
  } else {
    guard index >= 0 else { fail("enum index out of range") }
  }
  if cell.enum_index != index {
    cell.enum_index = index
    self.cell_changed(cell)
  }
}

///|
fn VmStore::set_artboard(
  self : VmStore,
  root_inst_id : Int32,
  path : String,
  index : Int32,
  board_count : Int32,
) -> Unit raise {
  guard self.resolve_name_path(root_inst_id, path) is Some((inst_id, prop_idx)) else {
    fail("unknown view model property: " + path)
  }
  let cell = self.instances[inst_id].cells[prop_idx]
  guard cell.kind == "artboard" else {
    fail("view model property is not an artboard: " + path)
  }
  guard index == -1 || (index >= 0 && index < board_count) else {
    fail("artboard index out of range")
  }
  let next = index.to_double()
  if cell.number != next {
    cell.number = next
    self.cell_changed(cell)
  }
}

///|
fn VmStore::image_slot(self : VmStore, id : UInt32) -> Int32? {
  let slot = id.reinterpret_as_int()
  if is_image_asset(self.assets, slot) {
    Some(slot)
  } else {
    None
  }
}

///|
/// Why: applying a nonempty asset through a listener or a reverse bind
/// first releases the current image. Even the same ID notifies the model.
/// A direct file-slot edit and passive synchronization only notify on change.
priv enum ImageWrite {
  Initialize
  SetSlot
  ApplyAsset
}

///|
fn VmStore::assign_image(
  self : VmStore,
  cell : VmCell,
  slot : Int32?,
  write : ImageWrite,
) -> Unit {
  guard cell.kind == "image" else { return }
  match write {
    Initialize => cell.image = slot
    SetSlot if cell.image == slot => ()
    ApplyAsset if cell.image is None && slot is None => ()
    SetSlot | ApplyAsset => {
      cell.image = slot
      self.cell_changed(cell)
    }
  }
}

///|
fn VmStore::set_image(
  self : VmStore,
  root_inst_id : Int32,
  path : String,
  index : Int32?,
) -> Unit raise {
  guard self.resolve_name_path(root_inst_id, path) is Some((inst_id, prop_idx)) else {
    fail("unknown view model property: " + path)
  }
  let cell = self.instances[inst_id].cells[prop_idx]
  guard cell.kind == "image" else {
    fail("view model property is not an image: " + path)
  }
  if index is Some(slot) && !is_image_asset(self.assets, slot) {
    fail("image asset index out of range: " + slot.to_string())
  }
  self.assign_image(cell, index, SetSlot)
}

///|
fn VmStore::set_enum_name(
  self : VmStore,
  root_inst_id : Int32,
  path : String,
  name : String,
) -> Unit raise {
  guard self.resolve_name_path(root_inst_id, path) is Some((inst_id, prop_idx)) else {
    fail("unknown view model property: " + path)
  }
  let cell = self.instances[inst_id].cells[prop_idx]
  guard cell.kind == "enum" else {
    fail("view model property is not an enum: " + path)
  }
  guard self.catalog.enums.get(cell.enum_id) is Some(e) else {
    fail("missing enum definition")
  }
  for i, v in e.values {
    if v == name {
      if cell.enum_index != i {
        cell.enum_index = i
        self.cell_changed(cell)
      }
      return
    }
  }
  fail("unknown enum value: " + name)
}

///|
fn VmStore::fire_trigger_cell(
  self : VmStore,
  inst_id : Int32,
  prop_idx : Int32,
) -> Unit {
  if self.get_inst(inst_id) is Some(inst) &&
    inst.cells.get(prop_idx) is Some(cell) &&
    cell.kind == "trigger" {
    cell.trigger_count += 1U
    self.cell_changed(cell)
  }
}

///|
fn VmStore::fire_trigger(
  self : VmStore,
  root_inst_id : Int32,
  path : String,
) -> Unit raise {
  guard self.resolve_name_path(root_inst_id, path) is Some((inst_id, prop_idx)) else {
    fail("unknown view model property: " + path)
  }
  let cell = self.instances[inst_id].cells[prop_idx]
  guard cell.kind == "trigger" else {
    fail("view model property is not a trigger: " + path)
  }
  self.fire_trigger_cell(inst_id, prop_idx)
}
