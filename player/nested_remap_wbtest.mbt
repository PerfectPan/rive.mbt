///|
fn remap_host(
  animations : Array[(NestedAnimKind, Double)],
) -> (NestedInstance, Frame) raise {
  let board = wb_obj(1, [(7, @rive.Float32(200.0)), (8, @rive.Float32(200.0))])
  let objects = [
    board,
    wb_obj(92, [(5, @rive.Uint(0U)), (197, @rive.Uint(1U))]),
  ]
  for (kind, mix) in animations {
    let (type_key, index, time) = match kind {
      StateMachine => (95, 0U, 0.0)
      Simple => (96, 1U, 0.0)
      Remap(initial_time~) => (98, 0U, initial_time)
    }
    objects.push(
      wb_obj(type_key, [
        (5, @rive.Uint(1U)),
        (198, @rive.Uint(index)),
        (200, @rive.Float32(mix)),
        (202, @rive.Float32(time)),
      ]),
    )
  }
  fn clip(start : Double, end : Double) -> @rive.Clip {
    let keys = [
      @rive.Key::new(0, Float32(start), interpolation=Linear),
      @rive.Key::new(60, Float32(end)),
    ]
    {
      artboard: 1,
      name: "x",
      fps: 60,
      duration: 60,
      loop_mode: 0,
      speed: 1.0,
      start_frame: 0,
      end_frame: 60,
      quantize: false,
      tracks: [{ target: 1, property: 13, keys, }],
    }
  }
  let host = board_from(objects, [])
  let child = board_from([board, wb_obj(2, [(5, @rive.Uint(0U))])], [
    clip(0, 100),
    clip(75, 75),
  ])
  let (instances, _) = build_nested_instances(
    [host, child],
    host,
    0,
    Ref(0),
    FocusManager::new(),
    Ref(1),
  )
  (instances[0], host.frame)
}

///|
test "a late write can only replay the suffix after the last machine or partial mix" {
  let remap : NestedAnimKind = Remap(initial_time=0.0)
  let full = (remap, 1.0)
  let half : (NestedAnimKind, Double) = (Simple, 0.5)
  let machine : (NestedAnimKind, Double) = (StateMachine, 1.0)
  for
    (order, expected) in [
      ([full], Some(0)),
      ([(remap, 0.0)], Some(0)),
      ([(remap, 0.25)], None),
      ([full, half], None),
      ([full, machine], None),
      ([machine, full], Some(1)),
      ([half, full], Some(1)),
      ([full, half, full], Some(2)),
      ([full, (Simple, 1.0), full], Some(0)),
    ] {
    let (inst, host) = remap_host(order)
    assert_eq(inst.reapply_start(host), None)
    for anim in inst.animations {
      if anim.runtime is Remap(_) {
        host.pose[(anim.spec.id, 202)] = @rive.Float32(1.0)
      }
    }
    inst.adopt_remap_time(host)
    assert_eq(inst.reapply_start(host), expected)
  }
}

///|
test "replaying a changed remap preserves the following simple pose and consumes the write" {
  let (inst, host) = remap_host([(Remap(initial_time=0.0), 1.0), (Simple, 1.0)])
  host.pose[(2, 202)] = @rive.Float32(1.0)
  inst.adopt_remap_time(host)
  guard inst.reapply_start(host) is Some(start) else { fail("missing remap") }
  inst.replay_from(host, start, VmStore::new(empty_vm_catalog()), [])
  assert_eq(inst.frame.num(1, 13, -1.0), 75.0)
  assert_eq(inst.reapply_start(host), None)
}

///|
test "a joystick only needs the extra transform pass when it moves a settled pose" {
  let (inst, host) = remap_host([(Remap(initial_time=0.0), 0.25)])
  let store = VmStore::new(empty_vm_catalog())
  let anim = inst.animations[0]
  guard anim.runtime is Remap(state) else { fail("missing remap") }
  let keyed = Set::from_array([anim.spec.id])
  inst.apply_remap(host, anim.spec, state, store, [])
  fn frame(time : Double) -> Double {
    inst.apply_remap(host, anim.spec, state, store, [])
    host.pose[(anim.spec.id, 202)] = @rive.Float32(time)
    settle_joystick_remaps(host, [inst], keyed, store, [])
    inst.frame.num(1, 13, -1.0)
  }
  assert_eq(frame(0.25), 10.9375)
  assert_eq(frame(0.25), 17.08984375)
  // Why: after repeated quarter-weight updates, the native transform can
  // stop changing in single precision while a double is still moving.
  for _ in 0..<25 {
    ignore(frame(0.25))
  }
  for _ in 0..<27 {
    ignore(frame(1.0))
  }
  assert_eq(frame(0.5), 78.12498474121094)
}
