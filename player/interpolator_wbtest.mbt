///|
/// A store whose converter 0 is an interpolator of `duration` and whose
/// converter 1 is a group of the interpolator at `items`, each item naming
/// converter 0 again.
fn ease_test_store(duration : Double, items : Array[Int32]) -> VmStore {
  let objects : Array[@rive.RivObject] = [
    { kind: 534, props: Map([(756, @rive.Float32(duration))]), },
    { kind: 499, props: Map([]), },
  ]
  for _ in items {
    objects.push({ kind: 498, props: Map([(679, @rive.Uint(0U))]), })
  }
  VmStore::new(extract_vm_catalog(objects))
}

///|
fn ease_test_frame() -> Frame {
  {
    objects: [{ kind: 1, props: Map([]), }],
    children: [[]],
    pose: Map([]),
    text_overrides: Map([]),
    template_once: Map([]),
    styled_runs: Map([]),
    layout_sizes_box: false,
    fit_resizes_box: false,
    eases: Map([]),
    triggers: TriggerChanges::new(),
    constraints: [],
    bone_ids: [],
    has_solo: false,
  }
}

///|
fn ease_test_number(value : DataVal) -> Double raise {
  match value {
    Number(v) => v
    _ => fail("expected a number")
  }
}

///|
/// Evaluate board binding 0 through `conv` for one frame of `dt`, as
/// `apply_board_bindings` reads it with its input `value`.
fn ease_test_step(
  frame : Frame,
  store : VmStore,
  conv : Int32,
  value : DataVal,
  dt : Double,
) -> DataVal {
  store.ease_clock.begin(Some(dt), new_frame=true)
  let scope = bind_ease_scope(None, frame, store, conv, 0, (0, 0))
  apply_converter(store, [], conv, value, 0, 0, scope~)
}

///|
test "interpolator takes its first values as they are, then eases and lands" {
  let store = ease_test_store(0.5, [])
  let frame = ease_test_frame()
  let step = fn(v : Double, dt : Double) -> Double raise {
    ease_test_number(ease_test_step(frame, store, 0, Number(v), dt))
  }
  // The first frame takes the value as it is, and so does the next one with
  // time while the interpolator is still in its first run.
  assert_eq(step(10.0, 0.0), 10.0)
  assert_eq(step(80.0, 1.0 / 60.0), 80.0)
  // A new target shows from the frame after it is taken, then half a second
  // covers a thirtieth of the way each frame.
  assert_eq(step(10.0, 1.0 / 60.0), 80.0)
  assert_near(step(10.0, 1.0 / 60.0), 77.6666667, 1.0e-5)
  assert_near(step(10.0, 1.0 / 60.0), 75.3333333, 1.0e-5)
  for _ in 0..<28 {
    ignore(step(10.0, 1.0 / 60.0))
  }
  assert_near(step(10.0, 1.0 / 60.0), 10.0, 1.0e-6)
  // The same input taken again does not restart the tween.
  assert_eq(step(10.0, 1.0 / 60.0), 10.0)
}

///|
test "interpolator keeps its target frame and steps once per frame" {
  let store = ease_test_store(1.0, [])
  let frame = ease_test_frame()
  let step = fn(v : Double, dt : Double) -> Double raise {
    ease_test_number(ease_test_step(frame, store, 0, Number(v), dt))
  }
  let dt = 0.016
  // No time: the first value is taken as it is.
  assert_eq(step(250.0, 0.0), 250.0)
  assert_eq(step(250.0, dt), 250.0)
  // The frame that takes 500 still shows 250...
  assert_eq(step(500.0, dt), 250.0)
  // ...and the next one the first step of a one second tween.
  assert_near(step(500.0, dt), 254.0, 1.0e-4)
  // However many times the frame is read again, the tween moves no further.
  store.ease_clock.begin(Some(dt), new_frame=true)
  let scope = bind_ease_scope(None, frame, store, 0, 0, (0, 0))
  let once = apply_converter(store, [], 0, Number(500.0), 0, 0, scope~)
  assert_near(ease_test_number(once), 258.0, 1.0e-4)
  for _ in 0..<5 {
    assert_near(
      ease_test_number(
        apply_converter(store, [], 0, Number(500.0), 0, 0, scope~),
      ),
      258.0,
      1.0e-9,
    )
  }
  assert_near(step(500.0, dt), 262.0, 1.0e-4)
}

///|
test "interpolator smooths from an interrupted tween until it lands" {
  let store = ease_test_store(1.0, [])
  let frame = ease_test_frame()
  let step = fn(v : Double, dt : Double) -> Double raise {
    ease_test_number(ease_test_step(frame, store, 0, Number(v), dt))
  }
  ignore(step(250.0, 0.0))
  ignore(step(250.0, 0.016))
  ignore(step(250.0, 0.016))
  // A target taken with no time passing shows from the next frame.
  assert_eq(step(400.0, 0.0), 250.0)
  for _ in 0..<3 {
    ignore(step(400.0, 0.03))
  }
  // 250 eases toward 400; after four steps of 0.03 it is at 268.
  assert_near(step(400.0, 0.03), 268.0, 1.0e-4)
  // 20 is taken after that frame's advance: the old tween makes one more step.
  let taken = step(20.0, 0.03)
  assert_near(taken, 272.5, 1.0e-4)
  // The new tween starts from where the old one was, 272.5, and turns back.
  let next = step(20.0, 0.03)
  assert_true(next < taken && next > 20.0)
  assert_near(next, 264.925, 1.0e-3)
  for _ in 0..<80 {
    ignore(step(20.0, 0.03))
  }
  assert_near(step(20.0, 0.03), 20.0, 1.0e-6)
}

///|
test "interpolator with no duration takes the value at once" {
  let store = ease_test_store(0.0, [])
  let frame = ease_test_frame()
  let step = fn(v : Double) -> Double raise {
    ease_test_number(ease_test_step(frame, store, 0, Number(v), 1.0 / 60.0))
  }
  assert_eq(step(0.0), 0.0)
  assert_eq(step(200.0), 200.0)
  assert_eq(step(400.0), 400.0)
}

///|
test "interpolator colors round each channel in single precision" {
  let store = ease_test_store(1.0, [])
  let frame = ease_test_frame()
  let step = fn(v : UInt32, dt : Double) -> UInt32 {
    match ease_test_step(frame, store, 0, Color(v), dt) {
      Color(c) => c
      _ => 0U
    }
  }
  assert_eq(step(0xffff0000U, 0.0), 0xffff0000U)
  assert_eq(step(0xffff0000U, 1.0 / 60.0), 0xffff0000U)
  // The frame that takes green still shows red.
  assert_eq(step(0xff00ff00U, 1.0 / 60.0), 0xffff0000U)
  // A sixtieth: red 255 -> 251, green 0 -> 4.
  assert_eq(step(0xff00ff00U, 1.0 / 60.0), 0xfffb0400U)
  // Fifteen hundredths of 10 is one and a half; it rounds away from zero.
  assert_true(
    ease_mix(Color(0xff000000U), Color(0xff00000aU), 0.15) is Color(0xff000002U),
  )
  // A value that is neither a number nor a color passes through.
  let passed = ease_test_step(frame, store, 0, Text("label"), 0.1)
  assert_true(passed is Text("label"))
}

///|
test "two group items using one interpolator keep separate clocks" {
  let store = ease_test_store(0.5, [0, 0])
  let frame = ease_test_frame()
  let step = fn(v : Double, dt : Double) -> Double raise {
    ease_test_number(ease_test_step(frame, store, 1, Number(v), dt))
  }
  assert_eq(step(0.0, 1.0 / 60.0), 0.0)
  assert_eq(step(0.0, 1.0 / 60.0), 0.0)
  // The frame that takes 100 shows 0, and so does the next: the first item has
  // then reached 100/30, which the second takes as its target in that frame.
  assert_eq(step(100.0, 1.0 / 60.0), 0.0)
  assert_eq(step(100.0, 1.0 / 60.0), 0.0)
  // One clock would show a thirtieth of 100 here; two show a thirtieth of that.
  assert_near(step(100.0, 1.0 / 60.0), 100.0 / 900.0, 1.0e-6)
  assert_near(step(100.0, 1.0 / 60.0), 0.32962963, 1.0e-6)
  assert_eq(frame.eases.get(bind_ease_key(0)).unwrap().root.items.length(), 2)
}

///|
test "interpolators of separate bindings and stores do not share a clock" {
  let store = ease_test_store(1.0, [])
  let frame = ease_test_frame()
  let peer = ease_test_store(1.0, [])
  store.ease_clock.begin(Some(0.0), new_frame=true)
  let first = bind_ease_scope(None, frame, store, 0, 0, (0, 0))
  let second = bind_ease_scope(None, frame, store, 0, 1, (0, 1))
  assert_eq(
    ease_test_number(
      apply_converter(store, [], 0, Number(100.0), 0, 0, scope=first),
    ),
    100.0,
  )
  assert_eq(
    ease_test_number(
      apply_converter(store, [], 0, Number(0.0), 0, 0, scope=second),
    ),
    0.0,
  )
  for _ in 0..<2 {
    store.ease_clock.begin(Some(1.0 / 60.0), new_frame=true)
    assert_eq(
      ease_test_number(
        apply_converter(store, [], 0, Number(100.0), 0, 0, scope=first),
      ),
      100.0,
    )
  }
  // Left alone for two frames, the second binding is past its first run: it
  // takes 100 and shows 0.
  store.ease_clock.begin(Some(1.0 / 60.0), new_frame=true)
  assert_eq(
    ease_test_number(
      apply_converter(store, [], 0, Number(100.0), 0, 0, scope=second),
    ),
    0.0,
  )
  store.ease_clock.begin(Some(1.0 / 60.0), new_frame=true)
  assert_near(
    ease_test_number(
      apply_converter(store, [], 0, Number(100.0), 0, 0, scope=second),
    ),
    100.0 / 60.0,
    1.0e-6,
  )
  // A binding that reads another cell starts over and takes its value as it is.
  store.ease_clock.begin(Some(1.0 / 60.0), new_frame=true)
  let rebound = bind_ease_scope(None, frame, store, 0, 1, (0, 2))
  assert_eq(
    ease_test_number(
      apply_converter(store, [], 0, Number(30.0), 0, 0, scope=rebound),
    ),
    30.0,
  )
  // Another store has a clock of its own: its binding is in its first frame.
  peer.ease_clock.begin(Some(1.0 / 60.0), new_frame=true)
  let other = bind_ease_scope(None, ease_test_frame(), peer, 0, 0, (0, 0))
  assert_eq(
    ease_test_number(
      apply_converter(peer, [], 0, Number(100.0), 0, 0, scope=other),
    ),
    100.0,
  )
}

///|
test "interpolators reach groups in one sweep and flag a scripted slot" {
  // Interpolator slots: 0 is scripted, 1 and 2 are curves.
  let objects : Array[@rive.RivObject] = [
    { kind: 972, props: Map([]), },
    { kind: 28, props: Map([]), },
    {
      kind: 28,
      props: Map([
        (63, @rive.Float32(0.42)),
        (64, @rive.Float32(0.0)),
        (65, @rive.Float32(1.0)),
        (66, @rive.Float32(1.0)),
      ]),
    },
    // Converters, by index: 0 eases with the scripted slot, 1 with a curve,
    // 2 holds 1, 3 holds 2 and 4, 4 holds 0 and 3, 5 holds only itself, and 6
    // rounds.
    { kind: 534, props: Map([(758, @rive.Uint(0U))]), },
    { kind: 534, props: Map([(758, @rive.Uint(2U))]), },
    { kind: 499, props: Map([]), },
    { kind: 498, props: Map([(679, @rive.Uint(1U))]), },
    { kind: 499, props: Map([]), },
    { kind: 498, props: Map([(679, @rive.Uint(2U))]), },
    { kind: 498, props: Map([(679, @rive.Uint(4U))]), },
    { kind: 499, props: Map([]), },
    { kind: 498, props: Map([(679, @rive.Uint(0U))]), },
    { kind: 498, props: Map([(679, @rive.Uint(3U))]), },
    { kind: 499, props: Map([]), },
    { kind: 498, props: Map([(679, @rive.Uint(5U))]), },
    { kind: 489, props: Map([]), },
  ]
  let catalog = extract_vm_catalog(objects)
  assert_eq(catalog.converters.length(), 7)
  assert_eq(catalog.interpolators.length(), 3)
  assert_true(catalog.interpolators[0] is None)
  assert_true(catalog.interpolators[2] is Some(_))
  assert_eq(catalog.converters[3].group_items, [2, 4])
  let reaches = [true, true, true, true, true, false, false]
  let unsupported = [true, false, false, true, true, false, false]
  let supported = [false, true, true, false, false, true, true]
  for i, conv in catalog.converters {
    assert_eq(conv.reaches_ease, reaches[i])
    assert_eq(conv.ease_unsupported, unsupported[i])
    assert_eq(converter_supported(conv), supported[i])
  }
}

///|
test "interpolator duration follows its own bind" {
  // Converter 0 reads its duration from property 1 through the bind after it.
  let objects : Array[@rive.RivObject] = [
    { kind: 534, props: Map([(756, @rive.Float32(2.0))]), },
    {
      kind: 447,
      props: Map([(586, @rive.Uint(756U)), (588, @rive.Blob(b"\x00\x01"))]),
    },
    { kind: 534, props: Map([(756, @rive.Float32(3.0))]), },
    { kind: 435, props: Map([(557, @rive.Text("vm"))]), },
    { kind: 431, props: Map([(557, @rive.Text("value"))]), },
    { kind: 431, props: Map([(557, @rive.Text("seconds"))]), },
    { kind: 437, props: Map([(4, @rive.Text("Default"))]), },
    {
      kind: 442,
      props: Map([(554, @rive.Uint(1U)), (575, @rive.Float32(0.5))]),
    },
  ]
  let store = VmStore::new(extract_vm_catalog(objects))
  let root = store.instantiate_default(0)
  let conv = store.catalog.converters[0]
  assert_eq(conv.duration, 2.0)
  // The bind on the duration is one of the converter's binds, on its own
  // property, and so is read like any other bound parameter.
  assert_eq(conv.binds.length(), 1)
  assert_eq(conv.binds[0].target, -1)
  assert_eq(conv.binds[0].property, 756)
  assert_eq(conv.binds[0].source_path, [0, 1])
  assert_eq(conv.binds[0].converter_id, -1)
  assert_true(conv.needs_scope)
  let scope : ConverterScope = {
    once: None,
    site: -1,
    budget: MAX_CONVERTER_WORK,
    path: [],
    inputs: None,
    ease: None,
  }
  let duration = fn(ctx : Array[Int32]) -> Double {
    bound_number(store, ctx, 0, conv, 756, conv.duration, 0, scope=Some(scope))
  }
  assert_eq(duration([root]), 0.5)
  store.set_number(root, "seconds", 0.25)
  assert_eq(duration([root]), 0.25)
  // Without a resolved source the authored duration stands. The converter
  // after the bind keeps its own: the bind belongs to the one before it.
  assert_eq(duration([]), 2.0)
  assert_eq(store.catalog.converters[1].binds.length(), 0)
  assert_eq(
    bound_number(
      store,
      [root],
      1,
      store.catalog.converters[1],
      756,
      store.catalog.converters[1].duration,
      0,
      scope=Some(scope),
    ),
    3.0,
  )
}

///|
test "a broken item cannot allocate a clock past the group budget" {
  let objects : Array[@rive.RivObject] = [
    { kind: 534, props: Map([(756, @rive.Float32(1.0))]), },
    { kind: 499, props: Map([]), },
    { kind: 498, props: Map([(679, @rive.Uint(0U))]), },
  ]
  for _ in 0..<160 {
    objects.push({ kind: 498, props: Map([(679, @rive.Uint(7U))]), })
  }
  let store = VmStore::new(extract_vm_catalog(objects))
  let frame = ease_test_frame()
  ignore(ease_test_step(frame, store, 1, Number(10.0), 0.125))
  let root = frame.eases.get(bind_ease_key(0)).unwrap().root
  assert_true(root.items.get(0) is Some(_))
  assert_true(root.items.length() <= MAX_CONVERTER_WORK / CONVERTER_STEP_COST)
  assert_eq(root.items.length(), 1)
  // The chain still reports the missing converter of its items.
  assert_true(store.catalog.converters[1].chain_unsupported)
  assert_false(converter_supported(store.catalog.converters[1]))
}

///|
test "only an evaluated item with an interpolator below it keeps a node" {
  // 0: an interpolator. 1: an operation. Then a chain of groups, each holding
  // the interpolator, the operation, a missing converter and the next group.
  let objects : Array[@rive.RivObject] = [
    { kind: 534, props: Map([(756, @rive.Float32(1.0))]), },
    { kind: 500, props: Map([]), },
  ]
  let count = MAX_CONVERTER_DEPTH + 4
  for i in 0..<count {
    objects.push({ kind: 499, props: Map([]), })
    let next = 3 + i
    for item in [0, 1, 99, next] {
      objects.push({
        kind: 498,
        props: Map([(679, @rive.Uint(item.reinterpret_as_uint()))]),
      })
    }
  }
  let store = VmStore::new(extract_vm_catalog(objects))
  let frame = ease_test_frame()
  ignore(ease_test_step(frame, store, 2, Number(10.0), 0.125))
  let mut node = frame.eases.get(bind_ease_key(0)).unwrap().root
  for _ in 0..<MAX_CONVERTER_DEPTH {
    // The interpolator and the next group have a node. The operation has no
    // clock to keep and the missing converter is not evaluated.
    assert_eq(node.items.length(), 2)
    assert_true(node.items.get(0) is Some(_))
    assert_false(node.items.contains(1))
    assert_false(node.items.contains(2))
    assert_true(node.items.get(3) is Some(_))
    node = node.items.get(3).unwrap()
  }
  // The group at the depth limit is evaluated, its items are too deep.
  assert_eq(node.items.length(), 0)
}

///|
test "a bind keeps a node only for a converter with an interpolator" {
  // 0: an interpolator whose duration is bound three times: to interpolator 1,
  // to operation 2 and to a missing converter. The binds follow their
  // converter.
  let objects : Array[@rive.RivObject] = [
    { kind: 534, props: Map([(756, @rive.Float32(1.0))]), },
    {
      kind: 447,
      props: Map([
        (586, @rive.Uint(756U)),
        (588, @rive.Blob(b"\x00\x01")),
        (660, @rive.Uint(1U)),
      ]),
    },
    {
      kind: 447,
      props: Map([
        (586, @rive.Uint(756U)),
        (588, @rive.Blob(b"\x00\x01")),
        (660, @rive.Uint(2U)),
      ]),
    },
    {
      kind: 447,
      props: Map([
        (586, @rive.Uint(756U)),
        (588, @rive.Blob(b"\x00\x01")),
        (660, @rive.Uint(9U)),
      ]),
    },
    { kind: 534, props: Map([(756, @rive.Float32(0.5))]), },
    { kind: 500, props: Map([]), },
    { kind: 435, props: Map([(557, @rive.Text("vm"))]), },
    { kind: 431, props: Map([(557, @rive.Text("value"))]), },
    { kind: 431, props: Map([(557, @rive.Text("seconds"))]), },
    { kind: 437, props: Map([(4, @rive.Text("Default"))]), },
    {
      kind: 442,
      props: Map([(554, @rive.Uint(1U)), (575, @rive.Float32(0.5))]),
    },
  ]
  let store = VmStore::new(extract_vm_catalog(objects))
  let frame = ease_test_frame()
  let inst = store.instantiate_default(0)
  store.ease_clock.begin(Some(0.125), new_frame=true)
  let scope = bind_ease_scope(None, frame, store, 0, 0, (0, 0))
  assert_eq(
    ease_test_number(
      apply_converter(store, [inst], 0, Number(10.0), 0, 0, scope~),
    ),
    10.0,
  )
  let root = frame.eases.get(bind_ease_key(0)).unwrap().root
  // Slot 0 uses the interpolator. The operation has no clock and the missing
  // converter is not evaluated, so neither has a node.
  assert_eq(root.items.length(), 1)
  assert_true(root.items.get(ease_bind_key(0)) is Some(_))
  // The missing converter on the duration is still reported.
  assert_true(store.catalog.converters[0].chain_unsupported)
}

///|
test "an advance marks the converter dirty only with time left to cover" {
  let store = ease_test_store(0.5, [])
  let frame = ease_test_frame()
  let step = fn(v : Double, dt : Double) -> Double raise {
    ease_test_number(ease_test_step(frame, store, 0, Number(v), dt))
  }
  assert_eq(step(0.0, 1.0 / 60.0), 0.0)
  // The frame that takes 100 still shows 0.
  assert_eq(step(100.0, 1.0 / 60.0), 0.0)
  // In flight: the advance marks the converter dirty, so the bind applies.
  assert_near(step(100.0, 1.0 / 60.0), 100.0 / 30.0, 1.0e-6)
  assert_true(bind_ease_dirtied(frame, 0))
  let (moving, writing) = bind_ease_in_flight(frame, 0)
  assert_true(moving)
  assert_false(writing)
  // The duration shrinks below the time already covered. The tween lands, and
  // as upstream marks nothing there, the landed value is not applied.
  frame.eases.get(bind_ease_key(0)).unwrap().root.leaf.unwrap().duration = 0.01
  assert_eq(step(100.0, 1.0 / 60.0), 100.0)
  assert_false(bind_ease_dirtied(frame, 0))
  let (still, wrote) = bind_ease_in_flight(frame, 0)
  assert_false(still)
  assert_false(wrote)
}

///|
/// A view model with the numbers `v` and `t`.
fn ease_play_vm(v : Double, t : Double) -> Array[@rive.RivObject] {
  [
    rig_obj(435, [(557, @rive.Text("VM"))]),
    rig_obj(431, [(557, @rive.Text("v"))]),
    rig_obj(431, [(557, @rive.Text("t"))]),
    rig_obj(437, [(4, @rive.Text("Default"))]),
    rig_obj(442, [
      (5, @rive.Uint(0U)),
      (554, @rive.Uint(0U)),
      (575, @rive.Float32(v)),
    ]),
    rig_obj(442, [
      (5, @rive.Uint(0U)),
      (554, @rive.Uint(1U)),
      (575, @rive.Float32(t)),
    ]),
  ]
}

///|
/// An artboard whose group `x` (object 1, property 13) reads `v` through
/// converter `converter`, in the direction `flags` says.
fn ease_play_board(
  converter : UInt32,
  flags~ : UInt32 = 0U,
) -> Array[@rive.RivObject] {
  [
    wb_model_board("Main", 0U),
    rig_obj(2, [(5, @rive.Uint(0U)), (13, @rive.Float32(0.0))]),
    wb_model_binding(b"\x00\x00", flags, property=13U, converter~),
  ]
}

///|
fn ease_play(file : Array[@rive.RivObject]) -> Player raise {
  let movie = load(invalid_encode(file))
  assert_eq(movie.boards[0].info.warnings, [])
  movie.play(board=0)
}

///|
fn ease_play_x(player : Player) -> Double raise {
  match player.frame.value(1, 13) {
    @rive.Float32(v) => v
    _ => fail("x is not a number")
  }
}

///|
/// Advance `player` three frames of a sixtieth, which brings an interpolator
/// past its first run.
fn ease_play_start(player : Player, x : Double) -> Unit raise {
  for _ in 0..<3 {
    player.advance(1.0 / 60.0)
    assert_eq(ease_play_x(player), x)
  }
}

///|
test "an easing binding eases its next change after the read that mounted it" {
  let file : Array[@rive.RivObject] = [
    rig_obj(534, [(756, @rive.Float32(0.25))]),
    ..ease_play_vm(20.0, 0.5),
    ..ease_play_board(0U),
  ]
  let player = ease_play(file)
  ease_play_start(player, 20.0)
  player.vm_set_number("v", 100.0)
  // The frame that takes 100 still shows 20, and the next one the first step
  // of the tween.
  player.advance(1.0 / 60.0)
  assert_eq(ease_play_x(player), 20.0)
  player.advance(1.0 / 60.0)
  assert_near(ease_play_x(player), 20.0 + 80.0 / 15.0, 1.0e-4)
}

///|
test "a read between an input change and the next frame leaves it to the frame" {
  let file : Array[@rive.RivObject] = [
    rig_obj(534, [(756, @rive.Float32(0.25))]),
    ..ease_play_vm(20.0, 0.5),
    ..ease_play_board(0U),
  ]
  let player = ease_play(file)
  ease_play_start(player, 20.0)
  player.vm_set_number("v", 100.0)
  // A read takes no new target and keeps the change for the next frame.
  player.evaluate(None)
  assert_eq(ease_play_x(player), 20.0)
  player.advance(1.0 / 60.0)
  assert_eq(ease_play_x(player), 20.0)
  // A read in flight steps nothing and leaves the tween in flight.
  player.advance(1.0 / 60.0)
  assert_near(ease_play_x(player), 20.0 + 80.0 / 15.0, 1.0e-4)
  for _ in 0..<2 {
    player.evaluate(None)
    assert_near(ease_play_x(player), 20.0 + 80.0 / 15.0, 1.0e-4)
    let (moving, writing) = bind_ease_in_flight(player.frame, 0)
    assert_true(moving)
    assert_false(writing)
  }
  player.advance(1.0 / 60.0)
  assert_near(ease_play_x(player), 20.0 + 160.0 / 15.0, 1.0e-4)
}

///|
test "a tween that lands because its duration shrank waits for the next change" {
  // The duration of the interpolator is bound to `t`.
  let file : Array[@rive.RivObject] = [
    rig_obj(534, [(756, @rive.Float32(0.25))]),
    wb_model_binding(b"\x00\x01", 0U, property=756U),
    ..ease_play_vm(20.0, 0.5),
    ..ease_play_board(0U),
  ]
  let player = ease_play(file)
  player.advance(0.125)
  assert_eq(ease_play_x(player), 20.0)
  player.advance(0.125)
  assert_eq(ease_play_x(player), 20.0)
  player.vm_set_number("v", 100.0)
  player.advance(0.125)
  assert_eq(ease_play_x(player), 20.0)
  player.advance(0.125)
  assert_eq(ease_play_x(player), 40.0)
  // The duration shrinks to the time the tween already covered.
  player.vm_set_number("t", 0.25)
  player.advance(0.125)
  assert_eq(ease_play_x(player), 60.0)
  // The tween lands, and nothing else changed: the landed value is not
  // applied, and the bind stays quiet.
  player.advance(0.125)
  assert_eq(ease_play_x(player), 60.0)
  let (moving, writing) = bind_ease_in_flight(player.frame, 0)
  assert_false(moving)
  assert_false(writing)
  // The next change of the source applies at once, from the landed value.
  player.vm_set_number("v", 60.0)
  player.advance(0.125)
  assert_eq(ease_play_x(player), 100.0)
  player.advance(0.125)
  assert_eq(ease_play_x(player), 80.0)
}

///|
test "an input that changes as a tween lands applies the landed value" {
  let file : Array[@rive.RivObject] = [
    rig_obj(534, [(756, @rive.Float32(0.25))]),
    wb_model_binding(b"\x00\x01", 0U, property=756U),
    ..ease_play_vm(20.0, 0.5),
    ..ease_play_board(0U),
  ]
  let player = ease_play(file)
  player.advance(0.125)
  player.advance(0.125)
  player.vm_set_number("v", 100.0)
  player.advance(0.125)
  player.advance(0.125)
  player.vm_set_number("t", 0.25)
  player.advance(0.125)
  assert_eq(ease_play_x(player), 60.0)
  // The tween lands in this frame, and the input the duration reads changes
  // with it: a frame evaluates the bind twice and only the first evaluation
  // reads the duration, so the second must not make it forget that input.
  player.vm_set_number("t", 0.3)
  player.advance(0.125)
  assert_eq(ease_play_x(player), 100.0)
}

///|
test "a two-way binding with an interpolator keeps applying while it eases" {
  let file : Array[@rive.RivObject] = [
    rig_obj(534, [(756, @rive.Float32(0.25))]),
    ..ease_play_vm(20.0, 0.5),
    ..ease_play_board(0U, flags=2U),
  ]
  let player = ease_play(file)
  ease_play_start(player, 20.0)
  player.vm_set_number("v", 100.0)
  player.advance(1.0 / 60.0)
  assert_eq(ease_play_x(player), 20.0)
  // Neither side of the bind changes again while the tween advances.
  player.advance(1.0 / 60.0)
  assert_near(ease_play_x(player), 20.0 + 80.0 / 15.0, 1.0e-4)
  player.advance(1.0 / 60.0)
  assert_near(ease_play_x(player), 20.0 + 160.0 / 15.0, 1.0e-4)
  // The source is written only for a change of the target.
  assert_eq(player.vm_get("v").unwrap().number, 100.0)
  player.advance(1.0)
  assert_eq(ease_play_x(player), 100.0)
}
