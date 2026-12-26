///|
/// Units of UTF-16 text one expanded template may produce. Truncation backs
/// up to a whole character so a surrogate pair is never split.
const MAX_TEMPLATE_OUTPUT_LEN : Int32 = 65536

///|
/// Segments parsed from one template. Past it the parser stops and keeps the
/// rest of the text as a single literal.
const MAX_TEMPLATE_SEGMENTS : Int32 = 4096

///|
/// Work units of one converter chain evaluation, bounding nested templates,
/// shared groups and formulas. A template segment or formula step costs one,
/// a binding costs `CONVERTER_BIND_COST`, and a converter step
/// `CONVERTER_STEP_COST`; at most 128 converter steps fit.
const MAX_CONVERTER_WORK : Int32 = 262144

///|
const CONVERTER_STEP_COST : Int32 = 2048

///|
const CONVERTER_BIND_COST : Int32 = 256

///|
priv enum TemplateSegment {
  Literal(String)
  Name(String, String)
  Position(Int32, String)
  Next(Int32, String)
}

///|
/// State of one converter chain evaluation that reads binds or eases. `once`
/// holds the artboard instance's `Once` captures when the caller keeps state;
/// `inputs` collects each cell read with its change counter when kept, to tell
/// whether a later frame must evaluate the chain again.
priv struct ConverterScope {
  once : Map[(Int32, Int32, Int32), DataVal]?
  site : Int32
  mut budget : Int32
  /// Converters being evaluated, to cut a path that returns to one.
  path : Array[Int32]
  inputs : Array[(Int32, Int32, UInt64)]?
  /// Where the interpolators of this chain keep their state; `None` when the
  /// caller has no binding instance, and then they pass the value through.
  mut ease : EaseUse?
}

///|
fn ConverterScope::new(
  site : Int32,
  once : Map[(Int32, Int32, Int32), DataVal]?,
  inputs : Array[(Int32, Int32, UInt64)]?,
) -> ConverterScope {
  { once, site, budget: MAX_CONVERTER_WORK, path: [], inputs, ease: None, }
}

///|
/// The scope an evaluation of `conv` runs in: the caller's, or a temporary
/// one when its chain reaches a template, a formula, a group or a bind and
/// the caller keeps no instance state.
fn converter_scope(
  conv : VmConverterDef,
  scope : ConverterScope?,
) -> ConverterScope? {
  if scope is Some(_) || !conv.needs_scope {
    scope
  } else {
    Some(ConverterScope::new(-1, None, None))
  }
}

///|
/// The cells a scope's binds read, each once, for the next frame to compare.
fn ConverterScope::read_cells(
  self : ConverterScope,
) -> Array[(Int32, Int32, UInt64)] {
  let out : Array[(Int32, Int32, UInt64)] = []
  if self.inputs is Some(inputs) {
    let seen : Set[(Int32, Int32)] = Set([])
    for input in inputs {
      let cell = (input.0, input.1)
      if !seen.contains(cell) {
        seen.insert(cell)
        out.push(input)
      }
    }
  }
  out
}

///|
fn ConverterScope::enter(self : ConverterScope, conv_id : Int32) -> Bool {
  if self.path.contains(conv_id) {
    return false
  }
  self.path.push(conv_id)
  true
}

///|
fn ConverterScope::leave(self : ConverterScope) -> Unit {
  ignore(self.path.pop())
}

///|
fn ConverterScope::spend(self : ConverterScope, cost : Int32) -> Bool {
  if self.budget < cost {
    return false
  }
  self.budget -= cost
  true
}

///|
/// Step down to the chain node under `key` for `used`, returning the parent
/// node for `leave_node`. Why: only an evaluated converter whose chain reaches
/// an interpolator keeps a node, so a group of broken items cannot allocate
/// one per item.
fn ConverterScope::enter_node(
  self : ConverterScope,
  key : Int32,
  used : VmConverterDef?,
) -> EaseNode? {
  match (self.ease, used) {
    (Some(ease), Some(conv)) if conv.reaches_ease => {
      let parent = ease.node
      ease.node = ease.node.child(key)
      Some(parent)
    }
    _ => None
  }
}

///|
/// Return to `parent`, the node before `enter_node`.
fn ConverterScope::leave_node(
  self : ConverterScope,
  parent : EaseNode?,
) -> Unit {
  match (self.ease, parent) {
    (Some(ease), Some(node)) => ease.node = node
    _ => ()
  }
}

///|
fn st_is_name_start(c : UInt16) -> Bool {
  (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_'
}

///|
fn st_is_name_char(c : UInt16) -> Bool {
  st_is_name_start(c) || st_is_digit(c)
}

///|
/// Delimiters are 1 to 4 printable ASCII symbols other than ':' (which starts
/// a spec), the backslash and '_'.
fn is_valid_template_delimiter(delimiter : String) -> Bool {
  let len = delimiter.length()
  if len == 0 || len > 4 {
    return false
  }
  for i in 0..<len {
    let c = delimiter[i]
    let is_punct = (c >= '!' && c <= '/') ||
      (c >= ';' && c <= '@') ||
      (c >= '[' && c <= '`') ||
      (c >= '{' && c <= '~')
    if !is_punct || c == '\\' || c == '_' {
      return false
    }
  }
  true
}

///|
/// Emit one segment at a time so that the caller can stop when the
/// conversion budget or output limit has been reached.
fn scan_template(
  text : String,
  open : String,
  close : String,
  emit : (TemplateSegment) -> Bool,
) -> Unit {
  guard !text.is_empty() else { return }
  guard is_valid_template_delimiter(open) && is_valid_template_delimiter(close) else {
    ignore(emit(Literal(text)))
    return
  }
  let size = text.length()
  let literal = StringBuilder()
  let mut count = 0
  let mut run = 0
  let mut index = 0
  let mut next_arg = 0
  // Why: one failed search rules out all later suffixes. Repeating the
  // search for every unterminated placeholder would take quadratic time.
  let mut missing_from = -1
  fn flush(end : Int32) -> Bool {
    // Why: a UTF-16 run can be nonempty even when clamping its ends to
    // complete characters leaves no text. It still consumes one segment.
    if run == end && literal.is_empty() {
      return true
    }
    literal.write_stringview(text[run:end])
    count += 1
    let keep = emit(Literal(literal.to_string()))
    literal.reset()
    keep
  }
  while index < size {
    if text[index] == '\\' && index + 1 < size {
      let escaped = if text[index + 1:].has_prefix(open[:]) {
        open.length()
      } else if text[index + 1] == '\\' {
        1
      } else {
        0
      }
      if escaped > 0 {
        // The escaped token starts the next unchanged run.
        literal.write_stringview(text[run:index])
        run = index + 1
        index = run + escaped
        continue
      }
    }
    guard text[index:].has_prefix(open[:]) else {
      index += 1
      continue
    }
    let start = index + open.length()
    let mut end = start
    let mut position = 0
    let numeric = end < size && st_is_digit(text[end])
    if numeric {
      while end < size && st_is_digit(text[end]) {
        // Larger indices already exceed every possible argument list.
        if position < 100000000 {
          position = position * 10 + text[end].to_int() - 48
        }
        end += 1
      }
    } else if end < size && st_is_name_start(text[end]) {
      while end < size && st_is_name_char(text[end]) {
        end += 1
      }
    }
    let stop = if text[end:].has_prefix(close[:]) {
      end
    } else if end < size &&
      text[end] == ':' &&
      (missing_from < 0 || end + 1 < missing_from) {
      guard text[end + 1:].find(close[:]) is Some(offset) else {
        missing_from = end + 1
        index += 1
        continue
      }
      end + 1 + offset
    } else {
      index += 1
      continue
    }
    // Why: check before flushing the preceding literal. Once the limit is
    // reached, the entire remaining suffix is literal, including escapes.
    if count >= MAX_TEMPLATE_SEGMENTS {
      literal.write_stringview(text[run:index])
      run = index
      break
    }
    guard flush(index) else { return }
    let spec = if stop == end { "" } else { text[end + 1:stop].to_owned() }
    let segment : TemplateSegment = if start == end {
      let arg = next_arg
      next_arg += 1
      Next(arg, spec)
    } else if numeric {
      Position(position, spec)
    } else {
      Name(text[start:end].to_owned(), spec)
    }
    guard emit(segment) else { return }
    count += 1
    index = stop + close.length()
    run = index
  }
  ignore(flush(size))
}

///|
/// Source value of a bind on a converter, a template argument or a formula
/// value token, after its converter. `None` keeps the authored value: for
/// binds that only write to the source, paths that do not resolve and an
/// exhausted budget.
fn eval_converter_bind(
  store : VmStore,
  context : Array[Int32],
  conv_id : Int32,
  slot : Int32,
  bind : ConverterBindSpec,
  depth : Int32,
  scope : ConverterScope,
) -> DataVal? {
  // `DataBind::update` writes the target only for ToTarget and TwoWay binds.
  if (bind.flags & 3) == 1 ||
    bind.source_path.is_empty() ||
    depth > MAX_CONVERTER_DEPTH {
    return None
  }
  let captures = if (bind.flags & 4) != 0 { scope.once } else { None }
  let key = (scope.site, conv_id, slot)
  if captures is Some(once) {
    if once.get(key) is Some(captured) {
      return Some(captured)
    }
  }
  guard store.resolve_bind_path(context, bind.source_path, bind.flags)
    is Some((inst_id, prop_idx)) else {
    // Why: upstream resolves a bind's source once per binding, so a `Once`
    // bind that finds none keeps its authored value until a rebind.
    if captures is Some(once) {
      once[key] = Empty
    }
    return None
  }
  if scope.inputs is Some(inputs) {
    inputs.push(
      (inst_id, prop_idx, store.instances[inst_id].cells[prop_idx].changed_seq),
    )
  }
  guard scope.spend(CONVERTER_BIND_COST) else { return None }
  let cell = store.instances[inst_id].cells[prop_idx]
  let raw = read_cell_data_val(cell, inst_id, prop_idx)
  let value = if bind.converter_id < 0 {
    raw
  } else {
    let parent = scope.enter_node(
      ease_bind_key(slot),
      converter_at(store, bind.converter_id, depth),
    )
    let value = apply_converter(
      store,
      context,
      bind.converter_id,
      raw,
      bind.flags,
      depth,
      scope=Some(scope),
    )
    scope.leave_node(parent)
    value
  }
  if captures is Some(once) {
    once[key] = value
  }
  Some(value)
}

///|
/// Append `piece` while it fits in `remain` units, backing up to a whole
/// character when the cut would split a surrogate pair. Returns the units
/// written; fewer than `piece` holds means the template reached its cap.
fn write_template_piece(
  out : StringBuilder,
  piece : String,
  remain : Int32,
) -> Int32 {
  let take = if piece.length() <= remain {
    piece.length()
  } else if remain > 0 &&
    piece[remain - 1] >= 0xD800 &&
    piece[remain - 1] <= 0xDBFF {
    remain - 1
  } else {
    remain
  }
  if take > 0 {
    out.write_stringview(piece[:take])
  }
  take
}

///|
/// Replace the placeholders of a string template. Only string input is a
/// template; anything else expands to empty text.
fn eval_string_template_converter(
  store : VmStore,
  context : Array[Int32],
  conv_id : Int32,
  tpl : StringTemplateDef,
  binds : Array[ConverterBindSpec],
  template_text : String,
  depth : Int32,
  scope : ConverterScope,
) -> DataVal {
  guard scope.enter(conv_id) else { return Text(template_text) }
  let mut open = tpl.open_delimiter
  let mut close = tpl.close_delimiter
  let args = tpl.args.copy()
  // Why: every bind runs even when parsing will stop early. Later binds
  // observe prior changes to this argument without mutating the definition.
  for slot, bind in binds {
    let value = eval_converter_bind(
      store, context, conv_id, slot, bind, depth, scope,
    )
    if bind.target < 0 {
      match value {
        Some(Text(s)) if bind.property == 485 => open = s
        Some(Text(s)) if bind.property == 486 => close = s
        _ => ()
      }
    } else if args.get(bind.target) is Some(arg) {
      args[bind.target] = match (bind.property, value) {
        (481, Some(Text(name))) => { ..arg, name, }
        (482, Some(Text(s))) if arg.kind == 157 => { ..arg, text_val: s, }
        (483, Some(Number(v))) if arg.kind == 176 => { ..arg, number_val: v, }
        _ => continue
      }
    }
  }
  // Duplicate names resolve to the first argument. Positional templates
  // do not need a table.
  let mut by_name : Map[String, Int32]? = None
  fn named(name : String) -> Int32 {
    if by_name is Some(table) {
      return table.get(name).unwrap_or(-1)
    }
    let table : Map[String, Int32] = Map([])
    for i, arg in args {
      if !arg.name.is_empty() && !table.contains(arg.name) {
        table[arg.name] = i
      }
    }
    by_name = Some(table)
    table.get(name).unwrap_or(-1)
  }
  fn argument(i : Int32, spec : String) -> String {
    guard args.get(i) is Some(arg) else { return "" }
    if arg.kind == 176 {
      format_template_number(arg.number_val, spec)
    } else {
      arg.text_val
    }
  }
  let out = StringBuilder()
  let mut remaining = MAX_TEMPLATE_OUTPUT_LEN
  scan_template(template_text, open, close, segment => {
    guard scope.spend(1) else { return false }
    let piece = match segment {
      Literal(s) => s
      Name(name, spec) => argument(named(name), spec)
      Next(i, spec) | Position(i, spec) => argument(i, spec)
    }
    let written = write_template_piece(out, piece, remaining)
    remaining -= written
    written == piece.length()
  })
  scope.leave()
  Text(out.to_string())
}
