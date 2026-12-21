///|
const MAX_CONVERTER_DEPTH : Int32 = 16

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
priv struct ComponentBindSpec {
  target : Int32
  property : Int32
  flags : Int32
  converter_id : Int32
  source_path : Array[Int32]
}

///|
fn ComponentBindSpec::writes_target(self : ComponentBindSpec) -> Bool {
  (self.flags & 1) == 0 || (self.flags & 2) != 0
}

///|
fn ComponentBindSpec::writes_source(self : ComponentBindSpec) -> Bool {
  (self.flags & 3) != 0
}

///|
priv struct BindableSpec {
  kind : Int32
  number : Double
  text : String
  boolean : Bool
  color : UInt32
  uint_val : UInt32
  mut to_target_path : Array[Int32]
  mut to_target_conv : Int32
  mut to_target_flags : Int32
  mut to_source_path : Array[Int32]
  mut to_source_conv : Int32
  mut to_source_flags : Int32
  /// Number of the bindable in its state machine, which tells its interpolator
  /// site apart in each state machine instance.
  mut site : Int32
}

///|
priv enum VmComparatorSpec {
  PropertyViewModel(BindableSpec)
  ValueNumber(Double)
  ValueBoolean(Bool)
  ValueString(String)
  ValueColor(UInt32)
  ValueEnum(UInt32)
  ValueTrigger(UInt32)
  ValueAsset(UInt32)
  SelfChanged
  PropertyComponent(Int32, Int32)
  PropertyArtboard(Int32)
  Unsupported
}

///|
priv struct VmConditionSpec {
  op : Int32
  mut left : VmComparatorSpec
  mut right : VmComparatorSpec
  mut has_left : Bool
  mut has_right : Bool
}

///|
fn is_bindable_property_kind(kind : Int32) -> Bool {
  kind == 471 ||
  kind == 472 ||
  kind == 473 ||
  kind == 474 ||
  kind == 475 ||
  kind == 503 ||
  kind == 567 ||
  kind == 588 ||
  kind == 590 ||
  kind == 596 ||
  kind == 597 ||
  kind == 662
}

///|
fn parse_bindable_spec(obj : @rive.RivObject) -> BindableSpec {
  let color : UInt32 = match obj.props.get(638) {
    Some(@rive.Color(c)) => c
    Some(@rive.Uint(c)) => c
    _ => 0xFF000000U
  }
  let uint_val : UInt32 = match obj.kind {
    474 => int_field(obj, 637, 0).reinterpret_as_uint()
    567 => int_field(obj, 686, 0).reinterpret_as_uint()
    590 => int_field(obj, 835, -1).reinterpret_as_uint()
    596 => int_field(obj, 823, 0).reinterpret_as_uint()
    588 => uint_field(obj, 823, EMPTY_ASSET_ID)
    _ => 0U
  }
  {
    kind: obj.kind,
    number: number(obj.props.get(636), 0.0),
    text: text(obj, 635),
    boolean: number(obj.props.get(634), 0.0) != 0.0,
    color,
    uint_val,
    to_target_path: [],
    to_target_conv: -1,
    to_target_flags: 0,
    to_source_path: [],
    to_source_conv: -1,
    to_source_flags: 0,
    site: -1,
  }
}

///|
fn attach_bind_to_bindable(b : BindableSpec, obj : @rive.RivObject) -> Unit {
  if b.kind == 590 && int_field(obj, 586, -1) != 835 {
    return
  }
  let flags = int_field(obj, 587, 0)
  let conv = int_field(obj, 660, -1)
  let path = data_bind_source_path(obj, flags)
  if (flags & 1) == 1 {
    b.to_source_path = path
    b.to_source_conv = conv
    b.to_source_flags = flags
  } else {
    b.to_target_path = path
    b.to_target_conv = conv
    b.to_target_flags = flags
  }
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
    ("number", Number(v)) =>
      if v.is_finite() && cell.number != v {
        cell.number = v
        store.cell_changed(cell)
      }
    ("number", UintVal(u)) => {
      let v = u.to_double()
      if cell.number != v {
        cell.number = v
        store.cell_changed(cell)
      }
    }
    ("string", Text(s)) =>
      if cell.text != s {
        cell.text = s
        store.cell_changed(cell)
      }
    ("boolean", Boolean(b)) =>
      if cell.boolean != b {
        cell.boolean = b
        store.cell_changed(cell)
      }
    ("color", Color(c)) =>
      if cell.color != c {
        cell.color = c
        store.cell_changed(cell)
      }
    ("enum", EnumVal(idx, _)) =>
      if cell.enum_index != idx {
        cell.enum_index = idx
        store.cell_changed(cell)
      }
    ("enum", UintVal(u)) => {
      let idx = u.reinterpret_as_int()
      if cell.enum_index != idx {
        cell.enum_index = idx
        store.cell_changed(cell)
      }
    }
    ("trigger", _) => store.fire_trigger_cell(inst_id, prop_idx)
    ("viewModel", VmRef(rid)) =>
      if cell.ref_inst != rid {
        cell.ref_inst = rid
        store.cell_changed(cell)
      }
    ("image", Image(selection)) =>
      store.assign_image(cell, selection, ApplyAsset)
    _ => ()
  }
}

///|
fn apply_arith_op(op : Int32, input : Double, operand : Double) -> Double {
  match op {
    0 => input + operand
    1 => input - operand
    2 => input * operand
    3 => if operand == 0.0 { 0.0 } else { input / operand }
    4 => positive_mod(input, operand)
    5 => if input >= 0.0 { input.sqrt() } else { 0.0 }
    6 => @math.pow(input, operand)
    7 => @math.exp(input)
    8 => if input > 0.0 { @math.ln(input) } else { 0.0 }
    9 => @math.cos(input)
    10 => @math.sin(input)
    11 => @math.tan(input)
    12 => @math.acos(input)
    13 => @math.asin(input)
    14 => @math.atan(input)
    15 => @math.atan2(input, operand)
    16 => input.round()
    17 => input.floor()
    18 => input.ceil()
    _ => input
  }
}

///|
fn reverse_arith_op(op : Int32, input : Double, operand : Double) -> Double {
  match op {
    0 => input - operand
    1 => input + operand
    2 => if operand == 0.0 { 0.0 } else { input / operand }
    3 => input * operand
    5 => input * input
    6 => if operand == 0.0 { input } else { @math.pow(input, 1.0 / operand) }
    7 => if input > 0.0 { @math.ln(input) } else { 0.0 }
    8 => @math.exp(input)
    9 => @math.acos(input)
    10 => @math.asin(input)
    11 => @math.atan(input)
    12 => @math.cos(input)
    13 => @math.sin(input)
    14 => @math.tan(input)
    _ => input
  }
}

///|
fn remove_trailing_zeros_str(s : String) -> String {
  let len = s.length()
  let mut dot = -1
  for i in 0..<len {
    if s[i] == '.' {
      dot = i
      break
    }
  }
  if dot < 0 {
    return s
  }
  let mut end = len
  while end > dot + 1 && s[end - 1] == '0' {
    end -= 1
  }
  if end == dot + 1 {
    end = dot
  }
  s[:end].to_owned()
}

///|
fn hex_byte_upper(v : Int32) -> String {
  let digits = "0123456789ABCDEF"
  let hi = (v >> 4) & 0xF
  let lo = v & 0xF
  let buf = StringBuilder()
  buf.write_char(digits[hi].to_int().unsafe_to_char())
  buf.write_char(digits[lo].to_int().unsafe_to_char())
  buf.to_string()
}

///|
fn color_to_hsl_ints(argb : UInt32) -> (Int32, Int32, Int32) {
  let r = ((argb >> 16) & 0xFFU).to_double() / 255.0
  let g = ((argb >> 8) & 0xFFU).to_double() / 255.0
  let b = (argb & 0xFFU).to_double() / 255.0
  let max_c = r.max(g).max(b)
  let min_c = r.min(g).min(b)
  let delta = max_c - min_c
  let mut hue = 0.0
  if delta != 0.0 {
    if max_c == r {
      hue = (g - b) / delta % 6.0
    } else if max_c == g {
      hue = (b - r) / delta + 2.0
    } else {
      hue = (r - g) / delta + 4.0
    }
  }
  let mut h = (hue * 60.0).round().to_int()
  if h < 0 {
    h += 360
  }
  let lum = (max_c + min_c) / 2.0
  let sat = if delta == 0.0 {
    0.0
  } else {
    delta / (1.0 - (2.0 * lum - 1.0).abs())
  }
  let l = (lum * 100.0).round().to_int()
  let s = (sat * 100.0).round().to_int()
  (h, l, s)
}

///|
fn format_color_string(argb : UInt32, fmt : String) -> String {
  if fmt == "" {
    return argb.reinterpret_as_int().to_string()
  }
  let a = ((argb >> 24) & 0xFFU).reinterpret_as_int()
  let r = ((argb >> 16) & 0xFFU).reinterpret_as_int()
  let g = ((argb >> 8) & 0xFFU).reinterpret_as_int()
  let b = (argb & 0xFFU).reinterpret_as_int()
  let (h, l, s) = color_to_hsl_ints(argb)
  let out = StringBuilder()
  let mut escaped = false
  let mut marker = false
  for i in 0..<fmt.length() {
    let ch = fmt[i].to_int().unsafe_to_char()
    if escaped {
      out.write_char(ch)
      escaped = false
    } else if ch == '\\' {
      if marker {
        out.write_char('%')
        marker = false
      }
      escaped = true
    } else if ch == '%' {
      if marker {
        out.write_char('%')
      }
      marker = true
    } else if marker {
      match ch {
        'r' => out.write_string(r.to_string())
        'g' => out.write_string(g.to_string())
        'b' => out.write_string(b.to_string())
        'a' => out.write_string(a.to_string())
        'R' => out.write_string(hex_byte_upper(r))
        'G' => out.write_string(hex_byte_upper(g))
        'B' => out.write_string(hex_byte_upper(b))
        'A' => out.write_string(hex_byte_upper(a))
        'h' => out.write_string(h.to_string())
        'l' => out.write_string(l.to_string())
        's' => out.write_string(s.to_string())
        _ => {
          out.write_char('%')
          out.write_char(ch)
        }
      }
      marker = false
    } else {
      out.write_char(ch)
    }
  }
  out.to_string()
}

///|
fn is_ascii_space(code : UInt16) -> Bool {
  code == ' ' ||
  code == '\t' ||
  code == '\n' ||
  code == '\r' ||
  code == 11 ||
  code == 12
}

///|
fn trim_string(s : String, trim_type : Int32) -> String {
  let len = s.length()
  let mut start = 0
  let mut end = len
  if trim_type == 1 || trim_type == 3 {
    while start < end && is_ascii_space(s[start]) {
      start += 1
    }
  }
  if trim_type == 2 || trim_type == 3 {
    while end > start && is_ascii_space(s[end - 1]) {
      end -= 1
    }
  }
  s[start:end].to_owned()
}

///|
fn pad_string(
  s : String,
  target_len : Int32,
  pattern : String,
  pad_type : Int32,
) -> String {
  let len = s.length()
  if len >= target_len || pattern == "" {
    return s
  }
  let needed = target_len - len
  let pat_len = pattern.length()
  let pad_buf = StringBuilder()
  let mut remain = needed
  while remain > 0 {
    let take = if remain > pat_len { pat_len } else { remain }
    pad_buf.write_string(pattern[:take].to_owned())
    remain -= take
  }
  let pad_str = pad_buf.to_string()
  if pad_type == 1 {
    s + pad_str
  } else {
    pad_str + s
  }
}

///|
/// Why: Rive accepts a decimal prefix, while the core parser expects the
/// entire input to be a number. Keep the longest complete exponent.
fn leading_number(text : String) -> Double {
  lexmatch text[:] with longest {
    (
      re"^[ \t\n\u{b}\f\r]*" +
      (re"[+\-]?([0-9]+(\.[0-9]*)?|\.[0-9]+)([eE][+\-]?[0-9]+)?" as digits),
      after=_,
    ) => @string.parse_double(digits) catch { _ => 0.0 }
    _ => 0.0
  }
}

///|
/// The converter an evaluation of `conv_id` at `depth` runs: `None` for a
/// missing one or a chain that is already too deep, which then passes its
/// value through and keeps no state of any kind.
fn converter_at(
  store : VmStore,
  conv_id : Int32,
  depth : Int32,
) -> VmConverterDef? {
  if conv_id < 0 || depth > MAX_CONVERTER_DEPTH {
    None
  } else {
    store.catalog.converters.get(conv_id)
  }
}

///|
/// Run `input` through converter `conv_id`. A chain that reads binds (a string
/// template, a formula or a bound parameter) gets a `scope`: it charges every
/// step to one work budget and cuts a converter that is already on this path.
/// Board bindings pass the artboard instance's, so their `Once` binds keep
/// their captures and each group item or bound converter its own clock;
/// callers without instance state share a temporary one across the whole
/// chain, where an interpolator passes the value through.
fn apply_converter(
  store : VmStore,
  context : Array[Int32],
  conv_id : Int32,
  input : DataVal,
  bind_flags : Int32,
  depth : Int32,
  scope~ : ConverterScope? = None,
) -> DataVal {
  guard converter_at(store, conv_id, depth) is Some(conv) else { return input }
  let scope = converter_scope(conv, scope)
  if scope is Some(sc) {
    if !sc.spend(CONVERTER_STEP_COST) {
      return input
    }
  }
  match conv.kind {
    177 =>
      match (conv.template, input) {
        (Some(tpl), Text(template_text)) =>
          eval_string_template_converter(
            store,
            context,
            conv_id,
            tpl,
            conv.binds,
            template_text,
            depth,
            scope.unwrap(),
          )
        _ => Text("")
      }
    499 => {
      let cyclic = match scope {
        Some(sc) => !sc.enter(conv_id)
        None => false
      }
      if cyclic {
        return input
      }
      let parent : EaseNode? = match scope {
        Some(sc) =>
          match sc.ease {
            Some(ease) => Some(ease.node)
            None => None
          }
        None => None
      }
      let mut cur = input
      for pos, item_id in conv.group_items {
        // An exhausted budget leaves the remaining items unconverted.
        if scope is Some(sc) && sc.budget < CONVERTER_STEP_COST {
          break
        }
        let entered = match scope {
          Some(sc) =>
            sc.enter_node(pos, converter_at(store, item_id, depth + 1))
          None => None
        }
        cur = apply_converter(
          store,
          context,
          item_id,
          cur,
          bind_flags,
          depth + 1,
          scope~,
        )
        if entered is Some(_) {
          scope.unwrap().leave_node(parent)
        }
      }
      if scope is Some(sc) {
        sc.leave()
      }
      cur
    }
    534 =>
      match scope {
        Some(sc) =>
          match sc.ease {
            Some(_) =>
              apply_interpolator(
                sc, store, context, conv_id, conv, input, depth,
              )
            None => input
          }
        None => input
      }
    536 =>
      match conv.formula {
        Some(formula) if !formula.unsupported =>
          eval_formula_converter(
            store,
            context,
            conv_id,
            conv,
            formula,
            input,
            depth,
            scope~,
          )
        _ => input
      }
    500 | 516 | 517 => {
      let operand = operation_operand(
        store,
        context,
        conv_id,
        conv,
        depth,
        scope~,
      )
      match input {
        Number(v) => Number(apply_arith_op(conv.op_type, v, operand))
        UintVal(u) =>
          Number(apply_arith_op(conv.op_type, u.to_double(), operand))
        _ => Number(0.0)
      }
    }
    514 | 515 =>
      match input {
        Number(v) =>
          if (bind_flags & 1) == 1 {
            Number(reverse_arith_op(conv.op_type, v, conv.op_value))
          } else {
            Number(apply_arith_op(conv.op_type, v, conv.op_value))
          }
        _ => input
      }
    489 =>
      match input {
        Number(v) => {
          let scale = @math.pow(10.0, conv.decimals.to_double())
          Number((v * scale).round() / scale)
        }
        _ => Number(0.0)
      }
    490 =>
      match input {
        Number(v) => {
          let mut out = if (conv.flags & 1) != 0 {
            format_fixed_decimals_f32(v, conv.decimals)
          } else {
            format_fixed_decimals_f32(v, 6)
          }
          if (conv.flags & 2) != 0 {
            out = remove_trailing_zeros_str(out)
          }
          if (conv.flags & 4) != 0 {
            out = format_template_thousands(out)
          }
          Text(out)
        }
        EnumVal(idx, eid) => Text(store.enum_value_name(eid, idx))
        Text(s) => Text(s)
        Color(c) => Text(format_color_string(c, conv.color_format))
        Boolean(b) => Text(if b { "1" } else { "0" })
        Trigger(t) => Text(t.to_string())
        UintVal(u) => Text(u.to_string())
        _ => Text("")
      }
    530 =>
      match input {
        Text(s) =>
          Text(pad_string(s, conv.pad_length, conv.pad_text, conv.pad_type))
        _ => Text("")
      }
    531 =>
      match input {
        Text(s) => Text(remove_trailing_zeros_str(s))
        _ => Text("")
      }
    532 =>
      match input {
        Text(s) => Text(trim_string(s, conv.trim_type))
        _ => Text("")
      }
    535 =>
      match input {
        Boolean(b) => Boolean(!b)
        _ => Boolean(false)
      }
    519 =>
      apply_range_mapper(
        conv,
        store.catalog.interpolators,
        input,
        reverse=false,
        bounds=range_mapper_bounds(store, context, conv_id, conv, depth, scope~),
      )
    591 =>
      match input {
        ListVal(iid, pid) =>
          Number(store.list_items_at(iid, pid).length().to_double())
        _ => Number(0.0)
      }
    617 => {
      let value = match input {
        Number(v) => v
        Text(s) => leading_number(s)
        Boolean(b) => if b { 1.0 } else { 0.0 }
        // Why: Rive reads ARGB as signed only for this conversion.
        Color(c) => c.reinterpret_as_int().to_double()
        EnumVal(index, _) => index.reinterpret_as_uint().to_double()
        UintVal(u) => u.to_double()
        Trigger(_) | Image(_) | VmRef(_) | ListVal(_, _) | Empty => 0.0
      }
      let single = Float::from_double(value).to_double()
      Number(if single.is_finite() { single } else { 0.0 })
    }
    _ => input
  }
}

///|
/// Run `input` through converter `conv_id` backwards, as a bind writes to its
/// source. An interpolator eases the same way in both directions.
fn reverse_converter(
  store : VmStore,
  context : Array[Int32],
  conv_id : Int32,
  input : DataVal,
  bind_flags : Int32,
  depth : Int32,
  scope~ : ConverterScope? = None,
) -> DataVal {
  guard converter_at(store, conv_id, depth) is Some(conv) else { return input }
  let scope = converter_scope(conv, scope)
  if scope is Some(sc) {
    if !sc.spend(CONVERTER_STEP_COST) {
      return input
    }
  }
  match conv.kind {
    499 => {
      let cyclic = match scope {
        Some(sc) => !sc.enter(conv_id)
        None => false
      }
      if cyclic {
        return input
      }
      let parent : EaseNode? = match scope {
        Some(sc) =>
          match sc.ease {
            Some(ease) => Some(ease.node)
            None => None
          }
        None => None
      }
      let mut cur = input
      for i = conv.group_items.length() - 1; i >= 0; i = i - 1 {
        // An exhausted budget leaves the remaining items unconverted.
        if scope is Some(sc) && sc.budget < CONVERTER_STEP_COST {
          break
        }
        let entered = match scope {
          Some(sc) =>
            sc.enter_node(
              i,
              converter_at(store, conv.group_items[i], depth + 1),
            )
          None => None
        }
        cur = reverse_converter(
          store,
          context,
          conv.group_items[i],
          cur,
          bind_flags,
          depth + 1,
          scope~,
        )
        if entered is Some(_) {
          scope.unwrap().leave_node(parent)
        }
      }
      if scope is Some(sc) {
        sc.leave()
      }
      cur
    }
    534 =>
      match scope {
        Some(sc) =>
          match sc.ease {
            Some(_) =>
              apply_interpolator(
                sc, store, context, conv_id, conv, input, depth,
              )
            None => input
          }
        None => input
      }
    536 =>
      match conv.formula {
        Some(formula) if !formula.unsupported =>
          eval_formula_converter(
            store,
            context,
            conv_id,
            conv,
            formula,
            input,
            depth,
            scope~,
          )
        _ => input
      }
    500 | 516 | 517 => {
      let operand = operation_operand(
        store,
        context,
        conv_id,
        conv,
        depth,
        scope~,
      )
      match input {
        Number(v) => Number(reverse_arith_op(conv.op_type, v, operand))
        _ => input
      }
    }
    514 | 515 =>
      match input {
        Number(v) =>
          if (bind_flags & 1) == 0 {
            Number(apply_arith_op(conv.op_type, v, conv.op_value))
          } else {
            Number(reverse_arith_op(conv.op_type, v, conv.op_value))
          }
        _ => input
      }
    535 =>
      match input {
        Boolean(b) => Boolean(!b)
        _ => Boolean(false)
      }
    519 =>
      apply_range_mapper(
        conv,
        store.catalog.interpolators,
        input,
        reverse=true,
        bounds=range_mapper_bounds(store, context, conv_id, conv, depth, scope~),
      )
    _ => input
  }
}

///|
/// Value of number property `property` of converter `conv`: what its binds
/// read in this evaluation, or else the value the file wrote.
fn bound_number(
  store : VmStore,
  context : Array[Int32],
  conv_id : Int32,
  conv : VmConverterDef,
  property : Int32,
  authored : Double,
  depth : Int32,
  scope~ : ConverterScope?,
) -> Double {
  let mut value = authored
  if scope is Some(sc) {
    for slot, bind in conv.binds {
      if bind.target < 0 && bind.property == property {
        match
          eval_converter_bind(store, context, conv_id, slot, bind, depth, sc) {
          Some(Number(bound)) => value = bound
          _ => ()
        }
      }
    }
  }
  value
}

///|
/// Operand of an operation converter: its own value, or for a view model
/// operation the value it names. A bind on its value property replaces both.
fn operation_operand(
  store : VmStore,
  context : Array[Int32],
  conv_id : Int32,
  conv : VmConverterDef,
  depth : Int32,
  scope~ : ConverterScope?,
) -> Double {
  let authored = if conv.kind == 517 {
    match store.resolve_id_path(context, conv.source_path) {
      Some((iid, pid)) => store.instances[iid].cells[pid].number
      None => conv.op_value
    }
  } else {
    conv.op_value
  }
  bound_number(store, context, conv_id, conv, 681, authored, depth, scope~)
}

///|
/// Input and output bounds of a range mapper as its binds wrote them, or
/// `None` when it has no bind, so the file's own values are used.
fn range_mapper_bounds(
  store : VmStore,
  context : Array[Int32],
  conv_id : Int32,
  conv : VmConverterDef,
  depth : Int32,
  scope~ : ConverterScope?,
) -> (Double, Double, Double, Double)? {
  if conv.binds.is_empty() {
    None
  } else {
    Some(
      (
        bound_number(
          store,
          context,
          conv_id,
          conv,
          716,
          conv.min_in,
          depth,
          scope~,
        ),
        bound_number(
          store,
          context,
          conv_id,
          conv,
          717,
          conv.max_in,
          depth,
          scope~,
        ),
        bound_number(
          store,
          context,
          conv_id,
          conv,
          718,
          conv.min_out,
          depth,
          scope~,
        ),
        bound_number(
          store,
          context,
          conv_id,
          conv,
          719,
          conv.max_out,
          depth,
          scope~,
        ),
      ),
    )
  }
}

///|
fn apply_range_mapper(
  conv : VmConverterDef,
  interpolators : Array[@rive.Interpolator?],
  input : DataVal,
  reverse~ : Bool,
  bounds~ : (Double, Double, Double, Double)? = None,
) -> DataVal {
  guard input is Number(input_val) else { return Number(0.0) }
  let (min_in, max_in, min_out, max_out) = match bounds {
    Some(b) => if reverse { (b.2, b.3, b.0, b.1) } else { b }
    None =>
      if reverse {
        (conv.min_out, conv.max_out, conv.min_in, conv.max_in)
      } else {
        (conv.min_in, conv.max_in, conv.min_out, conv.max_out)
      }
  }
  if min_out == max_out {
    return Number(min_out)
  }
  let in_span = max_in - min_in
  // Why: player-side finite fallback to avoid NaN/Inf when input bounds collapse.
  if in_span == 0.0 {
    return Number(min_out)
  }
  let flags = conv.flags
  let mut value = input_val
  if value < min_in && (flags & 1) != 0 {
    value = min_in
  } else if value > max_in && (flags & 2) != 0 {
    value = max_in
  }
  if (value < min_in || value > max_in) && (flags & 4) != 0 {
    // Why: upstream wraps raw value modulo span before adding min_in, not (value - min_in).
    value = (positive_mod(value, in_span.abs()) + min_in).abs()
  }
  let mut perc = (value - min_in) / in_span
  if (flags & 8) != 0 {
    perc = 1.0 - perc
  }
  let interp = match interpolators.get(conv.interpolator_id) {
    Some(Some(curve)) => Some(curve)
    _ => None
  }
  if interp is Some(curve) && perc > 0.0 && perc < 1.0 {
    perc = @rive.ease_factor(@rive.Linear, Some(curve), perc)
  } else if conv.interpolation_type == 0 {
    perc = if perc <= 0.0 { 0.0 } else { 1.0 }
  }
  Number(perc * max_out + (1.0 - perc) * min_out)
}

///|
fn data_val_to_riv_value(val : DataVal) -> @rive.RivValue? {
  match val {
    Number(v) => if v.is_finite() { Some(@rive.Float32(v)) } else { None }
    Text(s) => Some(@rive.Text(s))
    Boolean(b) => Some(@rive.Flag(b))
    Color(c) => Some(@rive.Color(c))
    EnumVal(idx, _) => Some(@rive.Uint(idx.reinterpret_as_uint()))
    Trigger(t) => Some(@rive.Uint(t))
    UintVal(u) => Some(@rive.Uint(u))
    _ => None
  }
}

///|
fn riv_value_to_data_val(val : @rive.RivValue, target_kind : String) -> DataVal {
  match (target_kind, val) {
    ("number", @rive.Float32(v)) => Number(v)
    ("number", @rive.Uint(u)) => Number(u.to_double())
    ("string", @rive.Text(s)) => Text(s)
    ("boolean", @rive.Flag(b)) => Boolean(b)
    ("boolean", @rive.Uint(u)) => Boolean(u != 0U)
    ("color", @rive.Color(c)) => Color(c)
    ("color", @rive.Uint(c)) => Color(c)
    ("enum", @rive.Uint(u)) => EnumVal(u.reinterpret_as_int(), -1)
    _ => Empty
  }
}

///|
fn ComponentBindSpec::targets_image(
  self : ComponentBindSpec,
  objects : Array[@rive.RivObject],
) -> Bool {
  match (self.property, objects.get(self.target)) {
    (206, Some({ kind: 100, .. })) | (824, Some({ kind: 587, .. })) => true
    _ => false
  }
}

///|
/// Why: the explicit empty ID clears a selection. A literal referring to
/// another kind of asset cannot participate in an image operation.
fn VmStore::asset_literal(self : VmStore, id : UInt32) -> DataVal {
  if id == EMPTY_ASSET_ID {
    Image(None)
  } else {
    match self.image_slot(id) {
      Some(_) as found => Image(found)
      None => Empty
    }
  }
}

///|
/// Preserve the concrete source scalar type when a `ToSource` or `TwoWay` bind
/// carries a converter (for example `DataConverterToString` writing a number
/// into a string property), while keeping direct converterless writes strictly
/// typed by `riv_value_to_data_val`.
fn riv_value_to_source_input(
  val : @rive.RivValue,
  target_kind : String,
  has_converter : Bool,
) -> DataVal {
  let direct = riv_value_to_data_val(val, target_kind)
  if !has_converter || !(direct is Empty) {
    return direct
  }
  match val {
    @rive.Float32(v) => Number(v)
    @rive.Text(s) => Text(s)
    @rive.Flag(b) => Boolean(b)
    @rive.Color(c) => Color(c)
    _ => Empty
  }
}

///|
fn convert_bind_val(
  store : VmStore,
  context : Array[Int32],
  conv_id : Int32,
  input : DataVal,
  bind_flags : Int32,
  is_main~ : Bool,
  scope~ : ConverterScope? = None,
) -> DataVal {
  if conv_id < 0 {
    return input
  }
  if is_main {
    apply_converter(store, context, conv_id, input, bind_flags, 0, scope~)
  } else {
    reverse_converter(store, context, conv_id, input, bind_flags, 0, scope~)
  }
}

///|
/// The evaluation state of a board binding's converter, or `None` when its
/// chain reaches nothing that calls another converter and so needs none.
fn bind_converter_scope(
  frame : Frame,
  store : VmStore,
  bind : ComponentBindSpec,
  bind_idx : Int32,
  track_inputs~ : Bool = false,
) -> ConverterScope? {
  guard bind.converter_id >= 0 &&
    store.catalog.converters.get(bind.converter_id) is Some(conv) &&
    conv.needs_scope else {
    return None
  }
  Some({
    once: Some(frame.template_once),
    site: bind_idx,
    budget: MAX_CONVERTER_WORK,
    path: [],
    inputs: if track_inputs {
      Some([])
    } else {
      None
    },
    ease: None,
  })
}

///|
/// `scope` with the interpolator site of board binding `idx`, when its chain
/// reaches an interpolator. The artboard instance's `frame` keeps the site, and
/// it is the same whichever direction the bind writes. `to_source` tells that
/// this evaluation writes the source: upstream then re-asserts that direction
/// each frame until the tween lands, so the site remembers whether one is in
/// flight.
fn bind_ease_scope(
  scope : ConverterScope?,
  frame : Frame,
  store : VmStore,
  conv_id : Int32,
  idx : Int32,
  source : (Int32, Int32),
  to_source~ : Bool = false,
) -> ConverterScope? {
  guard conv_id >= 0 &&
    store.catalog.converters.get(conv_id) is Some(conv) &&
    conv.reaches_ease else {
    return scope
  }
  let scope : ConverterScope = scope.unwrap_or({
    once: None,
    site: idx,
    budget: MAX_CONVERTER_WORK,
    path: [],
    inputs: None,
    ease: None,
  })
  let site = ease_site(frame.eases, bind_ease_key(idx), source)
  // Why: a read or a zero-time evaluation advances nothing, so it must not
  // clear what the last frame's advance marked either.
  if store.ease_clock.live() {
    site.dirtied = false
  }
  scope.ease = Some({
    node: site.root,
    site: Some(site),
    clock: store.ease_clock,
    order: EASE_BINDING,
    to_source,
  })
  Some(scope)
}

///|
/// Whether an interpolator in the chain of board binding `idx` is in flight,
/// and whether the evaluation that left it there wrote the source. Upstream
/// re-asserts that direction each frame until the tween lands, so a bind keeps
/// writing although neither side changes again.
fn bind_ease_in_flight(frame : Frame, idx : Int32) -> (Bool, Bool) {
  match frame.eases.get(bind_ease_key(idx)) {
    Some(site) => (site.active_tweens > 0, site.writing)
    None => (false, false)
  }
}

///|
/// Whether an interpolator in the latest evaluation of board binding `idx`
/// advanced with time still to cover. Upstream then marks its converter dirty,
/// so the bind applies although neither side of it changed.
fn bind_ease_dirtied(frame : Frame, idx : Int32) -> Bool {
  match frame.eases.get(bind_ease_key(idx)) {
    Some(site) => site.dirtied
    None => false
  }
}

///|
fn VmStore::find_enum_index(
  self : VmStore,
  enum_id : Int32,
  name : String,
) -> Int32 {
  if self.catalog.enums.get(enum_id) is Some(e) {
    for i, v in e.values {
      if v == name {
        return i
      }
    }
  }
  -1
}

///|
/// Each cell a converter chain read during one board binding evaluation, with
/// the change counter of the value it read.
type BindInputs = Array[(Int32, Int32, UInt64)]

///|
/// What a two-way, to-source or easing board binding last applied: the
/// source's change counter, the target's value afterwards, the cells its
/// converter read, and the evaluation that read them.
priv struct BindSync {
  source_seq : UInt64
  target_value : @rive.RivValue
  inputs : BindInputs
  step : UInt64
}

///|
/// `later` with the cells only `earlier` read. A cell both read counts as the
/// later one, which saw whatever became of it.
fn bind_inputs_union(earlier : BindInputs, later : BindInputs) -> BindInputs {
  let out = later.copy()
  for (inst_id, prop_idx, seq) in earlier {
    if !later.exists(fn(cell) { cell.0 == inst_id && cell.1 == prop_idx }) {
      out.push((inst_id, prop_idx, seq))
    }
  }
  out
}

///|
/// The cells to remember after an evaluation of a binding: those it read and,
/// for a chain with an interpolator, those an earlier evaluation in the same
/// frame read.
///
/// Why: a frame evaluates a binding more than once and only the first
/// evaluation reads a bound duration. A later one returning fewer cells must
/// not make the binding forget what its duration depends on.
fn bind_inputs_read(
  store : VmStore,
  synced : BindSync?,
  read : BindInputs,
  eased~ : Bool,
) -> BindInputs {
  if eased {
    match synced {
      Some(before) if before.step == store.ease_clock.step =>
        bind_inputs_union(before.inputs, read)
      _ => read
    }
  } else {
    read
  }
}

///|
/// Whether every cell a converter chain read still holds the value it read.
fn bind_inputs_current(store : VmStore, inputs : BindInputs) -> Bool {
  for (inst_id, prop_idx, seq) in inputs {
    match store.get_inst(inst_id) {
      Some(inst) =>
        match inst.cells.get(prop_idx) {
          Some(read) => if read.changed_seq != seq { return false }
          None => return false
        }
      None => return false
    }
  }
  true
}

///|
/// Write the converted source to the target. `dirty` tells that the source, a
/// converter input or the target changed since the last evaluation; a chain
/// with an interpolator applies for that or for an advance of its own, as
/// upstream applies a bind only while it is dirty.
fn apply_bind_to_target(
  frame : Frame,
  store : VmStore,
  context : Array[Int32],
  bind : ComponentBindSpec,
  bind_idx : Int32,
  inst_id : Int32,
  prop_idx : Int32,
  cell : VmCell,
  dirty~ : Bool = true,
) -> BindInputs {
  if bind.target < 0 || bind.target >= frame.objects.length() {
    return []
  }
  let scope = bind_converter_scope(
    frame,
    store,
    bind,
    bind_idx,
    track_inputs=true,
  )
  let raw = read_cell_data_val(cell, inst_id, prop_idx)
  let converted = convert_bind_val(
    store,
    context,
    bind.converter_id,
    raw,
    bind.flags,
    is_main=(bind.flags & 1) == 0,
    scope=bind_ease_scope(
      scope,
      frame,
      store,
      bind.converter_id,
      bind_idx,
      (inst_id, prop_idx),
    ),
  )
  if !dirty && !bind_ease_dirtied(frame, bind_idx) {
    return if scope is Some(sc) { sc.read_cells() } else { [] }
  }
  // Solo (147) property 296 (activeComponentId) expects a component ID, while
  // data binding drives it by 0-based option index (number) or option name (string/enum).
  if frame.objects[bind.target].kind == 147 && bind.property == 296 {
    match converted {
      Number(v) =>
        if v.is_finite() {
          let r = v.round()
          if r >= 0.0 && r <= 2147483647.0 {
            frame.solo_update_by_index(bind.target, r.to_int())
          }
        }
      UintVal(u) =>
        if u <= 2147483647U {
          frame.solo_update_by_index(bind.target, u.reinterpret_as_int())
        }
      Text(s) => frame.solo_update_by_name(bind.target, s)
      EnumVal(idx, eid) => {
        let name = store.enum_value_name(eid, idx)
        if name != "" {
          frame.solo_update_by_name(bind.target, name)
        }
      }
      _ => ()
    }
    return []
  }
  // Why: a run's styleId (272) bound to an artboard property names a file
  // artboard, not a component ID. Writing it would point the run at an
  // unrelated component; the text style resolver reads the property itself.
  if frame.objects[bind.target].kind == 135 &&
    bind.property == 272 &&
    cell.kind == "artboard" {
    return []
  }
  // Why: DataBindContextValueArtboard uses the source index directly. A
  // number converted to an index could replace or clear an unrelated child.
  let written = if bind.property == 197 &&
    is_nested_host_kind(frame.objects[bind.target].kind) {
    guard cell.kind == "artboard" else { return [] }
    data_val_to_riv_value(raw)
  } else if bind.targets_image(frame.objects) {
    guard converted is Image(selection) else { return [] }
    Some(@rive.Uint(asset_id(selection)))
  } else {
    data_val_to_riv_value(converted)
  }
  if written is Some(rv) {
    let key = (bind.target, bind.property)
    frame.pose[key] = rv
    if bind.property is (20 | 21) &&
      is_path_kind(frame.objects[bind.target].kind) {
      if cell.changed_seq > 0UL {
        frame.bound_dimensions.insert(key)
      } else {
        frame.bound_dimensions.remove(key)
      }
    }
  }
  if scope is Some(sc) {
    sc.read_cells()
  } else {
    []
  }
}

///|
/// Write the converted target to the source, with `dirty` as in
/// `apply_bind_to_target`: here the target or a converter input changed.
fn apply_bind_to_source(
  frame : Frame,
  store : VmStore,
  context : Array[Int32],
  bind : ComponentBindSpec,
  bind_idx : Int32,
  inst_id : Int32,
  prop_idx : Int32,
  cell : VmCell,
  cur_rv : @rive.RivValue,
  dirty~ : Bool = true,
) -> BindInputs {
  if bind.target < 0 || bind.target >= frame.objects.length() {
    return []
  }
  if frame.objects[bind.target].kind == 147 && bind.property == 296 {
    let cur_dv : DataVal = match cell.kind {
      "number" => Number(frame.solo_active_child_index(bind.target).to_double())
      "string" => Text(frame.solo_active_child_name(bind.target))
      "enum" => {
        let name = frame.solo_active_child_name(bind.target)
        let eidx = store.find_enum_index(cell.enum_id, name)
        if eidx >= 0 {
          EnumVal(eidx, cell.enum_id)
        } else {
          Empty
        }
      }
      _ => Empty
    }
    if cur_dv is Empty {
      return []
    }
    let rev = convert_bind_val(
      store,
      context,
      bind.converter_id,
      cur_dv,
      bind.flags,
      is_main=(bind.flags & 1) == 1,
      scope=bind_ease_scope(
        bind_converter_scope(frame, store, bind, bind_idx),
        frame,
        store,
        bind.converter_id,
        bind_idx,
        (inst_id, prop_idx),
        to_source=true,
      ),
    )
    if !dirty && !bind_ease_dirtied(frame, bind_idx) {
      return []
    }
    write_cell_data_val(store, inst_id, prop_idx, rev)
    return []
  }
  if bind.property == 197 &&
    is_nested_host_kind(frame.objects[bind.target].kind) &&
    cell.kind != "artboard" {
    return []
  }
  let scope = bind_converter_scope(
    frame,
    store,
    bind,
    bind_idx,
    track_inputs=true,
  )
  let cur_dv = if cell.kind == "image" {
    guard bind.targets_image(frame.objects) && cur_rv is @rive.Uint(id) else {
      return []
    }
    store.asset_literal(id)
  } else {
    riv_value_to_source_input(cur_rv, cell.kind, bind.converter_id >= 0)
  }
  let rev = convert_bind_val(
    store,
    context,
    bind.converter_id,
    cur_dv,
    bind.flags,
    is_main=(bind.flags & 1) == 1,
    scope=bind_ease_scope(
      scope,
      frame,
      store,
      bind.converter_id,
      bind_idx,
      (inst_id, prop_idx),
      to_source=true,
    ),
  )
  if !dirty && !bind_ease_dirtied(frame, bind_idx) {
    return if scope is Some(sc) { sc.read_cells() } else { [] }
  }
  write_cell_data_val(store, inst_id, prop_idx, rev)
  if scope is Some(sc) {
    sc.read_cells()
  } else {
    []
  }
}

///|
/// Whether the converter of a board binding reaches an interpolator, so that
/// the binding answers differently once its clock steps.
fn converter_eases(store : VmStore, conv_id : Int32) -> Bool {
  match store.catalog.converters.get(conv_id) {
    Some(conv) => conv.reaches_ease
    None => false
  }
}

///|
/// The value a board binding reads from its target, 0 when it has none.
fn board_target_value(
  frame : Frame,
  bind : ComponentBindSpec,
) -> @rive.RivValue {
  if bind.target >= 0 && bind.target < frame.objects.length() {
    frame.value(bind.target, bind.property)
  } else {
    @rive.Uint(0U)
  }
}

///|
/// Apply the board's bindings once. Upstream applies a bind only while it is
/// dirty: its source, its target or a converter input changed, or an
/// interpolator of its chain advanced with time still to cover. A chain
/// without an interpolator answers the same for the same inputs, so a binding
/// to the target only still runs every frame and keeps no record; one with an
/// interpolator is evaluated when something changed or a tween is in flight.
/// `defer_triggers` skips ordinary writes to triggers. A component trigger
/// has its own change counter and can synchronize during the transition search.
fn apply_board_bindings(
  board : Board,
  frame : Frame,
  store : VmStore,
  context : Array[Int32],
  applied_once : Set[Int32],
  bind_sync : Map[Int32, BindSync],
  defer_triggers~ : Bool = false,
) -> Unit {
  if context.is_empty() || board.bindings.is_empty() {
    return
  }
  for pass in 0..<2 {
    let seq_before = store.seq
    let mut geometry : ShapeMeasures? = None
    for idx, bind in board.bindings {
      let reads_length = bind.targets_shape_length(frame.objects)
      // Why: length is read-only. Once limits writes to the component,
      // but the model keeps observing changes in the measured value.
      let once = (bind.flags & 4) != 0 && !reads_length
      let is_nested_wb = !board.nested_vm_writeback_targets.is_empty() &&
        board.nested_vm_writeback_targets.contains((bind.target, bind.property))
      let trigger_target = bind.targets_component_trigger(frame)
      let list_path_target = bind.targets_list_path(frame.objects)
      // Why: a `Once` bind between triggers keeps answering a fire of its
      // target, so it is not skipped like another `Once` bind.
      let once_applied = once && applied_once.contains(idx) && !is_nested_wb
      if once_applied && !trigger_target {
        // Why: Once freezes the order of the list. Each vertex still
        // listens to the numeric properties of its original item.
        if list_path_target && frame.list_paths.get(bind.target) is Some(path) {
          path.refresh(store.seq)
        }
        continue
      }
      guard store.resolve_bind_path(context, bind.source_path, bind.flags)
        is Some((inst_id, prop_idx)) else {
        ease_forget(frame.eases, bind_ease_key(idx))
        if list_path_target && bind.writes_target() {
          frame.list_paths.remove(bind.target)
        }
        continue
      }
      let cell = store.instances[inst_id].cells[prop_idx]
      // Why: a list path has no scalar target to write back. Even a two-way
      // bind follows edits to the items without a change to the list itself.
      if list_path_target {
        if bind.writes_target() && bind.converter_id < 0 {
          frame.sync_list_path(store, bind.target, cell)
          if once {
            applied_once.insert(idx)
          }
        }
        continue
      }
      if trigger_target {
        if cell.kind == "trigger" {
          bind_sync[idx] = apply_trigger_relay(
            frame,
            store,
            bind,
            inst_id,
            prop_idx,
            cell,
            bind_sync.get(idx),
          )
          continue
        }
        if once_applied {
          continue
        }
      }
      if defer_triggers && cell.kind == "trigger" {
        continue
      }
      let to_target = !reads_length && bind.writes_target()
      let to_source = bind.writes_source()
      // Read first: an evaluation below resets it.
      let (moving, writing) = bind_ease_in_flight(frame, idx)
      // A chain with an interpolator is stepped by a frame alone. A read or a
      // zero-time evaluation takes no new target, so for such a chain it
      // leaves the record of what changed to the next frame.
      let eased = converter_eases(store, bind.converter_id)
      let live = !eased || store.ease_clock.live()
      if to_target && to_source {
        let last = bind_sync.get(idx)
        let image_target = bind.targets_image(frame.objects)
        let node_image = image_target &&
          bind.property == 206 &&
          cell.kind == "image"
        if node_image && last is None {
          frame.pose.remove((bind.target, bind.property))
        }
        let cur_val = board_target_value(frame, bind)
        // Upstream marks a bind dirty again when the source of a converter
        // input changes or an interpolator of the chain is in flight, even if
        // neither side of the bind did.
        let ran : BindInputs? = match last {
          None => {
            // Why: local overrides and image slots use bit 3 alone.
            // Other components keep the legacy flags=2 source-first order.
            let src_first = if is_nested_wb || image_target {
              (bind.flags & 8) != 0
            } else {
              (bind.flags & 8) != 0 || (bind.flags & 1) == 0
            }
            Some(
              if src_first {
                let read = apply_bind_to_target(
                  frame, store, context, bind, idx, inst_id, prop_idx, cell,
                )
                // Why: Image::setAsset replaces the rendered image but
                // leaves assetId unchanged. The first reverse write still
                // publishes the authored ID to other model consumers.
                if node_image && cur_val is @rive.Uint(id) {
                  write_cell_data_val(
                    store,
                    inst_id,
                    prop_idx,
                    store.asset_literal(id),
                  )
                }
                read
              } else {
                apply_bind_to_source(
                  frame, store, context, bind, idx, inst_id, prop_idx, cell, cur_val,
                )
              },
            )
          }
          Some(synced) => {
            let target_dirty = cur_val != synced.target_value
            let inputs_dirty = !bind_inputs_current(store, synced.inputs)
            if once && is_nested_wb {
              // Why: DataBind::source only skips subscribing to source updates
              // when bindsOnce() is set; target-to-source observation stays active.
              if target_dirty || writing {
                Some(
                  apply_bind_to_source(
                    frame,
                    store,
                    context,
                    bind,
                    idx,
                    inst_id,
                    prop_idx,
                    cell,
                    cur_val,
                    dirty=target_dirty || inputs_dirty,
                  ),
                )
              } else {
                None
              }
            } else if cell.changed_seq != synced.source_seq {
              Some(
                apply_bind_to_target(
                  frame, store, context, bind, idx, inst_id, prop_idx, cell,
                ),
              )
            } else if target_dirty || writing {
              // Why: a target change that starts a tween keeps flowing to the
              // source until it lands, although the target no longer changes.
              Some(
                apply_bind_to_source(
                  frame,
                  store,
                  context,
                  bind,
                  idx,
                  inst_id,
                  prop_idx,
                  cell,
                  cur_val,
                  dirty=target_dirty || inputs_dirty,
                ),
              )
            } else if inputs_dirty || moving {
              // A converter input changed, or a tween from the source is still
              // in flight: the converter belongs to the source side, so its
              // result goes to the target again.
              Some(
                apply_bind_to_target(
                  frame,
                  store,
                  context,
                  bind,
                  idx,
                  inst_id,
                  prop_idx,
                  cell,
                  dirty=inputs_dirty,
                ),
              )
            } else {
              None
            }
          }
        }
        let after_val = board_target_value(frame, bind)
        let inputs = match ran {
          Some(read) => bind_inputs_read(store, last, read, eased~)
          None =>
            match last {
              Some(synced) => synced.inputs
              None => []
            }
        }
        if live {
          bind_sync[idx] = {
            source_seq: cell.changed_seq,
            target_value: after_val,
            inputs,
            step: store.ease_clock.step,
          }
        }
      } else if to_target {
        let synced = bind_sync.get(idx)
        let source_dirty = match synced {
          None => true
          Some(before) => cell.changed_seq != before.source_seq
        }
        let inputs_dirty = match synced {
          None => true
          Some(before) => !bind_inputs_current(store, before.inputs)
        }
        // Only a chain with an interpolator keeps a record: any other answers
        // the same for the same inputs.
        if source_dirty || inputs_dirty || moving {
          let read = apply_bind_to_target(
            frame,
            store,
            context,
            bind,
            idx,
            inst_id,
            prop_idx,
            cell,
            dirty=source_dirty || inputs_dirty,
          )
          if eased && live {
            bind_sync[idx] = {
              source_seq: cell.changed_seq,
              target_value: board_target_value(frame, bind),
              inputs: bind_inputs_read(store, synced, read, eased~),
              step: store.ease_clock.step,
            }
          }
        }
      } else if to_source {
        let cur_val = if reads_length {
          let solved = match geometry {
            Some(g) => g
            None => {
              let g = frame.shape_measures(media=board.media)
              geometry = Some(g)
              g
            }
          }
          if is_collapsed(solved.collapsed, bind.target) {
            continue
          }
          @rive.Float32(solved.length(bind.target, record=true))
        } else {
          board_target_value(frame, bind)
        }
        let synced = bind_sync.get(idx)
        let dirty = match synced {
          None => true
          Some(before) =>
            cur_val != before.target_value ||
            !bind_inputs_current(store, before.inputs)
        }
        if dirty || writing {
          let read = apply_bind_to_source(
            frame,
            store,
            context,
            bind,
            idx,
            inst_id,
            prop_idx,
            cell,
            cur_val,
            dirty~,
          )
          if live {
            bind_sync[idx] = {
              source_seq: cell.changed_seq,
              target_value: cur_val,
              inputs: bind_inputs_read(store, synced, read, eased~),
              step: store.ease_clock.step,
            }
          }
        }
      }
      if once {
        applied_once.insert(idx)
      }
    }
    if pass == 0 && store.seq == seq_before {
      break
    }
  }
}

///|
/// The site of bindable `b` in the state machine instance's `table`, when its
/// bind keeps state between evaluations: that of an interpolator its chain
/// reaches, the captures of `Once` binds, or the value it last wrote. A
/// converterless bind that is not `Once` answers the same for the same cell
/// and needs none. One that now reads another cell starts over, as on a
/// rebind.
fn bindable_site(
  table : Map[(Int32, Int32, Int32, Int32), EaseSite],
  b : BindableSpec,
  source : (Int32, Int32),
) -> EaseSite? {
  if b.to_target_conv < 0 && (b.to_target_flags & 4) == 0 {
    return None
  }
  let site = ease_site(table, bindable_ease_key(b.site), source)
  if site.bindable is None {
    site.bindable = Some({
      once: Map([]),
      applied: false,
      input: Empty,
      seq: 0UL,
      value: Empty,
      inputs: [],
      step: 0UL,
      frame: Empty,
      shown: None,
    })
  }
  Some(site)
}

///|
/// The scope the chain of bindable `b` runs in at its `site`, stepping in
/// `order` and collecting the cells its binds read. The chain's `Once` binds
/// keep their captures in the site. A read takes none, as it changes no state,
/// and then those binds read their cells.
fn bindable_scope(
  store : VmStore,
  site : EaseSite,
  b : BindableSpec,
  order~ : Int32,
) -> ConverterScope {
  let scope : ConverterScope = {
    once: if store.ease_clock.reading {
      None
    } else {
      Some(site.bindable.unwrap().once)
    },
    site: b.site,
    budget: MAX_CONVERTER_WORK,
    path: [],
    inputs: Some([]),
    ease: None,
  }
  if converter_eases(store, b.to_target_conv) {
    scope.ease = Some({
      node: site.root,
      site: Some(site),
      clock: store.ease_clock,
      order,
      to_source: false,
    })
  }
  scope
}

///|
/// Run the converter chain of bindable `b` on `input`. At its `site` the chain
/// runs in the scope that keeps its state there, and the cells its binds read
/// come back with it. Without a site it runs with whatever temporary state it
/// needs.
fn apply_bindable_chain(
  b : BindableSpec,
  store : VmStore,
  context : Array[Int32],
  site : EaseSite?,
  input : DataVal,
  order~ : Int32,
) -> (DataVal, BindInputs) {
  let scope : ConverterScope? = match site {
    Some(s) => Some(bindable_scope(store, s, b, order~))
    None => None
  }
  let value = apply_converter(
    store,
    context,
    b.to_target_conv,
    input,
    b.to_target_flags,
    0,
    scope~,
  )
  match scope {
    Some(sc) => (value, sc.read_cells())
    None => (value, [])
  }
}

///|
/// Run the converter chain of bindable `b` on the value of its source cell,
/// with whatever temporary state it needs. A caller that keeps no state
/// machine instance reads a bindable this way; one that does reads what its
/// bind last wrote, in `stored_bindable`.
fn run_bindable_chain(
  b : BindableSpec,
  store : VmStore,
  context : Array[Int32],
  inst_id : Int32,
  prop_idx : Int32,
) -> DataVal {
  let raw = read_cell_data_val(
    store.instances[inst_id].cells[prop_idx],
    inst_id,
    prop_idx,
  )
  apply_bindable_chain(b, store, context, None, raw, order=EASE_CONDITION).0
}

///|
/// Claim the clock's step for every interpolator of the node tree without
/// converting, as upstream's advance of a landed tween does: it counts the
/// frame, so a new value still animates once two with time have passed, and
/// moves nothing.
fn EaseNode::rest(self : EaseNode, clock : EaseClock) -> Unit {
  match self.leaf {
    Some(st) => {
      st.count_frames(clock)
      ignore(st.step_on(clock))
    }
    None => ()
  }
  for _, node in self.items {
    node.rest(clock)
  }
}

///|
/// Whether the cells a chain read differ from those of an earlier evaluation:
/// one it read with another value, or one only the later evaluation read.
fn bind_inputs_differ(earlier : BindInputs, later : BindInputs) -> Bool {
  for (inst_id, prop_idx, seq) in later {
    let mut differs = true
    for (read_inst, read_prop, read_seq) in earlier {
      if read_inst == inst_id && read_prop == prop_idx {
        differs = read_seq != seq
        break
      }
    }
    if differs {
      return true
    }
  }
  false
}

///|
/// Let every interpolator of the node tree read its duration bind again in
/// the clock step in progress.
fn EaseNode::reread(self : EaseNode) -> Unit {
  match self.leaf {
    Some(st) => st.read_step = 0UL
    None => ()
  }
  for _, node in self.items {
    node.reread()
  }
}

///|
/// The value of bindable `b` and its site, as the state machine instance that
/// keeps `table` holds them: read from the cell `(inst_id, prop_idx)` its path
/// resolves to and brought up to `order` of the clock step in progress. The
/// site is `None` for a bind that keeps no state, whose chain then runs as it
/// reads.
///
/// Upstream clones a bind for each state machine instance, and the bind writes
/// the bindable only while it is dirty. It is dirty when it is bound, when its
/// source changes (a `Once` bind hears none) or when a converter of its chain
/// reads a new bound value, and then it applies at the start of the frame.
/// It is dirty again while an interpolator of the chain advances with time
/// still to cover, and then it applies after that advance, in the search that
/// ends the frame. Its layers read the value between the two, and the
/// transition conditions read it after the second.
///
/// So the first evaluation of a step, `ease_sweep`, converts and advances the
/// chain and keeps both values: `frame`, from before the advance, which a
/// blend state reads in a frame with time, and the stepped one, which a
/// condition reads. A tween that lands because its duration shrank below the
/// time it covered marks nothing, so its landed value waits for the next
/// change. A read repeats the last evaluation and changes nothing.
fn stored_bindable(
  b : BindableSpec,
  store : VmStore,
  context : Array[Int32],
  table : Map[(Int32, Int32, Int32, Int32), EaseSite],
  inst_id : Int32,
  prop_idx : Int32,
  order~ : Int32,
) -> (DataVal, EaseSite?) {
  let cell = store.instances[inst_id].cells[prop_idx]
  let raw = read_cell_data_val(cell, inst_id, prop_idx)
  let site = bindable_site(table, b, (inst_id, prop_idx))
  guard site is Some(s) else {
    return (apply_bindable_chain(b, store, context, None, raw, order~).0, None)
  }
  let state = s.bindable.unwrap()
  let clock = store.ease_clock
  if clock.reading {
    match state.shown {
      Some(value) => return (value, Some(s))
      None => if state.applied { return (state.value, Some(s)) }
    }
    return (
      apply_bindable_chain(b, store, context, Some(s), raw, order~).0,
      Some(s),
    )
  }
  let seq = cell.changed_seq
  // Why: upstream subscribes a `Once` bind to its source only while binding.
  let source_dirty = (b.to_target_flags & 4) == 0 &&
    state.applied &&
    seq != state.seq
  if state.applied && state.step == clock.step {
    // A later evaluation of the step.
    if order == EASE_KEYFRAME {
      return (state.frame, Some(s))
    }
    let marked = s.dirtied
    s.dirtied = false
    if !marked && !source_dirty && bind_inputs_current(store, state.inputs) {
      return (state.value, Some(s))
    }
    let (value, read) = apply_bindable_chain(
      b,
      store,
      context,
      Some(s),
      raw,
      order~,
    )
    state.value = value
    state.input = raw
    state.seq = seq
    // Why: an interpolator's duration bind is read once per step, so this
    // evaluation may read fewer cells than the step's first one. Dropping
    // those would make the next step take them for new and apply again.
    state.inputs = bind_inputs_union(state.inputs, read)
    return (value, Some(s))
  }
  // The first evaluation of the step.
  s.dirtied = false
  let apply = !state.applied ||
    source_dirty ||
    !bind_inputs_current(store, state.inputs)
  if !apply && s.active_tweens == 0 {
    // Why: a landed tween advances nothing and upstream then runs no converter
    // for a clean bind. One of zero duration would otherwise take the value
    // the bind kept and move away from the one its last advance reached.
    s.root.rest(clock)
    state.step = clock.step
    state.frame = state.value
    return (state.value, Some(s))
  }
  // A clean bind converts the value it last read, so the chain keeps its target.
  let input = if apply { raw } else { state.input }
  let captured = state.once.length()
  let (shown, read) = apply_bindable_chain(
    b,
    store,
    context,
    Some(s),
    input,
    order~,
  )
  // Why: a `Once` bind reads its cell at the evaluation that captures it and
  // never again, so a later change of that cell is no new bound value of the
  // chain and must not apply this bind. Once one captured, the chain reads
  // once more without advancing: the binds left reading are those that read
  // their cells every time.
  let read = if state.once.length() == captured {
    read
  } else {
    s.root.reread()
    apply_bindable_chain(
      b,
      store,
      context,
      Some(s),
      input,
      order=EASE_CONDITION,
    ).1
  }
  // Why: a converter that begins reading another cell dirties its bind, as a
  // rebind of that converter's own bind does upstream.
  if !apply && bind_inputs_differ(state.inputs, read) {
    s.dirtied = true
  }
  if apply {
    state.value = shown
    state.input = raw
    state.seq = seq
  }
  // Why: only a frame with time reads an interpolator's duration bind again.
  // An evaluation without it must keep what the last one read, or the bind
  // would take that cell for a new one and apply again at once.
  state.inputs = if clock.live() {
    read
  } else {
    bind_inputs_union(state.inputs, read)
  }
  state.applied = true
  state.step = clock.step
  state.frame = state.value
  if s.dirtied {
    // The step's advance had time to cover. Upstream's search after it applies
    // the bind again, with the source as it is now, and reads the stepped
    // value. So a `Once` bind hears a source that changed between its frames
    // only here, after one more step toward the target it kept.
    s.dirtied = false
    let (stepped, read_again) = apply_bindable_chain(
      b,
      store,
      context,
      Some(s),
      raw,
      order=EASE_CONDITION,
    )
    state.value = stepped
    state.input = raw
    state.seq = seq
    state.inputs = bind_inputs_union(state.inputs, read_again)
  }
  (state.value, Some(s))
}

///|
/// The authored value of bindable `b`, which it has while its path is empty
/// or resolves to nothing.
fn bindable_literal(store : VmStore, b : BindableSpec) -> DataVal {
  match b.kind {
    473 => Number(b.number)
    471 => Text(b.text)
    472 => Boolean(b.boolean)
    475 => Color(b.color)
    474 => EnumVal(b.uint_val.reinterpret_as_int(), -1)
    567 | 596 => UintVal(b.uint_val)
    588 => store.asset_literal(b.uint_val)
    503 => Trigger(0U)
    _ => Empty
  }
}

///|
/// The value a blend state reads from bindable `b`: what its bind last wrote
/// to the state machine instance's clone of it, as upstream's
/// `BlendState1DInstance::advance` and `BlendStateDirectInstance::advance`
/// read `propertyValue`. A frame with time shows the value from before the
/// frame's advance of the binds, which `ease_sweep` runs first; a zero-time
/// pass, as upstream's search after the advance, the stepped value. A read
/// changes nothing and repeats what the layers last read.
fn read_stored_bindable(
  b : BindableSpec,
  store : VmStore,
  context : Array[Int32],
  sites : Map[(Int32, Int32, Int32, Int32), EaseSite]?,
  order~ : Int32 = EASE_KEYFRAME,
) -> DataVal {
  if !b.to_target_path.is_empty() {
    match
      store.resolve_bind_path(context, b.to_target_path, b.to_target_flags) {
      None =>
        match sites {
          Some(table) => ease_forget(table, bindable_ease_key(b.site))
          None => ()
        }
      Some((inst_id, prop_idx)) => {
        if b.kind == 590 {
          return Empty
        }
        match sites {
          None =>
            return run_bindable_chain(b, store, context, inst_id, prop_idx)
          Some(table) => {
            let (value, site) = stored_bindable(
              b,
              store,
              context,
              table,
              inst_id,
              prop_idx,
              order~,
            )
            if !store.ease_clock.reading {
              match site {
                Some(s) => s.bindable.unwrap().shown = Some(value)
                None => ()
              }
            }
            return value
          }
        }
      }
    }
  }
  bindable_literal(store, b)
}

///|
/// Value of a comparator's bindable. `eases` is the table of sites of the
/// state machine instance that reads it: a condition reads what the bind last
/// wrote after the frame's `ease_sweep` advanced the chain.
fn eval_bindable_val(
  b : BindableSpec,
  store : VmStore,
  context : Array[Int32],
  layer_consumed : Map[(Int32, Int32), UInt64],
  eases~ : Map[(Int32, Int32, Int32, Int32), EaseSite]? = None,
) -> (DataVal, (Int32, Int32, UInt64)?) {
  if !b.to_target_path.is_empty() {
    let resolved = store.resolve_bind_path(
      context,
      b.to_target_path,
      b.to_target_flags,
    )
    if resolved is None {
      if eases is Some(table) {
        ease_forget(table, bindable_ease_key(b.site))
      }
    }
    if resolved is Some((inst_id, prop_idx)) {
      let cell = store.instances[inst_id].cells[prop_idx]
      let trigger_info : (Int32, Int32, UInt64)? = if b.kind == 503 ||
        cell.kind == "trigger" {
        Some((inst_id, prop_idx, cell.changed_seq))
      } else {
        None
      }
      if b.kind == 503 {
        let prev = match layer_consumed.get((inst_id, prop_idx)) {
          Some(s) => s
          None => 0UL
        }
        let fired : UInt32 = if cell.changed_seq > prev { 1U } else { 0U }
        return (Trigger(fired), trigger_info)
      }
      if b.kind == 590 {
        return (Empty, None)
      }
      let conv = match eases {
        Some(table) =>
          stored_bindable(
            b,
            store,
            context,
            table,
            inst_id,
            prop_idx,
            order=EASE_CONDITION,
          ).0
        None => run_bindable_chain(b, store, context, inst_id, prop_idx)
      }
      return (conv, trigger_info)
    }
  }
  (bindable_literal(store, b), None)
}

///|
fn component_comparand(
  frame : Frame,
  id : Int32,
  prop : Int32,
  trigger_baseline : UInt64,
) -> DataVal {
  guard frame.objects.get(id) is Some(obj) else { return Empty }
  match frame.value(id, prop) {
    @rive.Float32(v) => Number(v)
    @rive.Flag(b) => Boolean(b)
    @rive.Text(s) => Text(s)
    @rive.Color(c) => Color(c)
    @rive.Uint(_) if obj.kind == 613 && prop == 870 =>
      Trigger(
        if frame.component_trigger_fired(id, trigger_baseline) {
          1U
        } else {
          0U
        },
      )
    @rive.Uint(u) if obj.kind == 616 && prop == 872 =>
      EnumVal(u.reinterpret_as_int(), int_field(obj, 873, -1))
    @rive.Uint(u) => UintVal(u)
    _ => Empty
  }
}

///|
fn eval_comparator(
  comp : VmComparatorSpec,
  board : Board,
  frame : Frame,
  store : VmStore,
  context : Array[Int32],
  layer_consumed : Map[(Int32, Int32), UInt64],
  eases~ : Map[(Int32, Int32, Int32, Int32), EaseSite]? = None,
  trigger_baseline~ : UInt64,
) -> (DataVal, (Int32, Int32, UInt64)?) {
  match comp {
    PropertyViewModel(b) =>
      eval_bindable_val(b, store, context, layer_consumed, eases~)
    ValueNumber(v) => (Number(v), None)
    ValueBoolean(v) => (Boolean(v), None)
    ValueString(s) => (Text(s), None)
    ValueColor(c) => (Color(c), None)
    ValueEnum(u) => (EnumVal(u.reinterpret_as_int(), -1), None)
    ValueTrigger(u) => (Trigger(u), None)
    ValueAsset(u) => (store.asset_literal(u), None)
    PropertyArtboard(prop_type) => {
      let v = if prop_type == 0 {
        frame.num(0, 7, board.info.width)
      } else {
        frame.num(0, 8, board.info.height)
      }
      (Number(v), None)
    }
    PropertyComponent(obj_id, prop_key) =>
      (component_comparand(frame, obj_id, prop_key, trigger_baseline), None)
    SelfChanged | Unsupported => (Empty, None)
  }
}

///|
fn compare_num_op(op : Int32, l : Double, r : Double) -> Bool {
  match op {
    0 => l == r
    1 => l != r
    2 => l <= r
    3 => l >= r
    4 => l < r
    5 => l > r
    _ => false
  }
}

///|
fn compare_uint_op(op : Int32, l : UInt32, r : UInt32) -> Bool {
  match op {
    0 => l == r
    1 => l != r
    2 => l <= r
    3 => l >= r
    4 => l < r
    5 => l > r
    _ => false
  }
}

///|
fn eval_vm_condition(
  cond : VmConditionSpec,
  board : Board,
  frame : Frame,
  store : VmStore,
  context : Array[Int32],
  layer_consumed : Map[(Int32, Int32), UInt64],
  eases~ : Map[(Int32, Int32, Int32, Int32), EaseSite]? = None,
  trigger_baseline~ : UInt64,
) -> (Bool, Array[(Int32, Int32, UInt64)]) {
  let touched : Array[(Int32, Int32, UInt64)] = []
  if !cond.has_left || !cond.has_right {
    return (false, touched)
  }
  // SelfChanged or VM Trigger compared against ValueTrigger: checks if source changed since last consumed.
  match (cond.left, cond.right) {
    (PropertyViewModel(lb), SelfChanged) => {
      if !lb.to_target_path.is_empty() &&
        store.resolve_bind_path(context, lb.to_target_path, lb.to_target_flags)
        is Some((inst_id, prop_idx)) {
        let cell = store.instances[inst_id].cells[prop_idx]
        if lb.kind == 590 && cell.kind != "list" {
          return (false, touched)
        }
        let prev = match layer_consumed.get((inst_id, prop_idx)) {
          Some(s) => s
          None => 0UL
        }
        if cell.changed_seq > prev {
          touched.push((inst_id, prop_idx, cell.changed_seq))
          return (true, touched)
        }
      }
      return (false, touched)
    }
    (PropertyViewModel(lb), ValueTrigger(_)) if lb.kind == 503 => {
      if store.resolve_bind_path(context, lb.to_target_path, lb.to_target_flags)
        is Some((inst_id, prop_idx)) {
        let cell = store.instances[inst_id].cells[prop_idx]
        let prev = match layer_consumed.get((inst_id, prop_idx)) {
          Some(s) => s
          None => 0UL
        }
        if cell.changed_seq > prev {
          touched.push((inst_id, prop_idx, cell.changed_seq))
          return (true, touched)
        }
      }
      return (false, touched)
    }
    _ => ()
  }
  let (lv, lt) = eval_comparator(
    cond.left,
    board,
    frame,
    store,
    context,
    layer_consumed,
    eases~,
    trigger_baseline~,
  )
  let (rv, rt) = eval_comparator(
    cond.right,
    board,
    frame,
    store,
    context,
    layer_consumed,
    eases~,
    trigger_baseline~,
  )
  if lt is Some(t) {
    touched.push(t)
  }
  if rt is Some(t) {
    touched.push(t)
  }
  let matched = match (lv, rv) {
    (Number(a), Number(b)) => compare_num_op(cond.op, a, b)
    (Number(a), UintVal(b)) => compare_num_op(cond.op, a, b.to_double())
    (UintVal(a), Number(b)) => compare_num_op(cond.op, a.to_double(), b)
    (Boolean(a), Boolean(b)) =>
      match cond.op {
        0 => a == b
        1 => a != b
        _ => false
      }
    (Text(a), Text(b)) =>
      match cond.op {
        0 => a == b
        1 => a != b
        _ => false
      }
    (Color(a), Color(b)) =>
      match cond.op {
        0 => a == b
        1 => a != b
        _ => false
      }
    (EnumVal(a, _), UintVal(b)) =>
      compare_uint_op(cond.op, a.reinterpret_as_uint(), b)
    // Why: Rive only defines equality and inequality for enum options.
    (EnumVal(a, _), EnumVal(b, _)) if cond.op <= 1 =>
      compare_uint_op(cond.op, a.reinterpret_as_uint(), b.reinterpret_as_uint())
    (UintVal(a), UintVal(b)) => compare_uint_op(cond.op, a, b)
    (Trigger(a), Trigger(b)) => compare_uint_op(cond.op, a, b)
    // An asset condition compares slots, and the format's empty ID while cleared.
    (Image(a), Image(b)) => compare_uint_op(cond.op, asset_id(a), asset_id(b))
    (VmRef(a), VmRef(b)) =>
      match cond.op {
        0 => a == b
        1 => a != b
        _ => false
      }
    _ => false
  }
  (matched, touched)
}

///|
/// Resolve a non-zero `ListenerInputValue` (453) + `inputValueIndex` (454)
/// against the triggering `InputSource` and the bindable property's core type.
/// Mirrors `ListenerViewModelChange::applyInputValue`: returns `None` when the
/// invocation cannot supply the requested value, the bindable type disagrees,
/// or the code is unknown (`> 11`).
fn resolve_listener_input_value(
  input_value : UInt32,
  input_value_index : UInt32,
  bindable_kind : Int32,
  source : InputSource,
) -> DataVal? {
  match input_value {
    1U =>
      match (bindable_kind, source) {
        (473, SrcPointer(pos, _)) => Some(Number(pos.x))
        _ => None
      }
    2U =>
      match (bindable_kind, source) {
        (473, SrcPointer(pos, _)) => Some(Number(pos.y))
        _ => None
      }
    3U =>
      match (bindable_kind, source) {
        (473, SrcPointer(pos, prev)) => Some(Number(pos.x - prev.x))
        _ => None
      }
    4U =>
      match (bindable_kind, source) {
        (473, SrcPointer(pos, prev)) => Some(Number(pos.y - prev.y))
        _ => None
      }
    5U =>
      match (bindable_kind, source) {
        (472, SrcKey(is_down)) => Some(Boolean(is_down))
        _ => None
      }
    6U =>
      match (bindable_kind, source) {
        (471, SrcText(s)) => Some(Text(s))
        _ => None
      }
    7U =>
      match (bindable_kind, source) {
        (472, SrcFocus(is_focus)) => Some(Boolean(is_focus))
        _ => None
      }
    8U =>
      if bindable_kind != 472 {
        None
      } else {
        match source {
          SrcGamepadConnected(snap) | SrcGamepadEvent(snap, _) => {
            let pressed = input_value_index < 64U &&
              (
                (snap.button_mask >> input_value_index.reinterpret_as_int()) &
                1UL
              ) !=
              0UL
            Some(Boolean(pressed))
          }
          _ => None
        }
      }
    9U =>
      if bindable_kind != 473 {
        None
      } else {
        match source {
          SrcGamepadConnected(snap) | SrcGamepadEvent(snap, _) =>
            Some(Number(snap.button_value_at(input_value_index)))
          _ => None
        }
      }
    10U =>
      if bindable_kind != 473 {
        None
      } else {
        match source {
          SrcGamepadConnected(snap) | SrcGamepadEvent(snap, _) =>
            Some(Number(snap.axis_value_at(input_value_index)))
          _ => None
        }
      }
    11U =>
      match (bindable_kind, source) {
        (473, SrcGamepadEvent(_, ch)) => Some(Number(ch.value))
        _ => None
      }
    _ => None
  }
}

///|
fn execute_vm_listener_change(
  b : BindableSpec,
  input_value : UInt32,
  store : VmStore,
  context : Array[Int32],
  pointer_pos : Point?,
  input_value_index~ : UInt32 = 0U,
  source~ : InputSource = SrcNone,
) -> Bool {
  guard !b.to_source_path.is_empty() else { return false }
  guard store.resolve_bind_path(context, b.to_source_path, b.to_source_flags)
    is Some((dst_inst, dst_prop)) else {
    return false
  }
  let mut val : DataVal = Empty
  if input_value != 0U {
    let eff_source = match source {
      SrcNone =>
        match pointer_pos {
          Some(p) => SrcPointer(p, p)
          None => SrcNone
        }
      s => s
    }
    guard resolve_listener_input_value(
        input_value,
        input_value_index,
        b.kind,
        eff_source,
      )
      is Some(resolved) else {
      return false
    }
    val = resolved
  } else if b.kind == 503 {
    store.fire_trigger_cell(dst_inst, dst_prop)
    return true
  } else if !b.to_target_path.is_empty() {
    if (b.to_target_flags & 16) == 0 &&
      b.to_target_path.length() == 1 &&
      b.kind == 662 {
      if !context.is_empty() {
        val = VmRef(context[0])
      }
    } else if store.resolve_bind_path(
        context,
        b.to_target_path,
        b.to_target_flags,
      )
      is Some((src_inst, src_prop)) {
      let src_cell = store.instances[src_inst].cells[src_prop]
      let raw = read_cell_data_val(src_cell, src_inst, src_prop)
      val = apply_converter(
        store,
        context,
        b.to_target_conv,
        raw,
        b.to_target_flags,
        0,
      )
    } else {
      return false
    }
  } else {
    val = bindable_literal(store, b)
  }
  // Why: `DataBind::updateSourceBinding` passes `isMainToSource()` = `(flags & 1) == 1`.
  // When writing in the bind's primary direction (`ToSource`), converters run forward.
  let converted = if (b.to_source_flags & 1) == 1 {
    apply_converter(store, context, b.to_source_conv, val, b.to_source_flags, 0)
  } else {
    reverse_converter(
      store,
      context,
      b.to_source_conv,
      val,
      b.to_source_flags,
      0,
    )
  }
  write_cell_data_val(store, dst_inst, dst_prop, converted)
  true
}

///|
/// Runs the listeners of this machine on the view model writes they watch.
///
/// `flush` is for a machine that is about to be discarded: it also reads what
/// states and transitions reported in the frame running, which otherwise
/// waits for a new frame.
fn check_vm_listeners(
  board : Board,
  frame : Frame,
  machine : Machine,
  values : Array[Double],
  nested : Array[NestedInstance],
  source_path : String,
  store : VmStore,
  context : Array[Int32],
  consumed : Ref[UInt64],
  queue : EventQueue,
  local_pending : Array[EventRecord],
  bubble_out : Array[EventRecord],
  flush~ : Bool = false,
) -> Bool {
  let seen = consumed.val.max(store.listener_floor)
  // Why: upstream applies a machine's reports before it advances it again. A
  // released report takes a new number, which no cursor has read past, so
  // every listener still hears it once.
  if !flush {
    store.release_state_reports()
  }
  if context.is_empty() || (seen >= store.seq && !flush) {
    return false
  }
  consumed.val = store.seq
  // Why: a write reaches every matching input in declaration order. A
  // listener that writes another property must start a separate batch.
  let bound : Map[(Int32, Int32), Array[ListenerDef]] = Map([])
  for listener in machine.listener_defs {
    for tr in listener.triggers {
      if tr.kind == 11 && !tr.vm_path.is_empty() {
        let tr_flags = if tr.vm_path_relative { 16 } else { 0 }
        if store.resolve_bind_path(context, tr.vm_path, tr_flags)
          is Some((inst_id, prop_idx)) {
          bound.get_or_init((inst_id, prop_idx), fn() { [] }).push(listener)
        }
      }
    }
  }
  let pending : Array[(UInt64, Array[ListenerDef])] = []
  for (inst, prop), listeners in bound {
    let cell = store.instances[inst].cells[prop]
    let before = pending.length()
    if flush {
      store.release_state_reports(cell~)
    }
    if cell.earlier_changes is Some(changes) {
      for seq in changes {
        if seq > seen {
          pending.push((seq, listeners))
        }
      }
    }
    // Why: a change a state or a transition reported is told by the number
    // its release gave it, never by the cell's own.
    if cell.changed_seq > seen &&
      cell.changed_seq != cell.state_seq &&
      pending.length() - before < MAX_EVENT_QUEUE {
      pending.push((cell.changed_seq, listeners))
    }
  }
  pending.sort_by_key(pair => pair.0)
  let mut fired = false
  for (_, listeners) in pending {
    for listener in listeners {
      for act in listener.actions {
        if execute_listener_action(
            board,
            frame,
            machine,
            values,
            nested,
            source_path,
            act,
            store,
            context,
            None,
            queue,
            local_pending,
            bubble_out,
          ) {
          fired = true
        }
      }
    }
  }
  fired
}

///|
fn find_component_prop(
  frame : Frame,
  name : String,
  prop_key : Int32,
) -> @rive.RivValue? {
  for id in 0..<frame.objects.length() {
    let obj = frame.objects[id]
    if text(obj, 4) != name {
      continue
    }
    if prop_key == 781 && obj.kind == 3 {
      return Some(@rive.Float32(frame.shape_measures().length(id)))
    }
    if name != "" {
      return Some(frame.value(id, prop_key))
    }
    if frame.pose.get((id, prop_key)) is Some(v) {
      return Some(v)
    }
    if obj.props.get(prop_key) is Some(v) {
      return Some(v)
    }
    if custom_prop_initial(obj.kind, prop_key) is Some(v) {
      return Some(v)
    }
  }
  None
}

///|
fn riv_value_to_json(v : @rive.RivValue?) -> Json {
  match v {
    Some(@rive.Float32(d)) => Json::number(d)
    Some(@rive.Text(s)) => Json::string(s)
    Some(@rive.Flag(b)) => Json::boolean(b)
    Some(@rive.Color(c)) => Json::number(c.to_double())
    Some(@rive.Uint(u)) => Json::number(u.to_double())
    _ => Json::null()
  }
}
