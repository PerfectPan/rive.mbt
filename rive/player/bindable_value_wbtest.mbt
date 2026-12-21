///|
/// A store whose view model has the numbers `n` and `duration`, and four
/// interpolators: 0 eases over a quarter second, 1 over the value of
/// `duration`, 2 over the value of `duration` as a `Once` bind fixed it, and
/// 3 over that value as two binds read it, one `Once` and one live.
fn bindable_value_store() -> VmStore {
  let objects : Array[@rive.RivObject] = [
    { kind: 534, props: Map([(756, @rive.Float32(0.25))]), },
    { kind: 534, props: Map([(756, @rive.Float32(0.25))]), },
    {
      kind: 447,
      props: Map([(586, @rive.Uint(756U)), (588, @rive.Blob(b"\x00\x01"))]),
    },
    { kind: 534, props: Map([(756, @rive.Float32(0.25))]), },
    {
      kind: 447,
      props: Map([
        (586, @rive.Uint(756U)),
        (587, @rive.Uint(4U)),
        (588, @rive.Blob(b"\x00\x01")),
      ]),
    },
    { kind: 534, props: Map([(756, @rive.Float32(0.25))]), },
    {
      kind: 447,
      props: Map([
        (586, @rive.Uint(756U)),
        (587, @rive.Uint(4U)),
        (588, @rive.Blob(b"\x00\x01")),
      ]),
    },
    {
      kind: 447,
      props: Map([(586, @rive.Uint(756U)), (588, @rive.Blob(b"\x00\x01"))]),
    },
    { kind: 435, props: Map([(557, @rive.Text("Root"))]), },
    { kind: 431, props: Map([(557, @rive.Text("n"))]), },
    { kind: 431, props: Map([(557, @rive.Text("duration"))]), },
    {
      kind: 437,
      props: Map([(4, @rive.Text("First")), (566, @rive.Uint(0U))]),
    },
    {
      kind: 442,
      props: Map([(554, @rive.Uint(0U)), (575, @rive.Float32(10.0))]),
    },
    {
      kind: 442,
      props: Map([(554, @rive.Uint(1U)), (575, @rive.Float32(0.5))]),
    },
  ]
  VmStore::new(extract_vm_catalog(objects))
}

///|
/// A number bindable bound to `n` through converter `conv`. Its authored
/// value is one no cell of the store ever holds.
fn value_bindable(site : Int32, conv : Int32, flags : Int32) -> BindableSpec {
  {
    kind: 473,
    number: 7.0,
    text: "",
    boolean: false,
    color: 0xFF000000U,
    uint_val: 0U,
    to_target_path: [0, 0],
    to_target_conv: conv,
    to_target_flags: flags,
    to_source_path: [],
    to_source_conv: -1,
    to_source_flags: 0,
    site,
  }
}

///|
type BindableSites = Map[(Int32, Int32, Int32, Int32), EaseSite]

///|
/// Start a frame with time `dt` and sweep `bindables` once, as a state machine
/// instance does before its layers run.
fn sweep_bindables(
  store : VmStore,
  table : BindableSites,
  context : Array[Int32],
  bindables : Array[BindableSpec],
  dt : Double,
) -> Unit {
  store.ease_clock.begin(Some(dt), new_frame=true)
  ease_sweep(table, store, context, bindables)
}

///|
/// The value a blend state reads from `b` in the evaluation in progress.
fn driver_value(
  b : BindableSpec,
  store : VmStore,
  context : Array[Int32],
  table : BindableSites,
) -> Double {
  bindable_number(read_stored_bindable(b, store, context, Some(table)))
}

///|
/// The value a transition condition reads from `b` in the evaluation in
/// progress.
fn condition_value(
  b : BindableSpec,
  store : VmStore,
  context : Array[Int32],
  table : BindableSites,
) -> Double {
  match store.resolve_bind_path(context, b.to_target_path, b.to_target_flags) {
    None => -1.0
    Some((inst_id, prop_idx)) =>
      bindable_number(
        stored_bindable(
          b,
          store,
          context,
          table,
          inst_id,
          prop_idx,
          order=EASE_CONDITION,
        ).0,
      )
  }
}

///|
fn bindable_sites() -> BindableSites {
  Map([])
}

///|
test "a blend driver reads what its bind last wrote and a read repeats it" {
  let store = bindable_value_store()
  let inst = store.instantiate_default(0)
  let context = [inst]
  let table = bindable_sites()
  let driver = value_bindable(0, 0, 0)
  let bindables = [driver]
  // A read before any frame shows the cell and writes nothing.
  store.ease_clock.begin(None, new_frame=false)
  assert_eq(driver_value(driver, store, context, table), 10.0)
  assert_false(
    table.get(bindable_ease_key(0)).unwrap().bindable.unwrap().applied,
  )
  // The first frames with time take the value as it is.
  sweep_bindables(store, table, context, bindables, 1.0 / 60.0)
  assert_eq(driver_value(driver, store, context, table), 10.0)
  sweep_bindables(store, table, context, bindables, 1.0 / 60.0)
  assert_eq(driver_value(driver, store, context, table), 10.0)
  // Why: upstream's layers read the bindable before the frame advances its
  // binds, and the transition search after that advance reads it again.
  store.set_number(inst, "n", 100.0)
  sweep_bindables(store, table, context, bindables, 1.0 / 60.0)
  assert_eq(driver_value(driver, store, context, table), 10.0)
  assert_eq(condition_value(driver, store, context, table), 16.0)
  // However many times the frame is read again, it shows the same value...
  store.ease_clock.begin(None, new_frame=false)
  assert_eq(driver_value(driver, store, context, table), 10.0)
  assert_eq(driver_value(driver, store, context, table), 10.0)
  // ...and the next frame moves the tween by one step only.
  sweep_bindables(store, table, context, bindables, 1.0 / 60.0)
  assert_eq(driver_value(driver, store, context, table), 16.0)
  assert_eq(condition_value(driver, store, context, table), 22.0)
  // A zero-time pass, as the search after the advance, shows the stepped value.
  store.ease_clock.begin(Some(0.0), new_frame=false)
  assert_eq(
    bindable_number(
      read_stored_bindable(
        driver,
        store,
        context,
        Some(table),
        order=EASE_CONDITION,
      ),
    ),
    22.0,
  )
  store.ease_clock.begin(None, new_frame=false)
  assert_eq(driver_value(driver, store, context, table), 22.0)
  sweep_bindables(store, table, context, bindables, 1.0 / 60.0)
  assert_eq(driver_value(driver, store, context, table), 22.0)
  assert_near(condition_value(driver, store, context, table), 28.0, 1.0e-5)
}

///|
test "a tween that lands because its duration shrank writes nothing until the next change" {
  let store = bindable_value_store()
  let inst = store.instantiate_default(0)
  let context = [inst]
  let table = bindable_sites()
  let driver = value_bindable(0, 1, 0)
  let bindables = [driver]
  let frame = fn() {
    sweep_bindables(store, table, context, bindables, 1.0 / 60.0)
    driver_value(driver, store, context, table)
  }
  // Half a second covers a thirtieth of the way each frame.
  sweep_bindables(store, table, context, bindables, 1.0 / 60.0)
  sweep_bindables(store, table, context, bindables, 1.0 / 60.0)
  store.set_number(inst, "n", 100.0)
  assert_near(frame(), 10.0, 1.0e-6)
  for step in 1..<=9 {
    assert_near(frame(), 10.0 + 3.0 * step.to_double(), 1.0e-4)
  }
  // Why: `InterpolatorAdvancer::advance` marks its converter only when time
  // was left to cover, so a tween that lands in this step dirties no bind.
  store.set_number(inst, "duration", 0.1)
  assert_near(frame(), 40.0, 1.0e-4)
  assert_near(frame(), 40.0, 1.0e-4)
  assert_near(condition_value(driver, store, context, table), 40.0, 1.0e-4)
  assert_near(frame(), 40.0, 1.0e-4)
  // The landed value reaches the bindable with the next change of its source.
  store.set_number(inst, "n", 50.0)
  assert_near(frame(), 100.0, 1.0e-6)
  assert_near(frame(), 100.0 - 50.0 / 6.0, 1.0e-4)
}

///|
test "a Once bind takes its source once, until the bindable is bound anew" {
  let store = bindable_value_store()
  let inst = store.instantiate_default(0)
  let context = [inst]
  let table = bindable_sites()
  let driver = value_bindable(0, 0, 4)
  let bindables = [driver]
  // Why: upstream subscribes a `Once` bind to its source only while binding,
  // and a read changes no state. The first frame with time takes the value
  // as it is then.
  store.ease_clock.begin(None, new_frame=false)
  assert_eq(driver_value(driver, store, context, table), 10.0)
  store.set_number(inst, "n", 100.0)
  sweep_bindables(store, table, context, bindables, 1.0 / 60.0)
  sweep_bindables(store, table, context, bindables, 1.0 / 60.0)
  assert_eq(driver_value(driver, store, context, table), 100.0)
  store.set_number(inst, "n", 0.0)
  for _ in 0..<3 {
    sweep_bindables(store, table, context, bindables, 1.0 / 60.0)
    assert_eq(driver_value(driver, store, context, table), 100.0)
    assert_eq(condition_value(driver, store, context, table), 100.0)
  }
  // A path that resolves to nothing leaves the authored value and starts the
  // bind over when its cell resolves again.
  store.ease_clock.begin(None, new_frame=false)
  assert_eq(driver_value(driver, store, [], table), 7.0)
  sweep_bindables(store, table, context, bindables, 1.0 / 60.0)
  sweep_bindables(store, table, context, bindables, 1.0 / 60.0)
  assert_eq(driver_value(driver, store, context, table), 0.0)
  store.set_number(inst, "n", 60.0)
  sweep_bindables(store, table, context, bindables, 1.0 / 60.0)
  assert_eq(driver_value(driver, store, context, table), 0.0)
  // A rebind starts the instance's binds over, as on a new view model.
  let layer : Layer = { states: [], entry: -1, any: -1, durations: [], }
  let cursor = Cursor::new(layer, eases=table)
  store.set_number(inst, "n", 40.0)
  cursor.restart_eases()
  sweep_bindables(store, table, context, bindables, 1.0 / 60.0)
  assert_eq(driver_value(driver, store, context, table), 40.0)
  store.set_number(inst, "n", 90.0)
  sweep_bindables(store, table, context, bindables, 1.0 / 60.0)
  assert_eq(driver_value(driver, store, context, table), 40.0)
}

///|
test "a Once bind in a chain fixes its parameter for each bindable of an instance" {
  let store = bindable_value_store()
  let inst = store.instantiate_default(0)
  let context = [inst]
  let table = bindable_sites()
  let first = value_bindable(0, 2, 0)
  let second = value_bindable(1, 2, 0)
  // A read takes no capture: the parameter is taken by the first frame with
  // time that runs the chain.
  store.ease_clock.begin(None, new_frame=false)
  assert_eq(driver_value(second, store, context, table), 10.0)
  sweep_bindables(store, table, context, [first], 1.0 / 60.0)
  sweep_bindables(store, table, context, [first], 1.0 / 60.0)
  store.set_number(inst, "duration", 0.1)
  sweep_bindables(store, table, context, [first, second], 1.0 / 60.0)
  // `second` takes values as they are for its first two frames with time.
  sweep_bindables(store, table, context, [first, second], 1.0 / 60.0)
  // Why: each instance clones the bindable's bind with its converter, so two
  // that use one converter keep a capture of their own.
  store.set_number(inst, "n", 100.0)
  sweep_bindables(store, table, context, [first, second], 1.0 / 60.0)
  assert_near(driver_value(first, store, context, table), 10.0, 1.0e-6)
  assert_near(driver_value(second, store, context, table), 10.0, 1.0e-6)
  sweep_bindables(store, table, context, [first, second], 1.0 / 60.0)
  assert_near(driver_value(first, store, context, table), 13.0, 1.0e-4)
  assert_near(driver_value(second, store, context, table), 25.0, 1.0e-4)
  // Neither chain hears the parameter change again.
  store.set_number(inst, "duration", 2.0)
  sweep_bindables(store, table, context, [first, second], 1.0 / 60.0)
  assert_near(driver_value(first, store, context, table), 16.0, 1.0e-4)
  assert_near(driver_value(second, store, context, table), 40.0, 1.0e-4)
  // Another state machine instance of the same store keeps its own captures:
  // it takes the two seconds the parameter holds when it first runs.
  let other = bindable_sites()
  let both = fn() {
    store.ease_clock.begin(Some(1.0 / 60.0), new_frame=true)
    ease_sweep(other, store, context, [second])
    ease_sweep(table, store, context, [second])
  }
  both()
  both()
  // The same bindable and source ease at a tenth of a second in one instance
  // and sit at their first value in the other.
  assert_near(driver_value(second, store, context, table), 70.0, 1.0e-4)
  assert_near(driver_value(second, store, context, other), 100.0, 1.0e-6)
  store.set_number(inst, "n", 10.0)
  both()
  both()
  assert_near(
    driver_value(second, store, context, other),
    100.0 - 90.0 / 120.0,
    1.0e-4,
  )
  // A rebind captures what the parameter holds then.
  let layer : Layer = { states: [], entry: -1, any: -1, durations: [], }
  let cursor = Cursor::new(layer, eases=table)
  cursor.restart_eases()
  sweep_bindables(store, table, context, [first, second], 1.0 / 60.0)
  sweep_bindables(store, table, context, [first, second], 1.0 / 60.0)
  assert_near(driver_value(first, store, context, table), 10.0, 1.0e-6)
  store.set_number(inst, "n", 100.0)
  sweep_bindables(store, table, context, [first, second], 1.0 / 60.0)
  sweep_bindables(store, table, context, [first, second], 1.0 / 60.0)
  assert_near(driver_value(first, store, context, table), 10.75, 1.0e-4)
  assert_near(driver_value(second, store, context, table), 10.75, 1.0e-4)
}

///|
test "a Once bind takes its source again while a bound value of its chain changes or its tween is in flight" {
  let store = bindable_value_store()
  let inst = store.instantiate_default(0)
  let context = [inst]
  let table = bindable_sites()
  let driver = value_bindable(0, 1, 4)
  let bindables = [driver]
  let sweep = fn() {
    sweep_bindables(store, table, context, bindables, 1.0 / 60.0)
  }
  // Why: upstream subscribes a `Once` bind to its source only while binding,
  // yet its converter writes the bindable when a bind of the chain gets a new
  // value and after each advance with time still to cover. Both read the
  // source as it is then; an edit of the source alone reaches nothing. The
  // values are upstream's for this sequence, as a condition reads them.
  let edits = [
    (9, 10.0, 0.25),
    (10, 90.0, 0.25),
    (14, 90.0, 0.0),
    (19, 0.0, 0.0),
    (21, 0.0, 0.5),
    (23, 80.0, 0.5),
    (27, 10.0, 0.5),
    (32, 10.0, 0.125),
    (40, 90.0, 0.125),
    (48, 90.0, 0.5),
    (59, 90.0, 0.0),
  ]
  let expected = [
    10.0, 10.0, 90.0, 90.0, 87.0, 81.0, 73.0667, 33.3333, 10.0, 12.6667, 90.0,
  ]
  let mut frame = 0
  for i, (at, n, duration) in edits {
    while frame < at {
      sweep()
      frame += 1
    }
    store.set_number(inst, "n", n)
    store.set_number(inst, "duration", duration)
    sweep()
    frame += 1
    assert_near(
      condition_value(driver, store, context, table),
      expected[i],
      1.0e-3,
    )
    if at == 32 {
      // Why: the blend state reads the value from before the frame's advance.
      assert_near(driver_value(driver, store, context, table), 65.3511, 1.0e-3)
    }
  }
}

///|
test "a zero duration taken while a tween smooths ends the smoothing" {
  let store = bindable_value_store()
  let inst = store.instantiate_default(0)
  let context = [inst]
  let table = bindable_sites()
  let driver = value_bindable(0, 1, 0)
  let bindables = [driver]
  let sweep = fn() {
    sweep_bindables(store, table, context, bindables, 1.0 / 60.0)
  }
  sweep()
  sweep()
  store.set_number(inst, "n", 100.0)
  for _ in 0..<3 {
    sweep()
  }
  // A new target in flight starts a second tween that follows the first.
  store.set_number(inst, "n", 50.0)
  sweep()
  assert_near(driver_value(driver, store, context, table), 19.0, 1.0e-4)
  // Why: `InterpolatorAdvancer::resetToStart` also clears the smoothing. The
  // bind writes its input, and the advance that follows lands the first tween
  // at once, as its duration is zero. The next write shows that landed value.
  store.set_number(inst, "duration", 0.0)
  sweep()
  assert_near(driver_value(driver, store, context, table), 50.0, 1.0e-6)
  assert_near(condition_value(driver, store, context, table), 50.0, 1.0e-6)
  store.set_number(inst, "duration", 0.25)
  sweep()
  assert_near(driver_value(driver, store, context, table), 100.0, 1.0e-6)
  assert_near(
    condition_value(driver, store, context, table),
    100.0 - 50.0 / 15.0,
    1.0e-4,
  )
}

///|
test "a cell a Once bound parameter shares with a live one is still read" {
  let store = bindable_value_store()
  let inst = store.instantiate_default(0)
  let context = [inst]
  let table = bindable_sites()
  let driver = value_bindable(0, 3, 4)
  let bindables = [driver]
  for _ in 0..<2 {
    sweep_bindables(store, table, context, bindables, 1.0 / 60.0)
  }
  assert_eq(driver_value(driver, store, context, table), 10.0)
  // Why: only the `Once` bind stops reading the cell. The live one reads it
  // every time, so its change still applies a `Once` bind on the bindable.
  store.set_number(inst, "n", 100.0)
  store.set_number(inst, "duration", 0.0)
  sweep_bindables(store, table, context, bindables, 1.0 / 60.0)
  assert_eq(driver_value(driver, store, context, table), 100.0)
  assert_eq(condition_value(driver, store, context, table), 100.0)
}

///|
test "a Once bind whose chain has a Once bound parameter keeps its first value" {
  let store = bindable_value_store()
  let inst = store.instantiate_default(0)
  let context = [inst]
  let table = bindable_sites()
  let driver = value_bindable(0, 2, 4)
  let bindables = [driver]
  for _ in 0..<2 {
    sweep_bindables(store, table, context, bindables, 1.0 / 60.0)
  }
  assert_eq(driver_value(driver, store, context, table), 10.0)
  // Why: the parameter's cell is read by the bind that captured it and by
  // nothing else, so its change is not a new bound value of the chain.
  store.set_number(inst, "n", 100.0)
  store.set_number(inst, "duration", 0.05)
  for _ in 0..<30 {
    sweep_bindables(store, table, context, bindables, 1.0 / 60.0)
    assert_eq(driver_value(driver, store, context, table), 10.0)
    assert_eq(condition_value(driver, store, context, table), 10.0)
  }
}
