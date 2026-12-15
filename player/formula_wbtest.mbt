///|
fn fx_value(value : Double) -> FormulaToken {
  TokenValue(value)
}

///|
fn fx_op(operation : Int32) -> FormulaToken {
  TokenOperation(operation)
}

///|
fn fx_fn(function : Int32) -> FormulaToken {
  TokenFunction(function)
}

///|
/// A call of `function`: the function, its `arguments`, then the close.
fn fx_call(
  function : Int32,
  arguments : Array[FormulaToken],
) -> Array[FormulaToken] {
  [fx_fn(function), ..arguments, TokenClose]
}

///|
/// The compiled program of `tokens`, one step per name.
fn fx_program(tokens : Array[FormulaToken]) -> String {
  let out = StringBuilder()
  for op in compile_formula(tokens).ops {
    match op {
      FormulaInput => out.write_string("in ")
      FormulaValue(index) => {
        out.write_char('v')
        out.write_string(index.to_string())
        out.write_char(' ')
      }
      FormulaOperation(operation) => {
        out.write_string("op")
        out.write_string(operation.to_string())
        out.write_char(' ')
      }
      FormulaFunction(function, arguments) => {
        out.write_string("fn")
        out.write_string(function.to_string())
        out.write_char(':')
        out.write_string(arguments.to_string())
        out.write_char(' ')
      }
    }
  }
  out.to_string()
}

///|
/// `tokens` run on `input` by a chain that keeps no evaluation state.
fn fx_run(tokens : Array[FormulaToken], input : Double) -> Double raise {
  let formula = compile_formula(tokens)
  assert_false(formula.unsupported)
  eval_formula(formula, formula.values, input, None)
}

///|
/// `actual` equals a value the pinned runtime printed for the same formula.
fn fx_near(actual : Double, expected : Double) -> Unit raise {
  assert_true(
    (actual - expected).abs() <= 1.0e-6 * expected.abs().max(1.0),
    msg=actual.to_string() + " != " + expected.to_string(),
  )
}

///|
// Mirrors upstream "formula applies operator precedence and parentheses".
test "formula tokens compile with upstream precedence and parentheses" {
  // 1 + input * 2
  assert_eq(
    fx_program([fx_value(1.0), fx_op(0), TokenInput, fx_op(2), fx_value(2.0)]),
    "v0 in v1 op2 op0 ",
  )
  // (1 + input) * 2
  assert_eq(
    fx_program([
      TokenOpen,
      fx_value(1.0),
      fx_op(0),
      TokenInput,
      TokenClose,
      fx_op(2),
      fx_value(2.0),
    ]),
    "v0 in op0 v1 op2 ",
  )
  // Subtraction and division bind from the left.
  assert_eq(
    fx_program([TokenInput, fx_op(1), fx_value(2.0), fx_op(1), fx_value(3.0)]),
    "in v0 op1 v1 op1 ",
  )
  assert_eq(
    fx_program([TokenInput, fx_op(3), fx_value(2.0), fx_op(2), fx_value(-1.0)]),
    "in v0 op3 v1 op2 ",
  )
  // Modulo ranks below the other operations, so it applies after them.
  assert_eq(fx_program([TokenInput, fx_op(4), fx_value(3.0)]), "in v0 op4 ")
  assert_eq(
    fx_program([TokenInput, fx_op(4), fx_value(2.0), fx_op(2), fx_value(3.0)]),
    "in v0 v1 op2 op4 ",
  )
  assert_eq(
    fx_program([TokenInput, fx_op(2), fx_value(2.0), fx_op(4), fx_value(3.0)]),
    "in v0 op2 v1 op4 ",
  )
  assert_eq(fx_program([fx_value(23.0)]), "v0 ")
  assert_eq(fx_program([]), "")
}

///|
// Mirrors upstream "formula passes every argument to a function in order".
test "a function keeps its argument count and position in the program" {
  // min(max(input, 2), 10) + round(2.6)
  assert_eq(
    fx_program([
      fx_fn(0),
      fx_fn(1),
      TokenInput,
      TokenSeparator,
      fx_value(2.0),
      TokenClose,
      TokenSeparator,
      fx_value(10.0),
      TokenClose,
      fx_op(0),
      fx_fn(2),
      fx_value(2.6),
      TokenClose,
    ]),
    "in v0 fn1:2 v1 fn0:2 v2 fn2:1 op0 ",
  )
  // max(input, 2, 5) * 3 - 1
  assert_eq(
    fx_program([
      fx_fn(1),
      TokenInput,
      TokenSeparator,
      fx_value(2.0),
      TokenSeparator,
      fx_value(5.0),
      TokenClose,
      fx_op(2),
      fx_value(3.0),
      fx_op(1),
      fx_value(1.0),
    ]),
    "in v0 v1 fn1:3 v2 op2 v3 op1 ",
  )
  // A call without arguments.
  assert_eq(fx_program(fx_call(2, [])), "fn2:0 ")

  // A parenthesis or function that is never closed keeps what it grouped.
  assert_eq(
    fx_program([fx_fn(1), TokenInput, TokenSeparator, fx_value(2.0)]),
    "in v0 fn1:2 ",
  )
  assert_eq(
    fx_program([TokenOpen, TokenInput, fx_op(0), fx_value(2.0)]),
    "in v0 op0 ",
  )
  // An unmatched closing parenthesis adds nothing.
  assert_eq(fx_program([TokenInput, TokenClose]), "in ")
  // A separator outside any call adds nothing.
  assert_eq(fx_program([TokenInput, TokenSeparator, fx_value(1.0)]), "in v0 ")
}

///|
// Mirrors upstream "formula evaluations don't leak into each other" and the
// values the pinned runtime printed for the same formulas.
test "formula evaluation matches the pinned runtime in 32-bit floats" {
  let plus_times = [
    fx_value(1.0),
    fx_op(0),
    TokenInput,
    fx_op(2),
    fx_value(2.0),
  ]
  let grouped = [
    TokenOpen,
    fx_value(1.0),
    fx_op(0),
    TokenInput,
    TokenClose,
    fx_op(2),
    fx_value(2.0),
  ]
  let most = [
    fx_fn(1),
    TokenInput,
    TokenSeparator,
    fx_value(2.0),
    TokenSeparator,
    fx_value(5.0),
    TokenClose,
    fx_op(2),
    fx_value(3.0),
    fx_op(1),
    fx_value(1.0),
  ]
  let nested = [
    fx_fn(0),
    fx_fn(1),
    TokenInput,
    TokenSeparator,
    fx_value(2.0),
    TokenClose,
    TokenSeparator,
    fx_value(10.0),
    TokenClose,
    fx_op(0),
    fx_fn(2),
    fx_value(2.6),
    TokenClose,
  ]
  assert_eq(fx_run(plus_times, 3.0), 7.0)
  assert_eq(fx_run(plus_times, -1.0), -1.0)
  assert_eq(fx_run(grouped, 3.0), 8.0)
  assert_eq(fx_run(most, 4.0), 14.0)
  assert_eq(fx_run(most, 7.0), 20.0)
  assert_eq(
    fx_run(fx_call(6, [TokenInput, TokenSeparator, fx_value(2.0)]), 3.0),
    9.0,
  )

  // Every evaluation starts from an empty stack.
  for _ in 0..<3 {
    assert_eq(fx_run(nested, 0.0), 5.0)
    assert_eq(fx_run(nested, 50.0), 13.0)
    assert_eq(fx_run(nested, 4.5), 7.5)
    assert_eq(fx_run(most, 4.0), 14.0)
  }

  assert_eq(fx_run(plus_times, -12.25), -23.5)
  assert_eq(fx_run(grouped, -12.25), -22.5)
  assert_eq(
    fx_run(
      [TokenInput, fx_op(1), fx_value(2.0), fx_op(1), fx_value(3.0)],
      -12.25,
    ),
    -17.25,
  )
  assert_eq(
    fx_run(
      [TokenInput, fx_op(3), fx_value(2.0), fx_op(2), fx_value(-1.0)],
      -12.25,
    ),
    6.125,
  )
  // Modulo of a negative input stays positive.
  assert_eq(fx_run([TokenInput, fx_op(4), fx_value(3.0)], -12.25), 2.75)
  assert_eq(fx_run([TokenInput, fx_op(4), fx_value(-3.0)], -12.25), 2.75)
  assert_eq(fx_run([fx_value(23.0)], 4.0), 23.0)
}

///|
test "formula functions read their arguments in order and skip extra ones" {
  // input + 13, then a second argument the functions of one value ignore.
  let shifted = [
    TokenInput,
    fx_op(0),
    fx_value(13.0),
    TokenSeparator,
    fx_value(2.0),
  ]
  let tenths = [
    TokenInput,
    fx_op(3),
    fx_value(10.0),
    TokenSeparator,
    fx_value(2.0),
  ]
  fx_near(fx_run(fx_call(5, shifted), 4.0), 4.1231055)
  fx_near(fx_run(fx_call(7, tenths), 4.0), 1.4918247)
  fx_near(fx_run(fx_call(8, shifted), 4.0), 2.8332133)
  let itself = [TokenInput]
  fx_near(fx_run(fx_call(9, itself), 4.0), -0.65364361)
  fx_near(fx_run(fx_call(10, itself), 4.0), -0.7568025)
  fx_near(fx_run(fx_call(11, itself), 4.0), 1.1578213)
  fx_near(
    fx_run(fx_call(12, [TokenInput, fx_op(3), fx_value(200.0)]), 4.0),
    1.550795,
  )
  fx_near(
    fx_run(fx_call(13, [TokenInput, fx_op(3), fx_value(200.0)]), 4.0),
    0.020001333,
  )
  fx_near(fx_run(fx_call(14, itself), 4.0), 1.3258177)

  let twice = [TokenSeparator, fx_value(2.0)]
  assert_eq(fx_run(fx_call(0, [TokenInput, ..twice]), 19.25), 2.0)
  assert_eq(fx_run(fx_call(0, [TokenInput, ..twice]), -3.0), -3.0)
  assert_eq(fx_run(fx_call(1, [TokenInput, ..twice]), 0.25), 2.0)
  assert_eq(fx_run(fx_call(1, [TokenInput, ..twice]), 19.25), 19.25)
  assert_eq(fx_run(fx_call(2, itself), -12.25), -12.0)
  assert_eq(fx_run(fx_call(3, itself), -0.25), 0.0)
  assert_eq(fx_run(fx_call(3, itself), 0.25), 1.0)
  assert_eq(fx_run(fx_call(4, itself), -0.25), -1.0)
  assert_eq(fx_run(fx_call(4, itself), 19.25), 19.0)

  // Two values: the first is the base, or the angle's y, the second the
  // exponent, or x. With one value left both answer 0.
  assert_eq(fx_run(fx_call(6, [TokenInput, ..twice]), -12.25), 150.0625)
  fx_near(fx_run(fx_call(15, [TokenInput, ..twice]), 4.0), 1.1071488)
  assert_eq(fx_run(fx_call(6, [fx_value(3.0)]), 9.0), 0.0)
  assert_eq(fx_run(fx_call(15, [fx_value(3.0)]), 9.0), 0.0)
  // No value at all: a function directly followed by its close.
  assert_eq(fx_run(fx_call(1, []), 4.0), 0.0)
  assert_eq(fx_run(fx_call(0, []), 4.0), 0.0)
  // A call takes only as many values as it has arguments. What lies below
  // them, and the 0 of a call without arguments, is left for what follows.
  assert_eq(
    fx_run(
      [
        fx_value(5.0),
        fx_fn(1),
        TokenInput,
        TokenSeparator,
        fx_value(2.0),
        TokenClose,
        fx_op(0),
      ],
      4.0,
    ),
    9.0,
  )
  assert_eq(fx_run([fx_value(5.0), fx_fn(1), TokenClose, fx_op(0)], 100.0), 5.0)
  // A function type the runtime does not know answers 0.
  assert_eq(fx_run(fx_call(99, itself), 4.0), 0.0)
}

///|
// Mirrors upstream "an incomplete formula passes its input through".
test "an incomplete or malformed formula passes its input through" {
  for input in [6.0, -2.0, 0.0, 101.0] {
    // input + (the operation has a single operand)
    assert_eq(fx_run([TokenInput, fx_op(0)], input), input)
    // Nothing, or two operands without an operation between them.
    assert_eq(fx_run([], input), input)
    assert_eq(fx_run([TokenInput, TokenInput], input), input)
    assert_eq(fx_run([fx_op(2)], input), input)
    assert_eq(fx_run([TokenClose, fx_op(0), TokenClose], input), input)
    // An operation the runtime does not know answers 0, as the functions do.
    assert_eq(fx_run([TokenInput, fx_op(77), TokenInput], input), 0.0)
  }
  // One operation over three operands leaves two values.
  assert_eq(fx_run([TokenInput, TokenInput, TokenInput, fx_op(0)], 6.0), 6.0)
}

///|
test "formula results outside the float range stay numbers" {
  let over = [fx_value(3.0e38), fx_op(2), fx_value(10.0)]
  assert_true(fx_run(over, 0.0).is_inf())
  assert_true(fx_run([TokenInput, fx_op(3), fx_value(0.0)], 4.0).is_inf())
  assert_true(fx_run([TokenInput, fx_op(3), fx_value(0.0)], 0.0).is_nan())
  assert_true(fx_run([fx_value(0.0), fx_op(4), fx_value(0.0)], 4.0).is_nan())
  assert_true(fx_run(fx_call(5, [fx_value(-1.0)]), 4.0).is_nan())
  assert_true(fx_run(fx_call(8, [fx_value(-1.0)]), 4.0).is_nan())
}

///|
test "a formula that calls random is not supported" {
  assert_true(compile_formula(fx_call(16, [])).unsupported)
  assert_true(
    compile_formula(
      fx_call(1, [fx_fn(16), TokenClose, TokenSeparator, TokenInput]),
    ).unsupported,
  )
  assert_false(
    compile_formula(fx_call(15, [TokenInput, TokenSeparator, TokenInput])).unsupported,
  )
  assert_false(compile_formula([TokenInput, fx_op(99)]).unsupported)
}

///|
test "deep nesting and long formulas evaluate in bounded work" {
  // Each parenthesis only stacks an entry, so depth costs no recursion.
  let deep : Array[FormulaToken] = []
  for _ in 0..<20000 {
    deep.push(TokenOpen)
  }
  deep.push(TokenInput)
  for _ in 0..<20000 {
    deep.push(TokenClose)
  }
  assert_eq(fx_run(deep, 12.5), 12.5)

  // Each token is one step: a long sum costs what its length is.
  let sum : Array[FormulaToken] = [TokenInput]
  for _ in 0..<20000 {
    sum.push(fx_op(0))
    sum.push(TokenInput)
  }
  assert_eq(fx_run(sum, 0.25), 5000.25)

  // A function told about more arguments than the stack holds takes what
  // there is and does no further work.
  let many : Array[FormulaToken] = [fx_fn(1), TokenInput]
  for _ in 0..<20000 {
    many.push(TokenSeparator)
    many.push(fx_value(1.0))
  }
  many.push(TokenClose)
  assert_eq(fx_run(many, 4.0), 4.0)
}

///|
/// A view model with the numbers `value` and `a`, starting at 4 and 3.
fn fx_model() -> Array[@rive.RivObject] {
  [
    rig_obj(435, [(557, @rive.Text("VM"))]),
    rig_obj(431, [(557, @rive.Text("value"))]),
    rig_obj(431, [(557, @rive.Text("a"))]),
    rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(0U))]),
    rig_obj(442, [
      (5, @rive.Uint(0U)),
      (554, @rive.Uint(0U)),
      (575, @rive.Float32(4.0)),
    ]),
    rig_obj(442, [
      (5, @rive.Uint(0U)),
      (554, @rive.Uint(1U)),
      (575, @rive.Float32(3.0)),
    ]),
  ]
}

///|
/// `input + a`: the value token writes no value, so it is 1 until the bind
/// written after it replaces it with `a`. `after` follows the value token.
fn fx_bound_formula(
  after~ : Array[@rive.RivObject] = [fx_bind_a()],
) -> VmCatalog {
  extract_vm_catalog(
    [
      rig_obj(536, []),
      rig_obj(545, []),
      rig_obj(541, []),
      rig_obj(543, []),
      ..after,
      ..fx_model(),
    ],
  )
}

///|
fn fx_bind_a() -> @rive.RivObject {
  rig_obj(447, [(586, @rive.Uint(777U)), (588, @rive.Blob(b"\x00\x01"))])
}

///|
// Mirrors how data_binding_test.riv is written: a value token without a
// value, and a bind record that belongs to the token before it.
test "a formula reads its tokens and their binds from the records after it" {
  let catalog = fx_bound_formula()
  let formula = catalog.converters[0].formula.unwrap()
  assert_eq(formula.values, [1.0])
  assert_eq(formula.ops.length(), 3)
  assert_true(formula.ops[0] is FormulaInput)
  assert_true(formula.ops[1] is FormulaValue(0))
  assert_true(formula.ops[2] is FormulaOperation(0))
  let bind = catalog.converters[0].binds[0]
  assert_eq(bind.target, 0)
  assert_eq(bind.property, 777)
  assert_eq(bind.source_path, [0, 1])
  let store = VmStore::new(catalog)
  let context : Array[Int32] = [store.instantiate_default(0)]
  match apply_converter(store, context, 0, Number(4.0), 0, 0) {
    Number(result) => assert_eq(result, 7.0)
    _ => fail("the bound formula did not answer a number")
  }

  // A bind written after another token than a value is not on a value, so
  // it writes nothing the formula reads. The operation has one value left,
  // which leaves the input plus the 1 of the first token.
  let detached = fx_bound_formula(after=[rig_obj(541, []), fx_bind_a()])
  assert_eq(detached.converters[0].binds.length(), 1)
  assert_eq(detached.converters[0].binds[0].target, -1)
  let detached_store = VmStore::new(detached)
  let detached_context : Array[Int32] = [detached_store.instantiate_default(0)]
  match
    apply_converter(detached_store, detached_context, 0, Number(4.0), 0, 0) {
    Number(result) => assert_eq(result, 5.0)
    _ => fail("the formula did not answer a number")
  }
}

///|
test "a formula, a group and a converter with a bind keep evaluation state" {
  // 0: the formula. 1: a group over it and an interpolator. 2: the
  // interpolator, which calls no other converter.
  let grouped = extract_vm_catalog(
    [
      rig_obj(536, []),
      rig_obj(545, []),
      rig_obj(499, []),
      rig_obj(498, [(679, @rive.Uint(0U))]),
      rig_obj(498, [(679, @rive.Uint(2U))]),
      rig_obj(534, []),
      ..fx_model(),
    ],
  )
  assert_true(grouped.converters[0].needs_scope)
  assert_true(grouped.converters[1].needs_scope)
  assert_false(grouped.converters[0].chain_unsupported)
  assert_false(grouped.converters[1].chain_unsupported)
  assert_false(grouped.converters[2].needs_scope)
  // The interpolator is supported now, so the group over it is a sound chain.
  assert_true(grouped.converters[2].reaches_ease)
  assert_true(grouped.converters[1].reaches_ease)
  // An operation on its own reaches nothing that calls another converter.
  let plain = extract_vm_catalog([rig_obj(500, []), ..fx_model()])
  assert_false(plain.converters[0].needs_scope)
  assert_false(plain.converters[0].chain_unsupported)
}
