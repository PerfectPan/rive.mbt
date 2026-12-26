///|
/// A token of a `DataConverterFormula (536)` in the order the file writes it.
priv enum FormulaToken {
  TokenInput
  TokenValue(Double)
  TokenOperation(Int32)
  TokenFunction(Int32)
  TokenOpen
  TokenClose
  TokenSeparator
}

///|
/// One step of a compiled formula. A function takes as many values off the
/// stack as it was given arguments.
priv enum FormulaOp {
  FormulaInput
  FormulaValue(Int32)
  FormulaOperation(Int32)
  FormulaFunction(Int32, Int32)
}

///|
priv struct FormulaDef {
  ops : Array[FormulaOp]
  /// Authored value of each `FormulaValue` operand, in operand order.
  values : Array[Double]
  /// The formula calls `random`, whose values this player cannot reproduce.
  unsupported : Bool
}

///|
/// Upstream ranks functions above modulo and unknown operators.
fn FormulaOp::precedence(self : FormulaOp) -> Int32 {
  match self {
    FormulaOperation(0 | 1) => 2
    FormulaOperation(2 | 3) => 3
    FormulaOperation(_) => 0
    _ => 1
  }
}

///|
/// Turn a formula's tokens into the program upstream builds once at import
/// (`calculateFormula`): operands and operations in evaluation order. An
/// unbalanced parenthesis or call still leaves a program; evaluation decides
/// what it is worth.
fn compile_formula(tokens : Array[FormulaToken]) -> FormulaDef {
  let ops : Array[FormulaOp] = []
  let values : Array[Double] = []
  // None is a parenthesis. Functions hold their argument count until emitted.
  let pending : Array[FormulaOp?] = []
  let mut unsupported = false

  // A comma or a close stops at the nearest call. An incoming operator
  // instead emits everything above an open parenthesis of at least its rank.
  fn flush(rank : Int32?) -> Unit {
    while pending.last() is Some(Some(op)) {
      match rank {
        Some(minimum) => if op.precedence() < minimum { break }
        None => if op is FormulaFunction(_, _) { break }
      }
      ignore(pending.pop())
      ops.push(op)
    }
  }

  for index, token in tokens {
    match token {
      TokenInput => ops.push(FormulaInput)
      TokenValue(value) => {
        ops.push(FormulaValue(values.length()))
        values.push(value)
      }
      TokenOperation(operation) => {
        let op = FormulaOperation(operation)
        flush(Some(op.precedence()))
        pending.push(Some(op))
      }
      TokenFunction(function) => {
        if function == 16 {
          unsupported = true
        }
        // The token after the function tells whether it takes no arguments.
        let arguments = if tokens.get(index + 1) is Some(TokenClose) {
          0
        } else {
          1
        }
        pending.push(Some(FormulaFunction(function, arguments)))
      }
      TokenOpen => pending.push(None)
      TokenClose => {
        flush(None)
        if pending.pop() is Some(Some(op)) {
          ops.push(op)
        }
      }
      TokenSeparator => {
        flush(None)
        if pending.last() is Some(Some(FormulaFunction(id, n))) {
          pending[pending.length() - 1] = Some(FormulaFunction(id, n + 1))
        }
      }
    }
  }
  while pending.pop() is Some(entry) {
    if entry is Some(op) {
      ops.push(op)
    }
  }
  { ops, values, unsupported, }
}

///|
/// `DataConverterFormula::applyOperation`, on 32-bit floats. A modulo takes
/// the range as positive and answers in `[0, range)`.
fn formula_operation(left : Float, right : Float, operation : Int32) -> Float {
  match operation {
    0 => left + right
    1 => left - right
    2 => left * right
    3 => left / right
    4 => {
      let range = if right < 0.0 { -right } else { right }
      let remainder = left.mod(range)
      if remainder < 0.0 {
        remainder + range
      } else {
        remainder
      }
    }
    _ => 0.0
  }
}

///|
/// `DataConverterFormula::applyFunction`. It takes up to `arguments` values
/// off the top of `stack`: the call's first argument lies deepest of them,
/// the last one is on top. A function without the values it needs answers 0,
/// and one value is left for whatever called this one.
fn formula_call(
  stack : Array[Float],
  function : Int32,
  arguments : Int32,
) -> Float {
  let available = arguments.clamp(min=0, max=stack.length())
  let base = stack.length() - available
  guard available > 0 else { return 0.0 }
  let first = stack[base]
  let result : Float = match function {
    0 | 1 => {
      let mut extreme = first
      for i in (base + 1)..<stack.length() {
        if (function == 0 && stack[i] < extreme) ||
          (function == 1 && stack[i] > extreme) {
          extreme = stack[i]
        }
      }
      extreme
    }
    2 => first.round()
    3 => first.ceil()
    4 => first.floor()
    5 => first.sqrt()
    6 => if available > 1 { @math.powf(first, stack[base + 1]) } else { 0.0 }
    7 => @math.expf(first)
    8 => @math.lnf(first)
    9 => @math.cosf(first)
    10 => @math.sinf(first)
    11 => @math.tanf(first)
    12 => @math.acosf(first)
    13 => @math.asinf(first)
    14 => @math.atanf(first)
    15 => if available > 1 { @math.atan2f(first, stack[base + 1]) } else { 0.0 }
    _ => 0.0
  }
  stack.truncate(base)
  result
}

///|
/// Run a compiled formula on `input` as upstream does, in 32-bit floats. An
/// empty or incomplete formula leaves one value or none, passing its input
/// through unless exactly one value remains. Each step is charged to `scope`.
fn eval_formula(
  formula : FormulaDef,
  values : Array[Double],
  input : Double,
  scope : ConverterScope?,
) -> Double {
  let stack : Array[Float] = []
  let input_value = Float::from_double(input)
  for op in formula.ops {
    if scope is Some(sc) && !sc.spend(1) {
      return input
    }
    match op {
      FormulaInput => stack.push(input_value)
      FormulaValue(index) => stack.push(Float::from_double(values[index]))
      FormulaOperation(operation) =>
        if stack.length() > 1 {
          let right = stack.pop().unwrap()
          let left = stack.pop().unwrap()
          stack.push(formula_operation(left, right, operation))
        }
      FormulaFunction(function, arguments) =>
        stack.push(formula_call(stack, function, arguments))
    }
  }
  if stack.length() == 1 {
    stack[0].to_double()
  } else {
    input
  }
}

///|
/// Run formula converter `conv` on `input` in either direction by running the
/// formula again. A bound value token reads its value every evaluation. Any
/// input but a number or a symbol index answers 0.
fn eval_formula_converter(
  store : VmStore,
  context : Array[Int32],
  conv_id : Int32,
  conv : VmConverterDef,
  formula : FormulaDef,
  input : DataVal,
  depth : Int32,
  scope~ : ConverterScope?,
) -> DataVal {
  let input_number = match input {
    Number(v) => v
    UintVal(u) => Float::from_uint(u).to_double()
    _ => return Number(0.0)
  }
  let scope = converter_scope(conv, scope)
  if scope is Some(sc) && !sc.enter(conv_id) {
    return input
  }
  let values = if conv.binds.is_empty() {
    formula.values
  } else {
    let values = formula.values.copy()
    if scope is Some(sc) {
      for slot, bind in conv.binds {
        if bind.target >= 0 &&
          bind.target < values.length() &&
          bind.property == 777 {
          match
            eval_converter_bind(store, context, conv_id, slot, bind, depth, sc) {
            Some(Number(bound)) => values[bind.target] = bound
            _ => ()
          }
        }
      }
    }
    values
  }
  let result = eval_formula(formula, values, input_number, scope)
  if scope is Some(sc) {
    sc.leave()
  }
  Number(result)
}
