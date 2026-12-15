///|
/// Units of UTF-16 text one expanded template may produce. Truncation backs
/// up to a whole character so a surrogate pair is never split.
const MAX_TEMPLATE_OUTPUT_LEN : Int32 = 65536

///|
/// Segments parsed from one template. Past it the parser stops and keeps the
/// rest of the text as a single literal.
const MAX_TEMPLATE_SEGMENTS : Int32 = 4096

///|
/// Work units of one evaluation of a converter chain, so nested templates,
/// shared groups and formulas cannot repeat each other without bound. A
/// formula step costs one, and no formula that fits the object limit of a
/// file has more of them than this.
const MAX_CONVERTER_WORK : Int32 = 262144

///|
/// A converter step costs 2048 and a bind 256, so a template segment or a
/// formula step costs a fraction of one: a chain legitimately has a few steps
/// and tens of thousands of segments or steps, and one evaluation gets at
/// most 128 steps.
const CONVERTER_STEP_COST : Int32 = 2048

///|
const CONVERTER_BIND_COST : Int32 = 256

///|
priv enum TemplateSegmentKind {
  Literal
  Name
  Position
  Next
}

///|
priv struct TemplateSegment {
  kind : TemplateSegmentKind
  /// The literal text, or the argument name of a `Name` placeholder.
  text : String
  /// The argument position of `Position` and `Next` placeholders.
  index : Int32
  spec : String
}

///|
/// State of one evaluation of a converter chain that reads binds or eases.
/// `once` holds the values its `Once` binds captured and belongs to the
/// artboard instance; it is `None` when the caller keeps no instance state.
/// `inputs` collects each cell the binds read with the change counter of the
/// value it read, when the caller keeps them to tell whether a later frame
/// must evaluate the chain again.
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
    Some({
      once: None,
      site: -1,
      budget: MAX_CONVERTER_WORK,
      path: [],
      inputs: None,
      ease: None,
    })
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
  for id in self.path {
    if id == conv_id {
      return false
    }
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
/// Step down to the chain node under `key`, where the evaluation runs the
/// converter `used`, an instance of its own. Returns the node to return to
/// with `leave_node`, or `None` when nothing there keeps interpolator state.
///
/// Why: a node is kept only for a converter that is evaluated and whose chain
/// reaches an interpolator. A missing one, a chain past the depth limit and
/// one with no clock of its own leave nothing behind, so a group of broken
/// items cannot allocate a node per item.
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
/// Split a template into literal text and placeholders. A placeholder is
/// `open key close` or `open key:spec close` with a name, an index or an empty
/// key for the arguments in order. A backslash before `open`, or two of them,
/// writes what follows; with an invalid delimiter nothing is a placeholder.
fn parse_string_template(
  template_text : String,
  open : String,
  close : String,
) -> Array[TemplateSegment] {
  let segments : Array[TemplateSegment] = []
  if !is_valid_template_delimiter(open) || !is_valid_template_delimiter(close) {
    if template_text != "" {
      segments.push({ kind: Literal, text: template_text, index: 0, spec: "", })
    }
    return segments
  }
  let open_view : StringView = open[:]
  let close_view : StringView = close[:]
  let literal = StringBuilder()
  let mut has_literal = false
  // Start of the unchanged run ending at `index`, or -1 right after a run
  // was written; escapes are written one at a time.
  let mut lit_start : Int32 = -1
  let mut next_index : Int32 = 0
  // Why: a search for `close` that failed cannot succeed from a later start,
  // so remembering the earliest failure keeps a run of unterminated `${a:`
  // linear instead of quadratic.
  let mut close_missing_from : Int32 = -1
  let size = template_text.length()
  let mut index : Int32 = 0
  while index < size {
    let c = template_text[index]
    // 1: an escaped `open`, 2: an escaped backslash.
    let escape = if c == '\\' {
      if template_text[index + 1:].has_prefix(open_view) {
        1
      } else if index + 1 < size && template_text[index + 1] == '\\' {
        2
      } else {
        0
      }
    } else {
      0
    }
    // Where a placeholder starting here ends, with its key and spec.
    let mut placeholder_end : Int32 = -1
    let mut kind : TemplateSegmentKind = Next
    let mut key_start : Int32 = -1
    let mut key_end : Int32 = -1
    let mut position : Int32 = 0
    let mut spec_start : Int32 = -1
    if escape == 0 && template_text[index:].has_prefix(open_view) {
      key_start = index + open.length()
      key_end = key_start
      if key_end < size && st_is_name_start(template_text[key_end]) {
        kind = Name
        while key_end < size && st_is_name_char(template_text[key_end]) {
          key_end += 1
        }
      } else if key_end < size && st_is_digit(template_text[key_end]) {
        kind = Position
        while key_end < size && st_is_digit(template_text[key_end]) {
          // An index this large is past every argument list.
          if position < 100000000 {
            position = position * 10 + (template_text[key_end].to_int() - 48)
          }
          key_end += 1
        }
      }
      let mut close_start : Int32 = -1
      if template_text[key_end:].has_prefix(close_view) {
        close_start = key_end
      } else if key_end < size && template_text[key_end] == ':' {
        spec_start = key_end + 1
        if close_missing_from < 0 || spec_start < close_missing_from {
          match template_text[spec_start:].find(close_view) {
            Some(found) => close_start = spec_start + found
            None => close_missing_from = spec_start
          }
        }
      }
      if close_start >= 0 {
        placeholder_end = close_start + close.length()
      }
    }
    // An escape or placeholder ends the unchanged run that precedes it.
    let literal_end = if escape != 0 || placeholder_end >= 0 {
      index
    } else {
      -1
    }
    if literal_end >= 0 && lit_start >= 0 {
      literal.write_stringview(template_text[lit_start:literal_end])
      lit_start = -1
      has_literal = true
    }
    if escape == 1 {
      literal.write_string(open)
      has_literal = true
      index += 1 + open.length()
      continue
    }
    if escape == 2 {
      literal.write_char('\\')
      has_literal = true
      index += 2
      continue
    }
    if placeholder_end >= 0 {
      if segments.length() >= MAX_TEMPLATE_SEGMENTS {
        // Past the limit the rest of the template is written as it reads.
        literal.write_stringview(template_text[index:])
        has_literal = true
        break
      }
      if has_literal {
        segments.push({
          kind: Literal,
          text: literal.to_string(),
          index: 0,
          spec: "",
        })
        literal.reset()
        has_literal = false
      }
      let (name, arg_index) = match kind {
        Name => (template_text[key_start:key_end].to_owned(), 0)
        Position => ("", position)
        // Only empty keys count towards the arguments in order.
        Next => {
          let current = next_index
          next_index += 1
          ("", current)
        }
        Literal => ("", 0)
      }
      segments.push({
        kind,
        text: name,
        index: arg_index,
        spec: if spec_start >= 0 {
          template_text[spec_start:placeholder_end - close.length()].to_owned()
        } else {
          ""
        },
      })
      index = placeholder_end
      continue
    }
    if lit_start < 0 {
      lit_start = index
    }
    index += 1
  }
  if lit_start >= 0 {
    literal.write_stringview(template_text[lit_start:index])
    has_literal = true
  }
  if has_literal {
    segments.push({
      kind: Literal,
      text: literal.to_string(),
      index: 0,
      spec: "",
    })
  }
  segments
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
  if !scope.spend(CONVERTER_BIND_COST) {
    return None
  }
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
  if !scope.enter(conv_id) {
    return Text(template_text)
  }
  let mut open = tpl.open_delimiter
  let mut close = tpl.close_delimiter
  let arg_count = tpl.args.length()
  let names : Array[String] = Array::makei(arg_count, fn(i) { tpl.args[i].name })
  let numbers : Array[Double] = Array::makei(arg_count, fn(i) {
    tpl.args[i].number_val
  })
  let texts : Array[String] = Array::makei(arg_count, fn(i) {
    tpl.args[i].text_val
  })
  // Arguments are read on every convert.
  for slot, bind in binds {
    let value = eval_converter_bind(
      store, context, conv_id, slot, bind, depth, scope,
    )
    if bind.target < 0 {
      if bind.property == 485 {
        if value is Some(Text(s)) {
          open = s
        }
      } else if bind.property == 486 {
        if value is Some(Text(s)) {
          close = s
        }
      }
    } else if bind.target < arg_count {
      let arg = tpl.args[bind.target]
      if bind.property == 481 {
        if value is Some(Text(s)) {
          names[bind.target] = s
        }
      } else if arg.kind == 176 && bind.property == 483 {
        // Only a number source writes a number argument.
        if value is Some(Number(v)) {
          numbers[bind.target] = v
        }
      } else if arg.kind == 157 && bind.property == 482 {
        if value is Some(Text(s)) {
          texts[bind.target] = s
        }
      }
    }
  }
  let segments = parse_string_template(template_text, open, close)
  // A name resolves to the first argument with it; only templates that use
  // names pay for the table.
  let mut by_name : Map[String, Int32]? = None
  let out = StringBuilder()
  let mut out_len : Int32 = 0
  for seg in segments {
    if !scope.spend(1) {
      break
    }
    let arg = match seg.kind {
      Literal => -1
      Name => {
        if by_name is None {
          let table : Map[String, Int32] = Map([])
          for i in 0..<arg_count {
            if names[i] != "" && !table.contains(names[i]) {
              table[names[i]] = i
            }
          }
          by_name = Some(table)
        }
        match by_name {
          Some(table) => table.get(seg.text).unwrap_or(-1)
          None => -1
        }
      }
      Position | Next => seg.index
    }
    // A placeholder without an argument writes nothing, and a spec only
    // formats a number.
    let piece = if arg >= 0 && arg < arg_count {
      if tpl.args[arg].kind == 176 {
        format_template_number(numbers[arg], seg.spec)
      } else {
        texts[arg]
      }
    } else if seg.kind is Literal {
      seg.text
    } else {
      ""
    }
    if piece.length() == 0 {
      continue
    }
    let written = write_template_piece(
      out,
      piece,
      MAX_TEMPLATE_OUTPUT_LEN - out_len,
    )
    out_len += written
    if written < piece.length() {
      break
    }
  }
  scope.leave()
  Text(out.to_string())
}
