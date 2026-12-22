///|
/// Value converter `kind` gives `Number(50.0)` in the pass `is_main` selects,
/// for a bind with `flags`.
fn operation_converter_value(
  kind : Int32,
  flags : Int32,
  is_main : Bool,
) -> Double raise {
  let store = VmStore::new(extract_vm_catalog([{ kind, props: Map([]), }]))
  match convert_bind_val(store, [], 0, Number(50.0), flags, is_main~) {
    Number(v) => v
    _ => fail("expected Number DataVal")
  }
}

///|
test "multiply and divide converters pick the operation by bind flags in either pass" {
  for flags in [0, 1] {
    for kind in [514, 515] {
      // Why: upstream undoes the operation of a bind that writes to its source,
      // whichever way the pass runs.
      assert_near(
        operation_converter_value(kind, flags, true),
        operation_converter_value(kind, flags, false),
        1.0e-9,
      )
    }
  }
  assert_near(operation_converter_value(515, 0, false), 0.5, 1.0e-9)
  assert_near(operation_converter_value(515, 1, false), 5000.0, 1.0e-9)
  assert_near(
    operation_converter_value(514, 0, false),
    50.0 * @math.PI / 180.0,
    1.0e-9,
  )
  assert_near(
    operation_converter_value(514, 1, false),
    50.0 / (@math.PI / 180.0),
    1.0e-9,
  )
}
