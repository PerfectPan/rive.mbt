///|
fn rm_store(
  flags~ : Int32 = 0,
  min_in~ : Double = 0.0,
  max_in~ : Double = 10.0,
  min_out~ : Double = 0.0,
  max_out~ : Double = 100.0,
  interpolation_type~ : Int32 = 1,
  interpolator_id~ : Int32 = -1,
  extras~ : Array[@rive.RivObject] = [],
) -> VmStore {
  let props : Map[Int32, @rive.RivValue] = Map([
    (713, @rive.Uint(interpolation_type.reinterpret_as_uint())),
    (715, @rive.Uint(flags.reinterpret_as_uint())),
    (716, @rive.Float32(min_in)),
    (717, @rive.Float32(max_in)),
    (718, @rive.Float32(min_out)),
    (719, @rive.Float32(max_out)),
  ])
  if interpolator_id >= 0 {
    props[714] = @rive.Uint(interpolator_id.reinterpret_as_uint())
  }
  let objects : Array[@rive.RivObject] = extras.copy()
  objects.push({ kind: 519, props, })
  VmStore::new(extract_vm_catalog(objects))
}

///|
fn rm_ease_in() -> @rive.RivObject {
  {
    kind: 28,
    props: Map([
      (63, @rive.Float32(0.42)),
      (64, @rive.Float32(0.0)),
      (65, @rive.Float32(1.0)),
      (66, @rive.Float32(1.0)),
    ]),
  }
}

///|
fn rm_eval(
  store : VmStore,
  input : DataVal,
  reverse~ : Bool = false,
) -> Double raise {
  let out = if reverse {
    reverse_converter(store, [], 0, input, 0, 0)
  } else {
    apply_converter(store, [], 0, input, 0, 0)
  }
  match out {
    Number(v) => v
    _ => fail("expected Number DataVal")
  }
}

///|
test "range mapper independent clamp lower and clamp upper" {
  let lower_only = rm_store(flags=1)
  assert_near(rm_eval(lower_only, Number(-5.0)), 0.0, 1.0e-9)
  assert_near(rm_eval(lower_only, Number(5.0)), 50.0, 1.0e-9)
  assert_near(rm_eval(lower_only, Number(15.0)), 150.0, 1.0e-9)

  let upper_only = rm_store(flags=2)
  assert_near(rm_eval(upper_only, Number(-5.0)), -50.0, 1.0e-9)
  assert_near(rm_eval(upper_only, Number(5.0)), 50.0, 1.0e-9)
  assert_near(rm_eval(upper_only, Number(15.0)), 100.0, 1.0e-9)

  let both = rm_store(flags=3)
  assert_near(rm_eval(both, Number(-5.0)), 0.0, 1.0e-9)
  assert_near(rm_eval(both, Number(15.0)), 100.0, 1.0e-9)
}

///|
test "range mapper modulo preserves endpoints and wraps raw value" {
  let non_multiple = rm_store(flags=4, min_in=3.0, max_in=13.0)
  assert_near(rm_eval(non_multiple, Number(3.0)), 0.0, 1.0e-9)
  assert_near(rm_eval(non_multiple, Number(13.0)), 100.0, 1.0e-9)
  assert_near(rm_eval(non_multiple, Number(18.0)), 80.0, 1.0e-9)
  assert_near(rm_eval(non_multiple, Number(-2.0)), 80.0, 1.0e-9)

  let clamp_low_mod = rm_store(flags=5, min_in=10.0, max_in=20.0)
  assert_near(rm_eval(clamp_low_mod, Number(5.0)), 0.0, 1.0e-9)
  assert_near(rm_eval(clamp_low_mod, Number(25.0)), 50.0, 1.0e-9)
}

///|
test "range mapper reverse flag and hold interpolation" {
  let rev = rm_store(flags=8)
  assert_near(rm_eval(rev, Number(0.0)), 100.0, 1.0e-9)
  assert_near(rm_eval(rev, Number(2.5)), 75.0, 1.0e-9)
  assert_near(rm_eval(rev, Number(10.0)), 0.0, 1.0e-9)

  let hold = rm_store(interpolation_type=0)
  assert_near(rm_eval(hold, Number(-1.0)), 0.0, 1.0e-9)
  assert_near(rm_eval(hold, Number(0.0)), 0.0, 1.0e-9)
  assert_near(rm_eval(hold, Number(0.01)), 100.0, 1.0e-9)
  assert_near(rm_eval(hold, Number(10.0)), 100.0, 1.0e-9)

  let hold_rev = rm_store(flags=8, interpolation_type=0)
  assert_near(rm_eval(hold_rev, Number(0.0)), 100.0, 1.0e-9)
  assert_near(rm_eval(hold_rev, Number(9.9)), 100.0, 1.0e-9)
  assert_near(rm_eval(hold_rev, Number(10.0)), 0.0, 1.0e-9)
}

///|
test "range mapper reverse conversion swaps ranges and applies flags" {
  let store = rm_store(
    flags=9,
    min_in=0.0,
    max_in=10.0,
    min_out=100.0,
    max_out=200.0,
  )
  assert_near(rm_eval(store, Number(50.0), reverse=true), 10.0, 1.0e-9)
  assert_near(rm_eval(store, Number(125.0), reverse=true), 7.5, 1.0e-9)
  assert_near(rm_eval(store, Number(250.0), reverse=true), -5.0, 1.0e-9)

  let hold = rm_store(
    interpolation_type=0,
    min_in=0.0,
    max_in=10.0,
    min_out=100.0,
    max_out=200.0,
  )
  assert_near(rm_eval(hold, Number(100.0), reverse=true), 0.0, 1.0e-9)
  assert_near(rm_eval(hold, Number(101.0), reverse=true), 10.0, 1.0e-9)
}

///|
test "range mapper file interpolator slots reserve scripted and ignore artboard curves" {
  let scripted : @rive.RivObject = { kind: 972, props: Map([]), }
  let artboard : @rive.RivObject = { kind: 1, props: Map([]), }

  // ScriptedInterpolator occupies slot 0; backboard CubicEase is at slot 1.
  let at_one = rm_store(interpolator_id=1, extras=[scripted, rm_ease_in()])
  let eased = rm_eval(at_one, Number(5.0))
  assert_true(eased > 0.0 && eased < 45.0)
  assert_near(rm_eval(at_one, Number(0.0)), 0.0, 1.0e-9)
  assert_near(rm_eval(at_one, Number(10.0)), 100.0, 1.0e-9)
  assert_near(rm_eval(at_one, Number(15.0)), 150.0, 1.0e-9)

  // Referencing the scripted slot falls back to linear without shifting slot 1.
  let at_scripted = rm_store(interpolator_id=0, extras=[scripted, rm_ease_in()])
  assert_near(rm_eval(at_scripted, Number(5.0)), 50.0, 1.0e-9)

  // Artboard-local interpolator must not enter the file-level table.
  let artboard_only = rm_store(interpolator_id=0, extras=[
    artboard,
    rm_ease_in(),
  ])
  assert_near(rm_eval(artboard_only, Number(5.0)), 50.0, 1.0e-9)
}

///|
test "range mapper degenerate intervals stay finite and non-number defaults to zero" {
  let zero_out = rm_store(min_out=42.0, max_out=42.0)
  assert_near(rm_eval(zero_out, Number(5.0)), 42.0, 1.0e-9)

  let zero_in = rm_store(min_in=5.0, max_in=5.0, min_out=10.0, max_out=20.0)
  let fwd = rm_eval(zero_in, Number(5.0))
  assert_true(fwd.is_finite())
  assert_near(fwd, 10.0, 1.0e-9)
  assert_near(rm_eval(zero_in, Number(15.0), reverse=true), 5.0, 1.0e-9)

  assert_near(rm_eval(zero_out, Text("abc")), 0.0, 1.0e-9)
  assert_near(rm_eval(zero_out, Text("abc"), reverse=true), 0.0, 1.0e-9)
}
