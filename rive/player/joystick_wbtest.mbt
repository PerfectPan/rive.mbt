///|
test "joystick axis validation rejects non-finite and Float32-overflow values while keeping +-2 endpoints" {
  assert_true(is_valid_joystick_axis(0.0))
  assert_true(is_valid_joystick_axis(2.0))
  assert_true(is_valid_joystick_axis(-2.0))
  assert_true(is_valid_joystick_axis(MAX_JOYSTICK_AXIS))
  assert_true(is_valid_joystick_axis(-MAX_JOYSTICK_AXIS))
  assert_false(is_valid_joystick_axis(1.7976931348623157e308))
  assert_false(is_valid_joystick_axis(-1.7976931348623157e308))
  assert_false(is_valid_joystick_axis(1.0 / 0.0))
  assert_false(is_valid_joystick_axis(-1.0 / 0.0))
  assert_false(is_valid_joystick_axis(0.0 / 0.0))

  let clip : @rive.Clip = {
    artboard: 0,
    name: "x",
    fps: 60,
    duration: 60,
    loop_mode: 0,
    speed: 1.0,
    start_frame: 0,
    end_frame: 60,
    quantize: false,
    tracks: [],
  }
  assert_eq(joystick_axis_frame(clip, 0.0, false), Some(30.0))
  assert_eq(joystick_axis_frame(clip, 1.0, true), Some(0.0))
  assert_eq(joystick_axis_frame(clip, -1.0, true), Some(60.0))
  assert_eq(joystick_axis_frame(clip, 2.0, false), Some(90.0))
  assert_eq(joystick_axis_frame(clip, -2.0, false), Some(-30.0))
  // Even an extreme finite value from bindings clamps to an endpoint instead of dropping sampling.
  assert_eq(
    joystick_axis_frame(clip, 1.7976931348623157e308, false),
    Some(60.0),
  )
  assert_eq(
    joystick_axis_frame(clip, -1.7976931348623157e308, false),
    Some(0.0),
  )
  assert_eq(joystick_axis_frame(clip, 0.0 / 0.0, false), None)
}

///|
test "extract_joysticks diagnoses invalid handleSourceId and handle update survives zero size and singular parent" {
  let objects : Array[@rive.RivObject] = [
    rig_obj(1, [(7, Float32(200.0)), (8, Float32(200.0))]),
    rig_obj(2, [(5, Uint(0U)), (16, Float32(0.0))]), // singular parent
    rig_obj(2, [(5, Uint(0U)), (13, Float32(80.0)), (14, Float32(60.0))]), // handle node
    rig_obj(18, [(5, Uint(0U))]), // SolidColor (invalid handle source)
    // Joystick 4: bad handleSourceId -> SolidColor 3
    rig_obj(148, [(5, Uint(0U)), (313, Uint(3U))]),
    // Joystick 5: singular parent 1, valid handleSource 2
    rig_obj(148, [(5, Uint(1U)), (313, Uint(2U))]),
    // Joystick 6: zero width/height, valid handleSource 2
    rig_obj(148, [
      (5, Uint(0U)),
      (305, Float32(0.0)),
      (306, Float32(0.0)),
      (313, Uint(2U)),
    ]),
  ]
  let warnings : Set[String] = Set([])
  let (specs, before_update, _) = extract_joysticks(objects, [], warnings)
  assert_eq(specs.length(), 3)
  assert_false(before_update)
  assert_true(warnings.contains("JoystickHandleSource"))
  assert_eq(specs[0].handle_source, -1)
  assert_eq(specs[1].handle_source, 2)
  assert_eq(specs[2].handle_source, 2)

  let frame = plain_frame(objects)
  // Singular parent leaves joystick 5 untouched (no NaN).
  update_joystick_from_handle(
    frame,
    empty_media(),
    [],
    Map([]),
    specs[1],
    [],
    Map([]),
    [],
    [],
  )
  assert_eq(frame.num(5, 299, 0.0), 0.0)
  assert_eq(frame.num(5, 300, 0.0), 0.0)
  // Zero width/height yields finite 0.0 instead of NaN.
  update_joystick_from_handle(
    frame,
    empty_media(),
    [],
    Map([]),
    specs[2],
    [],
    Map([]),
    [],
    [],
  )
  assert_eq(frame.num(6, 299, -1.0), 0.0)
  assert_eq(frame.num(6, 300, -1.0), 0.0)
}

///|
test "two players from one Movie keep joystick state isolated without mutating shared Board" {
  let objects : Array[@rive.RivObject] = [
    rig_obj(1, [(7, Float32(500.0)), (8, Float32(500.0))]),
    rig_obj(3, [(4, Text("box")), (5, Uint(0U)), (13, Float32(10.0))]),
    rig_obj(148, [(5, Uint(0U)), (301, Uint(0U))]),
  ]
  let clip : @rive.Clip = {
    artboard: 0,
    name: "moveX",
    fps: 60,
    duration: 60,
    loop_mode: 0,
    speed: 1.0,
    start_frame: 0,
    end_frame: 60,
    quantize: false,
    tracks: [
      {
        target: 1,
        property: 13,
        keys: [
          @rive.Key::new(0, Float32(100.0), interpolation=Linear),
          @rive.Key::new(60, Float32(300.0)),
        ],
      },
    ],
  }
  let board = board_from(objects, [clip])
  let movie : Movie = {
    boards: [board],
    font_assets: Map([]),
    vm_catalog: empty_vm_catalog(),
    info: {
      version: "7.0",
      objects: 3,
      fonts: [],
      boards: [board.info],
      assets: [],
      view_models: [],
    },
  }
  let p1 = movie.play(board=0)
  let p2 = movie.play(board=0)
  assert_eq(p1.component_value("box", 13), Some(@rive.Float32(200.0)))
  assert_eq(p2.component_value("box", 13), Some(@rive.Float32(200.0)))

  // Mutating p1 leaves p2 and the shared Board definition completely untouched.
  assert_true(p1.set_joystick(2, 1.0, 0.0))
  assert_eq(p1.component_value("box", 13), Some(@rive.Float32(300.0)))
  assert_eq(p2.component_value("box", 13), Some(@rive.Float32(200.0)))
  assert_true(board.frame.pose.is_empty())

  // Atomic rejection on extreme/invalid axis leaves p1 unchanged.
  assert_false(p1.set_joystick(2, -1.0, 1.7976931348623157e308))
  assert_eq(p1.component_value("box", 13), Some(@rive.Float32(300.0)))
  assert_eq(p1.frame.num(2, 299, 0.0), 1.0)
  assert_eq(p1.frame.num(2, 300, 0.0), 0.0)

  // seek preserves user joystick overrides and repeated picture() stays read-only.
  p1.seek(0.5)
  assert_eq(p1.component_value("box", 13), Some(@rive.Float32(300.0)))
  let a = p1.picture()
  let b = p1.picture()
  assert_eq(a.draws.length(), b.draws.length())
  assert_eq(p1.component_value("box", 13), Some(@rive.Float32(300.0)))
}
