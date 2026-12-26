///|
/// Value converter `kind` gives `Number(50.0)` for a bind with `flags`, in the
/// pass `is_main` selects.
fn operation_converter_value(
  kind : Int32,
  flags : Int32,
  is_main : Bool,
) -> Double raise {
  let store = VmStore::new(extract_vm_catalog([{ kind, props: Map([]), }]))
  let source : BindSource = { converter_id: 0, flags, path: [], }
  match source.convert(store, [], Number(50.0), is_main~) {
    Number(v) => v
    _ => fail("expected Number DataVal")
  }
}

///|
test "multiply and divide converters pick the operation by bind flags in either pass" {
  let degree = @math.PI / 180.0
  let cases = [
    (514, 0, 50.0 * degree),
    (514, 1, 50.0 / degree),
    (515, 0, 0.5),
    (515, 1, 5000.0),
  ]
  for (kind, flags, expected) in cases {
    // Why: upstream undoes the operation of a bind that writes to its source,
    // whichever way the pass runs.
    for is_main in [true, false] {
      assert_near(
        operation_converter_value(kind, flags, is_main),
        expected,
        1.0e-9,
      )
    }
  }
}
