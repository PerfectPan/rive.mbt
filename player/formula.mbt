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
/// Operations a formula has not emitted yet, innermost last. An entry is an
/// open parenthesis (0), an arithmetic operation (1) or a function (2).
priv struct FormulaPending {
  kind : Array[Int32]
  value : Array[Int32]
  /// Arguments seen so far; only a function's is used.
  args : Array[Int32]
}

///|
/// `DataConverterFormula::getPrecedence`. Only a function and an operation
/// are compared: a parenthesis and a function rank 1, add and subtract 2,
/// multiply and divide 3, and any other operation 0.
fn formula_precedence(kind : Int32, value : Int32) -> Int32 {
  if kind != 1 {
    1
  } else {
    match value {
      0 | 1 => 2
      2 | 3 => 3
      _ => 0
    }
  }
}

///|
fn FormulaPending::length(self : FormulaPending) -> Int32 {
  self.kind.length()
}

///|
fn FormulaPending::top(self : FormulaPending) -> Int32 {
  self.kind[self.kind.length() - 1]
}

///|
fn FormulaPending::push(
  self : FormulaPending,
  kind : Int32,
  value : Int32,
  args : Int32,
) -> Unit {
  self.kind.push(kind)
  self.value.push(value)
  self.args.push(args)
}

///|
/// Remove the innermost entry. An open parenthesis only grouped what it held,
/// so it is dropped.
fn FormulaPending::pop(self : FormulaPending) -> FormulaOp? {
  let kind = self.kind.pop()
  let value = self.value.pop()
  let args = self.args.pop()
  match (kind, value, args) {
    (Some(1), Some(operation), _) => Some(FormulaOperation(operation))
    (Some(2), Some(function), Some(count)) =>
      Some(FormulaFunction(function, count))
    _ => None
  }
}

///|
/// Turn a formula's tokens into the program upstream builds once at import
/// (`calculateFormula`): operands and operations in evaluation order, each
/// operation after the operands it needs. A parenthesis or function that is
/// never closed, an extra closing one and a call without arguments all leave
/// a program; evaluation decides what it is worth.
fn compile_formula(tokens : Array[FormulaToken]) -> FormulaDef {
  let ops : Array[FormulaOp] = []
  let values : Array[Double] = []
  let pending : FormulaPending = { kind: [], value: [], args: [], }
  let mut unsupported = false

  // Emit every operation waiting above the innermost parenthesis or function.
  fn flush() -> Unit {
    while pending.length() > 0 && pending.top() != 0 && pending.top() != 2 {
      match pending.pop() {
        Some(op) => ops.push(op)
        None => ()
      }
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
        let precedence = formula_precedence(1, operation)
        while pending.length() > 0 &&
              pending.top() != 0 &&
              formula_precedence(
                pending.top(),
                pending.value[pending.length() - 1],
              ) >=
              precedence {
          match pending.pop() {
            Some(op) => ops.push(op)
            None => ()
          }
        }
        pending.push(1, operation, 0)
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
        pending.push(2, function, arguments)
      }
      TokenOpen => pending.push(0, 0, 0)
      TokenClose => {
        flush()
        // Nothing is left for an unmatched closing parenthesis.
        match pending.pop() {
          Some(op) => ops.push(op)
          None => ()
        }
      }
      TokenSeparator =>
        if pending.length() > 0 {
          // Another argument for the innermost function.
          let mut at = pending.length() - 1
          while at >= 0 {
            if pending.kind[at] != 1 {
              pending.args[at] += 1
              break
            }
            if at == 0 {
              break
            }
            at -= 1
          }
          flush()
        }
    }
  }
  while pending.length() > 0 {
    match pending.pop() {
      Some(op) => ops.push(op)
      None => ()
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
  let available = if arguments < 0 {
    0
  } else if arguments < stack.length() {
    arguments
  } else {
    stack.length()
  }
  let base = stack.length() - available
  let first = if available > 0 { stack[base] } else { 0.0 }
  let second = if available > 1 { stack[base + 1] } else { 0.0 }
  let result : Float = match function {
    0 => {
      let mut lowest = first
      for i in (base + 1)..<stack.length() {
        if stack[i] < lowest {
          lowest = stack[i]
        }
      }
      if available > 0 {
        lowest
      } else {
        0.0
      }
    }
    1 => {
      let mut highest = first
      for i in (base + 1)..<stack.length() {
        if stack[i] > highest {
          highest = stack[i]
        }
      }
      if available > 0 {
        highest
      } else {
        0.0
      }
    }
    2 => if available > 0 { first.round() } else { 0.0 }
    3 => if available > 0 { first.ceil() } else { 0.0 }
    4 => if available > 0 { first.floor() } else { 0.0 }
    5 => if available > 0 { first.sqrt() } else { 0.0 }
    6 => if available > 1 { @math.powf(first, second) } else { 0.0 }
    7 => if available > 0 { @math.expf(first) } else { 0.0 }
    8 => if available > 0 { @math.lnf(first) } else { 0.0 }
    9 => if available > 0 { @math.cosf(first) } else { 0.0 }
    10 => if available > 0 { @math.sinf(first) } else { 0.0 }
    11 => if available > 0 { @math.tanf(first) } else { 0.0 }
    12 => if available > 0 { @math.acosf(first) } else { 0.0 }
    13 => if available > 0 { @math.asinf(first) } else { 0.0 }
    14 => if available > 0 { @math.atanf(first) } else { 0.0 }
    15 => if available > 1 { @math.atan2f(first, second) } else { 0.0 }
    _ => 0.0
  }
  for _ in 0..<available {
    ignore(stack.pop())
  }
  result
}

///|
/// Run a compiled formula on `input` as upstream does, in 32-bit floats. The
/// result is the input unless exactly one value is left at the end, which is
/// how an empty or incomplete formula passes its input through. Each step is
/// charged to `scope` when the chain has one.
fn eval_formula(
  formula : FormulaDef,
  values : Array[Double],
  input : Double,
  scope : ConverterScope?,
) -> Double {
  let stack : Array[Float] = []
  let input_value = Float::from_double(input)
  for op in formula.ops {
    if scope is Some(sc) {
      if !sc.spend(1) {
        return input
      }
    }
    match op {
      FormulaInput => stack.push(input_value)
      FormulaValue(index) => stack.push(Float::from_double(values[index]))
      FormulaOperation(operation) =>
        if stack.length() > 1 {
          let right = stack.pop()
          let left = stack.pop()
          stack.push(
            formula_operation(left.unwrap(), right.unwrap(), operation),
          )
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
/// Run formula converter `conv` on `input`, in either direction: upstream
/// reverses a formula by running it again. A value token whose value is bound
/// reads that value first, on every evaluation. Any input but a number or a
/// symbol index answers 0.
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
  match scope {
    Some(sc) => if !sc.enter(conv_id) { return input }
    None => ()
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
