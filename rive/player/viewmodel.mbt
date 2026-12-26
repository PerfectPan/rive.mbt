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
#derive(Default)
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
#derive(Default)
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
#derive(Default)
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
#derive(Default)
priv struct InstanceBuild {
  strict : Bool
  mut error : String
  memo : Map[(Int32, Int32), Int32]
  heights : Map[Int32, Int32]
}

///|
fn InstanceBuild::reject(self : InstanceBuild, message : String) -> Int32 {
  if self.strict && self.error == "" {
    self.error = message
  }
  -1
}

///|
fn empty_vm_catalog() -> VmCatalog {
  { enums: [], converters: [], interpolators: [], models: [], }
}

///|
fn color_argb(raw : @rive.RivValue?) -> UInt32 {
  match raw {
    Some(@rive.Color(c)) => c
    Some(@rive.Uint(c)) => c
    _ => 0xFF000000U
  }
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
  match kind {
    430 | 431 | 434 | 436 | 439 | 440 | 443 | 448 | 502 => true
    509 | 511 | 563 | 564 | 584 | 585 | 598 | 1034 | 1043 => true
    _ => false
  }
}

///|
fn is_vm_instance_value_kind(kind : Int32) -> Bool {
  match kind {
    426 | 427 | 428 | 432 | 433 | 441 | 442 | 444 | 449 => true
    501 | 565 | 566 | 586 | 587 | 599 | 1035 | 1044 => true
    _ => false
  }
}

///|
fn is_data_converter_kind(kind : Int32) -> Bool {
  match kind {
    177 | 488 | 489 | 490 | 499 | 500 | 504 | 514 | 515 | 516 | 517 => true
    519 | 530 | 531 | 532 | 534 | 535 | 536 | 568 | 591 | 617 => true
    629 => true
    _ => false
  }
}

///|
fn parse_converter(obj : @rive.RivObject) -> VmConverterDef {
  let (default_op_type, default_op_val) = match obj.kind {
    514 => (2, @math.PI / 180.0) // multiply
    515 => (3, 100.0) // divide
    _ => (0, 1.0)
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
    ..(Default::default() : VmConverterDef),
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
    source_path: prop_path_bytes(obj, 711),
    template,
    duration: number(obj.props.get(756), 1.0),
    ease_interpolator: int_field(obj, 758, -1),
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
  match kind {
    538 | 540 | 541 | 542 | 543 | 544 | 545 => true
    _ => false
  }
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
/// Mirror `resolveConverterDataBinds`: a bind whose converter leads back to it
/// loses that converter. `needs_scope`, `chain_unsupported`, `reaches_ease`
/// and `ease_unsupported` mark every chain that reaches a template, formula,
/// group, bound converter, unsupported converter or interpolator.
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
  let broken_ids : Array[Int32] = []
  for i, conv in converters {
    for item in conv.group_items {
      link_predecessors(predecessors, item, i)
    }
    for bind in conv.binds {
      link_predecessors(predecessors, bind.converter_id, i)
    }
    if conv.kind is (177 | 499 | 536) || !conv.binds.is_empty() {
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
      broken_ids.push(i)
    }
  }
  if scoped.is_empty() && eases.is_empty() && broken_ids.is_empty() {
    return
  }
  fn sweep_ids(ids : Array[Int32]) -> Array[Bool] {
    let marked : Array[Bool] = Array::makei(count, fn(_) { false })
    for id in ids {
      sweep_predecessors(predecessors, id, marked)
    }
    marked
  }
  let reaches = sweep_ids(scoped)
  let broken = sweep_ids(broken_ids)
  let eased = sweep_ids(eases)
  let unsound = sweep_ids(scripted)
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
        let target = if models.get(vm_id) is Some(m) {
          Some(m)
        } else {
          cur_model
        }
        if target is Some(m) {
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
          let col_v = if kind == 426 {
            color_argb(obj.props.get(555))
          } else {
            0xFF000000U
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
            ..(Default::default() : VmTemplateVal),
            prop_id,
            kind,
            number: num_v,
            text: str_v,
            boolean: bool_v,
            color: col_v,
            uint_val: u_v,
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
  manifest~ : Manifest = Default::default(),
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
/// Lets listener passes read the writes states and transitions reported in
/// an earlier frame; each report takes a new number so every listener still
/// hears it. With `cell` it releases that cell's reports for a machine about
/// to be discarded; otherwise it releases the frame's reports.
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
fn VmStore::find_enum_index(
  self : VmStore,
  enum_id : Int32,
  name : String,
) -> Int32 {
  guard self.catalog.enums.get(enum_id) is Some(e) else { return -1 }
  e.values.search(name).unwrap_or(-1)
}

///|
fn VmStore::enum_value_name(
  self : VmStore,
  enum_id : Int32,
  index : Int32,
) -> String {
  if self.catalog.enums.get(enum_id) is Some(e) {
    e.values.get(index).unwrap_or("")
  } else {
    ""
  }
}

///|
priv enum DataVal {
  Number(Double)
  Text(String)
  Boolean(Bool)
  Color(UInt32)
  EnumVal(Int32, Int32)
  Trigger(UInt32)
  UintVal(UInt32)
  Image(Int32?)
  VmRef(Int32)
  ListVal(Int32, Int32)
  Empty
}

///|
fn read_cell_data_val(
  cell : VmCell,
  inst_id : Int32,
  prop_idx : Int32,
) -> DataVal {
  match cell.kind {
    "number" => Number(cell.number)
    "string" => Text(cell.text)
    "boolean" => Boolean(cell.boolean)
    "color" => Color(cell.color)
    "enum" => EnumVal(cell.enum_index, cell.enum_id)
    "trigger" => Trigger(cell.trigger_count)
    "symbol" => UintVal(cell.symbol_index)
    "artboard" => UintVal(cell.number.to_int().reinterpret_as_uint())
    "image" => Image(cell.image)
    "viewModel" => VmRef(cell.ref_inst)
    "list" => ListVal(inst_id, prop_idx)
    _ => Empty
  }
}

///|
fn write_cell_data_val(
  store : VmStore,
  inst_id : Int32,
  prop_idx : Int32,
  val : DataVal,
) -> Unit {
  guard store.get_inst(inst_id) is Some(inst) &&
    inst.cells.get(prop_idx) is Some(cell) else {
    return
  }
  match (cell.kind, val) {
    ("number", Number(v)) if v.is_finite() && cell.number != v =>
      cell.number = v
    ("number", UintVal(u)) => {
      let next = u.to_double()
      guard cell.number != next else { return }
      cell.number = next
    }
    ("string", Text(s)) if cell.text != s => cell.text = s
    ("boolean", Boolean(b)) if cell.boolean != b => cell.boolean = b
    ("color", Color(c)) if cell.color != c => cell.color = c
    ("enum", EnumVal(idx, _)) if cell.enum_index != idx => cell.enum_index = idx
    ("enum", UintVal(u)) => {
      let next = u.reinterpret_as_int()
      guard cell.enum_index != next else { return }
      cell.enum_index = next
    }
    ("viewModel", VmRef(rid)) if cell.ref_inst != rid => cell.ref_inst = rid
    ("trigger", _) => return store.fire_trigger_cell(inst_id, prop_idx)
    ("image", Image(selection)) =>
      return store.assign_image(cell, selection, ApplyAsset)
    _ => return
  }
  store.cell_changed(cell)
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
      ..(Default::default() : VmCell),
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
      color: 0xFF000000U,
      ref_inst: -1,
    }
  })
}

///|
/// Why: templates share completed instances, even at the instance cap. Blank
/// properties create distinct children and only cut cycles in the current path.
fn VmStore::build_instance(
  self : VmStore,
  vm_id : Int32,
  template : Int32?,
  depth~ : Int32 = 0,
  build~ : InstanceBuild = Default::default(),
  creating~ : Array[Int32] = [],
) -> Int32 {
  if depth > MAX_VM_DEPTH {
    return build.reject("view model nesting depth exceeded")
  }
  let definition = self.catalog.models.get(vm_id)
  if template is Some(_) && definition is None {
    return -1
  }
  if template is Some(index) && build.memo.get((vm_id, index)) is Some(existing) {
    // A shared child reached through a longer path must fit there as well.
    if build.strict &&
      existing >= 0 &&
      depth + build.heights.get(existing).unwrap_or(0) > MAX_VM_DEPTH {
      return build.reject("view model nesting depth exceeded")
    }
    return existing
  }
  if self.live_count >= MAX_VM_INSTANCES {
    return build.reject("view model instance limit exceeded")
  }
  guard definition is Some(model) else { return -1 }
  let cells = VmStore::make_blank_cells(model)
  let id = self.alloc_inst(vm_id, cells)
  if id < 0 {
    return build.reject("view model instance limit exceeded")
  }
  let mut height = 0
  fn child(model_id : Int32, index : Int32?) -> Int32 {
    let path = if template is Some(_) && index is None {
      [vm_id]
    } else {
      creating
    }
    let result = self.build_instance(
      model_id,
      index,
      depth=depth + 1,
      build~,
      creating=path,
    )
    if build.strict && result >= 0 {
      height = height.max(1 + build.heights.get(result).unwrap_or(0))
    }
    result
  }
  let explicit : Set[Int32] = Set([])
  if template is Some(index) {
    // Why: a reference to an incomplete template is a cycle, not a shared instance.
    build.memo[(vm_id, index)] = -1
    if model.instances.get(index) is Some(tmpl) {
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
          587 =>
            self.assign_image(cell, self.image_slot(tv.uint_val), Initialize)
          444 if cell.ref_vm >= 0 => {
            explicit.insert(tv.prop_id)
            cell.ref_inst = child(
              cell.ref_vm,
              Some(tv.uint_val.reinterpret_as_int()),
            )
            if build.error != "" {
              return -1
            }
          }
          441 if cell.kind == "list" => {
            if tv.truncated && build.strict {
              return build.reject("view model list item limit exceeded")
            }
            for item in tv.list_items {
              if cell.list_items.length() >= MAX_VM_LIST_ITEMS {
                if build.strict {
                  return build.reject("view model list item limit exceeded")
                }
                break
              }
              let inst_id = if self.catalog.models.get(item.vm_id)
                is Some(target) &&
                item.inst_idx >= 0 &&
                item.inst_idx < target.instances.length() {
                child(item.vm_id, Some(item.inst_idx))
              } else {
                -1
              }
              if build.error != "" {
                return -1
              }
              cell.list_items.push({
                item_id: self.alloc_list_item_id(),
                inst_id,
              })
            }
            self.sync_list_indices(id, tv.prop_id, 0, false)
          }
          _ => ()
        }
      }
    }
  }
  if template is None {
    creating.push(vm_id)
  }
  for i, cell in cells {
    let ref_id = cell.ref_vm
    if cell.kind != "viewModel" ||
      ref_id < 0 ||
      cell.ref_inst >= 0 ||
      explicit.contains(i) {
      continue
    }
    cell.ref_inst = match template {
      None if creating.contains(ref_id) => continue
      None => child(ref_id, None)
      Some(_) if self.catalog.models.get(ref_id) is Some(target) &&
        !target.instances.is_empty() => child(ref_id, Some(0))
      Some(_) => child(ref_id, None)
    }
    if build.error != "" {
      return -1
    }
  }
  if build.strict {
    build.heights[id] = height
  }
  match template {
    Some(index) => build.memo[(vm_id, index)] = id
    None => ignore(creating.pop())
  }
  id
}

///|
fn VmStore::instantiate_default(self : VmStore, vm_id : Int32) -> Int32 {
  guard self.catalog.models.get(vm_id) is Some(model) else { return -1 }
  self.build_instance(
    vm_id,
    if model.instances.is_empty() {
      None
    } else {
      Some(0)
    },
  )
}

///|
fn VmStore::instantiate_named(
  self : VmStore,
  vm_id : Int32,
  name : String,
) -> Int32 {
  guard self.catalog.models.get(vm_id) is Some(model) &&
    model.instances.search_by(inst => inst.name == name) is Some(index) else {
    return -1
  }
  self.build_instance(vm_id, Some(index))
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
fn parse_name_path_parts(path : String) -> Array[String]? {
  let parts : Array[String] = path
    .split("/")
    .map(seg => seg.to_owned())
    .collect()
  if parts.is_empty() || parts.length() > MAX_VM_DEPTH * 2 + 2 {
    return None
  }
  Some(parts)
}

///|
fn VmInstanceRuntime::cell_index_named(
  self : VmInstanceRuntime,
  name : String,
  require_present : Bool,
) -> Int32? {
  for idx, cell in self.cells {
    if cell.name == name && (!require_present || cell.present) {
      return Some(idx)
    }
  }
  None
}

///|
fn VmStore::walk_named_instances(
  self : VmStore,
  root_id : Int32,
  names : Array[String],
  count : Int32,
) -> Int32 {
  let mut cur_id = root_id
  for i in 0..<count {
    guard self.get_inst(cur_id) is Some(cur) else { return -1 }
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
      return -1
    }
    cur_id = next_id
  }
  cur_id
}

///|
fn VmStore::step_named_path(
  self : VmStore,
  cur_id : Int32,
  parts : Array[String],
  i : Int32,
  need_list_property : Bool,
) -> (Int32, Int32)? {
  guard self.get_inst(cur_id) is Some(cur) else { return None }
  let seg = parts[i]
  guard cur.cell_index_named(seg, false) is Some(idx) else { return None }
  let cell = cur.cells[idx]
  if cell.kind == "viewModel" {
    if cell.ref_inst < 0 {
      return None
    }
    Some((cell.ref_inst, i + 1))
  } else if cell.kind == "list" {
    if i + (if need_list_property { 2 } else { 1 }) >= parts.length() {
      return None
    }
    guard parse_list_index_segment(parts[i + 1]) is Some(item_idx) else {
      return None
    }
    guard cell.list_items.get(item_idx) is Some(item) && item.inst_id >= 0 else {
      return None
    }
    Some((item.inst_id, i + 2))
  } else {
    None
  }
}

///|
fn VmStore::walk_id_cells(
  self : VmStore,
  root_id : Int32,
  path : Array[Int32],
  end_idx : Int32,
) -> Int32? {
  let mut cur_id = root_id
  for i = 1; i < end_idx; i = i + 1 {
    if i > MAX_VM_DEPTH {
      return None
    }
    guard self.get_inst(cur_id) is Some(cur) else { return None }
    guard cur.cells.get(path[i]) is Some(cell) else { return None }
    if !cell.present || cell.kind != "viewModel" || cell.ref_inst < 0 {
      return None
    }
    cur_id = cell.ref_inst
  }
  Some(cur_id)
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
  let last_idx = path.length() - 1
  for root_id in context {
    guard self.get_inst(root_id) is Some(root_inst) else { continue }
    if root_inst.vm_id != target_vm_id {
      continue
    }
    guard self.walk_id_cells(root_id, path, last_idx) is Some(cur_id) else {
      continue
    }
    let prop_idx = path[last_idx]
    if self.get_inst(cur_id) is Some(final_inst) &&
      final_inst.cells.get(prop_idx) is Some(leaf_cell) &&
      leaf_cell.present {
      return Some((cur_id, prop_idx))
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
    let cur_id = self.walk_named_instances(root_id, names, last_idx)
    if cur_id < 0 {
      continue
    }
    guard self.get_inst(cur_id) is Some(final_inst) else { continue }
    let leaf = names[last_idx]
    if final_inst.cell_index_named(leaf, true) is Some(idx) {
      return Some((cur_id, idx))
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
      let cur_id = self.walk_named_instances(root_id, names, names.length())
      if cur_id >= 0 && self.get_inst(cur_id) is Some(_) {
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
  guard parse_name_path_parts(path) is Some(parts) else { return None }
  let mut cur_id = root_inst_id
  let mut i = 0
  let mut depth = 0
  while i < parts.length() - 1 {
    if depth >= MAX_VM_DEPTH {
      return None
    }
    guard self.step_named_path(cur_id, parts, i, true) is Some((next, next_i)) else {
      return None
    }
    cur_id = next
    i = next_i
    depth += 1
  }
  guard self.get_inst(cur_id) is Some(final_inst) else { return None }
  let leaf = parts[parts.length() - 1]
  guard final_inst.cell_index_named(leaf, false) is Some(idx) else {
    return None
  }
  Some((cur_id, idx, depth))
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
  guard parse_name_path_parts(path) is Some(parts) else { return -1 }
  let mut cur_id = root_inst_id
  let mut i = 0
  let mut depth = 0
  while i < parts.length() {
    if depth >= MAX_VM_DEPTH {
      return -1
    }
    guard self.step_named_path(cur_id, parts, i, false) is Some((next, next_i)) else {
      return -1
    }
    cur_id = next
    i = next_i
    depth += 1
  }
  if self.get_inst(cur_id) is Some(_) {
    cur_id
  } else {
    -1
  }
}

///|
/// List root or nested ViewModel properties without changing state or firing events.
pub fn Player::vm_properties(
  self : Player,
  path~ : String = "",
) -> Array[VmPropertyEntry] {
  let store = self.vm_store
  let id = store.resolve_instance_path(self.vm_root, path)
  guard store.get_inst(id) is Some(inst) else { return [] }
  inst.cells.map(fn(cell) {
    { name: cell.name, kind: cell.kind, value: store.cell_to_value(cell), }
  })
}

///|
/// Read a property by name or slash-separated path such as `"child1/label"`.
/// An unresolved path returns `None`. A read never fires events or changes state.
pub fn Player::vm_get(self : Player, path : String) -> VmValue? {
  let store = self.vm_store
  guard store.resolve_name_path(self.vm_root, path) is Some((id, key)) else {
    return None
  }
  Some(store.cell_to_value(store.instances[id].cells[key]))
}

///|
fn VmStore::property_cell(
  self : VmStore,
  root_inst_id : Int32,
  path : String,
  kind : String,
  phrase : String,
) -> (Int32, Int32, VmCell) raise {
  guard self.resolve_name_path(root_inst_id, path) is Some((inst_id, prop_idx)) else {
    fail("unknown view model property: " + path)
  }
  let cell = self.instances[inst_id].cells[prop_idx]
  guard cell.kind == kind else {
    fail("view model property is not " + phrase + ": " + path)
  }
  (inst_id, prop_idx, cell)
}

///|
fn VmStore::set_number(
  self : VmStore,
  root_inst_id : Int32,
  path : String,
  value : Double,
) -> Unit raise {
  guard value.is_finite() else { fail("invalid view model number") }
  self.set_scalar(root_inst_id, path, "number", Number(value))
}

///|
/// Why: public setters require a matching property type. Once resolved,
/// scalar edits and binding writes have the same notification rules.
fn VmStore::set_scalar(
  self : VmStore,
  root : Int32,
  path : String,
  kind : String,
  value : DataVal,
) -> Unit raise {
  let (id, key, _) = self.property_cell(root, path, kind, "a " + kind)
  write_cell_data_val(self, id, key, value)
}

///|
/// Write a finite number at a slash-separated property path. Call `advance(0.0)`
/// to apply pending bindings without advancing time.
pub fn Player::vm_set_number(
  self : Player,
  path : String,
  value : Double,
) -> Unit raise {
  self.vm_store.set_number(self.vm_root, path, value)
}

///|
/// Update a string binding at the given path. A direct text-run override still
/// takes precedence when the frame is drawn.
pub fn Player::vm_set_string(
  self : Player,
  path : String,
  value : String,
) -> Unit raise {
  self.vm_store.set_scalar(self.vm_root, path, "string", Text(value))
}

///|
/// Write a boolean to a view-model property by path. Use `input` instead
/// when addressing a state-machine input by index.
pub fn Player::vm_set_boolean(
  self : Player,
  path : String,
  value : Bool,
) -> Unit raise {
  self.vm_store.set_scalar(self.vm_root, path, "boolean", Boolean(value))
}

///|
/// Write a packed `0xAARRGGBB` color. Use the high byte for opacity, including
/// when setting a fully opaque color.
pub fn Player::vm_set_color(
  self : Player,
  path : String,
  argb : UInt32,
) -> Unit raise {
  self.vm_store.set_scalar(self.vm_root, path, "color", Color(argb))
}

///|
/// Select an enum value by zero-based index. A negative index or one outside a
/// known definition raises an error.
pub fn Player::vm_set_enum(
  self : Player,
  path : String,
  index : Int32,
) -> Unit raise {
  let store = self.vm_store
  let (id, key, cell) = store.property_cell(
    self.vm_root,
    path,
    "enum",
    "an enum",
  )
  let valid = match store.catalog.enums.get(cell.enum_id) {
    Some(definition) => definition.values.get(index) is Some(_)
    None => index >= 0
  }
  guard valid else { fail("enum index out of range") }
  write_cell_data_val(store, id, key, EnumVal(index, cell.enum_id))
}

///|
/// Point an artboard property at another artboard of this file by index, or at
/// `-1` to clear it. Any other index raises and leaves the value unchanged.
/// Call `advance(0.0)` to apply pending bindings without advancing time.
pub fn Player::vm_set_artboard(
  self : Player,
  path : String,
  index : Int32,
) -> Unit raise {
  let store = self.vm_store
  let (_, _, cell) = store.property_cell(
    self.vm_root,
    path,
    "artboard",
    "an artboard",
  )
  guard index == -1 || self.mounts.boards.get(index) is Some(_) else {
    fail("artboard index out of range")
  }
  let next = index.to_double()
  if cell.number != next {
    cell.number = next
    store.cell_changed(cell)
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
/// Select the image at file asset slot `index` for the image property at
/// `path`, or clear it with `None`. The slot must be an image of this file;
/// any other index, an unknown path or a property of another kind raises and
/// leaves the value unchanged. Call `advance(0.0)` to apply pending bindings
/// without advancing time.
pub fn Player::vm_set_image(
  self : Player,
  path : String,
  index : Int32?,
) -> Unit raise {
  let store = self.vm_store
  let (_, _, cell) = store.property_cell(
    self.vm_root,
    path,
    "image",
    "an image",
  )
  if index is Some(slot) && !is_image_asset(store.assets, slot) {
    fail("image asset index out of range: " + slot.to_string())
  }
  store.assign_image(cell, index, SetSlot)
}

///|
/// Select an enum member by exact name. Raises if the definition or member is
/// missing, leaving the prior value intact.
pub fn Player::vm_set_enum_name(
  self : Player,
  path : String,
  name : String,
) -> Unit raise {
  let store = self.vm_store
  let (id, key, cell) = store.property_cell(
    self.vm_root,
    path,
    "enum",
    "an enum",
  )
  guard store.catalog.enums.get(cell.enum_id) is Some(e) else {
    fail("missing enum definition")
  }
  guard e.values.search(name) is Some(index) else {
    fail("unknown enum value: " + name)
  }
  write_cell_data_val(store, id, key, EnumVal(index, cell.enum_id))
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
/// Fire a ViewModel trigger property by path. The underlying counter increments
/// monotonically and is never reset by advance().
pub fn Player::vm_trigger(self : Player, path : String) -> Unit raise {
  let store = self.vm_store
  let (id, key, _) = store.property_cell(
    self.vm_root,
    path,
    "trigger",
    "a trigger",
  )
  store.fire_trigger_cell(id, key)
}
