///|
fn to_number(input : DataVal) -> Double raise {
  let store = VmStore::new(extract_vm_catalog([rig_obj(617, [])]))
  match apply_converter(store, [], 0, input, 0, 0) {
    Number(v) => v
    _ => fail("expected a numeric result")
  }
}

///|
test "numeric conversion reads signed color bits and unsigned enum indices" {
  assert_eq(to_number(Color(0xFF1D1D1DU)), -14869219.0)
  assert_eq(to_number(Color(0xFF8040FFU)), -8371969.0)
  assert_eq(to_number(Color(1009000514U)), 1009000512.0)
  assert_eq(to_number(Color(958472515U)), 958472512.0)
  assert_eq(to_number(Color(0x7FFFFFFFU)), 2147483648.0)
  assert_eq(to_number(Color(0x80000000U)), -2147483648.0)
  assert_eq(to_number(Color(0U)), 0.0)
  assert_eq(to_number(EnumVal(2, 0)), 2.0)
  assert_eq(to_number(EnumVal(-1, 0)), 4294967296.0)
  assert_eq(to_number(Number(2.5)), 2.5)
  assert_eq(to_number(Number(-100.0)), -100.0)
  assert_eq(to_number(Number(2147483647.0)), 2147483648.0)
  assert_eq(to_number(UintVal(3U)), 3.0)
  assert_eq(to_number(UintVal(0xFFFF_FFFFU)), 4294967296.0)
  assert_eq(to_number(Boolean(true)), 1.0)
  assert_eq(to_number(Boolean(false)), 0.0)
}

///|
test "numeric conversion reads the longest decimal prefix" {
  let cases : Array[(String, Double)] = [
    ("123", 123.0),
    ("1a1a", 1.0),
    (" \t\n-42rest", -42.0),
    ("+7", 7.0),
    ("3.5", 3.5),
    (".5", 0.5),
    ("5.", 5.0),
    ("1e3", 1000.0),
    ("2.5E-2", 0.025),
    ("-1.5e+2", -150.0),
    ("-.75", -0.75),
    ("+.25e+1", 2.5),
    ("+1.e3", 1000.0),
    // A sign or an exponent that leads nowhere ends the number.
    ("1e", 1.0),
    ("1e+", 1.0),
    ("1,5", 1.0),
    ("2147483647", 2147483647.0),
    ("-2147483648", -2147483648.0),
    ("4294967295", 4294967295.0),
  ]
  for (text, expected) in cases {
    assert_eq(
      to_number(Text(text)),
      Float::from_double(expected).to_double(),
      msg=text,
    )
  }
}

///|
test "malformed prefixes, overflow and unsupported values yield zero" {
  for
    text in [
      "",
      " ",
      "a1a1",
      "-",
      ".",
      "--1",
      "0x1A",
      "inf",
      "-inf",
      "nan",
      "1e39",
      "1e400",
      "1" + "0".repeat(200000),
      "0." + "0".repeat(200000) + "1",
      "9".repeat(200000),
    ] {
    let value = to_number(Text(text))
    assert_true(value.is_finite())
    assert_eq(value, 0.0)
  }
  let zero = 0.0
  for
    input in [
      Trigger(1U),
      VmRef(1),
      ListVal(0, 0),
      Empty,
      Number(1.0 / zero),
      Number(0.0 / zero),
    ] {
    assert_eq(to_number(input), 0.0)
  }
}
